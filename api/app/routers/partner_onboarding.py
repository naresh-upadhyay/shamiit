"""
SHAMIIT EduSHAMIIT ERP Partner Onboarding, KYC, Zones, Plans, Payments, Loans
& Admin Lifecycle Router
==============================================================================
Implements the complete public self-serve partner onboarding pipeline
(`/api/v1/partners/*`) and Master Admin review/governance lifecycle
(`/api/v1/admin/partners/*`) backed strictly by PostgreSQL stored functions,
private Storage, Vault credentials, HMAC-signed payment webhooks, RBAC, and audit logs.
"""
from __future__ import annotations

import asyncio
import hashlib
import hmac
import html
import io
import json
import logging
import os
import re
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any, Dict, List, Optional

import httpx
from fastapi import APIRouter, Depends, File, Form, Header, HTTPException, Query, Request, UploadFile
from fastapi.responses import HTMLResponse, StreamingResponse
from pydantic import BaseModel

from app.config import settings
from app.core.platform_security import record_platform_audit, require_platform_permission
from app.services.db_pool import call_sp, exec_one, exec_sql
from app.services.email_service import get_email_service
from app.services.notification_hub import emit_company_usecase_notifications
from app.services.supabase_service import storage_upload_object
from app.services.upi_service import generate_upi_qr_data
from app.utils.csv_safety import SafeCsvWriter

logger = logging.getLogger(__name__)
router = APIRouter(tags=["Partner Onboarding & Admin Lifecycle"])

_PAN_RE = re.compile(r"^[A-Z]{5}\d{4}[A-Z]$")
_AADHAAR_RE = re.compile(r"^\d{12}$")
_GSTIN_RE = re.compile(r"^\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]$")
_EMAIL_RE = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
_ALLOWED_DOC_EXTS = {".pdf", ".png", ".jpg", ".jpeg", ".webp"}
_MAX_DOC_BYTES = 10 * 1024 * 1024


# ---------------------------------------------------------------------------
# Security & Formatting Helpers
# ---------------------------------------------------------------------------
def _require_hq_admin(actor: dict) -> dict:
    if actor.get("partner_id") and not actor.get("is_platform_owner"):
        raise HTTPException(
            status_code=403,
            detail="Partner Management administration is restricted to authorized SHAMIIT Company staff.",
        )
    return actor


def _mask_pan(raw: str) -> str:
    clean = re.sub(r"\s+", "", (raw or "").upper())
    if len(clean) == 10:
        return f"{clean[:5]}****{clean[-1]}"
    return clean[:2] + "****" if len(clean) > 4 else clean


def _mask_email(raw: str) -> str:
    s = (raw or "").strip()
    if "@" not in s:
        return "***"
    local, dom = s.split("@", 1)
    prefix = local[:2] if len(local) >= 2 else local[:1]
    return f"{prefix}***@{dom}"


def _mask_phone(raw: str) -> str:
    digits = re.sub(r"\D+", "", raw or "")
    if len(digits) < 4:
        return "****"
    return f"******{digits[-4:]}"


def _hash_secret(val: str) -> str:
    salt = settings.JWT_SECRET or "shamiit_partner_salt"
    return hashlib.sha256(f"{salt}:{val}".encode()).hexdigest()


def _safe_uuid(val: Optional[str]) -> Optional[str]:
    if not val:
        return None
    s = str(val).strip()
    try:
        return str(uuid.UUID(s))
    except Exception:
        return None


async def _get_cfg(config_key: str) -> Dict[str, Any]:
    row = await exec_one(
        "SELECT config_value FROM public.partner_onboarding_configs WHERE config_key = %s LIMIT 1;",
        (config_key,),
    )
    val = (row or {}).get("config_value")
    return val if isinstance(val, dict) else {}


def _resolve_gateway_secrets() -> Dict[str, str]:
    from app.services.payment_gateway_orchestrator import (
        resolve_razorpay_credentials,
        resolve_zoho_credentials,
    )
    rzp = resolve_razorpay_credentials(refresh_vault=True)
    zoho = resolve_zoho_credentials(refresh_vault=False)
    return {
        "razorpay_key_id": rzp["key_id"],
        "razorpay_secret": rzp["key_secret"],
        "webhook_secret": rzp["webhook_secret"],
        "zoho_account_id": zoho["account_id"],
        "zoho_api_key": zoho["api_key"],
        "zoho_signing_key": zoho["signing_key"],
        "zoho_configured": zoho["configured"],
        "zoho_domain": zoho["domain"],
    }


async def _transition_app_status(
    *,
    app_id: str,
    new_status: str,
    actor_id: Optional[str] = None,
    actor_email: str = "applicant",
    actor_role: str = "applicant",
    reason: str = "",
    is_public: bool = True,
    extra_updates: Optional[Dict[str, Any]] = None,
    metadata: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    curr = await exec_one(
        "SELECT id::text, status, application_code, email, phone, full_name, legal_business_name FROM public.partner_applications WHERE id = %s::uuid AND deleted_at IS NULL;",
        (app_id,),
    )
    if not curr:
        raise HTTPException(status_code=404, detail="Partner application not found")

    prev = curr["status"]
    valid = await call_sp("fn_validate_partner_app_transition", "%s, %s", (prev, new_status))
    if not valid:
        raise HTTPException(
            status_code=409,
            detail=f"Invalid partner application state transition: {prev} -> {new_status}",
        )

    set_parts = ["status = %s", "updated_at = NOW()"]
    params: List[Any] = [new_status]
    if extra_updates:
        for col, v in extra_updates.items():
            if col in {
                "current_step",
                "public_review_comment",
                "internal_notes",
                "assigned_reviewer_id",
                "submitted_at",
                "kyc_status",
                "funding_type",
                "missing_info_requests",
            }:
                if col in ("assigned_reviewer_id",):
                    set_parts.append(f"{col} = %s::uuid")
                    params.append(v)
                elif col == "missing_info_requests":
                    set_parts.append(f"{col} = %s::jsonb")
                    params.append(json.dumps(v))
                else:
                    set_parts.append(f"{col} = %s")
                    params.append(v)

    params.append(app_id)
    await exec_sql(
        f"UPDATE public.partner_applications SET {', '.join(set_parts)} WHERE id = %s::uuid;",
        tuple(params),
        fetch=False,
    )
    await exec_sql(
        """
        INSERT INTO public.partner_status_history
            (application_id, previous_status, new_status, actor_id, actor_email, actor_role, reason, is_public, metadata)
        VALUES (%s::uuid, %s, %s, %s::uuid, %s, %s, %s, %s, %s::jsonb);
        """,
        (app_id, prev, new_status, _safe_uuid(actor_id), actor_email, actor_role, reason, is_public, json.dumps(metadata or {})),
        fetch=False,
    )
    return {**curr, "previous_status": prev, "status": new_status}


async def _notify_applicant(
    *,
    email: Optional[str],
    phone: Optional[str],
    subject: str,
    message: str,
    app_code: str = "",
) -> Dict[str, Any]:
    """Dispatch configurable multi-channel notifications safely without blocking API calls."""
    channels = {"email": False, "sms": False, "whatsapp": False}
    clean_email = (email or "").strip().lower()
    clean_phone = (phone or "").strip()

    if clean_email and "@" in clean_email:
        try:
            body_html = (
                f"<div style='font-family:Inter,sans-serif;max-width:600px;margin:auto;padding:24px;border:1px solid #e2e8f0;border-radius:12px;'>"
                f"<h2 style='color:#080D22;margin:0 0 12px;'>{html.escape(subject)}</h2>"
                f"<p style='color:#334155;font-size:14px;line-height:1.6;'>{html.escape(message)}</p>"
                + (
                    f"<p style='margin-top:16px;font-size:13px;color:#475569;'>Application Reference: <strong>{html.escape(app_code)}</strong></p>"
                    if app_code
                    else ""
                )
                + "<p style='margin-top:20px;font-size:12px;color:#64748b;'>— EduSHAMIIT Partner Ecosystem (Shami Innovation and Technologies LLP)</p></div>"
            )
            channels["email"] = bool(
                await asyncio.wait_for(
                    asyncio.to_thread(
                        get_email_service().send_email,
                        to_email=clean_email,
                        subject=subject,
                        html_content=body_html,
                    ),
                    timeout=5.0,
                )
            )
        except Exception as exc:
            logger.debug("[partner_onboarding] email notify skipped: %s", exc)

    if clean_phone and len(re.sub(r"\D+", "", clean_phone)) >= 10:
        try:
            from app.services.whatsapp_service import send_whatsapp_message
            wres = await asyncio.wait_for(
                send_whatsapp_message(clean_phone, f"{subject}: {message}"),
                timeout=5.0,
            )
            channels["whatsapp"] = bool(wres.get("success"))
        except Exception:
            pass
        try:
            from app.api.sms_gateway import record_gateway_event
            await record_gateway_event(
                institute_id=settings.SHAMIIT_HQ_INSTITUTE_ID,
                direction="OUTBOUND",
                recipient_number=clean_phone,
                message_body=f"EduSHAMIIT Partner: {message}"[:300],
                status="queued",
                metadata={"app_code": app_code},
            )
            channels["sms"] = True
        except Exception:
            pass

    return channels


async def _compute_server_pricing(
    *,
    plan_code: str,
    zone_id: Optional[str],
    zone_type: str,
    wants_dedicated_zone: bool,
) -> Dict[str, Any]:
    plan = await exec_one(
        """
        SELECT id::text, code, name, description, plan_tier,
               COALESCE(NULLIF(one_time_fee, 0), annual_fee, monthly_fee)::float8 AS price,
               COALESCE(tax_rate_pct, 18.0)::float8 AS tax_rate_pct,
               COALESCE(default_revenue_share_pct, 15.0)::float8 AS revenue_share_pct,
               max_institutes, max_students, supports_dedicated_zone, exclusive_zone_eligible,
               benefits, limits_json, version_number, support_level, training_entitlement
        FROM public.partner_plans
        WHERE LOWER(code) = LOWER(%s) AND is_active = TRUE
        LIMIT 1;
        """,
        (plan_code,),
    )
    if not plan:
        raise HTTPException(status_code=404, detail=f"Active partner plan '{plan_code}' not found")

    surcharge = 0.0
    if wants_dedicated_zone:
        if zone_id and _safe_uuid(zone_id):
            z = await exec_one("SELECT COALESCE(zone_surcharge, 0)::float8 AS surcharge FROM public.partner_zones WHERE id = %s::uuid;", (zone_id,))
            surcharge = float((z or {}).get("surcharge") or 0.0)
        elif zone_type == "international":
            surcharge = 25000.0

    prereq = await _get_cfg("activation_prerequisites")
    gst_rate = float(plan.get("tax_rate_pct") or prereq.get("gst_rate_pct") or 18.0)
    base_amt = round(float(plan["price"]), 2)
    subtotal = round(base_amt + surcharge, 2)
    tax_amt = round(subtotal * gst_rate / 100.0, 2)
    total = round(subtotal + tax_amt, 2)

    return {
        "plan_id": plan["id"],
        "plan_code": plan["code"],
        "plan_name": plan["name"],
        "plan_version": int(plan.get("version_number") or 1),
        "base_amount": base_amt,
        "zone_surcharge": surcharge,
        "discount_amount": 0.0,
        "tax_rate_pct": gst_rate,
        "tax_amount": tax_amt,
        "total_payable": total,
        "benefits": plan.get("benefits") or [],
    }


async def _authorize_applicant_access(app_id: str, resume_token: Optional[str]) -> Dict[str, Any]:
    row = await exec_one(
        "SELECT *, id::text AS id_str, zone_id::text AS zone_id_str, plan_id::text AS plan_id_str, partner_id::text AS partner_id_str FROM public.partner_applications WHERE id = %s::uuid AND deleted_at IS NULL;",
        (app_id,),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Partner application not found")
    stored_hash = row.get("resume_token_hash") or ""
    if stored_hash and resume_token:
        if not hmac.compare_digest(stored_hash, _hash_secret(resume_token.strip())):
            raise HTTPException(status_code=403, detail="Invalid onboarding resume token")
    elif stored_hash and not resume_token:
        raise HTTPException(status_code=401, detail="Missing X-Onboarding-Token header for protected draft")
    return row


def _sanitize_public_app(row: Dict[str, Any]) -> Dict[str, Any]:
    hidden = {"resume_token_hash", "internal_notes"}
    return {k: v for k, v in row.items() if k not in hidden}


def _compute_application_progress(
    app_row: Dict[str, Any],
    *,
    kyc_row: Optional[Dict[str, Any]] = None,
    loan_row: Optional[Dict[str, Any]] = None,
    pay_row: Optional[Dict[str, Any]] = None,
) -> Dict[str, Any]:
    reg_type = (app_row.get("registration_type") or "individual").strip().lower()
    email_verified = bool(app_row.get("email_verified"))
    phone_verified = bool(app_row.get("phone_verified"))
    identity_ok = (
        bool((app_row.get("full_name") or "").strip())
        if reg_type == "individual"
        else bool(
            (app_row.get("legal_business_name") or "").strip()
            and (app_row.get("authorized_representative") or "").strip()
        )
    )
    address_ok = bool(
        (app_row.get("address") or "").strip()
        and (app_row.get("state") or "").strip()
        and (app_row.get("pincode") or "").strip()
    )
    pan_masked = (app_row.get("pan_masked") or (kyc_row or {}).get("pan_masked") or "").strip()
    aadhaar_last4 = (app_row.get("aadhaar_last4") or (kyc_row or {}).get("aadhaar_last4") or "").strip()
    pan_ok = bool(pan_masked)
    aadhaar_ok = True if reg_type == "business" else bool(aadhaar_last4)
    has_kyc = pan_ok and aadhaar_ok
    consent_ok = bool(app_row.get("declarations_accepted")) and bool(app_row.get("terms_accepted"))

    step1_details_done = identity_ok and address_ok and has_kyc and consent_ok
    step1_done = step1_details_done and email_verified and phone_verified
    step2_done = bool(
        (app_row.get("earning_type") or "").strip()
        and (app_row.get("investment_budget") or "").strip()
        and (app_row.get("funding_type") or "").strip()
    )
    step3_done = bool((app_row.get("plan_code") or "").strip()) and (
        bool((app_row.get("zone_summary") or "").strip())
        or app_row.get("wants_dedicated_zone") is False
        or int(app_row.get("current_step") or 1) >= 4
    )

    status_upper = str(app_row.get("status") or "DRAFT").upper()
    pay_status = str((pay_row or {}).get("status") or "").lower()
    loan_exists = bool(loan_row and loan_row.get("loan_reference"))
    submitted_statuses = {
        "KYC_UNDER_REVIEW",
        "PAYMENT_VERIFICATION_PENDING",
        "PAYMENT_SUCCESSFUL",
        "LOAN_SUBMITTED",
        "LOAN_UNDER_REVIEW",
        "LOAN_DOCUMENTS_REQUIRED",
        "LOAN_APPROVED",
        "LOAN_REJECTED",
        "ACTIVATION_PENDING",
        "ACTIVE",
    }
    step4_done = (status_upper in submitted_statuses) or loan_exists or (pay_status in ("pending", "successful", "verified"))

    missing_items: List[str] = []
    if not identity_ok:
        missing_items.append("Complete personal or legal business identity details")
    if not address_ok:
        missing_items.append("Fill complete address, state, and pincode")
    if not email_verified:
        missing_items.append("Verify Email address via OTP")
    if not phone_verified:
        missing_items.append("Verify Mobile number via OTP")
    if not has_kyc:
        missing_items.append("Complete PAN & Aadhaar KYC details")
    if not consent_ok:
        missing_items.append("Accept Partner Declarations and Terms & Conditions")
    if not step2_done:
        missing_items.append("Complete Financial & Funding profile (Step 2)")
    if not step3_done:
        missing_items.append("Select Territory & Partner Plan (Step 3)")
    if not step4_done:
        missing_items.append("Complete Payment or Loan Submission (Step 4)")

    if not step1_done:
        first_incomplete_step = 1
    elif not step2_done:
        first_incomplete_step = 2
    elif not step3_done:
        first_incomplete_step = 3
    elif not step4_done:
        first_incomplete_step = 4
    else:
        first_incomplete_step = 5

    is_incomplete = (first_incomplete_step <= 4) and status_upper not in ("CANCELLED", "SUSPENDED", "ACTIVE")

    route_map = {
        1: "/partner/onboarding/personal-details",
        2: "/partner/onboarding/financial-details",
        3: "/partner/onboarding/zone-selection",
        4: "/partner/onboarding/payment",
    }
    if first_incomplete_step <= 4:
        resume_route = route_map[first_incomplete_step]
    elif status_upper in ("PAYMENT_SUCCESSFUL", "ACTIVE"):
        resume_route = "/partner/onboarding/success"
    elif loan_exists:
        resume_route = "/partner/onboarding/loan-submitted"
    else:
        resume_route = "/partner/onboarding/payment"

    return {
        "is_incomplete": is_incomplete,
        "step1_details_done": step1_details_done,
        "email_verified": email_verified,
        "phone_verified": phone_verified,
        "has_kyc": has_kyc,
        "step1_done": step1_done,
        "step2_done": step2_done,
        "step3_done": step3_done,
        "step4_done": step4_done,
        "first_incomplete_step": first_incomplete_step,
        "resume_route": resume_route,
        "missing_items": missing_items,
        "email_masked": _mask_email(app_row.get("email") or ""),
        "phone_masked": _mask_phone(app_row.get("phone") or ""),
    }


async def _sync_activated_partner_downstream(partner_id: str, app_row: Dict[str, Any]) -> Dict[str, Any]:
    """Create partner invitation, Central Org + membership, and push to EduSHAMIIT Edge."""
    email = (app_row.get("email") or "").strip().lower()
    owner_name = (app_row.get("authorized_representative") or app_row.get("full_name") or app_row.get("legal_business_name") or "Partner").strip()
    company_name = (app_row.get("legal_business_name") or app_row.get("full_name") or "EduSHAMIIT Partner").strip()
    invite_token = None

    if email and "@" in email:
        invite_token = secrets.token_urlsafe(24)
        await exec_sql(
            """
            INSERT INTO public.partner_invitations (partner_id, email, full_name, phone, token_hash, expires_at)
            VALUES (%s::uuid, %s, %s, %s, %s, NOW() + INTERVAL '7 days');
            """,
            (partner_id, email, owner_name, (app_row.get("phone") or "").strip(), hashlib.sha256(invite_token.encode()).hexdigest()),
            fetch=False,
        )
        try:
            from app.middleware.auth import get_central_login_url
            activate_url = get_central_login_url(f"/partner/activate?token={invite_token}")
            await _notify_applicant(
                email=email,
                phone=app_row.get("phone"),
                subject=f"Partner Account Activated — {company_name}",
                message=f"Congratulations! Your EduSHAMIIT Partner Account is now ACTIVE. Activate your Partner Portal login here: {activate_url}",
                app_code=str(app_row.get("application_code") or ""),
            )
        except Exception:
            pass

    try:
        from app.services.central_identity_service import ensure_central_identity_membership, ensure_central_org
        await ensure_central_org(
            org_id=partner_id,
            name=company_name,
            code=str(app_row.get("partner_code") or partner_id[:8]),
            org_type="PARTNER",
            app_code="edushamiit_partners",
            parent_org_id=settings.SHAMIIT_HQ_INSTITUTE_ID,
            root_partner_id=partner_id,
            status="active",
            primary_domain="",
            owner_email=email,
            owner_name=owner_name,
        )
        if email and "@" in email:
            await ensure_central_identity_membership(
                email=email,
                org_id=partner_id,
                role_code="platform_owner",
                portal_scope="partner",
                app_code="edushamiit_partners",
                full_name=owner_name,
                phone=(app_row.get("phone") or "").strip(),
                source_stack="master",
                is_primary=True,
            )
    except Exception as exc:
        logger.debug("[partner_activate] central identity sync warning: %s", exc)

    try:
        from app.platform.institutes import _sync_partner_owner_and_federated_edge
        await _sync_partner_owner_and_federated_edge(
            institute_id=partner_id,
            old_owner_email=email,
            new_owner_email=email,
            owner_name=owner_name,
            owner_password=None,
            company_name=company_name,
            custom_domain="",
            branding={"application_code": app_row.get("application_code")},
        )
    except Exception as exc:
        logger.debug("[partner_activate] edge sync warning: %s", exc)

    return {"invite_token": invite_token}


# ---------------------------------------------------------------------------
# Pydantic Models — Public Onboarding
# ---------------------------------------------------------------------------
class ApplicationCreateRequest(BaseModel):
    registration_type: str = "individual"
    email: Optional[str] = None
    phone: Optional[str] = None
    application_code: Optional[str] = None


class PersonalDetailsRequest(BaseModel):
    registration_type: str
    draft_save: bool = False
    full_name: Optional[str] = ""
    date_of_birth: Optional[str] = ""
    gender: Optional[str] = ""
    father_or_spouse_name: Optional[str] = ""
    legal_business_name: Optional[str] = ""
    business_type: Optional[str] = ""
    authorized_representative: Optional[str] = ""
    business_registration_number: Optional[str] = ""
    gstin: Optional[str] = ""
    email: str = ""
    phone: str = ""
    address: Optional[str] = ""
    country: str = "India"
    state: Optional[str] = ""
    district: Optional[str] = ""
    city: Optional[str] = ""
    pincode: Optional[str] = ""
    pan_number: Optional[str] = ""
    aadhaar_number: Optional[str] = ""
    declarations_accepted: bool = False
    terms_accepted: bool = False


class SendOtpRequest(BaseModel):
    application_id: str
    channel: str  # email | mobile
    target_value: str


class VerifyOtpRequest(BaseModel):
    application_id: str
    channel: str  # email | mobile
    otp_code: str


class ResumeOtpVerifyRequest(BaseModel):
    otp_code: str


class FinancialDetailsRequest(BaseModel):
    earning_type: str
    annual_income_range: Optional[str] = ""
    annual_turnover_range: Optional[str] = ""
    business_category: Optional[str] = ""
    business_experience: Optional[str] = ""
    investment_budget: str
    funding_type: str  # self_funded | loan


class ZoneCheckRequest(BaseModel):
    application_id: Optional[str] = None
    wants_dedicated_zone: bool = True
    zone_type: str = "domestic"
    country: str = "India"
    state: str = ""
    district: str = ""
    city: str = ""
    pincode: str = ""
    coverage_radius_km: int = 50


class ZoneSelectRequest(ZoneCheckRequest):
    zone_id: Optional[str] = None


class PlanSelectRequest(BaseModel):
    application_id: str
    plan_code: str


class PaymentInitiateRequest(BaseModel):
    application_id: str
    payment_method: str = "upi"  # upi | card | netbanking | razorpay | zoho_payments | smart_collect
    gateway_provider: Optional[str] = None  # AUTO | RAZORPAY | ZOHO_PAYMENTS


class PaymentVerifyRequest(BaseModel):
    application_id: str
    payment_id: str
    gateway_provider: Optional[str] = None
    gateway_order_id: Optional[str] = None
    payments_session_id: Optional[str] = None
    gateway_payment_id: Optional[str] = None
    gateway_signature: Optional[str] = None
    upi_reference: Optional[str] = None


class LoanSubmitRequest(BaseModel):
    application_id: str
    requested_financing_amount: Optional[float] = None
    notes: Optional[str] = None


# ---------------------------------------------------------------------------
# Pydantic Models — Admin Governance
# ---------------------------------------------------------------------------
class AdminApplicationReviewRequest(BaseModel):
    action: str  # assign_reviewer | request_info | approve | reject | note
    reviewer_id: Optional[str] = None
    public_comment: Optional[str] = None
    internal_notes: Optional[str] = None
    missing_items: Optional[List[str]] = None


class AdminKycDecisionRequest(BaseModel):
    action: str  # approve | reject | request_document | mark_pending
    public_notes: Optional[str] = None
    reviewer_notes: Optional[str] = None


class AdminLoanDecisionRequest(BaseModel):
    action: str  # assign_reviewer | under_review | request_documents | approve | reject
    finance_reviewer_id: Optional[str] = None
    public_comment: Optional[str] = None
    internal_comment: Optional[str] = None


class AdminZoneUpsertRequest(BaseModel):
    zone_id: Optional[str] = None
    zone_code: str
    zone_name: str
    zone_type: str = "domestic"
    country: str = "India"
    state: str = ""
    district: str = ""
    city: str = ""
    pincode: str = ""
    coverage_radius_km: int = 50
    is_exclusive: bool = True
    is_active: bool = True
    availability_status: str = "available"
    zone_surcharge: float = 0.0
    restrictions: str = ""
    assigned_partner_id: Optional[str] = None
    override_reason: Optional[str] = None


class AdminPlanUpsertRequest(BaseModel):
    code: str
    name: str
    description: str = ""
    plan_tier: str = "standard"
    one_time_fee: float = 99000.0
    monthly_fee: float = 4999.0
    annual_fee: float = 49990.0
    tax_rate_pct: float = 18.0
    default_revenue_share_pct: float = 15.0
    max_institutes: int = 25
    max_students: int = 15000
    supports_dedicated_zone: bool = True
    exclusive_zone_eligible: bool = True
    support_level: str = "Priority Support"
    training_entitlement: str = "Partner Academy"
    product_access: List[str] = ["edushamiit_erp"]
    benefits: List[str] = []
    limits_json: Dict[str, Any] = {}
    is_recommended: bool = False
    is_active: bool = True
    change_summary: str = "Updated by admin"


class AdminPaymentReconcileRequest(BaseModel):
    action: str  # verify | fail | refund | partial_refund
    reference: Optional[str] = None
    refund_amount: Optional[float] = None
    reason: Optional[str] = None


# ===========================================================================
# 1. PUBLIC & SELF-SERVE ONBOARDING ENDPOINTS (/api/v1/partners/*)
# ===========================================================================
@router.get("/api/v1/partners/public/program")
async def get_public_partner_program():
    plans = await exec_sql(
        """
        SELECT id::text, code, name, description, program_code, plan_tier,
               COALESCE(NULLIF(one_time_fee, 0), annual_fee)::float8 AS one_time_fee,
               monthly_fee::float8, annual_fee::float8, tax_rate_pct::float8,
               default_revenue_share_pct::float8 AS revenue_share_pct,
               max_institutes, max_students, supports_dedicated_zone, exclusive_zone_eligible,
               support_level, training_entitlement, product_access, benefits, features,
               limits_json, version_number, is_recommended, sort_order
        FROM public.partner_plans
        WHERE is_active = TRUE AND COALESCE(program_code, 'edushamiit') = 'edushamiit'
        ORDER BY sort_order ASC, one_time_fee ASC;
        """
    )
    program_cfg = await _get_cfg("program_content")
    financial_cfg = await _get_cfg("financial_criteria")
    prereq_cfg = await _get_cfg("activation_prerequisites")
    zones = await exec_sql(
        """
        SELECT id::text, zone_code, zone_name, zone_type, country, state, district, city, pincode,
               coverage_radius_km, is_exclusive, availability_status, zone_surcharge::float8
        FROM public.partner_zones
        WHERE is_active = TRUE
        ORDER BY zone_type, country, state, zone_name;
        """
    )
    lookup_keys = (
        "GENDER",
        "PARTNER_BUSINESS_TYPE",
        "INDIA_STATE",
        "PARTNER_COUNTRY",
        "PARTNER_SALARY_RANGE",
        "PARTNER_TURNOVER_RANGE",
        "PARTNER_INVESTMENT_BUDGET",
        "PARTNER_BUSINESS_CATEGORY",
        "PARTNER_EXPERIENCE",
        "PARTNER_COVERAGE_RADIUS",
        "PARTNER_REG_TYPE",
        "PARTNER_FUNDING_TYPE",
        "PARTNER_ZONE_TYPE",
    )
    lookup_rows = await exec_sql(
        """
        SELECT UPPER(k.key_code) AS key_code,
               v.id::text AS id,
               v.value_code AS code,
               v.value_name AS label,
               COALESCE(v.description, '') AS description,
               COALESCE(v.sort_order, 10) AS sort_order
        FROM public.platform_lookup_keys k
        JOIN public.platform_lookup_values v ON v.lookup_key_id = k.id
        WHERE UPPER(k.key_code) = ANY(%s)
          AND k.deleted_at IS NULL
          AND v.deleted_at IS NULL
          AND UPPER(COALESCE(k.status, 'ACTIVE')) = 'ACTIVE'
          AND UPPER(COALESCE(v.status, 'ACTIVE')) = 'ACTIVE'
        ORDER BY UPPER(k.key_code) ASC, COALESCE(v.sort_order, 10) ASC, v.value_name ASC;
        """,
        (list(lookup_keys),),
    )
    lookups: Dict[str, List[Dict[str, Any]]] = {k: [] for k in lookup_keys}
    for lr in lookup_rows or []:
        kc = str(lr.get("key_code") or "").upper()
        if kc in lookups:
            lookups[kc].append({
                "id": lr.get("id") or "",
                "code": lr.get("code") or "",
                "label": lr.get("label") or "",
                "description": lr.get("description") or "",
                "sort_order": int(lr.get("sort_order") or 10),
            })

    from app.services.payment_gateway_orchestrator import get_gateway_runtime_overview
    gw_overview = await get_gateway_runtime_overview(refresh_vault=True)
    return {
        "success": True,
        "data": {
            "plans": plans,
            "zones": zones,
            "program": program_cfg,
            "financial_criteria": financial_cfg,
            "lookups": lookups,
            "support": {
                "phone": prereq_cfg.get("support_phone", "+91 98765 43210"),
                "email": prereq_cfg.get("support_email", "partners@edushamiit.com"),
                "loan_sla": prereq_cfg.get("loan_sla_estimate", "2 - 5 business days"),
                "gst_rate_pct": float(prereq_cfg.get("gst_rate_pct", 18.0)),
                "upi_vpa": prereq_cfg.get("upi_vpa", "edushamiit.partner@upi"),
                "razorpay_enabled": bool(gw_overview["razorpay_configured"]),
                "zoho_enabled": bool(gw_overview["zoho_configured"]),
                "zoho_domain": gw_overview["zoho_domain"],
                "payment_gateways": {
                    "active_primary": gw_overview["active_primary"],
                    "priority_order": gw_overview["priority_order"],
                    "failover_enabled": gw_overview["failover_enabled"],
                    "allow_customer_gateway_choice": gw_overview["allow_customer_gateway_choice"],
                    "ordered_gateways": [
                        {
                            "provider": g["provider"],
                            "label": g["label"],
                            "enabled": g["enabled"],
                            "priority": g["priority"],
                            "configured": g["configured"],
                            "mode": g.get("mode", "test"),
                        }
                        for g in gw_overview["ordered_gateways"]
                    ],
                },
            },
        },
    }


@router.post("/api/v1/partners/applications")
async def create_or_resume_partner_application(body: ApplicationCreateRequest):
    reg_type = (body.registration_type or "individual").strip().lower()
    if reg_type not in ("individual", "business"):
        raise HTTPException(status_code=400, detail="registration_type must be individual or business")

    if body.application_code:
        existing = await exec_one(
            "SELECT id::text, application_code, status, current_step FROM public.partner_applications WHERE UPPER(application_code) = UPPER(%s) AND deleted_at IS NULL;",
            (body.application_code.strip(),),
        )
        if existing:
            return {"success": True, "data": existing, "resumed": True}

    year = datetime.now(timezone.utc).year
    app_code = f"ESH-{year}-{secrets.token_hex(2).upper()}{int(datetime.now().timestamp()) % 100:02d}"
    resume_tok = secrets.token_urlsafe(24)

    created = await exec_one(
        """
        INSERT INTO public.partner_applications (
            application_code, registration_type, status, current_step, resume_token_hash, email, phone
        ) VALUES (%s, %s, 'DRAFT', 1, %s, %s, %s)
        RETURNING id::text, application_code, registration_type, status, current_step, created_at;
        """,
        (app_code, reg_type, _hash_secret(resume_tok), (body.email or "").strip().lower(), (body.phone or "").strip()),
    )
    await exec_sql(
        """
        INSERT INTO public.partner_status_history
            (application_id, previous_status, new_status, actor_email, actor_role, reason, is_public)
        VALUES (%s::uuid, '', 'DRAFT', %s, 'applicant', 'Partner onboarding draft initialized.', TRUE);
        """,
        (created["id"], (body.email or "applicant").strip().lower()),
        fetch=False,
    )
    return {"success": True, "data": {**created, "resume_token": resume_tok}}


@router.get("/api/v1/partners/applications/{app_id}")
async def get_partner_application_progress(
    app_id: str,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
    token: Optional[str] = Query(None),
):
    row = await _authorize_applicant_access(app_id, x_onboarding_token or token)
    kyc = await exec_one(
        "SELECT id::text, pan_masked, pan_verified, aadhaar_last4, aadhaar_verified, gstin, gst_verified, verification_status, public_notes FROM public.partner_kyc_records WHERE application_id = %s::uuid;",
        (app_id,),
    )
    docs = await exec_sql(
        "SELECT id::text, document_type, file_name, mime_type, file_size_bytes, review_status, reviewer_notes, created_at FROM public.partner_documents WHERE application_id = %s::uuid ORDER BY created_at DESC;",
        (app_id,),
    )
    loan = await exec_one(
        "SELECT id::text, loan_reference, status, public_comments, submitted_at, decided_at FROM public.partner_loan_applications WHERE application_id = %s::uuid;",
        (app_id,),
    )
    pay = await exec_one(
        "SELECT id::text, transaction_ref, total_amount::float8, status, payment_method, paid_at FROM public.partner_payments WHERE application_id = %s::uuid ORDER BY created_at DESC LIMIT 1;",
        (app_id,),
    )
    history = await exec_sql(
        "SELECT previous_status, new_status, reason, created_at FROM public.partner_status_history WHERE application_id = %s::uuid AND is_public = TRUE ORDER BY created_at DESC LIMIT 20;",
        (app_id,),
    )
    return {
        "success": True,
        "data": {
            "application": _sanitize_public_app(row),
            "kyc": kyc,
            "documents": docs,
            "loan": loan,
            "latest_payment": pay,
            "history": history,
            "progress": _compute_application_progress(row, kyc_row=kyc, loan_row=loan, pay_row=pay),
        },
    }


@router.put("/api/v1/partners/applications/{app_id}/personal-details")
async def save_partner_personal_and_kyc_details(
    app_id: str,
    body: PersonalDetailsRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(app_id, x_onboarding_token)
    reg_type = body.registration_type.strip().lower()
    if reg_type not in ("individual", "business"):
        raise HTTPException(status_code=400, detail="registration_type must be individual or business")

    email = (body.email or "").strip().lower()
    phone_raw = (body.phone or "").strip()
    phone_digits = re.sub(r"\D+", "", phone_raw)
    if not body.draft_save or email:
        if not _EMAIL_RE.match(email):
            raise HTTPException(status_code=400, detail="Valid email address is required")
    if not body.draft_save or phone_digits:
        if len(phone_digits) < 10:
            raise HTTPException(status_code=400, detail="Valid 10+ digit phone number is required")

    if not body.draft_save:
        if reg_type == "individual":
            if not (body.full_name or "").strip():
                raise HTTPException(status_code=400, detail="Full name is required for Individual partners")
        else:
            if not (body.legal_business_name or "").strip() or not (body.authorized_representative or "").strip():
                raise HTTPException(status_code=400, detail="Legal business name and authorized representative are required for Business partners")
        if not (body.address or "").strip() or not (body.state or "").strip() or not (body.pincode or "").strip():
            raise HTTPException(status_code=400, detail="Complete address, state, and pincode are required")

    pan = re.sub(r"\s+", "", (body.pan_number or "").upper())
    existing_pan_masked = (curr.get("pan_masked") or "").strip()
    pan_masked = existing_pan_masked
    pan_hash = ""
    if pan:
        if not _PAN_RE.match(pan):
            raise HTTPException(status_code=400, detail="Invalid PAN format (expected e.g. ABCDE1234F)")
        pan_masked = _mask_pan(pan)
        pan_hash = _hash_secret(pan)
    elif not body.draft_save and not existing_pan_masked:
        raise HTTPException(status_code=400, detail="Invalid PAN format (expected e.g. ABCDE1234F)")

    aadhaar_clean = re.sub(r"\D+", "", body.aadhaar_number or "")
    aadhaar_last4 = (curr.get("aadhaar_last4") or "").strip()
    if aadhaar_clean:
        if not _AADHAAR_RE.match(aadhaar_clean):
            raise HTTPException(status_code=400, detail="Valid 12-digit Aadhaar number is required for KYC verification")
        aadhaar_last4 = aadhaar_clean[-4:]
    elif not body.draft_save and reg_type == "individual" and not aadhaar_last4:
        raise HTTPException(status_code=400, detail="Valid 12-digit Aadhaar number is required for KYC verification")

    gstin = re.sub(r"\s+", "", (body.gstin or "").upper())
    if gstin and not _GSTIN_RE.match(gstin):
        raise HTTPException(status_code=400, detail="Invalid 15-character GSTIN format")

    if not body.draft_save and not (body.declarations_accepted and body.terms_accepted):
        raise HTTPException(status_code=400, detail="You must accept the declarations and Partner Terms & Conditions")

    email_changed = bool(email) and email != (curr.get("email") or "").strip().lower()
    phone_changed = bool(phone_raw) and phone_raw != (curr.get("phone") or "").strip()
    email_verified = False if email_changed else bool(curr.get("email_verified"))
    phone_verified = False if phone_changed else bool(curr.get("phone_verified"))

    aadhaar_token_ref = f"KYC-ADH-{uuid.uuid4().hex[:12].upper()}"
    name_ok = bool((body.full_name or "").strip()) if reg_type == "individual" else bool((body.legal_business_name or "").strip() and (body.authorized_representative or "").strip())
    addr_ok = bool((body.address or "").strip() and (body.state or "").strip() and (body.pincode or "").strip())
    kyc_ok = bool(pan_masked) and (True if reg_type == "business" else bool(aadhaar_last4))
    consent_ok = bool(body.declarations_accepted and body.terms_accepted)
    step1_ready_for_step2 = name_ok and addr_ok and kyc_ok and consent_ok and email_verified and phone_verified
    target_step = 2 if step1_ready_for_step2 else 1

    await exec_sql(
        """
        UPDATE public.partner_applications
        SET registration_type = %s,
            full_name = %s,
            date_of_birth = %s,
            gender = %s,
            father_or_spouse_name = %s,
            legal_business_name = %s,
            business_type = %s,
            authorized_representative = %s,
            business_registration_number = %s,
            gstin = %s,
            email = COALESCE(NULLIF(%s, ''), email),
            phone = COALESCE(NULLIF(%s, ''), phone),
            email_verified = %s,
            phone_verified = %s,
            address = %s,
            country = %s,
            state = %s,
            district = %s,
            city = %s,
            pincode = %s,
            pan_masked = COALESCE(NULLIF(%s, ''), pan_masked),
            aadhaar_last4 = COALESCE(NULLIF(%s, ''), aadhaar_last4),
            declarations_accepted = %s,
            terms_accepted = %s,
            consent_timestamp = CASE WHEN %s THEN COALESCE(consent_timestamp, NOW()) ELSE consent_timestamp END,
            current_step = GREATEST(COALESCE(current_step, 1), %s),
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (
            reg_type,
            (body.full_name or "").strip(),
            (body.date_of_birth or "").strip(),
            (body.gender or "").strip(),
            (body.father_or_spouse_name or "").strip(),
            (body.legal_business_name or "").strip(),
            (body.business_type or "").strip(),
            (body.authorized_representative or "").strip(),
            (body.business_registration_number or "").strip(),
            gstin,
            email,
            phone_raw,
            email_verified,
            phone_verified,
            (body.address or "").strip(),
            (body.country or "").strip() or "India",
            (body.state or "").strip(),
            (body.district or "").strip(),
            (body.city or "").strip(),
            (body.pincode or "").strip(),
            pan_masked,
            aadhaar_last4,
            bool(body.declarations_accepted),
            bool(body.terms_accepted),
            consent_ok,
            target_step,
            app_id,
        ),
        fetch=False,
    )

    aadhaar_hash = _hash_secret(aadhaar_clean) if aadhaar_clean else ""
    if pan_masked or aadhaar_last4 or gstin:
        await exec_sql(
            """
            INSERT INTO public.partner_kyc_records (
                application_id, registration_type, pan_masked, pan_hash, pan_verified,
                aadhaar_last4, aadhaar_hash, aadhaar_token_ref, aadhaar_verified,
                gstin, gst_verified, business_reg_number, verification_status
            ) VALUES (
                %s::uuid, %s, %s, %s, %s,
                %s, COALESCE(NULLIF(%s, ''), ''), %s, %s,
                %s, %s, %s, %s
            )
            ON CONFLICT (application_id) DO UPDATE SET
                registration_type = EXCLUDED.registration_type,
                pan_masked = COALESCE(NULLIF(EXCLUDED.pan_masked, ''), public.partner_kyc_records.pan_masked),
                pan_hash = COALESCE(NULLIF(EXCLUDED.pan_hash, ''), public.partner_kyc_records.pan_hash),
                pan_verified = (COALESCE(NULLIF(EXCLUDED.pan_masked, ''), public.partner_kyc_records.pan_masked) <> ''),
                aadhaar_last4 = COALESCE(NULLIF(EXCLUDED.aadhaar_last4, ''), public.partner_kyc_records.aadhaar_last4),
                aadhaar_hash = COALESCE(NULLIF(EXCLUDED.aadhaar_hash, ''), public.partner_kyc_records.aadhaar_hash),
                gstin = EXCLUDED.gstin,
                gst_verified = EXCLUDED.gst_verified,
                business_reg_number = EXCLUDED.business_reg_number,
                verification_status = CASE WHEN %s THEN 'under_review' ELSE public.partner_kyc_records.verification_status END,
                updated_at = NOW();
            """,
            (
                app_id, reg_type, pan_masked, pan_hash, bool(pan_masked),
                aadhaar_last4, aadhaar_hash, aadhaar_token_ref, bool(aadhaar_last4),
                gstin, bool(gstin), (body.business_registration_number or "").strip(),
                "under_review" if kyc_ok else "pending",
                kyc_ok,
            ),
            fetch=False,
        )

    if email_verified and phone_verified:
        next_status = "FINANCIAL_DETAILS_PENDING" if kyc_ok else "KYC_PENDING"
    elif email_verified:
        next_status = "PHONE_VERIFICATION_PENDING"
    elif email:
        next_status = "EMAIL_VERIFICATION_PENDING"
    else:
        next_status = "DRAFT"

    if curr["status"] in ("DRAFT", "EMAIL_VERIFICATION_PENDING", "PHONE_VERIFICATION_PENDING", "KYC_PENDING", "KYC_REJECTED"):
        if next_status != curr["status"]:
            await _transition_app_status(
                app_id=app_id,
                new_status=next_status,
                actor_email=email or (curr.get("email") or "applicant"),
                actor_role="applicant",
                reason="Partial onboarding draft saved." if body.draft_save else "Personal/Business and tokenized KYC details saved.",
            )

    if not body.draft_save:
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
            permission_keys=("partner.application.view", "partner.kyc.verify"),
            title=f"New Partner Onboarding: {body.legal_business_name or body.full_name}",
            message=f"Application {curr['application_code']} ({reg_type}) submitted Step 1 KYC details.",
            notif_type="partner_onboarded",
            category="Partners",
            priority="normal",
            reference_id=app_id,
            reference_type="partner",
            action_url=f"/platform/partners/hub?tab=1&app_id={app_id}",
        )

    updated = await exec_one(
        "SELECT *, id::text AS id_str FROM public.partner_applications WHERE id = %s::uuid;",
        (app_id,),
    )
    prog = _compute_application_progress(updated or {})
    return {
        "success": True,
        "data": {
            "id": (updated or {}).get("id_str") or app_id,
            "application_code": (updated or {}).get("application_code"),
            "status": (updated or {}).get("status"),
            "email_verified": bool((updated or {}).get("email_verified")),
            "phone_verified": bool((updated or {}).get("phone_verified")),
            "kyc_status": (updated or {}).get("kyc_status"),
            "current_step": int((updated or {}).get("current_step") or 1),
            "progress": prog,
        },
    }


@router.post("/api/v1/partners/verification/send-otp")
async def send_onboarding_otp(
    body: SendOtpRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    ch = body.channel.strip().lower()
    if ch not in ("email", "mobile"):
        raise HTTPException(status_code=400, detail="channel must be 'email' or 'mobile'")

    target = body.target_value.strip()
    if ch == "email" and not _EMAIL_RE.match(target.lower()):
        raise HTTPException(status_code=400, detail="Enter a valid email address")
    if ch == "mobile" and len(re.sub(r"\D+", "", target)) < 10:
        raise HTTPException(status_code=400, detail="Enter a valid 10+ digit mobile number")

    # Resend cooldown check (30 seconds)
    recent = await exec_one(
        """
        SELECT created_at FROM public.partner_onboarding_otps
        WHERE application_id = %s::uuid AND channel = %s
          AND COALESCE(target_value, '') NOT LIKE 'resume:%%'
        ORDER BY created_at DESC LIMIT 1;
        """,
        (body.application_id, ch),
    )
    if recent and recent.get("created_at"):
        elapsed = (datetime.now(timezone.utc) - recent["created_at"]).total_seconds()
        if elapsed < 25:
            raise HTTPException(status_code=429, detail=f"Please wait {int(25 - elapsed)}s before requesting a new OTP")

    code = f"{secrets.randbelow(900000) + 100000}"
    await exec_sql(
        """
        UPDATE public.partner_onboarding_otps SET status = 'expired'
        WHERE application_id = %s::uuid AND channel = %s
          AND COALESCE(target_value, '') NOT LIKE 'resume:%%' AND status = 'pending';
        """,
        (body.application_id, ch),
        fetch=False,
    )
    await exec_sql(
        """
        INSERT INTO public.partner_onboarding_otps (application_id, channel, target_value, otp_hash, expires_at)
        VALUES (%s::uuid, %s, %s, %s, NOW() + INTERVAL '10 minutes');
        """,
        (body.application_id, ch, target, _hash_secret(code)),
        fetch=False,
    )

    email_fallback_sent = False
    fallback_email_masked = ""
    if ch == "email":
        await exec_sql("UPDATE public.partner_applications SET email = %s WHERE id = %s::uuid;", (target.lower(), body.application_id), fetch=False)
        await _notify_applicant(
            email=target,
            phone=None,
            subject="EduSHAMIIT Partner Verification OTP",
            message=f"Your Email verification OTP is {code}. Valid for 10 minutes. Do not share this code.",
            app_code=curr["application_code"],
        )
    else:
        await exec_sql("UPDATE public.partner_applications SET phone = %s WHERE id = %s::uuid;", (target, body.application_id), fetch=False)
        channels = await _notify_applicant(
            email=None,
            phone=target,
            subject="EduSHAMIIT Partner Mobile OTP",
            message=f"Your Mobile verification OTP is {code}. Valid for 10 minutes.",
            app_code=curr["application_code"],
        )
        fallback_email = (curr.get("email") or "").strip().lower()
        if not channels.get("whatsapp") and fallback_email and "@" in fallback_email:
            em_ch = await _notify_applicant(
                email=fallback_email,
                phone=None,
                subject="EduSHAMIIT Partner Mobile Verification Code",
                message=f"Your Mobile verification code for {target} is {code} (delivered to your registered email while SMS/WhatsApp dispatch is offline). Valid for 10 minutes.",
                app_code=curr["application_code"],
            )
            if em_ch.get("email"):
                email_fallback_sent = True
                fallback_email_masked = _mask_email(fallback_email)

    resp_msg = (
        "Verification OTP dispatched to your email."
        if ch == "email"
        else (
            f"Mobile verification code also sent to {fallback_email_masked} for immediate verification."
            if email_fallback_sent
            else "Verification OTP dispatched to your mobile number."
        )
    )
    return {
        "success": True,
        "message": resp_msg,
        "data": {
            "channel": ch,
            "masked_target": _mask_email(target) if ch == "email" else _mask_phone(target),
            "expires_in_seconds": 600,
            "cooldown_seconds": 30,
            "email_fallback_sent": email_fallback_sent,
            "fallback_email_masked": fallback_email_masked,
        },
    }


@router.post("/api/v1/partners/verification/verify-otp")
async def verify_onboarding_otp(
    body: VerifyOtpRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    ch = body.channel.strip().lower()
    if ch not in ("email", "mobile"):
        raise HTTPException(status_code=400, detail="channel must be 'email' or 'mobile'")

    otp_row = await exec_one(
        """
        SELECT id::text, otp_hash, attempts, max_attempts, expires_at, status
        FROM public.partner_onboarding_otps
        WHERE application_id = %s::uuid AND channel = %s
          AND COALESCE(target_value, '') NOT LIKE 'resume:%%' AND status = 'pending'
        ORDER BY created_at DESC LIMIT 1;
        """,
        (body.application_id, ch),
    )
    if not otp_row:
        raise HTTPException(status_code=400, detail="No active OTP challenge found. Please request a new OTP.")
    if otp_row["expires_at"] < datetime.now(timezone.utc):
        await exec_sql("UPDATE public.partner_onboarding_otps SET status = 'expired' WHERE id = %s::uuid;", (otp_row["id"],), fetch=False)
        raise HTTPException(status_code=400, detail="OTP has expired. Request a new one.")

    if not hmac.compare_digest(otp_row["otp_hash"], _hash_secret(body.otp_code.strip())):
        next_att = int(otp_row["attempts"]) + 1
        max_att = int(otp_row["max_attempts"] or 5)
        new_stat = "locked" if next_att >= max_att else "pending"
        await exec_sql(
            "UPDATE public.partner_onboarding_otps SET attempts = %s, status = %s WHERE id = %s::uuid;",
            (next_att, new_stat, otp_row["id"]),
            fetch=False,
        )
        if new_stat == "locked":
            raise HTTPException(status_code=429, detail="Maximum OTP attempts exceeded. Please request a fresh OTP.")
        raise HTTPException(status_code=400, detail=f"Invalid OTP code. {max_att - next_att} attempts remaining.")

    await exec_sql(
        "UPDATE public.partner_onboarding_otps SET status = 'verified', verified_at = NOW() WHERE id = %s::uuid;",
        (otp_row["id"],),
        fetch=False,
    )
    col = "email_verified" if ch == "email" else "phone_verified"
    await exec_sql(
        f"UPDATE public.partner_applications SET {col} = TRUE, updated_at = NOW() WHERE id = %s::uuid;",
        (body.application_id,),
        fetch=False,
    )

    refreshed = await exec_one(
        "SELECT email_verified, phone_verified, pan_masked, status FROM public.partner_applications WHERE id = %s::uuid;",
        (body.application_id,),
    )
    if refreshed:
        both = bool(refreshed["email_verified"]) and bool(refreshed["phone_verified"])
        kyc_exists = await exec_one(
            "SELECT id FROM public.partner_kyc_records WHERE application_id = %s::uuid LIMIT 1;",
            (body.application_id,),
        )
        kyc_ready = bool(kyc_exists) or bool((refreshed.get("pan_masked") or "").strip())
        if both and kyc_ready:
            await exec_sql(
                "UPDATE public.partner_applications SET current_step = GREATEST(COALESCE(current_step, 1), 2), updated_at = NOW() WHERE id = %s::uuid;",
                (body.application_id,),
                fetch=False,
            )
        if curr["status"] in ("DRAFT", "EMAIL_VERIFICATION_PENDING", "PHONE_VERIFICATION_PENDING"):
            if both:
                next_st = "FINANCIAL_DETAILS_PENDING" if kyc_ready else "KYC_PENDING"
            else:
                next_st = "PHONE_VERIFICATION_PENDING" if refreshed["email_verified"] else "EMAIL_VERIFICATION_PENDING"
            await _transition_app_status(
                app_id=body.application_id,
                new_status=next_st,
                actor_email=curr["email"] or "applicant",
                actor_role="applicant",
                reason=f"{ch.title()} OTP verified.",
            )

    return {
        "success": True,
        "data": {
            "channel": ch,
            "verified": True,
            "email_verified": bool((refreshed or {}).get("email_verified")),
            "phone_verified": bool((refreshed or {}).get("phone_verified")),
        },
    }


@router.post("/api/v1/partners/applications/{app_id}/documents")
async def upload_partner_onboarding_document(
    app_id: str,
    file: UploadFile = File(...),
    document_type: str = Form("kyc_document"),
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(app_id, x_onboarding_token)
    raw_name = file.filename or "document.pdf"
    ext = os.path.splitext(raw_name.lower())[1]
    if ext not in _ALLOWED_DOC_EXTS:
        raise HTTPException(status_code=400, detail="Unsupported document type. Upload PDF, PNG, JPG, or WEBP.")

    data = await file.read()
    if not data or len(data) > _MAX_DOC_BYTES:
        raise HTTPException(status_code=400, detail="File must be non-empty and under 10 MB.")

    safe_name = re.sub(r"[^a-zA-Z0-9._-]+", "_", raw_name)[:100] or "doc.pdf"
    obj_path = f"partner_onboarding/{app_id}/{uuid.uuid4().hex}_{safe_name}"
    content_type = file.content_type or "application/pdf"

    try:
        await storage_upload_object("master-assets", obj_path, data, content_type)
    except Exception as exc:
        logger.warning("[partner_doc_upload] Storage fallback notice: %s", exc)

    doc_row = await exec_one(
        """
        INSERT INTO public.partner_documents
            (application_id, document_type, file_name, mime_type, file_size_bytes, storage_bucket, storage_path, review_status)
        VALUES (%s::uuid, %s, %s, %s, %s, 'master-assets', %s, 'pending')
        RETURNING id::text, document_type, file_name, mime_type, file_size_bytes, review_status, created_at;
        """,
        (app_id, document_type.strip(), safe_name, content_type, len(data), obj_path),
    )

    if curr["status"] == "LOAN_DOCUMENTS_REQUIRED":
        await _transition_app_status(
            app_id=app_id,
            new_status="LOAN_UNDER_REVIEW",
            actor_email=curr["email"] or "applicant",
            actor_role="applicant",
            reason=f"Applicant uploaded requested document: {safe_name}",
        )
        await exec_sql(
            "UPDATE public.partner_loan_applications SET status = 'UNDER_REVIEW', updated_at = NOW() WHERE application_id = %s::uuid;",
            (app_id,),
            fetch=False,
        )
    elif curr["status"] == "KYC_REJECTED":
        await _transition_app_status(
            app_id=app_id,
            new_status="KYC_UNDER_REVIEW",
            actor_email=curr["email"] or "applicant",
            actor_role="applicant",
            reason=f"Applicant uploaded updated KYC document: {safe_name}",
        )

    await emit_company_usecase_notifications(
        topic="partner_lifecycle_approvals",
        role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "PLATFORM_SUPPORT"),
        permission_keys=("partner.kyc.verify", "partner.loan.review"),
        title=f"Document Uploaded: {curr['application_code']}",
        message=f"Applicant uploaded {document_type}: {safe_name}",
        notif_type="partner_document_uploaded",
        category="Partners",
        priority="normal",
        reference_id=app_id,
        reference_type="partner",
        action_url=f"/platform/partners/hub?tab=2&app_id={app_id}",
    )

    return {"success": True, "data": doc_row}


@router.put("/api/v1/partners/financial/{app_id}")
async def save_partner_financial_details(
    app_id: str,
    body: FinancialDetailsRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(app_id, x_onboarding_token)
    if not (curr.get("email_verified") and curr.get("phone_verified")):
        raise HTTPException(
            status_code=400,
            detail="Both Email OTP and Mobile OTP verification must be completed before continuing.",
        )
    funding = body.funding_type.strip().lower()
    if funding not in ("self_funded", "loan"):
        raise HTTPException(status_code=400, detail="funding_type must be 'self_funded' or 'loan'")

    await exec_sql(
        """
        UPDATE public.partner_applications
        SET earning_type = %s,
            annual_income_range = %s,
            annual_turnover_range = %s,
            business_category = %s,
            business_experience = %s,
            investment_budget = %s,
            funding_type = %s,
            current_step = GREATEST(current_step, 3),
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (
            body.earning_type.strip(),
            (body.annual_income_range or "").strip(),
            (body.annual_turnover_range or "").strip(),
            (body.business_category or "").strip(),
            (body.business_experience or "").strip(),
            body.investment_budget.strip(),
            funding,
            app_id,
        ),
        fetch=False,
    )
    if curr["status"] in ("KYC_PENDING", "FINANCIAL_DETAILS_PENDING", "EMAIL_VERIFICATION_PENDING", "PHONE_VERIFICATION_PENDING"):
        await _transition_app_status(
            app_id=app_id,
            new_status="ZONE_SELECTION_PENDING",
            actor_email=curr["email"] or "applicant",
            actor_role="applicant",
            reason=f"Financial profile saved ({funding}).",
        )
    return {"success": True, "data": {"application_id": app_id, "funding_type": funding, "current_step": 3}}


@router.get("/api/v1/partners/zones/available")
async def get_available_partner_zones(
    zone_type: Optional[str] = None,
    country: Optional[str] = None,
    state: Optional[str] = None,
):
    clauses = ["is_active = TRUE"]
    params: List[Any] = []
    if zone_type and zone_type.lower() != "all":
        clauses.append("zone_type = %s")
        params.append(zone_type.lower())
    if country:
        clauses.append("LOWER(country) = LOWER(%s)")
        params.append(country.strip())
    if state:
        clauses.append("LOWER(state) = LOWER(%s)")
        params.append(state.strip())

    rows = await exec_sql(
        f"""
        SELECT id::text, zone_code, zone_name, zone_type, country, state, district, city, pincode,
               coverage_radius_km, is_exclusive, availability_status, zone_surcharge::float8, restrictions
        FROM public.partner_zones
        WHERE {' AND '.join(clauses)}
        ORDER BY zone_type, country, state, zone_name;
        """,
        tuple(params),
    )
    return {"success": True, "data": rows}


@router.post("/api/v1/partners/zones/check")
async def check_partner_zone_availability(body: ZoneCheckRequest):
    if not body.wants_dedicated_zone:
        return {"success": True, "data": {"available": True, "zone_type": "non_dedicated", "zone_surcharge": 0.0, "is_exclusive": False}}
    res = await call_sp(
        "fn_check_partner_zone_availability",
        "%s, %s, %s, %s, %s, %s, %s::INT, %s::UUID",
        (
            body.zone_type,
            body.country,
            body.state,
            body.district,
            body.city,
            body.pincode,
            body.coverage_radius_km,
            _safe_uuid(body.application_id),
        ),
    )
    return {"success": True, "data": res or {"available": True, "zone_surcharge": 0.0}}


@router.put("/api/v1/partners/zones/select")
async def select_partner_zone(
    body: ZoneSelectRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    if not body.application_id:
        raise HTTPException(status_code=400, detail="application_id is required")
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)

    zone_id = _safe_uuid(body.zone_id)
    surcharge = 0.0
    if body.wants_dedicated_zone:
        avail = await call_sp(
            "fn_check_partner_zone_availability",
            "%s, %s, %s, %s, %s, %s, %s::INT, %s::UUID",
            (
                body.zone_type,
                body.country,
                body.state,
                body.district,
                body.city,
                body.pincode,
                body.coverage_radius_km,
                body.application_id,
            ),
        ) or {}
        if not avail.get("available"):
            raise HTTPException(status_code=409, detail=avail.get("conflict_reason") or "Selected territory is unavailable")
        zone_id = zone_id or avail.get("zone_id")
        surcharge = float(avail.get("zone_surcharge") or 0.0)
        zone_summary = (
            f"{body.state} ({body.pincode}) — {body.coverage_radius_km} km"
            if body.zone_type == "domestic" and body.pincode
            else f"{body.city or body.district or body.state}, {body.country} — {body.coverage_radius_km} km"
        ).strip(" ,—")
        eff_zone_type = body.zone_type
    else:
        eff_zone_type = "non_dedicated"
        zone_summary = "Pan-Territory (Non-Dedicated)"

    await exec_sql(
        """
        UPDATE public.partner_applications
        SET wants_dedicated_zone = %s,
            zone_type = %s,
            zone_id = %s::uuid,
            zone_country = %s,
            zone_state = %s,
            zone_district = %s,
            zone_city = %s,
            zone_pincode = %s,
            coverage_radius_km = %s,
            zone_summary = %s,
            zone_surcharge = %s,
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (
            body.wants_dedicated_zone,
            eff_zone_type,
            zone_id,
            body.country,
            body.state,
            body.district,
            body.city,
            body.pincode,
            body.coverage_radius_km,
            zone_summary,
            surcharge,
            body.application_id,
        ),
        fetch=False,
    )
    if curr["status"] in ("ZONE_SELECTION_PENDING", "FINANCIAL_DETAILS_PENDING"):
        await _transition_app_status(
            app_id=body.application_id,
            new_status="PLAN_SELECTION_PENDING",
            actor_email=curr["email"] or "applicant",
            actor_role="applicant",
            reason=f"Territory preference saved: {zone_summary}",
        )
    return {"success": True, "data": {"zone_summary": zone_summary, "zone_surcharge": surcharge, "zone_id": zone_id}}


@router.get("/api/v1/partners/plans")
async def list_public_partner_plans():
    rows = await exec_sql(
        """
        SELECT id::text, code, name, description, program_code, plan_tier,
               COALESCE(NULLIF(one_time_fee, 0), annual_fee)::float8 AS one_time_fee,
               monthly_fee::float8, annual_fee::float8, tax_rate_pct::float8,
               default_revenue_share_pct::float8 AS revenue_share_pct,
               max_institutes, max_students, supports_dedicated_zone, exclusive_zone_eligible,
               support_level, training_entitlement, product_access, benefits, features,
               limits_json, version_number, is_recommended
        FROM public.partner_plans
        WHERE is_active = TRUE AND COALESCE(program_code, 'edushamiit') = 'edushamiit'
        ORDER BY sort_order ASC, one_time_fee ASC;
        """
    )
    return {"success": True, "data": rows}


@router.put("/api/v1/partners/plans/select")
async def select_partner_plan(
    body: PlanSelectRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    pricing = await _compute_server_pricing(
        plan_code=body.plan_code,
        zone_id=curr.get("zone_id_str"),
        zone_type=curr.get("zone_type") or "domestic",
        wants_dedicated_zone=bool(curr.get("wants_dedicated_zone")),
    )
    await exec_sql(
        """
        UPDATE public.partner_applications
        SET plan_id = %s::uuid,
            plan_code = %s,
            plan_version = %s,
            base_amount = %s,
            zone_surcharge = %s,
            discount_amount = %s,
            tax_amount = %s,
            total_payable = %s,
            pricing_snapshot = %s::jsonb,
            current_step = GREATEST(current_step, 4),
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (
            pricing["plan_id"],
            pricing["plan_code"],
            pricing["plan_version"],
            pricing["base_amount"],
            pricing["zone_surcharge"],
            pricing["discount_amount"],
            pricing["tax_amount"],
            pricing["total_payable"],
            json.dumps(pricing),
            body.application_id,
        ),
        fetch=False,
    )
    target_status = "PAYMENT_PENDING" if curr.get("funding_type") == "self_funded" else "PLAN_SELECTION_PENDING"
    if curr["status"] in ("ZONE_SELECTION_PENDING", "PLAN_SELECTION_PENDING"):
        await _transition_app_status(
            app_id=body.application_id,
            new_status=target_status,
            actor_email=curr["email"] or "applicant",
            actor_role="applicant",
            reason=f"Selected plan: {pricing['plan_name']} (Total: {pricing['total_payable']})",
        )
    return {"success": True, "data": pricing}


@router.post("/api/v1/partners/payments/initiate")
async def initiate_partner_payment(
    body: PaymentInitiateRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    if not (curr.get("email_verified") and curr.get("phone_verified")):
        raise HTTPException(
            status_code=400,
            detail="Complete Email and Mobile OTP verification in Step 1 before initiating payment.",
        )
    if curr.get("funding_type") != "self_funded":
        raise HTTPException(status_code=400, detail="Only Self-Funded applications initiate payment collection")
    if not (curr.get("plan_code") or "").strip():
        raise HTTPException(status_code=400, detail="Select a partner plan before initiating payment")

    method = body.payment_method.strip().lower()
    if method not in ("upi", "card", "netbanking", "razorpay", "zoho_payments", "bank_transfer", "smart_collect"):
        raise HTTPException(status_code=400, detail="Invalid payment_method")

    pricing = await _compute_server_pricing(
        plan_code=curr["plan_code"],
        zone_id=curr.get("zone_id_str"),
        zone_type=curr.get("zone_type") or "domestic",
        wants_dedicated_zone=bool(curr.get("wants_dedicated_zone")),
    )
    prereq = await _get_cfg("activation_prerequisites")
    upi_vpa = str(prereq.get("upi_vpa") or "edushamiit.partner@upi")
    merchant_name = str(prereq.get("upi_merchant_name") or "EduSHAMIIT Partner Network")

    tx_ref = f"PAY-ESH-{datetime.now(timezone.utc).strftime('%Y%m%d%H%M%S')}-{secrets.token_hex(3).upper()}"
    idem_key = f"init:{body.application_id}:{pricing['plan_code']}:{method}:{secrets.token_hex(4)}"
    gw = _resolve_gateway_secrets()

    gateway_order_id = f"order_local_{secrets.token_hex(8)}"
    gateway_session_id: Optional[str] = None
    gateway_provider_code: str = "UPI_DIRECT"
    gateway_name = "upi_direct"
    gateway_error = None
    virtual_account: Optional[Dict[str, Any]] = None
    gateway_va_id: Optional[str] = None
    zoho_session: Optional[Dict[str, Any]] = None
    amount_paise = max(100, int(round(pricing["total_payable"] * 100)))
    applicant_name = (
        curr.get("legal_business_name")
        or curr.get("authorized_representative")
        or curr.get("full_name")
        or "Partner Applicant"
    )

    if method in ("smart_collect", "bank_transfer") and gw["razorpay_key_id"] and gw["razorpay_secret"]:
        try:
            from app.platform.subscriptions import create_razorpay_smart_collect_virtual_account
            virtual_account = await create_razorpay_smart_collect_virtual_account(
                scope="partner_onboarding",
                reference_id=body.application_id,
                amount_inr=pricing["total_payable"],
                description=f"EduSHAMIIT Partner {curr['application_code']} ({tx_ref})",
                customer_name=str(applicant_name),
                notes={
                    "application_id": body.application_id,
                    "application_code": curr["application_code"],
                    "transaction_ref": tx_ref,
                },
            )
            gateway_va_id = (virtual_account.get("gateway_va_id") or None)
            if gateway_va_id:
                gateway_name = "razorpay_smart_collect"
                gateway_provider_code = "RAZORPAY"
        except HTTPException as exc:
            gateway_error = str(exc.detail)
            logger.warning("[partner_payment] Smart Collect VA fallback notice: %s", exc.detail)
        except Exception as exc:
            gateway_error = "Razorpay Smart Collect temporarily unavailable; use direct UTR transfer."
            logger.warning("[partner_payment] Smart Collect error: %s", exc)
    else:
        preferred = body.gateway_provider
        if not preferred and method == "zoho_payments":
            preferred = "ZOHO_PAYMENTS"
        elif not preferred and method == "razorpay":
            preferred = "RAZORPAY"
        try:
            from app.services.payment_gateway_orchestrator import create_prioritized_checkout_session
            checkout = await create_prioritized_checkout_session(
                amount_inr=pricing["total_payable"],
                currency="INR",
                reference_id=tx_ref,
                description=f"EduSHAMIIT Partner {curr['application_code']} ({tx_ref})",
                notes={
                    "application_id": body.application_id,
                    "application_code": curr["application_code"],
                    "transaction_ref": tx_ref,
                },
                preferred_provider=preferred,
            )
            gateway_provider_code = str(checkout["provider"])
            if gateway_provider_code == "ZOHO_PAYMENTS":
                zoho_session = checkout
                gateway_name = "zoho_payments"
                gateway_session_id = str(checkout.get("payments_session_id") or "")
                gateway_order_id = gateway_session_id or gateway_order_id
            else:
                gateway_name = "razorpay"
                gateway_order_id = str(checkout.get("order_id") or gateway_order_id)
        except HTTPException as exc:
            gateway_error = str(exc.detail)
            logger.warning("[partner_payment] Gateway fallback to UPI/UTR notice: %s", exc.detail)
        except Exception as exc:
            gateway_error = "Online gateway temporarily unreachable; UPI fallback ready."
            logger.warning("[partner_payment] Gateway fallback notice: %s", exc)

    upi_qr = generate_upi_qr_data(
        merchant_id=(virtual_account or {}).get("vpa") or upi_vpa,
        merchant_name=merchant_name,
        amount=pricing["total_payable"],
        transaction_id=tx_ref,
    )

    pay = await exec_one(
        """
        INSERT INTO public.partner_payments (
            transaction_ref, application_id, plan_code, base_amount, zone_surcharge,
            tax_amount, discount_amount, total_amount, payment_method, gateway_name, gateway_provider,
            gateway_order_id, gateway_session_id, gateway_virtual_account_id, virtual_account_json, upi_qr_data, idempotency_key, status
        ) VALUES (
            %s, %s::uuid, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s::jsonb, %s, %s, 'pending'
        )
        RETURNING id::text, transaction_ref, total_amount::float8, payment_method, gateway_name, gateway_provider, gateway_order_id, gateway_session_id, gateway_virtual_account_id, virtual_account_json, upi_qr_data, status, created_at;
        """,
        (
            tx_ref,
            body.application_id,
            pricing["plan_code"],
            pricing["base_amount"],
            pricing["zone_surcharge"],
            pricing["tax_amount"],
            pricing["discount_amount"],
            pricing["total_payable"],
            method,
            gateway_name,
            gateway_provider_code,
            gateway_order_id,
            gateway_session_id,
            gateway_va_id,
            json.dumps(virtual_account or {}),
            upi_qr,
            idem_key,
        ),
    )

    if curr["status"] in ("PLAN_SELECTION_PENDING", "PAYMENT_PENDING"):
        await _transition_app_status(
            app_id=body.application_id,
            new_status="PAYMENT_VERIFICATION_PENDING",
            actor_email=curr["email"] or "applicant",
            actor_role="applicant",
            reason=f"Payment order {tx_ref} initiated ({method.upper()} / {gateway_provider_code}).",
        )

    return {
        "success": True,
        "data": {
            "payment": pay,
            "pricing": pricing,
            "upi_vpa": (virtual_account or {}).get("vpa") or upi_vpa,
            "virtual_account": virtual_account,
            "gateway_provider": gateway_provider_code,
            "razorpay_configured": gateway_name == "razorpay",
            "zoho_configured": gateway_name == "zoho_payments",
            "smart_collect_active": bool(gateway_va_id),
            "razorpay_key_id": gw["razorpay_key_id"] if gateway_name == "razorpay" else None,
            "zoho_session": zoho_session,
            "amount_paise": amount_paise,
            "currency": "INR",
            "prefill": {
                "name": str(applicant_name),
                "email": str(curr.get("email") or ""),
                "contact": str(curr.get("phone") or ""),
            },
            **({"gateway_error": gateway_error} if gateway_error else {}),
        },
    }


async def _finalize_verified_payment(
    *,
    pay_row: Dict[str, Any],
    gateway_payment_id: str,
    sig_verified: bool,
    actor_id: Optional[str] = None,
    reconcile_reason: str = "Verified payment & idempotent partner activation",
) -> Dict[str, Any]:
    app_id = str(pay_row["application_id"])
    if pay_row["status"] == "successful" and pay_row.get("partner_id"):
        act = await call_sp("fn_activate_partner_from_application", "%s::UUID, %s::UUID", (app_id, actor_id))
        return {"payment_status": "successful", "activation": act, "idempotent": True}

    await exec_sql(
        """
        UPDATE public.partner_payments
        SET status = 'successful',
            gateway_payment_id = COALESCE(NULLIF(%s, ''), gateway_payment_id),
            gateway_signature_verified = %s,
            paid_at = COALESCE(paid_at, NOW()),
            reconciled_at = NOW(),
            reconciled_by = %s::uuid,
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (gateway_payment_id, sig_verified, _safe_uuid(actor_id), pay_row["id"]),
        fetch=False,
    )

    await exec_sql(
        "UPDATE public.partner_applications SET status = 'PARTNER_ACTIVATION_PENDING', submitted_at = COALESCE(submitted_at, NOW()), updated_at = NOW() WHERE id = %s::uuid AND status <> 'ACTIVE';",
        (app_id,),
        fetch=False,
    )

    act = await call_sp("fn_activate_partner_from_application", "%s::UUID, %s::UUID", (app_id, _safe_uuid(actor_id)))
    if not isinstance(act, dict) or not act.get("success"):
        raise HTTPException(status_code=400, detail=(act or {}).get("error") or reconcile_reason)

    partner_id = str(act["partner_id"])
    # Create GST Invoice row linked to master_partners & partner_payments
    inv = await exec_one(
        """
        INSERT INTO public.partner_invoices (
            invoice_number, partner_id, amount, tax_amount, total_amount, status, paid_at, payment_reference, line_items
        ) VALUES (
            %s, %s::uuid, %s, %s, %s, 'paid', NOW(), %s, %s::jsonb
        )
        ON CONFLICT (invoice_number) DO NOTHING
        RETURNING id::text;
        """,
        (
            f"INV-{pay_row['transaction_ref']}",
            partner_id,
            float(pay_row["base_amount"]) + float(pay_row.get("zone_surcharge") or 0),
            float(pay_row["tax_amount"]),
            float(pay_row["total_amount"]),
            gateway_payment_id or pay_row["transaction_ref"],
            json.dumps([{"plan_code": pay_row["plan_code"], "total_inr": float(pay_row["total_amount"])}]),
        ),
    )
    if inv and inv.get("id"):
        await exec_sql("UPDATE public.partner_payments SET invoice_id = %s::uuid WHERE id = %s::uuid;", (inv["id"], pay_row["id"]), fetch=False)

    app_full = await exec_one("SELECT *, id::text AS id_str FROM public.partner_applications WHERE id = %s::uuid;", (app_id,))
    downstream = await _sync_activated_partner_downstream(partner_id, app_full or {})

    await emit_company_usecase_notifications(
        topic="partner_lifecycle_approvals",
        role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "BILLING_MANAGER"),
        permission_keys=("partner.payment.view", "partner.activate"),
        title=f"Partner Payment Verified & Activated: {act.get('partner_code')}",
        message=f"Payment {pay_row['transaction_ref']} (₹{pay_row['total_amount']}) reconciled and partner activated.",
        notif_type="partner_activated",
        category="Billing",
        priority="high",
        reference_id=partner_id,
        reference_type="partner",
        action_url=f"/platform/institutes/{partner_id}",
        institute_id=partner_id,
    )
    return {"payment_status": "successful", "activation": act, **downstream}


@router.post("/api/v1/partners/payments/verify")
async def verify_partner_payment(
    body: PaymentVerifyRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    pay = await exec_one(
        """
        SELECT id::text, application_id::text, partner_id::text, transaction_ref, plan_code,
               base_amount::float8, zone_surcharge::float8, tax_amount::float8, total_amount::float8,
               gateway_name, gateway_provider, gateway_order_id, gateway_session_id, status
        FROM public.partner_payments
        WHERE id = %s::uuid AND application_id = %s::uuid;
        """,
        (body.payment_id, body.application_id),
    )
    if not pay:
        raise HTTPException(status_code=404, detail="Payment transaction not found")

    is_zoho = (
        str(pay.get("gateway_name") or "") == "zoho_payments"
        or str(pay.get("gateway_provider") or "").upper() == "ZOHO_PAYMENTS"
        or str(body.gateway_provider or "").upper() == "ZOHO_PAYMENTS"
        or bool((body.payments_session_id or "").strip())
    )
    if is_zoho and body.gateway_payment_id:
        from app.services.payment_gateway_orchestrator import verify_zoho_checkout_completion
        sess_id = (body.payments_session_id or pay.get("gateway_session_id") or pay.get("gateway_order_id") or "").strip()
        try:
            await verify_zoho_checkout_completion(
                payment_id=body.gateway_payment_id.strip(),
                payments_session_id=sess_id,
                signature=body.gateway_signature or "",
            )
        except HTTPException:
            await exec_sql(
                "UPDATE public.partner_payments SET status = 'failed', failure_reason = 'Zoho payment verification failed', updated_at = NOW() WHERE id = %s::uuid;",
                (pay["id"],),
                fetch=False,
            )
            raise
        final = await _finalize_verified_payment(pay_row=pay, gateway_payment_id=body.gateway_payment_id.strip(), sig_verified=True)
        return {"success": True, "data": final}

    gw = _resolve_gateway_secrets()
    sig_verified = False
    if body.gateway_order_id and body.gateway_payment_id and body.gateway_signature and gw["razorpay_secret"]:
        msg = f"{body.gateway_order_id}|{body.gateway_payment_id}".encode()
        expected = hmac.new(gw["razorpay_secret"].encode(), msg, hashlib.sha256).hexdigest()
        if not hmac.compare_digest(expected.lower(), body.gateway_signature.strip().lower()):
            await exec_sql("UPDATE public.partner_payments SET status = 'failed', failure_reason = 'Invalid cryptographic gateway signature', updated_at = NOW() WHERE id = %s::uuid;", (pay["id"],), fetch=False)
            raise HTTPException(status_code=400, detail="Invalid Razorpay payment signature")
        sig_verified = True
        final = await _finalize_verified_payment(pay_row=pay, gateway_payment_id=body.gateway_payment_id, sig_verified=True)
        return {"success": True, "data": final}

    # Direct UPI UTR / Bank reference submitted by applicant -> stays PAYMENT_VERIFICATION_PENDING until Admin reconciles or signed webhook arrives
    if body.upi_reference and len(body.upi_reference.strip()) >= 6:
        utr = body.upi_reference.strip()
        await exec_sql(
            "UPDATE public.partner_payments SET gateway_payment_id = %s, status = 'pending', raw_metadata = jsonb_set(raw_metadata, '{upi_reference}', to_jsonb(%s::text)), updated_at = NOW() WHERE id = %s::uuid;",
            (utr, utr, pay["id"]),
            fetch=False,
        )
        await _transition_app_status(
            app_id=body.application_id,
            new_status="PAYMENT_VERIFICATION_PENDING",
            actor_email=curr["email"] or "applicant",
            actor_role="applicant",
            reason=f"Applicant submitted UPI/Bank reference {utr} awaiting Finance reconciliation.",
        )
        await emit_company_usecase_notifications(
            topic="partner_lifecycle_approvals",
            role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "BILLING_MANAGER"),
            permission_keys=("partner.payment.reconcile",),
            title=f"UPI Payment Reference Submitted: {curr['application_code']}",
            message=f"UTR {utr} submitted for ₹{pay['total_amount']}. Reconcile in Partner Management -> Payments.",
            notif_type="payment_verification",
            category="Billing",
            priority="high",
            reference_id=pay["id"],
            reference_type="partner_invoice",
            action_url="/platform/partners/hub?tab=6",
        )
        return {
            "success": True,
            "data": {
                "payment_status": "pending",
                "requires_admin_reconciliation": True,
                "message": "Transaction reference recorded cleanly. Admin finance verification will activate your account shortly.",
            },
        }

    raise HTTPException(
        status_code=400,
        detail="Verified gateway signature or valid UPI/Bank UTR reference (min 6 chars) is required.",
    )


@router.post("/api/v1/partners/payments/webhook")
async def partner_payment_signed_webhook(
    request: Request,
    x_razorpay_signature: Optional[str] = Header(None, alias="X-Razorpay-Signature"),
    x_shamiit_signature: Optional[str] = Header(None, alias="X-SHAMIIT-Webhook-Signature"),
):
    raw_body = await request.body()
    gw = _resolve_gateway_secrets()
    secret = gw["webhook_secret"]
    sig = x_razorpay_signature or x_shamiit_signature or ""
    if not secret or not sig:
        raise HTTPException(status_code=401, detail="Missing webhook secret or signature")
    expected = hmac.new(secret.encode(), raw_body, hashlib.sha256).hexdigest()
    if not hmac.compare_digest(expected.lower(), sig.strip().lower()):
        raise HTTPException(status_code=401, detail="Invalid webhook HMAC signature")

    payload = json.loads(raw_body.decode() or "{}")
    event_id = str(payload.get("event_id") or payload.get("id") or "")
    event_type = str(payload.get("event") or payload.get("event_type") or "payment.captured")
    if event_id:
        dup = await exec_one("SELECT id FROM public.partner_payment_events WHERE event_id = %s;", (event_id,))
        if dup:
            return {"success": True, "duplicate_ignored": True}

    va_entity = (((payload.get("payload") or {}).get("virtual_account") or {}).get("entity") or {})
    pay_entity = (((payload.get("payload") or {}).get("payment") or {}).get("entity") or {})
    va_id = str(payload.get("virtual_account_id") or va_entity.get("id") or "")
    order_id = str(
        payload.get("order_id")
        or pay_entity.get("order_id")
        or ""
    )
    gw_pay_id = str(
        payload.get("payment_id")
        or pay_entity.get("id")
        or ((pay_entity.get("acquirer_data") or {}).get("utr"))
        or va_id
        or ""
    )
    tx_ref = str(payload.get("transaction_ref") or "")

    pay = await exec_one(
        """
        SELECT id::text, application_id::text, partner_id::text, transaction_ref, plan_code,
               base_amount::float8, zone_surcharge::float8, tax_amount::float8, total_amount::float8, status
        FROM public.partner_payments
        WHERE (NULLIF(%s, '') IS NOT NULL AND gateway_virtual_account_id = %s)
           OR (NULLIF(%s, '') IS NOT NULL AND gateway_order_id = %s)
           OR (NULLIF(%s, '') IS NOT NULL AND transaction_ref = %s)
        LIMIT 1;
        """,
        (va_id, va_id, order_id, order_id, tx_ref, tx_ref),
    )
    if not pay:
        raise HTTPException(status_code=404, detail="Referenced partner payment order not found")

    await exec_sql(
        "INSERT INTO public.partner_payment_events (payment_id, event_id, event_type, signature_valid, payload) VALUES (%s::uuid, NULLIF(%s, ''), %s, TRUE, %s::jsonb) ON CONFLICT DO NOTHING;",
        (pay["id"], event_id, event_type, json.dumps(payload)),
        fetch=False,
    )

    if "failed" in event_type.lower():
        await exec_sql(
            "UPDATE public.partner_payments SET status = 'failed', failure_reason = %s, updated_at = NOW() WHERE id = %s::uuid;",
            (str(payload.get("reason") or "Gateway payment failed"), pay["id"]),
            fetch=False,
        )
        return {"success": True, "payment_status": "failed"}

    res = await _finalize_verified_payment(pay_row=pay, gateway_payment_id=gw_pay_id, sig_verified=True)
    return {"success": True, "data": res}


@router.post("/api/v1/partners/payments/webhook/zoho")
async def partner_payment_zoho_webhook(
    request: Request,
    x_zoho_webhook_signature: Optional[str] = Header(None, alias="X-Zoho-Webhook-Signature"),
):
    from app.services.payment_gateway_orchestrator import (
        resolve_zoho_credentials,
        verify_zoho_webhook_signature,
    )

    raw_body = await request.body()
    zoho = resolve_zoho_credentials(refresh_vault=True)
    if not zoho["signing_key"] or not x_zoho_webhook_signature:
        raise HTTPException(status_code=401, detail="Missing Zoho signing key or X-Zoho-Webhook-Signature")
    if not verify_zoho_webhook_signature(
        raw_body=raw_body,
        header_value=x_zoho_webhook_signature,
        signing_key=zoho["signing_key"],
    ):
        raise HTTPException(status_code=401, detail="Invalid Zoho webhook signature")

    payload = json.loads(raw_body.decode() or "{}")
    event_id = str(payload.get("event_id") or payload.get("id") or "")
    event_type = str(payload.get("event_type") or payload.get("event") or "payment.succeeded")
    if event_id:
        dup = await exec_one("SELECT id FROM public.partner_payment_events WHERE event_id = %s;", (event_id,))
        if dup:
            return {"success": True, "duplicate_ignored": True}

    ev_obj = payload.get("event_object") or payload.get("data") or payload
    pay_obj = ev_obj.get("payment") or ev_obj.get("payments") or ev_obj
    session_id = str(pay_obj.get("payments_session_id") or "")
    gw_pay_id = str(pay_obj.get("payment_id") or pay_obj.get("id") or session_id or "")
    tx_ref = str(pay_obj.get("reference_number") or payload.get("transaction_ref") or "")

    pay = await exec_one(
        """
        SELECT id::text, application_id::text, partner_id::text, transaction_ref, plan_code,
               base_amount::float8, zone_surcharge::float8, tax_amount::float8, total_amount::float8, status
        FROM public.partner_payments
        WHERE (NULLIF(%s, '') IS NOT NULL AND gateway_session_id = %s)
           OR (NULLIF(%s, '') IS NOT NULL AND transaction_ref = %s)
        LIMIT 1;
        """,
        (session_id, session_id, tx_ref, tx_ref),
    )
    if not pay:
        raise HTTPException(status_code=404, detail="Referenced Zoho partner payment not found")

    await exec_sql(
        "INSERT INTO public.partner_payment_events (payment_id, event_id, event_type, signature_valid, payload) VALUES (%s::uuid, NULLIF(%s, ''), %s, TRUE, %s::jsonb) ON CONFLICT DO NOTHING;",
        (pay["id"], event_id, event_type, json.dumps(payload)),
        fetch=False,
    )

    if "fail" in event_type.lower():
        await exec_sql(
            "UPDATE public.partner_payments SET status = 'failed', failure_reason = 'Zoho payment failed', updated_at = NOW() WHERE id = %s::uuid;",
            (pay["id"],),
            fetch=False,
        )
        return {"success": True, "payment_status": "failed"}

    res = await _finalize_verified_payment(pay_row=pay, gateway_payment_id=gw_pay_id, sig_verified=True)
    return {"success": True, "data": res}


@router.post("/api/v1/partners/loans/submit")
async def submit_partner_loan_application(
    body: LoanSubmitRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    if not (curr.get("email_verified") and curr.get("phone_verified")):
        raise HTTPException(
            status_code=400,
            detail="Complete Email and Mobile OTP verification in Step 1 before submitting loan application.",
        )
    if curr.get("funding_type") != "loan":
        raise HTTPException(status_code=400, detail="Only applications with Loan funding option can submit a loan request")
    if not (curr.get("plan_code") or "").strip():
        raise HTTPException(status_code=400, detail="Select a partner plan before submitting loan application")

    existing_loan = await exec_one(
        "SELECT id::text, loan_reference, status, submitted_at FROM public.partner_loan_applications WHERE application_id = %s::uuid;",
        (body.application_id,),
    )
    if existing_loan:
        return {"success": True, "data": existing_loan, "idempotent": True}

    year = datetime.now(timezone.utc).year
    loan_ref = f"LOAN-ESH-{year}-{secrets.token_hex(2).upper()}{int(datetime.now().timestamp()) % 100:02d}"
    applicant_name = (curr.get("legal_business_name") or curr.get("full_name") or "Partner Applicant").strip()
    income_or_turn = curr.get("annual_turnover_range") or curr.get("annual_income_range") or ""
    financing_amt = float(body.requested_financing_amount or curr.get("total_payable") or 0.0)

    loan = await exec_one(
        """
        INSERT INTO public.partner_loan_applications (
            loan_reference, application_id, applicant_name, registration_type,
            earning_type, annual_income_or_turnover, investment_budget,
            requested_financing_amount, plan_code, zone_summary, status
        ) VALUES (%s, %s::uuid, %s, %s, %s, %s, %s, %s, %s, %s, 'SUBMITTED')
        RETURNING id::text, loan_reference, status, submitted_at;
        """,
        (
            loan_ref,
            body.application_id,
            applicant_name,
            curr.get("registration_type") or "individual",
            curr.get("earning_type") or "",
            income_or_turn,
            curr.get("investment_budget") or "",
            financing_amt,
            curr.get("plan_code") or "",
            curr.get("zone_summary") or "",
        ),
    )

    await _transition_app_status(
        app_id=body.application_id,
        new_status="LOAN_SUBMITTED",
        actor_email=curr["email"] or "applicant",
        actor_role="applicant",
        reason=f"Loan application {loan_ref} submitted for Finance review.",
        extra_updates={"current_step": 5, "submitted_at": datetime.now(timezone.utc)},
    )

    await _notify_applicant(
        email=curr.get("email"),
        phone=curr.get("phone"),
        subject=f"Loan Application Submitted — {loan_ref}",
        message=f"Thank you {applicant_name}. Your loan application {loan_ref} for plan {curr.get('plan_code')} is Under Review.",
        app_code=loan_ref,
    )
    await emit_company_usecase_notifications(
        topic="partner_lifecycle_approvals",
        role_codes=("PLATFORM_OWNER", "PLATFORM_SUPER_ADMIN", "BILLING_MANAGER"),
        permission_keys=("partner.loan.review", "partner.loan.approve"),
        title=f"New Partner Loan Request: {loan_ref}",
        message=f"{applicant_name} requested partner financing for {curr.get('plan_code')} (₹{financing_amt:,.0f}).",
        notif_type="partner_loan_submitted",
        category="Finance",
        priority="high",
        reference_id=loan["id"],
        reference_type="partner_loan",
        action_url=f"/platform/partners/hub?tab=3&loan_id={loan['id']}",
    )

    return {"success": True, "data": loan}


@router.get("/api/v1/partners/tracking/{lookup_ref}")
async def track_partner_application_status(lookup_ref: str):
    clean = lookup_ref.strip()
    if not clean:
        raise HTTPException(status_code=400, detail="Application ID or Loan ID is required")

    app_row = await exec_one(
        """
        SELECT a.id::text, a.application_code, a.registration_type, a.status, a.current_step,
               a.full_name, a.legal_business_name, a.authorized_representative,
               a.email, a.phone, a.email_verified, a.phone_verified,
               a.address, a.state, a.pincode, a.pan_masked, a.aadhaar_last4,
               a.declarations_accepted, a.terms_accepted, a.wants_dedicated_zone,
               a.funding_type, a.earning_type, a.annual_income_range, a.annual_turnover_range, a.investment_budget,
               a.zone_summary, a.plan_code, a.total_payable::float8, a.kyc_status,
               a.public_review_comment, a.missing_info_requests,
               a.partner_id::text, a.partner_code, a.submitted_at, a.activated_at,
               a.created_at, a.updated_at
        FROM public.partner_applications a
        LEFT JOIN public.partner_loan_applications l ON l.application_id = a.id
        WHERE a.deleted_at IS NULL
          AND (UPPER(a.application_code) = UPPER(%s) OR UPPER(COALESCE(l.loan_reference, '')) = UPPER(%s) OR a.id::text = %s)
        LIMIT 1;
        """,
        (clean, clean, clean),
    )
    if not app_row:
        raise HTTPException(status_code=404, detail=f"No partner application found matching '{clean}'")

    app_id = app_row["id"]
    loan = await exec_one(
        "SELECT id::text, loan_reference, status, public_comments, decision_reason, submitted_at, decided_at FROM public.partner_loan_applications WHERE application_id = %s::uuid;",
        (app_id,),
    )
    kyc = await exec_one(
        "SELECT verification_status, pan_masked, aadhaar_last4, gstin, public_notes FROM public.partner_kyc_records WHERE application_id = %s::uuid;",
        (app_id,),
    )
    pay = await exec_one(
        "SELECT id::text, transaction_ref, total_amount::float8, status, payment_method, paid_at FROM public.partner_payments WHERE application_id = %s::uuid ORDER BY created_at DESC LIMIT 1;",
        (app_id,),
    )
    docs = await exec_sql(
        "SELECT id::text, document_type, file_name, review_status, reviewer_notes, created_at FROM public.partner_documents WHERE application_id = %s::uuid ORDER BY created_at DESC;",
        (app_id,),
    )
    updates = await exec_sql(
        "SELECT previous_status, new_status, reason, created_at FROM public.partner_status_history WHERE application_id = %s::uuid AND is_public = TRUE ORDER BY created_at DESC LIMIT 25;",
        (app_id,),
    )
    prereq = await _get_cfg("activation_prerequisites")
    progress = _compute_application_progress(app_row, kyc_row=kyc, loan_row=loan, pay_row=pay)

    # Mask sensitive applicant identifiers & exclude raw address on unauthenticated tracking endpoint
    public_keys = {
        "id", "application_code", "registration_type", "status", "current_step",
        "full_name", "legal_business_name", "funding_type", "earning_type",
        "annual_income_range", "annual_turnover_range", "investment_budget",
        "zone_summary", "plan_code", "total_payable", "kyc_status",
        "public_review_comment", "missing_info_requests",
        "partner_id", "partner_code", "submitted_at", "activated_at",
        "created_at", "updated_at", "email_verified", "phone_verified",
    }
    safe_app = {
        **{k: v for k, v in app_row.items() if k in public_keys},
        "email": _mask_email(app_row.get("email") or ""),
        "phone": _mask_phone(app_row.get("phone") or ""),
    }
    return {
        "success": True,
        "data": {
            "application": safe_app,
            "progress": progress,
            "loan": loan,
            "kyc": kyc,
            "latest_payment": pay,
            "documents": docs,
            "recent_updates": updates,
            "estimated_sla": prereq.get("loan_sla_estimate", "2 - 5 business days"),
            "support": {
                "phone": prereq.get("support_phone", "+91 98765 43210"),
                "email": prereq.get("support_email", "partners@edushamiit.com"),
            },
        },
    }


@router.post("/api/v1/partners/tracking/{lookup_ref}/send-resume-otp")
async def send_draft_resume_otp(lookup_ref: str):
    clean = lookup_ref.strip()
    if not clean:
        raise HTTPException(status_code=400, detail="Application ID or Loan ID is required")

    app_row = await exec_one(
        """
        SELECT a.id::text, a.application_code, a.email
        FROM public.partner_applications a
        LEFT JOIN public.partner_loan_applications l ON l.application_id = a.id
        WHERE a.deleted_at IS NULL
          AND (UPPER(a.application_code) = UPPER(%s) OR UPPER(COALESCE(l.loan_reference, '')) = UPPER(%s) OR a.id::text = %s)
        LIMIT 1;
        """,
        (clean, clean, clean),
    )
    if not app_row:
        raise HTTPException(status_code=404, detail=f"No partner application found matching '{clean}'")

    email = (app_row.get("email") or "").strip().lower()
    if not email or "@" not in email:
        raise HTTPException(status_code=400, detail="No registered email address is associated with this draft.")

    recent = await exec_one(
        """
        SELECT created_at FROM public.partner_onboarding_otps
        WHERE application_id = %s::uuid AND channel = 'email' AND target_value LIKE 'resume:%%'
          AND created_at > NOW() - INTERVAL '30 seconds'
        ORDER BY created_at DESC LIMIT 1;
        """,
        (app_row["id"],),
    )
    if recent:
        raise HTTPException(status_code=429, detail="Please wait 30 seconds before requesting another Resume OTP.")

    code = f"{secrets.randbelow(900000) + 100000}"
    await exec_sql(
        "UPDATE public.partner_onboarding_otps SET status = 'locked' WHERE application_id = %s::uuid AND channel = 'email' AND target_value LIKE 'resume:%%' AND status = 'pending';",
        (app_row["id"],),
        fetch=False,
    )
    await exec_sql(
        """
        INSERT INTO public.partner_onboarding_otps (application_id, channel, target_value, otp_hash, expires_at, attempts, max_attempts, status)
        VALUES (%s::uuid, 'email', %s, %s, NOW() + INTERVAL '10 minutes', 0, 5, 'pending');
        """,
        (app_row["id"], f"resume:{email}", _hash_secret(code)),
        fetch=False,
    )
    await _notify_applicant(
        email=email,
        phone=None,
        subject=f"EduSHAMIIT Draft Resume OTP — {app_row['application_code']}",
        message=f"Your OTP to resume Partner Onboarding draft {app_row['application_code']} is {code}. Valid for 10 minutes. Do not share this code.",
        app_code=app_row["application_code"],
    )
    return {
        "success": True,
        "message": f"Resume OTP sent to {_mask_email(email)}.",
        "data": {
            "channel": "email",
            "masked_email": _mask_email(email),
            "expires_in_seconds": 600,
            "cooldown_seconds": 30,
        },
    }


@router.post("/api/v1/partners/tracking/{lookup_ref}/verify-resume-otp")
async def verify_draft_resume_otp(lookup_ref: str, body: ResumeOtpVerifyRequest):
    clean = lookup_ref.strip()
    if not clean:
        raise HTTPException(status_code=400, detail="Application ID or Loan ID is required")

    app_row = await exec_one(
        """
        SELECT a.id::text, a.application_code, a.email, a.email_verified, a.phone_verified, a.pan_masked, a.status
        FROM public.partner_applications a
        LEFT JOIN public.partner_loan_applications l ON l.application_id = a.id
        WHERE a.deleted_at IS NULL
          AND (UPPER(a.application_code) = UPPER(%s) OR UPPER(COALESCE(l.loan_reference, '')) = UPPER(%s) OR a.id::text = %s)
        LIMIT 1;
        """,
        (clean, clean, clean),
    )
    if not app_row:
        raise HTTPException(status_code=404, detail=f"No partner application found matching '{clean}'")

    app_id = app_row["id"]
    otp_row = await exec_one(
        """
        SELECT id::text, otp_hash, attempts, max_attempts, expires_at, status
        FROM public.partner_onboarding_otps
        WHERE application_id = %s::uuid AND channel = 'email' AND target_value LIKE 'resume:%%' AND status = 'pending'
        ORDER BY created_at DESC LIMIT 1;
        """,
        (app_id,),
    )
    if not otp_row:
        raise HTTPException(status_code=400, detail="No active Resume OTP challenge found. Request a new OTP.")
    if otp_row["expires_at"] < datetime.now(timezone.utc):
        await exec_sql("UPDATE public.partner_onboarding_otps SET status = 'expired' WHERE id = %s::uuid;", (otp_row["id"],), fetch=False)
        raise HTTPException(status_code=400, detail="Resume OTP has expired. Request a new one.")

    if not hmac.compare_digest(otp_row["otp_hash"], _hash_secret(body.otp_code.strip())):
        next_att = int(otp_row["attempts"]) + 1
        max_att = int(otp_row["max_attempts"] or 5)
        new_stat = "locked" if next_att >= max_att else "pending"
        await exec_sql(
            "UPDATE public.partner_onboarding_otps SET attempts = %s, status = %s WHERE id = %s::uuid;",
            (next_att, new_stat, otp_row["id"]),
            fetch=False,
        )
        if new_stat == "locked":
            raise HTTPException(status_code=429, detail="Maximum OTP attempts exceeded. Request a fresh Resume OTP.")
        raise HTTPException(status_code=400, detail=f"Invalid Resume OTP. {max_att - next_att} attempts remaining.")

    await exec_sql(
        "UPDATE public.partner_onboarding_otps SET status = 'verified', verified_at = NOW() WHERE id = %s::uuid;",
        (otp_row["id"],),
        fetch=False,
    )
    new_resume_tok = secrets.token_urlsafe(24)
    await exec_sql(
        """
        UPDATE public.partner_applications
        SET resume_token_hash = %s,
            email_verified = TRUE,
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (_hash_secret(new_resume_tok), app_id),
        fetch=False,
    )

    updated_app = await exec_one(
        "SELECT *, id::text AS id_str, zone_id::text AS zone_id_str, plan_id::text AS plan_id_str, partner_id::text AS partner_id_str FROM public.partner_applications WHERE id = %s::uuid;",
        (app_id,),
    )
    kyc = await exec_one(
        "SELECT id::text, pan_masked, pan_verified, aadhaar_last4, aadhaar_verified, gstin, gst_verified, verification_status, public_notes FROM public.partner_kyc_records WHERE application_id = %s::uuid;",
        (app_id,),
    )
    docs = await exec_sql(
        "SELECT id::text, document_type, file_name, mime_type, file_size_bytes, review_status, reviewer_notes, created_at FROM public.partner_documents WHERE application_id = %s::uuid ORDER BY created_at DESC;",
        (app_id,),
    )
    loan = await exec_one(
        "SELECT id::text, loan_reference, status, public_comments, submitted_at, decided_at FROM public.partner_loan_applications WHERE application_id = %s::uuid;",
        (app_id,),
    )
    pay = await exec_one(
        "SELECT id::text, transaction_ref, total_amount::float8, status, payment_method, paid_at FROM public.partner_payments WHERE application_id = %s::uuid ORDER BY created_at DESC LIMIT 1;",
        (app_id,),
    )
    history = await exec_sql(
        "SELECT previous_status, new_status, reason, created_at FROM public.partner_status_history WHERE application_id = %s::uuid AND is_public = TRUE ORDER BY created_at DESC LIMIT 20;",
        (app_id,),
    )
    progress = _compute_application_progress(updated_app or {}, kyc_row=kyc, loan_row=loan, pay_row=pay)
    return {
        "success": True,
        "data": {
            "resume_token": new_resume_tok,
            "application": _sanitize_public_app(updated_app or {}),
            "kyc": kyc,
            "documents": docs,
            "loan": loan,
            "latest_payment": pay,
            "history": history,
            "progress": progress,
        },
    }


@router.get("/api/v1/partners/tracking/{lookup_ref}/summary", response_class=HTMLResponse)
async def download_partner_application_summary(lookup_ref: str):
    res = await track_partner_application_status(lookup_ref)
    d = res["data"]
    app_d = d["application"]
    loan = d.get("loan") or {}
    updates = d.get("recent_updates") or []
    rows_html = "".join(
        f"<tr><td>{html.escape(str(u.get('new_status')))}</td><td>{html.escape(str(u.get('reason') or ''))}</td><td>{html.escape(str(u.get('created_at')))}</td></tr>"
        for u in updates
    )
    body = f"""<!doctype html><html><head><meta charset='utf-8'><title>Application Summary {html.escape(app_d['application_code'])}</title>
<style>body{{font-family:Arial,sans-serif;max-width:780px;margin:32px auto;color:#0f172a}}table{{width:100%;border-collapse:collapse;margin-top:16px}}td,th{{border:1px solid #cbd5e1;padding:8px;text-align:left}}.badge{{display:inline-block;padding:4px 10px;background:#eef2ff;color:#4f46e5;border-radius:12px;font-weight:700}}</style></head>
<body><h1>EduSHAMIIT Partner Application Summary</h1>
<p><strong>Application ID:</strong> {html.escape(app_d['application_code'])} {' / ' + html.escape(str(loan.get('loan_reference'))) if loan.get('loan_reference') else ''} &nbsp; <span class='badge'>{html.escape(app_d['status'])}</span></p>
<table>
<tr><th>Applicant</th><td>{html.escape(app_d.get('legal_business_name') or app_d.get('full_name') or '')} ({html.escape(app_d['registration_type'].title())})</td></tr>
<tr><th>Plan & Territory</th><td>{html.escape(app_d.get('plan_code') or '')} — {html.escape(app_d.get('zone_summary') or '')}</td></tr>
<tr><th>Funding Option</th><td>{html.escape(app_d.get('funding_type') or '')}</td></tr>
<tr><th>Total Payable (incl. GST)</th><td>₹{app_d.get('total_payable', 0):,.2f}</td></tr>
</table><h3>Audit Timeline</h3><table><tr><th>Status</th><th>Detail</th><th>Timestamp</th></tr>{rows_html}</table></body></html>"""
    return HTMLResponse(
        content=body,
        headers={"Content-Disposition": f'attachment; filename="partner_application_{app_d["application_code"]}.html"'},
    )


# ===========================================================================
# 2. ADMIN PARTNER MANAGEMENT HUB (/api/v1/admin/partners/*)
# ===========================================================================
@router.get("/api/v1/admin/partners/dashboard")
async def admin_partner_dashboard_metrics(
    actor: dict = Depends(require_platform_permission("partner.reports.view", "partner.application.view", "master.partners.read")),
):
    _require_hq_admin(actor)
    app_metrics = await exec_one(
        """
        SELECT
            (SELECT COUNT(*) FROM public.master_partners WHERE deleted_at IS NULL) AS total_partners,
            (SELECT COUNT(*) FROM public.master_partners WHERE deleted_at IS NULL AND status = 'active') AS active_partners,
            (SELECT COUNT(*) FROM public.master_partners WHERE deleted_at IS NULL AND status = 'suspended') AS suspended_partners,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('DRAFT','EMAIL_VERIFICATION_PENDING','PHONE_VERIFICATION_PENDING','KYC_PENDING','FINANCIAL_DETAILS_PENDING','ZONE_SELECTION_PENDING','PLAN_SELECTION_PENDING')) AS pending_applications,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('KYC_PENDING','KYC_UNDER_REVIEW')) AS under_kyc_verification,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('LOAN_SUBMITTED','LOAN_UNDER_REVIEW','LOAN_DOCUMENTS_REQUIRED')) AS pending_loan_applications,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status = 'LOAN_APPROVED') AS approved_loans,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('KYC_REJECTED','LOAN_REJECTED','CANCELLED')) AS rejected_applications,
            COUNT(*) FILTER (WHERE deleted_at IS NULL AND status IN ('PAYMENT_PENDING','PAYMENT_VERIFICATION_PENDING')) AS pending_payments,
            (SELECT COALESCE(SUM(total_amount), 0)::float8 FROM public.partner_payments WHERE status = 'successful') AS total_partner_revenue,
            (SELECT COUNT(*) FROM public.partner_zones WHERE is_active = TRUE AND availability_status = 'assigned') AS zones_assigned,
            (SELECT COUNT(*) FROM public.partner_zones WHERE is_active = TRUE) AS total_zones
        FROM public.partner_applications;
        """
    )
    plan_dist = await exec_sql(
        """
        SELECT COALESCE(NULLIF(plan_code, ''), 'unselected') AS plan_code,
               COUNT(*)::int AS count,
               COALESCE(SUM(total_payable), 0)::float8 AS pipeline_value
        FROM public.partner_applications
        WHERE deleted_at IS NULL
        GROUP BY COALESCE(NULLIF(plan_code, ''), 'unselected')
        ORDER BY count DESC;
        """
    )
    geo_dist = await exec_sql(
        """
        SELECT COALESCE(NULLIF(zone_state, ''), NULLIF(zone_country, ''), 'Unassigned') AS region,
               COUNT(*)::int AS count
        FROM public.partner_applications
        WHERE deleted_at IS NULL
        GROUP BY COALESCE(NULLIF(zone_state, ''), NULLIF(zone_country, ''), 'Unassigned')
        ORDER BY count DESC
        LIMIT 10;
        """
    )
    daily_trend = await exec_sql(
        """
        SELECT to_char(d::date, 'DD Mon') AS day,
               (SELECT COUNT(*) FROM public.partner_applications a WHERE a.deleted_at IS NULL AND a.created_at::date = d::date)::int AS applications,
               (SELECT COUNT(*) FROM public.partner_applications a WHERE a.deleted_at IS NULL AND a.activated_at::date = d::date)::int AS activations,
               (SELECT COALESCE(SUM(p.total_amount), 0)::float8 FROM public.partner_payments p WHERE p.status = 'successful' AND p.paid_at::date = d::date) AS revenue
        FROM generate_series(CURRENT_DATE - INTERVAL '13 days', CURRENT_DATE, INTERVAL '1 day') d
        ORDER BY d ASC;
        """
    )
    return {
        "success": True,
        "data": {
            "kpis": app_metrics or {},
            "plan_distribution": plan_dist,
            "geographic_distribution": geo_dist,
            "trends": daily_trend,
        },
    }


@router.get("/api/v1/admin/partners/applications")
async def admin_list_partner_applications(
    search: Optional[str] = None,
    registration_type: Optional[str] = None,
    funding_type: Optional[str] = None,
    status: Optional[str] = None,
    sort_by: str = Query("created_at"),
    sort_dir: str = Query("DESC"),
    page: int = Query(1, ge=1),
    page_size: int = Query(25, ge=1, le=200),
    actor: dict = Depends(require_platform_permission("partner.application.view", "master.partners.read")),
):
    _require_hq_admin(actor)
    allowed_sort = {"created_at", "application_code", "status", "total_payable", "registration_type", "funding_type"}
    col = sort_by if sort_by in allowed_sort else "created_at"
    direction = "ASC" if sort_dir.upper() == "ASC" else "DESC"

    clauses = ["a.deleted_at IS NULL"]
    params: List[Any] = []
    if registration_type and registration_type.lower() != "all":
        clauses.append("a.registration_type = %s")
        params.append(registration_type.lower())
    if funding_type and funding_type.lower() != "all":
        clauses.append("a.funding_type = %s")
        params.append(funding_type.lower())
    if status and status.lower() != "all":
        st = status.strip().upper()
        if st == "PENDING":
            clauses.append("a.status IN ('DRAFT','EMAIL_VERIFICATION_PENDING','PHONE_VERIFICATION_PENDING','KYC_PENDING','FINANCIAL_DETAILS_PENDING','ZONE_SELECTION_PENDING','PLAN_SELECTION_PENDING','PAYMENT_PENDING','PAYMENT_VERIFICATION_PENDING','LOAN_SUBMITTED','PARTNER_ACTIVATION_PENDING')")
        elif st == "UNDER_REVIEW":
            clauses.append("a.status IN ('KYC_UNDER_REVIEW','LOAN_UNDER_REVIEW','LOAN_DOCUMENTS_REQUIRED')")
        elif st == "APPROVED":
            clauses.append("a.status IN ('LOAN_APPROVED','ACTIVE')")
        elif st == "REJECTED":
            clauses.append("a.status IN ('KYC_REJECTED','LOAN_REJECTED')")
        elif st == "INCOMPLETE":
            clauses.append("a.status IN ('DRAFT','EMAIL_VERIFICATION_PENDING','PHONE_VERIFICATION_PENDING')")
        else:
            clauses.append("a.status = %s")
            params.append(st)
    if search:
        like = f"%{search.strip()}%"
        clauses.append("(a.application_code ILIKE %s OR a.full_name ILIKE %s OR a.legal_business_name ILIKE %s OR a.email ILIKE %s OR a.zone_summary ILIKE %s)")
        params.extend([like, like, like, like, like])

    where = " AND ".join(clauses)
    offset = (page - 1) * page_size
    cnt_row = await exec_one(f"SELECT COUNT(*)::int AS cnt FROM public.partner_applications a WHERE {where};", tuple(params))
    rows = await exec_sql(
        f"""
        SELECT a.id::text, a.application_code, a.registration_type,
               COALESCE(NULLIF(a.legal_business_name, ''), NULLIF(a.full_name, ''), 'Unnamed Applicant') AS applicant_name,
               a.email, a.phone, a.funding_type, a.plan_code, a.zone_summary,
               a.status, a.kyc_status, a.total_payable::float8,
               a.assigned_reviewer_id::text, a.partner_id::text, a.partner_code,
               a.submitted_at, a.created_at, a.updated_at
        FROM public.partner_applications a
        WHERE {where}
        ORDER BY a.{col} {direction}
        LIMIT %s OFFSET %s;
        """,
        (*params, page_size, offset),
    )
    return {
        "success": True,
        "data": {"items": rows, "total": int((cnt_row or {}).get("cnt") or 0), "page": page, "page_size": page_size},
    }


@router.get("/api/v1/admin/partners/applications/{app_id}")
async def admin_get_partner_application_detail(
    app_id: str,
    actor: dict = Depends(require_platform_permission("partner.application.view", "master.partners.read")),
):
    _require_hq_admin(actor)
    row = await exec_one(
        "SELECT *, id::text, zone_id::text, plan_id::text, partner_id::text, assigned_reviewer_id::text FROM public.partner_applications WHERE id = %s::uuid AND deleted_at IS NULL;",
        (app_id,),
    )
    if not row:
        raise HTTPException(status_code=404, detail="Partner application not found")
    kyc = await exec_one(
        "SELECT id::text, pan_masked, pan_verified, aadhaar_last4, aadhaar_token_ref, aadhaar_verified, gstin, gst_verified, business_reg_number, verification_status, reviewer_notes, public_notes, verified_at FROM public.partner_kyc_records WHERE application_id = %s::uuid;",
        (app_id,),
    )
    docs = await exec_sql(
        "SELECT id::text, document_type, file_name, mime_type, file_size_bytes, review_status, reviewer_notes, created_at FROM public.partner_documents WHERE application_id = %s::uuid ORDER BY created_at DESC;",
        (app_id,),
    )
    loan = await exec_one(
        "SELECT *, id::text, application_id::text, assigned_finance_reviewer_id::text FROM public.partner_loan_applications WHERE application_id = %s::uuid;",
        (app_id,),
    )
    payments = await exec_sql(
        "SELECT id::text, transaction_ref, total_amount::float8, payment_method, status, gateway_payment_id, paid_at, created_at FROM public.partner_payments WHERE application_id = %s::uuid ORDER BY created_at DESC;",
        (app_id,),
    )
    history = await exec_sql(
        "SELECT previous_status, new_status, actor_email, actor_role, reason, is_public, created_at FROM public.partner_status_history WHERE application_id = %s::uuid ORDER BY created_at DESC;",
        (app_id,),
    )
    return {"success": True, "data": {"application": row, "kyc": kyc, "documents": docs, "loan": loan, "payments": payments, "history": history}}


@router.post("/api/v1/admin/partners/applications/{app_id}/review")
async def admin_review_partner_application(
    app_id: str,
    body: AdminApplicationReviewRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.application.review", "partner.application.approve")),
):
    _require_hq_admin(actor)
    act = body.action.strip().lower()
    curr = await exec_one("SELECT id::text, status, email, phone, application_code, missing_info_requests FROM public.partner_applications WHERE id = %s::uuid AND deleted_at IS NULL;", (app_id,))
    if not curr:
        raise HTTPException(status_code=404, detail="Partner application not found")

    if act == "assign_reviewer":
        if not _safe_uuid(body.reviewer_id):
            raise HTTPException(status_code=400, detail="Valid reviewer_id required")
        await exec_sql(
            "UPDATE public.partner_applications SET assigned_reviewer_id = %s::uuid, updated_at = NOW() WHERE id = %s::uuid;",
            (body.reviewer_id, app_id),
            fetch=False,
        )
        reason = f"Assigned reviewer {body.reviewer_id}"
        target_status = curr["status"]
    elif act == "request_info":
        target_status = "LOAN_DOCUMENTS_REQUIRED" if "LOAN" in curr["status"] else "KYC_REJECTED"
        await _transition_app_status(
            app_id=app_id,
            new_status=target_status,
            actor_id=str(actor["id"]),
            actor_email=actor["email"],
            actor_role="admin_reviewer",
            reason=body.public_comment or "Additional information/documents requested by reviewer.",
            extra_updates={
                "public_review_comment": body.public_comment or "",
                "internal_notes": body.internal_notes or "",
                "missing_info_requests": body.missing_items or [],
            },
        )
        await _notify_applicant(
            email=curr.get("email"),
            phone=curr.get("phone"),
            subject=f"Action Required: Partner Application {curr['application_code']}",
            message=body.public_comment or "Please upload requested documents or details in Track Application Status.",
            app_code=curr["application_code"],
        )
        reason = "Requested additional information"
    elif act == "approve":
        target_status = "PARTNER_ACTIVATION_PENDING"
        await _transition_app_status(
            app_id=app_id,
            new_status=target_status,
            actor_id=str(actor["id"]),
            actor_email=actor["email"],
            actor_role="admin_reviewer",
            reason=body.public_comment or "Application approved and queued for Partner Activation.",
            extra_updates={"public_review_comment": body.public_comment or "", "internal_notes": body.internal_notes or ""},
        )
        reason = "Approved application"
    elif act == "reject":
        target_status = "LOAN_REJECTED" if "LOAN" in curr["status"] else "KYC_REJECTED"
        await _transition_app_status(
            app_id=app_id,
            new_status=target_status,
            actor_id=str(actor["id"]),
            actor_email=actor["email"],
            actor_role="admin_reviewer",
            reason=body.public_comment or "Application declined after review.",
            extra_updates={"public_review_comment": body.public_comment or "", "internal_notes": body.internal_notes or ""},
        )
        await _notify_applicant(
            email=curr.get("email"),
            phone=curr.get("phone"),
            subject=f"Application Update: {curr['application_code']}",
            message=body.public_comment or "Your application was declined after review.",
            app_code=curr["application_code"],
        )
        reason = "Rejected application"
    elif act == "note":
        await exec_sql(
            "UPDATE public.partner_applications SET internal_notes = COALESCE(%s, internal_notes), public_review_comment = COALESCE(%s, public_review_comment), updated_at = NOW() WHERE id = %s::uuid;",
            (body.internal_notes, body.public_comment, app_id),
            fetch=False,
        )
        target_status = curr["status"]
        reason = "Updated reviewer notes"
    else:
        raise HTTPException(status_code=400, detail="Invalid review action")

    await record_platform_audit(actor, f"PARTNER_APP_{act.upper()}", "partner_applications", app_id, reason=reason, request=request)
    return {"success": True, "data": {"application_id": app_id, "status": target_status}}


@router.get("/api/v1/admin/partners/kyc")
async def admin_list_kyc_records(
    status: Optional[str] = None,
    search: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("partner.kyc.verify", "partner.application.view")),
):
    _require_hq_admin(actor)
    clauses = ["a.deleted_at IS NULL"]
    params: List[Any] = []
    if status and status.lower() != "all":
        clauses.append("k.verification_status = %s")
        params.append(status.lower())
    if search:
        like = f"%{search.strip()}%"
        clauses.append("(a.application_code ILIKE %s OR a.full_name ILIKE %s OR a.legal_business_name ILIKE %s OR k.pan_masked ILIKE %s)")
        params.extend([like, like, like, like])
    rows = await exec_sql(
        f"""
        SELECT k.id::text, k.application_id::text, a.application_code,
               COALESCE(NULLIF(a.legal_business_name, ''), NULLIF(a.full_name, ''), 'Applicant') AS applicant_name,
               k.registration_type, k.pan_masked, k.pan_verified,
               k.aadhaar_last4, k.aadhaar_token_ref, k.aadhaar_verified,
               k.gstin, k.gst_verified, k.business_reg_number,
               k.verification_status, k.public_notes, k.verified_at, k.created_at
        FROM public.partner_kyc_records k
        JOIN public.partner_applications a ON a.id = k.application_id
        WHERE {' AND '.join(clauses)}
        ORDER BY k.created_at DESC LIMIT 200;
        """,
        tuple(params),
    )
    return {"success": True, "data": rows}


@router.post("/api/v1/admin/partners/kyc/{kyc_id}/decision")
async def admin_decide_kyc(
    kyc_id: str,
    body: AdminKycDecisionRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.kyc.verify")),
):
    _require_hq_admin(actor)
    krow = await exec_one(
        """
        SELECT k.id::text, k.application_id::text, a.application_code, a.email, a.phone, a.status AS app_status
        FROM public.partner_kyc_records k
        JOIN public.partner_applications a ON a.id = k.application_id
        WHERE k.id = %s::uuid;
        """,
        (kyc_id,),
    )
    if not krow:
        raise HTTPException(status_code=404, detail="KYC record not found")

    act = body.action.strip().lower()
    st_map = {
        "approve": "verified",
        "reject": "rejected",
        "request_document": "resubmit_required",
        "mark_pending": "pending",
    }
    if act not in st_map:
        raise HTTPException(status_code=400, detail="Invalid KYC action")
    new_kyc_stat = st_map[act]

    await exec_sql(
        """
        UPDATE public.partner_kyc_records
        SET verification_status = %s,
            reviewer_id = %s::uuid,
            public_notes = COALESCE(%s, public_notes),
            reviewer_notes = COALESCE(%s, reviewer_notes),
            verified_at = CASE WHEN %s = 'verified' THEN NOW() ELSE verified_at END,
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (new_kyc_stat, str(actor["id"]), body.public_notes, body.reviewer_notes, new_kyc_stat, kyc_id),
        fetch=False,
    )
    await exec_sql(
        "UPDATE public.partner_applications SET kyc_status = %s, updated_at = NOW() WHERE id = %s::uuid;",
        (new_kyc_stat, krow["application_id"]),
        fetch=False,
    )

    if act in ("reject", "request_document") and krow["app_status"] in ("KYC_PENDING", "KYC_UNDER_REVIEW", "FINANCIAL_DETAILS_PENDING"):
        await _transition_app_status(
            app_id=krow["application_id"],
            new_status="KYC_REJECTED",
            actor_id=str(actor["id"]),
            actor_email=actor["email"],
            actor_role="kyc_reviewer",
            reason=body.public_notes or f"KYC updated to {new_kyc_stat}",
        )
    elif act == "approve" and krow["app_status"] in ("KYC_PENDING", "KYC_UNDER_REVIEW", "KYC_REJECTED"):
        await _transition_app_status(
            app_id=krow["application_id"],
            new_status="FINANCIAL_DETAILS_PENDING",
            actor_id=str(actor["id"]),
            actor_email=actor["email"],
            actor_role="kyc_reviewer",
            reason="KYC identity verification approved.",
        )

    await _notify_applicant(
        email=krow.get("email"),
        phone=krow.get("phone"),
        subject=f"KYC Update ({new_kyc_stat.replace('_', ' ').title()}) — {krow['application_code']}",
        message=body.public_notes or f"Your KYC status has been updated to {new_kyc_stat}.",
        app_code=krow["application_code"],
    )
    await record_platform_audit(actor, f"PARTNER_KYC_{act.upper()}", "partner_kyc_records", kyc_id, request=request)
    return {"success": True, "data": {"kyc_id": kyc_id, "verification_status": new_kyc_stat}}


@router.get("/api/v1/admin/partners/loans")
async def admin_list_partner_loans(
    status: Optional[str] = None,
    search: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("partner.loan.review", "partner.loan.approve", "partner.application.view")),
):
    _require_hq_admin(actor)
    clauses = ["a.deleted_at IS NULL"]
    params: List[Any] = []
    if status and status.lower() != "all":
        clauses.append("l.status = %s")
        params.append(status.upper())
    if search:
        like = f"%{search.strip()}%"
        clauses.append("(l.loan_reference ILIKE %s OR l.applicant_name ILIKE %s OR a.application_code ILIKE %s)")
        params.extend([like, like, like])

    rows = await exec_sql(
        f"""
        SELECT l.id::text, l.loan_reference, l.application_id::text, a.application_code,
               l.applicant_name, l.registration_type, l.earning_type,
               l.annual_income_or_turnover, l.investment_budget,
               l.requested_financing_amount::float8, l.plan_code, l.zone_summary,
               l.status, l.assigned_finance_reviewer_id::text, l.public_comments,
               l.internal_comments, l.submitted_at, l.decided_at, a.email, a.phone
        FROM public.partner_loan_applications l
        JOIN public.partner_applications a ON a.id = l.application_id
        WHERE {' AND '.join(clauses)}
        ORDER BY l.submitted_at DESC LIMIT 200;
        """,
        tuple(params),
    )
    return {"success": True, "data": rows}


@router.post("/api/v1/admin/partners/loans/{loan_id}/decision")
async def admin_decide_partner_loan(
    loan_id: str,
    body: AdminLoanDecisionRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.loan.review", "partner.loan.approve")),
):
    _require_hq_admin(actor)
    loan = await exec_one(
        """
        SELECT l.*, l.id::text AS lid, l.application_id::text AS app_id, a.application_code, a.email, a.phone
        FROM public.partner_loan_applications l
        JOIN public.partner_applications a ON a.id = l.application_id
        WHERE l.id = %s::uuid;
        """,
        (loan_id,),
    )
    if not loan:
        raise HTTPException(status_code=404, detail="Loan application not found")

    act = body.action.strip().lower()
    prev_loan_stat = loan["status"]

    if act == "assign_reviewer":
        if not _safe_uuid(body.finance_reviewer_id):
            raise HTTPException(status_code=400, detail="Valid finance_reviewer_id required")
        await exec_sql("UPDATE public.partner_loan_applications SET assigned_finance_reviewer_id = %s::uuid, updated_at = NOW() WHERE id = %s::uuid;", (body.finance_reviewer_id, loan_id), fetch=False)
        return {"success": True, "data": {"loan_id": loan_id, "assigned_finance_reviewer_id": body.finance_reviewer_id}}

    loan_to_app_map = {
        "under_review": ("UNDER_REVIEW", "LOAN_UNDER_REVIEW"),
        "request_documents": ("DOCUMENTS_REQUIRED", "LOAN_DOCUMENTS_REQUIRED"),
        "approve": ("APPROVED", "LOAN_APPROVED"),
        "reject": ("REJECTED", "LOAN_REJECTED"),
    }
    if act not in loan_to_app_map:
        raise HTTPException(status_code=400, detail="Invalid loan decision action")

    new_loan_stat, new_app_stat = loan_to_app_map[act]
    await exec_sql(
        """
        UPDATE public.partner_loan_applications
        SET status = %s,
            public_comments = COALESCE(NULLIF(%s, ''), public_comments),
            internal_comments = COALESCE(NULLIF(%s, ''), internal_comments),
            decision_reason = COALESCE(NULLIF(%s, ''), decision_reason),
            decided_by = CASE WHEN %s IN ('APPROVED', 'REJECTED') THEN %s::uuid ELSE decided_by END,
            decided_at = CASE WHEN %s IN ('APPROVED', 'REJECTED') THEN NOW() ELSE decided_at END,
            updated_at = NOW()
        WHERE id = %s::uuid;
        """,
        (new_loan_stat, body.public_comment, body.internal_comment, body.public_comment, new_loan_stat, str(actor["id"]), new_loan_stat, loan_id),
        fetch=False,
    )
    await exec_sql(
        """
        INSERT INTO public.partner_loan_reviews (loan_application_id, reviewer_id, reviewer_name, action, previous_status, new_status, is_public, comment)
        VALUES (%s::uuid, %s::uuid, %s, %s, %s, %s, %s, %s);
        """,
        (loan_id, str(actor["id"]), actor.get("full_name") or actor["email"], act, prev_loan_stat, new_loan_stat, bool(body.public_comment), body.public_comment or body.internal_comment or f"Loan status -> {new_loan_stat}"),
        fetch=False,
    )
    await _transition_app_status(
        app_id=loan["app_id"],
        new_status=new_app_stat,
        actor_id=str(actor["id"]),
        actor_email=actor["email"],
        actor_role="finance_reviewer",
        reason=body.public_comment or f"Loan status updated to {new_loan_stat}",
        extra_updates={"public_review_comment": body.public_comment or ""},
    )

    activation_res = None
    if act == "approve":
        act_check = await call_sp("fn_activate_partner_from_application", "%s::UUID, %s::UUID", (loan["app_id"], str(actor["id"])))
        if isinstance(act_check, dict) and act_check.get("success"):
            activation_res = act_check
            app_full = await exec_one("SELECT *, id::text AS id_str FROM public.partner_applications WHERE id = %s::uuid;", (loan["app_id"],))
            await _sync_activated_partner_downstream(str(act_check["partner_id"]), app_full or {})

    await _notify_applicant(
        email=loan.get("email"),
        phone=loan.get("phone"),
        subject=f"Partner Loan {new_loan_stat.replace('_', ' ').title()} — {loan['loan_reference']}",
        message=body.public_comment or f"Your loan application {loan['loan_reference']} status is now {new_loan_stat}.",
        app_code=loan["loan_reference"],
    )
    await record_platform_audit(actor, f"PARTNER_LOAN_{act.upper()}", "partner_loan_applications", loan_id, request=request)
    return {"success": True, "data": {"loan_id": loan_id, "status": new_loan_stat, "activation": activation_res}}


@router.get("/api/v1/admin/partners/zones")
async def admin_list_partner_zones(
    actor: dict = Depends(require_platform_permission("partner.zone.manage", "partner.application.view")),
):
    _require_hq_admin(actor)
    rows = await exec_sql(
        """
        SELECT z.id::text, z.zone_code, z.zone_name, z.zone_type, z.country, z.state, z.district, z.city,
               z.pincode, z.coverage_radius_km, z.is_exclusive, z.is_active, z.availability_status,
               z.zone_surcharge::float8, z.restrictions, z.assigned_partner_id::text,
               mp.company_name AS assigned_partner_name, z.override_reason, z.updated_at
        FROM public.partner_zones z
        LEFT JOIN public.master_partners mp ON mp.id = z.assigned_partner_id
        ORDER BY z.zone_type, z.country, z.state, z.zone_name;
        """
    )
    return {"success": True, "data": rows}


@router.post("/api/v1/admin/partners/zones")
async def admin_upsert_partner_zone(
    body: AdminZoneUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.zone.manage")),
):
    _require_hq_admin(actor)
    if body.assigned_partner_id and body.is_exclusive:
        conflict = await exec_one(
            """
            SELECT id::text, zone_code, assigned_partner_id::text
            FROM public.partner_zones
            WHERE is_exclusive = TRUE
              AND is_active = TRUE
              AND id IS DISTINCT FROM %s::uuid
              AND LOWER(country) = LOWER(%s)
              AND LOWER(COALESCE(pincode, '')) = LOWER(COALESCE(%s, ''))
              AND assigned_partner_id IS NOT NULL
              AND assigned_partner_id <> %s::uuid
            LIMIT 1;
            """,
            (_safe_uuid(body.zone_id), body.country, body.pincode, _safe_uuid(body.assigned_partner_id)),
        )
        if conflict and not (body.override_reason or "").strip():
            raise HTTPException(
                status_code=409,
                detail=f"Exclusive territory overlap detected with zone {conflict['zone_code']}. Supply an override_reason to force assignment.",
            )

    if body.zone_id and _safe_uuid(body.zone_id):
        saved = await exec_one(
            """
            UPDATE public.partner_zones
            SET zone_name = %s, zone_type = %s, country = %s, state = %s, district = %s, city = %s,
                pincode = %s, coverage_radius_km = %s, is_exclusive = %s, is_active = %s,
                availability_status = %s, zone_surcharge = %s, restrictions = %s,
                assigned_partner_id = %s::uuid, override_reason = COALESCE(%s, override_reason),
                updated_by = %s::uuid, updated_at = NOW()
            WHERE id = %s::uuid
            RETURNING id::text, zone_code, zone_name, availability_status;
            """,
            (
                body.zone_name, body.zone_type, body.country, body.state, body.district, body.city,
                body.pincode, body.coverage_radius_km, body.is_exclusive, body.is_active,
                body.availability_status, body.zone_surcharge, body.restrictions,
                _safe_uuid(body.assigned_partner_id), body.override_reason, str(actor["id"]), body.zone_id,
            ),
        )
    else:
        saved = await exec_one(
            """
            INSERT INTO public.partner_zones (
                zone_code, zone_name, zone_type, country, state, district, city, pincode,
                coverage_radius_km, is_exclusive, is_active, availability_status, zone_surcharge,
                restrictions, assigned_partner_id, override_reason, created_by
            ) VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s::uuid, %s, %s::uuid)
            ON CONFLICT (zone_code) DO UPDATE SET
                zone_name = EXCLUDED.zone_name, is_active = EXCLUDED.is_active, zone_surcharge = EXCLUDED.zone_surcharge, updated_at = NOW()
            RETURNING id::text, zone_code, zone_name, availability_status;
            """,
            (
                body.zone_code.strip().upper(), body.zone_name, body.zone_type, body.country, body.state, body.district, body.city,
                body.pincode, body.coverage_radius_km, body.is_exclusive, body.is_active,
                body.availability_status, body.zone_surcharge, body.restrictions,
                _safe_uuid(body.assigned_partner_id), body.override_reason, str(actor["id"]),
            ),
        )
    await record_platform_audit(actor, "PARTNER_ZONE_SAVED", "partner_zones", str((saved or {}).get("id")), reason=body.override_reason, request=request)
    return {"success": True, "data": saved}


@router.get("/api/v1/admin/partners/plans")
async def admin_list_partner_plans(
    actor: dict = Depends(require_platform_permission("partner.plan.manage", "partner.application.view")),
):
    _require_hq_admin(actor)
    plans = await exec_sql(
        """
        SELECT id::text, code, name, description, program_code, plan_tier,
               COALESCE(NULLIF(one_time_fee, 0), annual_fee)::float8 AS one_time_fee,
               monthly_fee::float8, annual_fee::float8, tax_rate_pct::float8,
               default_revenue_share_pct::float8, max_institutes, max_students,
               supports_dedicated_zone, exclusive_zone_eligible, support_level,
               training_entitlement, product_access, benefits, limits_json,
               version_number, is_recommended, is_active, updated_at
        FROM public.partner_plans
        ORDER BY sort_order ASC, created_at ASC;
        """
    )
    versions = await exec_sql(
        "SELECT id::text, plan_code, version_number, snapshot, change_summary, created_at FROM public.partner_plan_versions ORDER BY created_at DESC LIMIT 50;"
    )
    return {"success": True, "data": {"plans": plans, "versions": versions}}


@router.post("/api/v1/admin/partners/plans")
async def admin_upsert_partner_plan(
    body: AdminPlanUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.plan.manage")),
):
    _require_hq_admin(actor)
    existing = await exec_one("SELECT id::text, version_number FROM public.partner_plans WHERE code = %s;", (body.code,))
    next_ver = int(existing["version_number"]) + 1 if existing else 1
    plan = await exec_one(
        """
        INSERT INTO public.partner_plans (
            code, name, description, program_code, plan_tier, one_time_fee, monthly_fee, annual_fee,
            tax_rate_pct, default_revenue_share_pct, max_institutes, max_students,
            supports_dedicated_zone, exclusive_zone_eligible, support_level, training_entitlement,
            product_access, benefits, features, limits_json, version_number, is_recommended, is_active, updated_at
        ) VALUES (
            %s, %s, %s, 'edushamiit', %s, %s, %s, %s,
            %s, %s, %s, %s, %s, %s, %s, %s,
            %s::jsonb, %s::jsonb, %s::jsonb, %s::jsonb, %s, %s, %s, NOW()
        )
        ON CONFLICT (code) DO UPDATE SET
            name = EXCLUDED.name, description = EXCLUDED.description, plan_tier = EXCLUDED.plan_tier,
            one_time_fee = EXCLUDED.one_time_fee, monthly_fee = EXCLUDED.monthly_fee, annual_fee = EXCLUDED.annual_fee,
            tax_rate_pct = EXCLUDED.tax_rate_pct, default_revenue_share_pct = EXCLUDED.default_revenue_share_pct,
            max_institutes = EXCLUDED.max_institutes, max_students = EXCLUDED.max_students,
            supports_dedicated_zone = EXCLUDED.supports_dedicated_zone, exclusive_zone_eligible = EXCLUDED.exclusive_zone_eligible,
            support_level = EXCLUDED.support_level, training_entitlement = EXCLUDED.training_entitlement,
            product_access = EXCLUDED.product_access, benefits = EXCLUDED.benefits, features = EXCLUDED.features,
            limits_json = EXCLUDED.limits_json, version_number = %s, is_recommended = EXCLUDED.is_recommended,
            is_active = EXCLUDED.is_active, updated_at = NOW()
        RETURNING id::text, code, name, version_number, one_time_fee::float8;
        """,
        (
            body.code.strip(), body.name.strip(), body.description, body.plan_tier,
            body.one_time_fee, body.monthly_fee, body.annual_fee, body.tax_rate_pct,
            body.default_revenue_share_pct, body.max_institutes, body.max_students,
            body.supports_dedicated_zone, body.exclusive_zone_eligible, body.support_level, body.training_entitlement,
            json.dumps(body.product_access), json.dumps(body.benefits), json.dumps(body.benefits), json.dumps(body.limits_json),
            next_ver, body.is_recommended, body.is_active, next_ver,
        ),
    )
    await exec_sql(
        """
        INSERT INTO public.partner_plan_versions (plan_id, plan_code, version_number, snapshot, change_summary, created_by)
        VALUES (%s::uuid, %s, %s, %s::jsonb, %s, %s::uuid);
        """,
        (plan["id"], body.code.strip(), next_ver, json.dumps(body.model_dump()), body.change_summary, str(actor["id"])),
        fetch=False,
    )
    await record_platform_audit(actor, "PARTNER_PLAN_VERSION_SAVED", "partner_plans", plan["id"], reason=body.change_summary, request=request)
    return {"success": True, "data": plan}


@router.get("/api/v1/admin/partners/payments")
async def admin_list_partner_payments(
    status: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("partner.payment.view", "partner.application.view")),
):
    _require_hq_admin(actor)
    clauses = ["1=1"]
    params: List[Any] = []
    if status and status.lower() != "all":
        clauses.append("p.status = %s")
        params.append(status.lower())
    rows = await exec_sql(
        f"""
        SELECT p.id::text, p.transaction_ref, p.application_id::text, a.application_code,
               COALESCE(NULLIF(a.legal_business_name, ''), NULLIF(a.full_name, ''), 'Applicant') AS applicant_name,
               p.partner_id::text, p.plan_code, p.base_amount::float8, p.zone_surcharge::float8,
               p.tax_amount::float8, p.discount_amount::float8, p.total_amount::float8,
               p.payment_method, p.gateway_name, p.gateway_order_id, p.gateway_payment_id,
               p.gateway_signature_verified, p.status, p.refund_amount::float8, p.paid_at, p.created_at
        FROM public.partner_payments p
        JOIN public.partner_applications a ON a.id = p.application_id
        WHERE {' AND '.join(clauses)}
        ORDER BY p.created_at DESC LIMIT 200;
        """,
        tuple(params),
    )
    return {"success": True, "data": rows}


@router.post("/api/v1/admin/partners/payments/{payment_id}/reconcile")
async def admin_reconcile_partner_payment(
    payment_id: str,
    body: AdminPaymentReconcileRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.payment.reconcile")),
):
    _require_hq_admin(actor)
    pay = await exec_one(
        """
        SELECT id::text, application_id::text, partner_id::text, transaction_ref, plan_code,
               base_amount::float8, zone_surcharge::float8, tax_amount::float8, total_amount::float8, status
        FROM public.partner_payments WHERE id = %s::uuid;
        """,
        (payment_id,),
    )
    if not pay:
        raise HTTPException(status_code=404, detail="Payment record not found")

    act = body.action.strip().lower()
    if act == "verify":
        res = await _finalize_verified_payment(
            pay_row=pay,
            gateway_payment_id=body.reference or pay["transaction_ref"],
            sig_verified=False,
            actor_id=str(actor["id"]),
            reconcile_reason=body.reason or "Manual admin payment reconciliation",
        )
        await record_platform_audit(actor, "PARTNER_PAYMENT_RECONCILED", "partner_payments", payment_id, reason=body.reason, request=request)
        return {"success": True, "data": res}
    if act == "fail":
        await exec_sql("UPDATE public.partner_payments SET status = 'failed', failure_reason = %s, updated_at = NOW() WHERE id = %s::uuid;", (body.reason or "Rejected by Finance", payment_id), fetch=False)
        await record_platform_audit(actor, "PARTNER_PAYMENT_FAILED", "partner_payments", payment_id, reason=body.reason, request=request)
        return {"success": True, "data": {"status": "failed"}}
    if act in ("refund", "partial_refund"):
        max_amt = float(pay["total_amount"])
        ref_amt = max_amt if act == "refund" else float(body.refund_amount or 0)
        if ref_amt <= 0 or ref_amt > max_amt:
            raise HTTPException(status_code=400, detail="Valid refund_amount required")
        new_st = "refunded" if ref_amt >= max_amt else "partially_refunded"
        await exec_sql(
            "UPDATE public.partner_payments SET status = %s, refund_amount = %s, refund_reason = %s, reconciled_by = %s::uuid, updated_at = NOW() WHERE id = %s::uuid;",
            (new_st, ref_amt, body.reason or "Admin refund recorded", str(actor["id"]), payment_id),
            fetch=False,
        )
        await record_platform_audit(actor, f"PARTNER_PAYMENT_{new_st.upper()}", "partner_payments", payment_id, reason=body.reason, request=request)
        return {"success": True, "data": {"status": new_st, "refund_amount": ref_amt}}
    raise HTTPException(status_code=400, detail="Invalid payment action")


@router.post("/api/v1/admin/partners/activation/{app_id}")
async def admin_activate_partner(
    app_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.activate")),
):
    _require_hq_admin(actor)
    res = await call_sp("fn_activate_partner_from_application", "%s::UUID, %s::UUID", (app_id, str(actor["id"])))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error") or "Activation prerequisites not satisfied")
    if not res.get("idempotent"):
        app_full = await exec_one("SELECT *, id::text AS id_str FROM public.partner_applications WHERE id = %s::uuid;", (app_id,))
        await _sync_activated_partner_downstream(str(res["partner_id"]), app_full or {})
    await record_platform_audit(actor, "PARTNER_ACTIVATED_FROM_APP", "partner_applications", app_id, request=request, metadata=res)
    return {"success": True, "data": res}


@router.get("/api/v1/admin/partners/settings")
async def admin_get_partner_onboarding_settings(
    actor: dict = Depends(require_platform_permission("partner.plan.manage", "partner.application.view")),
):
    _require_hq_admin(actor)
    rows = await exec_sql("SELECT config_key, config_value, description, updated_at FROM public.partner_onboarding_configs ORDER BY config_key;")
    return {"success": True, "data": rows}


@router.put("/api/v1/admin/partners/settings/{config_key}")
async def admin_update_partner_onboarding_settings(
    config_key: str,
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.plan.manage")),
):
    _require_hq_admin(actor)
    await exec_sql(
        """
        INSERT INTO public.partner_onboarding_configs (config_key, config_value, updated_by, updated_at)
        VALUES (%s, %s::jsonb, %s::uuid, NOW())
        ON CONFLICT (config_key) DO UPDATE SET
            config_value = EXCLUDED.config_value,
            updated_by = EXCLUDED.updated_by,
            updated_at = NOW();
        """,
        (config_key.strip(), json.dumps(payload), str(actor["id"])),
        fetch=False,
    )
    await record_platform_audit(actor, "PARTNER_SETTINGS_UPDATED", "partner_onboarding_configs", config_key, request=request)
    return {"success": True, "data": {"config_key": config_key}}


@router.get("/api/v1/admin/partners/audit-logs")
async def admin_partner_audit_logs(
    actor: dict = Depends(require_platform_permission("partner.reports.view", "master.partners.read")),
):
    _require_hq_admin(actor)
    status_hist = await exec_sql(
        """
        SELECT h.id::text, a.application_code, h.previous_status, h.new_status, h.actor_email,
               h.actor_role, h.reason, h.is_public, h.created_at
        FROM public.partner_status_history h
        JOIN public.partner_applications a ON a.id = h.application_id
        ORDER BY h.created_at DESC LIMIT 150;
        """
    )
    return {"success": True, "data": status_hist}


@router.get("/api/v1/admin/partners/reports/export")
async def admin_export_partner_onboarding_csv(
    actor: dict = Depends(require_platform_permission("partner.reports.view", "partner.application.view")),
):
    _require_hq_admin(actor)
    rows = await exec_sql(
        """
        SELECT application_code, registration_type, COALESCE(NULLIF(legal_business_name, ''), full_name) AS applicant,
               email, funding_type, plan_code, zone_summary, status, kyc_status, total_payable::float8, partner_code, created_at
        FROM public.partner_applications
        WHERE deleted_at IS NULL
        ORDER BY created_at DESC;
        """
    )
    buf = io.StringIO()
    w = SafeCsvWriter(buf)
    w.writerow(["ApplicationID", "Type", "Applicant", "Email", "Funding", "Plan", "Zone", "Status", "KYC", "TotalPayableINR", "PartnerCode", "CreatedAt"])
    for r in rows:
        w.writerow([
            r["application_code"], r["registration_type"], r["applicant"], _mask_email(r["email"] or ""),
            r["funding_type"], r["plan_code"], r["zone_summary"], r["status"], r["kyc_status"],
            r["total_payable"], r["partner_code"] or "", r["created_at"],
        ])
    buf.seek(0)
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": "attachment; filename=edushamiit_partner_onboarding_report.csv"},
    )

"""
SHAMIIT EduSHAMIIT ERP Partner Onboarding, KYC, Zones, Plans, Payments, Loans
& Admin Lifecycle Router
==============================================================================
Implements the complete public self-serve partner onboarding pipeline
(`/api/v1/partners/*`) and Master Admin review/governance lifecycle
(`/api/v1/admin/partners/*`) backed strictly by PostgreSQL stored functions,
private Storage, Vault credentials, HMAC-signed payment webhooks, transactional
provisioning outbox, RBAC, and audit logs.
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
from datetime import datetime, timezone
from typing import Any, Dict, List, Optional

from fastapi import APIRouter, Depends, File, Form, Header, HTTPException, Query, Request, UploadFile
from fastapi.responses import HTMLResponse, Response, StreamingResponse
from pydantic import BaseModel

from app.config import settings
from app.core.platform_security import record_platform_audit, require_platform_permission
from app.services.db_pool import call_sp, exec_sql
from app.services.email_service import get_email_service
from app.services.notification_hub import emit_company_usecase_notifications
from app.services.partner_provisioning_worker import (
    enqueue_and_run_partner_provisioning,
    process_partner_provisioning_outbox_batch,
)
from app.services.supabase_service import storage_download_object, storage_upload_object
from app.services.upi_service import generate_upi_qr_data
from app.utils.csv_safety import SafeCsvWriter

logger = logging.getLogger(__name__)
router = APIRouter(tags=["Partner Onboarding & Admin Lifecycle"])

_PAN_RE = re.compile(r"^[A-Z]{5}\d{4}[A-Z]$")
_AADHAAR_RE = re.compile(r"^\d{12}$")
_GSTIN_RE = re.compile(r"^\d{2}[A-Z]{5}\d{4}[A-Z][1-9A-Z]Z[0-9A-Z]$")
_INTL_ID_RE = re.compile(r"^[A-Z0-9][A-Z0-9\-\s]{3,30}$")
_INTL_TAX_RE = re.compile(r"^[A-Z0-9][A-Z0-9\-\/\s]{3,30}$")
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
    if len(clean) > 4:
        return f"{clean[:2]}****{clean[-2:]}"
    return clean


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


def _mask_name(raw: str) -> str:
    parts = [p for p in (raw or "").strip().split() if p]
    if not parts:
        return "Partner Applicant"
    masked = []
    for p in parts[:3]:
        if len(p) <= 2:
            masked.append(p[0] + "*")
        else:
            masked.append(p[:2] + "*" * min(len(p) - 2, 5))
    return " ".join(masked)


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
    val = await call_sp("fn_partner_get_config", "%s", (config_key,))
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
    res = await call_sp(
        "fn_partner_transition_app_status",
        "%s::UUID, %s, %s::UUID, %s, %s, %s, %s::BOOLEAN, %s::JSONB, %s::JSONB",
        (
            app_id,
            new_status,
            _safe_uuid(actor_id),
            actor_email,
            actor_role,
            reason,
            bool(is_public),
            json.dumps(extra_updates or {}, default=str),
            json.dumps(metadata or {}, default=str),
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(
            status_code=int(res.get("status_code") or 400),
            detail=res.get("error") or f"Unable to transition partner status to {new_status}",
        )
    return res


async def _notify_applicant(
    *,
    email: Optional[str],
    phone: Optional[str],
    subject: str,
    message: str,
    app_code: str = "",
) -> Dict[str, Any]:
    """Dispatch configurable multi-channel notifications safely without blocking API calls."""
    channels: Dict[str, Any] = {
        "email": False,
        "email_timed_out": False,
        "sms": False,
        "whatsapp": False,
    }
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
                    timeout=45.0,
                )
            )
        except asyncio.TimeoutError:
            # SMTP thread may still finish sending in background — mark ambiguous so caller does NOT spam retries
            channels["email_timed_out"] = True
            logger.warning("[partner_onboarding] email notify timed out waiting for SMTP thread (%s)", clean_email)
        except Exception as exc:
            logger.warning("[partner_onboarding] email notify error (%s): %s", clean_email, exc)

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
    student_tier_code: Optional[str] = None,
    region_market: Optional[str] = None,
    zone_id: Optional[str] = None,
    zone_type: str = "domestic",
    wants_dedicated_zone: bool = False,
    coupon_code: Optional[str] = None,
    applicant_email: Optional[str] = None,
) -> Dict[str, Any]:
    pricing = await call_sp(
        "fn_validate_and_calculate_partner_pricing",
        "%s, %s, %s, %s::UUID, %s::BOOLEAN, %s, %s, %s",
        (
            plan_code,
            student_tier_code,
            region_market or ("international" if zone_type == "international" else "india"),
            _safe_uuid(zone_id),
            bool(wants_dedicated_zone),
            zone_type or "domestic",
            coupon_code,
            applicant_email,
        ),
    ) or {}
    if not isinstance(pricing, dict) or not pricing.get("success"):
        raise HTTPException(
            status_code=int((pricing or {}).get("status_code") or 404),
            detail=(pricing or {}).get("error") or f"Active partner plan '{plan_code}' not found",
        )
    return pricing


async def _authorize_applicant_access(app_id: str, resume_token: Optional[str]) -> Dict[str, Any]:
    uid = _safe_uuid(app_id)
    if not uid:
        raise HTTPException(status_code=404, detail="Partner application not found")
    row = await call_sp("fn_partner_authorize_access", "%s::UUID", (uid,))
    if not isinstance(row, dict) or not row.get("id"):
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
    is_india = str(app_row.get("country") or "India").strip().lower() == "india"
    address_ok = bool(
        (app_row.get("address") or "").strip()
        and ((app_row.get("state") or "").strip() or (not is_india and (app_row.get("city") or "").strip()))
        and (app_row.get("pincode") or "").strip()
    )
    pan_masked = (
        app_row.get("pan_masked")
        or app_row.get("tax_id_masked")
        or (kyc_row or {}).get("pan_masked")
        or (kyc_row or {}).get("tax_id_masked")
        or ""
    ).strip()
    aadhaar_last4 = (app_row.get("aadhaar_last4") or (kyc_row or {}).get("aadhaar_last4") or "").strip()
    if is_india:
        pan_ok = bool(pan_masked)
        aadhaar_ok = True if reg_type == "business" else bool(aadhaar_last4)
        has_kyc = pan_ok and aadhaar_ok
    else:
        has_intl_tax = bool(pan_masked or (app_row.get("business_registration_number") or "").strip() or (app_row.get("gstin") or "").strip())
        has_kyc = has_intl_tax if reg_type == "business" else bool(aadhaar_last4)
    consent_ok = bool(app_row.get("declarations_accepted")) and bool(app_row.get("terms_accepted"))

    step1_details_done = identity_ok and address_ok and has_kyc and consent_ok
    step1_done = step1_details_done and email_verified
    step2_done = bool((app_row.get("funding_type") or "").strip()) and (
        int(app_row.get("current_step") or 1) >= 3
        or bool((app_row.get("business_category") or "").strip())
        or bool((app_row.get("business_experience") or "").strip())
        or bool((app_row.get("annual_income_range") or "").strip())
        or bool((app_row.get("annual_turnover_range") or "").strip())
        or bool((app_row.get("earning_type") or "").strip())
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
        "PARTNER_ACTIVATION_PENDING",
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
    if not has_kyc:
        missing_items.append("Complete PAN & Aadhaar KYC details")
    if not consent_ok:
        missing_items.append("Accept Partner Declarations and Terms & Conditions")
    if status_upper == "KYC_DOCUMENTS_REQUIRED":
        missing_items.append("Upload requested additional KYC verification documents")
    if not step2_done:
        missing_items.append("Complete Financial & Funding profile (Step 2)")
    if not step3_done:
        missing_items.append("Select Territory & Partner Plan (Step 3)")
    if not step4_done:
        missing_items.append("Complete Payment or Loan Submission (Step 4)")

    if not step1_done or status_upper == "KYC_DOCUMENTS_REQUIRED":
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
    """Ensure dedicated partner domain/subdomain, create invitation via SP & persist provisioning outbox."""
    from app.middleware.auth import get_central_login_url
    from app.services.domain_service import ensure_partner_portal_domain, sync_nginx_portal_map

    email = (app_row.get("email") or "").strip().lower()
    phone = (app_row.get("phone") or "").strip()
    owner_name = (
        app_row.get("authorized_representative")
        or app_row.get("full_name")
        or app_row.get("legal_business_name")
        or "Partner"
    ).strip()
    company_name = (app_row.get("legal_business_name") or app_row.get("full_name") or "EduSHAMIIT Partner").strip()
    app_id = _safe_uuid(app_row.get("id_str") or app_row.get("id"))
    app_code = str(app_row.get("application_code") or "").strip()
    partner_code = str(app_row.get("partner_code") or partner_id[:8]).strip()
    primary_domain = await ensure_partner_portal_domain(
        partner_id=partner_id,
        company_name=company_name,
        partner_code=partner_code,
        explicit_domain=app_row.get("primary_domain"),
    )
    try:
        await sync_nginx_portal_map()
    except Exception:
        pass
    portal_login_url = f"https://{primary_domain}/login"
    invite_token = None
    activate_url = ""

    if email and "@" in email:
        invite_token = secrets.token_urlsafe(24)
        await call_sp(
            "fn_partner_create_invitation",
            "%s::UUID, %s, %s, %s, %s",
            (partner_id, email, owner_name, phone, hashlib.sha256(invite_token.encode()).hexdigest()),
        )
        activate_url = get_central_login_url(f"/activate-partner?token={invite_token}")

    address_parts = [
        (app_row.get("address") or "").strip(),
        (app_row.get("city") or app_row.get("district") or "").strip(),
        (app_row.get("state") or "").strip(),
        (app_row.get("country") or "").strip(),
        (app_row.get("pincode") or "").strip(),
    ]
    full_address = ", ".join([p for p in address_parts if p])

    base_payload = {
        "email": email,
        "phone": phone,
        "contact_email": email,
        "contact_phone": phone,
        "address": full_address,
        "city": (app_row.get("city") or app_row.get("district") or "").strip(),
        "state": (app_row.get("state") or "").strip(),
        "country": (app_row.get("country") or "India").strip(),
        "pincode": (app_row.get("pincode") or "").strip(),
        "owner_name": owner_name,
        "company_name": company_name,
        "partner_code": partner_code,
        "application_code": app_code,
        "primary_domain": primary_domain,
        "portal_login_url": portal_login_url,
        "activate_url": activate_url,
    }
    tasks: Dict[str, Dict[str, Any]] = {
        "central_identity_sync": base_payload,
        "federated_edge_sync": base_payload,
    }
    if invite_token and activate_url:
        tasks["welcome_invite"] = base_payload

    provisioning_status = await enqueue_and_run_partner_provisioning(
        partner_id=partner_id,
        application_id=app_id,
        tasks=tasks,
    )
    return {
        "invite_token": invite_token,
        "primary_domain": primary_domain,
        "portal_login_url": portal_login_url,
        "provisioning_status": provisioning_status,
    }


# ---------------------------------------------------------------------------
# Pydantic Models — Public Onboarding
# ---------------------------------------------------------------------------
class ApplicationCreateRequest(BaseModel):
    registration_type: str = "individual"
    email: Optional[str] = None
    phone: Optional[str] = None
    application_code: Optional[str] = None
    email_verification_token: Optional[str] = None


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
    msme_number: Optional[str] = ""
    email: str = ""
    phone: str = ""
    address: Optional[str] = ""
    country: str = "India"
    country_code: Optional[str] = ""
    id_proof_type: Optional[str] = ""
    state: Optional[str] = ""
    district: Optional[str] = ""
    city: Optional[str] = ""
    pincode: Optional[str] = ""
    pan_number: Optional[str] = ""
    aadhaar_number: Optional[str] = ""
    owner_pan_number: Optional[str] = ""
    owner_aadhaar_number: Optional[str] = ""
    tax_id_number: Optional[str] = ""
    national_id_number: Optional[str] = ""
    require_business_docs: bool = False
    declarations_accepted: bool = False
    terms_accepted: bool = False


class SendOtpRequest(BaseModel):
    application_id: Optional[str] = None
    channel: str  # email | mobile
    target_value: str


class VerifyOtpRequest(BaseModel):
    application_id: Optional[str] = None
    channel: str  # email | mobile
    otp_code: str
    target_value: Optional[str] = None


class ResumeOtpVerifyRequest(BaseModel):
    otp_code: str


class FinancialDetailsRequest(BaseModel):
    earning_type: Optional[str] = ""
    annual_income_range: Optional[str] = ""
    annual_turnover_range: Optional[str] = ""
    business_category: Optional[str] = ""
    business_experience: Optional[str] = ""
    investment_budget: Optional[str] = ""
    funding_type: str  # self_funded | loan
    draft_save: bool = False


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
    draft_save: bool = False


class PlanSelectRequest(BaseModel):
    application_id: str
    plan_code: str
    student_tier_code: Optional[str] = None
    region_market: Optional[str] = None
    coupon_code: Optional[str] = None
    draft_save: bool = False


class PlanPreviewRequest(BaseModel):
    application_id: str
    plan_code: str
    student_tier_code: Optional[str] = None
    region_market: Optional[str] = None
    coupon_code: Optional[str] = None
    zone_id: Optional[str] = None
    wants_dedicated_zone: Optional[bool] = None
    zone_type: Optional[str] = None


class PaymentInitiateRequest(BaseModel):
    application_id: str
    payment_method: str = "upi"  # upi | card | netbanking | razorpay | zoho_payments | smart_collect
    gateway_provider: Optional[str] = None  # Ignored when Portal locks gateway choice
    bank_code: Optional[str] = None
    bank_name: Optional[str] = None
    card_holder_name: Optional[str] = None
    card_network_hint: Optional[str] = None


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
    action: str  # assign_reviewer | request_info | approve | reject | add_note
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
    plan_id: Optional[str] = None
    code: str
    name: str
    description: str = ""
    plan_type: str = "partner"
    plan_tier: str = "standard"
    market_region: str = "all"
    country_code: Optional[str] = None
    country_name: Optional[str] = None
    currency: str = "INR"
    actual_price: float = 0.0
    current_price: float = 0.0
    actual_price_inr: float = 0.0
    current_price_inr: float = 49990.0
    actual_price_usd: float = 0.0
    current_price_usd: float = 699.0
    tax_rate_pct: Optional[float] = None
    default_revenue_share_pct: Optional[float] = None
    max_institutes: Optional[int] = None
    max_students: Optional[int] = None
    max_users: Optional[int] = None
    is_unlimited_students: bool = False
    supports_dedicated_zone: bool = True
    exclusive_zone_eligible: bool = True
    support_level: Optional[str] = None
    training_entitlement: Optional[str] = None
    product_access: List[str] = ["edushamiit_erp"]
    benefits: List[str] = []
    custom_features: Optional[List[Dict[str, Any]]] = None
    limits_json: Dict[str, Any] = {}
    student_tiers: Optional[List[Dict[str, Any]]] = None
    expires_at: Optional[str] = None
    discount_expires_at: Optional[str] = None
    is_recommended: bool = False
    is_active: bool = True
    sort_order: int = 10
    change_summary: str = "Updated by admin"


class AdminPaymentReconcileRequest(BaseModel):
    action: str  # verify | fail | refund | partial_refund
    reference: Optional[str] = None
    refund_amount: Optional[float] = None
    reason: Optional[str] = None


class AdminApplicationUpsertRequest(BaseModel):
    application_id: Optional[str] = None
    application_code: Optional[str] = None
    registration_type: str = "individual"
    full_name: str = ""
    legal_business_name: str = ""
    authorized_representative: str = ""
    email: Optional[str] = None
    phone: str = ""
    email_verified: Optional[bool] = None
    phone_verified: Optional[bool] = None
    address: str = ""
    country: str = "India"
    state: str = ""
    district: str = ""
    city: str = ""
    pincode: str = ""
    funding_type: str = "self_funded"
    wants_dedicated_zone: Optional[bool] = None
    zone_type: str = "domestic"
    zone_id: Optional[str] = None
    zone_summary: str = ""
    plan_code: str = ""
    base_amount: Optional[float] = None
    zone_surcharge: Optional[float] = None
    tax_amount: Optional[float] = None
    total_payable: Optional[float] = None
    status: str = "DRAFT"
    kyc_status: str = "pending"
    public_review_comment: str = ""
    internal_notes: str = ""


class AdminKycUpsertRequest(BaseModel):
    kyc_id: Optional[str] = None
    application_id: Optional[str] = None
    pan_masked: Optional[str] = None
    aadhaar_last4: Optional[str] = None
    gstin: Optional[str] = None
    business_reg_number: Optional[str] = None
    verification_status: str = "pending"
    public_notes: Optional[str] = None
    reviewer_notes: Optional[str] = None


class AdminLoanUpsertRequest(BaseModel):
    loan_id: Optional[str] = None
    application_id: Optional[str] = None
    loan_reference: Optional[str] = None
    applicant_name: Optional[str] = None
    earning_type: Optional[str] = None
    annual_income_or_turnover: Optional[str] = None
    investment_budget: Optional[str] = None
    requested_financing_amount: Optional[float] = None
    plan_code: Optional[str] = None
    zone_summary: Optional[str] = None
    status: str = "SUBMITTED"
    public_comments: Optional[str] = None
    internal_comments: Optional[str] = None


class AdminPaymentUpsertRequest(BaseModel):
    payment_id: Optional[str] = None
    application_id: Optional[str] = None
    transaction_ref: Optional[str] = None
    plan_code: Optional[str] = None
    payment_method: str = "upi"
    gateway_name: str = "manual"
    gateway_order_id: Optional[str] = None
    gateway_payment_id: Optional[str] = None
    base_amount: Optional[float] = None
    zone_surcharge: Optional[float] = None
    tax_amount: Optional[float] = None
    discount_amount: Optional[float] = None
    total_amount: Optional[float] = None
    status: str = "pending"
    refund_amount: Optional[float] = None
    refund_reason: Optional[str] = None
    failure_reason: Optional[str] = None


class AdminOutboxUpsertRequest(BaseModel):
    outbox_id: Optional[str] = None
    partner_id: Optional[str] = None
    application_id: Optional[str] = None
    task_type: str = "welcome_invite"
    status: str = "pending"
    attempts: Optional[int] = None
    last_error: Optional[str] = None
    payload: Optional[Dict[str, Any]] = None


class AdminAuditLogUpsertRequest(BaseModel):
    log_id: Optional[str] = None
    application_id: Optional[str] = None
    previous_status: Optional[str] = None
    new_status: Optional[str] = None
    reason: str = ""
    is_public: bool = True


# ===========================================================================
# 1. PUBLIC & SELF-SERVE ONBOARDING ENDPOINTS (/api/v1/partners/*)
# ===========================================================================
@router.get("/api/v1/partners/public/program")
async def get_public_partner_program():
    bundle = await call_sp("fn_partner_get_public_program_bundle") or {}
    plans = bundle.get("plans") or []
    zones = bundle.get("zones") or []
    program_cfg = bundle.get("program_content") or {}
    financial_cfg = bundle.get("financial_criteria") or {}
    prereq_cfg = bundle.get("activation_prerequisites") or {}
    raw_lookups = bundle.get("lookups") or {}

    lookup_keys = (
        "GENDER",
        "PARTNER_BUSINESS_TYPE",
        "INDIA_STATE",
        "PARTNER_COUNTRY",
        "INTERNATIONAL_ID_TYPE",
        "NETBANKING_BANK",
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
    lookups: Dict[str, List[Dict[str, Any]]] = {k: list(raw_lookups.get(k) or []) for k in lookup_keys}

    from app.services.payment_gateway_orchestrator import get_gateway_runtime_overview
    gw_overview = await get_gateway_runtime_overview(refresh_vault=True)
    cms_support = await call_sp("fn_public_get_support_contact") or {}
    eff_phone = str(cms_support.get("phone") or "").strip() or prereq_cfg.get("support_phone") or "+91 95484 50539"
    eff_email = str(cms_support.get("email") or "").strip() or prereq_cfg.get("support_email") or "info@shamiit.com"
    if eff_phone in ("+91 98765 43210", "9876543210"):
        eff_phone = "+91 95484 50539"
    if eff_email.lower() in ("partners@edushamiit.com", "partners@shamiit.com"):
        eff_email = "info@shamiit.com"
    return {
        "success": True,
        "data": {
            "plans": plans,
            "zones": zones,
            "program": program_cfg,
            "financial_criteria": financial_cfg,
            "lookups": lookups,
            "support": {
                "phone": eff_phone,
                "email": eff_email,
                "whatsapp_href": str(cms_support.get("whatsapp_href") or "").strip(),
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
                    "allow_customer_gateway_choice": False,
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
async def create_or_resume_partner_application(
    body: ApplicationCreateRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    reg_type = (body.registration_type or "individual").strip().lower()
    if reg_type not in ("individual", "business"):
        raise HTTPException(status_code=400, detail="registration_type must be individual or business")

    clean_code = (body.application_code or "").strip()
    clean_email = (body.email or "").strip().lower()
    raw_email_ver_tok = (body.email_verification_token or "").strip()

    # Strictly block creating any new empty/unverified DRAFT row in partner_applications
    if not clean_code:
        if not clean_email or not _EMAIL_RE.match(clean_email) or not raw_email_ver_tok:
            raise HTTPException(
                status_code=403,
                detail="Email OTP verification is required before creating a partner onboarding draft.",
            )

    year = datetime.now(timezone.utc).year
    app_code = clean_code or f"ESH-{year}-{secrets.token_hex(3).upper()}"
    resume_tok = secrets.token_urlsafe(24)
    provided_tok_hash = _hash_secret(x_onboarding_token.strip()) if x_onboarding_token else ""
    email_ver_tok_hash = _hash_secret(raw_email_ver_tok) if raw_email_ver_tok else ""

    res = await call_sp(
        "fn_partner_app_create_or_resume",
        "%s, %s, %s, %s, %s, %s, %s",
        (
            reg_type,
            app_code,
            _hash_secret(resume_tok),
            provided_tok_hash,
            clean_email,
            (body.phone or "").strip(),
            email_ver_tok_hash,
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(
            status_code=int(res.get("status_code") or 403),
            detail=res.get("error") or "Verification required to resume this application.",
        )
    if res.get("resumed"):
        return {"success": True, "data": res.get("data"), "resumed": True}
    return {"success": True, "data": {**(res.get("data") or {}), "resume_token": resume_tok}}


@router.get("/api/v1/partners/applications/{app_id}")
async def get_partner_application_progress(
    app_id: str,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
    token: Optional[str] = Query(None),
):
    row = await _authorize_applicant_access(app_id, x_onboarding_token or token)
    bundle_res = await call_sp("fn_partner_app_get_bundle", "%s::UUID, %s::BOOLEAN", (app_id, False)) or {}
    if not bundle_res.get("success"):
        raise HTTPException(status_code=404, detail="Partner application not found")
    d = bundle_res.get("data") or {}
    app_d = d.get("application") or row
    kyc = d.get("kyc")
    loan = d.get("loan")
    pay = d.get("latest_payment")
    return {
        "success": True,
        "data": {
            "application": _sanitize_public_app(app_d),
            "kyc": kyc,
            "documents": d.get("documents") or [],
            "loan": loan,
            "latest_payment": pay,
            "history": d.get("history") or [],
            "progress": _compute_application_progress(app_d, kyc_row=kyc, loan_row=loan, pay_row=pay),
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
    country = (body.country or "").strip() or "India"
    is_india = country.lower() == "india"
    country_code = (body.country_code or "").strip().upper() or ("IN" if is_india else country[:2].upper())
    id_proof_type = (body.id_proof_type or "").strip() or ("Aadhaar" if is_india else "Passport")
    min_phone_digits = 10 if is_india else 7

    if not body.draft_save or email:
        if not _EMAIL_RE.match(email):
            raise HTTPException(status_code=400, detail="Valid email address is required")
    if not body.draft_save or phone_digits:
        if len(phone_digits) < min_phone_digits:
            raise HTTPException(
                status_code=400,
                detail=f"Valid {'10+ digit' if is_india else '7+ digit international'} phone number is required",
            )

    if not body.draft_save:
        if reg_type == "individual":
            if not (body.full_name or "").strip():
                raise HTTPException(status_code=400, detail="Full name is required for Individual partners")
        else:
            if not (body.legal_business_name or "").strip() or not (body.authorized_representative or "").strip():
                raise HTTPException(status_code=400, detail="Legal business name and authorized representative are required for Business partners")
        if is_india:
            if not (body.address or "").strip() or not (body.state or "").strip() or not (body.pincode or "").strip():
                raise HTTPException(status_code=400, detail="Complete address, state, and pincode are required")
        else:
            if not (body.address or "").strip() or not ((body.state or "").strip() or (body.city or "").strip()) or not (body.pincode or "").strip():
                raise HTTPException(status_code=400, detail="Complete street address, state/province or city, and postal code are required")

    raw_pan_or_tax = re.sub(r"\s+", "", ((body.tax_id_number or body.pan_number or "").strip().upper()))
    existing_pan_masked = (curr.get("pan_masked") or curr.get("tax_id_masked") or "").strip()
    pan_masked = existing_pan_masked
    tax_id_masked = (curr.get("tax_id_masked") or existing_pan_masked).strip()
    pan_hash = ""
    if raw_pan_or_tax:
        if is_india:
            if not _PAN_RE.match(raw_pan_or_tax):
                raise HTTPException(status_code=400, detail="Invalid PAN format (expected e.g. ABCDE1234F)")
        else:
            if not _INTL_TAX_RE.match(raw_pan_or_tax):
                raise HTTPException(status_code=400, detail="Invalid Tax ID / TIN / EIN format (min 4 alphanumeric chars)")
        pan_masked = _mask_pan(raw_pan_or_tax)
        tax_id_masked = pan_masked
        pan_hash = _hash_secret(raw_pan_or_tax)
    elif not body.draft_save and is_india and not existing_pan_masked:
        raise HTTPException(status_code=400, detail="Invalid PAN format (expected e.g. ABCDE1234F)")

    raw_nat_id = (body.national_id_number or body.aadhaar_number or "").strip().upper()
    aadhaar_last4 = (curr.get("aadhaar_last4") or "").strip()
    id_hash = ""
    if raw_nat_id:
        if is_india:
            aadhaar_clean = re.sub(r"\D+", "", raw_nat_id)
            if not _AADHAAR_RE.match(aadhaar_clean):
                raise HTTPException(status_code=400, detail="Valid 12-digit Aadhaar number is required for KYC verification")
            aadhaar_last4 = aadhaar_clean[-4:]
            id_hash = _hash_secret(aadhaar_clean)
        else:
            clean_intl_id = re.sub(r"[^A-Z0-9\-]", "", raw_nat_id)
            if not _INTL_ID_RE.match(clean_intl_id):
                raise HTTPException(status_code=400, detail=f"Valid {id_proof_type} number (min 4 chars) is required for KYC")
            aadhaar_last4 = clean_intl_id[-4:]
            id_hash = _hash_secret(clean_intl_id)
    elif not body.draft_save and reg_type == "individual" and not aadhaar_last4:
        raise HTTPException(
            status_code=400,
            detail=(
                "Valid 12-digit Aadhaar number is required for KYC verification"
                if is_india
                else f"Valid {id_proof_type} number is required for international KYC verification"
            ),
        )

    gstin = re.sub(r"\s+", "", (body.gstin or "").upper())
    msme_number = re.sub(r"\s+", "", (body.msme_number or "").upper())
    if gstin:
        if is_india and not _GSTIN_RE.match(gstin):
            raise HTTPException(status_code=400, detail="Invalid 15-character GSTIN format")
        if not is_india and len(gstin) < 4:
            raise HTTPException(status_code=400, detail="Invalid VAT / Tax Registration number")

    raw_owner_pan = re.sub(r"\s+", "", (body.owner_pan_number or "").upper())
    owner_pan_masked = (curr.get("owner_pan_masked") or "").strip()
    owner_pan_hash = ""
    if raw_owner_pan:
        if is_india and not _PAN_RE.match(raw_owner_pan):
            raise HTTPException(status_code=400, detail="Invalid Owner/Partner PAN format (expected e.g. ABCDE1234F)")
        owner_pan_masked = _mask_pan(raw_owner_pan)
        owner_pan_hash = _hash_secret(raw_owner_pan)
    elif pan_masked and not owner_pan_masked:
        owner_pan_masked = pan_masked
        owner_pan_hash = pan_hash

    raw_owner_adh = re.sub(r"\s+", "", (body.owner_aadhaar_number or "").upper())
    owner_aadhaar_last4 = (curr.get("owner_aadhaar_last4") or "").strip()
    owner_aadhaar_hash = ""
    if raw_owner_adh:
        if is_india:
            own_adh_clean = re.sub(r"\D+", "", raw_owner_adh)
            if not _AADHAAR_RE.match(own_adh_clean):
                raise HTTPException(status_code=400, detail="Valid 12-digit Owner/Partner Aadhaar number is required")
            owner_aadhaar_last4 = own_adh_clean[-4:]
            owner_aadhaar_hash = _hash_secret(own_adh_clean)
            if not aadhaar_last4:
                aadhaar_last4 = owner_aadhaar_last4
                id_hash = owner_aadhaar_hash
        else:
            clean_own_id = re.sub(r"[^A-Z0-9\-]", "", raw_owner_adh)
            if not _INTL_ID_RE.match(clean_own_id):
                raise HTTPException(status_code=400, detail="Valid Owner/Partner ID number (min 4 chars) is required")
            owner_aadhaar_last4 = clean_own_id[-4:]
            owner_aadhaar_hash = _hash_secret(clean_own_id)
            if not aadhaar_last4:
                aadhaar_last4 = owner_aadhaar_last4
                id_hash = owner_aadhaar_hash
    elif aadhaar_last4 and not owner_aadhaar_last4:
        owner_aadhaar_last4 = aadhaar_last4
        owner_aadhaar_hash = id_hash

    if not body.draft_save and reg_type == "business" and body.require_business_docs:
        doc_rows = await exec_sql(
            "SELECT DISTINCT LOWER(document_type) AS doc_type FROM public.partner_documents WHERE application_id = %s::uuid;",
            (app_id,),
        ) or []
        uploaded_types = {str(r.get("doc_type") or "") for r in doc_rows}
        req_docs = (
            {"coi", "gstin", "msme", "company_pan", "owner_aadhaar", "owner_pan"}
            if is_india
            else {"coi", "company_pan", "owner_aadhaar", "owner_pan"}
        )
        missing_docs = sorted(req_docs - uploaded_types)
        if missing_docs:
            label_map = {
                "coi": "Certificate of Incorporation (COI)",
                "gstin": "GSTIN Certificate",
                "msme": "MSME / Udyam Certificate",
                "company_pan": "Company PAN Card" if is_india else "Company Tax ID Document",
                "owner_aadhaar": "Owner/Partner Aadhaar Card" if is_india else "Owner/Partner National ID",
                "owner_pan": "Owner/Partner PAN Card" if is_india else "Owner/Partner Tax ID",
            }
            raise HTTPException(
                status_code=400,
                detail="Please upload required Business & Owner documents: " + ", ".join(label_map.get(m, m) for m in missing_docs),
            )
        if is_india and (not owner_aadhaar_last4 or not owner_pan_masked):
            raise HTTPException(
                status_code=400,
                detail="Business Owner/Partner Aadhaar Card number and PAN Card number are required.",
            )

    if not body.draft_save and not (body.declarations_accepted and body.terms_accepted):
        raise HTTPException(status_code=400, detail="You must accept the declarations and Partner Terms & Conditions")

    email_changed = bool(email) and email != (curr.get("email") or "").strip().lower()
    phone_changed = bool(phone_raw) and phone_raw != (curr.get("phone") or "").strip()
    email_verified = False if email_changed else bool(curr.get("email_verified"))
    phone_verified = False if phone_changed else bool(curr.get("phone_verified"))

    aadhaar_token_ref = f"KYC-{'ADH' if is_india else 'ID'}-{uuid.uuid4().hex[:12].upper()}"
    name_ok = bool((body.full_name or "").strip()) if reg_type == "individual" else bool((body.legal_business_name or "").strip() and (body.authorized_representative or "").strip())
    addr_ok = bool(
        (body.address or "").strip()
        and ((body.state or "").strip() or (not is_india and (body.city or "").strip()))
        and (body.pincode or "").strip()
    )
    if is_india:
        kyc_ok = bool(pan_masked) and (True if reg_type == "business" else bool(aadhaar_last4))
    else:
        intl_biz_tax_ok = bool(tax_id_masked or (body.business_registration_number or "").strip() or gstin)
        kyc_ok = intl_biz_tax_ok if reg_type == "business" else bool(aadhaar_last4)
    consent_ok = bool(body.declarations_accepted and body.terms_accepted)
    step1_ready_for_step2 = name_ok and addr_ok and kyc_ok and consent_ok and email_verified
    target_step = 2 if step1_ready_for_step2 else 1

    if email_verified:
        next_status = "FINANCIAL_DETAILS_PENDING" if kyc_ok else "KYC_PENDING"
    elif email:
        next_status = "EMAIL_VERIFICATION_PENDING"
    else:
        next_status = "DRAFT"

    sp_payload = {
        "registration_type": reg_type,
        "draft_save": bool(body.draft_save),
        "full_name": (body.full_name or "").strip(),
        "date_of_birth": (body.date_of_birth or "").strip(),
        "gender": (body.gender or "").strip(),
        "father_or_spouse_name": (body.father_or_spouse_name or "").strip(),
        "legal_business_name": (body.legal_business_name or "").strip(),
        "business_type": (body.business_type or "").strip(),
        "authorized_representative": (body.authorized_representative or "").strip(),
        "business_registration_number": (body.business_registration_number or "").strip(),
        "gstin": gstin,
        "msme_number": msme_number,
        "email": email,
        "phone": phone_raw,
        "email_verified": email_verified,
        "phone_verified": phone_verified,
        "address": (body.address or "").strip(),
        "country": country,
        "country_code": country_code,
        "id_proof_type": id_proof_type,
        "state": (body.state or "").strip(),
        "district": (body.district or "").strip(),
        "city": (body.city or "").strip(),
        "pincode": (body.pincode or "").strip(),
        "pan_masked": pan_masked,
        "tax_id_masked": tax_id_masked,
        "pan_hash": pan_hash,
        "aadhaar_last4": aadhaar_last4,
        "owner_pan_masked": owner_pan_masked,
        "owner_pan_hash": owner_pan_hash,
        "owner_aadhaar_last4": owner_aadhaar_last4,
        "owner_aadhaar_hash": owner_aadhaar_hash,
        "aadhaar_hash": id_hash,
        "aadhaar_token_ref": aadhaar_token_ref,
        "declarations_accepted": bool(body.declarations_accepted),
        "terms_accepted": bool(body.terms_accepted),
        "kyc_ok": kyc_ok,
        "consent_ok": consent_ok,
        "target_step": target_step,
        "next_status": next_status,
    }
    res = await call_sp("fn_partner_app_save_personal_kyc", "%s::UUID, %s::JSONB", (app_id, json.dumps(sp_payload))) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to save personal details")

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

    updated = res.get("application") or {}
    prog = _compute_application_progress(updated)
    return {
        "success": True,
        "data": {
            "id": updated.get("id_str") or app_id,
            "application_code": updated.get("application_code"),
            "status": updated.get("status"),
            "email_verified": bool(updated.get("email_verified")),
            "phone_verified": bool(updated.get("phone_verified")),
            "kyc_status": updated.get("kyc_status"),
            "current_step": int(updated.get("current_step") or 1),
            "progress": prog,
        },
    }


@router.post("/api/v1/partners/verification/send-otp")
async def send_onboarding_otp(
    body: SendOtpRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    ch = body.channel.strip().lower()
    if ch not in ("email", "mobile"):
        raise HTTPException(status_code=400, detail="channel must be 'email' or 'mobile'")

    target = body.target_value.strip()
    if ch == "email" and not _EMAIL_RE.match(target.lower()):
        raise HTTPException(status_code=400, detail="Enter a valid email address")
    if ch == "mobile" and len(re.sub(r"\D+", "", target)) < 10:
        raise HTTPException(status_code=400, detail="Enter a valid 10+ digit mobile number")

    app_id = (body.application_id or "").strip()
    code = f"{secrets.randbelow(900000) + 100000}"

    # Pre-draft Email OTP flow: NO partner_applications row is created until OTP is verified
    if not app_id:
        if ch != "email":
            raise HTTPException(
                status_code=400,
                detail="Verify your Email address via OTP first before verifying mobile.",
            )
        sp_res = await call_sp(
            "fn_partner_pre_email_otp_send",
            "%s, %s, %s::INTEGER",
            (target.lower(), _hash_secret(code), 25),
        ) or {}
        if not sp_res.get("success"):
            raise HTTPException(
                status_code=int(sp_res.get("status_code") or 429),
                detail=sp_res.get("error") or "Please wait before requesting a new OTP",
            )
        await _notify_applicant(
            email=target,
            phone=None,
            subject="EduSHAMIIT Partner Verification OTP",
            message=f"Your Email verification OTP is {code}. Valid for 10 minutes. Do not share this code.",
            app_code="",
        )
        return {
            "success": True,
            "message": "Verification OTP dispatched to your email.",
            "data": {
                "channel": "email",
                "masked_target": _mask_email(target),
                "expires_in_seconds": 600,
                "cooldown_seconds": 30,
                "email_fallback_sent": False,
                "fallback_email_masked": "",
                "draft_created": False,
            },
        }

    curr = await _authorize_applicant_access(app_id, x_onboarding_token)
    sp_res = await call_sp(
        "fn_partner_otp_send",
        "%s::UUID, %s, %s, %s, %s::BOOLEAN, %s::INTEGER",
        (app_id, ch, target, _hash_secret(code), False, 25),
    ) or {}
    if not sp_res.get("success"):
        raise HTTPException(status_code=int(sp_res.get("status_code") or 429), detail=sp_res.get("error") or "Please wait before requesting a new OTP")

    email_fallback_sent = False
    fallback_email_masked = ""
    if ch == "email":
        await _notify_applicant(
            email=target,
            phone=None,
            subject="EduSHAMIIT Partner Verification OTP",
            message=f"Your Email verification OTP is {code}. Valid for 10 minutes. Do not share this code.",
            app_code=curr["application_code"],
        )
    else:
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
            "draft_created": True,
        },
    }


@router.post("/api/v1/partners/verification/verify-otp")
async def verify_onboarding_otp(
    body: VerifyOtpRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    ch = body.channel.strip().lower()
    if ch not in ("email", "mobile"):
        raise HTTPException(status_code=400, detail="channel must be 'email' or 'mobile'")

    app_id = (body.application_id or "").strip()
    if not app_id:
        if ch != "email":
            raise HTTPException(status_code=400, detail="Verify your Email address via OTP first.")
        target_email = (body.target_value or "").strip().lower()
        if not _EMAIL_RE.match(target_email):
            raise HTTPException(status_code=400, detail="Valid email address is required to verify OTP.")
        email_ver_tok = secrets.token_urlsafe(24)
        res = await call_sp(
            "fn_partner_pre_email_otp_verify",
            "%s, %s, %s",
            (target_email, _hash_secret(body.otp_code.strip()), _hash_secret(email_ver_tok)),
        ) or {}
        if not res.get("success"):
            raise HTTPException(
                status_code=int(res.get("status_code") or 400),
                detail=res.get("error") or "Invalid OTP code.",
            )
        return {
            "success": True,
            "data": {
                "channel": "email",
                "verified": True,
                "email_verified": True,
                "phone_verified": False,
                "email": target_email,
                "email_verification_token": email_ver_tok,
            },
        }

    await _authorize_applicant_access(app_id, x_onboarding_token)
    res = await call_sp(
        "fn_partner_otp_verify",
        "%s::UUID, %s, %s, %s::BOOLEAN, %s",
        (app_id, ch, _hash_secret(body.otp_code.strip()), False, None),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Invalid OTP code.")

    return {
        "success": True,
        "data": {
            "channel": ch,
            "verified": True,
            "email_verified": bool(res.get("email_verified")),
            "phone_verified": bool(res.get("phone_verified")),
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
    if not curr.get("email_verified"):
        raise HTTPException(
            status_code=400,
            detail="Email OTP verification must be completed before uploading documents.",
        )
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

    # Fail-closed: never record orphan partner_documents rows if object upload fails
    try:
        await storage_upload_object("master-assets", obj_path, data, content_type)
    except Exception as exc:
        logger.error("[partner_doc_upload] Storage upload failed for app=%s: %s", app_id, exc)
        raise HTTPException(
            status_code=503,
            detail="Document storage upload failed. Please retry uploading your file.",
        )

    sp_res = await call_sp(
        "fn_partner_document_record",
        "%s::UUID, %s, %s, %s, %s::BIGINT, %s, %s, %s",
        (app_id, document_type.strip(), safe_name, content_type, len(data), "master-assets", obj_path, curr.get("email") or "applicant"),
    ) or {}
    if not sp_res.get("success"):
        raise HTTPException(status_code=int(sp_res.get("status_code") or 400), detail=sp_res.get("error") or "Failed to record uploaded document")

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

    return {"success": True, "data": sp_res.get("data")}


@router.put("/api/v1/partners/financial/{app_id}")
async def save_partner_financial_details(
    app_id: str,
    body: FinancialDetailsRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(app_id, x_onboarding_token)
    if not curr.get("email_verified"):
        raise HTTPException(
            status_code=400,
            detail="Email OTP verification must be completed before continuing.",
        )
    funding = body.funding_type.strip().lower()
    if funding not in ("self_funded", "loan"):
        raise HTTPException(status_code=400, detail="funding_type must be 'self_funded' or 'loan'")

    eff_earning_type = (body.earning_type or "").strip() or (
        "Company / Business Income"
        if str(curr.get("registration_type") or "").strip().lower() == "business"
        else "Personal Income"
    )
    res = await call_sp(
        "fn_partner_app_save_financial",
        "%s::UUID, %s::JSONB",
        (
            app_id,
            json.dumps({
                "earning_type": eff_earning_type,
                "annual_income_range": (body.annual_income_range or "").strip(),
                "annual_turnover_range": (body.annual_turnover_range or "").strip(),
                "business_category": (body.business_category or "").strip(),
                "business_experience": (body.business_experience or "").strip(),
                "investment_budget": (body.investment_budget or "").strip(),
                "funding_type": funding,
                "draft_save": bool(body.draft_save),
            }),
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to save financial details")
    return {"success": True, "data": res.get("data")}


@router.get("/api/v1/partners/zones/available")
async def get_available_partner_zones(
    zone_type: Optional[str] = None,
    country: Optional[str] = None,
    state: Optional[str] = None,
):
    rows = await call_sp(
        "fn_partner_list_public_zones",
        "%s, %s, %s",
        (zone_type, country, state),
    )
    return {"success": True, "data": rows if isinstance(rows, list) else []}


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
    if not curr.get("email_verified"):
        raise HTTPException(
            status_code=400,
            detail="Email OTP verification must be completed before selecting a zone.",
        )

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

    res = await call_sp(
        "fn_partner_zone_select",
        "%s::UUID, %s::JSONB",
        (
            body.application_id,
            json.dumps({
                "wants_dedicated_zone": body.wants_dedicated_zone,
                "zone_type": eff_zone_type,
                "zone_id": zone_id,
                "country": body.country,
                "state": body.state,
                "district": body.district,
                "city": body.city,
                "pincode": body.pincode,
                "coverage_radius_km": body.coverage_radius_km,
                "zone_summary": zone_summary,
                "zone_surcharge": surcharge,
                "draft_save": bool(body.draft_save),
            }),
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to save zone selection")
    return {"success": True, "data": {"zone_summary": zone_summary, "zone_surcharge": surcharge, "zone_id": zone_id}}


@router.get("/api/v1/partners/plans")
async def list_public_partner_plans(region: str = Query("india")):
    rows = await call_sp("fn_partner_list_public_plans", "%s", (region,))
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.get("/api/v1/partners/applications/{app_id}/plans")
async def list_applicant_onboarding_plans(
    app_id: str,
    region: str = Query("india"),
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    await _authorize_applicant_access(app_id, x_onboarding_token)
    rows = await call_sp("fn_partner_get_onboarding_plans", "%s", (region,))
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/api/v1/partners/plans/preview")
async def preview_partner_plan_pricing(
    body: PlanPreviewRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    eff_region = body.region_market or curr.get("region_market") or (
        "international" if (body.zone_type or curr.get("zone_type")) == "international" else "india"
    )
    pricing = await _compute_server_pricing(
        plan_code=body.plan_code,
        student_tier_code=body.student_tier_code or curr.get("student_tier_code"),
        region_market=eff_region,
        zone_id=body.zone_id or curr.get("zone_id_str"),
        zone_type=body.zone_type or curr.get("zone_type") or "domestic",
        wants_dedicated_zone=(
            body.wants_dedicated_zone
            if body.wants_dedicated_zone is not None
            else bool(curr.get("wants_dedicated_zone"))
        ),
        coupon_code=body.coupon_code,
        applicant_email=curr.get("email"),
    )
    return {"success": True, "data": pricing}


@router.put("/api/v1/partners/plans/select")
async def select_partner_plan(
    body: PlanSelectRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    if not curr.get("email_verified"):
        raise HTTPException(
            status_code=400,
            detail="Email OTP verification must be completed before selecting a plan.",
        )
    eff_region = body.region_market or curr.get("region_market") or (
        "international" if curr.get("zone_type") == "international" else "india"
    )
    eff_coupon = body.coupon_code if body.coupon_code is not None else curr.get("coupon_code")
    pricing = await _compute_server_pricing(
        plan_code=body.plan_code,
        student_tier_code=body.student_tier_code or curr.get("student_tier_code"),
        region_market=eff_region,
        zone_id=curr.get("zone_id_str"),
        zone_type=curr.get("zone_type") or "domestic",
        wants_dedicated_zone=bool(curr.get("wants_dedicated_zone")),
        coupon_code=eff_coupon,
        applicant_email=curr.get("email"),
    )
    target_status = "PAYMENT_PENDING" if curr.get("funding_type") == "self_funded" else "PLAN_SELECTION_PENDING"
    reason = (
        f"Selected yearly plan: {pricing['plan_name']} • {pricing.get('student_tier_label', '')} "
        f"(Total: {pricing.get('currency', 'INR')} {pricing['total_payable']})"
    )
    res = await call_sp(
        "fn_partner_plan_select",
        "%s::UUID, %s::JSONB, %s, %s, %s::BOOLEAN",
        (body.application_id, json.dumps(pricing), target_status, reason, bool(body.draft_save)),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to save plan selection")
    return {"success": True, "data": pricing}


@router.post("/api/v1/partners/payments/initiate")
async def initiate_partner_payment(
    body: PaymentInitiateRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    if not curr.get("email_verified"):
        raise HTTPException(
            status_code=400,
            detail="Complete Email OTP verification in Step 1 before initiating payment.",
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
        student_tier_code=curr.get("student_tier_code"),
        region_market=curr.get("region_market"),
        zone_id=curr.get("zone_id_str"),
        zone_type=curr.get("zone_type") or "domestic",
        wants_dedicated_zone=bool(curr.get("wants_dedicated_zone")),
        coupon_code=curr.get("coupon_code"),
        applicant_email=curr.get("email"),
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
    qr_info: Optional[Dict[str, Any]] = None
    gateway_qr_id = ""
    gateway_qr_image_url = ""
    bank_code = re.sub(r"[^A-Z0-9_]", "", (body.bank_code or "").strip().upper())[:16]
    bank_name = (body.bank_name or "").strip()[:80]
    card_holder = (body.card_holder_name or "").strip()[:80]
    card_net = (body.card_network_hint or "").strip()[:30]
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
        # Strict Portal-controlled gateway routing: public users never override default provider.
        from app.services.payment_gateway_orchestrator import (
            create_prioritized_checkout_session,
            create_razorpay_dynamic_qr,
            load_payment_gateway_settings,
        )
        gw_cfg = await load_payment_gateway_settings()
        preferred = body.gateway_provider if gw_cfg.get("allow_customer_gateway_choice") else None
        try:
            checkout = await create_prioritized_checkout_session(
                amount_inr=pricing["total_payable"],
                currency=str(pricing.get("currency") or "INR"),
                reference_id=tx_ref,
                description=f"EduSHAMIIT Partner {curr['application_code']} ({tx_ref})",
                notes={
                    "application_id": body.application_id,
                    "application_code": curr["application_code"],
                    "transaction_ref": tx_ref,
                    "payment_method": method,
                    **({"bank_code": bank_code} if bank_code else {}),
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
                if method == "upi":
                    try:
                        qr_info = await create_razorpay_dynamic_qr(
                            amount_inr=pricing["total_payable"],
                            name=str(applicant_name),
                            description=f"EduSHAMIIT Partner {curr['application_code']} ({tx_ref})",
                            notes={
                                "application_id": body.application_id,
                                "application_code": curr["application_code"],
                                "transaction_ref": tx_ref,
                                "order_id": gateway_order_id,
                            },
                        )
                        gateway_qr_id = str(qr_info.get("qr_id") or "")
                        gateway_qr_image_url = str(qr_info.get("image_url") or "")
                    except Exception as qr_exc:
                        logger.info("[partner_payment] Dynamic UPI QR API optional notice: %s", qr_exc)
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

    method_details = {
        "method": method,
        **({"bank_code": bank_code} if bank_code else {}),
        **({"bank_name": bank_name} if bank_name else {}),
        **({"card_holder_name": card_holder} if card_holder else {}),
        **({"card_network_hint": card_net} if card_net else {}),
    }

    sp_res = await call_sp(
        "fn_partner_payment_initiate",
        "%s::UUID, %s::JSONB",
        (
            body.application_id,
            json.dumps({
                "transaction_ref": tx_ref,
                "plan_code": pricing["plan_code"],
                "student_tier_code": pricing.get("student_tier_code", "students_2000"),
                "region_market": pricing.get("region_market", "india"),
                "currency": pricing.get("currency", "INR"),
                "actual_amount": pricing.get("actual_amount", pricing["base_amount"]),
                "base_amount": pricing["base_amount"],
                "zone_surcharge": pricing["zone_surcharge"],
                "tax_amount": pricing["tax_amount"],
                "coupon_code": pricing.get("coupon_code", ""),
                "coupon_discount_amount": pricing.get("coupon_discount_amount", 0.0),
                "discount_amount": pricing["discount_amount"],
                "total_amount": pricing["total_payable"],
                "payment_method": method,
                "gateway_name": gateway_name,
                "gateway_provider": gateway_provider_code,
                "gateway_order_id": gateway_order_id,
                "gateway_session_id": gateway_session_id or "",
                "gateway_virtual_account_id": gateway_va_id or "",
                "virtual_account_json": virtual_account or {},
                "upi_qr_data": upi_qr,
                "gateway_qr_id": gateway_qr_id,
                "gateway_qr_image_url": gateway_qr_image_url,
                "bank_code": bank_code,
                "method_details": method_details,
                "idempotency_key": idem_key,
            }),
        ),
    ) or {}
    if not sp_res.get("success"):
        raise HTTPException(status_code=int(sp_res.get("status_code") or 400), detail=sp_res.get("error") or "Payment initiation failed")
    pay = sp_res.get("payment") or {}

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
            "dynamic_qr": {
                "qr_id": gateway_qr_id,
                "image_url": gateway_qr_image_url,
                "upi_qr_data": upi_qr,
                "exact_amount": pricing["total_payable"],
                "currency": "INR",
                "fixed_amount": True,
            },
            "checkout_options": {
                "method": method if method in ("upi", "card", "netbanking") else "",
                "bank_code": bank_code,
                "bank_name": bank_name,
                "card_holder_name": card_holder,
            },
            "amount_paise": amount_paise,
            "currency": "INR",
            "prefill": {
                "name": card_holder or str(applicant_name),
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
    res = await call_sp(
        "fn_partner_payment_finalize",
        "%s::UUID, %s, %s::BOOLEAN, %s::UUID",
        (str(pay_row["id"]), gateway_payment_id, bool(sig_verified), _safe_uuid(actor_id)),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or reconcile_reason)

    act = res.get("activation") or {}
    if res.get("idempotent"):
        return {"payment_status": "successful", "activation": act, "idempotent": True}

    partner_id = str(act["partner_id"])
    app_full = res.get("application") or {}
    downstream = await _sync_activated_partner_downstream(partner_id, app_full)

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


@router.get("/api/v1/partners/payments/{payment_id}/status")
async def get_partner_payment_live_status(
    payment_id: str,
    application_id: str = Query(...),
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    await _authorize_applicant_access(application_id, x_onboarding_token)
    pay = await call_sp(
        "fn_partner_payment_find_for_verify",
        "%s::UUID, %s::UUID",
        (_safe_uuid(payment_id), _safe_uuid(application_id)),
    )
    if not isinstance(pay, dict) or not pay.get("id"):
        raise HTTPException(status_code=404, detail="Payment transaction not found")

    if str(pay.get("status") or "").lower() == "successful":
        final = await _finalize_verified_payment(
            pay_row=pay,
            gateway_payment_id=str(pay.get("gateway_payment_id") or pay["transaction_ref"]),
            sig_verified=True,
        )
        return {"success": True, "data": {**final, "payment": pay}}

    # Poll upstream gateway in real time (Dynamic QR scan, Order completion, or Zoho session)
    from app.services.payment_gateway_orchestrator import (
        fetch_razorpay_captured_payment,
        fetch_zoho_session_captured_payment,
    )
    captured = None
    expected_amt = float(pay.get("total_amount") or 0.0)
    gw_name = str(pay.get("gateway_name") or "").lower()
    if gw_name == "zoho_payments" or (pay.get("gateway_session_id") or "").strip():
        captured = await fetch_zoho_session_captured_payment(
            payments_session_id=pay.get("gateway_session_id") or pay.get("gateway_order_id"),
            expected_amount_inr=expected_amt,
        )
    elif gw_name == "razorpay" or (pay.get("gateway_qr_id") or "").strip():
        captured = await fetch_razorpay_captured_payment(
            order_id=pay.get("gateway_order_id"),
            qr_id=pay.get("gateway_qr_id"),
            expected_amount_paise=max(100, int(round(expected_amt * 100))),
        )

    if captured and captured.get("gateway_payment_id"):
        final = await _finalize_verified_payment(
            pay_row=pay,
            gateway_payment_id=str(captured["gateway_payment_id"]),
            sig_verified=True,
            reconcile_reason=f"Real-time gateway {gw_name} capture confirmed",
        )
        return {"success": True, "data": {**final, "payment": {**pay, "status": "successful"}}}

    return {
        "success": True,
        "data": {
            "payment_status": str(pay.get("status") or "pending"),
            "payment": pay,
        },
    }


@router.post("/api/v1/partners/payments/verify")
async def verify_partner_payment(
    body: PaymentVerifyRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    pay = await call_sp(
        "fn_partner_payment_find_for_verify",
        "%s::UUID, %s::UUID",
        (_safe_uuid(body.payment_id), _safe_uuid(body.application_id)),
    )
    if not isinstance(pay, dict) or not pay.get("id"):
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
                expected_amount_inr=float(pay.get("total_amount") or 0.0),
                expected_currency="INR",
                expected_session_id=sess_id or None,
            )
        except HTTPException:
            await call_sp("fn_partner_payment_mark_failed", "%s::UUID, %s", (pay["id"], "Zoho payment verification failed"))
            raise
        final = await _finalize_verified_payment(pay_row=pay, gateway_payment_id=body.gateway_payment_id.strip(), sig_verified=True)
        return {"success": True, "data": final}

    gw = _resolve_gateway_secrets()
    if body.gateway_order_id and body.gateway_payment_id and body.gateway_signature and gw["razorpay_secret"]:
        msg = f"{body.gateway_order_id}|{body.gateway_payment_id}".encode()
        expected = hmac.new(gw["razorpay_secret"].encode(), msg, hashlib.sha256).hexdigest()
        if not hmac.compare_digest(expected.lower(), body.gateway_signature.strip().lower()):
            await call_sp("fn_partner_payment_mark_failed", "%s::UUID, %s", (pay["id"], "Invalid cryptographic gateway signature"))
            raise HTTPException(status_code=400, detail="Invalid Razorpay payment signature")
        final = await _finalize_verified_payment(pay_row=pay, gateway_payment_id=body.gateway_payment_id, sig_verified=True)
        return {"success": True, "data": final}

    if body.upi_reference and len(body.upi_reference.strip()) >= 6:
        utr = body.upi_reference.strip()
        await call_sp("fn_partner_payment_record_utr", "%s::UUID, %s", (pay["id"], utr))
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

    va_entity = (((payload.get("payload") or {}).get("virtual_account") or {}).get("entity") or {})
    qr_entity = (((payload.get("payload") or {}).get("qr_code") or {}).get("entity") or {})
    pay_entity = (((payload.get("payload") or {}).get("payment") or {}).get("entity") or {})
    va_id = str(payload.get("virtual_account_id") or va_entity.get("id") or "")
    qr_id = str(payload.get("qr_code_id") or qr_entity.get("id") or "")
    order_id = str(payload.get("order_id") or pay_entity.get("order_id") or "")
    gw_pay_id = str(
        payload.get("payment_id")
        or pay_entity.get("id")
        or ((pay_entity.get("acquirer_data") or {}).get("utr"))
        or va_id
        or qr_id
        or ""
    )
    tx_ref = str(payload.get("transaction_ref") or "")

    pay = await call_sp(
        "fn_partner_payment_find_for_webhook",
        "%s, %s, %s, %s, %s",
        (va_id, order_id, "", tx_ref, qr_id),
    )
    if not isinstance(pay, dict) or not pay.get("id"):
        raise HTTPException(status_code=404, detail="Referenced partner payment order not found")

    ev_res = await call_sp(
        "fn_partner_payment_record_event",
        "%s::UUID, %s, %s, %s::JSONB",
        (pay["id"], event_id, event_type, json.dumps(payload)),
    ) or {}
    if ev_res.get("duplicate"):
        return {"success": True, "duplicate_ignored": True}

    if "failed" in event_type.lower():
        await call_sp(
            "fn_partner_payment_mark_failed",
            "%s::UUID, %s",
            (pay["id"], str(payload.get("reason") or "Gateway payment failed")),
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

    ev_obj = payload.get("event_object") or payload.get("data") or payload
    pay_obj = ev_obj.get("payment") or ev_obj.get("payments") or ev_obj
    session_id = str(pay_obj.get("payments_session_id") or "")
    gw_pay_id = str(pay_obj.get("payment_id") or pay_obj.get("id") or session_id or "")
    tx_ref = str(pay_obj.get("reference_number") or payload.get("transaction_ref") or "")

    pay = await call_sp(
        "fn_partner_payment_find_for_webhook",
        "%s, %s, %s, %s, %s",
        ("", "", session_id, tx_ref, ""),
    )
    if not isinstance(pay, dict) or not pay.get("id"):
        raise HTTPException(status_code=404, detail="Referenced Zoho partner payment not found")

    ev_res = await call_sp(
        "fn_partner_payment_record_event",
        "%s::UUID, %s, %s, %s::JSONB",
        (pay["id"], event_id, event_type, json.dumps(payload)),
    ) or {}
    if ev_res.get("duplicate"):
        return {"success": True, "duplicate_ignored": True}

    if "fail" in event_type.lower():
        await call_sp("fn_partner_payment_mark_failed", "%s::UUID, %s", (pay["id"], "Zoho payment failed"))
        return {"success": True, "payment_status": "failed"}

    res = await _finalize_verified_payment(pay_row=pay, gateway_payment_id=gw_pay_id, sig_verified=True)
    return {"success": True, "data": res}


@router.post("/api/v1/partners/loans/submit")
async def submit_partner_loan_application(
    body: LoanSubmitRequest,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
):
    curr = await _authorize_applicant_access(body.application_id, x_onboarding_token)
    if not curr.get("email_verified"):
        raise HTTPException(
            status_code=400,
            detail="Complete Email OTP verification in Step 1 before submitting loan application.",
        )
    if curr.get("funding_type") != "loan":
        raise HTTPException(status_code=400, detail="Only applications with Loan funding option can submit a loan request")
    if not (curr.get("plan_code") or "").strip():
        raise HTTPException(status_code=400, detail="Select a partner plan before submitting loan application")

    year = datetime.now(timezone.utc).year
    loan_ref = f"LOAN-ESH-{year}-{secrets.token_hex(3).upper()}"
    applicant_name = (curr.get("legal_business_name") or curr.get("full_name") or "Partner Applicant").strip()
    income_or_turn = curr.get("annual_turnover_range") or curr.get("annual_income_range") or ""
    financing_amt = float(body.requested_financing_amount or curr.get("total_payable") or 0.0)

    sp_res = await call_sp(
        "fn_partner_loan_submit",
        "%s::UUID, %s, %s, %s, %s, %s, %s, %s::NUMERIC, %s, %s, %s",
        (
            body.application_id,
            loan_ref,
            applicant_name,
            curr.get("registration_type") or "individual",
            curr.get("earning_type") or "",
            income_or_turn,
            curr.get("investment_budget") or "",
            financing_amt,
            curr.get("plan_code") or "",
            curr.get("zone_summary") or "",
            curr.get("email") or "applicant",
        ),
    ) or {}
    if sp_res.get("idempotent"):
        return {"success": True, "data": sp_res.get("data"), "idempotent": True}
    loan = sp_res.get("data") or {}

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
        reference_id=loan.get("id"),
        reference_type="partner_loan",
        action_url=f"/platform/partners/hub?tab=3&loan_id={loan.get('id')}",
    )

    return {"success": True, "data": loan}


@router.get("/api/v1/partners/tracking/{lookup_ref}")
async def track_partner_application_status(
    lookup_ref: str,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
    token: Optional[str] = Query(None),
):
    clean = lookup_ref.strip()
    if not clean:
        raise HTTPException(status_code=400, detail="Application ID or Loan ID is required")

    bundle_res = await call_sp("fn_partner_tracking_lookup", "%s", (clean,)) or {}
    if not bundle_res.get("success"):
        raise HTTPException(
            status_code=int(bundle_res.get("status_code") or 404),
            detail=bundle_res.get("error") or f"No partner application found matching '{clean}'",
        )
    d = bundle_res.get("data") or {}
    app_row = d.get("application") or {}
    loan = d.get("loan")
    kyc = d.get("kyc")
    pay = d.get("latest_payment")
    docs = d.get("documents") or []
    updates = d.get("history") or []
    prereq = await _get_cfg("activation_prerequisites")
    progress = _compute_application_progress(app_row, kyc_row=kyc, loan_row=loan, pay_row=pay)

    raw_tok = (x_onboarding_token or token or "").strip()
    has_valid_token = False
    if raw_tok:
        has_valid_token = bool(
            await call_sp(
                "fn_partner_tracking_verify_token",
                "%s, %s",
                (clean, _hash_secret(raw_tok)),
            )
        )

    # Strictly mask PII on unauthenticated public lookup; return unmasked names only to token holder
    public_keys = {
        "id", "application_code", "registration_type", "status", "current_step",
        "funding_type", "earning_type", "annual_income_range", "annual_turnover_range",
        "investment_budget", "zone_summary", "plan_code", "total_payable", "kyc_status",
        "public_review_comment", "missing_info_requests",
        "partner_id", "partner_code", "submitted_at", "activated_at",
        "created_at", "updated_at", "email_verified", "phone_verified",
    }
    safe_app = {
        **{k: v for k, v in app_row.items() if k in public_keys},
        "full_name": (
            app_row.get("full_name") or ""
            if has_valid_token
            else (_mask_name(app_row.get("full_name") or "") if (app_row.get("full_name") or "").strip() else "")
        ),
        "legal_business_name": (
            app_row.get("legal_business_name") or ""
            if has_valid_token
            else (_mask_name(app_row.get("legal_business_name") or "") if (app_row.get("legal_business_name") or "").strip() else "")
        ),
        "email": _mask_email(app_row.get("email") or ""),
        "phone": _mask_phone(app_row.get("phone") or ""),
        "identity_redacted": not has_valid_token,
    }
    cms_support = await call_sp("fn_public_get_support_contact") or {}
    eff_phone = str(cms_support.get("phone") or "").strip() or prereq.get("support_phone") or "+91 95484 50539"
    eff_email = str(cms_support.get("email") or "").strip() or prereq.get("support_email") or "info@shamiit.com"
    if eff_phone in ("+91 98765 43210", "9876543210"):
        eff_phone = "+91 95484 50539"
    if eff_email.lower() in ("partners@edushamiit.com", "partners@shamiit.com"):
        eff_email = "info@shamiit.com"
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
                "phone": eff_phone,
                "email": eff_email,
                "whatsapp_href": str(cms_support.get("whatsapp_href") or "").strip(),
            },
        },
    }


@router.post("/api/v1/partners/tracking/{lookup_ref}/send-resume-otp")
async def send_draft_resume_otp(lookup_ref: str):
    clean = lookup_ref.strip()
    if not clean:
        raise HTTPException(status_code=400, detail="Application ID or Loan ID is required")

    bundle_res = await call_sp("fn_partner_tracking_lookup", "%s", (clean,)) or {}
    if not bundle_res.get("success"):
        raise HTTPException(status_code=404, detail=f"No partner application found matching '{clean}'")
    app_row = (bundle_res.get("data") or {}).get("application") or {}

    email = (app_row.get("email") or "").strip().lower()
    if not email or "@" not in email:
        raise HTTPException(status_code=400, detail="No registered email address is associated with this draft.")

    code = f"{secrets.randbelow(900000) + 100000}"
    sp_res = await call_sp(
        "fn_partner_otp_send",
        "%s::UUID, %s, %s, %s, %s::BOOLEAN, %s::INTEGER",
        (app_row["id"], "email", email, _hash_secret(code), True, 30),
    ) or {}
    if not sp_res.get("success"):
        raise HTTPException(
            status_code=int(sp_res.get("status_code") or 429),
            detail=sp_res.get("error") or "Please wait 30 seconds before requesting another Resume OTP.",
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

    bundle_res = await call_sp("fn_partner_tracking_lookup", "%s", (clean,)) or {}
    if not bundle_res.get("success"):
        raise HTTPException(status_code=404, detail=f"No partner application found matching '{clean}'")
    app_id = ((bundle_res.get("data") or {}).get("application") or {}).get("id")

    new_resume_tok = secrets.token_urlsafe(24)
    ver_res = await call_sp(
        "fn_partner_otp_verify",
        "%s::UUID, %s, %s, %s::BOOLEAN, %s",
        (app_id, "email", _hash_secret(body.otp_code.strip()), True, _hash_secret(new_resume_tok)),
    ) or {}
    if not ver_res.get("success"):
        raise HTTPException(status_code=int(ver_res.get("status_code") or 400), detail=ver_res.get("error") or "Invalid Resume OTP.")

    full_res = await call_sp("fn_partner_app_get_bundle", "%s::UUID, %s::BOOLEAN", (app_id, False)) or {}
    d = full_res.get("data") or {}
    updated_app = d.get("application") or {}
    kyc = d.get("kyc")
    loan = d.get("loan")
    pay = d.get("latest_payment")
    progress = _compute_application_progress(updated_app, kyc_row=kyc, loan_row=loan, pay_row=pay)
    return {
        "success": True,
        "data": {
            "resume_token": new_resume_tok,
            "application": _sanitize_public_app(updated_app),
            "kyc": kyc,
            "documents": d.get("documents") or [],
            "loan": loan,
            "latest_payment": pay,
            "history": d.get("history") or [],
            "progress": progress,
        },
    }


@router.get("/api/v1/partners/tracking/{lookup_ref}/summary", response_class=HTMLResponse)
async def download_partner_application_summary(
    lookup_ref: str,
    x_onboarding_token: Optional[str] = Header(None, alias="X-Onboarding-Token"),
    token: Optional[str] = Query(None),
):
    res = await track_partner_application_status(
        lookup_ref=lookup_ref,
        x_onboarding_token=x_onboarding_token,
        token=token,
    )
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


_UUID_CONFIG_RE = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", re.IGNORECASE)
_PROTECTED_PARTNER_CONFIG_KEYS = frozenset({
    "activation_prerequisites",
    "financial_criteria",
    "financial_ranges",
    "loan_terms",
    "gateway_settings",
    "onboarding_steps",
})


def _sanitize_partner_settings_rows(raw_rows: Any) -> List[Dict[str, Any]]:
    """Hide empty accidental UUID test keys so Partners Settings shows clean config keys."""
    if not isinstance(raw_rows, list):
        return []
    out: List[Dict[str, Any]] = []
    for item in raw_rows:
        if not isinstance(item, dict):
            continue
        k = str(item.get("config_key") or "").strip()
        v = item.get("config_value")
        if _UUID_CONFIG_RE.match(k) and (not v or v == {}):
            continue
        out.append(item)
    return out


# ===========================================================================
# 2. ADMIN PARTNER MANAGEMENT HUB (/api/v1/admin/partners/*)
# ===========================================================================
@router.get("/api/v1/admin/partners/hub-overview")
async def admin_partner_hub_overview(
    actor: dict = Depends(require_platform_permission("partner.application.view", "partner.reports.view", "master.partners.read")),
):
    """Single-round-trip bootstrap for all 10 Partner Management Hub tabs."""
    _require_hq_admin(actor)

    async def _safe(coro, fallback):
        try:
            res = await coro
            return res if res is not None else fallback
        except Exception as exc:
            logger.warning("[partner_hub] sub-query failed: %s", exc)
            return fallback

    (
        dashboard,
        applications,
        kyc,
        loans,
        zones,
        plans,
        payments,
        outbox,
        settings_rows,
        audit_logs,
    ) = await asyncio.gather(
        _safe(call_sp("fn_partner_admin_dashboard"), {}),
        _safe(
            call_sp(
                "fn_partner_admin_list_applications",
                "%s, %s, %s, %s, %s, %s, %s::INTEGER, %s::INTEGER",
                (None, None, None, None, "created_at", "DESC", 1, 50),
            ),
            {"items": [], "total": 0, "page": 1, "page_size": 50},
        ),
        _safe(call_sp("fn_partner_admin_list_kyc", "%s, %s", (None, None)), []),
        _safe(call_sp("fn_partner_admin_list_loans", "%s, %s", (None, None)), []),
        _safe(call_sp("fn_partner_admin_list_zones"), []),
        _safe(call_sp("fn_partner_admin_list_plans"), {"plans": [], "versions": []}),
        _safe(call_sp("fn_partner_admin_list_payments", "%s", (None,)), []),
        _safe(call_sp("fn_partner_provisioning_list", "%s::UUID, %s", (None, None)), []),
        _safe(call_sp("fn_partner_admin_get_settings"), []),
        _safe(call_sp("fn_partner_admin_audit_logs"), []),
    )

    return {
        "success": True,
        "data": {
            "dashboard": dashboard if isinstance(dashboard, dict) else {},
            "applications": applications if isinstance(applications, dict) else {"items": [], "total": 0},
            "kyc": kyc if isinstance(kyc, list) else [],
            "loans": loans if isinstance(loans, list) else [],
            "zones": zones if isinstance(zones, list) else [],
            "plans": plans if isinstance(plans, dict) else {"plans": [], "versions": []},
            "payments": payments if isinstance(payments, list) else [],
            "outbox": outbox if isinstance(outbox, list) else [],
            "settings": _sanitize_partner_settings_rows(settings_rows),
            "audit_logs": audit_logs if isinstance(audit_logs, list) else [],
        },
    }


@router.get("/api/v1/admin/partners/dashboard")
async def admin_partner_dashboard_metrics(
    actor: dict = Depends(require_platform_permission("partner.reports.view", "partner.application.view", "master.partners.read")),
):
    _require_hq_admin(actor)
    data = await call_sp("fn_partner_admin_dashboard") or {}
    return {"success": True, "data": data}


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
    data = await call_sp(
        "fn_partner_admin_list_applications",
        "%s, %s, %s, %s, %s, %s, %s::INTEGER, %s::INTEGER",
        (search, registration_type, funding_type, status, sort_by, sort_dir, page, page_size),
    ) or {"items": [], "total": 0, "page": page, "page_size": page_size}
    return {"success": True, "data": data}


@router.get("/api/v1/admin/partners/applications/{app_id}")
async def admin_get_partner_application_detail(
    app_id: str,
    actor: dict = Depends(require_platform_permission("partner.application.view", "master.partners.read")),
):
    _require_hq_admin(actor)
    res = await call_sp("fn_partner_app_get_bundle", "%s::UUID, %s::BOOLEAN", (_safe_uuid(app_id), True)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=404, detail="Partner application not found")
    return {"success": True, "data": res.get("data")}


@router.get("/api/v1/admin/partners/applications/{app_id}/documents/{doc_id}/download")
async def admin_download_partner_application_document(
    app_id: str,
    doc_id: str,
    download: int = Query(0, ge=0, le=1),
    actor: dict = Depends(require_platform_permission("partner.application.view", "partner.kyc.verify", "partner.loan.review", "master.partners.read")),
):
    _require_hq_admin(actor)
    uid_app = _safe_uuid(app_id)
    uid_doc = _safe_uuid(doc_id)
    if not uid_app or not uid_doc:
        raise HTTPException(status_code=400, detail="Valid application_id and doc_id required")
    doc = await call_sp("fn_partner_admin_get_document", "%s::UUID, %s::UUID", (uid_app, uid_doc))
    if not isinstance(doc, dict) or not doc.get("storage_path"):
        raise HTTPException(status_code=404, detail="Partner document not found")

    bucket = str(doc.get("storage_bucket") or "master-assets")
    obj_path = str(doc.get("storage_path") or "")
    file_name = str(doc.get("file_name") or "document.pdf").replace('"', "")
    mime_type = str(doc.get("mime_type") or "application/pdf")
    try:
        raw_bytes = await storage_download_object(bucket, obj_path)
    except Exception as exc:
        logger.error("[admin_doc_download] Storage fetch failed app=%s doc=%s: %s", uid_app, uid_doc, exc)
        raise HTTPException(status_code=502, detail="Could not retrieve document from storage")

    disp = "attachment" if download == 1 else "inline"
    return Response(
        content=raw_bytes,
        media_type=mime_type,
        headers={
            "Content-Disposition": f'{disp}; filename="{file_name}"',
            "X-Content-Type-Options": "nosniff",
        },
    )


@router.post("/api/v1/admin/partners/applications")
async def admin_create_partner_application(
    body: AdminApplicationUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.application.review", "partner.application.approve")),
):
    _require_hq_admin(actor)
    res = await call_sp(
        "fn_partner_admin_upsert_application",
        "%s::JSONB, %s::UUID, %s",
        (json.dumps(body.model_dump(exclude_none=True)), _safe_uuid(str(actor["id"])), actor["email"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to create application")
    saved = res.get("data") or {}
    await record_platform_audit(actor, "PARTNER_APP_CREATED", "partner_applications", str(saved.get("id") or ""), request=request)
    return {"success": True, "data": saved}


@router.put("/api/v1/admin/partners/applications/{app_id}")
async def admin_update_partner_application(
    app_id: str,
    body: AdminApplicationUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.application.review", "partner.application.approve")),
):
    _require_hq_admin(actor)
    payload = body.model_dump(exclude_none=True)
    payload["application_id"] = _safe_uuid(app_id)
    if not payload["application_id"]:
        raise HTTPException(status_code=400, detail="Valid application_id required")
    res = await call_sp(
        "fn_partner_admin_upsert_application",
        "%s::JSONB, %s::UUID, %s",
        (json.dumps(payload), _safe_uuid(str(actor["id"])), actor["email"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to update application")
    saved = res.get("data") or {}
    await record_platform_audit(actor, "PARTNER_APP_UPDATED", "partner_applications", app_id, request=request)
    return {"success": True, "data": saved}


@router.delete("/api/v1/admin/partners/applications/{app_id}")
async def admin_delete_partner_application(
    app_id: str,
    request: Request,
    purge_linked_partner: bool = Query(False),
    actor: dict = Depends(require_platform_permission("partner.application.approve", "partner.application.review")),
):
    _require_hq_admin(actor)
    uid = _safe_uuid(app_id)
    if not uid:
        raise HTTPException(status_code=400, detail="Valid application_id required")
    res = await call_sp(
        "fn_partner_admin_delete_application",
        "%s::UUID, %s::BOOLEAN, %s::UUID, %s",
        (uid, bool(purge_linked_partner), _safe_uuid(str(actor["id"])), actor["email"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to delete application")
    await record_platform_audit(
        actor,
        "PARTNER_APP_DELETED",
        "partner_applications",
        app_id,
        reason=f"purge_linked_partner={purge_linked_partner}",
        request=request,
    )
    return {"success": True, "data": res}


@router.post("/api/v1/admin/partners/applications/{app_id}/review")
async def admin_review_partner_application(
    app_id: str,
    body: AdminApplicationReviewRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.application.review", "partner.application.approve")),
):
    _require_hq_admin(actor)
    act = body.action.strip().lower()
    if act == "note":
        act = "add_note"
    res = await call_sp(
        "fn_partner_admin_review_application",
        "%s::UUID, %s, %s::UUID, %s, %s::UUID, %s, %s, %s::JSONB",
        (
            _safe_uuid(app_id),
            act,
            _safe_uuid(str(actor["id"])),
            actor["email"],
            _safe_uuid(body.reviewer_id),
            body.public_comment or "",
            body.internal_notes or "",
            json.dumps(body.missing_items or []),
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Invalid review action")

    if act == "request_info":
        await _notify_applicant(
            email=res.get("email"),
            phone=res.get("phone"),
            subject=f"Action Required: Partner Application {res.get('application_code')}",
            message=body.public_comment or "Please upload requested documents or details in Track Application Status.",
            app_code=str(res.get("application_code") or ""),
        )
    elif act == "reject":
        await _notify_applicant(
            email=res.get("email"),
            phone=res.get("phone"),
            subject=f"Application Decision — {res.get('application_code')}",
            message=body.public_comment or "Your partner application could not be approved at this stage.",
            app_code=str(res.get("application_code") or ""),
        )

    await record_platform_audit(
        actor,
        f"PARTNER_APP_{act.upper()}",
        "partner_applications",
        app_id,
        reason=str(res.get("reason") or act),
        request=request,
    )
    return {"success": True, "data": {"application_id": app_id, "status": res.get("status")}}


@router.get("/api/v1/admin/partners/kyc")
async def admin_list_kyc_records(
    status: Optional[str] = None,
    search: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("partner.kyc.verify", "partner.application.view")),
):
    _require_hq_admin(actor)
    rows = await call_sp("fn_partner_admin_list_kyc", "%s, %s", (status, search))
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/api/v1/admin/partners/kyc")
async def admin_create_kyc_record(
    body: AdminKycUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.kyc.verify")),
):
    _require_hq_admin(actor)
    res = await call_sp(
        "fn_partner_admin_upsert_kyc",
        "%s::JSONB, %s::UUID",
        (json.dumps(body.model_dump(exclude_none=True)), _safe_uuid(str(actor["id"]))),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to create KYC record")
    saved = res.get("data") or {}
    await record_platform_audit(actor, "PARTNER_KYC_SAVED", "partner_kyc_records", str(saved.get("id") or ""), request=request)
    return {"success": True, "data": saved}


@router.put("/api/v1/admin/partners/kyc/{kyc_id}")
async def admin_update_kyc_record(
    kyc_id: str,
    body: AdminKycUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.kyc.verify")),
):
    _require_hq_admin(actor)
    payload = body.model_dump(exclude_none=True)
    payload["kyc_id"] = _safe_uuid(kyc_id)
    if not payload["kyc_id"]:
        raise HTTPException(status_code=400, detail="Valid kyc_id required")
    res = await call_sp(
        "fn_partner_admin_upsert_kyc",
        "%s::JSONB, %s::UUID",
        (json.dumps(payload), _safe_uuid(str(actor["id"]))),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to update KYC record")
    await record_platform_audit(actor, "PARTNER_KYC_UPDATED", "partner_kyc_records", kyc_id, request=request)
    return {"success": True, "data": res.get("data")}


@router.delete("/api/v1/admin/partners/kyc/{kyc_id}")
async def admin_delete_kyc_record(
    kyc_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.kyc.verify")),
):
    _require_hq_admin(actor)
    uid = _safe_uuid(kyc_id)
    if not uid:
        raise HTTPException(status_code=400, detail="Valid kyc_id required")
    res = await call_sp("fn_partner_admin_delete_kyc", "%s::UUID, %s::UUID", (uid, _safe_uuid(str(actor["id"])))) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to delete KYC record")
    await record_platform_audit(actor, "PARTNER_KYC_DELETED", "partner_kyc_records", kyc_id, request=request)
    return {"success": True, "data": res}


@router.post("/api/v1/admin/partners/kyc/{kyc_id}/decision")
async def admin_decide_kyc(
    kyc_id: str,
    body: AdminKycDecisionRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.kyc.verify")),
):
    _require_hq_admin(actor)
    act = body.action.strip().lower()
    res = await call_sp(
        "fn_partner_admin_decide_kyc",
        "%s::UUID, %s, %s::UUID, %s, %s, %s",
        (_safe_uuid(kyc_id), act, _safe_uuid(str(actor["id"])), actor["email"], body.public_notes, body.reviewer_notes),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "KYC update failed")

    new_kyc_stat = str(res.get("verification_status") or "")
    await _notify_applicant(
        email=res.get("email"),
        phone=res.get("phone"),
        subject=f"KYC Update ({new_kyc_stat.replace('_', ' ').title()}) — {res.get('application_code')}",
        message=body.public_notes or f"Your KYC status has been updated to {new_kyc_stat}.",
        app_code=str(res.get("application_code") or ""),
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
    rows = await call_sp("fn_partner_admin_list_loans", "%s, %s", (status, search))
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/api/v1/admin/partners/loans")
async def admin_create_partner_loan(
    body: AdminLoanUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.loan.review", "partner.loan.approve")),
):
    _require_hq_admin(actor)
    res = await call_sp(
        "fn_partner_admin_upsert_loan",
        "%s::JSONB, %s::UUID, %s",
        (json.dumps(body.model_dump(exclude_none=True)), _safe_uuid(str(actor["id"])), actor["email"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to save loan application")
    saved = res.get("data") or {}
    await record_platform_audit(actor, "PARTNER_LOAN_SAVED", "partner_loan_applications", str(saved.get("id") or ""), request=request)
    return {"success": True, "data": saved}


@router.put("/api/v1/admin/partners/loans/{loan_id}")
async def admin_update_partner_loan(
    loan_id: str,
    body: AdminLoanUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.loan.review", "partner.loan.approve")),
):
    _require_hq_admin(actor)
    payload = body.model_dump(exclude_none=True)
    payload["loan_id"] = _safe_uuid(loan_id)
    if not payload["loan_id"]:
        raise HTTPException(status_code=400, detail="Valid loan_id required")
    res = await call_sp(
        "fn_partner_admin_upsert_loan",
        "%s::JSONB, %s::UUID, %s",
        (json.dumps(payload), _safe_uuid(str(actor["id"])), actor["email"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to update loan application")
    await record_platform_audit(actor, "PARTNER_LOAN_UPDATED", "partner_loan_applications", loan_id, request=request)
    return {"success": True, "data": res.get("data")}


@router.delete("/api/v1/admin/partners/loans/{loan_id}")
async def admin_delete_partner_loan(
    loan_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.loan.approve", "partner.loan.review")),
):
    _require_hq_admin(actor)
    uid = _safe_uuid(loan_id)
    if not uid:
        raise HTTPException(status_code=400, detail="Valid loan_id required")
    res = await call_sp("fn_partner_admin_delete_loan", "%s::UUID, %s::UUID", (uid, _safe_uuid(str(actor["id"])))) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to delete loan application")
    await record_platform_audit(actor, "PARTNER_LOAN_DELETED", "partner_loan_applications", loan_id, request=request)
    return {"success": True, "data": res}


@router.post("/api/v1/admin/partners/loans/{loan_id}/decision")
async def admin_decide_partner_loan(
    loan_id: str,
    body: AdminLoanDecisionRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.loan.review", "partner.loan.approve")),
):
    _require_hq_admin(actor)
    act = body.action.strip().lower()
    res = await call_sp(
        "fn_partner_admin_decide_loan",
        "%s::UUID, %s, %s::UUID, %s, %s, %s::UUID, %s, %s",
        (
            _safe_uuid(loan_id),
            act,
            _safe_uuid(str(actor["id"])),
            actor.get("full_name") or actor["email"],
            actor["email"],
            _safe_uuid(body.finance_reviewer_id),
            body.public_comment or "",
            body.internal_comment or "",
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Invalid loan decision action")

    if act == "assign_reviewer":
        return {"success": True, "data": {"loan_id": loan_id, "assigned_finance_reviewer_id": res.get("assigned_finance_reviewer_id")}}

    act_res = res.get("activation")
    if act == "approve" and isinstance(act_res, dict) and act_res.get("success"):
        await _sync_activated_partner_downstream(str(act_res["partner_id"]), res.get("application") or {})

    new_loan_stat = str(res.get("status") or "")
    await _notify_applicant(
        email=res.get("email"),
        phone=res.get("phone"),
        subject=f"Partner Loan {new_loan_stat.replace('_', ' ').title()} — {res.get('loan_reference')}",
        message=body.public_comment or f"Your loan application {res.get('loan_reference')} status is now {new_loan_stat}.",
        app_code=str(res.get("loan_reference") or ""),
    )
    await record_platform_audit(actor, f"PARTNER_LOAN_{act.upper()}", "partner_loan_applications", loan_id, request=request)
    return {"success": True, "data": {"loan_id": loan_id, "status": new_loan_stat, "activation": act_res}}


@router.get("/api/v1/admin/partners/zones")
async def admin_list_partner_zones(
    actor: dict = Depends(require_platform_permission("partner.zone.manage", "partner.application.view")),
):
    _require_hq_admin(actor)
    rows = await call_sp("fn_partner_admin_list_zones")
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/api/v1/admin/partners/zones")
async def admin_upsert_partner_zone(
    body: AdminZoneUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.zone.manage")),
):
    _require_hq_admin(actor)
    res = await call_sp(
        "fn_partner_admin_upsert_zone",
        "%s::JSONB, %s::UUID",
        (
            json.dumps({
                "id": _safe_uuid(body.zone_id),
                "zone_code": body.zone_code.strip().upper(),
                "zone_name": body.zone_name,
                "zone_type": body.zone_type,
                "country": body.country,
                "state": body.state,
                "district": body.district,
                "city": body.city,
                "pincode": body.pincode,
                "coverage_radius_km": body.coverage_radius_km,
                "is_exclusive": body.is_exclusive,
                "is_active": body.is_active,
                "availability_status": body.availability_status,
                "zone_surcharge": body.zone_surcharge,
                "restrictions": body.restrictions,
                "assigned_partner_id": _safe_uuid(body.assigned_partner_id),
                "override_reason": body.override_reason or "",
            }),
            _safe_uuid(str(actor["id"])),
        ),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to save zone")
    saved = res.get("data") or {}
    await record_platform_audit(actor, "PARTNER_ZONE_SAVED", "partner_zones", str(saved.get("id") or ""), reason=body.override_reason, request=request)
    return {"success": True, "data": saved}


@router.put("/api/v1/admin/partners/zones/{zone_id}")
async def admin_update_partner_zone(
    zone_id: str,
    body: AdminZoneUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.zone.manage")),
):
    body.zone_id = zone_id
    return await admin_upsert_partner_zone(body, request, actor)


@router.delete("/api/v1/admin/partners/zones/{zone_id}")
async def admin_delete_partner_zone(
    zone_id: str,
    request: Request,
    force: bool = Query(False),
    actor: dict = Depends(require_platform_permission("partner.zone.manage")),
):
    _require_hq_admin(actor)
    uid = _safe_uuid(zone_id)
    if not uid:
        raise HTTPException(status_code=400, detail="Valid zone_id required")
    res = await call_sp("fn_partner_admin_delete_zone", "%s::UUID, %s::BOOLEAN, %s::UUID", (uid, bool(force), _safe_uuid(str(actor["id"])))) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to delete zone")
    await record_platform_audit(actor, "PARTNER_ZONE_DELETED", "partner_zones", zone_id, reason=f"force={force}", request=request)
    return {"success": True, "data": res}


@router.get("/api/v1/admin/partners/plans")
async def admin_list_partner_plans(
    actor: dict = Depends(require_platform_permission("partner.plan.manage", "partner.application.view")),
):
    _require_hq_admin(actor)
    data = await call_sp("fn_partner_admin_list_plans") or {"plans": [], "versions": []}
    return {"success": True, "data": data}


@router.post("/api/v1/admin/partners/plans")
async def admin_upsert_partner_plan(
    body: AdminPlanUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.plan.manage")),
):
    _require_hq_admin(actor)
    res = await call_sp(
        "fn_partner_admin_upsert_plan",
        "%s::JSONB, %s::UUID",
        (json.dumps(body.model_dump()), _safe_uuid(str(actor["id"]))),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=400, detail=res.get("error") or "Failed to save partner plan")
    plan = res.get("data") or {}
    from app.cache.public_response_cache import invalidate_public_cache_prefix
    await invalidate_public_cache_prefix("pub_ops:")
    await record_platform_audit(actor, "PARTNER_PLAN_VERSION_SAVED", "subscription_plans", str(plan.get("id") or ""), reason=body.change_summary, request=request)
    return {"success": True, "data": plan}


@router.put("/api/v1/admin/partners/plans/{plan_id}")
async def admin_update_partner_plan(
    plan_id: str,
    body: AdminPlanUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.plan.manage")),
):
    return await admin_upsert_partner_plan(body, request, actor)


@router.delete("/api/v1/admin/partners/plans/{plan_id}")
async def admin_delete_partner_plan(
    plan_id: str,
    request: Request,
    force: bool = Query(False),
    reassign_plan_id: Optional[str] = Query(None),
    actor: dict = Depends(require_platform_permission("partner.plan.manage")),
):
    _require_hq_admin(actor)
    uid = _safe_uuid(plan_id)
    if not uid:
        raise HTTPException(status_code=400, detail="Valid plan_id required")
    res = await call_sp("fn_platform_delete_plan", "%s::UUID, %s::BOOLEAN, %s::UUID", (uid, bool(force), _safe_uuid(reassign_plan_id))) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to delete partner plan")
    from app.cache.public_response_cache import invalidate_public_cache_prefix
    await invalidate_public_cache_prefix("pub_ops:")
    await record_platform_audit(actor, "PARTNER_PLAN_DELETED", "subscription_plans", plan_id, reason=f"force={force}", request=request)
    return {"success": True, "data": res}


@router.delete("/api/v1/admin/partners/plan-versions/{version_id}")
async def admin_delete_partner_plan_version(
    version_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.plan.manage")),
):
    _require_hq_admin(actor)
    uid = _safe_uuid(version_id)
    if not uid:
        raise HTTPException(status_code=400, detail="Valid version_id required")
    res = await call_sp("fn_partner_admin_delete_plan_version", "%s::UUID", (uid,)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to delete plan version")
    await record_platform_audit(actor, "PARTNER_PLAN_VERSION_DELETED", "partner_plan_versions", version_id, request=request)
    return {"success": True, "data": res}


@router.get("/api/v1/admin/partners/payments")
async def admin_list_partner_payments(
    status: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("partner.payment.view", "partner.application.view")),
):
    _require_hq_admin(actor)
    rows = await call_sp("fn_partner_admin_list_payments", "%s", (status,))
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/api/v1/admin/partners/payments")
async def admin_create_partner_payment(
    body: AdminPaymentUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.payment.reconcile")),
):
    _require_hq_admin(actor)
    res = await call_sp(
        "fn_partner_admin_upsert_payment",
        "%s::JSONB, %s::UUID",
        (json.dumps(body.model_dump(exclude_none=True)), _safe_uuid(str(actor["id"]))),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to create payment")
    saved = res.get("data") or {}
    await record_platform_audit(actor, "PARTNER_PAYMENT_CREATED", "partner_payments", str(saved.get("id") or ""), request=request)
    return {"success": True, "data": saved}


@router.put("/api/v1/admin/partners/payments/{payment_id}")
async def admin_update_partner_payment(
    payment_id: str,
    body: AdminPaymentUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.payment.reconcile")),
):
    _require_hq_admin(actor)
    payload = body.model_dump(exclude_none=True)
    payload["payment_id"] = _safe_uuid(payment_id)
    if not payload["payment_id"]:
        raise HTTPException(status_code=400, detail="Valid payment_id required")
    res = await call_sp(
        "fn_partner_admin_upsert_payment",
        "%s::JSONB, %s::UUID",
        (json.dumps(payload), _safe_uuid(str(actor["id"]))),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to update payment")
    await record_platform_audit(actor, "PARTNER_PAYMENT_UPDATED", "partner_payments", payment_id, request=request)
    return {"success": True, "data": res.get("data")}


@router.delete("/api/v1/admin/partners/payments/{payment_id}")
async def admin_delete_partner_payment(
    payment_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.payment.reconcile")),
):
    _require_hq_admin(actor)
    uid = _safe_uuid(payment_id)
    if not uid:
        raise HTTPException(status_code=400, detail="Valid payment_id required")
    res = await call_sp("fn_partner_admin_delete_payment", "%s::UUID, %s::UUID", (uid, _safe_uuid(str(actor["id"])))) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to delete payment")
    await record_platform_audit(actor, "PARTNER_PAYMENT_DELETED", "partner_payments", payment_id, request=request)
    return {"success": True, "data": res}


@router.post("/api/v1/admin/partners/payments/{payment_id}/reconcile")
async def admin_reconcile_partner_payment(
    payment_id: str,
    body: AdminPaymentReconcileRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.payment.reconcile")),
):
    _require_hq_admin(actor)
    act = body.action.strip().lower()
    res = await call_sp(
        "fn_partner_admin_reconcile_payment",
        "%s::UUID, %s, %s, %s::NUMERIC, %s, %s::UUID",
        (_safe_uuid(payment_id), act, body.reference or "", body.refund_amount, body.reason or "", _safe_uuid(str(actor["id"]))),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Invalid payment action")

    if act == "verify":
        if not res.get("idempotent") and isinstance(res.get("activation"), dict):
            partner_id = str(res["activation"]["partner_id"])
            downstream = await _sync_activated_partner_downstream(partner_id, res.get("application") or {})
            res = {"payment_status": "successful", "activation": res["activation"], **downstream}
        else:
            res = {"payment_status": "successful", "activation": res.get("activation"), "idempotent": True}
        await record_platform_audit(actor, "PARTNER_PAYMENT_RECONCILED", "partner_payments", payment_id, reason=body.reason, request=request)
        return {"success": True, "data": res}

    if act == "fail":
        await record_platform_audit(actor, "PARTNER_PAYMENT_FAILED", "partner_payments", payment_id, reason=body.reason, request=request)
        return {"success": True, "data": {"status": "failed"}}

    await record_platform_audit(actor, f"PARTNER_PAYMENT_{str(res.get('status') or '').upper()}", "partner_payments", payment_id, reason=body.reason, request=request)
    return {"success": True, "data": {"status": res.get("status"), "refund_amount": res.get("refund_amount")}}


@router.post("/api/v1/admin/partners/activation/{app_id}")
async def admin_activate_partner(
    app_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.activate")),
):
    _require_hq_admin(actor)
    res = await call_sp("fn_activate_partner_from_application", "%s::UUID, %s::UUID", (app_id, _safe_uuid(str(actor["id"]))))
    if not isinstance(res, dict) or not res.get("success"):
        raise HTTPException(status_code=400, detail=(res or {}).get("error") or "Activation prerequisites not satisfied")
    if not res.get("idempotent"):
        bundle_res = await call_sp("fn_partner_app_get_bundle", "%s::UUID, %s::BOOLEAN", (_safe_uuid(app_id), True)) or {}
        app_full = (bundle_res.get("data") or {}).get("application") or {}
        await _sync_activated_partner_downstream(str(res["partner_id"]), app_full)
    await record_platform_audit(actor, "PARTNER_ACTIVATED_FROM_APP", "partner_applications", app_id, request=request, metadata=res)
    return {"success": True, "data": res}


@router.get("/api/v1/admin/partners/provisioning-outbox")
async def admin_list_partner_provisioning_outbox(
    partner_id: Optional[str] = None,
    status: Optional[str] = None,
    actor: dict = Depends(require_platform_permission("partner.activate", "partner.application.view")),
):
    _require_hq_admin(actor)
    rows = await call_sp("fn_partner_provisioning_list", "%s::UUID, %s", (_safe_uuid(partner_id), status))
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/api/v1/admin/partners/provisioning-outbox")
async def admin_create_partner_provisioning_outbox(
    body: AdminOutboxUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.activate")),
):
    _require_hq_admin(actor)
    res = await call_sp("fn_partner_admin_upsert_outbox", "%s::JSONB", (json.dumps(body.model_dump(exclude_none=True)),)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to save outbox entry")
    saved = res.get("data") or {}
    await record_platform_audit(actor, "PARTNER_OUTBOX_SAVED", "partner_provisioning_outbox", str(saved.get("id") or ""), request=request)
    return {"success": True, "data": saved}


@router.put("/api/v1/admin/partners/provisioning-outbox/{outbox_id}")
async def admin_update_partner_provisioning_outbox(
    outbox_id: str,
    body: AdminOutboxUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.activate")),
):
    _require_hq_admin(actor)
    payload = body.model_dump(exclude_none=True)
    payload["outbox_id"] = _safe_uuid(outbox_id)
    if not payload["outbox_id"]:
        raise HTTPException(status_code=400, detail="Valid outbox_id required")
    res = await call_sp("fn_partner_admin_upsert_outbox", "%s::JSONB", (json.dumps(payload),)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to update outbox entry")
    await record_platform_audit(actor, "PARTNER_OUTBOX_UPDATED", "partner_provisioning_outbox", outbox_id, request=request)
    return {"success": True, "data": res.get("data")}


@router.delete("/api/v1/admin/partners/provisioning-outbox/{outbox_id}")
async def admin_delete_partner_provisioning_outbox(
    outbox_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.activate")),
):
    _require_hq_admin(actor)
    uid = _safe_uuid(outbox_id)
    if not uid:
        raise HTTPException(status_code=400, detail="Valid outbox_id required")
    res = await call_sp("fn_partner_admin_delete_outbox", "%s::UUID", (uid,)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to delete outbox entry")
    await record_platform_audit(actor, "PARTNER_OUTBOX_DELETED", "partner_provisioning_outbox", outbox_id, request=request)
    return {"success": True, "data": res}


@router.post("/api/v1/admin/partners/provisioning-outbox/retry")
async def admin_retry_partner_provisioning_outbox(
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.activate")),
):
    _require_hq_admin(actor)
    processed = await process_partner_provisioning_outbox_batch(limit=50)
    await record_platform_audit(actor, "PARTNER_PROVISIONING_RETRIED", "partner_provisioning_outbox", "batch", request=request)
    return {"success": True, "data": {"processed": processed}}


@router.get("/api/v1/admin/partners/settings")
async def admin_get_partner_onboarding_settings(
    actor: dict = Depends(require_platform_permission("partner.plan.manage", "partner.application.view")),
):
    _require_hq_admin(actor)
    rows = await call_sp("fn_partner_admin_get_settings")
    return {"success": True, "data": _sanitize_partner_settings_rows(rows)}


@router.put("/api/v1/admin/partners/settings/{config_key}")
async def admin_update_partner_onboarding_settings(
    config_key: str,
    payload: Dict[str, Any],
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.plan.manage")),
):
    _require_hq_admin(actor)
    clean_key = config_key.strip()
    if not clean_key:
        raise HTTPException(status_code=400, detail="config_key is required")
    await call_sp(
        "fn_partner_admin_upsert_setting",
        "%s, %s::JSONB, %s::UUID",
        (clean_key, json.dumps(payload), _safe_uuid(str(actor["id"]))),
    )
    await record_platform_audit(actor, "PARTNER_SETTINGS_UPDATED", "partner_onboarding_configs", clean_key, request=request)
    return {"success": True, "data": {"config_key": clean_key}}


@router.delete("/api/v1/admin/partners/settings/{config_key}")
async def admin_delete_partner_onboarding_setting(
    config_key: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.plan.manage")),
):
    _require_hq_admin(actor)
    clean_key = config_key.strip()
    if not clean_key:
        raise HTTPException(status_code=400, detail="config_key is required")
    if clean_key in _PROTECTED_PARTNER_CONFIG_KEYS:
        raise HTTPException(status_code=400, detail=f"Core configuration key '{clean_key}' cannot be deleted")
    res = await call_sp("fn_partner_admin_delete_setting", "%s", (clean_key,)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 404), detail=res.get("error") or "Configuration key not found")
    await record_platform_audit(actor, "PARTNER_SETTINGS_DELETED", "partner_onboarding_configs", clean_key, request=request)
    return {"success": True, "data": {"deleted_key": clean_key}}


@router.get("/api/v1/admin/partners/audit-logs")
async def admin_partner_audit_logs(
    actor: dict = Depends(require_platform_permission("partner.reports.view", "master.partners.read")),
):
    _require_hq_admin(actor)
    rows = await call_sp("fn_partner_admin_audit_logs")
    return {"success": True, "data": rows if isinstance(rows, list) else []}


@router.post("/api/v1/admin/partners/audit-logs")
async def admin_create_partner_audit_log(
    body: AdminAuditLogUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.application.review", "partner.reports.view")),
):
    _require_hq_admin(actor)
    res = await call_sp(
        "fn_partner_admin_upsert_audit_log",
        "%s::JSONB, %s::UUID, %s",
        (json.dumps(body.model_dump(exclude_none=True)), _safe_uuid(str(actor["id"])), actor["email"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to save audit log")
    saved = res.get("data") or {}
    await record_platform_audit(actor, "PARTNER_AUDIT_LOG_CREATED", "partner_status_history", str(saved.get("id") or ""), request=request)
    return {"success": True, "data": saved}


@router.put("/api/v1/admin/partners/audit-logs/{log_id}")
async def admin_update_partner_audit_log(
    log_id: str,
    body: AdminAuditLogUpsertRequest,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.application.review", "partner.reports.view")),
):
    _require_hq_admin(actor)
    payload = body.model_dump(exclude_none=True)
    payload["log_id"] = _safe_uuid(log_id)
    if not payload["log_id"]:
        raise HTTPException(status_code=400, detail="Valid log_id required")
    res = await call_sp(
        "fn_partner_admin_upsert_audit_log",
        "%s::JSONB, %s::UUID, %s",
        (json.dumps(payload), _safe_uuid(str(actor["id"])), actor["email"]),
    ) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to update audit log")
    await record_platform_audit(actor, "PARTNER_AUDIT_LOG_UPDATED", "partner_status_history", log_id, request=request)
    return {"success": True, "data": res.get("data")}


@router.delete("/api/v1/admin/partners/audit-logs/{log_id}")
async def admin_delete_partner_audit_log(
    log_id: str,
    request: Request,
    actor: dict = Depends(require_platform_permission("partner.application.approve")),
):
    _require_hq_admin(actor)
    uid = _safe_uuid(log_id)
    if not uid:
        raise HTTPException(status_code=400, detail="Valid log_id required")
    res = await call_sp("fn_partner_admin_delete_audit_log", "%s::UUID", (uid,)) or {}
    if not res.get("success"):
        raise HTTPException(status_code=int(res.get("status_code") or 400), detail=res.get("error") or "Failed to delete audit log")
    await record_platform_audit(actor, "PARTNER_AUDIT_LOG_DELETED", "partner_status_history", log_id, request=request)
    return {"success": True, "data": res}


@router.get("/api/v1/admin/partners/reports/export")
async def admin_export_partner_onboarding_csv(
    actor: dict = Depends(require_platform_permission("partner.reports.view", "partner.application.view")),
):
    _require_hq_admin(actor)
    rows = await call_sp("fn_partner_admin_export_applications") or []
    buf = io.StringIO()
    w = SafeCsvWriter(buf)
    w.writerow(["ApplicationID", "Type", "Applicant", "Email", "Funding", "Plan", "Zone", "Status", "KYC", "TotalPayableINR", "PartnerCode", "CreatedAt"])
    for r in rows:
        w.writerow([
            r["application_code"], r["registration_type"], r["applicant"], _mask_email(r.get("email") or ""),
            r["funding_type"], r["plan_code"], r["zone_summary"], r["status"], r["kyc_status"],
            r["total_payable"], r.get("partner_code") or "", r["created_at"],
        ])
    buf.seek(0)
    return StreamingResponse(
        iter([buf.getvalue()]),
        media_type="text/csv",
        headers={"Content-Disposition": "attachment; filename=edushamiit_partner_onboarding_report.csv"},
    )

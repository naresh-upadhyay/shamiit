import json
import secrets

from fastapi.testclient import TestClient

from app.main import app
from app.services.db_pool import exec_sql_sync
from tests.e2e_auth_helper import owner_creds


def test_partner_hub_full_crud_across_all_tabs_e2e():
    suffix = secrets.token_hex(4)
    owner_email, owner_password = owner_creds()

    created_app_id = None
    created_zone_id = None
    created_plan_id = None
    created_plan_code = f"crud_test_{suffix}"
    created_zone_code = f"ZONE-TEST-{suffix.upper()}"
    created_setting_key = f"crud_cfg_{suffix}"

    try:
        with TestClient(app) as client:
            adm_login = client.post("/api/auth/login", json={"email": owner_email, "password": owner_password})
            assert adm_login.status_code == 200, adm_login.text
            hdr = {"Authorization": f"Bearer {adm_login.json()['data']['token']}"}

            # 1. Zone CRUD
            z_create = client.post(
                "/api/v1/admin/partners/zones",
                headers=hdr,
                json={
                    "zone_code": created_zone_code,
                    "zone_name": f"CRUD Zone {suffix}",
                    "zone_type": "domestic",
                    "country": "India",
                    "state": "Delhi",
                    "city": "New Delhi",
                    "pincode": "110099",
                    "coverage_radius_km": 25,
                    "is_exclusive": True,
                    "is_active": True,
                    "availability_status": "available",
                    "zone_surcharge": 5000.0,
                },
            )
            assert z_create.status_code == 200, z_create.text
            created_zone_id = z_create.json()["data"]["id"]

            z_upd = client.put(
                f"/api/v1/admin/partners/zones/{created_zone_id}",
                headers=hdr,
                json={
                    "zone_code": created_zone_code,
                    "zone_name": f"CRUD Zone Updated {suffix}",
                    "zone_type": "domestic",
                    "country": "India",
                    "state": "Delhi",
                    "city": "New Delhi",
                    "pincode": "110099",
                    "coverage_radius_km": 40,
                    "zone_surcharge": 7500.0,
                },
            )
            assert z_upd.status_code == 200, z_upd.text
            assert z_upd.json()["data"]["zone_name"] == f"CRUD Zone Updated {suffix}"

            # 2. Plan & Plan Version CRUD (yearly-only subscription_plans)
            p_create = client.post(
                "/api/v1/admin/partners/plans",
                headers=hdr,
                json={
                    "code": created_plan_code,
                    "name": f"CRUD Plan {suffix}",
                    "description": "Temp test plan",
                    "plan_tier": "starter",
                    "actual_yearly_fee_inr": 25000.0,
                    "current_yearly_fee_inr": 19990.0,
                    "actual_yearly_fee_usd": 349.0,
                    "current_yearly_fee_usd": 249.0,
                    "tax_rate_pct": 18.0,
                    "default_revenue_share_pct": 15.0,
                    "max_institutes": 10,
                    "max_students": 2000,
                    "is_active": True,
                    "change_summary": "Initial CRUD test v1",
                },
            )
            assert p_create.status_code == 200, p_create.text
            created_plan_id = p_create.json()["data"]["id"]

            p_upd = client.put(
                f"/api/v1/admin/partners/plans/{created_plan_id}",
                headers=hdr,
                json={
                    "code": created_plan_code,
                    "name": f"CRUD Plan v2 {suffix}",
                    "description": "Updated test plan",
                    "plan_tier": "starter",
                    "actual_yearly_fee_inr": 30000.0,
                    "current_yearly_fee_inr": 24990.0,
                    "is_active": False,
                    "change_summary": "Updated pricing v2",
                },
            )
            assert p_upd.status_code == 200, p_upd.text

            plans_list = client.get("/api/v1/admin/partners/plans", headers=hdr).json()["data"]
            vers = [v for v in plans_list["versions"] if v["plan_code"] == created_plan_code]
            assert len(vers) == 2
            del_v = client.delete(f"/api/v1/admin/partners/plan-versions/{vers[0]['id']}", headers=hdr)
            assert del_v.status_code == 200, del_v.text

            # 3. Application CRUD
            app_email = f"hubcrud_{suffix}@example.com"
            a_create = client.post(
                "/api/v1/admin/partners/applications",
                headers=hdr,
                json={
                    "registration_type": "individual",
                    "full_name": f"Hub CRUD User {suffix}",
                    "email": app_email,
                    "phone": "+919876500111",
                    "email_verified": True,
                    "address": "Plot 42, Sector 18",
                    "city": "Noida",
                    "state": "Uttar Pradesh",
                    "country": "India",
                    "pincode": "201301",
                    "funding_type": "self_funded",
                    "plan_code": created_plan_code,
                    "zone_id": created_zone_id,
                    "zone_summary": "Noida Test Zone",
                    "status": "PAYMENT_PENDING",
                },
            )
            assert a_create.status_code == 200, a_create.text
            created_app_id = a_create.json()["data"]["id"]

            a_upd = client.put(
                f"/api/v1/admin/partners/applications/{created_app_id}",
                headers=hdr,
                json={
                    "full_name": f"Hub CRUD Edited {suffix}",
                    "email": app_email,
                    "plan_code": created_plan_code,
                    "total_payable": 44444.0,
                    "status": "PAYMENT_VERIFICATION_PENDING",
                },
            )
            assert a_upd.status_code == 200, a_upd.text
            assert a_upd.json()["data"]["status"] == "PAYMENT_VERIFICATION_PENDING"

            # Plan deletion without force must fail with 409 because application references it
            p_del_blocked = client.delete(f"/api/v1/admin/partners/plans/{created_plan_id}", headers=hdr)
            assert p_del_blocked.status_code == 409, p_del_blocked.text

            # 4. KYC CRUD
            k_create = client.post(
                "/api/v1/admin/partners/kyc",
                headers=hdr,
                json={
                    "application_id": created_app_id,
                    "pan_masked": "ABCDE****F",
                    "aadhaar_last4": "4321",
                    "verification_status": "under_review",
                    "public_notes": "Initial KYC",
                },
            )
            assert k_create.status_code == 200, k_create.text
            kyc_id = k_create.json()["data"]["id"]

            k_upd = client.put(
                f"/api/v1/admin/partners/kyc/{kyc_id}",
                headers=hdr,
                json={
                    "pan_masked": "ABCDE****Z",
                    "verification_status": "verified",
                    "public_notes": "KYC verified in test",
                },
            )
            assert k_upd.status_code == 200, k_upd.text
            assert k_upd.json()["data"]["verification_status"] == "verified"

            k_del = client.delete(f"/api/v1/admin/partners/kyc/{kyc_id}", headers=hdr)
            assert k_del.status_code == 200, k_del.text

            # 5. Loan CRUD
            l_create = client.post(
                "/api/v1/admin/partners/loans",
                headers=hdr,
                json={
                    "application_id": created_app_id,
                    "requested_financing_amount": 35000.0,
                    "annual_income_or_turnover": "10L-25L",
                    "status": "SUBMITTED",
                    "public_comments": "Test loan",
                },
            )
            assert l_create.status_code == 200, l_create.text
            loan_id = l_create.json()["data"]["id"]

            l_upd = client.put(
                f"/api/v1/admin/partners/loans/{loan_id}",
                headers=hdr,
                json={
                    "requested_financing_amount": 40000.0,
                    "status": "UNDER_REVIEW",
                    "public_comments": "Edited loan amount",
                },
            )
            assert l_upd.status_code == 200, l_upd.text
            assert l_upd.json()["data"]["status"] == "UNDER_REVIEW"

            l_del = client.delete(f"/api/v1/admin/partners/loans/{loan_id}", headers=hdr)
            assert l_del.status_code == 200, l_del.text

            # 6. Payment CRUD
            pay_create = client.post(
                "/api/v1/admin/partners/payments",
                headers=hdr,
                json={
                    "application_id": created_app_id,
                    "plan_code": created_plan_code,
                    "payment_method": "upi",
                    "gateway_name": "manual",
                    "base_amount": 25000.0,
                    "tax_amount": 4500.0,
                    "total_amount": 29500.0,
                    "status": "pending",
                },
            )
            assert pay_create.status_code == 200, pay_create.text
            pay_id = pay_create.json()["data"]["id"]

            pay_upd = client.put(
                f"/api/v1/admin/partners/payments/{pay_id}",
                headers=hdr,
                json={
                    "total_amount": 30000.0,
                    "gateway_payment_id": f"UTR_{suffix}",
                    "status": "failed",
                    "failure_reason": "Test void",
                },
            )
            assert pay_upd.status_code == 200, pay_upd.text
            assert pay_upd.json()["data"]["status"] == "failed"

            pay_del = client.delete(f"/api/v1/admin/partners/payments/{pay_id}", headers=hdr)
            assert pay_del.status_code == 200, pay_del.text

            # 7. Audit Log CRUD
            al_create = client.post(
                "/api/v1/admin/partners/audit-logs",
                headers=hdr,
                json={
                    "application_id": created_app_id,
                    "previous_status": "MANUAL_NOTE",
                    "new_status": "CHECKED",
                    "reason": "Manual CRUD audit note",
                    "is_public": True,
                },
            )
            assert al_create.status_code == 200, al_create.text
            al_id = al_create.json()["data"]["id"]

            al_upd = client.put(
                f"/api/v1/admin/partners/audit-logs/{al_id}",
                headers=hdr,
                json={"reason": "Edited audit note", "is_public": False},
            )
            assert al_upd.status_code == 200, al_upd.text
            assert client.delete(f"/api/v1/admin/partners/audit-logs/{al_id}", headers=hdr).status_code == 200

            # 8. Outbox CRUD (provision real test partner via activation, test outbox CRUD, then purge partner + app)
            act_app_email = f"huboutbox_{suffix}@example.com"
            oa_create = client.post(
                "/api/v1/admin/partners/applications",
                headers=hdr,
                json={
                    "registration_type": "individual",
                    "full_name": f"Hub Outbox Partner {suffix}",
                    "email": act_app_email,
                    "phone": "+919876500222",
                    "email_verified": True,
                    "address": "Plot 99, Sector 62",
                    "city": "Noida",
                    "state": "Uttar Pradesh",
                    "country": "India",
                    "pincode": "201301",
                    "funding_type": "self_funded",
                    "plan_code": created_plan_code,
                    "status": "PAYMENT_PENDING",
                },
            )
            assert oa_create.status_code == 200, oa_create.text
            act_app_id = oa_create.json()["data"]["id"]

            op_create = client.post(
                "/api/v1/admin/partners/payments",
                headers=hdr,
                json={
                    "application_id": act_app_id,
                    "plan_code": created_plan_code,
                    "payment_method": "upi",
                    "gateway_name": "manual",
                    "total_amount": 35400.0,
                    "status": "successful",
                },
            )
            assert op_create.status_code == 200, op_create.text

            act_res = client.post(f"/api/v1/admin/partners/activation/{act_app_id}", headers=hdr)
            assert act_res.status_code == 200, act_res.text
            act_partner_id = act_res.json()["data"]["partner_id"]

            ob_create = client.post(
                "/api/v1/admin/partners/provisioning-outbox",
                headers=hdr,
                json={
                    "partner_id": act_partner_id,
                    "application_id": act_app_id,
                    "task_type": "federated_edge_sync",
                    "status": "pending",
                    "last_error": "CRUD outbox test",
                },
            )
            assert ob_create.status_code == 200, ob_create.text
            ob_id = ob_create.json()["data"]["id"]
            assert client.put(
                f"/api/v1/admin/partners/provisioning-outbox/{ob_id}",
                headers=hdr,
                json={"task_type": "federated_edge_sync", "status": "failed", "last_error": "Updated outbox"},
            ).status_code == 200
            assert client.delete(f"/api/v1/admin/partners/provisioning-outbox/{ob_id}", headers=hdr).status_code == 200

            # Purge activated test application + linked partner cleanly
            assert client.delete(
                f"/api/v1/admin/partners/applications/{act_app_id}?purge_linked_partner=true",
                headers=hdr,
            ).status_code == 200

            # 9. Settings CRUD (SP-backed delete)
            assert client.put(
                f"/api/v1/admin/partners/settings/{created_setting_key}",
                headers=hdr,
                json={"enabled": True},
            ).status_code == 200
            assert client.delete(
                f"/api/v1/admin/partners/settings/{created_setting_key}",
                headers=hdr,
            ).status_code == 200

            # 10. Clean Delete Application, Zone, and Plan
            assert client.delete(
                f"/api/v1/admin/partners/applications/{created_app_id}",
                headers=hdr,
            ).status_code == 200
            created_app_id = None

            assert client.delete(
                f"/api/v1/admin/partners/zones/{created_zone_id}",
                headers=hdr,
            ).status_code == 200
            created_zone_id = None

            assert client.delete(
                f"/api/v1/admin/partners/plans/{created_plan_id}",
                headers=hdr,
            ).status_code == 200
            created_plan_id = None
    finally:
        if created_app_id:
            exec_sql_sync("SELECT public.fn_partner_admin_delete_application(%s::uuid, FALSE, NULL, 'cleanup');", (created_app_id,))
        if created_zone_id:
            exec_sql_sync("SELECT public.fn_partner_admin_delete_zone(%s::uuid, TRUE, NULL);", (created_zone_id,))
        if created_plan_id:
            exec_sql_sync("SELECT public.fn_partner_admin_delete_plan(%s::uuid, TRUE, NULL);", (created_plan_id,))
        exec_sql_sync("DELETE FROM public.partner_onboarding_configs WHERE config_key = %s;", (created_setting_key,), fetch=False)

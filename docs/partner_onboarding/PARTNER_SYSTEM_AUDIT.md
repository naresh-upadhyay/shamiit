# PARTNER_SYSTEM_AUDIT.md

## 1. Purpose
Full system audit of the SHAMIIT Master Control Plane (`d:\SHAMIIT\master_shamiit_com`) and companion EduSHAMIIT SaaS stack (`D:\EduSHAMIIT`) prior to implementing the end-to-end **EduSHAMIIT ERP Partner Onboarding, Partner Management & Admin Integration** ecosystem.

## 2. Frontend Architecture Audit (`ui/master_app` & `ui/shamiit_core`)
- **Framework & State**: Flutter Web/Desktop/Mobile (`go_router`, `flutter_riverpod`, `google_fonts`, `fl_chart`, `qr_flutter`, `file_picker`).
- **Entry & Routing**:
  - `ui/master_app/lib/app_router.dart` manages both public routes (`/` .. `/shop`, `/contact`, `/products`, `/edushamiit`, `/school-erp`, `/activate-partner`, `/login`) and authenticated Master Admin shell routes (`/platform/*` inside `PlatformShellScreen`).
  - Public layout uses `ShamiitPublicScaffold` and design tokens in `ui/master_app/lib/screens/public/widgets/shamiit_design_tokens.dart` (`#080D22`, `#101735`, `#853BFF`, `#A855F7`, `#19D5F2`, `#F7F8FC`).
- **Existing Product & Partner Touchpoints**:
  - `ProductsScreen` & `_FocusedProductDetail` in `ui/master_app/lib/screens/public/products_about_screens.dart`: selecting **EduSHAMIIT** (`/school-erp`, `/edushamiit`, `/product/edushamiit-erp`) currently renders a button `"Become EduSHAMIIT Partner"` pointing directly to `/activate-partner`.
  - `PartnerActivationScreen` (`ui/master_app/lib/screens/auth/partner_activation_screen.dart`): 3-step token verification + password setup + domain binding against `/api/auth/activate-partner`.
  - `CompanyLoginScreen` / `PlatformLoginScreen` (`ui/master_app/lib/screens/auth/company_login_screen.dart`, `ui/master_app/lib/platform/screens/platform_login_screen.dart`): unified GoTrue/platform email+password, Email OTP, Google OAuth, and MFA authentication.

## 3. Gaps Identified for Complete Partner Onboarding
1. **No Public Partner Program Landing Page (`/partner-program`)**: Visitors selecting EduSHAMIIT have no dedicated Partner Program showcase (benefits, plans, territory model, onboarding steps, FAQs, CTA).
2. **No Self-Serve Multi-Step Onboarding Wizard**: Missing Step 1 (Individual vs Business conditional KYC/contact form + Email & Mobile OTP), Step 2 (Financial Profile & Self-Funded vs Loan choice), Step 3 (Dedicated Zone selection Domestic/International + DB Plan Picker), Step 4 (Self-Funded Payment vs Loan Submission), Success & Loan-Submitted pages, and public Application Tracker (`/partner/application/track`).
3. **Admin Lifecycle Review Missing**: Master Admin currently has `PlatformInstitutesScreen` (existing partners directory) and `PlatformInstituteRegisterScreen` (manual partner invite creation), plus `PlatformSubscriptionsScreen`, `PlatformDomainsScreen`, and `PlatformApprovalsScreen` — but lacks unified Applications Queue, Masked KYC Review, Finance/Loan Review, Territory/Zone Overlap Manager, Onboarding Payment Reconciliation, and Prerequisite-Gated Partner Activation.

## 4. Integration Decisions
- Reuse `ShamiitDesignTokens`, `MasterApiService`, `ApiService`, `PlatformShellScreen`, `GlobalSearchPalette`, and `PartnerActivationScreen`.
- Wire EduSHAMIIT selection on Products/Home directly into `/partner-program` and `/partner/onboarding/personal-details`.
- Synchronize activated partners cleanly into `master_partners`, `partner_domains`, `partner_subscriptions`, `partner_module_entitlements`, `partner_invitations`, Central Identity, and `EduSHAMIIT Edge`.

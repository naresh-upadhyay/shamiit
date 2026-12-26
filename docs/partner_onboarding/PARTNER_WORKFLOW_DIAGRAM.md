# PARTNER_WORKFLOW_DIAGRAM.md

## 1. End-to-End Business Process & Admin Sync

```mermaid
flowchart TD
    U[Visitor selects EduSHAMIIT Product] --> PP["/partner-program\nPublic Partner Program"]
    PP -->|Start Onboarding| S1["/partner/onboarding/personal-details\nStep 1: Individual OR Business Form"]
    S1 --> OTP["Email & Mobile OTP Verification\n(partner_onboarding_otps)"]
    OTP --> KYC["KYC Details: Masked Aadhaar + PAN / GSTIN\n(partner_kyc_records & partner_documents)"]
    KYC --> S2["/partner/onboarding/financial-details\nStep 2: Financial Details & Funding Choice"]
    S2 --> S3["/partner/onboarding/zone-selection\nStep 3: Dedicated Territory (India/Intl) or Non-Dedicated + DB Plan"]
    S3 --> S4["/partner/onboarding/payment\nStep 4: Funding Branch"]

    S4 -->|Self Funded| PAY["Server-Computed Invoice + Payment Order\n(UPI / Card / NetBanking)"]
    PAY --> VER["Backend Signature & Webhook Verification\n(partner_payments -> partner_invoices)"]
    VER --> ACT["Idempotent Partner Activation\n(master_partners + subscriptions + domains + invite)"]
    ACT --> OK["/partner/onboarding/success\nPartner ID Active & Portal Access"]

    S4 -->|Loan| LOAN["Submit Loan Application\n(partner_loan_applications)"]
    LOAN --> LSUB["/partner/onboarding/loan-submitted\nLOAN-ESH-... Under Review"]
    LSUB --> TRK["/partner/application/track\nLive Public Tracker & Doc Re-upload"]
    LOAN -->|Real-time Sync| ADM["Admin Partner Management Hub\n(/platform/partners/hub)"]
    KYC -->|Real-time Sync| ADM

    ADM --> ADMK["KYC Review: Approve / Reject / Request Doc"]
    ADM --> ADML["Finance Loan Review: Assign / Docs Required / Approve / Reject"]
    ADMK -->|Doc Required / Decision| TRK
    ADML -->|Approved| PREQ["Evaluate Activation Prerequisites"]
    PREQ -->|Eligible| ACT
```

## 2. Backend-Controlled State Machine Transitions

```mermaid
stateDiagram-v2
    [*] --> DRAFT
    DRAFT --> EMAIL_VERIFICATION_PENDING
    EMAIL_VERIFICATION_PENDING --> PHONE_VERIFICATION_PENDING
    PHONE_VERIFICATION_PENDING --> KYC_PENDING
    KYC_PENDING --> KYC_UNDER_REVIEW
    KYC_PENDING --> FINANCIAL_DETAILS_PENDING
    KYC_UNDER_REVIEW --> KYC_REJECTED
    KYC_UNDER_REVIEW --> FINANCIAL_DETAILS_PENDING
    KYC_REJECTED --> KYC_UNDER_REVIEW : Applicant re-submits
    FINANCIAL_DETAILS_PENDING --> ZONE_SELECTION_PENDING
    ZONE_SELECTION_PENDING --> PLAN_SELECTION_PENDING
    PLAN_SELECTION_PENDING --> PAYMENT_PENDING : Self Funded
    PLAN_SELECTION_PENDING --> LOAN_SUBMITTED : Loan
    PAYMENT_PENDING --> PAYMENT_VERIFICATION_PENDING
    PAYMENT_PENDING --> CANCELLED
    PAYMENT_VERIFICATION_PENDING --> PARTNER_ACTIVATION_PENDING
    LOAN_SUBMITTED --> LOAN_UNDER_REVIEW
    LOAN_UNDER_REVIEW --> LOAN_DOCUMENTS_REQUIRED
    LOAN_DOCUMENTS_REQUIRED --> LOAN_UNDER_REVIEW : Applicant uploads docs
    LOAN_UNDER_REVIEW --> LOAN_APPROVED
    LOAN_UNDER_REVIEW --> LOAN_REJECTED
    LOAN_APPROVED --> PARTNER_ACTIVATION_PENDING
    PARTNER_ACTIVATION_PENDING --> ACTIVE : Idempotent Activation
    ACTIVE --> SUSPENDED
    SUSPENDED --> ACTIVE
```

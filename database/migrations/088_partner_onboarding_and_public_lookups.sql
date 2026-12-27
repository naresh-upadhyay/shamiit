-- ============================================================================
-- 088_partner_onboarding_and_public_lookups.sql
-- Seeds canonical, deduplicated, idempotent Lookup Key-Value rows for ALL
-- Partner Onboarding, Partner Management, Website CMS/Studio, and Public
-- Portal dropdowns so ZERO dropdown options are hardcoded in frontend code.
-- ============================================================================
BEGIN;

-- Heal any previously mojibake-encoded rows (e.g. non-UTF8 stdin pipes on Windows)
DELETE FROM public.lookup_values
WHERE value_name LIKE '%â%' OR value_code LIKE '%â%';

DELETE FROM public.platform_lookup_values
WHERE value_name LIKE '%â%' OR value_code LIKE '%â%';

-- 1. Platform / Global System Lookup Keys & Values
DO $$
DECLARE
    r RECORD;
    v_key_id UUID;
BEGIN
    FOR r IN
        SELECT * FROM (VALUES
        -- Step 1: Gender (ensure complete public set alongside existing 080 values)
        ('GENDER', 'Gender', 'Canonical gender options for personal/KYC & profile forms.', 'wc_outlined', 'MALE', 'Male', 10, 'Male'),
        ('GENDER', 'Gender', 'Canonical gender options for personal/KYC & profile forms.', 'wc_outlined', 'FEMALE', 'Female', 20, 'Female'),
        ('GENDER', 'Gender', 'Canonical gender options for personal/KYC & profile forms.', 'wc_outlined', 'NON_BINARY', 'Non-Binary', 30, 'Non-Binary'),
        ('GENDER', 'Gender', 'Canonical gender options for personal/KYC & profile forms.', 'wc_outlined', 'PREFER_NOT_TO_SAY', 'Prefer not to say', 40, 'Prefer not to say'),

        -- Step 1: Partner Legal Business Entity Types
        ('PARTNER_BUSINESS_TYPE', 'Partner Business Entity Type', 'Legal entity classifications for Business partner onboarding.', 'business_outlined', 'Private Limited', 'Private Limited', 10, 'Private Limited Company (Pvt. Ltd.)'),
        ('PARTNER_BUSINESS_TYPE', 'Partner Business Entity Type', 'Legal entity classifications for Business partner onboarding.', 'business_outlined', 'LLP', 'LLP', 20, 'Limited Liability Partnership'),
        ('PARTNER_BUSINESS_TYPE', 'Partner Business Entity Type', 'Legal entity classifications for Business partner onboarding.', 'business_outlined', 'Partnership', 'Partnership', 30, 'Registered Partnership Firm'),
        ('PARTNER_BUSINESS_TYPE', 'Partner Business Entity Type', 'Legal entity classifications for Business partner onboarding.', 'business_outlined', 'Proprietorship', 'Proprietorship', 40, 'Sole Proprietorship Firm'),
        ('PARTNER_BUSINESS_TYPE', 'Partner Business Entity Type', 'Legal entity classifications for Business partner onboarding.', 'business_outlined', 'Trust / Society', 'Trust / Society', 50, 'Educational Trust or Society (Sec 8 / Trust)'),
        ('PARTNER_BUSINESS_TYPE', 'Partner Business Entity Type', 'Legal entity classifications for Business partner onboarding.', 'business_outlined', 'OPC', 'One Person Company (OPC)', 60, 'One Person Company'),

        -- Step 1 & Step 3: Indian States & Union Territories
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Andaman and Nicobar Islands', 'Andaman and Nicobar Islands', 10, 'Union Territory'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Andhra Pradesh', 'Andhra Pradesh', 20, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Arunachal Pradesh', 'Arunachal Pradesh', 30, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Assam', 'Assam', 40, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Bihar', 'Bihar', 50, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Chandigarh', 'Chandigarh', 60, 'Union Territory'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Chhattisgarh', 'Chhattisgarh', 70, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Dadra and Nagar Haveli and Daman and Diu', 'Dadra and Nagar Haveli and Daman and Diu', 80, 'Union Territory'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Delhi NCR', 'Delhi NCR', 90, 'National Capital Territory'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Goa', 'Goa', 100, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Gujarat', 'Gujarat', 110, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Haryana', 'Haryana', 120, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Himachal Pradesh', 'Himachal Pradesh', 130, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Jammu and Kashmir', 'Jammu and Kashmir', 140, 'Union Territory'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Jharkhand', 'Jharkhand', 150, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Karnataka', 'Karnataka', 160, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Kerala', 'Kerala', 170, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Ladakh', 'Ladakh', 180, 'Union Territory'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Lakshadweep', 'Lakshadweep', 190, 'Union Territory'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Madhya Pradesh', 'Madhya Pradesh', 200, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Maharashtra', 'Maharashtra', 210, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Manipur', 'Manipur', 220, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Meghalaya', 'Meghalaya', 230, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Mizoram', 'Mizoram', 240, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Nagaland', 'Nagaland', 250, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Odisha', 'Odisha', 260, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Puducherry', 'Puducherry', 270, 'Union Territory'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Punjab', 'Punjab', 280, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Rajasthan', 'Rajasthan', 290, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Sikkim', 'Sikkim', 300, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Tamil Nadu', 'Tamil Nadu', 310, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Telangana', 'Telangana', 320, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Tripura', 'Tripura', 330, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Uttar Pradesh', 'Uttar Pradesh', 340, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'Uttarakhand', 'Uttarakhand', 350, 'State'),
        ('INDIA_STATE', 'Indian States & Union Territories', 'Searchable state & UT directory for address and zone territory forms.', 'location_on_outlined', 'West Bengal', 'West Bengal', 360, 'State'),

        -- Step 3: Supported Territory Countries
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'India', 'India', 10, 'Domestic territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'United Arab Emirates', 'United Arab Emirates', 20, 'UAE & GCC territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'Singapore', 'Singapore', 30, 'APAC hub territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'Saudi Arabia', 'Saudi Arabia', 40, 'KSA territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'Qatar', 'Qatar', 50, 'Qatar territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'United Kingdom', 'United Kingdom', 60, 'UK territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'United States', 'United States', 70, 'US territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'Canada', 'Canada', 80, 'Canada territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'Australia', 'Australia', 90, 'Australia territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'Malaysia', 'Malaysia', 100, 'Malaysia territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'Nepal', 'Nepal', 110, 'South Asia territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'Sri Lanka', 'Sri Lanka', 120, 'South Asia territory'),
        ('PARTNER_COUNTRY', 'Partner Territory Country', 'Countries available for partner international territory selection.', 'public_outlined', 'Germany', 'Germany', 130, 'EU territory'),

        -- Step 2: Financial Details Ranges & Budgets
        ('PARTNER_SALARY_RANGE', 'Partner Annual Salary Range', 'Annual income bands for individual partner applicants.', 'payments_outlined', 'Below ₹5,00,000 / Year', 'Below ₹5,00,000 / Year', 10, 'Entry income slab'),
        ('PARTNER_SALARY_RANGE', 'Partner Annual Salary Range', 'Annual income bands for individual partner applicants.', 'payments_outlined', '₹5,00,000 - ₹10,00,000 / Year', '₹5,00,000 - ₹10,00,000 / Year', 20, 'Mid income slab'),
        ('PARTNER_SALARY_RANGE', 'Partner Annual Salary Range', 'Annual income bands for individual partner applicants.', 'payments_outlined', '₹10,00,000 - ₹25,00,000 / Year', '₹10,00,000 - ₹25,00,000 / Year', 30, 'Growth income slab'),
        ('PARTNER_SALARY_RANGE', 'Partner Annual Salary Range', 'Annual income bands for individual partner applicants.', 'payments_outlined', 'Above ₹25,00,000 / Year', 'Above ₹25,00,000 / Year', 40, 'Senior income slab'),

        ('PARTNER_TURNOVER_RANGE', 'Partner Annual Turnover Range', 'Annual business turnover bands for corporate/agency applicants.', 'bar_chart_outlined', 'Below ₹10,00,000 / Year', 'Below ₹10,00,000 / Year', 10, 'Startup turnover slab'),
        ('PARTNER_TURNOVER_RANGE', 'Partner Annual Turnover Range', 'Annual business turnover bands for corporate/agency applicants.', 'bar_chart_outlined', '₹10,00,000 - ₹50,00,000 / Year', '₹10,00,000 - ₹50,00,000 / Year', 20, 'SMB turnover slab'),
        ('PARTNER_TURNOVER_RANGE', 'Partner Annual Turnover Range', 'Annual business turnover bands for corporate/agency applicants.', 'bar_chart_outlined', '₹50,00,000 - ₹2 Cr / Year', '₹50,00,000 - ₹2 Cr / Year', 30, 'Regional business slab'),
        ('PARTNER_TURNOVER_RANGE', 'Partner Annual Turnover Range', 'Annual business turnover bands for corporate/agency applicants.', 'bar_chart_outlined', 'Above ₹2 Cr / Year', 'Above ₹2 Cr / Year', 40, 'Enterprise turnover slab'),

        ('PARTNER_INVESTMENT_BUDGET', 'Partner Investment Budget', 'Planned partner investment budget options.', 'account_balance_wallet_outlined', 'under_1l', 'Under ₹1,00,000', 10, 'Starter entry budget'),
        ('PARTNER_INVESTMENT_BUDGET', 'Partner Investment Budget', 'Planned partner investment budget options.', 'account_balance_wallet_outlined', '1l_2_5l', '₹1,00,000 - ₹2,50,000', 20, 'Recommended starter/premium budget'),
        ('PARTNER_INVESTMENT_BUDGET', 'Partner Investment Budget', 'Planned partner investment budget options.', 'account_balance_wallet_outlined', '2_5l_5l', '₹2,50,000 - ₹5,00,000', 30, 'Dedicated territory budget'),
        ('PARTNER_INVESTMENT_BUDGET', 'Partner Investment Budget', 'Planned partner investment budget options.', 'account_balance_wallet_outlined', 'above_5l', 'Above ₹5,00,000', 40, 'Multi-territory advance budget'),

        ('PARTNER_BUSINESS_CATEGORY', 'Partner Business Category', 'Industry category for partner business applicants.', 'category_outlined', 'EdTech / IT Reseller', 'EdTech / IT Reseller', 10, 'Technology & ERP channel reseller'),
        ('PARTNER_BUSINESS_CATEGORY', 'Partner Business Category', 'Industry category for partner business applicants.', 'category_outlined', 'Education Trust / Society', 'Education Trust / Society', 20, 'Multi-campus educational group'),
        ('PARTNER_BUSINESS_CATEGORY', 'Partner Business Category', 'Industry category for partner business applicants.', 'category_outlined', 'Consulting & Training Agency', 'Consulting & Training Agency', 30, 'Academic or business consultancy'),
        ('PARTNER_BUSINESS_CATEGORY', 'Partner Business Category', 'Industry category for partner business applicants.', 'category_outlined', 'Regional Channel Distributor', 'Regional Channel Distributor', 40, 'Regional B2B distribution firm'),

        ('PARTNER_EXPERIENCE', 'Partner Business Experience', 'Years of relevant business/education sector experience.', 'work_history_outlined', '0 - 2 Years', '0 - 2 Years', 10, 'Emerging entrepreneur'),
        ('PARTNER_EXPERIENCE', 'Partner Business Experience', 'Years of relevant business/education sector experience.', 'work_history_outlined', '2 - 5 Years', '2 - 5 Years', 20, 'Established operator'),
        ('PARTNER_EXPERIENCE', 'Partner Business Experience', 'Years of relevant business/education sector experience.', 'work_history_outlined', '5 - 10 Years', '5 - 10 Years', 30, 'Experienced partner'),
        ('PARTNER_EXPERIENCE', 'Partner Business Experience', 'Years of relevant business/education sector experience.', 'work_history_outlined', '10+ Years', '10+ Years', 40, 'Veteran institution/channel network'),

        -- Step 3: Zone Coverage Radius
        ('PARTNER_COVERAGE_RADIUS', 'Partner Zone Coverage Radius', 'Selectable territorial radius in kilometers for dedicated zones.', 'gps_fixed_outlined', '10', '10 km', 10, 'Hyper-local pin radius'),
        ('PARTNER_COVERAGE_RADIUS', 'Partner Zone Coverage Radius', 'Selectable territorial radius in kilometers for dedicated zones.', 'gps_fixed_outlined', '25', '25 km', 20, 'City sector radius'),
        ('PARTNER_COVERAGE_RADIUS', 'Partner Zone Coverage Radius', 'Selectable territorial radius in kilometers for dedicated zones.', 'gps_fixed_outlined', '50', '50 km', 30, 'Standard metro/district radius'),
        ('PARTNER_COVERAGE_RADIUS', 'Partner Zone Coverage Radius', 'Selectable territorial radius in kilometers for dedicated zones.', 'gps_fixed_outlined', '100', '100 km', 40, 'Extended regional radius'),
        ('PARTNER_COVERAGE_RADIUS', 'Partner Zone Coverage Radius', 'Selectable territorial radius in kilometers for dedicated zones.', 'gps_fixed_outlined', '150', '150 km', 50, 'Multi-district cluster radius'),
        ('PARTNER_COVERAGE_RADIUS', 'Partner Zone Coverage Radius', 'Selectable territorial radius in kilometers for dedicated zones.', 'gps_fixed_outlined', '250', '250 km', 60, 'State-corridor radius'),

        -- Admin Partner Management Hub & Zone Modal Lookups
        ('PARTNER_REG_TYPE', 'Partner Registration Type', 'Individual or business entity registration classification.', 'badge_outlined', 'individual', 'Individual', 10, 'Individual / self-employed partner'),
        ('PARTNER_REG_TYPE', 'Partner Registration Type', 'Individual or business entity registration classification.', 'badge_outlined', 'business', 'Business', 20, 'Registered company / organization'),

        ('PARTNER_FUNDING_TYPE', 'Partner Funding Option', 'Commercial funding paths for partner onboarding.', 'account_balance_outlined', 'self_funded', 'Self Funded', 10, 'Direct payment checkout'),
        ('PARTNER_FUNDING_TYPE', 'Partner Funding Option', 'Commercial funding paths for partner onboarding.', 'account_balance_outlined', 'loan', 'Partner Loan', 20, 'Loan financing application'),

        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'DRAFT', 'Incomplete / Draft', 10, 'Draft initialized'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'EMAIL_VERIFICATION_PENDING', 'Email Verification Pending', 20, 'Email OTP pending'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'PHONE_VERIFICATION_PENDING', 'Mobile Verification Pending', 30, 'Mobile OTP pending'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'KYC_PENDING', 'KYC Pending', 40, 'KYC verification pending'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'FINANCIAL_DETAILS_PENDING', 'Financial Step Pending', 50, 'Step 2 pending'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'ZONE_SELECTION_PENDING', 'Zone Step Pending', 60, 'Step 3 pending'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'PLAN_SELECTION_PENDING', 'Plan Selection Pending', 70, 'Plan selection pending'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'PAYMENT_PENDING', 'Payment Pending', 80, 'Awaiting checkout'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'PAYMENT_VERIFICATION_PENDING', 'Payment Verifying', 90, 'Payment reconciliation in progress'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'LOAN_SUBMITTED', 'Loan Submitted', 100, 'Loan application submitted'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'LOAN_UNDER_REVIEW', 'Loan Under Review', 110, 'Finance reviewing loan'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'LOAN_DOCUMENTS_REQUIRED', 'Loan Docs Required', 120, 'Waiting for applicant documents'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'LOAN_APPROVED', 'Loan Approved', 130, 'Loan approved'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'PARTNER_ACTIVATION_PENDING', 'Ready to Activate', 140, 'Eligible for final activation'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'ACTIVE', 'Active', 150, 'Active partner account'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'KYC_REJECTED', 'KYC Rejected', 160, 'KYC rejected'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'LOAN_REJECTED', 'Loan Rejected', 170, 'Loan declined'),
        ('PARTNER_APPLICATION_STATUS', 'Partner Application Status', 'Lifecycle states of a partner onboarding application.', 'verified_outlined', 'CANCELLED', 'Cancelled', 180, 'Cancelled'),

        ('PARTNER_ZONE_TYPE', 'Partner Zone Type', 'Domestic vs international zone classification.', 'map_outlined', 'domestic', 'India (Domestic)', 10, 'India territory'),
        ('PARTNER_ZONE_TYPE', 'Partner Zone Type', 'Domestic vs international zone classification.', 'map_outlined', 'international', 'International', 20, 'Global territory'),

        ('PARTNER_ZONE_AVAILABILITY', 'Partner Zone Availability', 'Allocation status of a partner sales territory.', 'pin_drop_outlined', 'available', 'Available', 10, 'Open for assignment'),
        ('PARTNER_ZONE_AVAILABILITY', 'Partner Zone Availability', 'Allocation status of a partner sales territory.', 'pin_drop_outlined', 'assigned', 'Assigned', 20, 'Allocated to a partner'),
        ('PARTNER_ZONE_AVAILABILITY', 'Partner Zone Availability', 'Allocation status of a partner sales territory.', 'pin_drop_outlined', 'reserved', 'Reserved', 30, 'Temporarily reserved'),
        ('PARTNER_ZONE_AVAILABILITY', 'Partner Zone Availability', 'Allocation status of a partner sales territory.', 'pin_drop_outlined', 'disabled', 'Disabled', 40, 'Inactive zone'),

        -- Website Studio & Blog Sort Lookups
        ('CATALOG_GROUP', 'Website Product Catalog Group', 'Display group for software catalog listings.', 'storefront_outlined', 'store', 'Store (Purchasable License)', 10, 'Direct checkout storefront'),
        ('CATALOG_GROUP', 'Website Product Catalog Group', 'Display group for software catalog listings.', 'storefront_outlined', 'dedicated_platform', 'Dedicated Platform / External Site', 20, 'Dedicated SaaS product portal'),
        ('CATALOG_GROUP', 'Website Product Catalog Group', 'Display group for software catalog listings.', 'storefront_outlined', 'pipeline', 'Innovation Pipeline / R&D', 30, 'Upcoming R&D product'),

        ('COMMENT_SORT_ORDER', 'Blog Comment Sort Order', 'Sort options for blog comment moderation.', 'sort_outlined', 'created_at:DESC', 'Newest First', 10, 'Most recent comments first'),
        ('COMMENT_SORT_ORDER', 'Blog Comment Sort Order', 'Sort options for blog comment moderation.', 'sort_outlined', 'created_at:ASC', 'Oldest First', 20, 'Chronological ascending'),
        ('COMMENT_SORT_ORDER', 'Blog Comment Sort Order', 'Sort options for blog comment moderation.', 'sort_outlined', 'likes_count:DESC', 'Most Helpful', 30, 'Sorted by upvotes'),

        -- Website CMS Social Icons & Enterprise Finance Suite Lookups
        ('SOCIAL_ICON', 'Website Social Icon', 'Supported platform social link icons.', 'share_outlined', 'linkedin', 'linkedin', 10, 'LinkedIn'),
        ('SOCIAL_ICON', 'Website Social Icon', 'Supported platform social link icons.', 'share_outlined', 'youtube', 'youtube', 20, 'YouTube'),
        ('SOCIAL_ICON', 'Website Social Icon', 'Supported platform social link icons.', 'share_outlined', 'facebook', 'facebook', 30, 'Facebook'),
        ('SOCIAL_ICON', 'Website Social Icon', 'Supported platform social link icons.', 'share_outlined', 'whatsapp', 'whatsapp', 40, 'WhatsApp'),
        ('SOCIAL_ICON', 'Website Social Icon', 'Supported platform social link icons.', 'share_outlined', 'x', 'x', 50, 'X (Twitter)'),
        ('SOCIAL_ICON', 'Website Social Icon', 'Supported platform social link icons.', 'share_outlined', 'instagram', 'instagram', 60, 'Instagram'),
        ('SOCIAL_ICON', 'Website Social Icon', 'Supported platform social link icons.', 'share_outlined', 'github', 'github', 70, 'GitHub'),
        ('SOCIAL_ICON', 'Website Social Icon', 'Supported platform social link icons.', 'share_outlined', 'globe', 'globe', 80, 'Website / Globe'),

        ('FINANCE_EXPENSE_CATEGORY', 'Finance Expense Category', 'Expense categories for manual vouchers and ledger entries.', 'receipt_long_outlined', 'VENDOR_SERVICES', 'Vendor & Services', 10, 'External vendors and contractors'),
        ('FINANCE_EXPENSE_CATEGORY', 'Finance Expense Category', 'Expense categories for manual vouchers and ledger entries.', 'receipt_long_outlined', 'INFRA_CAPEX', 'Infrastructure CapEx', 20, 'Capital expenditure on infrastructure'),
        ('FINANCE_EXPENSE_CATEGORY', 'Finance Expense Category', 'Expense categories for manual vouchers and ledger entries.', 'receipt_long_outlined', 'IT_SOFTWARE', 'IT & Software', 30, 'Software subscriptions and licenses'),
        ('FINANCE_EXPENSE_CATEGORY', 'Finance Expense Category', 'Expense categories for manual vouchers and ledger entries.', 'receipt_long_outlined', 'UTILITIES', 'Electricity & Utilities', 40, 'Power, internet, and utilities'),
        ('FINANCE_EXPENSE_CATEGORY', 'Finance Expense Category', 'Expense categories for manual vouchers and ledger entries.', 'receipt_long_outlined', 'LAB_SUPPLIES', 'Lab & Library Supplies', 50, 'Equipment and library procurement'),
        ('FINANCE_EXPENSE_CATEGORY', 'Finance Expense Category', 'Expense categories for manual vouchers and ledger entries.', 'receipt_long_outlined', 'MARKETING', 'Marketing & Admissions', 60, 'Outreach and campaigns'),
        ('FINANCE_EXPENSE_CATEGORY', 'Finance Expense Category', 'Expense categories for manual vouchers and ledger entries.', 'receipt_long_outlined', 'SPORTS', 'Sports & Activities', 70, 'Sports and events'),
        ('FINANCE_EXPENSE_CATEGORY', 'Finance Expense Category', 'Expense categories for manual vouchers and ledger entries.', 'receipt_long_outlined', 'OTHER', 'Other', 80, 'Miscellaneous expenses'),

        ('FINANCE_INCOME_CATEGORY', 'Finance Income Category', 'Income categories for non-tuition manual vouchers.', 'trending_up_outlined', 'PARTNER_LICENSING', 'Partner Licensing', 10, 'Partner plan licensing fees'),
        ('FINANCE_INCOME_CATEGORY', 'Finance Income Category', 'Income categories for non-tuition manual vouchers.', 'trending_up_outlined', 'CONSULTING', 'Enterprise Consulting', 20, 'Custom enterprise services'),
        ('FINANCE_INCOME_CATEGORY', 'Finance Income Category', 'Income categories for non-tuition manual vouchers.', 'trending_up_outlined', 'WORKSPACE_RENTAL', 'Workspace Rental', 30, 'Facility and workspace rental'),
        ('FINANCE_INCOME_CATEGORY', 'Finance Income Category', 'Income categories for non-tuition manual vouchers.', 'trending_up_outlined', 'SUBSCRIPTIONS', 'Platform Subscriptions', 40, 'SaaS recurring subscriptions'),
        ('FINANCE_INCOME_CATEGORY', 'Finance Income Category', 'Income categories for non-tuition manual vouchers.', 'trending_up_outlined', 'OTHER', 'Other', 50, 'Miscellaneous income'),

        ('FINANCE_DEPARTMENT', 'Finance Voucher Department', 'Organizational departments for finance vouchers.', 'business_outlined', 'GEN_ADMIN', 'General Administration', 10, 'General admin'),
        ('FINANCE_DEPARTMENT', 'Finance Voucher Department', 'Organizational departments for finance vouchers.', 'business_outlined', 'ENG_PRODUCT', 'Engineering & Product', 20, 'Engineering & product team'),
        ('FINANCE_DEPARTMENT', 'Finance Voucher Department', 'Organizational departments for finance vouchers.', 'business_outlined', 'PARTNER_SUCCESS', 'Partner Success', 30, 'Partner success team'),
        ('FINANCE_DEPARTMENT', 'Finance Voucher Department', 'Organizational departments for finance vouchers.', 'business_outlined', 'SALES_MARKETING', 'Sales & Marketing', 40, 'Sales & marketing team'),
        ('FINANCE_DEPARTMENT', 'Finance Voucher Department', 'Organizational departments for finance vouchers.', 'business_outlined', 'IT_CLOUD', 'IT & Cloud Infra', 50, 'Cloud infrastructure operations'),
        ('FINANCE_DEPARTMENT', 'Finance Voucher Department', 'Organizational departments for finance vouchers.', 'business_outlined', 'FACILITIES', 'Offices & Maintenance', 60, 'Office upkeep and maintenance'),
        ('FINANCE_DEPARTMENT', 'Finance Voucher Department', 'Organizational departments for finance vouchers.', 'business_outlined', 'HR', 'Human Resources', 70, 'Human resources department'),
        ('FINANCE_DEPARTMENT', 'Finance Voucher Department', 'Organizational departments for finance vouchers.', 'business_outlined', 'LEGAL_FINANCE', 'Legal & Finance', 80, 'Legal, compliance & finance')
        ) AS t(key_code, key_name, key_desc, icon, value_code, value_name, sort_order, val_desc)
    LOOP
        SELECT k.id INTO v_key_id
        FROM public.platform_lookup_keys k
        WHERE UPPER(k.key_code) = UPPER(r.key_code) AND k.deleted_at IS NULL
        LIMIT 1;

        IF v_key_id IS NULL THEN
            INSERT INTO public.platform_lookup_keys (key_code, key_name, description, icon, is_system, key_type, status)
            VALUES (r.key_code, r.key_name, r.key_desc, r.icon, TRUE, 'SYSTEM', 'ACTIVE')
            RETURNING id INTO v_key_id;
        END IF;

        INSERT INTO public.platform_lookup_values (lookup_key_id, value_code, value_name, description, sort_order, status)
        SELECT v_key_id, r.value_code, r.value_name, r.val_desc, r.sort_order, 'ACTIVE'
        WHERE NOT EXISTS (
            SELECT 1 FROM public.platform_lookup_values lv
            WHERE lv.lookup_key_id = v_key_id
              AND lv.status = 'ACTIVE'
              AND lv.deleted_at IS NULL
              AND (UPPER(lv.value_code) = UPPER(r.value_code)
                   OR UPPER(TRIM(lv.value_name)) = UPPER(TRIM(r.value_name)))
        )
        ON CONFLICT DO NOTHING;
    END LOOP;
END $$;

-- 2. Tenant / Institute Seeder Helper + Backfill
CREATE OR REPLACE FUNCTION public.fn_seed_partner_and_public_lookups_for_institute(p_institute_id UUID)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    r RECORD;
    v_key_id UUID;
BEGIN
    IF p_institute_id IS NULL THEN
        RETURN;
    END IF;

    FOR r IN
        SELECT pk.key_code, pk.key_name, COALESCE(pk.description, '') AS key_desc,
               COALESCE(pk.icon, 'folder_outlined') AS icon,
               pv.value_code, pv.value_name, COALESCE(pv.description, '') AS val_desc,
               COALESCE(pv.sort_order, 10) AS sort_order
        FROM public.platform_lookup_keys pk
        JOIN public.platform_lookup_values pv ON pv.lookup_key_id = pk.id
        WHERE pk.deleted_at IS NULL
          AND pv.deleted_at IS NULL
          AND UPPER(COALESCE(pk.status, 'ACTIVE')) = 'ACTIVE'
          AND UPPER(COALESCE(pv.status, 'ACTIVE')) = 'ACTIVE'
          AND UPPER(pk.key_code) IN (
              'GENDER',
              'PARTNER_BUSINESS_TYPE',
              'INDIA_STATE',
              'PARTNER_COUNTRY',
              'PARTNER_SALARY_RANGE',
              'PARTNER_TURNOVER_RANGE',
              'PARTNER_INVESTMENT_BUDGET',
              'PARTNER_BUSINESS_CATEGORY',
              'PARTNER_EXPERIENCE',
              'PARTNER_COVERAGE_RADIUS',
              'PARTNER_REG_TYPE',
              'PARTNER_FUNDING_TYPE',
              'PARTNER_APPLICATION_STATUS',
              'PARTNER_ZONE_TYPE',
              'PARTNER_ZONE_AVAILABILITY',
              'CATALOG_GROUP',
              'COMMENT_SORT_ORDER',
              'SOCIAL_ICON',
              'FINANCE_EXPENSE_CATEGORY',
              'FINANCE_INCOME_CATEGORY',
              'FINANCE_DEPARTMENT'
          )
    LOOP
        SELECT k.id INTO v_key_id
        FROM public.lookup_keys k
        WHERE k.institute_id = p_institute_id
          AND UPPER(k.key_code) = UPPER(r.key_code)
          AND k.deleted_at IS NULL
        LIMIT 1;

        IF v_key_id IS NULL THEN
            INSERT INTO public.lookup_keys (institute_id, key_code, key_name, description, key_type, icon, status)
            VALUES (p_institute_id, r.key_code, r.key_name, r.key_desc, 'SYSTEM', r.icon, 'ACTIVE')
            RETURNING id INTO v_key_id;
        END IF;

        INSERT INTO public.lookup_values (lookup_key_id, institute_id, value_code, value_name, description, sort_order, status)
        SELECT v_key_id, p_institute_id, r.value_code, r.value_name, r.val_desc, r.sort_order, 'ACTIVE'
        WHERE NOT EXISTS (
            SELECT 1 FROM public.lookup_values lv
            WHERE lv.lookup_key_id = v_key_id
              AND lv.status = 'ACTIVE'
              AND lv.deleted_at IS NULL
              AND (UPPER(lv.value_code) = UPPER(r.value_code)
                   OR UPPER(TRIM(lv.value_name)) = UPPER(TRIM(r.value_name)))
        )
        ON CONFLICT DO NOTHING;
    END LOOP;
END $$;

DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN SELECT id FROM public.institutes WHERE deleted_at IS NULL LOOP
        PERFORM public.fn_seed_partner_and_public_lookups_for_institute(r.id);
    END LOOP;
END $$;

UPDATE public.website_settings
SET value_json = jsonb_set(
    value_json,
    '{legal_links}',
    COALESCE((
        SELECT jsonb_agg(
            CASE
                WHEN LOWER(COALESCE(elem->>'label', '')) = 'partner login'
                     AND COALESCE(elem->>'route', '') = '/login'
                THEN jsonb_set(elem, '{route}', '"/partner/login"'::jsonb)
                ELSE elem
            END
        )
        FROM jsonb_array_elements(value_json->'legal_links') AS elem
    ), value_json->'legal_links')
)
WHERE setting_key = 'footer'
  AND value_json ? 'legal_links'
  AND value_json::text LIKE '%"Partner Login"%';

CREATE OR REPLACE FUNCTION public.fn_trg_auto_seed_institute_system_lookups()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM public.fn_seed_system_lookup_keys_for_institute(NEW.id);
    PERFORM public.fn_seed_additional_system_lookups_for_institute(NEW.id);
    PERFORM public.fn_seed_partner_and_public_lookups_for_institute(NEW.id);
    RETURN NEW;
EXCEPTION WHEN OTHERS THEN
    RETURN NEW;
END $$;

COMMIT;

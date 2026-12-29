import 'package:flutter/material.dart';

/// Top-level highlight item shown in the dark cosmic strip beneath the 3D hero.
class EduFeatureHighlight {
  final IconData icon;
  final String line1;
  final String line2;

  const EduFeatureHighlight(this.icon, this.line1, this.line2);
}

/// Overview card on the `/edushamiit-features` ("All Features") showcase grid.
class EduFeatureOverviewTile {
  final IconData icon;
  final String title;
  final String description;
  final String targetSlug;

  const EduFeatureOverviewTile({
    required this.icon,
    required this.title,
    required this.description,
    required this.targetSlug,
  });
}

/// Sub-feature card inside a module's "Key Features" 4x2 showcase grid.
class EduFeatureSubItem {
  final IconData icon;
  final String title;
  final String description;

  const EduFeatureSubItem({
    required this.icon,
    required this.title,
    required this.description,
  });
}

/// Chip in the bottom strip ("Related Modules", "Sample Reports & Dashboards", or "Popular Integrations").
class EduFeatureBottomChip {
  final IconData icon;
  final String label;
  final String? targetSlug;
  final String? previewSummary;

  const EduFeatureBottomChip({
    required this.icon,
    required this.label,
    this.targetSlug,
    this.previewSummary,
  });
}

/// Complete specification for one EduSHAMIIT ERP Feature section (`/edushamiit-features` or `/edushamiit-features/<slug>`).
class EduFeatureModule {
  final String slug;
  final String navLabel;
  final IconData navIcon;
  final String heroTitleWhite;
  final String heroTitleGradient;
  final String heroSubtitle;
  final String heroAssetPath;
  final List<EduFeatureHighlight> highlights;
  final String overviewQuestion;
  final String overviewSummary;
  final List<EduFeatureSubItem> keyFeatures;
  final List<String> benefits;
  final String bottomStripLabel;
  final List<EduFeatureBottomChip> bottomChips;
  final String bottomCtaLabel;
  final String bottomCtaMode; // 'demo' | 'reports' | 'integrations'

  const EduFeatureModule({
    required this.slug,
    required this.navLabel,
    required this.navIcon,
    required this.heroTitleWhite,
    required this.heroTitleGradient,
    required this.heroSubtitle,
    required this.heroAssetPath,
    required this.highlights,
    required this.overviewQuestion,
    required this.overviewSummary,
    required this.keyFeatures,
    required this.benefits,
    required this.bottomStripLabel,
    required this.bottomChips,
    required this.bottomCtaLabel,
    this.bottomCtaMode = 'demo',
  });

  String get routePath =>
      slug == 'all' ? '/edushamiit-features' : '/edushamiit-features/$slug';
}

/// Static catalog backing the EduSHAMIIT ERP 3D Feature Showcase and its 7 dedicated module detail dashboards.
class EduFeatureCatalog {
  EduFeatureCatalog._();

  static const String showcaseHeroAsset = 'assets/images/feature_showcase_3d.jpg';

  static const List<EduFeatureHighlight> allFeaturesHighlights = [
    EduFeatureHighlight(Icons.account_balance_rounded, 'All-in-One ERP', 'for Schools & Colleges'),
    EduFeatureHighlight(Icons.layers_rounded, '25+', 'Integrated Modules'),
    EduFeatureHighlight(Icons.cloud_done_outlined, 'Cloud & Secure', 'Anytime, Anywhere'),
    EduFeatureHighlight(Icons.groups_rounded, 'Role-Based Access', 'for All Stakeholders'),
    EduFeatureHighlight(Icons.trending_up_rounded, 'Scalable', 'for Single or Multi-Campus'),
  ];

  static const List<EduFeatureOverviewTile> allFeaturesCards = [
    EduFeatureOverviewTile(
      icon: Icons.school_outlined,
      title: 'Academic Management',
      description: 'Manage classes, sections, subjects, timetables, lesson plans and more.',
      targetSlug: 'academic-management',
    ),
    EduFeatureOverviewTile(
      icon: Icons.groups_outlined,
      title: 'Student Management',
      description: 'Complete student lifecycle from admission to graduation.',
      targetSlug: 'student-parent-management',
    ),
    EduFeatureOverviewTile(
      icon: Icons.description_outlined,
      title: 'Admissions & Enquiries',
      description: 'Online admissions, enquiry tracking and applicant management.',
      targetSlug: 'student-parent-management',
    ),
    EduFeatureOverviewTile(
      icon: Icons.payments_outlined,
      title: 'Fees & Finance',
      description: 'Fee collection, invoicing, discounts, accounts and financial reports.',
      targetSlug: 'finance-accounts',
    ),
    EduFeatureOverviewTile(
      icon: Icons.assignment_turned_in_outlined,
      title: 'Examination & Evaluation',
      description: 'Create exams, manage mark sheets, results and performance analytics.',
      targetSlug: 'academic-management',
    ),
    EduFeatureOverviewTile(
      icon: Icons.event_available_outlined,
      title: 'Attendance Management',
      description: 'Real-time attendance for students, staff and classes with reports.',
      targetSlug: 'student-parent-management',
    ),
    EduFeatureOverviewTile(
      icon: Icons.mark_chat_unread_outlined,
      title: 'Communication Hub',
      description: 'Notices, circulars, SMS, email and parent engagement in one place.',
      targetSlug: 'communication-engagement',
    ),
    EduFeatureOverviewTile(
      icon: Icons.bar_chart_rounded,
      title: 'Reports & Analytics',
      description: 'Real-time, insightful reports for academics, finance and operations.',
      targetSlug: 'reports-analytics',
    ),
  ];

  static const List<String> all25PlatformModules = [
    'Academic & Curriculum Planning',
    'Automated Timetable Engine',
    'Online & Offline Admissions CRM',
    'Student Information System (SIS)',
    'Biometric & RFID Attendance',
    'Examination & Gradebook',
    'Report Card & Transcript Generator',
    'Parent & Student Mobile Portals',
    'Fee Structures & Auto-Invoicing',
    'Razorpay / Zoho / UPI Reconciliation',
    'Expense, Ledger & Budget Control',
    'Scholarships & Fee Concession Rules',
    'HR, Staff Payroll & Leave Approvals',
    'Role & Granular RBAC Permissions',
    'LMS & Live Online Classrooms',
    'Homework, Assignments & Submissions',
    'Library Catalogue & Barcode Tracking',
    'Transport Fleet & GPS Stop Alerts',
    'Hostel, Mess & Dormitory Allocation',
    'Inventory, Assets & Procurement',
    'Multi-Channel SMS, Email & WhatsApp',
    'Custom Report Builder & PDF/Excel Export',
    'Multi-Campus Centralized Governance',
    'Open REST API & Webhooks',
    'SSO (OAuth2 / SAML) & Audit Compliance',
  ];

  static const List<EduFeatureModule> modules = [
    EduFeatureModule(
      slug: 'academic-management',
      navLabel: 'Academic Management',
      navIcon: Icons.school_outlined,
      heroTitleWhite: 'Academic ',
      heroTitleGradient: 'Management',
      heroSubtitle:
          'Streamline and digitize all academic operations — from class and section management to subject planning, timetables, lesson plans and curriculum tracking.',
      heroAssetPath: 'assets/images/feature_academic_3d.jpg',
      highlights: [
        EduFeatureHighlight(Icons.school_outlined, 'Class & Section', 'Management'),
        EduFeatureHighlight(Icons.calendar_month_outlined, 'Timetable & Scheduling', '(Automated)'),
        EduFeatureHighlight(Icons.menu_book_outlined, 'Curriculum & Lesson', 'Planning'),
        EduFeatureHighlight(Icons.insert_chart_outlined_rounded, 'Academic Tracking', '& Reporting'),
        EduFeatureHighlight(Icons.account_balance_outlined, 'Multi-Campus', 'Support'),
      ],
      overviewQuestion: 'What is Academic Management?',
      overviewSummary:
          'A comprehensive module to plan, organize and manage all academic activities, ensuring a structured, consistent and outcome-focused learning environment for your institution.',
      keyFeatures: [
        EduFeatureSubItem(
          icon: Icons.groups_outlined,
          title: 'Classes & Sections',
          description: 'Create and manage classes, sections and class structures.',
        ),
        EduFeatureSubItem(
          icon: Icons.menu_book_outlined,
          title: 'Subjects & Curriculum',
          description: 'Define subjects, curriculum, syllabus and academic terms.',
        ),
        EduFeatureSubItem(
          icon: Icons.event_note_outlined,
          title: 'Timetable Management',
          description: 'Create automated, conflict-free class timetables.',
        ),
        EduFeatureSubItem(
          icon: Icons.fact_check_outlined,
          title: 'Lesson Plans',
          description: 'Plan, share and track daily lesson plans.',
        ),
        EduFeatureSubItem(
          icon: Icons.calendar_today_outlined,
          title: 'Academic Calendar',
          description: 'Manage terms, holidays, exams and key academic events.',
        ),
        EduFeatureSubItem(
          icon: Icons.layers_outlined,
          title: 'Assignments & Activities',
          description: 'Create, assign and track classwork and homework.',
        ),
        EduFeatureSubItem(
          icon: Icons.analytics_outlined,
          title: 'Academic Tracking',
          description: 'Monitor academic progress, standards and outcomes.',
        ),
        EduFeatureSubItem(
          icon: Icons.co_present_outlined,
          title: 'Teacher Workload',
          description: 'Allocate subjects, classes, and teaching responsibilities.',
        ),
      ],
      benefits: [
        'Organized and consistent academic operations',
        'Better curriculum and lesson planning',
        'Automated and conflict-free timetables',
        'Improved teaching productivity',
        'Real-time academic progress tracking',
        'Higher academic outcomes and transparency',
      ],
      bottomStripLabel: 'Related Modules',
      bottomChips: [
        EduFeatureBottomChip(
          icon: Icons.groups_outlined,
          label: 'Student Management',
          targetSlug: 'student-parent-management',
        ),
        EduFeatureBottomChip(
          icon: Icons.assignment_turned_in_outlined,
          label: 'Examination & Evaluation',
          targetSlug: 'academic-management',
        ),
        EduFeatureBottomChip(
          icon: Icons.bar_chart_rounded,
          label: 'Reports & Analytics',
          targetSlug: 'reports-analytics',
        ),
      ],
      bottomCtaLabel: 'Request a Demo',
      bottomCtaMode: 'demo',
    ),
    EduFeatureModule(
      slug: 'student-parent-management',
      navLabel: 'Student & Parent Management',
      navIcon: Icons.groups_outlined,
      heroTitleWhite: 'Student & Parent ',
      heroTitleGradient: 'Management',
      heroSubtitle:
          'A unified platform to manage the complete student lifecycle and strengthen parent engagement through real-time information, communication and services.',
      heroAssetPath: 'assets/images/feature_student_parent_3d.jpg',
      highlights: [
        EduFeatureHighlight(Icons.person_outline_rounded, 'Complete Student', 'Lifecycle'),
        EduFeatureHighlight(Icons.family_restroom_rounded, 'Parent Engagement', 'in Real-Time'),
        EduFeatureHighlight(Icons.smartphone_rounded, 'Multi-Channel', 'Communication'),
        EduFeatureHighlight(Icons.bar_chart_rounded, 'Student Progress', '& Performance'),
        EduFeatureHighlight(Icons.verified_user_outlined, 'Safe, Secure &', 'Role-Based Access'),
      ],
      overviewQuestion: 'What is Student & Parent Management?',
      overviewSummary:
          'A comprehensive module to manage student information, academic records, attendance, behavior, and parent engagement — all in one place.',
      keyFeatures: [
        EduFeatureSubItem(
          icon: Icons.person_add_alt_1_outlined,
          title: 'Student Enrollment',
          description: 'Online and offline admission, profile creation and document management.',
        ),
        EduFeatureSubItem(
          icon: Icons.badge_outlined,
          title: 'Student Information (SIS)',
          description: 'Maintain complete student profiles, records and history.',
        ),
        EduFeatureSubItem(
          icon: Icons.escalator_warning_rounded,
          title: 'Parent Portal',
          description: 'A dedicated portal for parents to view progress, attendance, fees and updates.',
        ),
        EduFeatureSubItem(
          icon: Icons.phone_android_rounded,
          title: 'Parent Mobile App',
          description: 'Real-time access for academic, attendance, circulars, homework and notifications.',
        ),
        EduFeatureSubItem(
          icon: Icons.event_available_outlined,
          title: 'Attendance Tracking',
          description: 'Daily attendance with instant alerts to parents.',
        ),
        EduFeatureSubItem(
          icon: Icons.insights_rounded,
          title: 'Academic Progress',
          description: 'Track performance, grades, reports and overall growth.',
        ),
        EduFeatureSubItem(
          icon: Icons.favorite_border_rounded,
          title: 'Behavior & Wellbeing',
          description: 'Record behavior, remarks, rewards and interventions.',
        ),
        EduFeatureSubItem(
          icon: Icons.mark_chat_read_outlined,
          title: 'Communication & Alerts',
          description: 'Notices, circulars, messages and reminders for students and parents.',
        ),
      ],
      benefits: [
        '360° student lifecycle management',
        'Stronger parent–school engagement',
        'Real-time academic and attendance updates',
        'Higher student accountability',
        'Better student wellbeing and behavior tracking',
        'Improved communication and transparency',
        'Accessible on web and mobile',
      ],
      bottomStripLabel: 'Related Modules',
      bottomChips: [
        EduFeatureBottomChip(
          icon: Icons.school_outlined,
          label: 'Academic Management',
          targetSlug: 'academic-management',
        ),
        EduFeatureBottomChip(
          icon: Icons.currency_rupee_rounded,
          label: 'Fees & Finance',
          targetSlug: 'finance-accounts',
        ),
        EduFeatureBottomChip(
          icon: Icons.bar_chart_rounded,
          label: 'Reports & Analytics',
          targetSlug: 'reports-analytics',
        ),
      ],
      bottomCtaLabel: 'Request a Demo',
      bottomCtaMode: 'demo',
    ),
    EduFeatureModule(
      slug: 'administration-operations',
      navLabel: 'Administration & Operations',
      navIcon: Icons.settings_outlined,
      heroTitleWhite: 'Administration & ',
      heroTitleGradient: 'Operations',
      heroSubtitle:
          "Centralize and automate your institution's administrative and operational workflows for higher efficiency, control and compliance.",
      heroAssetPath: 'assets/images/feature_admin_ops_3d.jpg',
      highlights: [
        EduFeatureHighlight(Icons.account_balance_outlined, 'Centralized', 'Administration'),
        EduFeatureHighlight(Icons.groups_outlined, 'Staff & Role', 'Management'),
        EduFeatureHighlight(Icons.settings_suggest_outlined, 'Operational', 'Automation'),
        EduFeatureHighlight(Icons.verified_user_outlined, 'Policy & Compliance', 'Control'),
        EduFeatureHighlight(Icons.layers_outlined, 'Efficient &', 'Scalable Operations'),
      ],
      overviewQuestion: 'What is Administration & Operations?',
      overviewSummary:
          "A powerful module to manage your institution's people, processes, resources, facilities and day-to-day operations in a unified and secure environment.",
      keyFeatures: [
        EduFeatureSubItem(
          icon: Icons.groups_outlined,
          title: 'Staff Management',
          description: 'Add, manage and track teaching and non-teaching staff details.',
        ),
        EduFeatureSubItem(
          icon: Icons.verified_user_outlined,
          title: 'Role & Access Control',
          description: 'Define roles, permissions and secure access for all users.',
        ),
        EduFeatureSubItem(
          icon: Icons.settings_outlined,
          title: 'Institution Settings',
          description: 'Configure academic, operational and system preferences for your institution.',
        ),
        EduFeatureSubItem(
          icon: Icons.school_outlined,
          title: 'Resource Management',
          description: 'Manage classrooms, labs, library, inventory and other resources.',
        ),
        EduFeatureSubItem(
          icon: Icons.account_tree_outlined,
          title: 'Workflow & Approvals',
          description: 'Create and manage routine workflows with multi-level approvals.',
        ),
        EduFeatureSubItem(
          icon: Icons.calendar_month_outlined,
          title: 'Events & Calendar',
          description: 'Plan, schedule and manage institutional events, meetings and activities.',
        ),
        EduFeatureSubItem(
          icon: Icons.apartment_outlined,
          title: 'Facility & Infrastructure',
          description: 'Track facilities, maintenance requests and operational tasks.',
        ),
        EduFeatureSubItem(
          icon: Icons.policy_outlined,
          title: 'Policy & Compliance',
          description: 'Manage institutional policies, records and regulatory compliance.',
        ),
      ],
      benefits: [
        'Streamlined administrative operations',
        'Better staff and resource utilization',
        'Secure and role-based system access',
        'Automated workflows and approvals',
        'Centralized institution configuration',
        'Improved operational control and compliance',
        'Saves time and reduces manual work',
      ],
      bottomStripLabel: 'Related Modules',
      bottomChips: [
        EduFeatureBottomChip(
          icon: Icons.groups_outlined,
          label: 'Student Management',
          targetSlug: 'student-parent-management',
        ),
        EduFeatureBottomChip(
          icon: Icons.currency_rupee_rounded,
          label: 'Finance & Accounts',
          targetSlug: 'finance-accounts',
        ),
        EduFeatureBottomChip(
          icon: Icons.bar_chart_rounded,
          label: 'Reports & Analytics',
          targetSlug: 'reports-analytics',
        ),
      ],
      bottomCtaLabel: 'Request a Demo',
      bottomCtaMode: 'demo',
    ),
    EduFeatureModule(
      slug: 'finance-accounts',
      navLabel: 'Finance & Accounts',
      navIcon: Icons.monetization_on_outlined,
      heroTitleWhite: 'Finance & ',
      heroTitleGradient: 'Accounts',
      heroSubtitle:
          'A comprehensive financial management module to handle fee collection, accounting, invoicing, expenses, budgeting and real-time financial reporting for your institution.',
      heroAssetPath: 'assets/images/feature_finance_3d.jpg',
      highlights: [
        EduFeatureHighlight(Icons.currency_rupee_rounded, 'Fee & Revenue', 'Management'),
        EduFeatureHighlight(Icons.calculate_outlined, 'Complete', 'Accounting'),
        EduFeatureHighlight(Icons.receipt_long_outlined, 'Invoicing &', 'Receipts'),
        EduFeatureHighlight(Icons.monetization_on_outlined, 'Expense &', 'Budget Control'),
        EduFeatureHighlight(Icons.bar_chart_rounded, 'Financial Reports', '& Analytics'),
      ],
      overviewQuestion: 'What is Finance & Accounts?',
      overviewSummary:
          'An integrated financial management solution to automate fee processes, manage accounts, track expenses, and gain complete financial visibility for your institution.',
      keyFeatures: [
        EduFeatureSubItem(
          icon: Icons.currency_rupee_rounded,
          title: 'Fee Management',
          description: 'Define fee structures, collect fees online/offline, manage concessions and dues.',
        ),
        EduFeatureSubItem(
          icon: Icons.receipt_long_outlined,
          title: 'Invoices & Receipts',
          description: 'Auto-generate invoices, fee receipts and payment acknowledgements.',
        ),
        EduFeatureSubItem(
          icon: Icons.menu_book_outlined,
          title: 'Accounts & Ledger',
          description: 'Maintain institution ledger, track transactions and account balances.',
        ),
        EduFeatureSubItem(
          icon: Icons.account_balance_wallet_outlined,
          title: 'Expense Management',
          description: 'Record, categorize and monitor institutional expenses.',
        ),
        EduFeatureSubItem(
          icon: Icons.pie_chart_outline_rounded,
          title: 'Budget & Planning',
          description: 'Create budgets, set limits and track planned vs. actual spending.',
        ),
        EduFeatureSubItem(
          icon: Icons.account_balance_outlined,
          title: 'Bank & Reconciliation',
          description: 'Manage bank accounts, imports, and automatic reconciliation.',
        ),
        EduFeatureSubItem(
          icon: Icons.local_offer_outlined,
          title: 'Scholarships & Discounts',
          description: 'Configure and apply scholarships, waivers and discounts.',
        ),
        EduFeatureSubItem(
          icon: Icons.bar_chart_rounded,
          title: 'Financial Reports',
          description: 'Real-time reports on fee collection, income, expenses, profit & loss and more.',
        ),
      ],
      benefits: [
        'Faster and hassle-free fee collection',
        'Accurate and transparent accounting',
        'Complete control over income and expenses',
        'Automated invoicing and receipts',
        'Better budget planning and cost control',
        'Real-time financial reports and insights',
        'Reduced manual work and errors',
      ],
      bottomStripLabel: 'Related Modules',
      bottomChips: [
        EduFeatureBottomChip(
          icon: Icons.school_outlined,
          label: 'Academic Management',
          targetSlug: 'academic-management',
        ),
        EduFeatureBottomChip(
          icon: Icons.groups_outlined,
          label: 'Student & Parent Management',
          targetSlug: 'student-parent-management',
        ),
        EduFeatureBottomChip(
          icon: Icons.bar_chart_rounded,
          label: 'Reports & Analytics',
          targetSlug: 'reports-analytics',
        ),
      ],
      bottomCtaLabel: 'Request a Demo',
      bottomCtaMode: 'demo',
    ),
    EduFeatureModule(
      slug: 'communication-engagement',
      navLabel: 'Communication & Engagement',
      navIcon: Icons.campaign_outlined,
      heroTitleWhite: 'Communication & ',
      heroTitleGradient: 'Engagement',
      heroSubtitle:
          'Stay connected with students, parents, staff and your entire institution through a smart, multi-channel communication and engagement platform.',
      heroAssetPath: 'assets/images/feature_communication_3d.jpg',
      highlights: [
        EduFeatureHighlight(Icons.send_rounded, 'Multi-Channel', 'Messaging'),
        EduFeatureHighlight(Icons.notifications_active_outlined, 'Real-Time', 'Notifications'),
        EduFeatureHighlight(Icons.calendar_month_outlined, 'Events &', 'Announcements'),
        EduFeatureHighlight(Icons.groups_outlined, 'Parent & Student', 'Engagement'),
        EduFeatureHighlight(Icons.campaign_outlined, 'Circulars &', 'Broadcasts'),
      ],
      overviewQuestion: 'What is Communication & Engagement?',
      overviewSummary:
          'A unified communication platform to inform, engage and collaborate with students, parents, staff and your school community — anytime, anywhere.',
      keyFeatures: [
        EduFeatureSubItem(
          icon: Icons.send_rounded,
          title: 'Multi-Channel Messaging',
          description: 'Send messages via in-app notifications, SMS, email and WhatsApp.',
        ),
        EduFeatureSubItem(
          icon: Icons.article_outlined,
          title: 'Circulars & Notices',
          description: 'Create and share circulars, notices and important updates instantly.',
        ),
        EduFeatureSubItem(
          icon: Icons.calendar_today_outlined,
          title: 'Events & Calendar',
          description: 'Announce events, meetings, PTMs and school activities with reminders.',
        ),
        EduFeatureSubItem(
          icon: Icons.groups_outlined,
          title: 'Parent Engagement',
          description: 'Keep parents informed with real-time updates, alerts and activity reports.',
        ),
        EduFeatureSubItem(
          icon: Icons.school_outlined,
          title: 'Student Engagement',
          description: 'Share academic updates, assignments, results and announcements with students.',
        ),
        EduFeatureSubItem(
          icon: Icons.rate_review_outlined,
          title: 'Feedback & Surveys',
          description: 'Collect feedback, conduct surveys and measure satisfaction.',
        ),
        EduFeatureSubItem(
          icon: Icons.cell_tower_rounded,
          title: 'Broadcast & Groups',
          description: 'Send targeted or bulk messages to classes, sections or custom groups.',
        ),
        EduFeatureSubItem(
          icon: Icons.bolt_rounded,
          title: 'Templates & Automation',
          description: 'Use ready templates and automate recurring communications.',
        ),
      ],
      benefits: [
        'Faster and more effective communication',
        'Stronger parent-school collaboration',
        'Real-time, timely and reliable updates',
        'Higher student engagement and participation',
        'Centralized and organized messaging',
        'Multi-channel reach (App, SMS, Email, WhatsApp)',
        'Saves time with automation and templates',
      ],
      bottomStripLabel: 'Related Modules',
      bottomChips: [
        EduFeatureBottomChip(
          icon: Icons.groups_outlined,
          label: 'Student & Parent Management',
          targetSlug: 'student-parent-management',
        ),
        EduFeatureBottomChip(
          icon: Icons.calendar_month_outlined,
          label: 'Administration & Operations',
          targetSlug: 'administration-operations',
        ),
        EduFeatureBottomChip(
          icon: Icons.bar_chart_rounded,
          label: 'Reports & Analytics',
          targetSlug: 'reports-analytics',
        ),
      ],
      bottomCtaLabel: 'Request a Demo',
      bottomCtaMode: 'demo',
    ),
    EduFeatureModule(
      slug: 'reports-analytics',
      navLabel: 'Reports & Analytics',
      navIcon: Icons.bar_chart_rounded,
      heroTitleWhite: 'Reports & ',
      heroTitleGradient: 'Analytics',
      heroSubtitle:
          'Turn institutional data into actionable insights with real-time reports, interactive dashboards and advanced analytics for smarter decisions.',
      heroAssetPath: 'assets/images/feature_reports_3d.jpg',
      highlights: [
        EduFeatureHighlight(Icons.desktop_windows_outlined, 'Real-Time', 'Dashboards'),
        EduFeatureHighlight(Icons.bar_chart_rounded, 'Academic', 'Reports'),
        EduFeatureHighlight(Icons.person_outline_rounded, 'Student & Attendance', 'Analytics'),
        EduFeatureHighlight(Icons.currency_rupee_rounded, 'Fee & Financial', 'Reports'),
        EduFeatureHighlight(Icons.trending_up_rounded, 'Performance', 'Insights'),
      ],
      overviewQuestion: 'What is Reports & Analytics?',
      overviewSummary:
          'A powerful reporting and analytics module that provides real-time, accurate and customizable reports to monitor Academics, Students, Finance, Operations and overall institutional performance.',
      keyFeatures: [
        EduFeatureSubItem(
          icon: Icons.desktop_windows_outlined,
          title: 'Interactive Dashboards',
          description: 'At-a-glance view of key KPIs, trends and institutional performance.',
        ),
        EduFeatureSubItem(
          icon: Icons.school_outlined,
          title: 'Academic Reports',
          description: 'Class-wise, subject-wise and exam-wise performance reports and analysis.',
        ),
        EduFeatureSubItem(
          icon: Icons.groups_outlined,
          title: 'Student Analytics',
          description: 'Enrollment, attendance, progress, behavior and retention insights.',
        ),
        EduFeatureSubItem(
          icon: Icons.currency_rupee_rounded,
          title: 'Fee & Financial Reports',
          description: 'Fee collection, dues, expenses, income and financial summaries.',
        ),
        EduFeatureSubItem(
          icon: Icons.assessment_outlined,
          title: 'Custom Report Builder',
          description: 'Create and save custom reports with filters, fields and schedules.',
        ),
        EduFeatureSubItem(
          icon: Icons.schedule_rounded,
          title: 'Automated Reports',
          description: 'Schedule and receive reports automatically via email.',
        ),
        EduFeatureSubItem(
          icon: Icons.pie_chart_outline_rounded,
          title: 'Visual Analytics',
          description: 'Charts, graphs and comparative analysis for better decision-making.',
        ),
        EduFeatureSubItem(
          icon: Icons.download_rounded,
          title: 'Export & Share',
          description: 'Download reports in PDF, Excel or CSV and share securely with stakeholders.',
        ),
      ],
      benefits: [
        'Data-driven and faster decision-making',
        'Complete visibility across academics, finance and operations',
        'Real-time, accurate and reliable reports',
        'Customizable and easy-to-use dashboards',
        'Improved institutional performance',
        'Time-saving with automated reporting',
        'Export, share and track with ease',
      ],
      bottomStripLabel: 'Sample Reports & Dashboards',
      bottomChips: [
        EduFeatureBottomChip(
          icon: Icons.school_outlined,
          label: 'Academic Performance',
          previewSummary:
              'Class-wise score distribution, pass percentage heatmaps, subject variance & topper cohorts.',
        ),
        EduFeatureBottomChip(
          icon: Icons.groups_outlined,
          label: 'Attendance Summary',
          previewSummary:
              'Daily section attendance trends, chronic absenteeism flags, staff check-in ratios & SMS logs.',
        ),
        EduFeatureBottomChip(
          icon: Icons.currency_rupee_rounded,
          label: 'Fee Collection & Dues',
          previewSummary:
              'Term-wise collection vs. pending receivables, aging buckets, online gateway settlements & concessions.',
        ),
        EduFeatureBottomChip(
          icon: Icons.bar_chart_rounded,
          label: 'Student Progress',
          previewSummary:
              'Longitudinal student GPA trajectory, formative assessment badges & holistic behavioral notes.',
        ),
        EduFeatureBottomChip(
          icon: Icons.pie_chart_outline_rounded,
          label: 'Institutional Overview',
          previewSummary:
              'Multi-campus executive KPI cockpit spanning admissions funnel, cashflow & academic index.',
        ),
      ],
      bottomCtaLabel: 'Explore All Reports',
      bottomCtaMode: 'reports',
    ),
    EduFeatureModule(
      slug: 'system-integration',
      navLabel: 'System & Integration',
      navIcon: Icons.layers_outlined,
      heroTitleWhite: 'System & ',
      heroTitleGradient: 'Integration',
      heroSubtitle:
          'A secure, scalable and flexible platform that seamlessly integrates with your existing tools and enables a connected educational ecosystem.',
      heroAssetPath: 'assets/images/feature_integration_3d.jpg',
      highlights: [
        EduFeatureHighlight(Icons.cloud_done_outlined, 'Seamless', 'Integrations'),
        EduFeatureHighlight(Icons.verified_user_outlined, 'Enterprise-Grade', 'Security'),
        EduFeatureHighlight(Icons.layers_outlined, 'Scalable & Reliable', 'Architecture'),
        EduFeatureHighlight(Icons.code_rounded, 'Open API', '& Extensibility'),
        EduFeatureHighlight(Icons.sync_rounded, 'Connected', 'Ecosystem'),
      ],
      overviewQuestion: 'What is System & Integration?',
      overviewSummary:
          'A robust and open platform that ensures security, scalability and seamless integration with third-party applications, tools and services to extend the power of EduSHAMIIT ERP.',
      keyFeatures: [
        EduFeatureSubItem(
          icon: Icons.cloud_queue_rounded,
          title: 'Third-Party Integrations',
          description: 'Connect with payment gateways, SMS, email, WhatsApp and more.',
        ),
        EduFeatureSubItem(
          icon: Icons.code_rounded,
          title: 'Open API (REST)',
          description: 'Secure and well-documented APIs to integrate with external systems.',
        ),
        EduFeatureSubItem(
          icon: Icons.groups_outlined,
          title: 'Single Sign-On (SSO)',
          description: 'Unified and secure access with SSO (OAuth2 / SAML) for your institution.',
        ),
        EduFeatureSubItem(
          icon: Icons.storage_rounded,
          title: 'Data Import & Migration',
          description:
              'Easily import and migrate data (students, staff, fees, records) from other systems.',
        ),
        EduFeatureSubItem(
          icon: Icons.verified_user_outlined,
          title: 'Security & Compliance',
          description: 'Role-based access, data encryption, audit logs and policy compliance.',
        ),
        EduFeatureSubItem(
          icon: Icons.tune_rounded,
          title: 'Configuration & Settings',
          description:
              'Flexible system configuration, workflows, policies and module preferences.',
        ),
        EduFeatureSubItem(
          icon: Icons.view_in_ar_outlined,
          title: 'Scalable Infrastructure',
          description:
              'Cloud-ready, high performance and reliable for single or multi-campus institutions.',
        ),
        EduFeatureSubItem(
          icon: Icons.monitor_heart_outlined,
          title: 'System Monitoring',
          description: 'Real-time system health, usage insights, logs and performance tracking.',
        ),
      ],
      benefits: [
        'A connected and unified digital ecosystem',
        'Works with your existing tools and services',
        'Higher security and data protection',
        'Flexible, configurable and future-ready',
        'Scales from single campus to multi-campus',
        'Reduced operational complexity',
        'Faster implementation and easy upgrades',
      ],
      bottomStripLabel: 'Popular Integrations',
      bottomChips: [
        EduFeatureBottomChip(
          icon: Icons.credit_card_outlined,
          label: 'Payment Gateways\n(Razorpay, PayU, etc.)',
          previewSummary:
              'Plug-and-play Razorpay, Zoho Payments, PayU, UPI & Smart Collect virtual accounts with webhooks.',
        ),
        EduFeatureBottomChip(
          icon: Icons.sms_outlined,
          label: 'Communication\n(SMS, Email, WhatsApp)',
          previewSummary:
              'DLT-ready transactional SMS gateways, SMTP/API mailers and WhatsApp Business API templates.',
        ),
        EduFeatureBottomChip(
          icon: Icons.person_outline_rounded,
          label: 'Identity & Access\n(SSO, Google, Microsoft)',
          previewSummary:
              'Enterprise Google Workspace, Microsoft Entra ID, OAuth2 & SAML 2.0 single sign-on connectors.',
        ),
        EduFeatureBottomChip(
          icon: Icons.menu_book_outlined,
          label: 'Learning & Content\n(LMS, Google Classroom)',
          previewSummary:
              'LiveKit/WebRTC video classrooms, SCORM content libraries and Google Classroom roster sync.',
        ),
      ],
      bottomCtaLabel: 'Explore Integrations',
      bottomCtaMode: 'integrations',
    ),
  ];

  static EduFeatureModule? bySlug(String slug) {
    final normalized = slug.trim().toLowerCase();
    for (final m in modules) {
      if (m.slug == normalized) return m;
    }
    return null;
  }
}

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';

import 'platform_providers.dart';

/// Represents a searchable navigation target (screen, tab, sub-tab, setting, or live DB entity).
class GlobalSearchEntry {
  final String id;
  final String title;
  final String breadcrumb;
  final String route;
  final String kind; // Screen | Tab | Sub-tab | Setting | Live Entity badge
  final String category;
  final IconData icon;
  final String keywords;
  final String? permission;
  final String? status;
  final bool isLiveEntity;

  const GlobalSearchEntry({
    required this.id,
    required this.title,
    required this.breadcrumb,
    required this.route,
    required this.kind,
    required this.category,
    required this.icon,
    this.keywords = '',
    this.permission,
    this.status,
    this.isLiveEntity = false,
  });

  Map<String, dynamic> toRecentJson() => {
        'id': id,
        'title': title,
        'breadcrumb': breadcrumb,
        'route': route,
        'kind': kind,
        'category': category,
      };
}

/// Complete catalog of every screen, tab, sub-tab, sub-screen, and deep setting in the SHAMIIT Platform Console.
List<GlobalSearchEntry> buildGlobalSearchCatalog() {
  return const [
    // ── COMPANY COMMAND ────────────────────────────────────────────────────────
    GlobalSearchEntry(
      id: 'scr_dashboard',
      title: 'Company Overview',
      breadcrumb: 'Company Command → Executive Dashboard',
      route: '/platform/dashboard',
      kind: 'Screen',
      category: 'Screens & Tabs',
      icon: Icons.space_dashboard_rounded,
      permission: 'platform.dashboard.read',
      keywords: 'home kpi metrics summary mrr arr partners overview dashboard',
    ),
    GlobalSearchEntry(
      id: 'scr_ai_chat',
      title: 'AI Intelligence Chat',
      breadcrumb: 'Company Command → AI Copilot',
      route: '/platform/ai-chat',
      kind: 'Screen',
      category: 'Screens & Tabs',
      icon: Icons.smart_toy_rounded,
      keywords: 'ai assistant chat copilot prompt insights summary',
    ),
    GlobalSearchEntry(
      id: 'scr_work_board',
      title: 'Work Management — Board',
      breadcrumb: 'Company Command → Work Management → Kanban Board',
      route: '/platform/work/board',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.view_kanban_rounded,
      keywords: 'tasks jira sprint board kanban issues cards',
    ),
    GlobalSearchEntry(
      id: 'scr_work_list',
      title: 'Work Management — List View',
      breadcrumb: 'Company Command → Work Management → List',
      route: '/platform/work/list',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.format_list_bulleted_rounded,
      keywords: 'tasks work list table grid issues',
    ),
    GlobalSearchEntry(
      id: 'scr_work_backlog',
      title: 'Work Management — Backlog',
      breadcrumb: 'Company Command → Work Management → Backlog',
      route: '/platform/work/backlog',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.inbox_rounded,
      keywords: 'backlog queue stories tasks planning',
    ),
    GlobalSearchEntry(
      id: 'scr_work_sprints',
      title: 'Work Management — Sprints',
      breadcrumb: 'Company Command → Work Management → Sprints',
      route: '/platform/work/sprints',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.bolt_rounded,
      keywords: 'sprints iterations velocity cycle',
    ),
    GlobalSearchEntry(
      id: 'scr_work_team',
      title: 'Work Management — Team Workload',
      breadcrumb: 'Company Command → Work Management → Team',
      route: '/platform/work/team',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.group_work_rounded,
      keywords: 'team workload capacity assignees members',
    ),
    GlobalSearchEntry(
      id: 'scr_calendar',
      title: 'Operations Calendar',
      breadcrumb: 'Company Command → Operations Calendar',
      route: '/platform/calendar',
      kind: 'Screen',
      category: 'Screens & Tabs',
      icon: Icons.calendar_month_rounded,
      keywords: 'events schedule reminders dates holidays calendar',
    ),
    GlobalSearchEntry(
      id: 'scr_messages',
      title: 'Team Messages',
      breadcrumb: 'Company Command → Direct Messaging',
      route: '/platform/messages',
      kind: 'Screen',
      category: 'Screens & Tabs',
      icon: Icons.chat_bubble_outline_rounded,
      keywords: 'messages chat dm inbox channels team communication',
    ),
    GlobalSearchEntry(
      id: 'scr_meetings',
      title: 'Meetings & Townhalls',
      breadcrumb: 'Company Command → Meetings → Live Rooms & Schedule',
      route: '/platform/meetings?tab=0',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.video_call_rounded,
      keywords: 'meetings townhalls video livekit calls schedule rooms',
    ),
    GlobalSearchEntry(
      id: 'tab_meetings_whiteboards',
      title: 'Meetings — Whiteboards & Recordings',
      breadcrumb: 'Company Command → Meetings → Recordings & Whiteboards',
      route: '/platform/meetings?tab=1',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.draw_rounded,
      keywords: 'recordings whiteboards replay video archive',
    ),
    GlobalSearchEntry(
      id: 'scr_lms',
      title: 'Corporate LMS — Course Catalog',
      breadcrumb: 'Company Command → Corporate LMS → Courses',
      route: '/platform/lms',
      kind: 'Screen',
      category: 'Screens & Tabs',
      icon: Icons.workspace_premium_rounded,
      keywords: 'lms courses learning training upskilling certifications',
    ),
    GlobalSearchEntry(
      id: 'scr_lms_studio',
      title: 'Corporate LMS — L&D Content Studio',
      breadcrumb: 'Company Command → Corporate LMS → Content Studio',
      route: '/platform/lms/studio',
      kind: 'Sub-screen',
      category: 'Screens & Tabs',
      icon: Icons.auto_stories_rounded,
      keywords: 'lms studio author create course curriculum topics quiz',
    ),
    GlobalSearchEntry(
      id: 'tab_xp_overview',
      title: 'Leaderboard & XP — Overview',
      breadcrumb: 'Company Command → Leaderboard & XP → Performance Overview',
      route: '/platform/leaderboard?tab=0',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.emoji_events_rounded,
      keywords: 'xp points gamification performance summary',
    ),
    GlobalSearchEntry(
      id: 'tab_xp_rankings',
      title: 'Leaderboard & XP — Workforce Rankings',
      breadcrumb: 'Company Command → Leaderboard & XP → Rankings',
      route: '/platform/leaderboard?tab=1',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.leaderboard_rounded,
      keywords: 'leaderboard rankings top performers staff xp',
    ),
    GlobalSearchEntry(
      id: 'tab_xp_competitions',
      title: 'Leaderboard & XP — Competitions',
      breadcrumb: 'Company Command → Leaderboard & XP → Competitions',
      route: '/platform/leaderboard?tab=2',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.military_tech_rounded,
      keywords: 'competitions contests challenges hackathon xp',
    ),
    GlobalSearchEntry(
      id: 'tab_xp_goals',
      title: 'Leaderboard & XP — Goals & OKRs',
      breadcrumb: 'Company Command → Leaderboard & XP → Goals & OKRs',
      route: '/platform/leaderboard?tab=3',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.flag_rounded,
      keywords: 'goals okrs targets milestones kpi',
    ),
    GlobalSearchEntry(
      id: 'tab_xp_badges',
      title: 'Leaderboard & XP — Badges & Achievements',
      breadcrumb: 'Company Command → Leaderboard & XP → Achievements',
      route: '/platform/leaderboard?tab=4',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.stars_rounded,
      keywords: 'badges achievements awards streak',
    ),
    GlobalSearchEntry(
      id: 'tab_xp_rewards',
      title: 'Leaderboard & XP — Rewards Catalog',
      breadcrumb: 'Company Command → Leaderboard & XP → Rewards',
      route: '/platform/leaderboard?tab=5',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.card_giftcard_rounded,
      keywords: 'rewards redemption perks vouchers bonuses',
    ),
    GlobalSearchEntry(
      id: 'tab_xp_increment',
      title: 'Salary Increment & Appraisal Engine',
      breadcrumb: 'Company Command → Leaderboard & XP → Merit & Increments',
      route: '/platform/leaderboard?tab=8',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.trending_up_rounded,
      keywords: 'salary increment appraisal merit bonus raise compensation',
    ),
    GlobalSearchEntry(
      id: 'scr_documents',
      title: 'Documents Vault',
      breadcrumb: 'Company Command → Documents',
      route: '/platform/documents',
      kind: 'Screen',
      category: 'Screens & Tabs',
      icon: Icons.folder_copy_rounded,
      keywords: 'documents vault files collaborative docs templates pdf',
    ),

    // ── CRM & PEOPLE ───────────────────────────────────────────────────────────
    GlobalSearchEntry(
      id: 'tab_contact_inbox',
      title: 'Website Inquiries — Contact Inbox',
      breadcrumb: 'CRM & People → Website Inquiries → Inbox',
      route: '/platform/contact-queries?tab=0',
      kind: 'Tab',
      category: 'CRM & Support',
      icon: Icons.contact_mail_rounded,
      keywords: 'contact queries inquiries leads messages inbox',
    ),
    GlobalSearchEntry(
      id: 'tab_contact_depts',
      title: 'Website Inquiries — Departments & Subjects',
      breadcrumb: 'CRM & People → Website Inquiries → Departments & Subjects',
      route: '/platform/contact-queries?tab=1',
      kind: 'Sub-tab',
      category: 'CRM & Support',
      icon: Icons.category_rounded,
      keywords: 'contact departments subjects categories sla routing',
    ),
    GlobalSearchEntry(
      id: 'tab_contact_channels',
      title: 'Website Inquiries — Contact Channels',
      breadcrumb: 'CRM & People → Website Inquiries → Channels',
      route: '/platform/contact-queries?tab=2',
      kind: 'Sub-tab',
      category: 'CRM & Support',
      icon: Icons.share_rounded,
      keywords: 'whatsapp email phone support channels',
    ),
    GlobalSearchEntry(
      id: 'tab_contact_offices',
      title: 'Website Inquiries — Office Locations',
      breadcrumb: 'CRM & People → Website Inquiries → Office Locations',
      route: '/platform/contact-queries?tab=3',
      kind: 'Sub-tab',
      category: 'CRM & Support',
      icon: Icons.location_on_rounded,
      keywords: 'office locations address map branches contact page',
    ),
    GlobalSearchEntry(
      id: 'tab_contact_replies',
      title: 'Website Inquiries — Auto Replies & Templates',
      breadcrumb: 'CRM & People → Website Inquiries → Auto Replies',
      route: '/platform/contact-queries?tab=4',
      kind: 'Sub-tab',
      category: 'CRM & Support',
      icon: Icons.mark_email_read_rounded,
      keywords: 'auto reply email templates canned contact response',
    ),
    GlobalSearchEntry(
      id: 'tab_contact_reports',
      title: 'Website Inquiries — Reports & Analytics',
      breadcrumb: 'CRM & People → Website Inquiries → Reports',
      route: '/platform/contact-queries?tab=7',
      kind: 'Sub-tab',
      category: 'CRM & Support',
      icon: Icons.analytics_rounded,
      keywords: 'contact analytics sla reports response time',
    ),
    GlobalSearchEntry(
      id: 'tab_livechat_inbox',
      title: 'Live Chat Concierge — Conversations',
      breadcrumb: 'CRM & People → Live Chat Concierge → Inbox',
      route: '/platform/live-chat?tab=0',
      kind: 'Tab',
      category: 'CRM & Support',
      icon: Icons.forum_rounded,
      keywords: 'live chat visitor conversations inbox agent handoff',
    ),
    GlobalSearchEntry(
      id: 'tab_livechat_visitors',
      title: 'Live Chat Concierge — Live Visitors',
      breadcrumb: 'CRM & People → Live Chat Concierge → Visitors',
      route: '/platform/live-chat?tab=1',
      kind: 'Sub-tab',
      category: 'CRM & Support',
      icon: Icons.visibility_rounded,
      keywords: 'live visitors browsing telemetry sessions',
    ),
    GlobalSearchEntry(
      id: 'tab_livechat_ai',
      title: 'Live Chat Concierge — AI Assistant Setup',
      breadcrumb: 'CRM & People → Live Chat Concierge → AI Assistant',
      route: '/platform/live-chat?tab=2',
      kind: 'Sub-tab',
      category: 'CRM & Support',
      icon: Icons.psychology_rounded,
      keywords: 'live chat bot ai assistant prompt model auto reply',
    ),
    GlobalSearchEntry(
      id: 'tab_livechat_canned',
      title: 'Live Chat Concierge — Canned Responses & KB',
      breadcrumb: 'CRM & People → Live Chat Concierge → Canned Responses',
      route: '/platform/live-chat?tab=8',
      kind: 'Sub-tab',
      category: 'CRM & Support',
      icon: Icons.quickreply_rounded,
      keywords: 'canned responses shortcuts macros snippets',
    ),
    GlobalSearchEntry(
      id: 'tab_livechat_kb',
      title: 'Live Chat Concierge — Knowledge Base',
      breadcrumb: 'CRM & People → Live Chat Concierge → Knowledge Base',
      route: '/platform/live-chat?tab=9',
      kind: 'Sub-tab',
      category: 'CRM & Support',
      icon: Icons.menu_book_rounded,
      keywords: 'knowledge base faq bot training docs articles',
    ),
    GlobalSearchEntry(
      id: 'scr_hr_overview',
      title: 'HR & Workforce — Overview',
      breadcrumb: 'CRM & People → HR & Workforce Suite → Overview',
      route: '/platform/hr/overview',
      kind: 'Screen',
      category: 'Screens & Tabs',
      icon: Icons.groups_rounded,
      keywords: 'hr workforce employees headcount overview',
    ),
    GlobalSearchEntry(
      id: 'scr_hr_attendance',
      title: 'HR — Staff Attendance & Leave',
      breadcrumb: 'CRM & People → HR & Workforce Suite → Attendance & Leave',
      route: '/platform/hr/attendance',
      kind: 'Sub-screen',
      category: 'Screens & Tabs',
      icon: Icons.event_available_rounded,
      keywords: 'attendance leave punch checkin timesheet holidays',
    ),
    GlobalSearchEntry(
      id: 'scr_hr_payroll',
      title: 'HR — Staff Payroll & Salary',
      breadcrumb: 'CRM & People → HR & Workforce Suite → Payroll & Salary',
      route: '/platform/hr/payroll',
      kind: 'Sub-screen',
      category: 'Billing & Infra',
      icon: Icons.payments_rounded,
      keywords: 'payroll salary payslips tds pf disbursements wages',
    ),
    GlobalSearchEntry(
      id: 'scr_hr_recruitment',
      title: 'HR — Recruitment & Hiring Pipeline',
      breadcrumb: 'CRM & People → HR & Workforce Suite → Recruitment',
      route: '/platform/hr/recruitment',
      kind: 'Sub-screen',
      category: 'Screens & Tabs',
      icon: Icons.person_search_rounded,
      keywords: 'recruitment ats candidates interviews job openings hiring',
    ),
    GlobalSearchEntry(
      id: 'scr_hr_onboarding',
      title: 'HR — Employee Onboarding',
      breadcrumb: 'CRM & People → HR & Workforce Suite → Onboarding',
      route: '/platform/hr/onboarding',
      kind: 'Sub-screen',
      category: 'Screens & Tabs',
      icon: Icons.how_to_reg_rounded,
      keywords: 'onboarding joining offer letters verification induction',
    ),
    GlobalSearchEntry(
      id: 'scr_hr_training',
      title: 'HR — Training & Learning',
      breadcrumb: 'CRM & People → HR & Workforce Suite → Training',
      route: '/platform/hr/training',
      kind: 'Sub-screen',
      category: 'Screens & Tabs',
      icon: Icons.school_rounded,
      keywords: 'hr training workshops assessments skill matrix',
    ),
    GlobalSearchEntry(
      id: 'scr_hr_policies',
      title: 'HR — Policies & Templates',
      breadcrumb: 'CRM & People → HR & Workforce Suite → Policies & Documents',
      route: '/platform/hr/policies',
      kind: 'Sub-screen',
      category: 'Screens & Tabs',
      icon: Icons.description_rounded,
      keywords: 'hr policies handbook acknowledgement offer templates',
    ),
    GlobalSearchEntry(
      id: 'tab_fin_overview',
      title: 'Corporate Finance — Executive Overview',
      breadcrumb: 'CRM & People → Corporate Finance Suite → Overview',
      route: '/platform/finance?tab=0',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.account_balance_rounded,
      keywords: 'finance revenue cashflow kpi corporate finance overview',
    ),
    GlobalSearchEntry(
      id: 'tab_fin_pnl',
      title: 'Corporate Finance — Profit & Loss (P&L)',
      breadcrumb: 'CRM & People → Corporate Finance Suite → P&L Statement',
      route: '/platform/finance?tab=1',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.analytics_rounded,
      keywords: 'pnl profit loss income statement margin ebitda',
    ),
    GlobalSearchEntry(
      id: 'tab_fin_ledger',
      title: 'Corporate Finance — Unified General Ledger',
      breadcrumb: 'CRM & People → Corporate Finance Suite → General Ledger',
      route: '/platform/finance?tab=2',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.receipt_long_rounded,
      keywords: 'general ledger transactions journal entries vouchers credit debit',
    ),
    GlobalSearchEntry(
      id: 'tab_fin_revenue',
      title: 'Corporate Finance — Revenue & Receivables',
      breadcrumb: 'CRM & People → Corporate Finance Suite → Revenue & Dues',
      route: '/platform/finance?tab=3',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.trending_up_rounded,
      keywords: 'receivables aging overdue collections dues revenue',
    ),
    GlobalSearchEntry(
      id: 'tab_fin_expenses',
      title: 'Corporate Finance — Expenses, Vendors & Payroll',
      breadcrumb: 'CRM & People → Corporate Finance Suite → Expenses & Payroll',
      route: '/platform/finance?tab=4',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.request_quote_rounded,
      keywords: 'expenses vendors payables bills procurement payroll cost',
    ),
    GlobalSearchEntry(
      id: 'tab_fin_budgets',
      title: 'Corporate Finance — Budgets & Forecast Simulator',
      breadcrumb: 'CRM & People → Corporate Finance Suite → Budgets & Forecast',
      route: '/platform/finance?tab=5',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.calculate_rounded,
      keywords: 'budgets forecast simulation runway projections',
    ),
    GlobalSearchEntry(
      id: 'tab_off_buildings',
      title: 'Offices & Facilities — Workspaces',
      breadcrumb: 'CRM & People → Offices & Facilities → Offices & Workspaces',
      route: '/platform/offices?tab=0',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.apartment_rounded,
      keywords: 'offices buildings floors workspaces rooms infrastructure',
    ),
    GlobalSearchEntry(
      id: 'tab_off_booking',
      title: 'Offices — Room & Desk Booking',
      breadcrumb: 'CRM & People → Offices & Facilities → Room & Desk Booking',
      route: '/platform/offices?tab=2',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.meeting_room_rounded,
      keywords: 'room booking desk seat reservation conference',
    ),
    GlobalSearchEntry(
      id: 'tab_off_maint',
      title: 'Offices — Facility Maintenance',
      breadcrumb: 'CRM & People → Offices & Facilities → Maintenance',
      route: '/platform/offices?tab=3',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.build_circle_rounded,
      keywords: 'maintenance repair facility tickets assets',
    ),
    GlobalSearchEntry(
      id: 'tab_off_safety',
      title: 'Offices — Safety & IoT Devices',
      breadcrumb: 'CRM & People → Offices & Facilities → Smart Devices',
      route: '/platform/offices?tab=5',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.sensors_rounded,
      keywords: 'smart devices iot cctv access control utilities energy',
    ),

    // ── PARTNERS & ECOSYSTEM ───────────────────────────────────────────────────
    GlobalSearchEntry(
      id: 'scr_partner_hub',
      title: 'Partner Management Hub',
      breadcrumb: 'Partners & Ecosystem → Partner Management Hub',
      route: '/platform/partners/hub',
      kind: 'Screen',
      category: 'Partners & Orgs',
      icon: Icons.hub_rounded,
      permission: 'platform.partners_hub.read',
      keywords: 'partner onboarding kyc loan reviews zones plans payments activation hub',
    ),
    GlobalSearchEntry(
      id: 'tab_partner_kyc',
      title: 'Partner Hub — KYC Verification',
      breadcrumb: 'Partners & Ecosystem → Partner Hub → KYC Verification',
      route: '/platform/partners/hub?tab=2',
      kind: 'Tab',
      category: 'Partners & Orgs',
      icon: Icons.verified_user_rounded,
      permission: 'platform.partners_hub.tab.kyc.view',
      keywords: 'kyc pan aadhaar gstin partner verification',
    ),
    GlobalSearchEntry(
      id: 'tab_partner_loans',
      title: 'Partner Hub — Loan Reviews',
      breadcrumb: 'Partners & Ecosystem → Partner Hub → Loan Reviews',
      route: '/platform/partners/hub?tab=3',
      kind: 'Tab',
      category: 'Partners & Orgs',
      icon: Icons.request_quote_rounded,
      permission: 'platform.partners_hub.tab.loans.view',
      keywords: 'loan partner financing credit review approve reject',
    ),
    GlobalSearchEntry(
      id: 'tab_partner_zones',
      title: 'Partner Hub — Zone & Territory Management',
      breadcrumb: 'Partners & Ecosystem → Partner Hub → Zone Management',
      route: '/platform/partners/hub?tab=4',
      kind: 'Tab',
      category: 'Partners & Orgs',
      icon: Icons.map_rounded,
      permission: 'platform.partners_hub.tab.zones.view',
      keywords: 'zones territory pincode exclusive district country domestic international',
    ),
    GlobalSearchEntry(
      id: 'scr_partners',
      title: 'Partner Directory',
      breadcrumb: 'Partners & Ecosystem → Partner Directory',
      route: '/platform/institutes',
      kind: 'Screen',
      category: 'Partners & Orgs',
      icon: Icons.apartment_rounded,
      permission: 'platform.institutes.read',
      keywords: 'partners institutes tenants clients directory list b2b',
    ),
    GlobalSearchEntry(
      id: 'scr_onboard_partner',
      title: 'Onboard New Partner',
      breadcrumb: 'Partners & Ecosystem → Provision & Invite Partner',
      route: '/platform/institutes/register',
      kind: 'Screen',
      category: 'Partners & Orgs',
      icon: Icons.add_business_rounded,
      permission: 'platform.institutes.create',
      keywords: 'onboard create invite new partner register provision activation',
    ),
    GlobalSearchEntry(
      id: 'scr_domains',
      title: 'Partner Custom Domains & SSL',
      breadcrumb: 'Partners & Ecosystem → Custom Domains',
      route: '/platform/domains',
      kind: 'Screen',
      category: 'Partners & Orgs',
      icon: Icons.language_rounded,
      permission: 'platform.domains.read',
      keywords: 'domains dns cname https ssl lets encrypt white label portal',
    ),
    GlobalSearchEntry(
      id: 'tab_mod_all',
      title: 'Partner Entitlements — All Modules',
      breadcrumb: 'Partners & Ecosystem → Partner Entitlements → All Modules',
      route: '/platform/modules?tab=0',
      kind: 'Tab',
      category: 'Partners & Orgs',
      icon: Icons.extension_rounded,
      permission: 'platform.modules.tab.all_modules.view',
      keywords: 'modules features plugins entitlements toggles',
    ),
    GlobalSearchEntry(
      id: 'tab_mod_cats',
      title: 'Partner Entitlements — Module Categories',
      breadcrumb: 'Partners & Ecosystem → Partner Entitlements → Categories',
      route: '/platform/modules?tab=1',
      kind: 'Tab',
      category: 'Partners & Orgs',
      icon: Icons.workspaces_rounded,
      permission: 'platform.modules.tab.categories.view',
      keywords: 'module categories grouping catalog',
    ),
    GlobalSearchEntry(
      id: 'tab_mod_assign',
      title: 'Partner Entitlements — Assign to Partners',
      breadcrumb: 'Partners & Ecosystem → Partner Entitlements → Assign',
      route: '/platform/modules?tab=2',
      kind: 'Tab',
      category: 'Partners & Orgs',
      icon: Icons.assignment_turned_in_rounded,
      permission: 'platform.modules.tab.assign_modules.view',
      keywords: 'assign enable disable modules per partner institute',
    ),
    GlobalSearchEntry(
      id: 'tab_mod_req',
      title: 'Partner Entitlements — Module Requests',
      breadcrumb: 'Partners & Ecosystem → Partner Entitlements → Requests',
      route: '/platform/modules?tab=3',
      kind: 'Tab',
      category: 'Partners & Orgs',
      icon: Icons.pending_actions_rounded,
      permission: 'platform.modules.tab.module_requests.view',
      keywords: 'module requests approvals upgrades',
    ),
    GlobalSearchEntry(
      id: 'tab_sub_plans',
      title: 'Partner Licensing Plans',
      breadcrumb: 'Partners & Ecosystem → Plans & Billing → Licensing Plans',
      route: '/platform/subscriptions/plans',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.workspace_premium_rounded,
      permission: 'platform.subscriptions.tab.plans.view',
      keywords: 'plans pricing tiers starter premium advance yearly coupons student limit',
    ),
    GlobalSearchEntry(
      id: 'tab_sub_coupons',
      title: 'Coupons & Promo Discounts',
      breadcrumb: 'Partners & Ecosystem → Plans & Billing → Coupons',
      route: '/platform/subscriptions?tab=3',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.local_offer_rounded,
      permission: 'platform.subscriptions.tab.coupons.view',
      keywords: 'coupons promo codes discount offers percentage fixed india international',
    ),
    GlobalSearchEntry(
      id: 'tab_bill_partner_ledger',
      title: 'Partner Onboarding Payments & Ledger',
      breadcrumb: 'Partners & Ecosystem → Plans & Billing → Payments & Ledger',
      route: '/platform/billing?subtab=2',
      kind: 'Sub-tab',
      category: 'Billing & Infra',
      icon: Icons.account_balance_wallet_rounded,
      permission: 'platform.subscriptions.read',
      keywords: 'partner onboarding payments ledger reconcile refund utr verify',
    ),
    GlobalSearchEntry(
      id: 'subtab_sub_matrix',
      title: 'Plan Entitlement Comparison Matrix',
      breadcrumb: 'Partners & Ecosystem → Plans & Billing → Plans → Comparison Matrix',
      route: '/platform/subscriptions/plans?view=matrix',
      kind: 'Sub-tab',
      category: 'Billing & Infra',
      icon: Icons.table_chart_rounded,
      permission: 'platform.subscriptions.read',
      keywords: 'plan comparison matrix feature table entitlement',
    ),
    GlobalSearchEntry(
      id: 'tab_sub_active',
      title: 'Partner Subscriptions & License Health',
      breadcrumb: 'Partners & Ecosystem → Plans & Billing → Subscriptions',
      route: '/platform/subscriptions',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.card_membership_rounded,
      permission: 'platform.subscriptions.read',
      keywords: 'subscriptions trials renewals grace suspended quota',
    ),
    GlobalSearchEntry(
      id: 'tab_bill_invoices',
      title: 'Billing — GST Invoices & Dunning Queue',
      breadcrumb: 'Partners & Ecosystem → Plans & Billing → Invoices & Dunning',
      route: '/platform/billing?subtab=0',
      kind: 'Sub-tab',
      category: 'Billing & Infra',
      icon: Icons.receipt_long_rounded,
      permission: 'platform.subscriptions.read',
      keywords: 'invoices gst tax dunning overdue billing receipts',
    ),
    GlobalSearchEntry(
      id: 'tab_bill_payments',
      title: 'Billing — Payments & Razorpay Webhooks',
      breadcrumb: 'Partners & Ecosystem → Plans & Billing → Razorpay Webhooks',
      route: '/platform/billing?subtab=1',
      kind: 'Sub-tab',
      category: 'Billing & Infra',
      icon: Icons.payments_rounded,
      permission: 'platform.subscriptions.read',
      keywords: 'razorpay payment transactions webhooks manual utr captured',
    ),
    GlobalSearchEntry(
      id: 'tab_ana_rev',
      title: 'Partner Analytics — Overview & Revenue',
      breadcrumb: 'Partners & Ecosystem → SaaS Analytics → Revenue & MRR',
      route: '/platform/analytics?tab=0',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.trending_up_rounded,
      permission: 'platform.analytics.read',
      keywords: 'analytics mrr arr revenue trajectory growth',
    ),
    GlobalSearchEntry(
      id: 'tab_ana_usage',
      title: 'Partner Analytics — Usage & Adoption',
      breadcrumb: 'Partners & Ecosystem → SaaS Analytics → Usage & Adoption',
      route: '/platform/analytics?tab=1',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.bar_chart_rounded,
      permission: 'platform.analytics.read',
      keywords: 'usage adoption students teachers storage active modules',
    ),
    GlobalSearchEntry(
      id: 'tab_ana_cohorts',
      title: 'Partner Analytics — Cohorts & Retention',
      breadcrumb: 'Partners & Ecosystem → SaaS Analytics → Cohorts & Retention',
      route: '/platform/analytics?tab=2',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.grid_on_rounded,
      permission: 'platform.analytics.read',
      keywords: 'cohorts retention churn nrr expansion',
    ),
    GlobalSearchEntry(
      id: 'tab_ana_risk',
      title: 'Partner Analytics — Leaderboard & Billing Risk',
      breadcrumb: 'Partners & Ecosystem → SaaS Analytics → Telemetry & Risk',
      route: '/platform/analytics?tab=3',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.warning_amber_rounded,
      permission: 'platform.analytics.read',
      keywords: 'risk telemetry leaderboard grace period at risk partners',
    ),
    GlobalSearchEntry(
      id: 'scr_support_sess',
      title: 'Partner Support Sessions',
      breadcrumb: 'Partners & Ecosystem → Controlled Support Access',
      route: '/platform/support-sessions',
      kind: 'Screen',
      category: 'CRM & Support',
      icon: Icons.admin_panel_settings_rounded,
      permission: 'platform.support.read',
      keywords: 'support sessions impersonation temporary remote troubleshoot audit',
    ),
    GlobalSearchEntry(
      id: 'scr_tickets',
      title: 'Partner Helpdesk & SLA Tickets',
      breadcrumb: 'Partners & Ecosystem → Partner Helpdesk',
      route: '/platform/tickets',
      kind: 'Screen',
      category: 'CRM & Support',
      icon: Icons.support_agent_rounded,
      permission: 'platform.tickets.read',
      keywords: 'tickets helpdesk issues sla escalations bugs partner support',
    ),
    GlobalSearchEntry(
      id: 'tab_comp_docs',
      title: 'Legal & DPDP — Legal Documents & Versions',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Legal Documents',
      route: '/platform/compliance/documents',
      kind: 'Tab',
      category: 'Screens & Tabs',
      icon: Icons.gavel_rounded,
      permission: 'platform.compliance.read',
      keywords: 'agreements dpa terms sla privacy policy versions legal documents',
    ),
    GlobalSearchEntry(
      id: 'subtab_comp_matrix',
      title: 'Legal & DPDP — Partner Sign-off Matrix',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Acceptances → Matrix',
      route: '/platform/compliance/agreements?subtab=0',
      kind: 'Sub-tab',
      category: 'Screens & Tabs',
      icon: Icons.fact_check_rounded,
      permission: 'platform.compliance.read',
      keywords: 'acceptance matrix compliant outdated pending mandatory signed',
    ),
    GlobalSearchEntry(
      id: 'subtab_comp_ledger',
      title: 'Legal & DPDP — Cryptographic Execution Ledger',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Acceptances → Audit Ledger',
      route: '/platform/compliance/agreements?subtab=1',
      kind: 'Sub-tab',
      category: 'Screens & Tabs',
      icon: Icons.history_edu_rounded,
      permission: 'platform.compliance.read',
      keywords: 'signed signoff execution ledger ip address timestamp',
    ),
    GlobalSearchEntry(
      id: 'subtab_comp_dsar',
      title: 'Legal & DPDP — DSAR Requests (30d SLA)',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Data Rights → DSAR Requests',
      route: '/platform/compliance/data-requests?subtab=0',
      kind: 'Sub-tab',
      category: 'Screens & Tabs',
      icon: Icons.privacy_tip_rounded,
      permission: 'platform.compliance.read',
      keywords: 'dpdp dsar access correction portability guardian consent',
    ),
    GlobalSearchEntry(
      id: 'subtab_comp_erasure',
      title: 'Legal & DPDP — Right-to-Erasure Queue',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Data Rights → Erasure Queue',
      route: '/platform/compliance/data-requests?subtab=1',
      kind: 'Sub-tab',
      category: 'Screens & Tabs',
      icon: Icons.delete_sweep_rounded,
      permission: 'platform.compliance.read',
      keywords: 'erasure deletion legal hold dpdp section 12 17',
    ),
    GlobalSearchEntry(
      id: 'subtab_comp_breach',
      title: 'Legal & DPDP — 72-Hr Breach Incidents',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Retention & Breaches → Incidents',
      route: '/platform/compliance/retention?subtab=0',
      kind: 'Sub-tab',
      category: 'Screens & Tabs',
      icon: Icons.report_problem_rounded,
      permission: 'platform.compliance.read',
      keywords: 'breach incident 72h dpbi sla security incident',
    ),
    GlobalSearchEntry(
      id: 'subtab_comp_ret_pol',
      title: 'Legal & DPDP — Automated Retention Policies',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Retention → Schedules',
      route: '/platform/compliance/retention?subtab=1',
      kind: 'Sub-tab',
      category: 'Screens & Tabs',
      icon: Icons.schedule_rounded,
      permission: 'platform.compliance.read',
      keywords: 'retention policies anonymize purge schedule sweep',
    ),
    GlobalSearchEntry(
      id: 'subtab_comp_ret_log',
      title: 'Legal & DPDP — Retention Execution Logs',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Retention → Execution Logs',
      route: '/platform/compliance/retention?subtab=2',
      kind: 'Sub-tab',
      category: 'Screens & Tabs',
      icon: Icons.fact_check_outlined,
      permission: 'platform.compliance.read',
      keywords: 'retention execution sweep logs audit dry run',
    ),
    GlobalSearchEntry(
      id: 'tab_syscfg_payments',
      title: 'System Config — Payment & Gateway Center',
      breadcrumb: 'Infrastructure & Governance → System Config → Payments',
      route: '/platform/system-config?tab=3',
      kind: 'Sub-screen',
      category: 'Settings',
      icon: Icons.credit_score_rounded,
      permission: 'platform.configuration.read',
      keywords: 'system config payment configuration razorpay bridge settings',
    ),
    GlobalSearchEntry(
      id: 'subtab_comp_subproc',
      title: 'Legal & DPDP — Sub-processors & RoPA',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Governance → Sub-processors',
      route: '/platform/compliance/governance?subtab=0',
      kind: 'Sub-tab',
      category: 'Screens & Tabs',
      icon: Icons.hub_rounded,
      permission: 'platform.compliance.read',
      keywords: 'subprocessors vendors dpo data residency third party',
    ),
    GlobalSearchEntry(
      id: 'subtab_comp_ropa',
      title: 'Legal & DPDP — Record of Processing Activities (RoPA)',
      breadcrumb: 'Partners & Ecosystem → Legal & DPDP → Governance → RoPA Inventory',
      route: '/platform/compliance/governance?subtab=1',
      kind: 'Sub-tab',
      category: 'Screens & Tabs',
      icon: Icons.inventory_rounded,
      permission: 'platform.compliance.read',
      keywords: 'ropa fiduciary processor minor sec 9 inventory',
    ),
    GlobalSearchEntry(
      id: 'tab_data_storage',
      title: 'Partner Storage & Quota Governance',
      breadcrumb: 'Partners & Ecosystem → Data & Backups → Storage Utilization',
      route: '/platform/data-management',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.storage_rounded,
      permission: 'platform.data.read',
      keywords: 'storage quota db files mb utilization burndown',
    ),
    GlobalSearchEntry(
      id: 'tab_data_backups',
      title: 'Backup & DR Snapshot Console',
      breadcrumb: 'Partners & Ecosystem → Data & Backups → Backup Monitoring',
      route: '/platform/backups',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.backup_rounded,
      permission: 'platform.data.read',
      keywords: 'backups snapshot dr drill sha256 rto rpo pitr wal',
    ),
    GlobalSearchEntry(
      id: 'tab_data_deletions',
      title: 'Data Deletion Workflows',
      breadcrumb: 'Partners & Ecosystem → Data & Backups → Deletion Workflows',
      route: '/platform/data-management/deletions',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.auto_delete_rounded,
      permission: 'platform.data.read',
      keywords: 'deletions erasure workflows dependency scan legal hold',
    ),
    GlobalSearchEntry(
      id: 'tab_data_rls',
      title: 'PostgreSQL Tenant Isolation & RLS Monitor',
      breadcrumb: 'Partners & Ecosystem → Data & Backups → Isolation Monitor',
      route: '/platform/data-management/integrity',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.verified_user_rounded,
      permission: 'platform.data.read',
      keywords: 'rls isolation orphan rows postgres audit integrity',
    ),

    // ── INFRASTRUCTURE & GOVERNANCE ────────────────────────────────────────────
    GlobalSearchEntry(
      id: 'scr_users',
      title: 'Company Team Users',
      breadcrumb: 'Infrastructure & Governance → Company Team Users',
      route: '/platform/users',
      kind: 'Screen',
      category: 'Users & Security',
      icon: Icons.badge_rounded,
      permission: 'platform.users.read',
      keywords: 'staff team users admins employees accounts mfa',
    ),
    GlobalSearchEntry(
      id: 'tab_roles_list',
      title: 'Roles & Permissions — Roles',
      breadcrumb: 'Infrastructure & Governance → Roles & Permissions → Roles',
      route: '/platform/roles?tab=0',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.verified_user_rounded,
      permission: 'platform.roles.read',
      keywords: 'roles rbac create edit permissions',
    ),
    GlobalSearchEntry(
      id: 'tab_roles_hier',
      title: 'Roles & Permissions — Role Hierarchy',
      breadcrumb: 'Infrastructure & Governance → Roles & Permissions → Hierarchy',
      route: '/platform/roles?tab=1',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.account_tree_rounded,
      permission: 'platform.roles.read',
      keywords: 'role hierarchy tree precedence',
    ),
    GlobalSearchEntry(
      id: 'tab_roles_assign',
      title: 'Roles & Permissions — Assign Permission Matrix',
      breadcrumb: 'Infrastructure & Governance → Roles & Permissions → Assign',
      route: '/platform/roles?tab=2',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.grid_view_rounded,
      permission: 'platform.roles.read',
      keywords: 'permission matrix toggle assign rbac endpoints screens',
    ),
    GlobalSearchEntry(
      id: 'tab_roles_draft',
      title: 'Roles & Permissions — Drafted Permissions',
      breadcrumb: 'Infrastructure & Governance → Roles & Permissions → Drafted',
      route: '/platform/roles?tab=3',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.pending_rounded,
      permission: 'platform.roles.read',
      keywords: 'drafted staged permissions approval',
    ),
    GlobalSearchEntry(
      id: 'tab_roles_over',
      title: 'Roles & Permissions — User Overrides',
      breadcrumb: 'Infrastructure & Governance → Roles & Permissions → Overrides',
      route: '/platform/roles?tab=4',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.person_pin_rounded,
      permission: 'platform.roles.read',
      keywords: 'user permission overrides allow deny exceptions',
    ),
    GlobalSearchEntry(
      id: 'scr_vault',
      title: 'Vault Secrets & Credentials',
      breadcrumb: 'Infrastructure & Governance → Vault Secrets',
      route: '/platform/vault',
      kind: 'Screen',
      category: 'Users & Security',
      icon: Icons.vpn_key_rounded,
      permission: 'platform.security.read',
      keywords: 'vault secrets api keys razorpay smtp encryption credentials',
    ),
    GlobalSearchEntry(
      id: 'tab_id_orgs',
      title: 'Identity & Orgs — Organizations & Hierarchy',
      breadcrumb: 'Infrastructure & Governance → Identity & Orgs → Organizations',
      route: '/platform/identity?tab=0',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.hub_rounded,
      permission: 'platform.security.read',
      keywords: 'organizations hierarchy hq partners domains assets identity',
    ),
    GlobalSearchEntry(
      id: 'tab_id_users',
      title: 'Identity & Orgs — Central Identities & SSO',
      breadcrumb: 'Infrastructure & Governance → Identity & Orgs → Central Identities',
      route: '/platform/identity?tab=1',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.fingerprint_rounded,
      permission: 'platform.security.read',
      keywords: 'sso identities users sessions revoke mfa rs256 jwks',
    ),
    GlobalSearchEntry(
      id: 'tab_id_sim',
      title: 'Identity & Orgs — Context & Claim Simulator',
      breadcrumb: 'Infrastructure & Governance → Identity & Orgs → Claim Simulator',
      route: '/platform/identity?tab=2',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.science_rounded,
      permission: 'platform.security.read',
      keywords: 'simulator oidc jwt claims resolve context test domain',
    ),
    GlobalSearchEntry(
      id: 'tab_id_clients',
      title: 'Identity & Orgs — Service Clients & Webhook Outbox',
      breadcrumb: 'Infrastructure & Governance → Identity & Orgs → Clients & Outbox',
      route: '/platform/identity?tab=3',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.webhook_rounded,
      permission: 'platform.security.read',
      keywords: 'service clients api keys hmac webhook outbox replay',
    ),
    GlobalSearchEntry(
      id: 'tab_pb_devices',
      title: 'Payment Bridge — Enrolled Terminals',
      breadcrumb: 'Infrastructure & Governance → Payment Bridge Hub → Terminals',
      route: '/platform/payment-bridge?tab=0',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.point_of_sale_rounded,
      permission: 'platform.configuration.read',
      keywords: 'payment bridge android terminals devices battery online',
    ),
    GlobalSearchEntry(
      id: 'tab_pb_notifs',
      title: 'Payment Bridge — Live UPI Notifications',
      breadcrumb: 'Infrastructure & Governance → Payment Bridge Hub → Notifications',
      route: '/platform/payment-bridge?tab=1',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.notifications_active_rounded,
      permission: 'platform.configuration.read',
      keywords: 'payment notifications upi match gpay phonepe paytm alerts',
    ),
    GlobalSearchEntry(
      id: 'tab_pb_intents',
      title: 'Payment Bridge — Payment Intents & QR',
      breadcrumb: 'Infrastructure & Governance → Payment Bridge Hub → Intents & QR',
      route: '/platform/payment-bridge?tab=2',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.qr_code_2_rounded,
      permission: 'platform.configuration.read',
      keywords: 'payment intents qr upi utr receipt settled pending',
    ),
    GlobalSearchEntry(
      id: 'tab_pb_webhooks',
      title: 'Payment Bridge — Webhook Outbox',
      breadcrumb: 'Infrastructure & Governance → Payment Bridge Hub → Webhook Outbox',
      route: '/platform/payment-bridge?tab=3',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.webhook_rounded,
      permission: 'platform.configuration.read',
      keywords: 'payment webhooks callbacks delivery replay',
    ),
    GlobalSearchEntry(
      id: 'tab_sms_devices',
      title: 'SMS Gateway — Devices & Shared Relay',
      breadcrumb: 'Infrastructure & Governance → SMS Gateway Hub → Devices',
      route: '/platform/sms-gateway?tab=0',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.phonelink_ring_rounded,
      permission: 'platform.configuration.read',
      keywords: 'sms gateway android devices shared relay heartbeat',
    ),
    GlobalSearchEntry(
      id: 'tab_sms_sims',
      title: 'SMS Gateway — SIM Inventory',
      breadcrumb: 'Infrastructure & Governance → SMS Gateway Hub → SIM Inventory',
      route: '/platform/sms-gateway?tab=1',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.sim_card_rounded,
      permission: 'platform.configuration.read',
      keywords: 'sim card carrier signal balance slot phone number',
    ),
    GlobalSearchEntry(
      id: 'tab_sms_queue',
      title: 'SMS Gateway — SMS Queue & Logs',
      breadcrumb: 'Infrastructure & Governance → SMS Gateway Hub → Queue & Logs',
      route: '/platform/sms-gateway?tab=2',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.sms_outlined,
      permission: 'platform.configuration.read',
      keywords: 'sms queue messages delivered failed otp alerts priority',
    ),
    GlobalSearchEntry(
      id: 'tab_sms_webhooks',
      title: 'SMS Gateway — Callback Outbox',
      breadcrumb: 'Infrastructure & Governance → SMS Gateway Hub → Callback Outbox',
      route: '/platform/sms-gateway?tab=3',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.webhook_rounded,
      permission: 'platform.configuration.read',
      keywords: 'sms callbacks webhook delivery status',
    ),
    GlobalSearchEntry(
      id: 'tab_infra_overview',
      title: 'Infra Monitor — Overview & Topology',
      breadcrumb: 'Infrastructure & Governance → Infra Monitor → Topology',
      route: '/platform/infra?tab=0',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.dns_rounded,
      permission: 'platform.dashboard.read',
      keywords: 'infra server cpu ram disk topology host',
    ),
    GlobalSearchEntry(
      id: 'tab_infra_docker',
      title: 'Infra Monitor — Docker & Services',
      breadcrumb: 'Infrastructure & Governance → Infra Monitor → Containers',
      route: '/platform/infra?tab=1',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.layers_rounded,
      permission: 'platform.dashboard.read',
      keywords: 'docker containers services restart health status',
    ),
    GlobalSearchEntry(
      id: 'tab_infra_red',
      title: 'Infra Monitor — DB, Redis & API Telemetry',
      breadcrumb: 'Infrastructure & Governance → Infra Monitor → DB & Redis',
      route: '/platform/infra?tab=2',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.speed_rounded,
      permission: 'platform.dashboard.read',
      keywords: 'postgres redis latency api red connections cache',
    ),
    GlobalSearchEntry(
      id: 'tab_infra_logs',
      title: 'Infra Monitor — Live SRE Console & Logs',
      breadcrumb: 'Infrastructure & Governance → Infra Monitor → Live Console',
      route: '/platform/infra?tab=3',
      kind: 'Tab',
      category: 'Billing & Infra',
      icon: Icons.terminal_rounded,
      permission: 'platform.dashboard.read',
      keywords: 'logs sre terminal console diagnostics',
    ),
    GlobalSearchEntry(
      id: 'scr_apis',
      title: 'API Gateway & Telemetry',
      breadcrumb: 'Infrastructure & Governance → API Gateway',
      route: '/platform/apis',
      kind: 'Screen',
      category: 'Billing & Infra',
      icon: Icons.hub_rounded,
      permission: 'platform.configuration.read',
      keywords: 'api gateway routes endpoints rate limits traffic logs',
    ),
    GlobalSearchEntry(
      id: 'scr_lookups',
      title: 'Lookup Management',
      breadcrumb: 'Infrastructure & Governance → Lookup Management',
      route: '/platform/lookups',
      kind: 'Screen',
      category: 'Settings',
      icon: Icons.tune_rounded,
      permission: 'platform.configuration.read',
      keywords: 'lookups enums dropdown values master codes',
    ),
    GlobalSearchEntry(
      id: 'tab_cfg_branding',
      title: 'Company Config — General & Branding',
      breadcrumb: 'Infrastructure & Governance → Company Configuration → General & Branding',
      route: '/platform/config?tab=0',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.palette_outlined,
      permission: 'platform.configuration.read',
      keywords: 'company branding logo favicon name colors',
    ),
    GlobalSearchEntry(
      id: 'tab_cfg_sec',
      title: 'Company Config — Security & API',
      breadcrumb: 'Infrastructure & Governance → Company Configuration → Security & API',
      route: '/platform/config?tab=1',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.shield_outlined,
      permission: 'platform.configuration.read',
      keywords: 'security mfa enforcement rate limit cors jwt timeout',
    ),
    GlobalSearchEntry(
      id: 'tab_cfg_prov',
      title: 'Company Config — Providers & Gateways',
      breadcrumb: 'Infrastructure & Governance → Company Configuration → Providers',
      route: '/platform/config?tab=2',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.hub_outlined,
      permission: 'platform.configuration.read',
      keywords: 'smtp email sms payment razorpay storage providers',
    ),
    GlobalSearchEntry(
      id: 'tab_cfg_ops',
      title: 'Company Config — Operations & Feature Flags',
      breadcrumb: 'Infrastructure & Governance → Company Configuration → Operations & Flags',
      route: '/platform/config?tab=3',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.toggle_on_outlined,
      permission: 'platform.configuration.read',
      keywords: 'maintenance mode flags dr operations switches',
    ),
    GlobalSearchEntry(
      id: 'tab_cfg_ver',
      title: 'Company Config — Version History',
      breadcrumb: 'Infrastructure & Governance → Company Configuration → Version History',
      route: '/platform/config?tab=4',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.history_rounded,
      permission: 'platform.configuration.read',
      keywords: 'config version history rollback snapshots audit',
    ),
    GlobalSearchEntry(
      id: 'tab_cfg_lookups',
      title: 'Company Config — Embedded Lookups',
      breadcrumb: 'Infrastructure & Governance → Company Configuration → Lookups',
      route: '/platform/config?tab=5',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.list_alt_rounded,
      permission: 'platform.configuration.read',
      keywords: 'config lookups codes',
    ),

    // ── WEBSITE CMS & CAREERS ──────────────────────────────────────────────────
    GlobalSearchEntry(
      id: 'tab_cms_hf',
      title: 'Website CMS — Header & Footer Builder',
      breadcrumb: 'Infrastructure & Governance → Website CMS → Header & Footer',
      route: '/platform/website?tab=0',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.view_quilt_rounded,
      permission: 'platform.configuration.read',
      keywords: 'website header footer links copyright company social navigation',
    ),
    GlobalSearchEntry(
      id: 'tab_cms_pages',
      title: 'Website CMS — Pages & Sections',
      breadcrumb: 'Infrastructure & Governance → Website CMS → Pages & Sections',
      route: '/platform/website?tab=1',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.web_asset_rounded,
      permission: 'platform.configuration.read',
      keywords: 'website pages home solutions products industries about seo hero',
    ),
    GlobalSearchEntry(
      id: 'tab_cms_products',
      title: 'Website CMS — Products & External Platforms',
      breadcrumb: 'Infrastructure & Governance → Website CMS → Products',
      route: '/platform/website?tab=2',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.view_in_ar_rounded,
      permission: 'platform.configuration.read',
      keywords: 'apna school meri gym apni coaching edushamiit kisan mitra offcampuscareer parth ai',
    ),
    GlobalSearchEntry(
      id: 'tab_cms_store',
      title: 'Website CMS — Store SKUs & Orders',
      breadcrumb: 'Infrastructure & Governance → Website CMS → Store & Cart',
      route: '/platform/website?tab=3',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.storefront_outlined,
      permission: 'platform.configuration.read',
      keywords: 'store shop cart checkout sku product keys orders',
    ),
    GlobalSearchEntry(
      id: 'tab_cms_services',
      title: 'Website CMS — Services & Industry Sectors',
      breadcrumb: 'Infrastructure & Governance → Website CMS → Services & Sectors',
      route: '/platform/website?tab=4',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.design_services_rounded,
      permission: 'platform.configuration.read',
      keywords: 'services industries portfolio sectors capabilities',
    ),
    GlobalSearchEntry(
      id: 'tab_cms_blogs',
      title: 'Website CMS — Blogs, Legal & FAQs',
      breadcrumb: 'Infrastructure & Governance → Website CMS → Blogs, Legal & FAQs',
      route: '/platform/website?tab=5',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.article_outlined,
      permission: 'platform.configuration.read',
      keywords: 'blogs articles privacy policy terms refund disclaimer faq',
    ),
    GlobalSearchEntry(
      id: 'tab_cms_bookings',
      title: 'Website CMS — Meeting Bookings',
      breadcrumb: 'Infrastructure & Governance → Website CMS → Meeting Bookings',
      route: '/platform/website?tab=6',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.calendar_month_rounded,
      permission: 'platform.configuration.read',
      keywords: 'book meeting demo appointments slots leads',
    ),
    GlobalSearchEntry(
      id: 'tab_cms_enquiries',
      title: 'Website CMS — Project Enquiries',
      breadcrumb: 'Infrastructure & Governance → Website CMS → Project Enquiries',
      route: '/platform/website?tab=7',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.rocket_launch_rounded,
      permission: 'platform.configuration.read',
      keywords: 'start a project enquiries rfq requirements proposals leads',
    ),
    GlobalSearchEntry(
      id: 'tab_cms_careers',
      title: 'Website CMS — Careers & Job Openings',
      breadcrumb: 'Infrastructure & Governance → Website CMS → Careers Control',
      route: '/platform/website?tab=8',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.work_outline_rounded,
      permission: 'platform.configuration.read',
      keywords: 'careers jobs openings applicants resume publish',
    ),
    GlobalSearchEntry(
      id: 'tab_cms_redirects',
      title: 'Website CMS — 301 Redirects & SEO',
      breadcrumb: 'Infrastructure & Governance → Website CMS → 301 Redirects',
      route: '/platform/website?tab=9',
      kind: 'Tab',
      category: 'Website & CMS',
      icon: Icons.alt_route_rounded,
      permission: 'platform.configuration.read',
      keywords: '301 redirects seo slugs canonical old.shamiit.com sitemap',
    ),

    // ── ANNOUNCEMENTS, NOTIFICATIONS, AUDIT ────────────────────────────────────
    GlobalSearchEntry(
      id: 'scr_announcements',
      title: 'Announcements & Broadcasts',
      breadcrumb: 'Infrastructure & Governance → Announcements',
      route: '/platform/announcements',
      kind: 'Screen',
      category: 'CRM & Support',
      icon: Icons.campaign_rounded,
      permission: 'platform.notifications.read',
      keywords: 'announcements broadcast circulars updates notices',
    ),
    GlobalSearchEntry(
      id: 'scr_alerts',
      title: 'Alerts & Notifications',
      breadcrumb: 'Infrastructure & Governance → Alerts & Notifications',
      route: '/platform/notifications',
      kind: 'Screen',
      category: 'CRM & Support',
      icon: Icons.notifications_active_rounded,
      permission: 'platform.notifications.read',
      keywords: 'alerts system notifications warnings push',
    ),
    GlobalSearchEntry(
      id: 'scr_audit',
      title: 'Security Audit Logs',
      breadcrumb: 'Infrastructure & Governance → Audit Logs',
      route: '/platform/audit-logs',
      kind: 'Screen',
      category: 'Users & Security',
      icon: Icons.policy_rounded,
      permission: 'platform.audit.read',
      keywords: 'audit logs trail forensic activity security events',
    ),

    // ── ACCOUNT, PROFILE & DISPLAY PREFERENCES ─────────────────────────────────
    GlobalSearchEntry(
      id: 'tab_prof_personal',
      title: 'My Profile — Personal Information',
      breadcrumb: 'Account → My Profile → Personal Information',
      route: '/platform/profile?tab=0',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.person_rounded,
      keywords: 'profile avatar name bio password two factor 2fa',
    ),
    GlobalSearchEntry(
      id: 'tab_prof_family',
      title: 'My Profile — Family & Guardian',
      breadcrumb: 'Account → My Profile → Family & Guardian',
      route: '/platform/profile?tab=1',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.family_restroom_rounded,
      keywords: 'family guardian emergency contact profile',
    ),
    GlobalSearchEntry(
      id: 'tab_prof_contact',
      title: 'My Profile — Contact Information',
      breadcrumb: 'Account → My Profile → Contact Information',
      route: '/platform/profile?tab=2',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.contact_mail_outlined,
      keywords: 'profile phone address email city country',
    ),
    GlobalSearchEntry(
      id: 'tab_prof_docs',
      title: 'My Profile — Documents & Records',
      breadcrumb: 'Account → My Profile → Documents & Records',
      route: '/platform/profile?tab=3',
      kind: 'Tab',
      category: 'Settings',
      icon: Icons.folder_shared_outlined,
      keywords: 'my documents profile uploads certificates records',
    ),
    GlobalSearchEntry(
      id: 'tab_prof_prefs',
      title: 'My Profile — Preferences, Zoom & Scrollbar',
      breadcrumb: 'Account → My Profile → Preferences',
      route: '/platform/profile?tab=4',
      kind: 'Setting',
      category: 'Settings',
      icon: Icons.tune_rounded,
      keywords: 'preferences appearance zoom scale 75% 100% horizontal scrollbar hide dark light theme primary color',
    ),
    GlobalSearchEntry(
      id: 'set_prof_zoom',
      title: 'Desktop Zoom Level Preference',
      breadcrumb: 'Account → My Profile → Preferences → Desktop Zoom',
      route: '/platform/profile?tab=4',
      kind: 'Setting',
      category: 'Settings',
      icon: Icons.zoom_in_rounded,
      keywords: 'zoom level scale desktop 75% 80% 90% 100% 110% 125% ui size',
    ),
    GlobalSearchEntry(
      id: 'set_prof_scrollbar',
      title: 'Hide Horizontal Scrollbar Preference',
      breadcrumb: 'Account → My Profile → Preferences → Hide Horizontal Scrollbar',
      route: '/platform/profile?tab=4',
      kind: 'Setting',
      category: 'Settings',
      icon: Icons.swap_horiz_rounded,
      keywords: 'horizontal scrollbar hide show toggle global appearance',
    ),
    GlobalSearchEntry(
      id: 'tab_prof_activity',
      title: 'My Profile — Activity Log & Sessions',
      breadcrumb: 'Account → My Profile → Activity Log',
      route: '/platform/profile?tab=5',
      kind: 'Tab',
      category: 'Users & Security',
      icon: Icons.history_rounded,
      keywords: 'login activity active sessions devices gdpr export sign out',
    ),
  ];
}

const List<String> _searchCategories = [
  'All',
  'Screens & Tabs',
  'Settings',
  'Partners & Orgs',
  'Users & Security',
  'Billing & Infra',
  'Website & CMS',
  'CRM & Support',
  'Live Records',
];

const String _recentPrefsKey = 'global_search_recent_v1';

/// Computes a fuzzy match score (>0 when every whitespace token matches).
int scoreGlobalSearchEntry(GlobalSearchEntry entry, String query) {
  final clean = query.trim().toLowerCase();
  if (clean.isEmpty) return 1;
  final tokens = clean.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  if (tokens.isEmpty) return 1;

  final t = entry.title.toLowerCase();
  final b = entry.breadcrumb.toLowerCase();
  final k = entry.keywords.toLowerCase();
  final r = entry.route.toLowerCase();
  final kind = entry.kind.toLowerCase();
  final combined = '$t $b $k $r $kind';

  int score = 0;
  for (final tok in tokens) {
    if (!combined.contains(tok)) return 0;
    if (t == tok) {
      score += 120;
    } else if (t.startsWith(tok)) {
      score += 90;
    } else if (t.contains(' $tok') || t.contains(tok)) {
      score += 65;
    } else if (b.contains(tok)) {
      score += 40;
    } else if (k.contains(tok)) {
      score += 25;
    } else {
      score += 12;
    }
  }
  if (t.contains(clean)) score += 60;
  return score;
}

/// Top Header interactive search trigger pill.
class TopHeaderGlobalSearchTrigger extends StatelessWidget {
  final VoidCallback onTap;
  final bool compact;

  const TopHeaderGlobalSearchTrigger({
    super.key,
    required this.onTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final borderCol = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final fillCol = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final useCompact = compact || (maxW.isFinite && maxW < 140);
        final showShortcutBadge = !useCompact && (!maxW.isFinite || maxW >= 200);
        final showCompactLabel = !maxW.isFinite || maxW >= 96;

        if (useCompact) {
          return Tooltip(
            message: 'Global Search (Ctrl+K)',
            child: InkWell(
              key: const Key('global_search_header_trigger'),
              onTap: onTap,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 36,
                padding: EdgeInsets.symmetric(horizontal: showCompactLabel ? 10 : 8),
                decoration: BoxDecoration(
                  color: fillCol,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: borderCol),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.search_rounded, size: 17, color: primary),
                    if (showCompactLabel) ...[
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Search',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('global_search_header_trigger'),
              onTap: onTap,
              borderRadius: BorderRadius.circular(11),
              child: Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: fillCol,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: borderCol),
                ),
                child: Row(
                  children: [
                    Icon(Icons.search_rounded, size: 17, color: primary),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Search screens, tabs, partners, domains, users, settings...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.dmSans(
                          fontSize: 12.5,
                          color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    if (showShortcutBadge) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1E293B) : Colors.white,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: borderCol),
                        ),
                        child: Text(
                          'Ctrl+K',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Opens the floating Global Command Search Palette dialog and navigates to the chosen destination.
Future<void> showGlobalSearchPalette({
  required BuildContext context,
  required PlatformAuthState authState,
  required void Function(String route) onNavigate,
  Future<List<GlobalSearchEntry>> Function(String query)? liveSearchFetcher,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close global search',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 140),
    pageBuilder: (dialogCtx, _, __) => _GlobalSearchPaletteDialog(
      authState: authState,
      onNavigate: onNavigate,
      liveSearchFetcher: liveSearchFetcher,
    ),
    transitionBuilder: (_, anim, __, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1.0).animate(curved),
          alignment: Alignment.topCenter,
          child: child,
        ),
      );
    },
  );
}

class _GlobalSearchPaletteDialog extends StatefulWidget {
  final PlatformAuthState authState;
  final void Function(String route) onNavigate;
  final Future<List<GlobalSearchEntry>> Function(String query)? liveSearchFetcher;

  const _GlobalSearchPaletteDialog({
    required this.authState,
    required this.onNavigate,
    this.liveSearchFetcher,
  });

  @override
  State<_GlobalSearchPaletteDialog> createState() =>
      _GlobalSearchPaletteDialogState();
}

class _GlobalSearchPaletteDialogState
    extends State<_GlobalSearchPaletteDialog> {
  final TextEditingController _ctrl = TextEditingController();
  final FocusNode _inputFocus = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();

  late final List<GlobalSearchEntry> _permittedCatalog;
  List<GlobalSearchEntry> _recentEntries = [];
  List<GlobalSearchEntry> _liveEntries = [];
  bool _loadingLive = false;
  int _liveSeq = 0;
  Timer? _debounce;
  String _selectedCategory = 'All';
  int _highlightedIndex = 0;

  bool _isEntryPermitted(String route, String? permission) {
    if (permission != null && !widget.authState.hasPermission(permission)) {
      return false;
    }
    final parsed = Uri.tryParse(route);
    if (parsed != null && parsed.path.startsWith('/platform')) {
      return widget.authState.canAccessPlatformRoute(
        parsed.path,
        queryParams: parsed.queryParameters,
      );
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    _permittedCatalog = buildGlobalSearchCatalog()
        .where((e) => _isEntryPermitted(e.route, e.permission))
        .toList();
    _loadRecent();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _inputFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    _inputFocus.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_recentPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final list = jsonDecode(raw);
      if (list is! List) return;
      final byRoute = <String, GlobalSearchEntry>{
        for (final e in _permittedCatalog) e.route: e,
      };
      final loaded = <GlobalSearchEntry>[];
      for (final item in list) {
        if (item is! Map) continue;
        final route = '${item['route'] ?? ''}'.trim();
        if (route.isEmpty) continue;
        if (byRoute.containsKey(route)) {
          loaded.add(byRoute[route]!);
        } else if (_isEntryPermitted(route, null)) {
          loaded.add(
            GlobalSearchEntry(
              id: '${item['id'] ?? route}',
              title: '${item['title'] ?? route}',
              breadcrumb: '${item['breadcrumb'] ?? route}',
              route: route,
              kind: '${item['kind'] ?? 'Recent'}',
              category: '${item['category'] ?? 'Live Records'}',
              icon: Icons.history_rounded,
            ),
          );
        }
      }
      if (mounted) setState(() => _recentEntries = loaded);
    } catch (_) {}
  }

  Future<void> _saveRecent(GlobalSearchEntry entry) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final next = [
        entry.toRecentJson(),
        ..._recentEntries
            .where((r) => r.route != entry.route)
            .take(5)
            .map((r) => r.toRecentJson()),
      ];
      await prefs.setString(_recentPrefsKey, jsonEncode(next));
    } catch (_) {}
  }

  void _onQueryChanged(String val) {
    setState(() {
      _highlightedIndex = 0;
    });
    _debounce?.cancel();
    final trimmed = val.trim();
    if (trimmed.length < 2) {
      if (_liveEntries.isNotEmpty || _loadingLive) {
        setState(() {
          _liveEntries = [];
          _loadingLive = false;
        });
      }
      return;
    }
    final seq = ++_liveSeq;
    setState(() => _loadingLive = true);
    _debounce = Timer(const Duration(milliseconds: 220), () async {
      final fetched = await _fetchLiveEntities(trimmed);
      if (!mounted || seq != _liveSeq) return;
      setState(() {
        _liveEntries = fetched;
        _loadingLive = false;
        _highlightedIndex = 0;
      });
    });
  }

  Future<List<GlobalSearchEntry>> _fetchLiveEntities(String q) async {
    if (widget.liveSearchFetcher != null) {
      return widget.liveSearchFetcher!(q);
    }
    try {
      final res = await ApiService().get(
        '/platform/global-search',
        query: {'q': q, 'limit': '5'},
        useCache: false,
      );
      if (res['success'] != true) return const [];
      final items = (res['data']?['items'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      return items
          .map((m) {
            final entityType = '${m['entity_type'] ?? ''}';
            return GlobalSearchEntry(
              id: 'live_${entityType}_${m['id']}',
              title: '${m['title'] ?? ''}',
              breadcrumb: '${m['subtitle'] ?? ''}'.trim().isNotEmpty
                  ? '${m['subtitle']}'
                  : '${m['route'] ?? ''}',
              route: '${m['route'] ?? '/platform/dashboard'}',
              kind: '${m['badge'] ?? 'Record'}',
              category: _mapEntityCategory(entityType),
              icon: _iconForEntity(entityType),
              status: m['status']?.toString(),
              isLiveEntity: true,
            );
          })
          .where((e) => _isEntryPermitted(e.route, null))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  String _mapEntityCategory(String entityType) {
    switch (entityType) {
      case 'partner':
      case 'domain':
        return 'Partners & Orgs';
      case 'organization':
      case 'central_identity':
      case 'platform_user':
        return 'Users & Security';
      case 'subscription_plan':
      case 'invoice':
      case 'payment_device':
      case 'payment_intent':
      case 'sms_device':
      case 'sms_sim':
        return 'Billing & Infra';
      case 'website_page':
      case 'website_product':
      case 'website_shop_item':
      case 'career_job':
        return 'Website & CMS';
      case 'ticket':
      case 'support_session':
      case 'contact_query':
        return 'CRM & Support';
      default:
        return 'Screens & Tabs';
    }
  }

  IconData _iconForEntity(String entityType) {
    switch (entityType) {
      case 'partner':
        return Icons.apartment_rounded;
      case 'domain':
        return Icons.language_rounded;
      case 'organization':
        return Icons.hub_rounded;
      case 'platform_user':
      case 'central_identity':
        return Icons.person_rounded;
      case 'ticket':
        return Icons.support_agent_rounded;
      case 'support_session':
        return Icons.admin_panel_settings_rounded;
      case 'subscription_plan':
      case 'invoice':
        return Icons.receipt_long_rounded;
      case 'payment_device':
      case 'payment_intent':
        return Icons.account_balance_wallet_rounded;
      case 'sms_device':
      case 'sms_sim':
        return Icons.sms_rounded;
      case 'work_item':
        return Icons.view_kanban_rounded;
      case 'contact_query':
        return Icons.contact_mail_rounded;
      case 'website_page':
      case 'website_product':
      case 'website_shop_item':
      case 'career_job':
        return Icons.web_rounded;
      default:
        return Icons.bolt_rounded;
    }
  }

  List<GlobalSearchEntry> get _filteredResults {
    final q = _ctrl.text.trim();
    if (q.isEmpty) {
      final base = _recentEntries.isNotEmpty
          ? [
              ..._recentEntries,
              ..._permittedCatalog.where(
                (c) => !_recentEntries.any((r) => r.route == c.route),
              ),
            ]
          : _permittedCatalog;
      if (_selectedCategory == 'All') return base.take(18).toList();
      if (_selectedCategory == 'Live Records') return const [];
      return base.where((e) => e.category == _selectedCategory).take(18).toList();
    }

    final navMatches = <(GlobalSearchEntry, int)>[];
    if (_selectedCategory != 'Live Records') {
      for (final entry in _permittedCatalog) {
        if (_selectedCategory != 'All' && entry.category != _selectedCategory) {
          continue;
        }
        final sc = scoreGlobalSearchEntry(entry, q);
        if (sc > 0) navMatches.add((entry, sc));
      }
      navMatches.sort((a, b) => b.$2.compareTo(a.$2));
    }

    final liveFiltered = _liveEntries.where((e) {
      if (_selectedCategory == 'All' || _selectedCategory == 'Live Records') {
        return true;
      }
      return e.category == _selectedCategory;
    }).toList();

    return [
      ...navMatches.take(16).map((x) => x.$1),
      ...liveFiltered,
    ];
  }

  void _selectEntry(GlobalSearchEntry entry) {
    _saveRecent(entry);
    Navigator.of(context).pop();
    widget.onNavigate(entry.route);
  }

  void _moveSelection(int delta, int count) {
    if (count <= 0) return;
    setState(() {
      _highlightedIndex = (_highlightedIndex + delta).clamp(0, count - 1);
    });
    if (_scrollCtrl.hasClients) {
      final targetOffset = (_highlightedIndex * 58.0).clamp(
        0.0,
        _scrollCtrl.position.maxScrollExtent,
      );
      _scrollCtrl.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final screen = MediaQuery.sizeOf(context);
    final isMobile = screen.width < 640;
    final results = _filteredResults;
    final safeIdx = results.isEmpty
        ? -1
        : _highlightedIndex.clamp(0, results.length - 1);

    final bg = isDark ? const Color(0xFF0B1120) : Colors.white;
    final borderCol = isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final muted = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            isMobile ? 10 : 24,
            isMobile ? 14 : 46,
            isMobile ? 10 : 24,
            16,
          ),
          child: Material(
            color: Colors.transparent,
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(LogicalKeyboardKey.escape): () =>
                    Navigator.of(context).pop(),
                const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                    _moveSelection(1, results.length),
                const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                    _moveSelection(-1, results.length),
                const SingleActivator(LogicalKeyboardKey.enter): () {
                  if (safeIdx >= 0 && safeIdx < results.length) {
                    _selectEntry(results[safeIdx]);
                  }
                },
              },
              child: Container(
                width: isMobile ? double.infinity : 740,
                constraints: BoxConstraints(
                  maxHeight: (screen.height - (isMobile ? 48 : 96)).clamp(280, 620),
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: borderCol, width: 1.2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.18),
                      blurRadius: 36,
                      offset: const Offset(0, 18),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // 1. Search Input Bar
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
                      child: Row(
                        children: [
                          Icon(Icons.search_rounded, size: 21, color: primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              key: const Key('global_search_dialog_input'),
                              controller: _ctrl,
                              focusNode: _inputFocus,
                              onChanged: _onQueryChanged,
                              onSubmitted: (_) {
                                if (safeIdx >= 0 && safeIdx < results.length) {
                                  _selectEntry(results[safeIdx]);
                                }
                              },
                              style: GoogleFonts.dmSans(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                              ),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(vertical: 6),
                                hintText:
                                    'Jump to any screen, tab, sub-tab, setting, partner, user, or domain...',
                                hintStyle: GoogleFonts.dmSans(fontSize: 14, color: muted),
                              ),
                            ),
                          ),
                          if (_loadingLive)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: primary,
                                ),
                              ),
                            ),
                          if (_ctrl.text.isNotEmpty)
                            IconButton(
                              tooltip: 'Clear query',
                              icon: Icon(Icons.backspace_outlined, size: 17, color: muted),
                              visualDensity: VisualDensity.compact,
                              onPressed: () {
                                _ctrl.clear();
                                _onQueryChanged('');
                                _inputFocus.requestFocus();
                              },
                            ),
                          TextButton(
                            onPressed: () => Navigator.of(context).pop(),
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(
                              'ESC',
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 2),
                          IconButton(
                            key: const Key('global_search_close_btn'),
                            tooltip: 'Close search (ESC)',
                            icon: Icon(Icons.close_rounded, size: 18, color: muted),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                    ),

                    // 2. Category Chips Bar
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                      decoration: BoxDecoration(
                        border: Border(bottom: BorderSide(color: borderCol)),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: _searchCategories.map((cat) {
                            final active = _selectedCategory == cat;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () => setState(() {
                                  _selectedCategory = cat;
                                  _highlightedIndex = 0;
                                }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: active
                                        ? primary.withValues(alpha: isDark ? 0.25 : 0.12)
                                        : (isDark
                                            ? const Color(0xFF111827)
                                            : const Color(0xFFF8FAFC)),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: active
                                          ? primary.withValues(alpha: 0.45)
                                          : borderCol,
                                    ),
                                  ),
                                  child: Text(
                                    cat,
                                    style: GoogleFonts.dmSans(
                                      fontSize: 11.5,
                                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                      color: active ? primary : muted,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),

                    // 3. Results List
                    Flexible(
                      child: results.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                  vertical: 38, horizontal: 20),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _loadingLive
                                        ? Icons.manage_search_rounded
                                        : Icons.search_off_rounded,
                                    size: 36,
                                    color: muted,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    _loadingLive
                                        ? 'Searching across SHAMIIT screens & live records...'
                                        : 'No matching screens, tabs, or live records for "${_ctrl.text.trim()}"',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.dmSans(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: isDark
                                          ? Colors.white70
                                          : const Color(0xFF334155),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Try keywords like "zoom", "webhooks", "redirects", "dpdp", "razorpay", or a partner name.',
                                    textAlign: TextAlign.center,
                                    style: GoogleFonts.dmSans(fontSize: 12, color: muted),
                                  ),
                                ],
                              ),
                            )
                          : ListView.builder(
                              controller: _scrollCtrl,
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                              itemCount: results.length,
                              itemBuilder: (ctx, idx) {
                                final item = results[idx];
                                final isHighlighted = idx == safeIdx;
                                final showSectionHeader = idx == 0 ||
                                    (results[idx - 1].isLiveEntity != item.isLiveEntity);

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (showSectionHeader)
                                      Padding(
                                        padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
                                        child: Text(
                                          item.isLiveEntity
                                              ? 'LIVE DATABASE RECORDS'
                                              : (_ctrl.text.trim().isEmpty &&
                                                      idx < _recentEntries.length
                                                  ? 'RECENT & QUICK JUMPS'
                                                  : 'SCREENS, TABS & SETTINGS'),
                                          style: GoogleFonts.dmSans(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 1.0,
                                            color: muted,
                                          ),
                                        ),
                                      ),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(11),
                                      onHover: (h) {
                                        if (h && _highlightedIndex != idx) {
                                          setState(() => _highlightedIndex = idx);
                                        }
                                      },
                                      onTap: () => _selectEntry(item),
                                      child: Container(
                                        margin: const EdgeInsets.only(bottom: 2),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 10, vertical: 9),
                                        decoration: BoxDecoration(
                                          color: isHighlighted
                                              ? primary.withValues(
                                                  alpha: isDark ? 0.2 : 0.09)
                                              : Colors.transparent,
                                          borderRadius: BorderRadius.circular(11),
                                          border: isHighlighted
                                              ? Border.all(
                                                  color: primary.withValues(alpha: 0.35))
                                              : Border.all(color: Colors.transparent),
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 34,
                                              height: 34,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: isHighlighted
                                                    ? primary.withValues(alpha: 0.16)
                                                    : (isDark
                                                        ? const Color(0xFF111827)
                                                        : const Color(0xFFF1F5F9)),
                                                borderRadius: BorderRadius.circular(9),
                                              ),
                                              child: Icon(
                                                item.icon,
                                                size: 17,
                                                color: isHighlighted ? primary : muted,
                                              ),
                                            ),
                                            const SizedBox(width: 11),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  _HighlightedMatchText(
                                                    text: item.title,
                                                    query: _ctrl.text.trim(),
                                                    baseStyle: GoogleFonts.dmSans(
                                                      fontSize: 13.5,
                                                      fontWeight: FontWeight.w700,
                                                      color: isDark
                                                          ? Colors.white
                                                          : const Color(0xFF0F172A),
                                                    ),
                                                    highlightColor: primary,
                                                  ),
                                                  const SizedBox(height: 1),
                                                  Text(
                                                    item.breadcrumb,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: GoogleFonts.dmSans(
                                                      fontSize: 11.5,
                                                      color: muted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 8, vertical: 3),
                                              decoration: BoxDecoration(
                                                color: item.isLiveEntity
                                                    ? const Color(0xFF06B6D4)
                                                        .withValues(alpha: 0.14)
                                                    : primary.withValues(alpha: 0.11),
                                                borderRadius: BorderRadius.circular(7),
                                              ),
                                              child: Text(
                                                item.kind,
                                                style: GoogleFonts.dmSans(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: item.isLiveEntity
                                                      ? const Color(0xFF0891B2)
                                                      : primary,
                                                ),
                                              ),
                                            ),
                                            if (!isMobile && isHighlighted) ...[
                                              const SizedBox(width: 6),
                                              Icon(
                                                Icons.keyboard_return_rounded,
                                                size: 15,
                                                color: primary,
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                    ),

                    // 4. Footer Shortcut Hints
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF090E1A)
                            : const Color(0xFFF8FAFC),
                        borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(18)),
                        border: Border(top: BorderSide(color: borderCol)),
                      ),
                      child: Row(
                        children: [
                          if (!isMobile) ...[
                            _hintChip('↑↓', 'Navigate', isDark, borderCol, muted),
                            const SizedBox(width: 10),
                            _hintChip('↵', 'Jump', isDark, borderCol, muted),
                            const SizedBox(width: 10),
                            _hintChip('Esc', 'Close', isDark, borderCol, muted),
                          ],
                          const Spacer(),
                          Text(
                            '${results.length} result${results.length == 1 ? '' : 's'}',
                            style: GoogleFonts.dmSans(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _hintChip(
    String keyLabel,
    String desc,
    bool isDark,
    Color borderCol,
    Color muted,
  ) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: borderCol),
          ),
          child: Text(
            keyLabel,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(desc, style: GoogleFonts.dmSans(fontSize: 11, color: muted)),
      ],
    );
  }
}

class _HighlightedMatchText extends StatelessWidget {
  final String text;
  final String query;
  final TextStyle baseStyle;
  final Color highlightColor;

  const _HighlightedMatchText({
    required this.text,
    required this.query,
    required this.baseStyle,
    required this.highlightColor,
  });

  @override
  Widget build(BuildContext context) {
    if (query.isEmpty) {
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: baseStyle);
    }
    final tokens = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isEmpty) {
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: baseStyle);
    }
    final lower = text.toLowerCase();
    int? bestStart;
    int bestLen = 0;
    for (final tok in tokens) {
      final idx = lower.indexOf(tok);
      if (idx >= 0 && (bestStart == null || idx < bestStart)) {
        bestStart = idx;
        bestLen = tok.length;
      }
    }
    if (bestStart == null) {
      return Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: baseStyle);
    }
    return RichText(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: baseStyle,
        children: [
          if (bestStart > 0) TextSpan(text: text.substring(0, bestStart)),
          TextSpan(
            text: text.substring(bestStart, bestStart + bestLen),
            style: baseStyle.copyWith(
              color: highlightColor,
              backgroundColor: highlightColor.withValues(alpha: 0.14),
            ),
          ),
          if (bestStart + bestLen < text.length)
            TextSpan(text: text.substring(bestStart + bestLen)),
        ],
      ),
    );
  }
}

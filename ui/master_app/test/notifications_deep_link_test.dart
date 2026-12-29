import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shamiit_core/shamiit_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues({});
  });

  group('NotificationDeepLinkResolver across Master & Portal routes', () {
    test('Resolves every major notification type to exact deep link', () {
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'platform_work_item',
          referenceId: 'work-123',
          portalPrefix: '/platform',
        ),
        '/platform/work/board?item_id=work-123',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'work_approval',
          referenceId: 'work-99',
          portalPrefix: '/admin',
        ),
        '/admin/work?item_id=work-99',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'schedule',
          referenceId: 'ev-456',
          portalPrefix: '/platform',
        ),
        '/platform/calendar?event_id=ev-456',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'direct_message',
          referenceId: 'chat-7',
          portalPrefix: '/platform',
        ),
        '/platform/messages?chat_id=chat-7',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'leave_application',
          referenceId: 'lv-1',
          portalPrefix: '/admin',
        ),
        '/admin/attendance?tab=2&leave_id=lv-1',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'document_approval',
          referenceId: 'doc-9',
          portalPrefix: '/admin',
        ),
        '/admin/documents?doc_id=doc-9',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'space_booking',
          referenceId: 'bk-2',
          portalPrefix: '/admin',
        ),
        '/admin/space-booking?booking_id=bk-2',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'it_support_ticket',
          referenceId: 'tk-4',
          portalPrefix: '/platform',
        ),
        '/platform/tickets?ticket_id=tk-4',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'infra_alert',
          type: 'server_health',
          portalPrefix: '/platform',
        ),
        '/platform/infra',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'partner_domain',
          type: 'domain_ssl',
          portalPrefix: '/platform',
        ),
        '/platform/domains',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'partner_invoice',
          referenceId: 'inv-42',
          portalPrefix: '/platform',
        ),
        '/platform/subscriptions?invoice_id=inv-42',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'breach_incident',
          portalPrefix: '/platform',
        ),
        '/platform/compliance',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'data_deletion_request',
          portalPrefix: '/platform',
        ),
        '/platform/data-management/deletions',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'platform_vault_secret',
          portalPrefix: '/platform',
        ),
        '/platform/vault',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'work_dependency',
          referenceId: 'w-dep-7',
          portalPrefix: '/platform',
        ),
        '/platform/work/board?item_id=w-dep-7',
      );
      expect(
        NotificationDeepLinkResolver.resolve(
          referenceType: 'shop_order',
          portalPrefix: '/platform',
        ),
        '/platform/website?tab=3',
      );
      // Cross-portal adaptation when /admin/work is clicked from /platform
      expect(
        NotificationDeepLinkResolver.resolve(
          actionUrl: '/admin/work?item_id=abc',
          portalPrefix: '/platform',
        ),
        '/platform/work/board?item_id=abc',
      );
    });
  });

  group('TopBarNotificationPopoverButton deep-link click behavior', () {
    testWidgets('Clicking a notification item calls onAlertTap with resolved route', (tester) async {
      TopBarAlertItem? tapped;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: TopBarNotificationPopoverButton(
                unreadCount: 1,
                portalPrefix: '/platform',
                alerts: const [
                  TopBarAlertItem(
                    id: 'n1',
                    title: 'Urgent Lead Assigned',
                    subtitle: 'Client requested product demo',
                    severity: 'high',
                    isRead: false,
                    referenceType: 'platform_work_item',
                    referenceId: 'wid-888',
                  ),
                ],
                onAlertTap: (alert) {
                  tapped = alert;
                },
                onOpenAll: (_) {},
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.notifications_active_rounded));
      await tester.pumpAndSettle();

      expect(find.text('Urgent Lead Assigned'), findsOneWidget);
      expect(find.text('/platform/work/board?item_id=wid-888'), findsOneWidget);
      await tester.tap(find.text('Urgent Lead Assigned'));
      await tester.pumpAndSettle();

      expect(tapped, isNotNull);
      expect(tapped!.id, 'n1');
      expect(tapped!.resolvedRoute('/platform'), '/platform/work/board?item_id=wid-888');
    });

    testWidgets('InAppNotificationOverlay mounts with broadcast filter and sound toggle', (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: InAppNotificationOverlay(
              userId: 'plat-1',
              userRole: 'platform',
              instituteId: 'inst-1',
              partnerId: 'part-1',
              playSound: false,
              child: Scaffold(body: Text('Master Overlay')),
            ),
          ),
        ),
      );
      expect(find.text('Master Overlay'), findsOneWidget);
    });

    testWidgets('CalendarNotifier.focusSchedule jumps date, enables calendar pill, and preserves target', (tester) async {
      final evDate = DateTime(2026, 12, 25, 19, 36);
      final target = ScheduleModel(
        id: '01904452-6c65-4c57-8842-2e3f1bc725c4',
        instituteId: 'inst-1',
        calendarId: 'cal-king',
        title: 'Platform Schedule',
        description: 'Demo review',
        scheduleType: 'operations',
        category: 'Operations',
        color: const Color(0xFF10B981),
        priority: 'normal',
        status: 'scheduled',
        startTime: evDate,
        endTime: evDate.add(const Duration(hours: 1)),
      );
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(calendarProvider.notifier).focusSchedule(target);
      final st = container.read(calendarProvider);
      expect(st.selectedDate, DateTime(evDate.year, evDate.month, evDate.day));
      expect(st.activeFilterPills.contains('cal-king'), isTrue);
      expect(st.schedules.any((s) => s.id == target.id), isTrue);

      const att = AttendanceManagementScreen(initialTab: 2, initialLeaveId: 'lv-101');
      const ann = AnnouncementsScreen(initialNoticeId: 'not-101');
      expect(att.initialLeaveId, 'lv-101');
      expect(ann.initialNoticeId, 'not-101');
    });
  });
}

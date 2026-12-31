import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/providers/messaging_provider.dart';
import 'package:shamiit_core/providers/permission_provider.dart';
import 'package:shamiit_core/screens/live_meetings/whiteboard/models/whiteboard_models.dart';
import 'package:shamiit_core/screens/live_meetings/whiteboard/providers/whiteboard_provider.dart';
import 'package:shamiit_core/screens/live_meetings/whiteboard/widgets/whiteboard_dialogs.dart';
import 'package:shamiit_core/screens/live_meetings/whiteboard/widgets/whiteboard_workspace.dart';
import 'package:shamiit_core/screens/work_management/models/work_models.dart';
import 'package:shamiit_core/screens/work_management/utils/work_filter_helper.dart';
import 'package:shamiit_core/screens/work_management/widgets/board/work_item_card.dart';
import 'package:shamiit_core/screens/work_management/widgets/dialogs/create_edit_work_item_dialog.dart';
import 'package:shamiit_core/services/api_service.dart';

class _FakeWbNotifier extends WhiteboardNotifier {
  _FakeWbNotifier(WhiteboardState initial) : super() {
    state = initial;
  }

  @override
  Future<void> initializeForSession(
    String? sessionId, {
    String? defaultTitle,
    String? defaultTemplate,
  }) async {}

  @override
  Future<void> initializeStandalone({
    String? defaultTitle,
    String? defaultTemplate = 'blank',
  }) async {}

  @override
  Future<Map<String, dynamic>> fetchShareOrgMembers({
    String query = '',
    String? department,
    String? role,
    int limit = 150,
  }) async {
    return {
      'roles': [
        {'code': 'PLATFORM_OWNER', 'name': 'Platform Owner'},
        {'code': 'PLATFORM_SUPER_ADMIN', 'name': 'Platform Super Admin'},
      ],
      'departments': ['Engineering', 'Operations'],
      'members': [
        {
          'id': 'u-1',
          'full_name': 'Saksham Sharma',
          'email': 'saksham@shamiit.com',
          'role': 'platform_super_admin',
          'role_name': 'Platform Super Admin',
          'department': 'Engineering',
        },
      ],
    };
  }

  @override
  Future<List<Map<String, dynamic>>> searchShareUsers({
    String query = '',
    String roleFilter = 'all',
    int limit = 60,
  }) async =>
      [];

  @override
  Future<List<WhiteboardShareItem>> listBoardShares([String? whiteboardId]) async => [];
}

class _FakePermNotifier extends PermissionNotifier {
  _FakePermNotifier(PermissionState s) {
    state = s;
  }
  @override
  Future<void> loadMyPermissions({bool forceRefresh = false}) async {}
}

void main() {
  tearDown(() {
    ApiService.isPlatformMode = false;
    ApiService.platformUser = null;
  });

  group('SHAMIIT 6-Bug Fixes Widget & Logic Tests', () {
    testWidgets('WorkItemCard renders "No due date" without dummy date and shows real date accurately', (tester) async {
      final noDateItem = WorkItemModel(
        id: '1',
        itemNumber: 'PLAT-001',
        title: 'Task without date',
        description: '',
        workType: 'TASK',
        priority: 'MEDIUM',
        status: 'NEW',
        category: 'General',
        dueDate: null,
        dueDateFmt: null,
        isOverdue: false,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkItemCard(item: noDateItem, onTap: () {}),
          ),
        ),
      );
      expect(find.text('No due date'), findsOneWidget);
      expect(find.textContaining('Dec 28'), findsNothing);

      final futureDate = DateTime.now().toUtc().add(const Duration(days: 5)).toIso8601String().substring(0, 10);
      final futureItem = WorkItemModel(
        id: '2',
        itemNumber: 'PLAT-002',
        title: 'Future due task',
        description: '',
        workType: 'TASK',
        priority: 'HIGH',
        status: 'ACTIVE',
        category: 'General',
        dueDate: futureDate,
        dueDateFmt: null,
        isOverdue: true, // Even if stale server flag said true, future calendar date clears red overdue
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkItemCard(item: futureItem, onTap: () {}),
          ),
        ),
      );
      expect(find.textContaining('Due:'), findsOneWidget);
      expect(find.text('No due date'), findsNothing);
    });

    test('WorkFilterHelper collects tags cleanly and matches items case-insensitively', () {
      final items = [
        const WorkItemModel(
          id: '1',
          itemNumber: 'PLAT-1',
          title: 'One',
          description: '',
          workType: 'TASK',
          priority: 'MEDIUM',
          status: 'NEW',
          category: 'General',
          labels: ['Release', 'UrgentFix'],
        ),
        const WorkItemModel(
          id: '2',
          itemNumber: 'PLAT-2',
          title: 'Two',
          description: '',
          workType: 'BUG',
          priority: 'HIGH',
          status: 'ACTIVE',
          category: 'General',
          labels: ['Backend'],
        ),
      ];
      final tags = WorkFilterHelper.collectTagOptions(items);
      expect(tags, ['All', 'Backend', 'Release', 'UrgentFix']);
      expect(WorkFilterHelper.matchesTagFilter(items[0], 'release'), isTrue);
      expect(WorkFilterHelper.matchesTagFilter(items[1], 'release'), isFalse);
    });

    testWidgets('CreateEditWorkItemDialog locks XP in Edit mode and supports Checklist builder', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      const existing = WorkItemModel(
        id: 'item-1',
        itemNumber: 'PLAT-10',
        title: 'Editable Task',
        description: 'Desc',
        workType: 'TASK',
        priority: 'MEDIUM',
        status: 'NEW',
        category: 'General',
        xpReward: 75,
        checklists: [WorkChecklistModel(id: 'c-1', title: 'Initial Step', isCompleted: false)],
      );

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: CreateEditWorkItemDialog(existingItem: existing),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Leaderboard XP Reward (Locked after creation)'), findsOneWidget);
      expect(find.text('Create-only'), findsOneWidget);
      expect(find.text('Checklist Items (1)'), findsOneWidget);
      expect(find.text('Initial Step'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, 'Add a checklist step...'), 'Second Step');
      await tester.ensureVisible(find.text('Add'));
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(find.text('Checklist Items (2)'), findsOneWidget);
      expect(find.text('Second Step'), findsOneWidget);
    });

    testWidgets('Master WhiteboardShareDialog hides Class & Sections and renders Role & Department', (tester) async {
      ApiService.isPlatformMode = true;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            whiteboardProvider.overrideWith((ref) => _FakeWbNotifier(const WhiteboardState())),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: WhiteboardShareDialog(whiteboardId: 'wb-1', boardTitle: 'Corp Board'),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Role & Department'), findsOneWidget);
      expect(find.text('Class & Sections'), findsNothing);
    });

    testWidgets('WhiteboardWorkspace shows All Boards & hides Share button when permission absent', (tester) async {
      ApiService.isPlatformMode = true;
      ApiService.platformUser = {
        'id': 'u-support',
        'role': 'platform_support',
        'permissions': ['platform.meetings.read', 'platform.meetings.crud.read'],
      };
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final wbState = WhiteboardState(
        isLoading: false,
        document: WhiteboardDocument(
          id: 'wb-1',
          title: 'Private Corp Board',
          pages: const [
            WhiteboardPage(
              id: 'p-1',
              whiteboardId: 'wb-1',
              title: 'Page 1',
              pageOrder: 1,
            ),
          ],
          myPermission: const WhiteboardPermissionInfo(
            allowed: true,
            permission: 'OWNER',
            canManagePermissions: true,
            canShare: false,
          ),
        ),
        sessionBoards: const [
          {
            'id': 'wb-1',
            'title': 'Private Corp Board',
            'visibility': 'private',
            'is_owner': true,
            'is_shared': false,
            'can_share': false,
          },
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            whiteboardProvider.overrideWith((ref) => _FakeWbNotifier(wbState)),
            permissionProvider.overrideWith((ref) => _FakePermNotifier(const PermissionState(isLoaded: true))),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: WhiteboardWorkspace(isOfflineTab: true, isTabActive: true),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('All Boards (1)'), findsOneWidget);
      expect(find.textContaining('History'), findsNothing);
      expect(find.text('Share'), findsNothing);
    });

    test('WhiteboardPermissionInfo parses can_share field accurately', () {
      final canShare = WhiteboardPermissionInfo.fromJson({
        'allowed': true,
        'permission': 'OWNER',
        'can_manage_permissions': true,
        'can_share': true,
      });
      final noShare = WhiteboardPermissionInfo.fromJson({
        'allowed': true,
        'permission': 'VIEW',
        'can_manage_permissions': false,
        'can_share': false,
      });
      expect(canShare.canShare, isTrue);
      expect(noShare.canShare, isFalse);
    });

    test('Messaging models preserve replyToId for click-to-scroll target lookup', () {
      final orig = MessageItem.fromJson({
        'id': 'msg-orig-1',
        'sender_id': 'u-1',
        'content': 'Original message target',
        'created_at': '2026-12-30T10:00:00Z',
      });
      final reply = MessageItem.fromJson({
        'id': 'msg-reply-1',
        'sender_id': 'u-2',
        'content': 'Replying here',
        'reply_to_id': orig.id,
        'created_at': '2026-12-30T10:01:00Z',
      });
      expect(reply.replyToId, orig.id);
    });
  });
}

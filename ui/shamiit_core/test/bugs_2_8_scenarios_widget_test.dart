import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/screens/calendar/models/calendar_models.dart';
import 'package:shamiit_core/screens/calendar/providers/calendar_provider.dart';
import 'package:shamiit_core/screens/calendar/widgets/calendar_right_panel.dart';
import 'package:shamiit_core/screens/work_management/models/work_models.dart';
import 'package:shamiit_core/screens/work_management/providers/work_management_provider.dart';
import 'package:shamiit_core/screens/work_management/services/work_api_service.dart';
import 'package:shamiit_core/utils/date_formatter.dart';

class _StubBacklogApi extends WorkApiService {
  String? lastEpicId;

  @override
  Future<Map<String, dynamic>> getBacklogTree({
    String? boardId,
    String? epicId,
    String? search,
    String type = 'All',
    String? assigneeId,
    int page = 1,
    int pageSize = 200,
    bool forceRefresh = false,
  }) async {
    lastEpicId = epicId;
    final epic = BacklogEpicModel(
      id: 'epic-1',
      itemNumber: 'PLAT-58803',
      title: 'Test Epic',
      count: 2,
    );
    final items = epicId == 'epic-empty'
        ? <WorkItemModel>[]
        : [
            WorkItemModel(
              id: 'item-1',
              itemNumber: 'PLAT-101',
              title: 'Child Task',
              workType: 'TASK',
              status: 'NEW',
              priority: 'MEDIUM',
              parentId: 'epic-1',
            ),
          ];
    return {
      'epics': [epic],
      'items': items,
      'total_items': items.length,
      'kpis': {'total_backlog': items.length, 'epics': 1, 'stories': 0, 'tasks': items.length, 'bugs': 0},
    };
  }
}

class _StaticCalendarNotifier extends CalendarNotifier {
  _StaticCalendarNotifier(CalendarState initialState) : super() {
    state = initialState;
  }

  @override
  Future<void> loadAll() async {}

  @override
  Future<void> fetchSchedules() async {}
}

void main() {
  test('WorkBacklogNotifier.loadBacklog(clearEpic: true) clears sticky Epic filter', () async {
    final stubApi = _StubBacklogApi();
    final notifier = WorkBacklogNotifier(null, stubApi);
    await Future<void>.delayed(Duration.zero);

    await notifier.loadBacklog(epicId: 'epic-empty', forceRefresh: true);
    expect(notifier.state.currentEpicId, 'epic-empty');
    expect(notifier.state.stories, isEmpty);

    await notifier.loadBacklog(clearEpic: true, forceRefresh: true);
    expect(stubApi.lastEpicId, isNull);
    expect(notifier.state.currentEpicId, isNull);
    expect(notifier.state.selectedEpic, isNull);
    expect(notifier.state.stories.length, 1);
  });

  testWidgets('CalendarRightPanel My Schedule keeps all categories visible when one is selected', (tester) async {
    final now = DateFormatter.wallNowInConfig();
    final schedOps = ScheduleModel(
      id: 's-ops',
      instituteId: 'inst-1',
      calendarId: 'cal-1',
      title: 'Ops Sync',
      scheduleType: 'Operations',
      category: 'Operations',
      startTime: now.subtract(const Duration(minutes: 30)),
      endTime: now.add(const Duration(minutes: 30)),
      priority: 'medium',
      status: 'confirmed',
    );
    final schedMeet = ScheduleModel(
      id: 's-meet',
      instituteId: 'inst-1',
      calendarId: 'cal-1',
      title: 'Team Standup',
      scheduleType: 'Meeting',
      category: 'Meeting',
      startTime: now.add(const Duration(hours: 1)),
      endTime: now.add(const Duration(hours: 2)),
      priority: 'high',
      status: 'confirmed',
    );

    final initState = CalendarState(
      selectedDate: now,
      viewMode: CalendarViewMode.week,
      calendars: [CalendarModel(id: 'cal-1', instituteId: 'inst-1', name: 'Main', color: Colors.blue)],
      activeFilterPills: const {'cal-1'},
      summary: CalendarSummaryModel(),
      rawSchedules: [schedOps, schedMeet],
      schedules: [schedOps],
      selectedCategory: 'Operations',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          calendarProvider.overrideWith((_) => _StaticCalendarNotifier(initState)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 340,
              height: 800,
              child: CalendarRightPanelWidget(
                onOpenCreate: ({String? scheduleType}) {},
                onSelectSchedule: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Operations'), findsOneWidget);
    expect(find.text('Meeting'), findsOneWidget);
  });
}

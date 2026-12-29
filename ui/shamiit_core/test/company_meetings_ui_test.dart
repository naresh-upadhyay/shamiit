import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/screens/live_meetings/models/live_meeting_models.dart';
import 'package:shamiit_core/screens/live_meetings/providers/live_meeting_management_provider.dart';
import 'package:shamiit_core/screens/live_meetings/services/live_meeting_api_service.dart';
import 'package:shamiit_core/screens/live_meetings/tabs/join_and_conduct_tab.dart';
import 'package:shamiit_core/screens/live_meetings/utils/live_meeting_theme.dart';
import 'package:shamiit_core/services/api_service.dart';

class _FakeLiveClassNotifier extends LiveClassNotifier {
  _FakeLiveClassNotifier(LiveClassState initialState)
      : super(LiveClassApiService()) {
    state = initialState;
  }

  @override
  Future<void> loadInitialData({bool force = false}) async {}

  @override
  Future<void> refreshMyClasses() async {}
}

void main() {
  tearDown(() {
    ApiService.isPlatformMode = false;
    ApiService.platformUser = null;
  });

  test('LiveClassTheme detects corporate HQ and Partner portals vs schools', () {
    ApiService.isPlatformMode = false;
    ApiService.platformUser = null;
    expect(LiveClassTheme.isCorporateWorkspace(), isFalse);

    ApiService.isPlatformMode = true;
    expect(LiveClassTheme.isCorporateWorkspace(), isTrue);

    ApiService.isPlatformMode = false;
    expect(
      LiveClassTheme.isCorporateWorkspace({'portal_scope': 'partner', 'partner_id': 'p-1'}),
      isTrue,
    );
    expect(
      LiveClassTheme.isCorporateWorkspace({'org_type': 'PARTNER'}),
      isTrue,
    );
    expect(
      LiveClassTheme.isCorporateWorkspace({'org_type': 'INSTITUTE', 'role': 'teacher'}),
      isFalse,
    );
  });

  test('LiveClassModels use zero & corporate-safe defaults instead of fake metrics/school jargon', () {
    final dash = MyClassesDashboardData.fromJson({});
    expect(dash.myClassesToday, 0);
    expect(dash.ongoingLive, 0);
    expect(dash.upcoming, 0);
    expect(dash.completed, 0);
    expect(dash.totalStudents, 0);
    expect(dash.teachingDurationToday, '0 h 0 min');
    expect(dash.teachingSummary.totalStudents, 0);
    expect(dash.teachingSummary.avgParticipationPct, 0.0);

    final att = AttendanceDashboardData.fromJson({});
    expect(att.totalSessions, 0);
    expect(att.totalParticipants, 0);
    expect(att.presentCount, 0);

    final item = MyClassItem.fromJson({});
    expect(item.classSection, isNot(contains('Class 10')));
    expect(item.subjectName, isNot(contains('Mathematics')));
    expect(item.topic, isNot(contains('Quadratic')));
    expect(item.roomCode, isNot(contains('10A-MATH')));

    final details = MyClassDetails.fromJson({});
    expect(details.classSection, isNot(contains('Class 10')));
    expect(details.subject, isNot(contains('Mathematics')));
    expect(details.meetingCode, isNot(contains('10A-MATH')));
  });

  testWidgets('JoinAndConductTab empty corporate refresh state shows zero participants & company headers', (tester) async {
    ApiService.isPlatformMode = true;
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final fakeState = LiveClassState(
      isLoading: false,
      myClassesDashboard: MyClassesDashboardData.fromJson({}),
      myClassesList: const [],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          liveClassManagementProvider.overrideWith(
            (_) => _FakeLiveClassNotifier(fakeState),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: JoinAndConductTab()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('43'), findsNothing);
    expect(find.text('Class Details'), findsNothing);
    expect(find.text('Students'), findsNothing);
    expect(find.text('Class 9 - B : Science'), findsNothing);
    expect(find.text('Category'), findsOneWidget);
    expect(find.text('Meeting Title'), findsOneWidget);
    expect(find.text('Participants'), findsWidgets);
    expect(find.text('No meetings scheduled'), findsOneWidget);
    expect(find.text('No Meeting Selected'), findsOneWidget);

    await tester.tap(find.text('Live Conference Room'));
    await tester.pumpAndSettle();

    expect(find.text('Class 9 - B : Science'), findsNothing);
    expect(find.text('Meeting Controls'), findsOneWidget);
    expect(find.text('Current Meeting Info'), findsOneWidget);
    expect(find.text('No upcoming meetings scheduled.'), findsOneWidget);
  });
}

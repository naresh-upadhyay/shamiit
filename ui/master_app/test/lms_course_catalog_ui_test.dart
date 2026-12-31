import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';

class _LmsCatalogHttpOverrides extends HttpOverrides {
  static final List<Uri> requests = [];

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _LmsFakeHttpClient();
}

class _LmsFakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _LmsFakeRequest(method, url);

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LmsFakeRequest implements HttpClientRequest {
  @override
  final String method;
  final Uri url;
  final _LmsFakeHeaders _headers = _LmsFakeHeaders();

  _LmsFakeRequest(this.method, this.url);

  @override
  Encoding encoding = utf8;

  @override
  HttpHeaders get headers => _headers;

  @override
  void add(List<int> data) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {}

  @override
  void write(Object? object) {}

  @override
  Future<HttpClientResponse> close() async {
    if (url.host != 'localhost' && url.host != '127.0.0.1') {
      return _LmsFakeResponse(404, '');
    }
    _LmsCatalogHttpOverrides.requests.add(url);
    final p = url.path;

    if (p.endsWith('/lms/context')) {
      return _LmsFakeResponse(
        200,
        jsonEncode({
          'success': true,
          'data': {
            'full_name': 'Naresh Upadhyay',
            'role': 'platform_owner',
            'department': 'Executive Leadership',
            'section_name': 'Core',
            'xp': {
              'current_xp': 350,
              'next_level_xp': 1000,
              'level_number': 1,
              'learning_streak': 1,
              'xp_this_week': 50,
            },
            'learning_progress': {
              'overall_pct': 50,
              'in_progress_count': 1,
              'total_available': 15,
              'daily_goal_target': 1,
              'daily_goal_done': 0,
            },
          },
        }),
      );
    }

    if (p.endsWith('/lms/filters')) {
      return _LmsFakeResponse(
        200,
        jsonEncode({
          'success': true,
          'data': {
            'categories': [
              {'code': 'GENERAL', 'label': 'General'},
              {'code': 'COMPLIANCE', 'label': 'Compliance'},
            ],
            'lesson_types': [
              {'code': 'video', 'label': 'Video'},
              {'code': 'text', 'label': 'Reading'},
            ],
            'levels': [
              {'code': 'basic', 'label': 'Basic', 'description': 'Build core understanding'},
              {'code': 'hard', 'label': 'Hard', 'description': 'Solve challenging scenarios'},
            ],
            'languages': [
              {'code': 'en', 'label': 'English'},
              {'code': 'hi', 'label': 'Hindi'},
            ],
            'classes': [
              {'id': 'dept-1', 'name': 'Operations'},
            ],
            'sections': [
              {'id': 'team-1', 'class_id': 'dept-1', 'name': 'Core'},
            ],
          },
        }),
      );
    }

    if (p.endsWith('/lms/discover')) {
      final page = int.tryParse(url.queryParameters['page'] ?? '1') ?? 1;
      final pageSize = int.tryParse(url.queryParameters['page_size'] ?? '12') ?? 12;
      final q = (url.queryParameters['search'] ?? '').toLowerCase();
      final diff = (url.queryParameters['difficulty'] ?? '').toLowerCase();

      final allCourses = List.generate(15, (idx) {
        final n = idx + 1;
        return {
          'id': 'crs-$n',
          'course_id': 'crs-$n',
          'title': n == 2 ? 'POSH Training Essentials' : 'Course $n: Enterprise Handbook',
          'description': 'Module $n operational excellence guide.',
          'subject_name': n.isEven ? 'Compliance' : 'General',
          'difficulty_level': n == 2 ? 'hard' : 'basic',
          'lesson_count': 2,
          'estimated_duration_minutes': 60,
          'xp_reward': 250,
          'completion_pct': n == 2 ? 100 : 0,
          'is_bookmarked': false,
          'teacher_name': 'Naresh Upadhyay',
          'item_kind': 'course',
          'content_type': 'Course',
          'thumbnail_url': '',
        };
      });

      var filtered = allCourses.where((c) {
        if (q.isNotEmpty &&
            !c['title'].toString().toLowerCase().contains(q) &&
            !c['description'].toString().toLowerCase().contains(q)) {
          return false;
        }
        if (diff.isNotEmpty && c['difficulty_level'].toString() != diff) {
          return false;
        }
        return true;
      }).toList();

      final total = filtered.length;
      final start = (page - 1) * pageSize;
      final end = (start + pageSize).clamp(0, total);
      final slice = start < total ? filtered.sublist(start, end) : <Map<String, dynamic>>[];

      return _LmsFakeResponse(
        200,
        jsonEncode({
          'success': true,
          'data': {
            'featured_courses': [allCourses.first],
            'subjects': [
              {'id': 'sub-gen', 'name': 'General', 'count': 8},
              {'id': 'sub-cmp', 'name': 'Compliance', 'count': 7},
            ],
            'tab_counts': {
              'all': total,
              'in_progress': 0,
              'completed': total == 15 ? 1 : 0,
              'bookmarked': 0,
              'lessons': 30,
              'practice': 0,
              'learning_materials': 0,
            },
            'items': slice,
            'total_count': total,
            'page': page,
            'has_more': end < total,
          },
        }),
      );
    }

    return _LmsFakeResponse(200, jsonEncode({'success': true, 'data': {}}));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LmsFakeHeaders implements HttpHeaders {
  final Map<String, List<String>> _map = {};

  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    _map[name.toLowerCase()] = [value.toString()];
  }

  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    _map.putIfAbsent(name.toLowerCase(), () => []).add(value.toString());
  }

  @override
  String? value(String name) => _map[name.toLowerCase()]?.firstOrNull;

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _map.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _LmsFakeResponse extends Stream<List<int>> implements HttpClientResponse {
  @override
  final int statusCode;
  final List<int> _bytes;
  final _LmsFakeHeaders _headers = _LmsFakeHeaders()
    ..set('content-type', 'application/json; charset=utf-8');

  _LmsFakeResponse(this.statusCode, String body) : _bytes = utf8.encode(body);

  @override
  HttpHeaders get headers => _headers;

  @override
  int get contentLength => _bytes.length;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  String get reasonPhrase => 'OK';

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return Stream<List<int>>.fromIterable([_bytes]).listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
    HttpOverrides.global = _LmsCatalogHttpOverrides();
  });

  setUp(() {
    AppConfig.configureForTesting(
      useLiveApi: false,
      webSameOrigin: 'http://localhost:9080',
    );
    _LmsCatalogHttpOverrides.requests.clear();
    ApiService.isPlatformMode = true;
    SharedPreferences.setMockInitialValues({
      'platform_auth_token': 'tok-master-test',
      'platform_user_json': jsonEncode({
        'id': 'u-owner-1',
        'email': 'owner@shamiit.com',
        'role': 'company_owner',
        'is_platform_owner': true,
      }),
    });
  });

  testWidgets(
      'Course Catalog removes duplicate top bar, integrates search + filters + reset + pagination cleanly across breakpoints',
      (tester) async {
    Future<void> pumpCatalog(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      final router = GoRouter(
        initialLocation: '/platform/lms',
        routes: [
          GoRoute(
            path: '/platform/lms',
            builder: (_, __) => const LmsHomeScreen(
              courseRoutePrefix: '/platform/lms/course',
              studioRoute: '/platform/lms/studio',
              xpRoute: '/platform/leaderboard',
              isStaffOverride: true,
            ),
          ),
          GoRoute(
            path: '/platform/lms/studio',
            builder: (_, __) => const Scaffold(body: Text('STUDIO_PAGE')),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    addTearDown(tester.view.resetPhysicalSize);

    await pumpCatalog(const Size(1440, 900));

    // Redundant top bar notifications button and duplicate department-role profile pill are gone
    expect(find.byIcon(Icons.notifications_none_rounded), findsNothing);
    expect(find.text('Executive Leadership - Core'), findsNothing);
    expect(
      _LmsCatalogHttpOverrides.requests.any((u) => u.path.endsWith('/lms/notifications')),
      isFalse,
    );

    // Clean enterprise header + integrated search + filters + reset button present
    expect(find.text('CORPORATE L&D • COURSE CATALOG'), findsOneWidget);
    expect(find.text('Learning Management System (LMS)'), findsOneWidget);
    expect(find.byKey(const ValueKey('lms_studio_btn')), findsOneWidget);
    expect(find.byKey(const ValueKey('lms_catalog_search_input')), findsOneWidget);
    expect(find.byKey(const ValueKey('lms_reset_filters_btn')), findsOneWidget);
    expect(find.text('All Levels'), findsOneWidget);
    expect(find.text('15 courses'), findsOneWidget);
    expect(find.text('Showing 1–12 of 15 items'), findsOneWidget);

    // Search filters catalog and displays active pill + Reset Filters count
    await tester.enterText(
      find.byKey(const ValueKey('lms_catalog_search_input')),
      'POSH',
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('POSH Training Essentials'), findsWidgets);
    expect(find.text('Reset Filters (1)'), findsOneWidget);
    expect(find.text('Search: "POSH"'), findsOneWidget);

    // Reset Filters restores full catalog cleanly
    await tester.tap(find.byKey(const ValueKey('lms_reset_filters_btn')));
    await tester.pumpAndSettle();
    expect(find.text('15 courses'), findsOneWidget);
    expect(find.text('Reset Filters'), findsOneWidget);

    // Pagination Next page renders page 2 (13-15 of 15)
    await tester.ensureVisible(find.byTooltip('Next page').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next page').first);
    await tester.pumpAndSettle();
    expect(find.text('Showing 13–15 of 15 items'), findsOneWidget);

    // Responsive rendering on tablet & mobile without RenderFlex overflow
    await pumpCatalog(const Size(768, 1024));
    await pumpCatalog(const Size(390, 844));
    expect(find.byKey(const ValueKey('lms_catalog_search_input')), findsOneWidget);
    expect(find.byKey(const ValueKey('lms_reset_filters_btn')), findsOneWidget);
  });
}

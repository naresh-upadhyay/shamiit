import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';

class _FakePermNotifier extends PermissionNotifier {
  _FakePermNotifier(PermissionState s) : super() {
    state = s;
  }

  @override
  Future<void> fetchPermissions({String? instituteId, bool silent = false}) async {}
}

class _MatrixHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;

  @override
  bool autoUncompress = true;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    return _FakeHttpRequest();
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
}

class _FakeHttpRequest implements HttpClientRequest {
  final _FakeHeaders _headers = _FakeHeaders();

  @override
  HttpHeaders get headers => _headers;

  @override
  Encoding encoding = utf8;

  @override
  void add(List<int> data) {}

  @override
  void write(Object? object) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {}

  @override
  Future<HttpClientResponse> close() async {
    final payload = jsonEncode({
      'success': true,
      'data': {
        'pending_changes_count': 0,
        'matrix': [
          {
            'permission_key': 'platform.users.read',
            'module_id': 'users',
            'module_name': 'Users',
            'portal': 'ADMIN',
            'pillar': 'Governance',
            'screen_key': 'main',
            'resource_type': 'SCREEN',
            'action': 'view',
            'label': 'View Users',
            'published_effect': 'allow',
            'published_scope': 'PLATFORM',
            'draft_effect': 'allow',
            'draft_scope': 'PLATFORM',
            'effective_effect': 'allow',
            'effective_scope': 'PLATFORM',
            'available_scopes': ['PLATFORM', 'OWN'],
          }
        ],
      },
    });
    return _FakeHttpResponse(200, payload);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpResponse extends Stream<List<int>> implements HttpClientResponse {
  final int _statusCode;
  final List<int> _bytes;

  _FakeHttpResponse(this._statusCode, String body) : _bytes = utf8.encode(body);

  @override
  int get statusCode => _statusCode;

  @override
  String get reasonPhrase => 'OK';

  @override
  int get contentLength => _bytes.length;

  @override
  HttpHeaders get headers => _FakeHeaders();

  @override
  bool get isRedirect => false;

  @override
  List<RedirectInfo> get redirects => const [];

  @override
  bool get persistentConnection => false;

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
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    HttpOverrides.global = _MatrixHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    await CacheService().init();
  });

  tearDown(() {
    HttpOverrides.global = null;
    ApiService.isPlatformMode = false;
    ApiService.platformUser = null;
  });

  testWidgets(
      'Platform Owner on Master Console can edit & publish non-root roles',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    ApiService.isPlatformMode = true;

    const ownerPerm = PermissionState(
      roleName: 'platform_owner',
      isSystemRoot: true,
      isLoaded: true,
      allowedKeys: {'*'},
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          permissionProvider.overrideWith((_) => _FakePermNotifier(ownerPerm)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: RbacMatrixEditor(
              role: const {
                'id': '930d2d53-781d-4755-8612-929d25d70b2f',
                'name': 'platform_super_admin',
                'display_name': 'Platform Super Admin',
                'code': 'PLATFORM_SUPER_ADMIN',
                'is_system_root': false,
              },
              onSavedOrPublished: () {},
              onBack: () {},
              onCloneRequested: () {},
              onSimulateRequested: () {},
              onVersionsRequested: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Save Draft'), findsOneWidget);
    expect(find.text('Save & Publish Live'), findsOneWidget);
  });

  testWidgets(
      'Shared role template in non-platform mode allows Owner editing via CoW',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    ApiService.isPlatformMode = false;

    const instOwnerPerm = PermissionState(
      roleName: 'admin',
      isLoaded: true,
      allowedKeys: {
        'roles_permissions.screen.main.view',
        'roles_permissions.screen.main.update',
        'roles_permissions.feature.publish',
      },
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          permissionProvider.overrideWith((_) => _FakePermNotifier(instOwnerPerm)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: RbacMatrixEditor(
              role: const {
                'id': 'd11fa810-e4bf-4c53-b641-08053a596ad7',
                'name': 'admin',
                'display_name': 'Admin',
                'code': 'ADMIN',
                'institute_id': null,
                'is_system_root': false,
              },
              onSavedOrPublished: () {},
              onBack: () {},
              onCloneRequested: () {},
              onSimulateRequested: () {},
              onVersionsRequested: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Shared Role Template:'), findsOneWidget);
    expect(find.text('Save Draft'), findsOneWidget);
    expect(find.text('Save & Publish Live'), findsOneWidget);
  });
}

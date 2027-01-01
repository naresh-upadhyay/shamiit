import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/models/document_model.dart';
import 'package:shamiit_core/providers/api_provider.dart';
import 'package:shamiit_core/screens/documents/documents_screen.dart';
import 'package:shamiit_core/screens/documents/widgets/document_preview_panel.dart';
import 'package:shamiit_core/services/api_service.dart';
import 'package:shamiit_core/widgets/storage_servers_dialog.dart';

class _FakeDocumentsStorageApi implements ApiService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  final List<String> calls = [];
  Completer<Map<String, dynamic>>? workspaceGate;
  bool probeTriggered = false;
  bool activateTriggered = false;
  bool migrationStarted = false;

  static Map<String, dynamic> sampleWorkspacePayload() => {
        'success': true,
        'data': {
          'meta_options': {
            'is_corporate': true,
            'allow_class_share': false,
            'roles': [
              {'code': 'PLATFORM_SUPER_ADMIN', 'label': 'Platform Super Admin'},
            ],
            'departments': ['Engineering', 'Operations'],
            'categories': [
              {'code': 'academic', 'label': 'Academic'},
              {'code': 'compliance', 'label': 'Compliance'},
            ],
          },
          'stats': {
            'total_documents': 1,
            'shared_documents': 0,
            'storage_used_bytes': 2048,
            'storage_used_label': '2.0 KB',
            'storage_quota_bytes': 5368709120,
            'storage_quota_label': '5 GB',
            'storage_percentage': 1,
            'recent_uploads': 1,
            'pending_approvals': 0,
            'expiring_soon': 0,
          },
          'folders': [
            {
              'id': 'f-1',
              'name': 'Vault Archives',
              'category': 'Compliance',
              'color': '#2563EB',
              'icon': 'folder',
              'document_count': 1,
              'total_tree_count': 1,
              'children': [],
            }
          ],
          'all_folders_flat': [
            {
              'id': 'f-1',
              'name': 'Vault Archives',
              'category': 'Compliance',
              'color': '#2563EB',
              'icon': 'folder',
              'document_count': 1,
              'total_tree_count': 1,
              'children': [],
            }
          ],
          'items': [
            {
              'id': 'doc-sftp-1',
              'institute_id': 'inst-1',
              'owner_id': 'u-1',
              'owner_name': 'Naresh Upadhyay',
              'title': 'Compliance_Audit_2027.pdf',
              'category': 'compliance',
              'file_name': 'Compliance_Audit_2027.pdf',
              'file_type': 'PDF',
              'file_size': 2048,
              'mime_type': 'application/pdf',
              'approval_status': 'Approved',
              'version_number': 1,
              'storage_driver': 'sftp',
              'storage_profile_id': 'prof-sftp-1',
              'remote_key': 'inst/inst-1/2027/01/doc-sftp-1_v1.pdf',
              'created_at': '2027-01-01T10:00:00Z',
            }
          ],
          'total': 1,
          'page': 1,
          'page_size': 12,
          'total_pages': 1,
          'category_counts': {'compliance': 1},
          'active_storage_profile': {
            'id': 'prof-sftp-1',
            'profile_name': 'Vault SFTP Server',
            'driver': 'sftp',
          },
        },
      };

  @override
  Future<Map<String, dynamic>> get(String endpoint,
      {Map<String, dynamic>? query, bool useCache = true}) async {
    calls.add('GET:$endpoint');
    if (endpoint == '/documents/workspace') {
      if (workspaceGate != null) {
        return workspaceGate!.future;
      }
      return sampleWorkspacePayload();
    }
    if (endpoint == '/storage-profiles') {
      return {
        'success': true,
        'data': {
          'items': [
            {
              'id': '00000000-0000-0000-0000-000000000001',
              'profile_name': 'Primary Local Volume',
              'driver': 'local',
              'base_path': '/app/assets/documents',
              'is_active': false,
              'health_status': 'healthy',
            },
            {
              'id': 'prof-sftp-1',
              'profile_name': 'Vault SFTP Server',
              'driver': 'sftp',
              'vault_secret_name': 'DOC_STORAGE_SFTP',
              'base_path': '/shamiit_docs',
              'is_active': true,
              'health_status': 'healthy',
            },
          ],
        },
      };
    }
    if (endpoint == '/storage-profiles/vault-options') {
      return {
        'success': true,
        'data': {
          'items': [
            {
              'id': 'sec-1',
              'name': 'DOC_STORAGE_SFTP',
              'secret_type': 'other',
              'path': 'storage/sftp',
              'source': 'platform_vault_secrets',
            }
          ],
        },
      };
    }
    if (endpoint == '/storage-profiles/migrations') {
      return {
        'success': true,
        'data': {
          'items': [
            {
              'id': 'mig-1',
              'source_profile_name': 'Primary Local Volume',
              'target_profile_name': 'Vault SFTP Server',
              'target_driver': 'sftp',
              'status': 'completed',
              'total_files': 12,
              'migrated_files': 12,
              'skipped_files': 0,
              'failed_files': 0,
            }
          ],
        },
      };
    }
    return {'success': true, 'data': {}};
  }

  @override
  Future<Map<String, dynamic>> post(
      String endpoint, Map<String, dynamic> data,
      {Map<String, String>? extraHeaders}) async {
    calls.add('POST:$endpoint');
    if (endpoint.endsWith('/test')) {
      probeTriggered = true;
      return {
        'success': true,
        'data': {
          'healthy': true,
          'driver': 'sftp',
          'latency_ms': 14,
          'message': 'SFTP handshake passed (14 ms)',
        },
      };
    }
    if (endpoint.contains('/activate')) {
      activateTriggered = true;
      return {'success': true, 'data': {'id': 'prof-sftp-1'}};
    }
    if (endpoint == '/storage-profiles/migrations') {
      migrationStarted = true;
      return {'success': true, 'data': {'id': 'mig-new'}};
    }
    return {'success': true, 'data': {}};
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets(
    'DocumentsNotifier.init performs single-call workspace bootstrap and avoids Showing 0 documents flash',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeApi = _FakeDocumentsStorageApi();
      final gate = Completer<Map<String, dynamic>>();
      fakeApi.workspaceGate = gate;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiServiceProvider.overrideWithValue(fakeApi),
          ],
          child: const MaterialApp(
            home: Scaffold(body: DocumentsScreen()),
          ),
        ),
      );

      // Process post-frame init start
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // While initial workspace request is in flight, skeleton renders and Showing 0 documents is suppressed
      expect(find.text('Showing 0 documents'), findsNothing);
      expect(find.text('No documents found'), findsNothing);

      // Complete single /documents/workspace call
      gate.complete(_FakeDocumentsStorageApi.sampleWorkspacePayload());
      await tester.pumpAndSettle();

      // Single /documents/workspace bootstrap replaces legacy multi-call waterfall (/stats, /folders, /meta-options, /documents list)
      final gets = fakeApi.calls.where((c) => c.startsWith('GET:')).toList();
      expect(gets.first, 'GET:/documents/workspace');
      expect(gets, isNot(contains('GET:/documents/stats')));
      expect(gets, isNot(contains('GET:/documents/folders')));
      expect(gets, isNot(contains('GET:/documents/meta-options')));
      expect(gets, isNot(contains('GET:/documents')));
      expect(find.text('Storage: SFTP'), findsOneWidget);
      expect(find.text('Compliance_Audit_2027.pdf'), findsWidgets);
    },
  );

  testWidgets(
    'StorageServersDialog lists profiles, probes connection, and renders Migrations tab',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeApi = _FakeDocumentsStorageApi();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StorageServersDialog(apiService: fakeApi),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Document Storage Servers & Vault Link'), findsOneWidget);
      expect(find.text('Primary Local Volume'), findsOneWidget);
      expect(find.text('Vault SFTP Server'), findsOneWidget);

      // Probe first server
      await tester.tap(find.text('Test').first);
      await tester.pumpAndSettle();
      expect(fakeApi.probeTriggered, isTrue);
      expect(find.textContaining('SFTP handshake passed'), findsOneWidget);

      // Switch to Migrations tab & start migration
      await tester.tap(find.text('Server Migration (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Start Migration'), findsOneWidget);
      await tester.tap(find.text('Start Migration'));
      await tester.pumpAndSettle();
      expect(fakeApi.migrationStarted, isTrue);
    },
  );

  testWidgets(
    'DocumentPreviewPanel displays Storage Server driver label cleanly',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(500, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final doc = DocumentModel(
        id: 'doc-sftp-1',
        instituteId: 'inst-1',
        ownerId: 'u-1',
        ownerName: 'Naresh Upadhyay',
        title: 'Compliance_Audit_2027.pdf',
        category: DocumentCategory.compliance,
        fileType: 'PDF',
        storageDriver: 'sftp',
        storageProfileId: 'prof-sftp-1',
        remoteKey: 'inst/inst-1/2027/01/doc-sftp-1_v1.pdf',
        createdAt: DateTime(2027, 1, 1),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DocumentPreviewPanel(
              document: doc,
              onDownload: () {},
              onShare: () {},
              onFullscreen: () {},
              onExternalOpen: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Storage Server'), findsOneWidget);
      expect(find.text('SFTP'), findsOneWidget);
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/models/document_model.dart';
import 'package:shamiit_core/screens/documents/widgets/document_dialogs.dart';
import 'package:shamiit_core/screens/documents/widgets/document_preview_panel.dart';

DocumentModel _dummyDoc() {
  return DocumentModel(
    id: '00000000-0000-0000-0000-000000000101',
    instituteId: '00000000-0000-0000-0000-000000000001',
    ownerId: '00000000-0000-0000-0000-000000000010',
    ownerName: 'Naresh Upadhyay',
    title: 'ZPTPL_Partnership_Declaration_10-03-26',
    category: DocumentCategory.administrative,
    fileType: 'PDF',
    createdAt: DateTime(2026, 12, 29),
  );
}

void main() {
  testWidgets(
    'ShareDocumentDialog hides Class/Section & school roles on corporate portals and shows all users + errors',
    (WidgetTester tester) async {
      String? lastErr;
      bool nextShareResult = false;
      String? capturedShareType;
      String? capturedTargetId;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => ShareDocumentDialog(
                      document: _dummyDoc(),
                      currentShares: const [],
                      isCorporate: true,
                      allowClassShare: false,
                      availableRoles: const [
                        {'code': 'PLATFORM_SUPER_ADMIN', 'label': 'Platform Super Admin'},
                        {'code': 'TECHNICAL_ADMIN', 'label': 'Technical Admin'},
                      ],
                      availableDepartments: const [
                        'Platform Operations',
                        'Engineering',
                      ],
                      onGetLastError: () => lastErr,
                      onSearchUsers: (q) async => [
                        {
                          'id': 'u-1',
                          'full_name': 'Vinay Upadhyay',
                          'email': 'offcampuscareer@gmail.com',
                          'role': 'Platform Super Admin',
                        },
                        {
                          'id': 'u-2',
                          'full_name': 'Saksham',
                          'email': 'saksham@shamiit.com',
                          'role': 'Platform Super Admin',
                        },
                        {
                          'id': 'u-3',
                          'full_name': 'Aarav Verma',
                          'email': 'ops@shamiit.com',
                          'role': 'Platform Support',
                        },
                      ],
                      onShare: ({
                        required String docId,
                        required String shareType,
                        String? targetId,
                        String? targetName,
                        String permissionLevel = 'Viewer',
                        bool allowDownload = true,
                        bool allowPrint = true,
                        String? expiryDate,
                        String? message,
                      }) async {
                        capturedShareType = shareType;
                        capturedTargetId = targetId;
                        return nextShareResult;
                      },
                      onRevoke: (shareId, docId) async => true,
                    ),
                  );
                },
                child: const Text('Open Share'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Share'));
      await tester.pumpAndSettle();

      // Relevant tabs are visible, Class/Section is removed
      expect(find.text('Individual User'), findsOneWidget);
      expect(find.text('By Role'), findsOneWidget);
      expect(find.text('Department'), findsOneWidget);
      expect(find.text('Class/Section'), findsNothing);

      // All active team users are shown
      expect(find.text('Vinay Upadhyay'), findsOneWidget);
      expect(find.text('Saksham'), findsOneWidget);
      expect(find.text('Aarav Verma'), findsOneWidget);

      // Clicking Send without selecting a user shows inline validation message
      await tester.tap(find.text('Send Share Invitation'));
      await tester.pump();
      expect(
        find.text('Please select a user from the list above to share with.'),
        findsOneWidget,
      );

      // Select Vinay Upadhyay & trigger a simulated backend failure -> displays inline error
      await tester.tap(find.text('Vinay Upadhyay'));
      await tester.pump();

      lastErr = 'Permission denied for test check';
      nextShareResult = false;
      await tester.tap(find.text('Send Share Invitation'));
      await tester.pumpAndSettle();

      expect(capturedShareType, 'user');
      expect(capturedTargetId, 'u-1');
      expect(find.text('Permission denied for test check'), findsOneWidget);

      // Switch to By Role -> shows corporate roles only (no Teacher/Student/Hostel Warden)
      await tester.tap(find.text('By Role'));
      await tester.pumpAndSettle();
      expect(find.text('Platform Super Admin'), findsOneWidget);
      expect(find.text('Hostel Warden'), findsNothing);
      expect(find.text('Teacher'), findsNothing);
    },
  );

  testWidgets(
    'DocumentUploadDialog uses corporate categories & departments when isCorporate is true',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => DocumentUploadDialog(
                      folders: const [],
                      isCorporate: true,
                      availableCategories: const [
                        {'value': 'my_uploads', 'label': 'My Uploads'},
                        {'value': 'compliance', 'label': 'Compliance & Legal'},
                      ],
                      availableDepartments: const ['Platform Operations', 'Engineering'],
                      onUpload: ({
                        required List<int> bytes,
                        required String filename,
                        required String title,
                        String description = '',
                        String category = 'my_uploads',
                        String? folderId,
                        String department = 'Platform Operations',
                        String tags = '',
                        bool approvalRequired = false,
                        String? expiryDate,
                      }) async =>
                          true,
                    ),
                  );
                },
                child: const Text('Open Upload'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Upload'));
      await tester.pumpAndSettle();

      expect(find.text('My Uploads'), findsOneWidget);
      expect(find.text('Platform Operations'), findsOneWidget);
      expect(find.text('Academics'), findsNothing);
      expect(find.text('Student Related'), findsNothing);
    },
  );

  testWidgets(
    'DocumentPreviewPanel renders selected document title and invokes onExternalOpen for active document',
    (WidgetTester tester) async {
      final docA = DocumentModel(
        id: '11111111-1111-1111-1111-11111111111a',
        instituteId: '00000000-0000-0000-0000-000000000001',
        ownerId: '22222222-2222-2222-2222-222222222222',
        ownerName: 'Naresh Upadhyay',
        title: 'Testing document',
        fileName: 'Untitled document.docx',
        fileType: 'DOCX',
        fileSize: 2100000,
        category: DocumentCategory.myUploads,
        createdAt: DateTime(2026, 12, 30),
      );
      final docB = DocumentModel(
        id: '785ec212-e95a-4a15-93e0-f0dd805a6aa6',
        instituteId: '00000000-0000-0000-0000-000000000001',
        ownerId: '22222222-2222-2222-2222-222222222222',
        ownerName: 'Naresh Upadhyay',
        title: 'Shared testing document',
        fileName: 'Untitled document.docx',
        fileType: 'DOCX',
        fileSize: 888800,
        category: DocumentCategory.myUploads,
        createdAt: DateTime(2026, 12, 29),
      );

      DocumentModel selected = docA;
      DocumentModel? opened;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  TextButton(
                    onPressed: () => setState(() => selected = docB),
                    child: const Text('Select B'),
                  ),
                  Expanded(
                    child: DocumentPreviewPanel(
                      document: selected,
                      authToken: 'test-token',
                      onDownload: () {},
                      onShare: () {},
                      onFullscreen: () {},
                      onExternalOpen: () => opened = selected,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('Testing document'), findsOneWidget);
      await tester.tap(find.byTooltip('Open in new tab / Live Viewer'));
      await tester.pump();
      expect(opened?.id, docA.id);

      await tester.tap(find.text('Select B'));
      await tester.pump();
      expect(find.text('Shared testing document'), findsOneWidget);

      await tester.tap(find.byTooltip('Open in new tab / Live Viewer'));
      await tester.pump();
      expect(opened?.id, docB.id);
    },
  );
}

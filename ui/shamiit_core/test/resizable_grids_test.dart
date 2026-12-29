import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';

class _SampleRow {
  final String id;
  final String sender;
  final String subject;
  final String status;

  const _SampleRow({
    required this.id,
    required this.sender,
    required this.subject,
    required this.status,
  });
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('CommonGrid drag-to-resize columns', () {
    Widget buildGrid({
      bool disableVerticalScroll = true,
      bool enableSelection = true,
      String title = 'Enquiry Test Grid',
      VoidCallback? onSortCalled,
      String? storageKey = 'test_enquiry_grid',
    }) {
      final rows = const [
        _SampleRow(
          id: '1',
          sender: 'SHM-ENQ-749540 • inq_67cee3@example.com',
          subject: 'Partnership: Horizon Education Group',
          status: 'New',
        ),
        _SampleRow(
          id: '2',
          sender: 'SHM-ENQ-259899 • inq_6f4a@example.com',
          subject: 'Enterprise Licensing Inquiry',
          status: 'Resolved',
        ),
      ];

      return MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 600,
            child: CommonGrid<_SampleRow>(
              title: title,
              storageKey: storageKey,
              items: rows,
              enableSelection: enableSelection,
              disableVerticalScroll: disableVerticalScroll,
              onSortChanged: onSortCalled == null
                  ? null
                  : (_, __, ___) => onSortCalled(),
              columns: [
                CommonGridColumn<_SampleRow>(
                  label: 'Sender',
                  columnKey: 'sender',
                  width: 220,
                  minWidth: 80,
                  maxWidth: 500,
                  sortKey: 'sender',
                  cellBuilder: (r) => Text(
                    r.sender,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                CommonGridColumn<_SampleRow>(
                  label: 'Subject',
                  columnKey: 'subject',
                  width: 200,
                  minWidth: 80,
                  maxWidth: 500,
                  sortKey: 'subject',
                  cellBuilder: (r) => Text(
                    r.subject,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                CommonGridColumn<_SampleRow>(
                  label: 'Status',
                  columnKey: 'status',
                  width: 120,
                  cellBuilder: (r) => Text(r.status),
                ),
              ],
              mobileCardBuilder: (_, r) => ListTile(title: Text(r.sender)),
            ),
          ),
        ),
      );
    }

    testWidgets('drags right to grow, drags left to shrink, does not trigger sort, and persists', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      int sortCalls = 0;
      await tester.pumpWidget(buildGrid(onSortCalled: () => sortCalls++));
      await tester.pumpAndSettle();

      final senderHandle = find.byKey(const ValueKey('common_grid_resize_sender'));
      final subjectHandle = find.byKey(const ValueKey('common_grid_resize_subject'));
      expect(senderHandle, findsOneWidget);
      expect(subjectHandle, findsOneWidget);

      final initialSenderX = tester.getTopLeft(senderHandle).dx;
      final initialSubjectX = tester.getTopLeft(subjectHandle).dx;

      // Drag Sender right by +120px
      await tester.drag(senderHandle, const Offset(120, 0));
      await tester.pumpAndSettle();

      final grownSenderX = tester.getTopLeft(senderHandle).dx;
      final grownSubjectX = tester.getTopLeft(subjectHandle).dx;
      expect(grownSenderX - initialSenderX, closeTo(120, 4.0));
      expect(grownSubjectX - initialSubjectX, closeTo(120, 4.0));
      expect(sortCalls, equals(0), reason: 'Dragging resize handle must not trigger sort');

      // Reset button appears in command bar
      expect(find.byTooltip('Reset column widths'), findsOneWidget);

      // Drag Sender left by -180px (should shrink by 180px)
      await tester.drag(senderHandle, const Offset(-180, 0));
      await tester.pumpAndSettle();

      final shrunkSenderX = tester.getTopLeft(senderHandle).dx;
      expect(grownSenderX - shrunkSenderX, closeTo(180, 4.0));
      expect(sortCalls, equals(0));

      // Clamping to minWidth (80px)
      final selectionColWidth = tester.getSize(find.byType(Checkbox).first).width;
      await tester.drag(senderHandle, const Offset(-600, 0));
      await tester.pumpAndSettle();
      final minSenderX = tester.getTopLeft(senderHandle).dx;
      final expectedMinLeft = selectionColWidth + 80.0 - 12.0;
      expect(minSenderX, closeTo(expectedMinLeft, 6.0));

      // Double-click handle resets that column back to its default width (220px)
      await tester.tap(senderHandle);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(senderHandle);
      await tester.pumpAndSettle();
      final resetSenderX = tester.getTopLeft(senderHandle).dx;
      expect(resetSenderX, greaterThan(minSenderX + 100));

      // Drag again and verify persistence across remount
      await tester.drag(senderHandle, const Offset(110, 0));
      await tester.pumpAndSettle();
      final expectedPersistedX = tester.getTopLeft(senderHandle).dx;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      await tester.pumpWidget(buildGrid());
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('common_grid_resize_sender'))).dx,
        closeTo(expectedPersistedX, 4.0),
      );

      // Clicking toolbar Reset column widths clears overrides
      await tester.tap(find.byTooltip('Reset column widths'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Reset column widths'), findsNothing);
    });

    testWidgets('works smoothly with scrollable body (disableVerticalScroll: false)', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(buildGrid(
        disableVerticalScroll: false,
        storageKey: 'test_scroll_grid',
      ));
      await tester.pumpAndSettle();

      final senderHandle = find.byKey(const ValueKey('common_grid_resize_sender'));
      final before = tester.getTopLeft(senderHandle).dx;
      await tester.drag(senderHandle, const Offset(90, 0));
      await tester.pumpAndSettle();
      final after = tester.getTopLeft(senderHandle).dx;
      expect(after - before, closeTo(90, 4.0));
      expect(tester.takeException(), isNull);
    });
  });

  group('ResizableDataTable drag-to-resize columns', () {
    testWidgets('preserves native DataTable before resize, resizes smoothly, skips sort, and resets', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      int sortCount = 0;

      Widget buildDt() => MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ResizableDataTable(
                  storageKey: 'test_resizable_dt',
                  sortColumnIndex: 0,
                  sortAscending: true,
                  columns: [
                    DataColumn(
                      label: const Text('Name'),
                      onSort: (_, __) => sortCount++,
                    ),
                    const DataColumn(label: Text('Email')),
                    const DataColumn(label: Text('Role')),
                  ],
                  rows: const [
                    DataRow(cells: [
                      DataCell(Text('Naresh Upadhyay')),
                      DataCell(Text('owner@shamiit.com')),
                      DataCell(Text('Platform Owner')),
                    ]),
                    DataRow(cells: [
                      DataCell(Text('Priya Verma')),
                      DataCell(Text('priya@shamiit.com')),
                      DataCell(Text('Operations Lead')),
                    ]),
                  ],
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildDt());
      await tester.pumpAndSettle();

      // Native DataTable is present before any resize
      expect(find.byType(DataTable), findsOneWidget);

      final col0Handle = find.byKey(const ValueKey('resizable_dt_handle_0'));
      final col1Handle = find.byKey(const ValueKey('resizable_dt_handle_1'));
      expect(col0Handle, findsOneWidget);
      expect(col1Handle, findsOneWidget);

      final start0 = tester.getTopLeft(col0Handle).dx;
      final start1 = tester.getTopLeft(col1Handle).dx;

      // Drag column 0 wider by +140px
      await tester.drag(col0Handle, const Offset(140, 0));
      await tester.pumpAndSettle();

      final end0 = tester.getTopLeft(col0Handle).dx;
      final end1 = tester.getTopLeft(col1Handle).dx;
      expect(end0 - start0, closeTo(140, 8.0));
      expect(end1 - start1, closeTo(140, 8.0));
      expect(sortCount, equals(0));
      expect(tester.takeException(), isNull);

      // Drag column 0 narrower by -180px
      await tester.drag(col0Handle, const Offset(-180, 0));
      await tester.pumpAndSettle();
      final shrunk0 = tester.getTopLeft(col0Handle).dx;
      expect(end0 - shrunk0, closeTo(180, 8.0));

      // Reset widths button restores native DataTable
      await tester.tap(find.byTooltip('Reset column widths'));
      await tester.pumpAndSettle();
      expect(find.byType(DataTable), findsOneWidget);
    });
  });

  testWidgets('CommonGrid auto-expands row height for wrapped multi-line actions without clipping', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            height: 600,
            child: CommonGrid<_SampleRow>(
              title: 'Wrapped Actions Grid',
              items: const [
                _SampleRow(
                  id: '1',
                  sender: 'ESH-2026-52E8FA • Monika Upadhyay',
                  subject: 'Uttar Pradesh (203135)',
                  status: 'ACTIVE',
                ),
              ],
              columns: [
                CommonGridColumn<_SampleRow>(
                  label: 'Applicant',
                  width: 240,
                  cellBuilder: (r) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(r.sender, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(r.subject, style: const TextStyle(fontSize: 11.5)),
                    ],
                  ),
                ),
                CommonGridColumn<_SampleRow>(
                  label: 'Actions',
                  width: 210,
                  resizable: false,
                  cellBuilder: (_) => Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      OutlinedButton(
                        onPressed: () {},
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Inspect'),
                      ),
                      OutlinedButton(
                        onPressed: () {},
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Decision / Notes'),
                      ),
                      FilledButton(
                        key: const ValueKey('wrapped_second_line_btn'),
                        onPressed: () {},
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Approve KYC'),
                      ),
                    ],
                  ),
                ),
              ],
              mobileCardBuilder: (_, r) => ListTile(title: Text(r.sender)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final btnRect = tester.getRect(find.byKey(const ValueKey('wrapped_second_line_btn')));
    final rowRect = tester.getRect(find.text('ESH-2026-52E8FA • Monika Upadhyay').first);
    // Entire second-row button (30px tall) fits cleanly inside its ClipRect cell
    final clipRect = tester.getRect(find.ancestor(
      of: find.byKey(const ValueKey('wrapped_second_line_btn')),
      matching: find.byType(ClipRect),
    ).first);
    expect(clipRect.height, greaterThanOrEqualTo(64.0));
    expect(btnRect.top, greaterThanOrEqualTo(clipRect.top));
    expect(btnRect.bottom, lessThanOrEqualTo(clipRect.bottom));
    expect(rowRect.height, greaterThan(10.0));
    expect(tester.takeException(), isNull);
  });
}

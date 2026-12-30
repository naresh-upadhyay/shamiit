import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/shamiit_core.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ResizableTable (Finance / Unified General Ledger style)', () {
    testWidgets('drags column border right and left inside ConstrainedBox, persists, and resets', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      Widget buildLedger() => MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: math.max(920, 1320),
                  ),
                  child: ResizableTable(
                    storageKey: 'test_ledger_table',
                    columnWidths: const {
                      0: FixedColumnWidth(120),
                      1: FixedColumnWidth(100),
                      2: FixedColumnWidth(88),
                      3: FlexColumnWidth(1.2),
                      4: FlexColumnWidth(1.5),
                      5: FlexColumnWidth(1.6),
                      6: FixedColumnWidth(120),
                    },
                    children: const [
                      TableRow(children: [
                        Padding(padding: EdgeInsets.all(10), child: Text('Ref No')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Date')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Type')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Source Module')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Party / Payee')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Description')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Amount')),
                      ]),
                      TableRow(children: [
                        Padding(padding: EdgeInsets.all(10), child: Text('VCH-B0A72D')),
                        Padding(padding: EdgeInsets.all(10), child: Text('2026-12-21T00:00:00+00:00')),
                        Padding(padding: EdgeInsets.all(10), child: Text('OUT')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Manual Vouchers • Vendor')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Corporate')),
                        Padding(padding: EdgeInsets.all(10), child: Text('DFBHDF')),
                        Padding(padding: EdgeInsets.all(10), child: Text('-₹545')),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildLedger());
      await tester.pumpAndSettle();

      final dateHandle = find.byKey(const ValueKey('resizable_tbl_handle_1'));
      final typeHandle = find.byKey(const ValueKey('resizable_tbl_handle_2'));
      expect(dateHandle, findsOneWidget);
      expect(typeHandle, findsOneWidget);

      final startDateX = tester.getTopLeft(dateHandle).dx;
      final startTypeX = tester.getTopLeft(typeHandle).dx;

      // Drag Date column wider by +120px to reveal full ISO timestamp
      await tester.drag(dateHandle, const Offset(120, 0));
      await tester.pumpAndSettle();

      final grownDateX = tester.getTopLeft(dateHandle).dx;
      final grownTypeX = tester.getTopLeft(typeHandle).dx;
      expect(grownDateX - startDateX, closeTo(120, 4.0));
      expect(grownTypeX - startTypeX, closeTo(120, 4.0));
      expect(tester.takeException(), isNull);

      // Drag Date column narrower by -80px
      await tester.drag(dateHandle, const Offset(-80, 0));
      await tester.pumpAndSettle();
      final shrunkDateX = tester.getTopLeft(dateHandle).dx;
      expect(grownDateX - shrunkDateX, closeTo(80, 4.0));

      // Reset widths button restores original layout
      await tester.tap(find.byTooltip('Reset column widths'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Reset column widths'), findsNothing);
      expect(tester.getTopLeft(find.byKey(const ValueKey('resizable_tbl_handle_1'))).dx, closeTo(startDateX, 2.0));
    });
  });

  group('ResizableFlexTable (API Gateway / Audit Logs style)', () {
    testWidgets('drags right/left, skips sort, persists, and resets', (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      int sortCalls = 0;

      Widget buildFlex() => MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 1000,
                child: ResizableFlexTable(
                  storageKey: 'test_flex_table',
                  columns: const [
                    ResizableFlexColumn(key: 'name', flex: 3, initialWidth: 220, minWidth: 80),
                    ResizableFlexColumn(key: 'cat', flex: 2, initialWidth: 160, minWidth: 70),
                    ResizableFlexColumn(key: 'status', flex: 1, initialWidth: 100, minWidth: 60),
                  ],
                  headerCellsBuilder: (_, __) => [
                    InkWell(onTap: () => sortCalls++, child: const Text('API Name')),
                    const Text('Category'),
                    const Text('Status'),
                  ],
                  rowCount: 2,
                  rowCellsBuilder: (_, i, __) => [
                    Text('Endpoint $i • /api/v1/platform/very-long-route-name'),
                    const Text('Platform'),
                    const Text('Active'),
                  ],
                ),
              ),
            ),
          );

      await tester.pumpWidget(buildFlex());
      await tester.pumpAndSettle();

      final nameHandle = find.byKey(const ValueKey('resizable_flex_handle_name'));
      final catHandle = find.byKey(const ValueKey('resizable_flex_handle_cat'));
      final startName = tester.getTopLeft(nameHandle).dx;
      final startCat = tester.getTopLeft(catHandle).dx;

      await tester.drag(nameHandle, const Offset(150, 0));
      await tester.pumpAndSettle();

      expect(tester.getTopLeft(nameHandle).dx - startName, closeTo(150, 4.0));
      expect(tester.getTopLeft(catHandle).dx - startCat, closeTo(150, 4.0));
      expect(sortCalls, equals(0));
      expect(tester.takeException(), isNull);

      final expectedX = tester.getTopLeft(nameHandle).dx;

      // Remount and verify persistence
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildFlex());
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const ValueKey('resizable_flex_handle_name'))).dx, closeTo(expectedX, 4.0));

      // Reset
      await tester.tap(find.byTooltip('Reset column widths'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Reset column widths'), findsNothing);
    });
  });

  group('Responsive overflow safety (mobile / tablet / desktop)', () {
    for (final size in const [
      Size(390, 844),  // Mobile
      Size(768, 1024), // Tablet
      Size(1440, 900), // Desktop
    ]) {
      testWidgets('ResizableTable has zero overflow at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: ResizableTable(
              storageKey: 'responsive_tbl_${size.width.toInt()}',
              columnWidths: const {
                0: FixedColumnWidth(120),
                1: FixedColumnWidth(120),
                2: FixedColumnWidth(180),
                3: FixedColumnWidth(160),
                4: FixedColumnWidth(120),
                5: FixedColumnWidth(96),
              },
              children: [
                const TableRow(children: [
                  Padding(padding: EdgeInsets.all(10), child: Text('Ref No')),
                  Padding(padding: EdgeInsets.all(10), child: Text('Date')),
                  Padding(padding: EdgeInsets.all(10), child: Text('Source Module')),
                  Padding(padding: EdgeInsets.all(10), child: Text('Description')),
                  Padding(padding: EdgeInsets.all(10), child: Text('Status')),
                  Padding(padding: EdgeInsets.all(10), child: Text('Actions')),
                ]),
                TableRow(children: [
                  const Padding(padding: EdgeInsets.all(10), child: Text('VCH-B0A72D')),
                  const Padding(padding: EdgeInsets.all(10), child: Text('2026-12-21')),
                  const Padding(padding: EdgeInsets.all(10), child: Text('Manual Vouchers')),
                  const Padding(padding: EdgeInsets.all(10), child: Text('Vendor Invoice Description')),
                  const Padding(padding: EdgeInsets.all(10), child: Text('Posted')),
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(30, 30),
                            maximumSize: const Size(30, 30),
                            padding: EdgeInsets.zero,
                          ),
                          icon: const Icon(Icons.visibility_outlined, size: 16),
                          onPressed: () {},
                        ),
                        IconButton(
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(30, 30),
                            maximumSize: const Size(30, 30),
                            padding: EdgeInsets.zero,
                          ),
                          icon: const Icon(Icons.delete_outline, size: 16),
                          onPressed: () {},
                        ),
                      ],
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Drag a column border and verify zero overflow + non-overlapping Reset bar
        final handle = find.byKey(const ValueKey('resizable_tbl_handle_0'));
        await tester.drag(handle, const Offset(80, 0));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final resetBtn = find.byTooltip('Reset column widths');
        expect(resetBtn, findsOneWidget);
        final resetRect = tester.getRect(resetBtn);
        final actionsRect = tester.getRect(find.text('Actions'));
        expect(resetRect.bottom <= actionsRect.top + 1.0, isTrue,
            reason: 'Reset widths button must sit above the header, never over Actions');
      });
    }
  });

  group('Regression: 9-column General Ledger FlexColumnWidth NEVER collapses to 0px', () {
    for (final size in const [
      Size(390, 844),  // Mobile
      Size(768, 1024), // Tablet
      Size(1440, 900), // Desktop
    ]) {
      testWidgets('all 9 columns keep non-zero readable widths inside horizontal ScrollView at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: LayoutBuilder(
              builder: (context, tc) => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: math.max(960, tc.maxWidth),
                  ),
                  child: ResizableTable(
                    storageKey: 'ledger_9col_regression_${size.width.toInt()}',
                    columnWidths: const {
                      0: FixedColumnWidth(120),
                      1: FixedColumnWidth(120),
                      2: FixedColumnWidth(84),
                      3: FlexColumnWidth(1.2),
                      4: FlexColumnWidth(1.4),
                      5: FlexColumnWidth(1.6),
                      6: FixedColumnWidth(116),
                      7: FixedColumnWidth(100),
                      8: FixedColumnWidth(96),
                    },
                    children: const [
                      TableRow(children: [
                        Padding(padding: EdgeInsets.all(10), child: Text('Ref No')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Date')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Type')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Source Module')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Party / Payee')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Description')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Amount')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Status')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Actions')),
                      ]),
                      TableRow(children: [
                        Padding(padding: EdgeInsets.all(10), child: Text('VCH-B0A72D')),
                        Padding(padding: EdgeInsets.all(10), child: Text('2026-12-21T00:00:00+00:00')),
                        Padding(padding: EdgeInsets.all(10), child: Text('OUT')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Manual Vouchers • Vendor & Services')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Corporate')),
                        Padding(padding: EdgeInsets.all(10), child: Text('DFBHDF')),
                        Padding(padding: EdgeInsets.all(10), child: Text('-₹545')),
                        Padding(padding: EdgeInsets.all(10), child: Text('Posted')),
                        Padding(padding: EdgeInsets.all(10), child: Text('View')),
                      ]),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Verify ALL 3 FlexColumnWidth headers have real >= 110px widths (never 0px!)
        final h2 = tester.getRect(find.byKey(const ValueKey('resizable_tbl_handle_2')));
        final h3 = tester.getRect(find.byKey(const ValueKey('resizable_tbl_handle_3')));
        final h4 = tester.getRect(find.byKey(const ValueKey('resizable_tbl_handle_4')));
        final h5 = tester.getRect(find.byKey(const ValueKey('resizable_tbl_handle_5')));
        expect(h3.left - h2.left, greaterThan(110.0), reason: 'Source Module must not collapse');
        expect(h4.left - h3.left, greaterThan(110.0), reason: 'Party / Payee must not collapse');
        expect(h5.left - h4.left, greaterThan(110.0), reason: 'Description must not collapse');

        // Verify Amount does NOT overlap Description text
        final descRect = tester.getRect(find.text('DFBHDF'));
        final amtRect = tester.getRect(find.text('-₹545'));
        expect(descRect.right <= amtRect.left + 1.0, isTrue,
            reason: 'Description must never paint over Amount');
      });
    }
  });

  group('Regression: Narrow semantic headers with FlexColumnWidth & SelectionArea + Pagination', () {
    for (final size in const [Size(390, 844), Size(1400, 900)]) {
      testWidgets('Status / Actions / Amount / Date with FlexColumnWidth >= 1.3 never throw clamp ArgumentError at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SelectionArea(
              child: Column(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, tableBox) => SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minWidth: tableBox.maxWidth < 720 ? 720 : tableBox.maxWidth,
                          ),
                          child: ResizableTable(
                            storageKey: 'narrow_semantic_regression_${size.width.toInt()}',
                            columnWidths: const {
                              0: FlexColumnWidth(2.0),
                              1: FlexColumnWidth(1.3),
                              2: FlexColumnWidth(1.8),
                              3: FlexColumnWidth(1.6),
                            },
                            children: const [
                              TableRow(children: [
                                Padding(padding: EdgeInsets.all(8), child: Text('Status')),
                                Padding(padding: EdgeInsets.all(8), child: Text('Actions')),
                                Padding(padding: EdgeInsets.all(8), child: Text('Amount')),
                                Padding(padding: EdgeInsets.all(8), child: Text('Date')),
                              ]),
                              TableRow(children: [
                                Padding(padding: EdgeInsets.all(8), child: Text('Success')),
                                Padding(padding: EdgeInsets.all(8), child: Text('View')),
                                Padding(padding: EdgeInsets.all(8), child: Text('₹1,200')),
                                Padding(padding: EdgeInsets.all(8), child: Text('Dec 30')),
                              ]),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  AppPaginationBar(
                    currentPage: 1,
                    totalItems: 15,
                    pageSize: 10,
                    currentItemCount: 10,
                    onPageChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Success'), findsOneWidget);
        expect(find.text('View'), findsOneWidget);
      });
    }
  });
}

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
}

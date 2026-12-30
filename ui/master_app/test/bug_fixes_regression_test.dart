import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:master_shamiit_com/platform/global_search_palette.dart';
import 'package:master_shamiit_com/platform/platform_providers.dart';
import 'package:shamiit_core/screens/campus/services/campus_lookup_helper.dart';
import 'package:shamiit_core/screens/campus/widgets/space_booking/dialogs/create_edit_booking_dialog.dart';
import 'package:shamiit_core/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ApiService.isPlatformMode = true;
    CampusLookupHelper.instance.clearCache();
  });

  testWidgets('Master GlobalSearchPalette always shows X Close button beside ESC and closes cleanly', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                key: const Key('open_master_search'),
                onPressed: () {
                  showGlobalSearchPalette(
                    context: ctx,
                    authState: const PlatformAuthState(isAuthenticated: true),
                    onNavigate: (_) {},
                  );
                },
                child: const Text('Search'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('open_master_search')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('global_search_close_btn')), findsOneWidget);
    expect(find.text('ESC'), findsOneWidget);

    await tester.tap(find.byKey(const Key('global_search_close_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('global_search_close_btn')), findsNothing);
  });

  testWidgets('Master Space Booking dialog renders corporate Office Space UI without Academic Purpose section', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final purposes = CampusLookupHelper.instance.getImmediateLabels('CORPORATE_BOOKING_PURPOSE');
    expect(purposes, contains('Conference'));
    expect(purposes, contains('Group Meeting'));
    expect(purposes.any((e) => e.contains('Class / Lecture')), isFalse);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: CreateEditBookingDialog(),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Book an Office Space'), findsOneWidget);
    expect(find.text('Academic Purpose: Class & Section Allocation'), findsNothing);
    expect(find.text('Target Class'), findsNothing);
  });
}

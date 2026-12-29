import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:master_shamiit_com/platform/screens/platform_institute_register_screen.dart';

void main() {
  testWidgets(
    'Onboard Partner Step 1 shows ***.shamiit.com preview without partner. and hides Onboard button until Step 4',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: PlatformInstituteRegisterScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default preview slug must NOT use 'partner.' or 'partners.' prefix
      expect(find.textContaining('partners.'), findsNothing);
      expect(find.text('new-domain.shamiit.com'), findsOneWidget);

      // Step 1 shows 'Next Step' and must NOT show 'Onboard Partner & Send Invite'
      expect(find.text('Next Step'), findsOneWidget);
      expect(find.text('Onboard Partner & Send Invite'), findsNothing);

      // Typing partner organization name updates live preview to <slug>.shamiit.com
      final nameField = find.widgetWithText(TextFormField, 'Partner Organization Name *');
      expect(nameField, findsOneWidget);
      await tester.enterText(nameField, 'Zenith Global Campus');
      await tester.pump();
      expect(find.text('zenith-global-campus.shamiit.com'), findsOneWidget);
      expect(find.textContaining('partners.'), findsNothing);
    },
  );
}

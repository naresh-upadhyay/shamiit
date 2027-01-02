import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:master_shamiit_com/screens/public/public_announcements_screen.dart';
import 'package:master_shamiit_com/screens/public/public_website_provider.dart';

void main() {
  test('stripMarkdownPlain removes raw Markdown tokens cleanly', () {
    expect(
      stripMarkdownPlain('**Feature update 2.0** *Yo* — check [docs](https://shamiit.com)'),
      'Feature update 2.0 Yo — check docs',
    );
    expect(
      stripMarkdownPlain('# Release Notes\n> **Happy New Year** from `SHAMIIT`'),
      'Release Notes Happy New Year from SHAMIIT',
    );
  });

  testWidgets('PublicAnnouncementsScreen mounts cleanly with PublicWebsiteData', (tester) async {
    const fakeData = PublicWebsiteData(loaded: true);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          publicWebsiteProvider.overrideWith((ref) {
            final n = PublicWebsiteNotifier();
            n.state = fakeData;
            return n;
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: PublicAnnouncementsScreen(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.byType(PublicAnnouncementsScreen), findsOneWidget);
  });
}

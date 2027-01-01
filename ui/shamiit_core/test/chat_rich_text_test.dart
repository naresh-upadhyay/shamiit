import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/shamiit_core.dart';

void main() {
  testWidgets('ChatRichText formats bold, italic, underline and bullets cleanly without raw asterisks', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ChatRichText(
            text: '**Welcome** to *SHAMIIT*!\n- **Fast** *Software*\n- <u>Clean</u> Bullets',
            baseStyle: TextStyle(fontSize: 13, color: Colors.black),
          ),
        ),
      ),
    );

    final richTexts = tester.widgetList<RichText>(find.byType(RichText)).toList();
    expect(richTexts, isNotEmpty);
    final combined = richTexts.map((r) => r.text.toPlainText()).join('\n');
    expect(combined, contains('Welcome to SHAMIIT!'));
    expect(combined, contains('Fast Software'));
    expect(combined, contains('Clean Bullets'));
    expect(combined, isNot(contains('**')));
    expect(combined, isNot(contains('<u>')));
  });
}

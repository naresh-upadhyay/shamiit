import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:master_shamiit_com/screens/public/widgets/shamiit_design_tokens.dart';

void main() {
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final List<MethodCall> methodCalls = [];

  setUp(() {
    methodCalls.clear();
    shamiitResetNewTabState();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      methodCalls.add(call);
      return true;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
      'ShamiitRouteLink: Ctrl+Click & Middle-Click open new tab without in-app navigation; normal tap runs in-app',
      (WidgetTester tester) async {
    int inAppTaps = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectionArea(
            child: Center(
              child: ShamiitRouteLink(
                route: '/about',
                onTapOverride: () => inAppTaps++,
                child: const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('About Us'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final target = tester.getCenter(find.text('About Us'));

    // 1. Ctrl + Click opens new tab (_blank) and suppresses in-app tap even inside SelectionArea
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tapAt(target);
    await tester.pump(const Duration(milliseconds: 450));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);

    expect(inAppTaps, 0);
    expect(methodCalls.where((c) => c.method == 'launch').length, 1);
    final call1Args =
        Map<String, dynamic>.from(methodCalls.last.arguments as Map);
    expect('${call1Args['url']}', endsWith('/about'));

    // Clear wall-clock suppression window before testing next click
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 460));
    });
    shamiitResetNewTabState();
    await tester.pump();

    // 2. Middle-click opens new tab (_blank) cleanly
    final middleGesture = await tester.startGesture(
      target,
      kind: PointerDeviceKind.mouse,
      buttons: kMiddleMouseButton,
    );
    await middleGesture.up();
    await tester.pump(const Duration(milliseconds: 450));

    expect(inAppTaps, 0);
    expect(methodCalls.where((c) => c.method == 'launch').length, 2);

    // Clear wall-clock suppression window before normal tap
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 460));
    });
    shamiitResetNewTabState();
    await tester.pump();

    // 3. Normal left click navigates in-app via onTapOverride
    await tester.tapAt(target);
    await tester.pumpAndSettle();

    expect(inAppTaps, 1);
    expect(methodCalls.where((c) => c.method == 'launch').length, 2);
  });
}

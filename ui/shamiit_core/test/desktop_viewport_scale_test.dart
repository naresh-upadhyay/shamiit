import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/widgets/desktop_viewport_scale.dart';

class _MountCounter extends StatefulWidget {
  final VoidCallback onInit;
  const _MountCounter({required this.onInit});

  @override
  State<_MountCounter> createState() => _MountCounterState();
}

class _MountCounterState extends State<_MountCounter> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => const Text('preserved-child');
}

void main() {
  testWidgets('DesktopViewportScale preserves child state across zoom changes', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    int initCount = 0;
    final child = _MountCounter(onInit: () => initCount++);

    await tester.pumpWidget(MaterialApp(home: DesktopViewportScale(scale: 1.0, child: child)));
    expect(initCount, 1);

    await tester.pumpWidget(MaterialApp(home: DesktopViewportScale(scale: 0.85, child: child)));
    await tester.pumpWidget(MaterialApp(home: DesktopViewportScale(scale: 1.15, child: child)));
    await tester.pumpWidget(MaterialApp(home: DesktopViewportScale(scale: 1.0, child: child)));

    expect(find.text('preserved-child'), findsOneWidget);
    expect(initCount, 1, reason: 'Zoom changes must NOT unmount/remount the app subtree');
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:shamiit_core/config/app_config.dart';
import 'package:shamiit_core/screens/call/call_screen.dart';
import 'package:shamiit_core/services/call_service.dart';
import 'package:shamiit_core/widgets/call_notification_overlay.dart';

void _mockWebRtcChannel() {
  const channel = MethodChannel('FlutterWebRTC.Method');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'createVideoRenderer') {
      return {'textureId': 1};
    }
    return null;
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Master Call Signaling, Overlay & CallScreen Widget Tests', () {
    setUp(() {
      _mockWebRtcChannel();
      CallService.instance.incomingCall.value = null;
      CallService.instance.activeCall.value = null;
      CallService.instance.remoteMediaState.value = const RemoteMediaState();
    });

    tearDown(() {
      AppConfig.resetForTesting();
      CallService.instance.incomingCall.value = null;
      CallService.instance.activeCall.value = null;
    });

    test('Production builds use valid JWT supabaseAnonKey', () {
      AppConfig.configureForTesting(
        useLiveApi: true,
        webSameOrigin: 'https://shamiit.com',
      );
      expect(AppConfig.supabaseAnonKey.startsWith('eyJ'), isTrue);
    });

    test('callsWebSocketUrl uses wss:// on production and passes mode/institute_id', () {
      AppConfig.configureForTesting(
        useLiveApi: true,
        webSameOrigin: 'https://shamiit.com',
      );
      final prodWs = AppConfig.callsWebSocketUrl(token: 'jwt-123');
      expect(prodWs, 'wss://shamiit.com/api/ws/calls?token=jwt-123');

      final modeWs = AppConfig.callsWebSocketUrl(
        token: 'jwt-123',
        mode: 'platform',
        instituteId: 'inst-99',
      );
      expect(
        modeWs,
        'wss://shamiit.com/api/ws/calls?token=jwt-123&mode=platform&institute_id=inst-99',
      );

      AppConfig.configureForTesting(
        useLiveApi: false,
        webSameOrigin: 'http://127.0.0.1:9080',
      );
      final localWs = AppConfig.callsWebSocketUrl(token: 'jwt-456');
      expect(localWs, 'ws://127.0.0.1:9080/api/ws/calls?token=jwt-456');
    });

    testWidgets('CallNotificationOverlay pops up on incomingCall inside MaterialApp.builder & Decline dismisses', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => CallNotificationOverlay(
            child: child ?? const SizedBox.shrink(),
          ),
          home: const Scaffold(body: Center(child: Text('Master Home'))),
        ),
      );
      expect(find.byKey(const Key('call_overlay_accept_btn')), findsNothing);

      CallService.instance.incomingCall.value = IncomingCallInfo(
        sessionId: 'sess-master-1',
        callerId: 'caller-1',
        callerName: 'Sheru Team',
        callType: CallType.video,
        channelName: 'call_signal_sess-master-1',
        offer: RTCSessionDescription('v=0\r\n', 'offer'),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('Sheru Team'), findsOneWidget);
      expect(find.text('Incoming Video Call...'), findsOneWidget);
      expect(find.byKey(const Key('call_overlay_accept_btn')), findsOneWidget);
      expect(find.byKey(const Key('call_overlay_decline_btn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('call_overlay_decline_btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(CallService.instance.incomingCall.value, isNull);
    });

    testWidgets('CallScreen mounts audio RTCVideoView & shows Video On + Share Screen even on voice calls', (tester) async {
      CallService.instance.activeCall.value = ActiveCallInfo(
        sessionId: 'sess-master-audio-1',
        peerId: 'peer-1',
        peerName: 'Sheru Team',
        callType: CallType.audio,
        isOutgoing: true,
        state: CallState.ringing,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: CallScreen(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Sheru Team'), findsAtLeastNWidgets(1));
      expect(find.text('Ringing...'), findsAtLeastNWidgets(1));
      expect(find.text('Mute'), findsOneWidget);
      expect(find.textContaining('Video '), findsOneWidget);
      expect(find.text('Share Screen'), findsOneWidget);
      expect(find.text('End Call'), findsOneWidget);
      expect(find.byType(RTCVideoView), findsAtLeastNWidgets(1));
    });
  });
}

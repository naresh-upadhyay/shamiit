import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/config/app_config.dart';

void main() {
  group('Master Call Signaling & Production Anon Key Config Tests', () {
    tearDown(() => AppConfig.resetForTesting());

    test('Production builds use valid JWT supabaseAnonKey', () {
      AppConfig.configureForTesting(
        useLiveApi: true,
        webSameOrigin: 'https://shamiit.com',
      );
      expect(AppConfig.supabaseAnonKey.startsWith('eyJ'), isTrue);
    });

    test('callsWebSocketUrl uses wss:// on production and ws:// locally', () {
      AppConfig.configureForTesting(
        useLiveApi: true,
        webSameOrigin: 'https://shamiit.com',
      );
      final prodWs = AppConfig.callsWebSocketUrl(token: 'jwt-123');
      expect(prodWs, 'wss://shamiit.com/api/ws/calls?token=jwt-123');

      AppConfig.configureForTesting(
        useLiveApi: false,
        webSameOrigin: 'http://127.0.0.1:9080',
      );
      final localWs = AppConfig.callsWebSocketUrl(token: 'jwt-456');
      expect(localWs, 'ws://127.0.0.1:9080/api/ws/calls?token=jwt-456');
    });
  });
}

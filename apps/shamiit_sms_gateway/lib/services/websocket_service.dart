import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../core/platform_bridge.dart';
import 'api_service.dart';

class WebSocketService {
  static final WebSocketService _instance = WebSocketService._internal();
  factory WebSocketService() => _instance;
  WebSocketService._internal();

  WebSocketChannel? _channel;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  StreamSubscription? _nativeSub;
  int _reconnectAttempts = 0;
  bool _authRecoveryAttempted = false;
  bool _haltedForAuth = false;
  bool isConnected = false;

  final _eventController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get stream => _eventController.stream;

  void connect({bool resetAuthGuard = true}) {
    disconnect();
    if (resetAuthGuard) {
      _authRecoveryAttempted = false;
      _haltedForAuth = false;
    }
    if (_haltedForAuth) return;
    _nativeSub ??= PlatformBridge.nativeEvents.listen((event) {
      if (event['type'] == 'AUTH_ERROR') {
        unawaited(_handleAuthRejection());
      }
      _eventController.add(event);
    });

    try {
      final tok = ApiService().authToken;
      final devTok = ApiService().deviceToken;
      final sid = ApiService().instituteId;
      if ((tok.isEmpty && devTok.isEmpty) || sid.isEmpty) {
        return;
      }
      final base = ApiService()
          .baseUrl
          .replaceFirst('http://', 'ws://')
          .replaceFirst('https://', 'wss://');
      final qp = devTok.isNotEmpty
          ? 'org_id=${Uri.encodeQueryComponent(sid)}&institute_id=${Uri.encodeQueryComponent(sid)}&device_token=${Uri.encodeQueryComponent(devTok)}'
          : 'org_id=${Uri.encodeQueryComponent(sid)}&institute_id=${Uri.encodeQueryComponent(sid)}&token=${Uri.encodeQueryComponent(tok)}';
      final uri = Uri.parse('$base/sms-gateway/ws?$qp');
      _channel = WebSocketChannel.connect(uri);

      _channel?.stream.listen(
        (data) {
          isConnected = true;
          _reconnectAttempts = 0;
          _authRecoveryAttempted = false;
          _haltedForAuth = false;
          try {
            final parsed = json.decode(data.toString());
            if (parsed is Map) {
              _eventController.add(Map<String, dynamic>.from(parsed));
            }
          } catch (e) {
            debugPrint('[SMS WS] parse error: $e');
          }
        },
        onError: (err) {
          isConnected = false;
          final msg = err.toString().toLowerCase();
          if (msg.contains('403') || msg.contains('401') || msg.contains('not upgraded')) {
            debugPrint('[SMS WS] Handshake auth rejected: $err');
            unawaited(_handleAuthRejection());
            return;
          }
          _scheduleReconnect();
        },
        onDone: () {
          isConnected = false;
          final code = _channel?.closeCode;
          if (code == 1008 || code == 4401 || code == 4403) {
            debugPrint('[SMS WS] Auth rejected (code=$code); attempting one-time recovery.');
            unawaited(_handleAuthRejection());
            return;
          }
          if (!_haltedForAuth) {
            _scheduleReconnect();
          }
        },
        cancelOnError: false,
      );

      _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _channel?.sink.add(json.encode({'type': 'PING'}));
        } catch (_) {}
      });
    } catch (err) {
      isConnected = false;
      final msg = err.toString().toLowerCase();
      if (msg.contains('403') || msg.contains('401')) {
        unawaited(_handleAuthRejection());
      } else {
        _scheduleReconnect();
      }
    }
  }

  Future<void> _handleAuthRejection() async {
    if (_haltedForAuth) return;
    if (!_authRecoveryAttempted) {
      _authRecoveryAttempted = true;
      final ok = await ApiService().recoverDeviceAuth();
      if (ok) {
        connect(resetAuthGuard: false);
        return;
      }
    }
    _haltedForAuth = true;
    _reconnectTimer?.cancel();
    debugPrint('[SMS WS] Auth recovery failed; halting reconnect until manual refresh or re-login.');
  }

  void _scheduleReconnect() {
    if (_haltedForAuth) return;
    _reconnectTimer?.cancel();
    final exp = _reconnectAttempts.clamp(0, 6);
    var delay = 1 << exp;
    if (delay > 60) delay = 60;
    final jitter = (delay * 0.25 * (DateTime.now().millisecond / 1000)).toInt();
    delay += jitter;
    _reconnectAttempts++;
    _reconnectTimer = Timer(Duration(seconds: delay), () => connect(resetAuthGuard: false));
  }

  void disconnect() {
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    isConnected = false;
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
  }
}

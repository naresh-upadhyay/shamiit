import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'api_service.dart';

class WebSocketService {
  static final WebSocketService _instance = WebSocketService._internal();
  factory WebSocketService() => _instance;
  WebSocketService._internal();

  WebSocketChannel? _channel;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  final _eventController = StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get stream => _eventController.stream;
  Stream<Map<String, dynamic>> get notificationStream => _eventController.stream;

  void connect({bool resetAuthGuard = true}) {
    disconnect();
    if (resetAuthGuard) {
      _authRecoveryAttempted = false;
      _haltedForAuth = false;
    }
    if (_haltedForAuth) return;
    try {
      final tok = ApiService().authToken;
      final sid = ApiService().instituteId;
      final devTok = ApiService().deviceToken;
      if ((tok.isEmpty && devTok.isEmpty) || sid.isEmpty) {
        return;
      }
      final base = ApiService().baseUrl.replaceFirst('http://', 'ws://').replaceFirst('https://', 'wss://');
      final q = devTok.isNotEmpty
          ? 'org_id=${Uri.encodeQueryComponent(sid)}&institute_id=${Uri.encodeQueryComponent(sid)}&device_token=${Uri.encodeQueryComponent(devTok)}'
          : 'org_id=${Uri.encodeQueryComponent(sid)}&institute_id=${Uri.encodeQueryComponent(sid)}&token=${Uri.encodeQueryComponent(tok)}';
      final uri = Uri.parse('$base/ws?$q');
      _channel = WebSocketChannel.connect(uri);

      _channel?.stream.listen(
        (data) {
          _reconnectAttempts = 0; // Reset backoff ONLY after receiving valid frame from server
          _authRecoveryAttempted = false;
          _haltedForAuth = false;
          try {
            final parsed = json.decode(data.toString());
            _eventController.add(parsed);
          } catch (e) {
            debugPrint('[WS] parse error: $e');
          }
        },
        onError: (e) {
          debugPrint('[WS] stream error: $e');
          final msg = e.toString().toLowerCase();
          if (msg.contains('403') || msg.contains('401') || msg.contains('not upgraded')) {
            unawaited(_handleAuthRejection());
            return;
          }
          _scheduleReconnect();
        },
        onDone: () {
          final code = _channel?.closeCode;
          if (code == 1008 || code == 4401 || code == 4403) {
            debugPrint('[WS] Auth rejected (code=$code); attempting one-time recovery.');
            unawaited(_handleAuthRejection());
            return;
          }
          debugPrint('[WS] disconnected');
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
    } catch (e) {
      debugPrint('[WS] Connection exception: $e');
      final msg = e.toString().toLowerCase();
      if (msg.contains('403') || msg.contains('401')) {
        unawaited(_handleAuthRejection());
      } else {
        _scheduleReconnect();
      }
    }
  }

  int _reconnectAttempts = 0;
  bool _authRecoveryAttempted = false;
  bool _haltedForAuth = false;
  static const int _maxReconnectDelay = 60; // Max 60 seconds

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
    debugPrint('[WS] Auth recovery failed; halting reconnect until manual refresh or re-login.');
  }

  void _scheduleReconnect() {
    if (_haltedForAuth) return;
    _reconnectTimer?.cancel();
    
    // Exponential backoff: 1, 2, 4, 8, 16, 32, 60s (clamped exponent to prevent int shift overflow!)
    final exp = _reconnectAttempts.clamp(0, 6);
    int delaySeconds = 1 << exp;
    if (delaySeconds > _maxReconnectDelay) {
      delaySeconds = _maxReconnectDelay;
    }
    
    // Add jitter to prevent thundering herd
    final jitter = (delaySeconds * 0.2 * (DateTime.now().millisecond / 1000)).toInt();
    delaySeconds += jitter;
    
    _reconnectAttempts++;
    debugPrint('[WS] Scheduling reconnect in $delaySeconds seconds (attempt $_reconnectAttempts)');

    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      connect(resetAuthGuard: false);
    });
  }

  void disconnect() {
    _reconnectTimer?.cancel();
    _pingTimer?.cancel();
    try {
      _channel?.sink.close();
    } catch (_) {}
    _channel = null;
  }
}

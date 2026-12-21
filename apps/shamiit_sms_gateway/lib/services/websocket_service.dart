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
  bool isConnected = false;

  final _eventController = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get stream => _eventController.stream;

  void connect() {
    disconnect();
    _nativeSub ??= PlatformBridge.nativeEvents.listen((event) {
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
          try {
            final parsed = json.decode(data.toString());
            if (parsed is Map) {
              _eventController.add(Map<String, dynamic>.from(parsed));
            }
          } catch (e) {
            debugPrint('[SMS WS] parse error: $e');
          }
        },
        onError: (_) {
          isConnected = false;
          _scheduleReconnect();
        },
        onDone: () {
          isConnected = false;
          final code = _channel?.closeCode;
          if (code == 1008 || code == 4401 || code == 4403) {
            debugPrint('[SMS WS] Auth rejected (code=$code); halting reconnect.');
            return;
          }
          _scheduleReconnect();
        },
        cancelOnError: false,
      );

      _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        try {
          _channel?.sink.add(json.encode({'type': 'PING'}));
        } catch (_) {}
      });
    } catch (_) {
      isConnected = false;
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    final exp = _reconnectAttempts.clamp(0, 6);
    var delay = 1 << exp;
    if (delay > 60) delay = 60;
    final jitter = (delay * 0.25 * (DateTime.now().millisecond / 1000)).toInt();
    delay += jitter;
    _reconnectAttempts++;
    _reconnectTimer = Timer(Duration(seconds: delay), connect);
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

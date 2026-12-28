import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/master_config.dart';
import 'api_service.dart';

class MasterApiException implements Exception {
  final int statusCode;
  final String message;
  const MasterApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class MasterApiService {
  MasterApiService._internal();
  static final MasterApiService _instance = MasterApiService._internal();
  factory MasterApiService() => _instance;

  VoidCallback? onUnauthorized;
  DateTime? _lastUnauthorizedAt;

  void _maybeNotifyUnauthorized(String path, http.Response res) {
    if (ApiService.isAuthOrPublicEndpoint(path)) return;
    final hadAuthHeader = res.request?.headers['Authorization']?.isNotEmpty ?? false;
    if (!hadAuthHeader) return;
    final now = DateTime.now();
    if (_lastUnauthorizedAt != null &&
        now.difference(_lastUnauthorizedAt!).inMilliseconds < 2000) {
      return;
    }
    _lastUnauthorizedAt = now;
    onUnauthorized?.call();
  }

  Future<Map<String, String>> _headers([
    Map<String, String>? extra,
    bool includeAuth = true,
  ]) async {
    String? token;
    if (includeAuth) {
      final prefs = await SharedPreferences.getInstance();
      token = prefs.getString(MasterConfig.tokenKey) ??
          prefs.getString('platform_auth_token') ??
          prefs.getString('auth_token');
    }
    return {
      if (includeAuth) 'Content-Type': 'application/json',
      'Accept': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      ...?extra,
    };
  }

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final cleanPath = path.startsWith('/') ? path : '/$path';
    final base = MasterConfig.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base$cleanPath');
    if (query == null || query.isEmpty) return uri;
    final qp = <String, String>{};
    query.forEach((k, v) {
      if (v != null) qp[k] = v.toString();
    });
    return uri.replace(queryParameters: qp);
  }

  static const Duration _timeout = Duration(seconds: 30);

  Map<String, dynamic> _decode(http.Response res, {String path = ''}) {
    Map<String, dynamic> decoded = {};
    if (res.body.isNotEmpty) {
      try {
        final raw = jsonDecode(res.body);
        if (raw is Map<String, dynamic>) {
          decoded = raw;
        } else {
          decoded = {'data': raw};
        }
      } catch (_) {
        if (res.statusCode >= 400) {
          throw MasterApiException(
            res.statusCode,
            'Server returned unexpected response (${res.statusCode})',
          );
        }
        decoded = {'raw': res.body};
      }
    }
    if (res.statusCode == 401) {
      _maybeNotifyUnauthorized(path, res);
      throw MasterApiException(
        401,
        decoded['detail']?.toString() ?? 'Session expired',
      );
    }
    if (res.statusCode >= 400) {
      throw MasterApiException(
        res.statusCode,
        decoded['detail']?.toString() ??
            decoded['message']?.toString() ??
            'Request failed (${res.statusCode})',
      );
    }
    return decoded;
  }

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? query,
    Map<String, String>? extraHeaders,
    bool includeAuth = true,
  }) async {
    final res = await http
        .get(
          _uri(path, query),
          headers: await _headers(extraHeaders, includeAuth),
        )
        .timeout(_timeout);
    return _decode(res, path: path);
  }

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Map<String, String>? extraHeaders,
  }) async {
    final res = await http
        .post(
          _uri(path),
          headers: await _headers(extraHeaders),
          body: jsonEncode(body),
        )
        .timeout(_timeout);
    return _decode(res, path: path);
  }

  Future<Map<String, dynamic>> put(
    String path,
    Map<String, dynamic> body, {
    Map<String, String>? extraHeaders,
  }) async {
    final res = await http
        .put(
          _uri(path),
          headers: await _headers(extraHeaders),
          body: jsonEncode(body),
        )
        .timeout(_timeout);
    return _decode(res, path: path);
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? body,
  }) async {
    final res = await http
        .patch(
          _uri(path, query),
          headers: await _headers(),
          body: body != null ? jsonEncode(body) : null,
        )
        .timeout(_timeout);
    return _decode(res, path: path);
  }

  Future<Map<String, dynamic>> delete(String path) async {
    final res = await http
        .delete(_uri(path), headers: await _headers())
        .timeout(_timeout);
    return _decode(res, path: path);
  }

  Future<Map<String, dynamic>> uploadBytes(
    String path, {
    required List<int> bytes,
    required String filename,
    Map<String, String>? fields,
    Map<String, String>? extraHeaders,
  }) async {
    final req = http.MultipartRequest('POST', _uri(path));
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(MasterConfig.tokenKey) ??
        prefs.getString('platform_auth_token') ??
        prefs.getString('auth_token');
    if (token != null && token.isNotEmpty) {
      req.headers['Authorization'] = 'Bearer $token';
    }
    if (extraHeaders != null) {
      req.headers.addAll(extraHeaders);
    }
    if (fields != null) {
      req.fields.addAll(fields);
    }
    req.files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final streamed = await req.send();
    final res = await http.Response.fromStream(streamed);
    return _decode(res, path: path);
  }

  Future<String> postAiStream(String path, Map<String, dynamic> body) async {
    final res = await http.post(
      _uri(path),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    if (res.statusCode == 401) {
      _maybeNotifyUnauthorized(path, res);
      throw const MasterApiException(401, 'Session expired');
    }
    if (res.statusCode >= 400) {
      throw MasterApiException(res.statusCode, 'AI request failed (${res.statusCode})');
    }
    return res.body;
  }
}

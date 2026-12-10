import 'package:flutter/foundation.dart' show kIsWeb;

class MasterConfig {
  MasterConfig._();

  static const String tokenKey = 'shamiit_master_token';
  static const String userKey = 'shamiit_master_user';
  static const String themeModeKey = 'shamiit_master_theme';
  static const String accentHexKey = 'shamiit_master_accent';

  static String _baseUrl = 'http://127.0.0.1:9000';

  static String get baseUrl => _baseUrl;

  static String resolveWebBaseUrl(Uri uri) {
    final isLocal = uri.host == 'localhost' || uri.host == '127.0.0.1';
    if (isLocal && uri.port != 9080 && uri.port != 80 && uri.port != 443) {
      return '${uri.scheme}://${uri.host}:9000';
    }
    return uri.origin.startsWith('http') ? uri.origin : _baseUrl;
  }

  static Future<void> initialize() async {
    const envUrl = String.fromEnvironment('MASTER_API_URL');
    if (envUrl.isNotEmpty) {
      _baseUrl = envUrl.replaceAll(RegExp(r'/+$'), '');
      return;
    }
    if (kIsWeb) {
      _baseUrl = resolveWebBaseUrl(Uri.base);
    }
  }

  static void setBaseUrlForTest(String url) {
    _baseUrl = url;
  }
}

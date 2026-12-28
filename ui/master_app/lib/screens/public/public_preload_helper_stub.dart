import 'dart:convert';

Future<Map<String, dynamic>?> takePreloadedJson(String key) async => null;

Map<String, dynamic>? decodePreloadedMap(String raw) {
  if (raw.isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}

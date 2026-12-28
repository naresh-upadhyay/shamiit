import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('__shamiitTakePreload')
external JSPromise<JSString?> _shamiitTakePreload(JSString key);

Future<Map<String, dynamic>?> takePreloadedJson(String key) async {
  try {
    if (!globalContext.has('__shamiitTakePreload')) return null;
    final jsRaw = await _shamiitTakePreload(key.toJS)
        .toDart
        .timeout(const Duration(seconds: 6), onTimeout: () => null);
    final raw = jsRaw?.toDart;
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}

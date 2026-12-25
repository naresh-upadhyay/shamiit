import 'dart:convert';
import 'package:http/http.dart' as http;

class MobileLookupOption {
  final String code;
  final String label;

  const MobileLookupOption({required this.code, required this.label});

  factory MobileLookupOption.fromJson(Map<String, dynamic> j) {
    final code = (j['code'] ?? j['value_code'] ?? j['label'] ?? j['value_name'] ?? '').toString().trim();
    final label = (j['label'] ?? j['value_name'] ?? code).toString().trim();
    return MobileLookupOption(code: code, label: label);
  }
}

/// Lightweight, zero-dependency lookup cache for standalone mobile apps.
/// Fetches non-sensitive enum values from `/api/public/lookups/{KEY}` and
/// deduplicates strictly by normalized code and label.
class MobileLookupService {
  MobileLookupService._();
  static final MobileLookupService instance = MobileLookupService._();

  final Map<String, List<MobileLookupOption>> _cache = {};

  List<MobileLookupOption> _dedup(Iterable<MobileLookupOption> items) {
    final seenCodes = <String>{};
    final seenLabels = <String>{};
    final out = <MobileLookupOption>[];
    for (final it in items) {
      final cu = it.code.trim().toUpperCase();
      final lu = it.label.trim().toUpperCase();
      if ((cu.isEmpty && lu.isEmpty) || seenCodes.contains(cu) || seenLabels.contains(lu)) continue;
      seenCodes.add(cu);
      seenLabels.add(lu);
      out.add(it);
    }
    return out;
  }

  List<MobileLookupOption> cached(String keyCode, {required List<MobileLookupOption> fallback}) {
    final hit = _cache[keyCode.trim().toUpperCase()];
    if (hit != null && hit.isNotEmpty) return hit;
    return _dedup(fallback);
  }

  Future<void> preload(String baseUrl, List<String> keyCodes) async {
    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleanBase.isEmpty) return;
    final apiPrefix = cleanBase.endsWith('/api') ? cleanBase : '$cleanBase/api';
    await Future.wait(keyCodes.map((k) async {
      final upper = k.trim().toUpperCase();
      if (upper.isEmpty) return;
      try {
        final uri = Uri.parse('$apiPrefix/public/lookups/$upper');
        final res = await http.get(uri).timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final body = jsonDecode(res.body);
          if (body is Map && body['data'] is Map) {
            final vals = (body['data']['values'] as List<dynamic>? ?? [])
                .whereType<Map>()
                .map((e) => MobileLookupOption.fromJson(Map<String, dynamic>.from(e)))
                .toList();
            final dedup = _dedup(vals);
            if (dedup.isNotEmpty) {
              _cache[upper] = dedup;
            }
          }
        }
      } catch (_) {}
    }));
  }
}

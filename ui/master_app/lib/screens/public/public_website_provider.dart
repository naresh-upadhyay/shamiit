import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shamiit_core/shamiit_core.dart';

class PublicWebsiteData {
  final bool loaded;
  final Map<String, dynamic> globalSettings;
  final Map<String, dynamic> bookingSettings;
  final Map<String, dynamic> careersSettings;
  final Map<String, Map<String, dynamic>> pagesByKey;
  final List<Map<String, dynamic>> products;
  final List<Map<String, dynamic>> services;
  final List<Map<String, dynamic>> industries;
  final List<Map<String, dynamic>> portfolio;
  final List<Map<String, dynamic>> faqs;
  final Map<String, dynamic> stats;
  final List<Map<String, dynamic>> plans;

  const PublicWebsiteData({
    this.loaded = false,
    this.globalSettings = const {},
    this.bookingSettings = const {},
    this.careersSettings = const {},
    this.pagesByKey = const {},
    this.products = const [],
    this.services = const [],
    this.industries = const [],
    this.portfolio = const [],
    this.faqs = const [],
    this.stats = const {},
    this.plans = const [],
  });

  Map<String, dynamic> page(String key) => pagesByKey[key] ?? const {};
}

class PublicWebsiteNotifier extends StateNotifier<PublicWebsiteData> {
  PublicWebsiteNotifier() : super(const PublicWebsiteData()) {
    load();
  }

  Future<void> load({bool force = false}) async {
    if (state.loaded && !force) return;
    try {
      final results = await Future.wait([
        MasterApiService().get('/api/public/website/bootstrap').catchError((_) => <String, dynamic>{}),
        MasterApiService().get('/api/public/overview').catchError((_) => <String, dynamic>{}),
      ]);

      final boot = (results[0]['data'] as Map<String, dynamic>?) ?? {};
      final ov = (results[1]['data'] as Map<String, dynamic>?) ?? {};
      final settings = Map<String, dynamic>.from(boot['settings'] as Map? ?? {});

      final pagesMap = <String, Map<String, dynamic>>{};
      for (final raw in (boot['pages'] as List<dynamic>? ?? [])) {
        if (raw is Map && raw['page_key'] != null) {
          pagesMap['${raw['page_key']}'] = Map<String, dynamic>.from(raw);
        }
      }

      List<Map<String, dynamic>> listOf(dynamic v) => (v as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      state = PublicWebsiteData(
        loaded: true,
        globalSettings: Map<String, dynamic>.from(settings['global'] as Map? ?? {}),
        bookingSettings: Map<String, dynamic>.from(settings['booking'] as Map? ?? {}),
        careersSettings: Map<String, dynamic>.from(settings['careers'] as Map? ?? {}),
        pagesByKey: pagesMap,
        products: listOf(boot['products']),
        services: listOf(boot['services']),
        industries: listOf(boot['industries']),
        portfolio: listOf(boot['portfolio']),
        faqs: listOf(boot['faqs']),
        stats: Map<String, dynamic>.from(ov['stats'] as Map? ?? {}),
        plans: listOf(ov['plans']),
      );
    } catch (_) {
      state = const PublicWebsiteData(loaded: true);
    }
  }
}

final publicWebsiteProvider =
    StateNotifierProvider<PublicWebsiteNotifier, PublicWebsiteData>(
  (_) => PublicWebsiteNotifier(),
);

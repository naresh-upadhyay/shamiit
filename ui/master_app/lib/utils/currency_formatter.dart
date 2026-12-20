/// Locale-aware currency formatter driven by DB store/global settings.
class CurrencyFormatter {
  CurrencyFormatter._();

  static const Map<String, String> _symbols = <String, String>{
    'INR': '₹',
    'USD': r'$',
    'EUR': '€',
    'GBP': '£',
    'AED': 'AED ',
    'SGD': 'S\$',
  };

  static String codeFromSettings(Map<String, dynamic> settings) {
    final raw = (settings['currency_code'] ?? settings['currency'] ?? 'INR')
        .toString()
        .trim()
        .toUpperCase();
    return raw.isEmpty ? 'INR' : raw;
  }

  static String symbolFor(String code) =>
      _symbols[code.trim().toUpperCase()] ?? '${code.trim().toUpperCase()} ';

  static String format(
    dynamic amount, {
    String currencyCode = 'INR',
    bool showCodeSuffix = false,
  }) {
    final raw = '${amount ?? ''}'.trim();
    if (raw.isEmpty) return '';
    final sym = symbolFor(currencyCode);
    final parsed = num.tryParse(raw.replaceAll(',', ''));
    final formattedNum = parsed == null
        ? raw
        : (parsed % 1 == 0 ? parsed.toInt().toString() : parsed.toStringAsFixed(2));
    return showCodeSuffix
        ? '$sym$formattedNum ${currencyCode.toUpperCase()}'
        : '$sym$formattedNum';
  }
}

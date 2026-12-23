import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/config/app_config.dart';

void main() {
  tearDown(() => AppConfig.resetForTesting());

  test('AppConfig dynamic URL helpers follow active portal origin', () {
    AppConfig.configureForTesting(
      useLiveApi: true,
      webSameOrigin: 'https://partner.example.org/',
    );

    expect(AppConfig.portalOrigin, 'https://partner.example.org');
    expect(
      AppConfig.buildPortalUrl('/notices/abc-123'),
      'https://partner.example.org/notices/abc-123',
    );
    expect(
      AppConfig.buildPortalUrl('notices/abc-123'),
      'https://partner.example.org/notices/abc-123',
    );
    expect(
      AppConfig.isSameOriginUrl('https://partner.example.org/products'),
      isTrue,
    );
    expect(
      AppConfig.isSameOriginUrl('https://other.example.net/products'),
      isFalse,
    );
    expect(
      AppConfig.toRelativeIfSameOrigin(
        'https://partner.example.org/products?tab=1#top',
      ),
      '/products?tab=1#top',
    );
    expect(
      AppConfig.toRelativeIfSameOrigin('https://other.example.net/about'),
      'https://other.example.net/about',
    );
  });
}

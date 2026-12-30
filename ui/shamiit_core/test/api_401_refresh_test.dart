import 'package:flutter_test/flutter_test.dart';
import 'package:shamiit_core/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Master shamiit_core ApiService 401 refresh helpers', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      ApiService.isPlatformMode = true;
    });

    test('isAuthOrPublicEndpoint excludes auth/refresh and public routes', () {
      expect(ApiService.isAuthOrPublicEndpoint('/api/auth/login'), isTrue);
      expect(ApiService.isAuthOrPublicEndpoint('/api/auth/refresh'), isTrue);
      expect(ApiService.isAuthOrPublicEndpoint('/api/public/careers'), isTrue);
      expect(ApiService.isAuthOrPublicEndpoint('/api/health'), isTrue);
      expect(ApiService.isAuthOrPublicEndpoint('/api/work/items'), isFalse);
    });

    test('tryRefreshTokenOnce returns null cleanly when no refresh token stored', () async {
      final tok = await ApiService().tryRefreshTokenOnce();
      expect(tok, isNull);
    });
  });
}

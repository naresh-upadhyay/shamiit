import 'package:flutter_test/flutter_test.dart';
import 'package:master_shamiit_com/utils/oauth_callback_store.dart';

void main() {
  test('OAuthCallbackStore detects query and fragment OAuth params', () {
    expect(
      OAuthCallbackStore.containsOAuthParams(
        Uri.parse('https://shamiit.com/login#oauth_ticket=abc&provider=google'),
      ),
      isTrue,
    );
    expect(
      OAuthCallbackStore.containsOAuthParams(
        Uri.parse('https://shamiit.com/login?oauth_error=failed'),
      ),
      isTrue,
    );
    expect(
      OAuthCallbackStore.containsOAuthParams(
        Uri.parse('https://shamiit.com/login#oauth_error=frag_err'),
      ),
      isTrue,
    );
    expect(
      OAuthCallbackStore.containsOAuthParams(
        Uri.parse('https://shamiit.com/login'),
      ),
      isFalse,
    );
    expect(
      OAuthCallbackStore.containsOAuthParams(
        Uri.parse('https://shamiit.com/platform/dashboard'),
      ),
      isFalse,
    );
  });
}

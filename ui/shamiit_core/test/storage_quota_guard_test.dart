import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shamiit_core/utils/storage_quota_guard.dart';

void main() {
  group('StorageQuotaGuard', () {
    test('compactUserForStorage strips bloated RBAC keys and huge base64 avatars', () {
      final hugeAvatar = 'data:image/png;base64,${'A' * 6000}';
      final raw = <String, dynamic>{
        'id': 'u-123',
        'email': 'owner@shamiit.com',
        'full_name': 'Naresh Upadhyay',
        'role': 'platform_owner',
        'avatar_url': hugeAvatar,
        'permissions': List.generate(400, (i) => 'perm.$i'),
        'effective_rbac': {'screens': ['a', 'b']},
        'screens': List.generate(200, (i) => 'scr_$i'),
        'crud': {'x': true},
      };

      final compact = StorageQuotaGuard.compactUserForStorage(raw);
      expect(compact['id'], 'u-123');
      expect(compact['email'], 'owner@shamiit.com');
      expect(compact['full_name'], 'Naresh Upadhyay');
      expect(compact['role'], 'platform_owner');
      expect(compact.containsKey('avatar_url'), isFalse);
      expect(compact.containsKey('permissions'), isFalse);
      expect(compact.containsKey('effective_rbac'), isFalse);
      expect(compact.containsKey('screens'), isFalse);
      expect(compact.containsKey('crud'), isFalse);
    });

    test('flushOldStorageOnLogin clears stale user data but preserves device theme prefs', () async {
      SharedPreferences.setMockInitialValues({
        'shamiit_master_user': '{"id":"old-user"}',
        'platform_user_json': '{"id":"old-user"}',
        'user_data': '{"id":"old-user"}',
        'old_cached_blob': 'x' * 1000,
        'shamiit_master_theme': 'Dark',
        'shamiit_master_accent': '#10B981',
      });
      final prefs = await SharedPreferences.getInstance();
      await StorageQuotaGuard.flushOldStorageOnLogin(prefs);

      expect(prefs.getString('shamiit_master_user'), isNull);
      expect(prefs.getString('platform_user_json'), isNull);
      expect(prefs.getString('user_data'), isNull);
      expect(prefs.getString('old_cached_blob'), isNull);
      expect(prefs.getString('shamiit_master_theme'), 'Dark');
      expect(prefs.getString('shamiit_master_accent'), '#10B981');
    });

    test('safeSetString persists compacted JSON cleanly', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final ok = await StorageQuotaGuard.safeSetString(
        prefs,
        'shamiit_master_user',
        StorageQuotaGuard.encodeUserCompact({'id': 'u-1', 'full_name': 'Test'}),
      );
      expect(ok, isTrue);
      expect(prefs.getString('shamiit_master_user'), contains('u-1'));
    });
  });
}

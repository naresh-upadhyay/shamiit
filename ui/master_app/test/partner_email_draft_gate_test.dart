import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:master_shamiit_com/screens/public/partner_onboarding/partner_onboarding_state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PartnerOnboardingSession email-verified draft gate', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await PartnerOnboardingSession.instance.clearDraft();
    });

    test('preselected plan and local pre-draft persist locally without creating DB draft', () async {
      final sess = PartnerOnboardingSession.instance;
      expect(sess.hasVerifiedDraft, isFalse);
      expect(sess.applicationId, isNull);

      await sess.setPreselectedPlanCode('edushamiit_premium');
      await sess.saveLocalPreDraft({
        'registration_type': 'individual',
        'full_name': 'Aarav Sharma',
        'email': 'aarav@example.com',
        // Sensitive fields must NEVER be persisted in local pre-draft prefs
        'pan_number': 'ABCDE1234F',
        'aadhaar_number': '456789012345',
      });

      expect(sess.preselectedPlanCode, 'edushamiit_premium');
      expect(sess.localPreDraft['full_name'], 'Aarav Sharma');
      expect(sess.localPreDraft.containsKey('pan_number'), isFalse);
      expect(sess.localPreDraft.containsKey('aadhaar_number'), isFalse);
      expect(sess.applicationId, isNull);
      expect(sess.hasVerifiedDraft, isFalse);
    });

    test('step saves and mobile OTP fail closed before email OTP verification', () async {
      final sess = PartnerOnboardingSession.instance;
      await expectLater(
        () => sess.sendOtp(channel: 'mobile', targetValue: '9876543210'),
        throwsException,
      );
      await expectLater(
        () => sess.savePersonalDetails({'full_name': 'No Email Yet'}),
        throwsException,
      );
      await expectLater(
        () => sess.saveFinancialDetails({'funding_type': 'self_funded'}),
        throwsException,
      );
      await expectLater(
        () => sess.selectZone({'wants_dedicated_zone': false}),
        throwsException,
      );
      await expectLater(
        () => sess.selectPlan('edushamiit_starter'),
        throwsException,
      );
    });
  });
}

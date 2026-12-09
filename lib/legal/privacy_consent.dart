import 'package:shared_preferences/shared_preferences.dart';

const _kPrivacyConsentKey = 'privacy_policy_accepted_v1';

/// 国内应用商店常见的首次隐私同意状态。
class PrivacyConsent {
  PrivacyConsent._();

  static Future<bool> isAccepted() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_kPrivacyConsentKey) == true;
  }

  static Future<void> accept() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kPrivacyConsentKey, true);
  }
}

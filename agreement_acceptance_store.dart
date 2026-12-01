import 'package:shared_preferences/shared_preferences.dart';

import 'legal_policy_versions.dart';

abstract final class AgreementAcceptanceStore {
  static const _preferenceKey = 'accepted_user_agreement_version';
  static const currentVersion = LegalPolicyVersions.terms;

  static Future<bool> hasAcceptedCurrentVersion() async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_preferenceKey) == currentVersion;
  }

  static Future<void> acceptCurrentVersion() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(_preferenceKey, currentVersion);
    if (!saved) {
      throw StateError('Could not save the user agreement acceptance.');
    }
  }
}

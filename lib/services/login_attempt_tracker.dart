import 'package:shared_preferences/shared_preferences.dart';

class LoginAttemptTracker {
  LoginAttemptTracker(this._preferences);

  static const captchaThreshold = 5;
  static const failureWindow = Duration(minutes: 10);
  static const _storageKey = 'failed_email_password_login_attempts';

  final SharedPreferences _preferences;

  Future<int> failedAttemptsWithinWindow({DateTime? now}) async {
    final timestamps = await _recentTimestamps(now ?? DateTime.now());
    return timestamps.length;
  }

  Future<bool> requiresCaptcha({DateTime? now}) async {
    return await failedAttemptsWithinWindow(now: now) >= captchaThreshold;
  }

  Future<int> recordFailedAttempt({DateTime? now}) async {
    final currentTime = now ?? DateTime.now();
    final timestamps = await _recentTimestamps(currentTime);
    timestamps.add(currentTime.toUtc().millisecondsSinceEpoch);
    await _saveTimestamps(timestamps);
    return timestamps.length;
  }

  Future<void> clearFailures() async {
    await _preferences.remove(_storageKey);
  }

  Future<List<int>> _recentTimestamps(DateTime now) async {
    final nowMilliseconds = now.toUtc().millisecondsSinceEpoch;
    final oldestAllowed =
        nowMilliseconds - failureWindow.inMilliseconds;
    final stored = _preferences.getStringList(_storageKey) ?? const [];
    final recent = <int>[];

    for (final value in stored) {
      final timestamp = int.tryParse(value);
      if (timestamp != null &&
          timestamp > oldestAllowed &&
          timestamp <= nowMilliseconds) {
        recent.add(timestamp);
      }
    }

    final normalized = recent.map((timestamp) => '$timestamp').toList();
    var changed = normalized.length != stored.length;
    if (!changed) {
      for (var index = 0; index < stored.length; index++) {
        if (stored[index] != normalized[index]) {
          changed = true;
          break;
        }
      }
    }
    if (changed) {
      final saved = await _preferences.setStringList(_storageKey, normalized);
      if (!saved) {
        throw Exception('Could not update the local login-attempt counter.');
      }
    }
    return recent;
  }

  Future<void> _saveTimestamps(List<int> timestamps) async {
    final saved = await _preferences.setStringList(
      _storageKey,
      timestamps.map((timestamp) => '$timestamp').toList(),
    );
    if (!saved) {
      throw Exception('Could not save the local login-attempt counter.');
    }
  }
}

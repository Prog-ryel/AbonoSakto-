abstract final class SupabaseConfig {
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://evwwvghffiachqqnthuu.supabase.co',
  );
  static const anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImV2d3d2Z2hmZmlhY2hxcW50aHV1Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTQxNDEyMjIsImV4cCI6MjEwOTcxNzIyMn0.bsFsT_YXgmYZyAJDOW5gjxiSv9IvDpCqKfY7tclVmwY',
  );

  static const googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '190589597976-9om31jmhi0a6t0a7bser60ibknr9mspg.apps.googleusercontent.com',
  );
  static const passwordResetRedirect = 'abonosakto://login-callback/';
  static const turnstilePageUrl = String.fromEnvironment(
    'TURNSTILE_PAGE_URL',
    defaultValue:
        'https://abonosakto-turnstile.ryellmaghanoy.workers.dev/',
  );
  static bool passwordRecoveryPending = false;

  static bool detectAuthCallback(Uri uri) {
    Map<String, String> fragment;
    try {
      fragment = Uri.splitQueryString(uri.fragment);
    } on FormatException {
      fragment = const {};
    }
    final parameters = {...uri.queryParameters, ...fragment};
    final isAuthCallback = const [
      'access_token',
      'code',
      'error',
      'error_code',
      'error_description',
    ].any(parameters.containsKey);
    if (isAuthCallback && parameters['type'] == 'recovery') {
      passwordRecoveryPending = true;
    }
    return isAuthCallback;
  }

  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;
}

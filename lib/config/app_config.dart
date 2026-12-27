import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  static String? _env(String key) =>
      dotenv.isInitialized ? dotenv.env[key] : null;

  static String get appName => _env('APP_NAME') ?? 'Save Later';
  static String get supportEmail =>
      _env('SUPPORT_EMAIL') ?? 'support@savelater.app';
  static String get howToUrl =>
      _env('HOW_TO_URL') ?? 'https://savelater.app/howto';
  static String get privacyPolicyUrl =>
      _env('PRIVACY_POLICY_URL') ?? 'https://savelater.app/privacy';
  static String get termsOfServiceUrl =>
      _env('TERMS_OF_SERVICE_URL') ?? 'https://savelater.app/terms';
  static String get playStoreUrl =>
      _env('PLAY_STORE_URL') ??
      'https://play.google.com/store/apps/details?id=app.savelater.app';
  static String get githubRepo =>
      _env('GITHUB_REPO') ?? 'upmanyu430/Save-Later';
}

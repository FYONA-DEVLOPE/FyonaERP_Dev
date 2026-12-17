/// Build-time configuration. The app holds no secret: only the server address.
/// `--dart-define=PARTNERS_API=https://api.fyonacompany.com/api/v1`
class AppConfig {
  AppConfig._();

  static const String api = String.fromEnvironment(
    'PARTNERS_API',
    defaultValue: 'https://qa.fyonacompany.com:18843/api/v1',
  );

  /// `--dart-define=PARTNERS_FLAVOR=dev`: the development copy (name shows it).
  static const bool dev = String.fromEnvironment('PARTNERS_FLAVOR') == 'dev';

  static const String version = String.fromEnvironment('FLUTTER_BUILD_NAME', defaultValue: '1.0.0');

  /// From pubspec.yaml (`version: x.y.z+build`): the in-app update compares it.
  static const int build = int.fromEnvironment('FLUTTER_BUILD_NUMBER', defaultValue: 0);
}

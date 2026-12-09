/// Centralized backend configuration.
///
/// The Android emulator reaches the host machine through `10.0.2.2`. A physical device must pass
/// the host's LAN address at build time:
///
/// `flutter run --dart-define=BACKEND_BASE_URL=http://192.168.1.20:8000`
class ApiConfig {
  const ApiConfig._();

  static const String defaultBaseUrl = 'https://tuklas-lokal.onrender.com';

  /// The base URL selected by `--dart-define`, defaulting to the Android emulator host.
  static Uri get baseUri {
    const configured = String.fromEnvironment(
      'BACKEND_BASE_URL',
      defaultValue: defaultBaseUrl,
    );
    return parseBaseUrl(configured);
  }

  /// Validates an absolute HTTP(S) base URL and rejects query strings/fragments.
  static Uri parseBaseUrl(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed);
    if (trimmed.isEmpty ||
        uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw FormatException(
        'BACKEND_BASE_URL must be an absolute http(s) URL, e.g. '
        'http://10.0.2.2:8000.',
      );
    }
    if (uri.hasQuery || uri.hasFragment) {
      throw const FormatException(
        'BACKEND_BASE_URL must not contain a query string or fragment.',
      );
    }
    return uri;
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:tuklas_lokal/config/api_config.dart';

void main() {
  test('default base URL targets the Android emulator host', () {
    expect(ApiConfig.defaultBaseUrl, 'http://10.0.2.2:8000');
    expect(ApiConfig.baseUri.toString(), ApiConfig.defaultBaseUrl);
  });

  test('accepts a physical-device LAN base URL', () {
    final uri = ApiConfig.parseBaseUrl('http://192.168.1.20:8000');

    expect(uri.host, '192.168.1.20');
    expect(uri.port, 8000);
    expect(uri.scheme, 'http');
  });

  test('rejects malformed or unsafe base URLs', () {
    for (final raw in [
      '',
      '10.0.2.2:8000',
      'ftp://10.0.2.2:8000',
      'http://',
      'http://10.0.2.2:8000?debug=true',
      'http://10.0.2.2:8000#fragment',
    ]) {
      expect(
        () => ApiConfig.parseBaseUrl(raw),
        throwsFormatException,
        reason: 'Expected "$raw" to be rejected',
      );
    }
  });
}

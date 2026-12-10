import 'dart:async';
import 'dart:convert';
import 'dart:io';

final profileUrlBody = jsonEncode({
  'name': 'HTTPS Profile',
  'settings': jsonEncode(
      {'settings': '{\r\n  // URL 😀\r\n  "editor.fontSize": 21\r\n}\r\n'}),
  'tasks': jsonEncode({'tasks': '{"version":"2.0.0","tasks":[]}'}),
});

/// Test-only trust for a loopback certificate. Production uses platform trust.
class ProfileTestHttps extends HttpOverrides {
  ProfileTestHttps._(this._server, this._trust);

  static const _certificate =
      'test/fixtures/profile_url_tls/loopback-test-certificate.pem';
  static const _key = 'test/fixtures/profile_url_tls/loopback-test-key.pem';

  final HttpServer _server;
  final SecurityContext _trust;

  static Future<ProfileTestHttps> bind(
    FutureOr<void> Function(HttpRequest) handle,
  ) async {
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChain(_certificate)
        ..usePrivateKey(_key),
    );
    server.listen((request) async {
      try {
        await handle(request);
      } on IOException {
        // The caller can cancel while the server is preparing a response.
      }
    });
    return ProfileTestHttps._(
      server,
      SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates(_certificate),
    );
  }

  String url(String path) => 'https://127.0.0.1:${_server.port}$path';

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(_trust);

  Future<void> close() async {
    await _server.close(force: true);
  }
}

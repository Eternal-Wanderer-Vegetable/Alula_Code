import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'profile_test_https.dart';

const testProfileGistId = '0123456789abcdef0123456789abcdef';
const testProfileGistUrl = 'https://gist.github.com/octocat/$testProfileGistId';
const testProfileGistShare =
    'https://vscode.dev/editor/profile/github/$testProfileGistId';

Map<String, Object> gistFile(
  String content, {
  bool truncated = false,
  String encoding = 'utf-8',
}) =>
    {'content': content, 'truncated': truncated, 'encoding': encoding};

String gistEnvelope(Map<String, Object> files) => jsonEncode({
      'id': testProfileGistId,
      'html_url': testProfileGistUrl,
      'files': files,
    });

/// Routes the app's GitHub API requests to the same trusted loopback TLS
/// server used by the generic URL tests. No production network settings change.
class ProfileTestGists extends HttpOverrides {
  ProfileTestGists(this._server);

  final ProfileTestHttps _server;

  static Future<ProfileTestGists> bind(
      FutureOr<void> Function(HttpRequest) handler) async {
    return ProfileTestGists(await ProfileTestHttps.bind(handler));
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      _GistClient(_server, _server.createHttpClient(context));

  Future<void> close() => _server.close();
}

class _GistClient implements HttpClient {
  _GistClient(this._server, this._client);

  final ProfileTestHttps _server;
  final HttpClient _client;

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    if (url.origin != 'https://api.github.com' ||
        url.pathSegments.length != 2 ||
        url.pathSegments.first != 'gists') {
      throw StateError('Unexpected Gist request: $url');
    }
    return _client.getUrl(Uri.parse(_server.url(url.path)));
  }

  @override
  void close({bool force = false}) => _client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

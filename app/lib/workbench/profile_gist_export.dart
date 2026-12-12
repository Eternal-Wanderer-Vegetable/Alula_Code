import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'code_profile_import.dart';
import 'profile_gist_import.dart';

typedef ProfileGistExportResult = ({String id, Uri gistUrl, Uri shareUrl});

class ProfileGistExporter {
  ProfileGistExporter({Future<String?> Function()? readToken})
      : _readToken = readToken;

  static const _timeout = Duration(seconds: 15);
  static const _unconfirmed = FormatException('无法确认 Gist 是否已创建，请先核对 GitHub。');
  final Future<String?> Function()? _readToken;
  final HttpClient _client = HttpClient();
  Process? _cli;
  String? _token;
  bool _closed = false;

  Future<String> authorize() async {
    try {
      return await _authorize().timeout(_timeout);
    } on TimeoutException {
      close();
      throw const FormatException('检查 GitHub 会话超时。');
    } on IOException {
      throw const FormatException('无法验证 GitHub 会话，请检查网络连接。');
    }
  }

  Future<String> _authorize() async {
    final token = (await (_readToken?.call() ?? _readCliToken()))?.trim();
    if (token == null ||
        token.isEmpty ||
        token.length > 512 ||
        RegExp(r'\s').hasMatch(token)) {
      throw const FormatException('没有可用的 GitHub CLI 会话。');
    }
    final response = await _send('GET', '/user', token);
    if (response.statusCode != HttpStatus.ok) {
      throw switch (response.statusCode) {
        HttpStatus.unauthorized => const FormatException('GitHub 会话已失效或授权被拒绝。'),
        HttpStatus.forbidden => const FormatException('GitHub 拒绝验证此会话。'),
        final status => FormatException('无法验证 GitHub 会话 (HTTP $status)。'),
      };
    }
    final scopes = (response.headers.value('x-oauth-scopes') ?? '')
        .split(',')
        .map((scope) => scope.trim())
        .toSet();
    if (!scopes.contains('gist') ||
        (!scopes.contains('user:email') && !scopes.contains('user'))) {
      throw const FormatException('GitHub 会话需要 gist 和 user:email 权限。');
    }
    final user = await _readJson(response);
    if (_closed) throw const FormatException('已取消 GitHub Gist 导出。');
    if (user case {'login': final String login} when login.isNotEmpty) {
      _token = token;
      return login;
    }
    throw const FormatException('GitHub 响应缺少有效的账号。');
  }

  Future<ProfileGistExportResult> create(
      String filename, String contents) async {
    final token = _token;
    if (token == null) throw const FormatException('请先验证 GitHub 会话。');
    if (utf8.encode(contents).length > 1000000) {
      throw const FormatException('所选内容超过 GitHub Gist 的 1 MB 完整读回上限。');
    }
    _token = null;
    try {
      return await _create(token, filename, contents).timeout(_timeout);
    } on TimeoutException {
      throw _unconfirmed;
    } on IOException {
      throw _unconfirmed;
    } finally {
      close();
    }
  }

  Future<ProfileGistExportResult> _create(
    String token,
    String filename,
    String contents,
  ) async {
    final response = await _send('POST', '/gists', token, body: {
      'public': false,
      'files': {
        filename: {'content': contents},
      },
    });
    if (response.statusCode != HttpStatus.created) {
      final status = response.statusCode;
      if (status >= 500) {
        throw FormatException(
            'GitHub 返回 HTTP $status。无法确认 Gist 是否已创建，请先核对 GitHub。');
      }
      if (status == HttpStatus.unauthorized || status == HttpStatus.forbidden) {
        throw FormatException('GitHub 拒绝创建 Gist (HTTP $status)。');
      }
      throw FormatException('GitHub Gist 创建失败 (HTTP $status)。');
    }
    final Object? created;
    try {
      created = await _readJson(response);
    } on FormatException {
      throw _unconfirmed;
    }
    if (created
        case {
          'id': final String id,
          'html_url': final String link,
          'public': false,
        }) {
      final gistUrl = Uri.tryParse(link);
      if (gistUrl != null &&
          gistUrl.scheme == 'https' &&
          gistUrl.host == 'gist.github.com' &&
          githubProfileGistId(link) == id &&
          gistUrl.pathSegments.lastOrNull == id) {
        return (
          id: id,
          gistUrl: gistUrl,
          shareUrl: Uri.https('vscode.dev', '/profile/github/$id'),
        );
      }
    }
    throw _unconfirmed;
  }

  Future<HttpClientResponse> _send(
    String method,
    String path,
    String token, {
    Map<String, Object?>? body,
  }) async {
    if (_closed) throw const FormatException('已取消 GitHub Gist 导出。');
    final request =
        await _client.openUrl(method, Uri.https('api.github.com', path));
    request
      ..followRedirects = false
      ..headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
      ..headers.set(HttpHeaders.userAgentHeader, 'Alula Code')
      ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    if (body != null) {
      final encoded = utf8.encode(jsonEncode(body));
      request.headers.contentType = ContentType.json;
      request.contentLength = encoded.length;
      request.add(encoded);
    }
    return request.close();
  }

  Future<Object?> _readJson(HttpClientResponse response) async {
    final bytes = BytesBuilder(copy: false);
    await for (final segment in response) {
      if (segment.length > codeProfileMaxBytes - bytes.length) {
        throw const FormatException('GitHub 响应超过 4 MiB。');
      }
      bytes.add(segment);
    }
    return jsonDecode(utf8.decode(bytes.takeBytes()));
  }

  Future<String?> _readCliToken() async {
    final Process process;
    try {
      process = await Process.start(
        Platform.isWindows ? 'gh.exe' : 'gh',
        ['auth', 'token', '--hostname', 'github.com'],
        environment: {'GH_PROMPT_DISABLED': '1'},
      );
    } on ProcessException {
      throw const FormatException('未找到 GitHub CLI，无法读取 GitHub 会话。');
    }
    if (_closed) {
      process.kill();
      return null;
    }
    _cli = process;
    try {
      final output = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr.drain<void>();
      final status = await process.exitCode;
      await errors;
      final token = await output;
      return status == 0 ? token : null;
    } finally {
      _cli = null;
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _token = null;
    _cli?.kill();
    _client.close(force: true);
  }
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../bridge/alula_core.dart';

class GitHubGitSettings {
  GitHubGitSettings(Object? Function(String) value)
      : authentication = value('github.gitAuthentication') != false,
        ssh = value('github.gitProtocol') == 'ssh';

  final bool authentication;
  final bool ssh;

  // The protocol preference applies to generated URLs. Never rewrite a
  // user's existing remote or an explicit clone URL.
  String remote(String name) {
    if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9-]{0,38}/[a-zA-Z0-9_.-]{1,100}$')
            .hasMatch(name) ||
        const ['.', '..'].contains(name.split('/').last)) {
      throw const FormatException('无效的 GitHub 仓库名称。');
    }
    return ssh ? 'git@github.com:$name.git' : 'https://github.com/$name.git';
  }
}

enum GitHubAuthFailure implements Exception {
  missing('未找到 GitHub CLI。可安装后登录，也可以手动输入。'),
  signedOut('没有可用账户。请在 GitHub CLI 中登录后重试。'),
  expired('所选 GitHub 会话已失效或已更改，请重新登录。'),
  denied('GitHub 拒绝访问，请检查账户权限。'),
  rateLimited('GitHub 已限制请求频率，请稍后重试。'),
  notFound('找不到仓库或没有访问权限。'),
  unavailable('无法验证 GitHub 会话，请检查网络和 GitHub CLI。');

  const GitHubAuthFailure(this.message);
  final String message;
}

abstract interface class GitHubAccountProvider {
  Future<List<String>> accounts();
  Future<GitHubGitSession> authorize(String login);
}

bool _validLogin(String value) =>
    RegExp(r'^[A-Za-z0-9][A-Za-z0-9-]{0,38}$').hasMatch(value);

/// A single operation owns a session. Neither the window nor the account
/// picker retains its credential, and failures do not carry HTTP bodies.
class GitHubGitSession {
  GitHubGitSession._(this.login, this._credential);
  final String login;
  String? _credential;

  final _requests = <HttpClient>{};
  void close() {
    _credential = null;
    for (final client in _requests) {
      client.close(force: true);
    }
    _requests.clear();
  }

  Future<Object?> read(String path, {Map<String, String>? query}) =>
      _request(path, query: query);

  Future<Object?> _request(String path,
      {Map<String, String>? query, Map<String, Object>? creation}) async {
    final token = _credential;
    if (token == null) throw GitHubAuthFailure.expired;
    if (_requests.length >= 3) throw GitHubAuthFailure.unavailable;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    _requests.add(client);
    Future<Object?> request() async {
      final uri = Uri.https('api.github.com', path, query);
      final req = creation == null
          ? await client.getUrl(uri)
          : await client.postUrl(uri);
      if (_credential == null) throw GitHubAuthFailure.expired;
      req
        ..followRedirects = false
        ..headers.set(HttpHeaders.userAgentHeader, 'Alula Code')
        ..headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json')
        ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (creation != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(creation)));
      }
      final response = await req.close();
      if (response.statusCode == 401) throw GitHubAuthFailure.expired;
      if (response.statusCode == 429 ||
          response.statusCode == 403 &&
              (response.headers.value('x-ratelimit-remaining') == '0' ||
                  response.headers.value('retry-after') != null)) {
        throw GitHubAuthFailure.rateLimited;
      }
      if (response.statusCode == 404) throw GitHubAuthFailure.notFound;
      if (response.statusCode == 403) throw GitHubAuthFailure.denied;
      if (creation != null && response.statusCode == 422) {
        throw const GitHubCreationRejected();
      }
      if (response.statusCode != (creation == null ? 200 : 201)) {
        throw GitHubAuthFailure.unavailable;
      }
      final body = BytesBuilder(copy: false);
      await for (final bytes in response) {
        if (body.length + bytes.length > 4 * 1024 * 1024) {
          throw GitHubAuthFailure.unavailable;
        }
        body.add(bytes);
      }
      if (_credential == null) throw GitHubAuthFailure.expired;
      return jsonDecode(utf8.decode(body.takeBytes()));
    }

    try {
      return await request().timeout(const Duration(seconds: 20));
    } on GitHubCreationRejected {
      rethrow;
    } on GitHubAuthFailure {
      rethrow;
    } on Object {
      throw GitHubAuthFailure.unavailable;
    } finally {
      _requests.remove(client);
      client.close(force: true);
    }
  }
}

class GitHubCreationRejected implements Exception {
  const GitHubCreationRejected();
}

/// The session exposes no general-purpose authenticated write API.
extension GitHubCreation on GitHubGitSession {
  Future<Object?> createEmptyRepository(String name, {required bool private}) {
    GitHubGitSettings((_) => null).remote('$login/$name');
    return _request('/user/repos', creation: {
      'name': name,
      'private': private,
      'auto_init': false,
    });
  }
}

class GitHubCliAccounts implements GitHubAccountProvider {
  const GitHubCliAccounts({this.run, this.identity});
  final Future<String> Function(List<String>)? run;
  final Future<Object?> Function(GitHubGitSession)? identity;

  static Future<String> _invoke(List<String> args) async {
    // Never resolve an executable or a credential from the open workspace.
    final candidates = Platform.isWindows
        ? [r'C:\Program Files\GitHub CLI\gh.exe']
        : ['/usr/bin/gh', '/usr/local/bin/gh', '/opt/homebrew/bin/gh'];
    final exe =
        candidates.map(File.new).where((f) => f.existsSync()).firstOrNull;
    if (exe == null) throw GitHubAuthFailure.missing;
    final process = await Process.start(exe.path, args,
        workingDirectory: exe.parent.path,
        includeParentEnvironment: false,
        environment: {
          for (final key in [
            'HOME',
            'USERPROFILE',
            'APPDATA',
            'LOCALAPPDATA',
            'SYSTEMROOT',
            'WINDIR',
            'TMP',
            'TEMP',
            'XDG_CONFIG_HOME',
            'XDG_RUNTIME_DIR',
            'DBUS_SESSION_BUS_ADDRESS'
          ])
            if (Platform.environment[key] case final String value) key: value,
          'GH_PROMPT_DISABLED': '1',
          'GH_NO_UPDATE_NOTIFIER': '1',
          'GH_NO_EXTENSION_UPDATE_NOTIFIER': '1',
        });
    unawaited(process.stdin.close());
    final errors = process.stderr.drain<void>();
    final output = BytesBuilder(copy: false);
    Future<void> collect() async {
      await for (final chunk in process.stdout) {
        if (output.length + chunk.length > 16384) {
          throw GitHubAuthFailure.unavailable;
        }
        output.add(chunk);
      }
      await errors;
      if (await process.exitCode != 0) throw GitHubAuthFailure.signedOut;
    }

    try {
      await collect().timeout(const Duration(seconds: 30));
      return utf8.decode(output.takeBytes()).trim();
    } on Object {
      process.kill();
      rethrow;
    }
  }

  @override
  Future<List<String>> accounts() async {
    try {
      final raw = await (run ?? _invoke)(const [
        'auth',
        'status',
        '--hostname',
        'github.com',
        '--json',
        'hosts',
        '--jq',
        r'[.hosts["github.com"][] | select(.state=="success") | .login]'
      ]);
      final users = (jsonDecode(raw) as List)
          .whereType<String>()
          .where(_validLogin)
          .toSet()
          .take(32)
          .toList();
      if (users.isEmpty) throw GitHubAuthFailure.signedOut;
      return users;
    } on GitHubAuthFailure {
      rethrow;
    } on Object {
      throw GitHubAuthFailure.unavailable;
    }
  }

  @override
  Future<GitHubGitSession> authorize(String login) async {
    if (!_validLogin(login)) throw GitHubAuthFailure.denied;
    GitHubGitSession? session;
    try {
      final token = await (run ?? _invoke)(
          ['auth', 'token', '--hostname', 'github.com', '--user', login]);
      if (token.isEmpty ||
          token.length > 512 ||
          token.contains(RegExp(r'[^\x21-\x7e]'))) {
        throw GitHubAuthFailure.expired;
      }
      session = GitHubGitSession._(login, token);
      final data = await (identity?.call(session) ?? session.read('/user'));
      if (data case {'login': final String name, 'id': final int id}
          when id > 0 && name.toLowerCase() == login.toLowerCase()) {
        return session;
      }
      throw GitHubAuthFailure.expired;
    } on GitHubAuthFailure {
      session?.close();
      rethrow;
    } on Object {
      session?.close();
      throw GitHubAuthFailure.unavailable;
    }
  }
}

/// Bind a choice to the native command, never to a PID, host or active root.
/// An empty choice means manual input. Null means cancel without fallback.
class GitHubGitAuth {
  GitHubGitAuth(
      {required this.provider,
      required this.allowed,
      required this.choose,
      required this.manual,
      required this.failure});
  final GitHubAccountProvider provider;
  final bool Function(GitAskpassPrompt) allowed;
  final Future<String?> Function(GitAskpassPrompt) choose;
  final Future<String?> Function(GitAskpassPrompt) manual;
  final void Function(GitHubAuthFailure) failure;
  final _choices = Expando<String>();

  Future<String?> prompt(GitAskpassPrompt prompt) async {
    final operation = prompt.operation;
    if (operation == null ||
        prompt.terminal ||
        !prompt.https ||
        !const {'github.com', 'github.com:443'}
            .contains(prompt.host.toLowerCase()) ||
        !const {'username', 'password'}.contains(prompt.kind)) {
      return manual(prompt);
    }
    final prior = _choices[operation];
    if (prior == '' || prior == null && !allowed(prompt)) return manual(prompt);
    var closed = false;
    unawaited(prompt.closed
        .then<void>((_) => closed = true, onError: (_) => closed = true));
    bool current() => !closed && allowed(prompt);
    try {
      if (!current()) return null;
      final login = prior ?? await choose(prompt);
      if (login == null || !current()) return null;
      if (prompt.kind == 'username') _choices[operation] = login;
      if (login.isEmpty) return await manual(prompt);
      if (!_validLogin(login)) throw GitHubAuthFailure.denied;
      if (prompt.kind == 'username') return login;
      _choices[operation] = null;
      final session = await provider.authorize(login);
      try {
        if (!current() || session.login != login) return null;
        return session._credential;
      } finally {
        session.close();
      }
    } on Object catch (e) {
      if (current()) {
        failure(e is GitHubAuthFailure ? e : GitHubAuthFailure.unavailable);
      }
      return null;
    }
  }
}

part of 'git_cli.dart';

/// Display data only. Neither a picker nor a command can recover a credential
/// or use this text to select a transport for a subsequent operation.
class GitRemote {
  const GitRemote._(this.name, this.fetchUrl, this.pushUrl, this.isReadOnly);
  final String name;
  final String fetchUrl;
  final String pushUrl;
  final bool isReadOnly;
}

class GitRemoteCatalog {
  GitRemoteCatalog._(this._root, this._stamp, Map<GitRemote, String?> targets,
      Map<GitRemote, String?> pushTargets)
      : entries = List.unmodifiable(targets.keys),
        _targets = Map.unmodifiable(targets),
        _pushTargets = Map.unmodifiable(pushTargets);

  final String _root;
  final String? _stamp;
  // Keep the original transport (including an SSH login) out of display
  // objects. An unsupported remote may still be selected for removal.
  final Map<GitRemote, String?> _targets;
  final Map<GitRemote, String?> _pushTargets;
  final List<GitRemote> entries;
}

// Match the fixed commands.ts sanitizeRemoteName, including its replacement
// of each whitespace character. Check Git's remaining restrictions afterwards.
String sanitizeRemoteName(String raw) => raw.trim().replaceAll(
    RegExp(r'^\.|/\.|\.\.|~|\^|:|/$|\.lock$|\.lock/|\\|\*|\s|^\s*$|\.$|\[|\]$'),
    '-');

bool _remoteName(String name) =>
    _validRemoteBranch(name) &&
    name != 'HEAD' &&
    name != '@' &&
    !RegExp(r'["\x80-\x9f]').hasMatch(name);

String? validateRemoteName(String raw, GitRemoteCatalog catalog) {
  final name = sanitizeRemoteName(raw);
  if (!_remoteName(name)) return '远端名称格式无效。';
  if (catalog.entries.any((e) => e.name == name)) return '该远端名称已存在。';
  return null;
}

String? _localRemote(String url) {
  var path = url;
  if (url.startsWith('file://')) {
    if (!url.startsWith('file:///') ||
        url.startsWith('file:////') ||
        url.contains('\\') ||
        RegExp(r'%(?:2[fFeE]|5[cC]|3[fF]|23)').hasMatch(url)) {
      return null;
    }
    try {
      path = Uri.decodeComponent(url.substring(Platform.isWindows ? 8 : 7));
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
  if (!p.isAbsolute(path) ||
      path.startsWith('//') ||
      path.startsWith('\\') ||
      RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(path) ||
      path.split(RegExp(r'[/\\]')).contains('..')) {
    return null;
  }
  return path;
}

bool _networkRemote(String url) {
  final scp = RegExp(r'^git@([a-zA-Z0-9.-]+):/?(.+)$').firstMatch(url);
  final address = scp == null ? url : 'ssh://git@${scp[1]}/${scp[2]}';
  if (!_validHttpsTarget(address) && !_validSshTarget(address)) return false;
  final uri = Uri.parse(address);
  if (uri.userInfo.length > 128 ||
      RegExp(r':0[0-9]*$').hasMatch(address.split('/')[2])) {
    return false;
  }
  final host = uri.host;
  return host == 'localhost' ||
      InternetAddress.tryParse(host) != null ||
      host.length <= 253 &&
          host.contains('.') &&
          host.split('.').every((s) =>
              s.isNotEmpty &&
              s.length <= 63 &&
              !s.startsWith('-') &&
              !s.endsWith('-'));
}

String? validateRemoteUrl(String raw) {
  final url = raw.trim();
  if (url.isEmpty ||
      url.length > 4096 ||
      utf8.encode(url).length > 4096 ||
      RegExp(r'[?#\x00-\x1f\x7f-\x9f]').hasMatch(raw) ||
      _localRemote(url) == null && !_networkRemote(url)) {
    return '请输入本地绝对路径、file:///、HTTPS 或 SSH 地址，地址中不能包含口令、查询或片段。';
  }
  return null;
}

({String label, String? source}) _displayRemote(String url) {
  if (url != url.trim() || validateRemoteUrl(url) != null) {
    return (label: '[已隐藏]', source: null);
  }
  final local = _localRemote(url);
  if (RegExp(
          r'password|token|secret|credential|authorization|bearer|gh[pousr]_|github_pat_|api[_-]?key',
          caseSensitive: false)
      .hasMatch(local ?? url)) {
    return (label: '[已隐藏]', source: local == null ? null : url);
  }
  return (
    label: url.replaceFirst(RegExp(r'^ssh://[^/@]+@'), 'ssh://'),
    source: url
  );
}

extension GitRemotes on GitCli {
  Future<GitRemoteCatalog> remotes() => _readRemotes();

  Future<GitRemoteCatalog> _readRemotes({
    String? addedName,
    String? addedUrl,
    bool Function()? current,
    bool nonInteractive = false,
  }) async {
    String? receipt;
    final ProcessResult result;
    try {
      result = await _git(const [
        'config',
        '--local',
        '--null',
        '--get-regexp',
        r'^remote\..*\.(url|pushurl)$',
      ],
          allowedExitCode: 1,
          current: current,
          nonInteractive: nonInteractive,
          onReceipt: (value) => receipt = value);
    } on FormatException {
      throw GitError('无法解码远端配置。');
    }
    final raw = result.stdout as String;
    if (raw.isNotEmpty && (!raw.endsWith('\x00') || result.exitCode != 0)) {
      throw GitError('远端配置读取不完整。');
    }
    final names = <String>{};
    final fetch = <String, String>{};
    final push = <String, String>{};
    final ambiguous = <String>{};
    final multiplePush = <String>{};
    final key = RegExp(r'^remote\.(.+)\.(url|pushurl)$');
    for (final field in raw.split('\x00')) {
      if (field.isEmpty) continue;
      final separator = field.indexOf('\n');
      final match =
          key.firstMatch(separator < 0 ? field : field.substring(0, separator));
      if (match == null || !_remoteName(match[1]!)) {
        throw GitError('无法识别远端配置中的名称。');
      }
      final name = match[1]!;
      final value = separator < 0 ? '' : field.substring(separator + 1);
      names.add(name);
      // Git uses the first URL to fetch. Explicit push URLs take precedence.
      final target = match[2] == 'url' ? fetch : push;
      if (name == addedName && target.containsKey(name)) {
        throw GitError('新增的远端配置已变化。');
      }
      if (match[2] == 'url' && fetch.containsKey(name)) ambiguous.add(name);
      if (match[2] == 'pushurl' && push.containsKey(name)) {
        multiplePush.add(name);
      }
      target.putIfAbsent(name, () => value);
    }
    if (addedName != null && fetch[addedName] != addedUrl) {
      throw GitError('无法确认新增远端的地址。');
    }
    final targets = <GitRemote, String?>{};
    final pushTargets = <GitRemote, String?>{};
    for (final name in names) {
      final fetchUrl = _displayRemote(fetch[name] ?? '');
      final pushUrl =
          push.containsKey(name) ? _displayRemote(push[name]!) : fetchUrl;
      final remote = GitRemote._(name, fetchUrl.label, pushUrl.label,
          push[name] == 'no_push' && !multiplePush.contains(name));
      targets[remote] = ambiguous.contains(name) ? null : fetchUrl.source;
      // One explicit push URL takes precedence over the entire fetch list.
      // Otherwise Git may send the same update to every configured URL.
      pushTargets[remote] = !fetch.containsKey(name) ||
              multiplePush.contains(name) ||
              !push.containsKey(name) && ambiguous.contains(name)
          ? null
          : pushUrl.source;
    }
    return GitRemoteCatalog._(root, receipt, targets, pushTargets);
  }

  Future<void> _writeRemote(
      GitRemoteCatalog catalog, List<String> args, bool Function() current,
      {bool nonInteractive = false}) async {
    final stamp = catalog._stamp;
    if (catalog._root != root || stamp == null || stamp.isEmpty || !current()) {
      throw GitError('远端配置已变化，请刷新后重试。');
    }
    try {
      await _git(args,
          current: current, retryStamp: stamp, nonInteractive: nonInteractive);
    } on GitRunFailure catch (error) {
      if (error.status == 'writeChanged') {
        throw GitError('远端配置已变化或被锁定，请刷新后重试。');
      }
      rethrow;
    }
  }

  Future<void> addRemote(GitRemoteCatalog catalog, String name, String url,
      {required bool Function() current}) async {
    final invalid = validateRemoteName(name, catalog) ?? validateRemoteUrl(url);
    if (invalid != null) throw GitError(invalid);
    name = sanitizeRemoteName(name);
    url = url.trim();
    final path = _localRemote(url);
    if (path != null &&
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.directory) {
      throw GitError('请指定已存在的本地仓库目录。');
    }
    await _writeRemote(catalog, ['remote', 'add', '--', name, url], current);
    try {
      final next =
          await _readRemotes(addedName: name, addedUrl: url, current: current);
      // The last argument is checked and removed by the native supervisor.
      await _writeRemote(
          next, ['fetch', '--no-recurse-submodules', '--', name, url], current);
    } catch (error) {
      final diagnostic = error is GitError ? error.diagnostic : null;
      throw GitError(
          '远端已添加，但首次获取失败。${diagnostic == null ? '' : gitDiagnostic(diagnostic)}',
          diagnostic: diagnostic);
    }
  }

  Future<void> removeRemote(GitRemoteCatalog catalog, GitRemote remote,
      {required bool Function() current}) async {
    if (!catalog.entries.contains(remote)) {
      throw GitError('远端列表已变化，请重新选择。');
    }
    await _writeRemote(
        catalog, ['remote', 'remove', '--', remote.name], current);
  }
}

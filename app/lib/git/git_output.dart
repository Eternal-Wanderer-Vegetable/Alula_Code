import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';

/// The only fields permitted in Git output and diagnostic exports. No argument
/// list, raw stderr, command result, retry closure, or absolute path is stored.
class GitReport {
  const GitReport._(this.sequence, this.repository, this.command, this.state,
      this.elapsedMs, this.exitCode, this.message, this.stdout);

  final int sequence;
  final String repository;
  final String command;
  final String state;
  final int elapsedMs;
  final int? exitCode;
  final String? message;
  final String? stdout;

  String get text => [
        '#$sequence [$repository] > ${command == 'sync' ? '同步更改' : 'git $command'} [$elapsedMs ms] $state'
            '${exitCode == null ? '' : ' (exit $exitCode)'}',
        if (stdout != null) 'stdout  $stdout',
        if (message != null) message!,
      ].join('\n');

  Map<String, Object?> toJson() => {
        'sequence': sequence,
        'repository': repository,
        'command': command,
        'state': state,
        'durationMs': elapsedMs,
        'exitCode': exitCode,
        if (message != null) 'message': message,
        if (stdout != null) 'stdout': stdout,
      };
}

String gitDiagnostic(String? code) => switch (code) {
      'indexLocked' => '索引被锁定 (index.lock)，请检查其他 Git 操作。',
      'refLocked' => '引用被锁定，请等待其他 Git 操作结束后重试。',
      'branchNotFullyMerged' => '分支尚未完全合并，Git 已保留该分支。',
      'refChanged' => '引用已被其他操作更新，请核对分支和提交后重新操作。',
      'diskFull' => '磁盘空间或配额不足，请释放空间后再试。',
      'writeFailed' => '写入失败，请检查存储设备和仓库状态。',
      'commitRejected' => '提交未被接受，请检查 Git 钩子和仓库状态。原始输出已隐藏。',
      'signingFailed' => '提交签名失败或已取消，请检查签名工具和密钥后重新提交。',
      'identityMissing' => '未配置提交身份，请检查 user.name 和 user.email。',
      'notRepository' => '当前目录不是 Git 仓库。',
      'cloneDestination' => '克隆目标已存在或不可用，请选择其他父目录。',
      'cloneFailed' => '主仓克隆失败，请检查仓库地址、访问权限和可用空间后重试。',
      'cloneModulesFailed' => '主仓已检出，子模块更新失败。未移入目标目录，请检查子模块地址与访问权限后重试，或改用普通克隆。',
      'cloneModulesCancelled' => '主仓已检出，已取消子模块更新。未移入目标目录，可重新克隆。',
      'existingRepository' => '所选目录已是 Git 仓库或包含 .git，未重新初始化。',
      'parentRepository' => '所选目录位于已有 Git 仓库中，未创建嵌套仓库。',
      'unsafeRepository' => 'Git 拒绝访问该仓库，请检查目录所有者。',
      'authentication' => 'Git 认证失败，请检查凭据。',
      'interactionRequired' => 'Git 需要凭据，此次操作禁止交互。请手动重新发起操作。',
      'certificate' => 'Git 无法验证远端证书，请核对主机和受信任的证书颁发机构。',
      'hostKeyRejected' => 'SSH 主机身份未获确认，已停止连接。',
      'hostKeyMismatch' => 'SSH 主机密钥与已知记录不符，已停止连接。请通过可信渠道核对主机指纹。',
      'permission' => 'Git 访问被拒绝，请检查目录权限和只读状态。',
      'cannotConnect' => 'Git 无法连接到远端。',
      'tagConflict' => '远端标签与本地标签冲突，原有标签未被覆盖。',
      'nonFastForward' => '远端拒绝了非快进推送。请先获取并整合远端更改。',
      'leaseRejected' => '租约已失效。请先获取远端更改，核对目标分支后再推送。',
      'includesRejected' => '本地分支未纳入远端更改。请先拉取或整合远端提交，再推送。',
      'atomicPushUnsupported' => '远端不支持分支和标签的原子推送。未写入更改，请检查远端配置。',
      'hookRejected' => '远端钩子拒绝了推送。请检查远端仓库策略。',
      'pushRejected' => '推送被拒绝，请检查远端权限和引用状态。',
      'unsupportedPushTarget' => '推送配置指定了其他目标或引用范围。请显式选择推送远端和分支。',
      'publicationIncomplete' => '远端已接受推送，但无法确认本地上游关系。请刷新并检查分支配置。',
      'dirtyWorkTree' => '本地更改阻止了拉取。请先提交或储藏更改，并移开可能被覆盖的未跟踪文件。',
      'unknownRevision' => '无法解析 Git 修订版本。',
      'pathspec' => '没有匹配的 Git 路径。',
      'cherryPickEmpty' => '当前分支已包含这些更改。',
      'conflict' => '存在未解决的 Git 冲突。',
      'messageUnchanged' => '提交消息为空或模板未修改，已中止提交。',
      'nothingToCommit' => '没有可提交的更改。',
      'warning' => 'Git 返回了警告，原始消息已隐藏。',
      _ => 'Git 命令失败，原始消息已隐藏。',
    };

/// Keep only a short ordinary display name. Never use it for routing.
String gitDisplayName(String path) {
  final name = p.basename(path);
  if (name.isEmpty ||
      name.length > 64 ||
      RegExp(r'[:@?#=\\/\x00-\x1f\x7f%]|token|passw|authorization|bearer|secret|credential|private.key|api.key|gh[pousr]_|github_pat_|[a-z0-9_-]{24}',
              caseSensitive: false)
          .hasMatch(name)) {
    return '[已隐藏]';
  }
  return name;
}

const _reads = {
  'check-ref-format',
  'submodule status',
  'config --get-regexp',
  'worktree',
  'remote',
  'ls-files',
  'ls-remote',
  'hash-object',
  'status',
  'symbolic-ref',
  'rev-parse',
  'log',
  'cat-file',
  'diff',
  'grep'
};
const _commands = {
  ..._reads,
  'init',
  'submodule update',
  'remote add',
  'remote remove',
  'config',
  'commit',
  'merge',
  'rebase',
  'cherry-pick',
  'mv',
  'rm',
  'add',
  'reset',
  'update-ref',
  'apply',
  'fetch',
  'push',
  'pull',
  'branch',
  'tag',
  'stash',
  'checkout',
  'checkout-index',
  'sync',
  'publish',
  'clone',
  '--version'
};

/// A per-window journal. Repository labels live only for this workspace.
/// On switch the old labels can be displayed but can no longer route a retry.
class GitOutput extends ChangeNotifier {
  GitOutput({this.onWrite});

  final void Function(String root)? onWrite;
  static const capacity = 256;
  static const maxActive = 16;
  final _rows = Queue<GitReport>();
  final _active = <GitOperation>{};
  final _roots = <String, String>{};
  Set<String> _include = {};
  int _repositoryId = 0;
  int _sequence = 0;
  bool _disposed = false;

  List<GitReport> get rows => List.unmodifiable(_rows);
  List<GitOperation> get running => List.unmodifiable(_active);
  String exportDiagnostics() =>
      const JsonEncoder.withIndent('  ').convert(rows);

  void configure(Object? setting) {
    _include = setting is List
        ? setting.whereType<String>().where(_commands.contains).toSet()
        : {};
  }

  String label(String root) {
    final known = _roots[root];
    if (known != null) return known;
    if (_roots.length >= capacity) _roots.remove(_roots.keys.first);
    return _roots[root] = '${gitDisplayName(root)} · R${++_repositoryId}';
  }

  String? rootFor(String repository) {
    for (final entry in _roots.entries) {
      if (entry.value == repository) return entry.key;
    }
    return null;
  }

  GitOperation? begin(String root, List<String> args) {
    if (_disposed || _active.length >= maxActive) return null;
    final parts = args.skipWhile(
        (a) => a == '--no-optional-locks' || a == '--literal-pathspecs');
    final verb = switch (parts.firstOrNull) {
      'submodule' => switch (parts.elementAtOrNull(1)) {
          'status' => 'submodule status',
          'update' => 'submodule update',
          _ => null,
        },
      'remote' when parts.elementAtOrNull(1) == 'add' => 'remote add',
      'remote' when parts.elementAtOrNull(1) == 'remove' => 'remote remove',
      'config' when parts.elementAtOrNull(3) == '--get-regexp' =>
        'config --get-regexp',
      _ => parts.firstOrNull,
    };
    final command = _commands.contains(verb) ? verb! : '[已隐藏]';
    final op = GitOperation._(this, label(root), command,
        _include.contains(command) &&
            !const {
              'submodule status', 'submodule update', 'ls-remote', 'ls-files',
              'stash', 'worktree', 'config', 'config --get-regexp', 'remote',
              'remote add', 'remote remove', 'fetch', 'pull', 'push', 'init', 'clone',
            }.contains(command),
        command == 'worktree' && args.length > 1 && args[1] == 'add',
        command == 'worktree' && args.length > 1 && args[1] == 'remove',
        command == 'fetch' && parts.elementAtOrNull(1) == '--no-recurse-submodules' &&
            parts.elementAtOrNull(2) == '--refmap=' &&
            !(args.last.startsWith('refs/heads/') && args.last.contains(':refs/heads/')));
    _active.add(op);
    notifyListeners();
    return op;
  }

  void _progress() => notifyListeners();

  void _finish(GitOperation op, String state, int? code, String? message,
      String? preview) {
    if (!_active.remove(op)) return;
    if (code == 0 &&
        onWrite != null &&
        (op.writesWorktree || const {
          'init',
          'submodule update',
          'remote add',
          'remote remove',
          'commit',
          'merge',
          'rebase',
          'cherry-pick',
          'mv',
          'rm',
          'add',
          'reset',
          'update-ref',
          'apply',
          'fetch',
          'push',
          'pull',
          'branch',
          'tag',
          'stash',
          'checkout',
          'checkout-index',
          'sync',
          'publish',
          'clone',
        }.contains(op.command))) {
      final root = rootFor(op.repository);
      if (root != null) onWrite!(root);
    }
    if (_rows.length == capacity) _rows.removeFirst();
    _rows.add(GitReport._(++_sequence, op.repository, op.command, state,
        op._clock.elapsedMilliseconds, code, message, preview));
    notifyListeners();
  }

  void detach() {
    _roots.clear();
    for (final op in running) {
      // A dispatched write may still finish after its owner closes.
      // It is unsafe to tell the user it was cancelled or to replay it.
      op.failed(GitRunFailure(
          _reads.contains(op.command) ? 'cancelled' : 'writeUnknown'));
    }
  }

  void clear() {
    _rows.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _active.clear();
    _roots.clear();
    _rows.clear();
    super.dispose();
  }
}

class GitOperation {
  GitOperation._(this._owner, this.repository, this.command, this.logStdout,
      this.createsWorktree, this.removesWorktree, this._cancellableFetch);
  // An explicit fetch is interruptible, but unlike a read it may have
  // published some references. Detaching still reports an uncertain write.
  final bool _cancellableFetch;
  final bool createsWorktree, removesWorktree;
  bool get writesWorktree => createsWorktree || removesWorktree;
  final GitOutput _owner;
  final String repository;
  final String command;
  final bool logStdout;
  final _clock = Stopwatch()..start();
  void Function()? _cancel;
  bool get cancellable => _cancel != null;

  void started(void Function() cancel) {
    if (!_reads.contains(command) && !_cancellableFetch) return;
    if (!_owner._active.contains(this)) {
      cancel();
      return;
    }
    _cancel = cancel;
    _owner._progress();
  }

  void cancel() {
    final action = _cancel;
    if (action == null) return;
    _cancel = null;
    action();
    failed(const GitRunFailure('cancelled'));
  }

  void complete(int exitCode,
      {String? diagnostic, String? stdoutPreview, bool allowed = false}) {
    _cancel = null;
    final ok = exitCode == 0 || allowed;
    _owner._finish(
        this,
        ok ? '成功' : '失败',
        exitCode,
        diagnostic == null && ok ? null : gitDiagnostic(diagnostic),
        logStdout ? _safePreview(stdoutPreview) : null);
  }

  // Only the small vocabulary emitted by editor-git may be retained.
  String? _safePreview(String? value) {
    if (value == null || value.length > 256) return null;
    if (RegExp(r'^\[\d+ bytes\]$').hasMatch(value)) return value;
    if (command == 'rev-parse' &&
        RegExp(r'^(true|false|HEAD|[a-fA-F0-9]{8}…)$').hasMatch(value)) {
      return value;
    }
    if (command == 'status' &&
        value.split(' | ').every((s) =>
            s == '…' || RegExp(r'^[ MADRCUT?!]{2} \[path\]$').hasMatch(s))) {
      return value;
    }
    return null;
  }

  void failed(Object error) {
    _cancel = null;
    final cancelled = error is GitRunFailure && error.status == 'cancelled';
    final message = error is GitRunFailure ? error.toString() : 'Git 请求未完成。';
    _owner._finish(this, cancelled ? '已取消' : '失败', null,
        _cancellableFetch ? '$message部分引用可能已更新。' : message, null);
  }
}

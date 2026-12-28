/// Git CLI 封装（docs/03 Git 行 / docs/09 W4）。
///
/// 默认由 Rust 监督器启动 Git，跟踪并回收命令和子进程。
/// [runner] 可注入：单测用假 runner 验证参数与解析。
///
/// 口径约定：
/// - status 用 `--porcelain -z`（NUL 分隔、路径不转义，中文/空格路径安全）；
/// - 一律以工作区根为 cwd；仓库根 ≠ 工作区根时路径以仓库根为基准（git 语义）。
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';
import 'git_autofetch.dart';
import 'git_graph_filters.dart';
import 'git_installation.dart';
import 'git_output.dart';
import 'git_worktree_link.dart';

part 'git_blame_reader.dart';
part 'git_branch_create.dart';
part 'git_branch_manage.dart';
part 'git_tags.dart';
part 'git_stash.dart';
part 'git_stash_read.dart';
part 'git_checkout.dart';
part 'git_worktree.dart';
part 'git_worktree_removal.dart';
part 'git_worktree_migration.dart';
part 'git_worktree_setup.dart';
part 'git_commit_details.dart';
part 'git_ref_compare.dart';
part 'git_reference_catalog.dart';
part 'git_graph_history.dart';
part 'git_gitlink.dart';
part 'git_init.dart';
part 'git_clone.dart';
part 'git_https.dart';
part 'git_remote_read.dart';
part 'git_remotes.dart';
part 'git_publish_origin.dart';
part 'git_github_links.dart';
part 'git_remote_delete.dart';
part 'git_fetch.dart';
part 'git_pull.dart';
part 'git_push.dart';
part 'git_sync.dart';
part 'git_ssh.dart';
part 'git_status_parser.dart';
part 'git_merge_branch.dart';
part 'git_merge_editor.dart';
part 'git_operation.dart';
part 'git_rebase.dart';
part 'git_cherry_pick.dart';
part 'git_undo_commit.dart';

/// 进程执行器签名（与 Process.run 对齐，便于注入假实现）。
typedef ProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> args, {
  String? workingDirectory,
});

/// 显式 UTF-8 解码的独立 runner（Windows 默认系统码表会把 git 的
/// UTF-8 输出解成乱码，中文提交信息/路径尤其如此）。
Future<ProcessResult> processRunnerUtf8(
  String executable,
  List<String> args, {
  String? workingDirectory,
}) {
  return Process.run(
    executable,
    args,
    workingDirectory: workingDirectory,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
}

class GitError implements Exception {
  GitError(this.message, {this.diagnostic, this.retryStamp});

  // Opaque native precondition. Never include it in output or persistence.
  final String? retryStamp;

  final String? diagnostic;

  final String message;

  @override
  String toString() => message;
}

/// 一条 `git status --porcelain` 记录。
class GitStatusEntry {
  const GitStatusEntry({
    required this.x,
    required this.y,
    required this.path,
    this.origPath,
  });

  /// 暂存区状态（' ' M A D R C U ?）。
  final String x;

  /// 工作区状态。
  final String y;

  /// 相对仓库根的路径。
  final String path;

  /// 重命名/复制时的原路径。
  final String? origPath;

  bool get isUntracked => x == '?' && y == '?';
  bool get isIgnored => x == '!' && y == '!';
  bool get isConflict =>
      const {'DD', 'AU', 'UD', 'UA', 'DU', 'AA', 'UU'}.contains('$x$y');
  bool get hasStagedChanges =>
      !isConflict && const {'M', 'A', 'D', 'R', 'C', 'T'}.contains(x);
  bool get hasUnstagedChanges =>
      !isConflict && const {'M', 'D', 'A', 'R', 'T', 'C'}.contains(y);

  // An index rename and a subsequent worktree edit are independent.
  // The old name is no longer in the index for RM. Copies never remove it.
  List<String> pathsForSide({required bool staged}) {
    if ((staged ? x : y) != 'R') return [path];
    final old = origPath;
    if (old == null || old.isEmpty || old == path) {
      throw GitError('重命名路径已变化，请刷新后重新操作。');
    }
    // Preserve case even on a case-insensitive worktree.
    return [old, path];
  }

  /// 展示状态码（未跟踪显示 ??）。
  String get code => isUntracked ? '??' : (x.trim() + y.trim());
}

typedef GitFileVersion = ({String commit, String path, bool exists});

typedef GitFileCommit = ({
  GitFileVersion version,
  DateTime timestamp,
  DateTime authored,
  String author,
  String subject,
});

/// Tracking information from the first NUL field of porcelain v1 -b.
class GitBranchStatus {
  const GitBranchStatus(
      {this.upstream,
      this.ahead = 0,
      this.behind = 0,
      this.hasRemotes = false,
      this.merging = false,
      this.rebasing = false,
      this.cherryPicking = false,
      this.operationHead,
      this.rebaseMessage,
      this.rebaseProgress,
      this.rebasePending = false});

  final String? upstream;
  final int ahead;
  final int behind;
  final bool hasRemotes;
  final bool merging;
  final bool rebasing;
  final bool cherryPicking;
  final String? operationHead, rebaseMessage, rebaseProgress;
  final bool rebasePending;

  GitInProgress? get operation {
    if (rebasing) return GitInProgress.rebase;
    if (merging) return GitInProgress.merge;
    if (cherryPicking) return GitInProgress.cherryPick;
    return null;
  }

  factory GitBranchStatus.parse(String field, String branch,
      {required bool hasRemotes,
      required bool merging,
      required bool rebasing,
      bool cherryPicking = false,
      String? operationHead,
      String? rebaseMessage,
      String? rebaseProgress,
      bool rebasePending = false}) {
    final prefix = '## $branch...';
    final tracking = branch != 'HEAD' && field.startsWith(prefix)
        ? field.substring(prefix.length)
        : '';
    final upstream = tracking.split(' ').first;
    int count(String name) =>
        int.tryParse(
            RegExp('$name ([0-9]+)').firstMatch(tracking)?.group(1) ?? '') ??
        0;
    return GitBranchStatus(
        upstream: upstream.isEmpty ? null : upstream,
        ahead: count('ahead'),
        behind: count('behind'),
        hasRemotes: hasRemotes,
        merging: merging,
        rebasing: rebasing,
        cherryPicking: cherryPicking,
        operationHead: operationHead,
        rebaseMessage: rebaseMessage,
        rebaseProgress: rebaseProgress,
        rebasePending: rebasePending);
  }
}

typedef GitStatusData = ({
  GitBranchStatus tracking,
  String branch,
  String? head,
  List<GitStatusEntry> entries,
  List<String> metadata,
});

class GitCli {
  GitCli({
    required this.root,
    this.runner,
    this.resolveInstallation,
    this.output,
    AlulaGitRunner? commands,
  }) : _commands = commands;

  AlulaGitRunner? _commands;
  late final _discovery = GitDiscovery(AlulaCore.load());

  /// 工作区根（git 命令的 cwd）。
  final String root;

  /// Injected runner for tests or callers that provide their own process policy.
  final GitOutput? output;
  final ProcessRunner? runner;
  final Future<GitInstallation> Function()? resolveInstallation;

  Future<ProcessResult> _git(
    List<String> args, {
    String? retryStamp,
    int? allowedExitCode,
    void Function(String?)? onReceipt,
    GitCloneControl? cloneControl,
    Future<String?> Function(String)? edit,
    bool binaryOutput = false,
    bool nonInteractive = false,
    bool Function()? current,
  }) async {
    // Keep operation labels, redaction and timeouts scoped to the verb.
    final operationArgs = args.first == '-c' ? args.sublist(2) : args;
    final op = output?.begin(root, operationArgs);
    try {
      final installation = await (resolveInstallation?.call() ??
          (runner == null ? _discovery.resolve() : null));
      if (args.first == 'stash' && args.length > 2 && args[2] == '-S' &&
          !gitSupportsStagedStash(installation?.version)) {
        throw GitError('仅储藏暂存的更改需要 Git 2.35 或更高版本。');
      }
      if (args.first == 'pull' && args.contains('--autostash') &&
          !_supportsPullAutoStash(installation?.version)) {
        throw GitError('拉取时自动储藏需要 Git 2.27 或更高版本。');
      }
      final executable = installation?.executable ?? 'git';
      if (installation != null &&
          args.first == '--no-optional-locks' &&
          !installation.optionalLocks) {
        args = args.sublist(1);
      }
      if (current != null && !current()) throw GitError('差异已变化，请重新选择。');
      final customRunner = runner;
      if (customRunner != null && (retryStamp != null || edit != null)) {
        throw const GitRunFailure('writeChanged');
      }
      final (result, receipt) = customRunner != null
          ? (await customRunner(executable, args, workingDirectory: root), null)
          : await _runTracked(executable, args,
              edit: edit, retryStamp: retryStamp,
              binaryOutput: binaryOutput,
              nonInteractive: nonInteractive,
              operation: op,
              cloneControl: cloneControl,
              allowedExitCode: allowedExitCode);
      final ok = result.exitCode == 0 || result.exitCode == allowedExitCode;
      if (customRunner != null) {
        op?.complete(result.exitCode, allowed: ok);
      }
      if (!ok) {
        final diagnostic =
            customRunner == null ? result.stderr as String? : null;
        if (args.first == 'pull' && diagnostic == 'tagConflict' &&
            receipt != null) {
          throw _PullTagConflict(result.stdout as String, receipt);
        }
        throw GitError(
            'git ${op?.command ?? operationArgs.first} (exit ${result.exitCode}) · ${gitDiagnostic(diagnostic)}',
            diagnostic: diagnostic,
            retryStamp: receipt);
      }
      onReceipt?.call(receipt);
      return result;
    } catch (error) {
      op?.failed(error);
      rethrow;
    }
  }

  Future<(ProcessResult, String?)> _runTracked(
    String executable,
    List<String> args, {
    required bool binaryOutput,
    required bool nonInteractive,
    required String? retryStamp,
    required GitOperation? operation,
    required GitCloneControl? cloneControl,
    required Future<String?> Function(String)? edit,
    required int? allowedExitCode,
  }) async {
    final commands = _commands ??= AlulaGitRunner(AlulaCore.load());
    final verb = switch (args.first) {
      '-c' => args[2],
      '--literal-pathspecs' => args[1],
      _ => args.first,
    };
    final longRunning =
        (verb == 'submodule' && args.elementAtOrNull(2) == 'update') ||
        (verb == 'worktree' && const {'add', 'remove'}.contains(args[1])) ||
        const {
          'commit', 'reset', 'add', 'apply', 'branch', 'tag', 'stash',
          'checkout', 'checkout-index', 'update-ref', 'merge', 'rebase',
          'cherry-pick', 'mv', 'rm', 'fetch', 'pull', 'push', 'clone',
        }.contains(verb);
    final result = await commands.execute(executable, root, args,
        nonInteractive: nonInteractive,
        edit: edit, binaryOutput: binaryOutput,
        retryStamp: retryStamp,
        logStdout: operation?.logStdout ?? false,
        onStarted: operation?.started,
        cloneControl: cloneControl,
        timeout: Duration(seconds: longRunning ? 120 : 15));
    // A nonzero hook can be silent. Exit 1 alone does not prove which
    // program rejected the commit. Never copy arbitrary hook output.
    final diagnostic = verb == 'commit' && result.exitCode == 1 &&
            (result.diagnostic == null || result.diagnostic == 'other')
        ? 'commitRejected'
        : result.diagnostic;
    operation?.complete(result.exitCode,
        diagnostic: diagnostic,
        stdoutPreview: result.stdoutPreview,
        allowed: result.exitCode == allowedExitCode);
    return (
      ProcessResult(
          result.pid, result.exitCode, result.stdout, diagnostic),
      result.retryStamp
    );
  }

  /// 是否在 Git 工作树内。
  Future<bool> isRepo() async {
    try {
      final r = await _git(['rev-parse', '--is-inside-work-tree']);
      return (r.stdout as String).trim() == 'true';
    } on GitError {
      return false;
    }
  }

  /// A negative preflight for passive refreshes only. Git still decides the
  /// repository root for worktrees, submodules and explicit refreshes.
  Future<bool> mayHaveWorktree() async {
    if (Platform.environment.containsKey('GIT_DIR') ||
        Platform.environment.containsKey('GIT_WORK_TREE')) {
      return true;
    }
    try {
      var directory = Directory(await Directory(root).resolveSymbolicLinks());
      while (true) {
        final marker = await FileSystemEntity.type(
          p.join(directory.path, '.git'),
          followLinks: false,
        );
        if (marker != FileSystemEntityType.notFound) return true;
        final parent = directory.parent;
        if (parent.path == directory.path) return false;
        directory = parent;
      }
    } on FileSystemException {
      // When a filesystem cannot answer, let Git supply the diagnostic.
      return true;
    }
  }

  /// The worktree root even when commands are run from an opened subfolder.
  Future<String?> worktreeRoot({bool reportUnsafe = false}) async {
    try {
      final result = await _git(['rev-parse', '--show-toplevel']);
      final path = (result.stdout as String).trimRight();
      return path.isEmpty ? null : p.normalize(path);
    } on GitError catch (e) {
      if (reportUnsafe && e.diagnostic == 'unsafeRepository') rethrow;
      return null;
    }
  }

  Future<void> addSafeDirectory() async {
    await _git([
      'config',
      '--global',
      '--add',
      'safe.directory',
      Platform.isWindows ? root.replaceAll(r'\', '/') : root,
    ]);
  }

  /// 当前分支名（ detached HEAD 返回 'HEAD'）。
  Future<String> currentBranch() async {
    // An unborn branch has a symbolic HEAD but no revision yet.
    final r = await _git(['symbolic-ref', '--quiet', '--short', 'HEAD'],
        allowedExitCode: 1);
    if (r.exitCode == 1) return 'HEAD';
    final short = (r.stdout as String).trim();
    // --short may emit heads/name when a tag shares the branch name.
    if (!short.startsWith('heads/')) return short;
    final full = await _git(['symbolic-ref', '--quiet', 'HEAD'], allowedExitCode: 1);
    if (full.exitCode == 1) return 'HEAD';
    return (full.stdout as String).trim().replaceFirst(RegExp(r'^refs/heads/'), '');
  }

  Future<String?> _headRevision() async {
    final result = await _git(['rev-parse', '--verify', '--quiet', 'HEAD'],
        allowedExitCode: 1);
    if (result.exitCode == 1) return null;
    final id = (result.stdout as String).trim();
    if (!RegExp(r'^(?:[0-9a-f]{40}|[0-9a-f]{64})$').hasMatch(id)) {
      throw GitError('Git 返回了无效的 HEAD。');
    }
    return id;
  }

  Future<List<String>> _linkedMetadata() async {
    if (!await File(p.join(root, '.git')).exists()) return const [];
    final paths = <String>{};
    for (final flag in ['--git-dir', '--git-common-dir']) {
      final result = await _git(['rev-parse', flag]);
      final path =
          (result.stdout as String).replaceFirst(RegExp(r'\r?\n$'), '');
      if (path.isEmpty) continue;
      final dir = p.normalize(p.join(root, path));
      if (await Directory(dir).exists()) paths.add(dir);
      if (flag == '--git-common-dir') {
        final refs = p.join(dir, 'refs');
        if (await Directory(refs).exists()) paths.add(refs);
      }
    }
    return paths.toList();
  }

  /// Only the SCM view opts into a positive limit. Checks for writes, diffs
  /// and other consumers keep the complete result or fail the entire read.
  /// Retry once if checkout moved HEAD during the read.
  Future<GitStatusData> readStatus(
      {bool hideUntracked = false,
      bool includeIgnored = false,
      bool ignoreSubmodules = false,
      int statusLimit = 0,
      num similarityThreshold = 50}) async {
    RangeError.checkValueInInterval(statusLimit, 0, 0x7fffffff, 'statusLimit');
    final metadata = await _linkedMetadata();
    for (var attempt = 0; attempt < 2; attempt++) {
      final branch = await currentBranch();
      final head = await _headRevision();
      var header = '';
      final page = await _readPorcelain(
          statusLimit: statusLimit,
          expandUntracked: !hideUntracked,
          hideUntracked: hideUntracked,
          ignoreSubmodules: ignoreSubmodules,
          similarityThreshold: similarityThreshold,
          onBranch: (field) => header = field);
      final entries = page.entries;
      final active = await _operationState(metadata);
      final remotes = await _git(['remote']);
      final tracking = GitBranchStatus.parse(header, branch,
          hasRemotes: (remotes.stdout as String).trim().isNotEmpty,
          merging: active.operation == GitInProgress.merge,
          rebasing: active.operation == GitInProgress.rebase,
          cherryPicking: active.operation == GitInProgress.cherryPick,
          operationHead: active.head,
          rebaseMessage: active.rebaseMessage,
          rebaseProgress: active.rebaseProgress,
          rebasePending: active.rebasePending);
      if (includeIgnored && !page.didHitLimit) {
        // An optional decoration lookup must never make a valid status
        // unusable on a repository with excessive ignored output.
        try {
          final ignored = await _git([
            'ls-files',
            '--others',
            '--ignored',
            '--exclude-standard',
            '--directory',
            '-z'
          ]);
          // Limit the optional paths retained by each repository snapshot.
          var remaining = 256 * 1024;
          var slots = 4096;
          for (final raw in (ignored.stdout as String).split('\u0000')) {
            if (raw.isEmpty) continue;
            if (slots == 0 || raw.length > remaining) break;
            remaining -= raw.length;
            slots--;
            final path =
                raw.endsWith('/') ? raw.substring(0, raw.length - 1) : raw;
            if (path.isNotEmpty) {
              entries.add(GitStatusEntry(x: '!', y: '!', path: path));
            }
          }
        } on GitRunFailure catch (error) {
          if (error.status == 'cancelled') rethrow;
        } on GitError {
          // The redacted output channel already records the failure.
        }
      }
      if (head == await _headRevision() && branch == await currentBranch()) {
        return (
          branch: branch,
          head: head,
          entries: statusLimit == 0
              ? entries
              : _StatusEntries(entries, statusLimit, page.didHitLimit),
          metadata: metadata,
          tracking: tracking,
        );
      }
    }
    throw GitError('读取状态时 HEAD 连续变化，请重新刷新。');
  }

  /// SCM chooses all/none per root. Other callers keep their own policy.
  Future<List<GitStatusEntry>> status(
      {bool expandUntracked = false,
      num similarityThreshold = 50,
      bool hideUntracked = false,
      bool ignoreSubmodules = false,
      void Function(String)? onBranch}) async {
    final page = await _readPorcelain(
        statusLimit: 0,
        expandUntracked: expandUntracked,
        similarityThreshold: similarityThreshold,
        hideUntracked: hideUntracked,
        ignoreSubmodules: ignoreSubmodules,
        onBranch: onBranch);
    return page.entries;
  }

  /// A declaration in .gitmodules alone does not make a nested repo a
  /// submodule. Read the parent's stage-zero gitlinks, including clean ones.
  Future<Set<String>> gitlinkPaths() async {
    final result = await _git(['ls-files', '--stage', '-v', '-z']);
    final paths = <String>{};
    for (final row in (result.stdout as String).split('\x00')) {
      if (row.isEmpty || !row.startsWith(' 160000 ', 1)) continue;
      final tab = row.indexOf('\t');
      if (tab < 0 || tab + 1 == row.length) continue;
      final fields = row.substring(0, tab).split(' ');
      if (fields.length == 4 && fields.last == '0' &&
          GitGraphHistory._oid.hasMatch(fields[2])) {
        paths.add(row.substring(tab + 1));
      }
    }
    return paths;
  }

  /// Returns changed files relative to this workspace folder.
  Future<Set<String>> changedSearchPaths() async {
    final location = await _git(['rev-parse', '--show-toplevel']);
    final worktree = await Directory((location.stdout as String).trimRight())
        .resolveSymbolicLinks();
    final workspace = await Directory(root).resolveSymbolicLinks();
    final entries = await status(expandUntracked: true);
    final paths = <String>{};
    for (final entry in entries) {
      final file = p.normalize(p.join(worktree, entry.path));
      if (p.isWithin(workspace, file)) {
        paths.add(p.relative(file, from: workspace).replaceAll('\\', '/'));
      }
    }
    return paths;
  }

  /// Keep patch bytes out of command lines, diagnostics and the worktree.
  Future<void> applyHunk(String patch,
      {required bool reverse,
      required Future<bool> Function() verify,
      required bool Function() current}) async {
    final dir = await Directory.systemTemp.createTemp('alula-hunk-');
    final file = File(p.join(dir.path, 'change.patch'));
    try {
      await file.writeAsString(patch, flush: true);
      if (!await verify()) throw GitError('差异上下文已变化，请刷新后重新选择。');
      await _git([
        'apply',
        '--cached',
        '--whitespace=nowarn',
        if (reverse) '--reverse',
        '--',
        file.absolute.path
      ], current: current);
    } finally {
      if (await file.exists()) await file.delete();
      await dir.delete();
    }
  }

  Future<String> inspectUntracked(String path, {String? expected}) async {
    String? receipt;
    await _git([
      '--literal-pathspecs',
      'ls-files',
      '--others',
      '--exclude-standard',
      '-z',
      '--',
      path
    ],
        retryStamp: expected,
        binaryOutput: true,
        onReceipt: (stamp) => receipt = stamp);
    if (receipt == null || (expected != null && receipt != expected)) {
      throw GitError('无法确认未跟踪文件的状态，请刷新后核对。');
    }
    return receipt!;
  }

  /// The runner binds the worktree bytes, index and branch to this path.
  Future<String> inspectDiscard(String path, {required bool deleted}) async {
    String? receipt;
    await _git(['--literal-pathspecs', 'ls-files', '--stage', '-z', '--', path],
        binaryOutput: true, onReceipt: (stamp) => receipt = stamp);
    if (receipt?.startsWith(deleted ? 'missing:' : 'file:') != true) {
      throw GitError('无法确认索引或磁盘文件状态，请刷新后重试。');
    }
    return receipt!;
  }

  Future<void> discardTracked(
      String path, String receipt, bool Function() current) async {
    await _git(['--literal-pathspecs', 'checkout-index', '--', path],
        retryStamp: receipt, current: current);
  }

  Future<String> inspectDelete(String path) async {
    String? receipt;
    await _git(['--literal-pathspecs', 'ls-files', '--stage', '-v', '-z', '--', path],
        binaryOutput: true, onReceipt: (stamp) => receipt = stamp);
    if (receipt?.startsWith('delete:') != true) {
      throw GitError('无法确认文件身份、权限或索引状态。');
    }
    return receipt!;
  }

  Future<void> removeTracked(
      String path, String receipt, bool Function() current) async {
    await _git(['rm', '--', path], retryStamp: receipt, current: current);
  }

  /// Both literal paths must resolve to exactly one ordinary source entry.
  /// An absent destination on disk may still have entries in the index.
  Future<String> moveEntry(String from, String to) async {
    final result = await _git([
      '--literal-pathspecs', 'ls-files', '--stage', '-z', '--', from, to
    ]);
    final row = result.stdout as String;
    final tab = row.indexOf('\t');
    if (tab > 0 && row.substring(tab + 1) == '$from\x00') {
      final fields = row.substring(0, tab).split(' ');
      if (fields.length == 3 &&
          const {'100644', '100755'}.contains(fields.first) &&
          GitGraphHistory._oid.hasMatch(fields[1]) && fields.last == '0') {
        return row.substring(0, tab);
      }
    }
    throw GitError('请确认源文件已在索引中，且目标路径未被占用。');
  }

  Future<void> move(String from, String to,
      {String? receipt, bool Function()? current}) async {
    final stamp = receipt ??
        (runner == null ? await inspectDiscard(from, deleted: false) : null);
    await _git(['mv', '--', from, to], retryStamp: stamp, current: current);
  }

  /// 暂存文件（paths 为相对仓库根路径）。
  Future<void> stage(List<String> paths,
      {String? retryStamp, bool Function()? current}) async {
    if (paths.isEmpty) return;
    await _git(['--literal-pathspecs', 'add', '--', ...paths],
        retryStamp: retryStamp, current: current);
  }

  /// 取消暂存。
  Future<void> unstage(List<String> paths, {String? retryStamp}) async {
    if (paths.isEmpty) return;
    // Path-limited reset uses the empty tree on an unborn branch. Unlike
    // rm --cached it also handles an added file edited again after staging.
    await _git(['--literal-pathspecs', 'reset', '-q', 'HEAD', '--', ...paths],
        retryStamp: retryStamp);
  }

  /// Missing or unreadable templates must not make status or editing fail.
  /// Automatic suggestions prefer a merge or squash message. The restore
  /// command explicitly requests only the configured file.
  Future<String?> commitTemplate({bool automatic = false}) async {
    Future<String?> read(String file) async {
      const limit = 64 * 1024;
      final source = File(file);
      try {
        final stat = await source.stat();
        if (stat.type != FileSystemEntityType.file ||
            stat.size <= 0 ||
            stat.size > limit) {
          return null;
        }
        final bytes = await source
            .openRead(0, stat.size)
            .fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
        if (bytes.length != stat.size || bytes.contains(0)) return null;
        final raw = utf8.decode(bytes, allowMalformed: true);
        // The reference removes the comment before the editor normalizes
        // standalone CR remnants into full line endings.
        final text = raw
            .replaceAll(RegExp(r'^\s*#.*$\n?', multiLine: true), '')
            .trim()
            .replaceAll(
                RegExp(r'\r\n?|\n'), raw.contains('\r\n') ? '\r\n' : '\n');
        return text.isEmpty ? null : text;
      } on FileSystemException {
        return null;
      }
    }

    try {
      if (automatic) {
        final dir = await _operationGitDir(await _linkedMetadata());
        if (dir != null) {
          for (final name in ['MERGE_MSG', 'SQUASH_MSG']) {
            final source = await _operationMarker(dir, name);
            if (source == null) continue;
            final text = await read(source.path);
            if (text != null) return text;
          }
        }
      }
      final result = await _git(['config', '--get', 'commit.template'],
          allowedExitCode: 1);
      if (result.exitCode != 0) return null;
      var path = (result.stdout as String).trim();
      if (path.isEmpty || path.contains('\u0000') || path.contains('\n')) {
        return null;
      }
      final home =
          Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
      if (home != null && path.startsWith('~/')) {
        path = p.join(home, path.substring(2));
      }
      return await read(p.normalize(p.join(root, path)));
    } on GitError {
      return null;
    } on GitRunFailure {
      return null;
    } on IOException {
      return null;
    }
  }

  /// Compare logical entries, not the stat cache rewritten by status.
  Future<({String branch, String? head, String index})> commitState() async {
    final index = await _git(['ls-files', '--stage', '-v', '-z']);
    return (branch: await currentBranch(), head: await _headRevision(),
        index: index.stdout as String);
  }

  /// Git generates the message and optional patch. The editor receives only
  /// the contents, never a shell command or a writable repository path.
  Future<void> commitInEditor({required Future<String?> Function(String) edit,
      required bool verbose, required bool requireUserConfig, bool signOff = false,
      bool signCommit = false, bool allowEmpty = false, bool noVerify = false,
      bool amend = false, bool Function()? current}) async {
    if (amend && allowEmpty) throw GitError('修订不能与空提交同时执行。');
    await _git([
      if (requireUserConfig) ...['-c', 'user.useConfigOnly=true'],
      'commit', '--edit', '--quiet', if (verbose) '--verbose',
      if (signOff) '--signoff', if (signCommit) '-S',
      if (allowEmpty) '--allow-empty', if (amend) '--amend',
      if (noVerify) '--no-verify',
    ], edit: edit, current: current);
  }

  /// 提交暂存内容；成功返回提交摘要首行，失败抛 GitError（如缺 user.email）。
  Future<String> commit(String message,
      {String? retryStamp, bool requireUserConfig = false, bool signOff = false,
      bool signCommit = false, bool allowEmpty = false, bool noVerify = false,
      bool amend = false, bool Function()? current}) async {
    if (amend && (allowEmpty || retryStamp != null)) throw GitError('请重新核对修订目标。');
    final reuse = amend && message.isEmpty;
    if (!reuse && message.trim().isEmpty) {
      throw GitError('提交信息不能为空');
    }
    final r = await _git([
      if (requireUserConfig) ...['-c', 'user.useConfigOnly=true'],
      'commit', if (signCommit) '-S', if (signOff) '--signoff',
      if (allowEmpty) '--allow-empty', if (amend) '--amend',
      if (noVerify) '--no-verify',
      if (reuse) '--no-edit' else ...['-m', message.trim()],
    ], retryStamp: retryStamp, current: current);
    final out = (r.stdout as String).trim();
    return out.split('\n').first;
  }

  // Let Git honor status.renames at the default threshold, as upstream does.
  List<String> _renameOptions(num value) => [
        if (value > 0 && value <= 100 && value != 50) '--find-renames=$value%',
      ];

  static const binaryDiff = '二进制文件 · 仅支持整文件操作';

  /// Read only the selected side. Ask Git to classify binary content using
  /// attributes and both blobs, including a replacement with zero bytes.
  Future<String> diff(
      {String? path,
      bool staged = false,
      GitStatusEntry? resource,
      num similarityThreshold = 50}) async {
    final paths =
        resource?.pathsForSide(staged: staged) ?? [if (path != null) path];
    final args = [
      '--literal-pathspecs',
      'diff',
      '--no-color',
      '--no-ext-diff',
      '--no-textconv',
      if (staged) '--cached',
      ..._renameOptions(similarityThreshold),
    ];
    if (paths.isEmpty) return (await _git(args)).stdout as String;
    final scope = ['--', ...paths];
    final stats = await _git([...args, '--numstat', '-z', ...scope]);
    if ((stats.stdout as String).startsWith('-\t-\t')) return binaryDiff;
    return (await _git([...args, ...scope])).stdout as String;
  }

  /// 提交历史（oneline，最新在前）。
  Future<List<String>> log({int limit = 20}) async {
    final r = await _git(['log', '--oneline', '-n', '$limit']);
    return (r.stdout as String)
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();
  }

  /// Use a commit ID to keep later pages on the same history after HEAD moves.
  Future<String?> historyHead() async {
    final result = await _git(
      ['rev-parse', '--verify', '--quiet', 'HEAD'],
      allowedExitCode: 1,
    );
    return result.exitCode == 0 ? (result.stdout as String).trim() : null;
  }

  /// Pin a stage-zero entry so a later preview can reject a replaced index.
  Future<String?> timelineIndexId(String path) async {
    final result = await _git(['rev-parse', '--verify', '--quiet', ':$path'],
        allowedExitCode: 1);
    return result.exitCode == 0 ? (result.stdout as String).trim() : null;
  }

  /// Follow a single literal path relative to [root]. Each result records the
  /// path at that commit, relative to the repository's top level.
  Future<List<GitFileCommit>> fileLog(
    String path, {
    required String head,
    required int skip,
    required int limit,
  }) async {
    final result = await _git([
      '--literal-pathspecs',
      'log',
      '--follow',
      '--name-status',
      '-z',
      '--format=%x00%H%x00%ct%x00%at%x00%an%x00%<(160,trunc)%s',
      '--encoding=UTF-8',
      // Git can lose rename traversal when --follow and --skip are combined.
      // Walk from the pinned HEAD and drop the prefix after Git follows it.
      '--max-count=${skip + limit}',
      head,
      '--',
      path,
    ]);
    final fields = (result.stdout as String).split('\u0000');
    final commits = <GitFileCommit>[];
    var index = 0;
    while (index < fields.length) {
      final hash = fields[index++];
      if (hash.isEmpty) continue;
      final seconds = int.parse(fields[index++]);
      final authored = int.parse(fields[index++]);
      final author = fields[index++];
      final subject = fields[index++].trimRight();
      final status = fields[index++].trim();
      var historicalPath = fields[index++];
      if (status.startsWith('R') || status.startsWith('C')) {
        historicalPath = fields[index++];
      }
      commits.add((
        version: (commit: hash, path: historicalPath, exists: status != 'D'),
        timestamp:
            DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true),
        authored:
            DateTime.fromMillisecondsSinceEpoch(authored * 1000, isUtc: true),
        author: author,
        subject: subject,
      ));
    }
    return commits.skip(skip).toList();
  }

  Future<List<int>> readFileVersion(GitFileVersion version,
      {required int maxBytes}) async {
    if (!version.exists) return const [];
    final object = '${version.commit}:${version.path}';
    final size = await _git(['cat-file', '-s', object]);
    if (int.parse((size.stdout as String).trim()) > maxBytes) {
      throw GitError('Git 版本超过预览大小限制');
    }
    final result = await _git(['cat-file', 'blob', object], binaryOutput: true);
    return result.stdout as List<int>;
  }
}

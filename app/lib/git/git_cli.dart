/// Git CLI 封装（docs/03 Git 行 / docs/09 W4）。
///
/// 通过 `git` 子进程操作工作区仓库，并把默认启动的 PID 登记给 Rust 监督器。
/// [runner] 可注入：单测用假 runner 验证参数与解析。
///
/// 口径约定：
/// - status 用 `--porcelain -z`（NUL 分隔、路径不转义，中文/空格路径安全）；
/// - 一律以工作区根为 cwd；仓库根 ≠ 工作区根时路径以仓库根为基准（git 语义）。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../process/process_lifecycle.dart';
import 'git_installation.dart';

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
  GitError(this.message);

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
  bool get hasStagedChanges => !(x == ' ' || x == '?');
  bool get hasUnstagedChanges => !(y == ' ' || y == '?');

  /// 展示状态码（未跟踪显示 ??）。
  String get code => isUntracked ? '??' : (x.trim() + y.trim());
}

typedef GitFileVersion = ({String commit, String path, bool exists});

typedef GitFileCommit = ({
  GitFileVersion version,
  DateTime timestamp,
  String subject,
});

class GitCli {
  GitCli({
    required this.root,
    this.runner,
    this.resolveInstallation,
    this.registerProcess,
    this.unregisterProcess,
  });

  /// 工作区根（git 命令的 cwd）。
  final String root;

  /// Injected runner for tests or callers that provide their own process policy.
  /// The default path uses Process.start so the Rust supervisor can track its PID.
  final ProcessRunner? runner;
  final Future<GitInstallation> Function()? resolveInstallation;
  final ProcessRegistrar? registerProcess;
  final ProcessUnregistrar? unregisterProcess;

  Future<ProcessResult> _git(
    List<String> args, {
    int? allowedExitCode,
    bool binaryOutput = false,
  }) async {
    final installation = await resolveInstallation?.call();
    final executable = installation?.executable ?? 'git';
    if (installation != null && args.first == '--no-optional-locks' &&
        !installation.optionalLocks) {
      args = args.sublist(1);
    }
    final customRunner = runner;
    final r = customRunner != null
        ? await customRunner(executable, args, workingDirectory: root)
        : await _runTracked(executable, args, binaryOutput: binaryOutput);
    if (r.exitCode != 0 && r.exitCode != allowedExitCode) {
      final err = (r.stderr as String).trim();
      throw GitError(err.isEmpty ? 'git ${args.first} 失败' : err);
    }
    return r;
  }

  Future<ProcessResult> _runTracked(
    String executable,
    List<String> args, {
    required bool binaryOutput,
  }) async {
    final process = await Process.start(
      executable,
      args,
      workingDirectory: root,
    );
    // Git may be mutating the worktree. A supervisor registration error must not
    // interrupt a command after it has started (for example during `git commit`).
    try {
      registerProcess?.call(process.pid, 'git', 'git ${args.first}', root);
    } catch (_) {}
    final Future<Object> stdout = binaryOutput
        ? process.stdout.fold(BytesBuilder(copy: false), (output, chunk) {
            output.add(chunk);
            return output;
          }).then((output) => output.takeBytes())
        : process.stdout.transform(utf8.decoder).join();
    final stderr = process.stderr.transform(utf8.decoder).join();
    try {
      final exitCode = await process.exitCode;
      final output = await Future.wait([stdout, stderr]);
      return ProcessResult(process.pid, exitCode, output[0], output[1]);
    } finally {
      try {
        unregisterProcess?.call(process.pid);
      } catch (_) {}
    }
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
  Future<String?> worktreeRoot() async {
    try {
      final result = await _git(['rev-parse', '--show-toplevel']);
      final path = (result.stdout as String).trimRight();
      return path.isEmpty ? null : p.normalize(path);
    } on GitError {
      return null;
    }
  }

  /// 当前分支名（ detached HEAD 返回 'HEAD'）。
  Future<String> currentBranch() async {
    final r = await _git(['rev-parse', '--abbrev-ref', 'HEAD']);
    return (r.stdout as String).trim();
  }

  /// 工作区状态（含未跟踪）。
  Future<List<GitStatusEntry>> status({bool expandUntracked = false}) async {
    final r = await _git([
      if (expandUntracked || resolveInstallation != null) '--no-optional-locks',
      'status',
      '--porcelain',
      '-z',
      if (expandUntracked) '--untracked-files=all',
    ]);
    final raw = r.stdout as String;
    final fields = raw.split('\u0000');
    final out = <GitStatusEntry>[];
    for (var i = 0; i < fields.length; i++) {
      final f = fields[i];
      if (f.isEmpty) continue;
      if (f.length < 4) continue; // 'XY ' 至少 4 字符
      final x = f[0];
      final y = f[1];
      // 未跟踪目录带尾部 '/'（git 语义），归一化去掉便于显示
      var path = f.substring(3);
      while (path.endsWith('/')) {
        path = path.substring(0, path.length - 1);
      }
      String? orig;
      // rename/copy 在 -z 格式里紧跟一个原路径字段
      if ((x == 'R' || x == 'C' || y == 'R' || y == 'C') &&
          i + 1 < fields.length) {
        orig = fields[i + 1];
        i++;
      }
      out.add(GitStatusEntry(x: x, y: y, path: path, origPath: orig));
    }
    return out;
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

  /// 暂存文件（paths 为相对仓库根路径）。
  Future<void> stage(List<String> paths) async {
    if (paths.isEmpty) return;
    await _git(['add', '--', ...paths]);
  }

  /// 取消暂存。
  Future<void> unstage(List<String> paths) async {
    if (paths.isEmpty) return;
    await _git(['reset', '-q', 'HEAD', '--', ...paths]);
  }

  /// 提交暂存内容；成功返回提交摘要首行，失败抛 GitError（如缺 user.email）。
  Future<String> commit(String message) async {
    if (message.trim().isEmpty) {
      throw GitError('提交信息不能为空');
    }
    final r = await _git(['commit', '-m', message.trim()]);
    final out = (r.stdout as String).trim();
    return out.split('\n').first;
  }

  /// diff 文本：默认工作区未暂存变更；[staged] 取暂存区；[path] 限定文件。
  Future<String> diff({String? path, bool staged = false}) async {
    final args = <String>['diff', '--no-color'];
    if (staged) args.add('--cached');
    if (path != null) args.addAll(['--', path]);
    final r = await _git(args);
    return r.stdout as String;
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
      '--format=%x00%H%x00%ct%x00%<(160,trunc)%s',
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

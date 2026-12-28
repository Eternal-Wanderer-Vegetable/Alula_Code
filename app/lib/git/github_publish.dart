import 'dart:io';

import 'package:path/path.dart' as p;

import 'git_cli.dart';
import 'github_auth.dart';
import 'github_repositories.dart';

String githubPublishName(String input) =>
    input.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_.]'), '-');

typedef CreatedRepository = ({int id, String branch});

/// The owner is the authenticated user. Never use a clone URL, redirect,
/// or HTML destination supplied by the response.
class GitHubPublishApi {
  GitHubPublishApi(this._session);
  final GitHubGitSession _session;
  String get owner => _session.login;

  Future<void> checkAvailable(String name) async {
    try {
      await _session.read('/repos/$owner/$name');
    } on GitHubAuthFailure catch (e) {
      if (e == GitHubAuthFailure.notFound) return;
      rethrow;
    }
    throw GitError('GitHub 仓库已存在，请更换名称。');
  }

  Future<CreatedRepository> create(String name, bool private) async {
    final data = await _session.createEmptyRepository(name, private: private);
    final repo = GitHubRepository.parse(data);
    if (data case {'default_branch': final String branch}
        when repo.name.toLowerCase() == '$owner/$name'.toLowerCase() &&
            repo.private == private &&
            branch.isNotEmpty &&
            normalizeGitBranchName(branch, '-') == branch &&
            validateFetchBranch(branch) == null) {
      return (id: repo.id, branch: branch);
    }
    throw GitError('创建返回的所有者、可见性或默认分支不符，已停止。');
  }

  Future<void> verify(String fullName, int id, bool private) async {
    final repo =
        GitHubRepository.parse(await _session.read('/repos/$fullName'));
    if (repo.id != id ||
        repo.name.toLowerCase() != fullName.toLowerCase() ||
        repo.private != private) {
      throw GitError('GitHub 仓库标识、所有者或可见性已变化。');
    }
  }

  Future<void> verifyHead(String fullName, String branch, String head) async {
    final ref = await _session.read('/repos/$fullName/git/ref/heads/$branch');
    if (ref
        case {
          'ref': final String name,
          'object': {'type': 'commit', 'sha': final String id}
        } when name == 'refs/heads/$branch' && id == head) {
      return;
    }
    throw GitError('未确认 GitHub 上的分支与本地提交一致。');
  }
}

class GitHubPublishSource {
  GitHubPublishSource._(
      this.git, this.branch, this.head, this.children, this.hasIgnore);
  final GitCli git;
  final String? branch, head;
  final List<String> children;
  final bool hasIgnore;
  bool get fresh => branch == null;
  bool get chooseFiles => fresh && !hasIgnore;

  static Future<GitHubPublishSource> inspect(GitCli git) async {
    final root = await git.worktreeRoot(reportUnsafe: true);
    if (root != null) {
      if (!p.equals(root, git.root)) throw GitError('请从所属仓库的根目录发布。');
      final state = await git.readStatus(hideUntracked: true);
      if (state.head == null ||
          state.branch == 'HEAD' ||
          state.tracking.operation != null ||
          state.tracking.rebasePending ||
          state.tracking.upstream != null) {
        throw GitError('请选择已有提交、无上游且没有进行中操作的本地分支。');
      }
      if ((await git.remotes()).entries.any((r) => r.name == 'origin')) {
        throw GitError('已存在 origin，请核对地址并使用发布分支或推送。');
      }
      return GitHubPublishSource._(
          git, state.branch, state.head, const [], false);
    }
    final children = <String>[];
    await for (final entry in Directory(git.root).list(followLinks: false)) {
      final name = p.basename(entry.path);
      if (name.toLowerCase() == '.git' ||
          name == 'HEAD' &&
              await Directory(p.join(git.root, 'objects')).exists()) {
        throw GitError('目录中已有 Git 元数据，请先检查仓库状态。');
      }
      if (children.length >= 512 || name.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
        throw GitError('顶层条目过多或包含控制字符，请先手动初始化并提交。');
      }
      children.add(name);
    }
    if (children.isEmpty) throw GitError('没有可提交的文件。');
    children.sort();
    return GitHubPublishSource._(git, null, null, List.unmodifiable(children),
        children.contains('.gitignore'));
  }

  Future<void> recheck() async {
    final next = await inspect(git);
    if (next.branch != branch ||
        next.head != head ||
        next.children.join('\n') != children.join('\n')) {
      throw GitError('目录、分支或提交已变化，请重新选择。');
    }
  }
}

/// A single confirmed operation. A retry retains only the created repository
/// and the local checkpoints for this operation. No cleanup, force or re-POST.
class GitHubPublication {
  GitHubPublication(this.source, this.api, this.settings,
      {required this.name,
      required this.private,
      required Set<String> selected})
      : selected = Set.unmodifiable(selected),
        _head = source.head {
    if (name != githubPublishName(name) ||
        name.endsWith('.git') ||
        name == '.' ||
        name == '..' ||
        name.isEmpty ||
        name.length > 100) {
      throw GitError('请输入有效的仓库名称。');
    }
    settings.remote(fullName);
    if (source.fresh &&
        (selected.isEmpty ||
            !source.children.toSet().containsAll(selected) ||
            source.hasIgnore && selected.length != source.children.length)) {
      throw GitError('请检查首个提交的文件选择。');
    }
  }
  final GitHubPublishSource source;
  final GitHubPublishApi api;
  final GitHubGitSettings settings;
  final String name;
  final bool private;
  final Set<String> selected;
  String get fullName => '${api.owner}/$name';
  Uri get link => Uri.https('github.com', '/$fullName');
  String? _head;
  CreatedRepository? _created;
  bool _attempted = false, _initialized = false, _running = false;
  bool _ignoreWritten = false;
  bool _originVerified = false;
  Set<String>? _firstFiles;
  bool get canRetry => _created != null;
  bool get attempted => _attempted;
  String get visibility => private ? '私有' : '公开';
  String get residue => [
        if (_created != null)
          '已创建$visibility仓库 $fullName。'
        else if (_attempted)
          '请在 GitHub 核对 $fullName 是否已创建，勿重复创建。',
        if (_initialized) '本地已初始化。',
        if (_ignoreWritten) '已写入 .gitignore。',
        if (_head != null) '本地提交 ${_head!.substring(0, 8)}。',
        if (_originVerified) '已配置 origin。',
        if (_created != null) '已保留本地文件、暂存区和已有远端。修正问题后可核对并重试。',
      ].join();

  Future<Uri> run(
      {required bool Function() current,
      required void Function(String) progress}) async {
    if (_running || _attempted && !canRetry) throw GitError('请先核实上次创建的结果。');
    _running = true;
    void check() {
      if (!current()) throw GitError('工作区或授权上下文已变化，已停止发布。');
    }

    final git = source.git;
    try {
      check();
      if (_created == null) {
        progress('检查仓库名称');
        await api.checkAvailable(name);
        await source.recheck();
        check();
        progress('创建$visibility仓库 $fullName');
        _attempted = true;
        _created = await api.create(name, private);
      }
      final repo = _created!;
      check();
      await api.verify(fullName, repo.id, private);
      check();
      final branch = source.branch ?? repo.branch;
      if (source.fresh && !_initialized) {
        progress('初始化本地仓库');
        await source.recheck();
        check();
        await git.initRepository(defaultBranchName: branch, current: current);
        _initialized = true;
      }
      final root = await git.worktreeRoot();
      check();
      if (root == null || !p.equals(root, git.root)) {
        throw GitError('本地仓库已变化，未继续发布。');
      }
      if (_head == null) {
        progress('创建首个提交');
        await _firstCommit(branch, current);
      }
      check();
      final state = await git.readStatus(hideUntracked: true);
      if (state.head != _head ||
          state.branch != branch ||
          state.tracking.operation != null ||
          state.tracking.rebasePending ||
          state.tracking.upstream != null &&
              state.tracking.upstream != 'origin/$branch') {
        throw GitError('分支、提交或上游发生变化，未继续推送。');
      }
      progress('核对 origin 与远端可见性');
      final url = settings.remote(fullName);
      final catalog = await git.ensurePublishOrigin(url,
          current: current, create: !_originVerified);
      _originVerified = true;
      check();
      await api.verify(fullName, repo.id, private);
      check();
      if (state.tracking.upstream == null) {
        final plan = await git.planPublish(
            catalog, catalog.entries.singleWhere((r) => r.name == 'origin'));
        if (plan.localBranch != branch || plan.head != _head) {
          throw GitError('推送前分支或提交已变化。');
        }
        progress('推送 $branch 并设置上游');
        await git.publish(plan, current: current);
      }
      check();
      progress('核对远端提交和上游');
      await api.verify(fullName, repo.id, private);
      await api.verifyHead(fullName, branch, _head!);
      await git.ensurePublishOrigin(url, current: current, create: false);
      final after = await git.readStatus(hideUntracked: true);
      check();
      if (after.tracking.upstream != 'origin/$branch' ||
          after.head != _head ||
          after.branch != branch ||
          after.tracking.ahead != 0 ||
          after.tracking.behind != 0) {
        throw GitError('本地跟踪关系或提交尚未核实。');
      }
      return link;
    } finally {
      _running = false;
    }
  }

  Future<void> _firstCommit(String branch, bool Function() current) async {
    final git = source.git;
    final ignored = source.children.where((item) => !selected.contains(item));
    if (ignored.isNotEmpty && !_ignoreWritten) {
      final file = File(p.join(git.root, '.gitignore'));
      String pattern(String name) =>
          '/${name.replaceAllMapped(RegExp(r'[\\*?\[\] ]'), (m) => '\\${m[0]}')}';
      if (!current()) throw GitError('已取消。');
      await file.create(exclusive: true);
      await file.writeAsString(ignored.map(pattern).join('\n'), flush: true);
      _ignoreWritten = true;
    }
    final before = await git.readStatus(statusLimit: 10000);
    final roots = {...selected, if (_ignoreWritten) '.gitignore'};
    bool allowed(String path) => roots.contains(path.split('/').first);
    if (before.head != null ||
        before.branch != branch ||
        before.didHitLimit ||
        before.entries.any((e) =>
            !e.isUntracked && !(_firstFiles?.contains(e.path) ?? false))) {
      throw GitError('初始分支或暂存区已变化，请检查本地仓库。');
    }
    final files =
        before.entries.where((e) => allowed(e.path)).map((e) => e.path).toSet();
    if (files.isEmpty ||
        files.length > 10000 ||
        _firstFiles != null &&
            (!_firstFiles!.containsAll(files) ||
                files.length != _firstFiles!.length)) {
      throw GitError('没有可提交的文件或文件清单已变化。');
    }
    _firstFiles = files;
    if (before.entries.any((e) => e.isUntracked && allowed(e.path))) {
      final paths = files.toList();
      for (var i = 0; i < paths.length; i += 64) {
        await git.stage(paths.skip(i).take(64).toList(), current: current);
      }
    }
    final staged = await git.readStatus(statusLimit: 10000);
    final entries = staged.entries.where((e) => e.hasStagedChanges);
    if (staged.head != null ||
        staged.branch != branch ||
        staged.didHitLimit ||
        entries.length != files.length ||
        !entries
            .every((e) => files.contains(e.path) && e.x == 'A' && e.y == ' ')) {
      throw GitError('暂存内容与首个提交的清单不符。');
    }
    await git.commit('first commit', current: current);
    final committed = await git.readStatus(hideUntracked: true);
    final reader = GitCommitDetails(git);
    try {
      final id = committed.head;
      if (id == null || committed.branch != branch) throw GitError('无法核实首个提交。');
      final info = await reader.read(id);
      final changes = await reader.changes(info);
      if (info.parents.isNotEmpty ||
          changes.files.length != files.length ||
          changes.files.any((e) => e.submodule || !files.contains(e.path))) {
        throw GitError('首个提交清单不符，请在本地检查。');
      }
      _head = id;
    } finally {
      reader.close();
    }
  }
}

import 'dart:async';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_repositories.dart';
import 'package:alula_app/git/git_repository_selection.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:alula_app/workspace/workspace_watcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  late String root, alpha, beta;
  late AlulaGitRunner runner;

  void git(List<String> args, {String? at}) {
    final result = Process.runSync('git', args, workingDirectory: at ?? root);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
  }

  GitCli client(String path) => GitCli(root: path, commands: runner);

  GitScanPlan plan({
    String? folder,
    bool? detect,
    int? limit,
    bool trusted = true,
    List<String> ignored = const [],
  }) =>
      GitScanPlan.from(WorkspaceConfiguration(
        roots: WorkspaceRoots.folder(folder ?? root),
        workspaceTrusted: trusted,
        user: {
          if (detect != null) 'git.detectWorktrees': detect,
          if (limit != null) 'git.detectWorktreesLimit': limit,
          'git.ignoredRepositories': ignored,
        },
      ));

  Future<GitRepositories> scan(GitScanPlan plan) =>
      plan.discover(runner, activeFile: null, query: client);

  void init(String path) {
    Directory(path).createSync();
    git(['init', '-q', '-b', 'main'], at: path);
    git([
      '-c',
      'user.name=Fixture',
      '-c',
      'user.email=fixture@example.invalid',
      '-c',
      'commit.gpgSign=false',
      'commit',
      '-qm',
      'base',
      '--allow-empty',
    ], at: path);
  }

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-openwork-');
    addTearDown(() => deleteWatchedFixture(temp));
    final dir = temp.resolveSymbolicLinksSync();
    root = p.join(dir, 'main');
    alpha = p.join(dir, 'alpha 开发');
    beta = p.join(dir, 'beta');
    init(root);
    git(['worktree', 'add', '-q', '-b', 'dev/alpha', alpha]);
    git(['worktree', 'add', '-q', '-b', 'dev/beta', beta]);
    runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
  });

  test('detection is opt-in and the limit includes the primary worktree',
      () async {
    final initial = plan();
    final all = plan(detect: true);
    final one = plan(detect: true, limit: 1);
    final two = plan(detect: true, limit: 2);
    final exact = plan(detect: true, limit: 3);
    expect({
      initial.identity,
      all.identity,
      one.identity,
      two.identity,
      exact.identity
    }, hasLength(5));
    expect((await scan(initial)).roots, [root]);
    expect((await scan(all)).roots, [root, alpha, beta]);
    for (final (request, expected, exceeded) in [
      (one, [root], true),
      (two, [root, alpha], true),
      (exact, [root, alpha, beta], false),
      (plan(detect: false), [root], false),
    ]) {
      final found = await scan(request);
      expect(found.roots, expected);
      expect(found.worktreeLimitReached, exceeded);
    }
  });

  test('only the trusted primary discovers siblings and respects ignored paths',
      () async {
    expect((await scan(plan(folder: alpha, detect: true))).roots, [alpha]);
    expect((await scan(plan(detect: true, trusted: false))).roots, [root]);
    final found = await scan(plan(detect: true, ignored: [alpha]));
    expect(found.roots, [root, beta]);
    expect(found.ownerOf(p.join(alpha, 'file.txt')), isNull);
    expect(found.ownerOf(p.join(beta, 'file.txt')), beta);
    final relative = p.relative(beta, from: root);
    expect((await scan(plan(detect: true, ignored: [relative]))).roots,
        [root, alpha]);
  });

  test(
      'a stale registration cannot add an unrelated repository at the old path',
      () async {
    final enabled = plan(detect: true);
    Directory(beta).deleteSync(recursive: true);
    expect((await scan(enabled)).roots, [root, alpha]);
    final other = p.join(p.dirname(root), 'unrelated');
    init(other);
    git(['worktree', 'add', '-q', '-b', 'dev/beta', beta], at: other);
    final rows = await client(root).listWorktrees();
    expect(rows.any((tree) => p.equals(tree.path, beta)), isTrue);
    expect(await client(root).ownsWorktree(client(beta)), isFalse);
    expect((await scan(enabled)).roots, [root, alpha]);
  });

  test(
      'the primary workspace watcher requests discovery on worktree add and remove',
      () async {
    final extra = p.join(p.dirname(root), 'extra');
    final enabled = plan(detect: true);

    // Separate subscriptions keep delayed add events out of the remove check.
    Future<List<String>> observe(List<String> command) async {
      final discovered = Completer<GitRepositories>();
      final store = GitStatusStore(
        delay: const Duration(milliseconds: 50),
        read: (path, _) => client(path).readStatus(),
        onChanged: (_) {},
        onError: (path, error) => fail('$path $error'),
        onDiscover: () async {
          if (!discovered.isCompleted) discovered.complete(scan(enabled));
        },
      )
        ..configure(true, [root], detectWorktrees: true)
        ..reconcile([root]);
      final watcher = WorkspaceWatcher(
        root: root,
        debounce: const Duration(milliseconds: 100),
        onChanged: store.changed,
      );
      try {
        await store.refresh(root);
        await watcher.start();
        expect(watcher.isWatching, isTrue);
        git(['worktree', ...command]);
        final found =
            await discovered.future.timeout(const Duration(seconds: 10));
        return found.roots;
      } finally {
        store.clear();
        await watcher.stop();
      }
    }

    expect(await observe(['add', '-q', '--detach', extra, 'HEAD']),
        [root, alpha, beta, extra]);
    expect(await observe(['remove', extra]), [root, alpha, beta]);
  });

  test(
      'linked roots keep independent indexes and release only their own watches',
      () async {
    const name = 'shared.txt';
    File(p.join(alpha, name)).writeAsStringSync('staged\n');
    git(['add', '--', name], at: alpha);
    File(p.join(beta, name)).writeAsStringSync('untracked\n');
    final found = await scan(plan(detect: true));
    final selection = GitRepositorySelection()
      ..bind(root, [root])
      ..reconcile(found.roots, null, null);
    final store = GitStatusStore(
      read: (path, bind) => client(path).readStatus(),
      onChanged: (_) {},
      onError: (path, error) => fail('$path $error'),
      onDiscover: () async {},
    )
      ..pause(null)
      ..configure(true, [root])
      ..reconcile(selection.open);
    addTearDown(store.clear);
    for (final path in selection.open) {
      await store.refresh(path);
    }
    expect(store[root]!.branch, 'main');
    expect(store[root]!.entries, isEmpty);
    final left = store[alpha]!, right = store[beta]!;
    expect((left.branch, right.branch), ('dev/alpha', 'dev/beta'));
    expect((left.workspace, right.workspace), (root, root));
    expect((left.entries.single.path, right.entries.single.path), (name, name));
    expect((left.staged, left.untracked), (true, false));
    expect((right.staged, right.untracked), (false, true));

    final watches = store.watcherCount;
    selection
      ..close([alpha])
      ..reconcile(found.roots, null, null);
    store.reconcile(selection.open);
    expect(store[alpha], isNull);
    expect(store[beta], same(right));
    expect(store.watcherCount, allOf(greaterThan(0), lessThan(watches)));
    store.reconcile((await scan(plan(detect: false))).roots);
    expect(store[beta], isNull);
    expect(store.repositoryCount, 1);
    expect(store.watcherCount, 0);
    store.clear();
    expect(store.repositoryCount, 0);
    expect(store.pendingCount, 0);
  });
}

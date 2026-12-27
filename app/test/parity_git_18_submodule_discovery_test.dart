import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_repositories.dart';
import 'package:alula_app/workbench/workspace_configuration.dart';
import 'package:alula_app/workbench/workspace_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

const _module = '子 目录/模块 😀';
const _uninitialized = '尚未初始化';
const _nested = 'lib/inner';

class _InterruptedIndex extends GitCli {
  _InterruptedIndex(this.failure,
      {required super.root, required super.commands});
  final String failure;

  @override
  Future<Set<String>> gitlinkPaths() async => throw GitRunFailure(failure);
}

void main() {
  late String dir, root, seed, child;
  late AlulaGitRunner runner;
  String path(String base, String relative) =>
      p.joinAll([base, ...relative.split('/')]);

  String git(String cwd, List<String> args) {
    final result = Process.runSync(
        'git',
        [
          '-c',
          'user.name=Fixture',
          '-c',
          'user.email=fixture@example.invalid',
          '-c',
          'commit.gpgSign=false',
          '-c',
          'core.hooksPath=disabled-hooks',
          '-c',
          'core.autocrlf=false',
          '-c',
          'protocol.file.allow=always',
          ...args,
        ],
        workingDirectory: cwd,
        stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: '$args\n${result.stderr}');
    return result.stdout as String;
  }

  void init(String folder) {
    Directory(folder).createSync(recursive: true);
    git(folder, ['init', '-qb', 'main']);
    File(p.join(folder, 'note.txt')).writeAsStringSync('tracked 🥝\r\n');
    git(folder, ['add', 'note.txt']);
    git(folder, ['commit', '-qm', 'initial']);
  }

  void module(String cwd, String source, String name, String relative) => git(
      cwd, ['submodule', 'add', '-q', '--name', name, '--', source, relative]);

  void link(String cwd, String relative) {
    final oid = git(seed, ['rev-parse', 'HEAD']).trim();
    git(cwd, ['update-index', '--add', '--cacheinfo', '160000,$oid,$relative']);
  }

  File declarations(String cwd) => File(p.join(cwd, '.gitmodules'));
  String section(String name, String relative) =>
      '[submodule "$name"]\r\n\tpath = "$relative"\r\n\turl = ../seed\r\n';

  GitScanPlan plan({
    Object auto = false,
    bool? detect,
    int? limit,
    bool trusted = true,
    List<String> ignored = const [],
    List<String>? folders,
    Map<String, Map<String, Object?>> resources = const {},
    Set<String> unavailable = const {},
  }) =>
      GitScanPlan.from(
          WorkspaceConfiguration(
              roots: folders == null
                  ? WorkspaceRoots.folder(root)
                  : WorkspaceRoots.untitled(folders),
              workspaceTrusted: trusted,
              folders: resources,
              user: {
                'git.autoRepositoryDetection': auto,
                'git.ignoredRepositories': ignored,
                if (detect != null) 'git.detectSubmodules': detect,
                if (limit != null) 'git.detectSubmodulesLimit': limit,
              }),
          unavailable: unavailable);

  Future<GitRepositories> scan(
    GitScanPlan config, {
    String? active,
    List<String> manual = const [],
    List<String> closed = const [],
  }) =>
      config.discover(runner,
          activeFile: active,
          manual: manual,
          closed: closed,
          query: (path) => GitCli(root: path, commands: runner));

  setUp(() {
    final temp = Directory.systemTemp.createTempSync('alula-submodules-');
    addTearDown(() => deleteWatchedFixture(temp));
    dir = temp.resolveSymbolicLinksSync();
    root = p.join(dir, 'parent');
    child = path(root, _module);
    seed = p.join(dir, 'seed');
    init(seed);
    init(root);
    runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
  });

  test(
      'each parent expands its own initialized modules and stops at closed roots',
      () async {
    final middle = p.join(dir, 'middle');
    init(middle);
    module(middle, seed, 'inner', _nested);
    git(middle, ['commit', '-qm', 'inner link']);
    module(root, middle, 'outer', _module);
    git(child, ['submodule', 'update', '-q', '--init']);
    final inner = path(child, _nested);
    final note = p.join(inner, 'note.txt');
    final before = git(root, ['ls-files', '--stage', '-z']);
    final config = plan(limit: 1);
    final all = await scan(config, active: note);
    expect(all.roots, [root, child, inner]);
    expect(all.activeRoot, inner);
    expect(all.ownerOf(p.join(child, 'note.txt')), child);
    expect(all.submoduleParents, {child: root, inner: child});
    expect(all.submoduleLinks, {
      root: {_module: child},
      child: {_nested: inner},
    });
    expect(all.submodulePaths, {
      root: [child],
      child: [inner]
    });
    expect(all.submoduleLimitReached, isFalse);
    final closed = await scan(config, closed: [child]);
    expect(closed.roots, [root]);
    expect(closed.ownerOf(child), root);
    expect(closed.ownerOf(note), isNull);
    final manual = await scan(config, closed: [root], manual: [child]);
    expect(manual.roots, [root, child, inner]);
    expect(manual.ownerOf(note), inner);
    expect((await scan(plan(unavailable: {root}))).roots, isEmpty);
    expect(git(root, ['ls-files', '--stage', '-z']), before);
  });

  test(
      'declaration order counts uninitialized slots and skips incomplete declarations',
      () async {
    module(root, seed, 'outer', _module);
    final pending = p.join(root, _uninitialized);
    Directory(pending).createSync();
    link(root, _uninitialized);
    declarations(root).writeAsStringSync(
        '\uFEFF[submodule "incomplete"]\r\npath = ignored\r\n'
        '${section("pending", _uninitialized)}${section("outer", _module)}');
    final zero = plan(limit: 0);
    final one = plan(limit: 1);
    final two = plan(limit: 2);
    final off = plan(detect: false);
    expect({zero.identity, one.identity, two.identity, off.identity},
        hasLength(4));
    expect(plan().detectSubmodules, isTrue);
    expect(off.detectSubmodules, isFalse);
    for (final config in [zero, one, off, plan(trusted: false)]) {
      final found = await scan(config);
      expect(found.roots, [root]);
      expect(found.submoduleLimitReached, config.detectSubmodules);
      expect(found.ownerOf(child), root);
      expect(found.ownerOf(p.join(child, 'note.txt')), isNull);
      expect(found.ownerOf(p.join(pending, 'missing')), isNull);
    }
    final both = await scan(two);
    expect(both.roots, [root, child]);
    expect(both.submodulePaths[root], unorderedEquals([pending, child]));
    expect(both.submoduleParentOf(child), root);
    expect(both.submoduleParentOf(pending), isNull);
    expect(both.submoduleLimitReached, isFalse);
    expect(File(p.join(pending, '.git')).existsSync(), isFalse);
    expect((await scan(off, manual: [child])).roots, [root, child]);
    final file = p.join(child, 'note.txt');
    final active =
        await scan(plan(auto: 'openEditors', limit: 1), active: file);
    expect(active.activeRoot, child);
    expect(
        (await scan(plan(auto: 'openEditors', ignored: [_module]),
                active: file))
            .roots,
        [root]);
    expect((await scan(plan(ignored: [child]))).roots, [root]);
  });

  test('folder scope, ordinary discovery and removed gitlinks stay independent',
      () async {
    module(root, seed, 'outer', _module);
    final other = p.join(dir, 'another');
    final ordinary = p.join(root, 'ordinary');
    init(ordinary);
    init(other);
    final plainFolder = p.join(root, 'src');
    Directory(plainFolder).createSync();
    final second = p.join(other, 'second');
    module(other, seed, 'second', 'second');
    declarations(root).writeAsStringSync(
        section('fake', 'ordinary') + section('plain', 'src'),
        mode: FileMode.append);
    final config = plan(folders: [
      root,
      other
    ], resources: {
      root: {'git.detectSubmodules': false}
    });
    final scoped = await scan(config);
    expect(scoped.roots, [root, other, second]);
    expect(scoped.submoduleParents, {second: other});
    final plain =
        await scan(plan(auto: true, detect: false, folders: [root, other]));
    expect(plain.roots, containsAll([ordinary, second]));
    expect(plain.submoduleParents, {second: other});
    expect(plain.ownerOf(p.join(ordinary, 'note.txt')), ordinary);
    final detected = await scan(plan());
    expect(detected.roots, [root, child]);
    final parent = GitCli(root: root, commands: runner);
    expect(await detected.canOpenSubmodule(parent, child), isTrue);
    expect(await detected.canOpenSubmodule(parent, ordinary), isFalse);
    final marker = File(p.join(child, '.git'));
    // Git for Windows hides .git, which prevents truncating it in place.
    final initial = marker.renameSync(p.join(child, '.git-backup'));
    try {
      marker.writeAsStringSync('gitdir: ../missing\n');
      expect(await detected.canOpenSubmodule(parent, child), isFalse);
      marker.writeAsBytesSync([255]);
      expect(await detected.canOpenSubmodule(parent, child), isFalse);
    } finally {
      if (marker.existsSync()) marker.deleteSync();
      initial.renameSync(marker.path);
    }
    git(root, ['update-index', '--force-remove', '--', _module]);
    expect(await detected.canOpenSubmodule(parent, child), isFalse);
    final removed = await scan(plan());
    expect(removed.roots, [root]);
    expect(removed.submodulePaths[root], isEmpty);
    expect(removed.submoduleParents, isEmpty);
    expect(removed.ownerOf(p.join(child, 'note.txt')), isNull);
    expect(removed.ownerOf(p.join(ordinary, 'note.txt')), isNull);
    expect(removed.ownerOf(p.join(plainFolder, 'note.txt')), root);
  });

  test('a sibling gitdir cannot impersonate a module with a distinct name',
      () async {
    module(root, seed, 'alpha', _module);
    module(root, seed, 'beta', 'sibling');
    final sibling = p.join(root, 'sibling');
    final admin = p.join(root, '.git', 'modules', 'beta');
    final config = p.join(admin, 'config');
    final keys =
        git(root, ['config', '--file', config, '--name-only', '--list']);
    if (LineSplitter.split(keys).contains('core.worktree')) {
      git(root, ['config', '--file', config, '--unset', 'core.worktree']);
    }
    final before = await scan(plan());
    expect(before.submoduleParents, {child: root, sibling: root});
    final parent = GitCli(root: root, commands: runner);
    expect(await before.canOpenSubmodule(parent, child), isTrue);
    final marker = File(p.join(child, '.git'));
    marker.renameSync(p.join(child, '.git-original'));
    final other = p.split(p.relative(admin, from: child)).join('/');
    marker.writeAsStringSync('gitdir: $other\n');
    expect(await before.canOpenSubmodule(parent, child), isFalse);
    final after = await scan(plan());
    expect(after.roots, [root, sibling]);
    expect(after.submoduleParents, {sibling: root});
    expect(after.ownerOf(p.join(child, 'note.txt')), isNull);
  });

  test('oversized index preserves the parent while cancellation propagates',
      () async {
    module(root, seed, 'outer', _module);
    Future<GitRepositories> failed(String reason) => plan().discover(runner,
        activeFile: null,
        query: (path) =>
            _InterruptedIndex(reason, root: path, commands: runner));
    final partial = await failed('outputLimit');
    expect(partial.truncated, isTrue);
    expect(partial.roots, [root]);
    expect(partial.submoduleLinks[root], isEmpty);
    expect(partial.ownerOf(p.join(child, 'note.txt')), isNull);
    final previous = await scan(plan());
    expect(
        await previous.canOpenSubmodule(
            _InterruptedIndex('timeout', root: root, commands: runner), child),
        isFalse);
    await expectLater(
        failed('cancelled'),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'status', 'cancelled')));
  });

  test(
      'invalid declarations, linked worktrees and escaping aliases cannot become modules',
      () async {
    module(root, seed, 'outer', _module);
    final linked = p.join(root, 'linked');
    git(child, ['worktree', 'add', '-q', '--detach', linked, 'HEAD']);
    link(root, 'linked');
    final alias = p.join(root, 'alias', 'nested');
    if (!Platform.isWindows) {
      init(p.join(seed, 'nested'));
      link(root, 'alias/nested');
      Link(p.dirname(alias)).createSync(seed);
    }
    declarations(root).writeAsStringSync([
      section('external', '../seed'),
      section('self', '.'),
      section('absolute', seed),
      section('linked', 'linked'),
      section('alias', 'alias/nested'),
    ].join());
    final all = await scan(plan());
    expect(all.roots, [root]);
    expect(all.submoduleParents, isEmpty);
    final parent = GitCli(root: root, commands: runner);
    expect(await all.canOpenSubmodule(parent, linked), isFalse);
    expect(await all.canOpenSubmodule(parent, alias), isFalse);
    expect(all.ownerOf(p.join(linked, 'note.txt')), isNull);
    expect((await scan(plan(auto: true))).submoduleParents, isEmpty);
    expect(
        git(child, ['worktree', 'list', '--porcelain']), contains('detached'));
  });
}

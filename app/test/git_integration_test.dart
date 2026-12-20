// GitCli 真 git 集成测试：临时仓库全流程（status→stage→diff→commit→log）。
// GitHub Actions 与本机都有 git；仓库内已配置局部 user（不依赖全局配置）。
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_installation.dart';
import 'package:path/path.dart' as p;

import 'package:alula_app/git/git_cli.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/temp_repo.dart';

void main() {
  late Directory repo;
  late GitCli git;

  setUp(() async {
    repo = await createTempRepo(prefix: 'alula_git_it', extraFiles: {
      'src/main.rs': 'fn main() {}\n',
      'notes.txt': 'hello\n',
    });
    git = GitCli(root: repo.path);
  });

  tearDown(() async {
    if (repo.existsSync()) await repo.delete(recursive: true);
  });

  test('全流程：status → stage → diff → commit → log → 干净', () async {
    expect(await git.isRepo(), isTrue);
    expect(await git.currentBranch(), 'main');

    // 初始：2 个未跟踪条目（notes.txt + src/ 目录折叠；README 已提交）
    final initial = await git.status();
    expect(initial.where((e) => e.isUntracked).length, 2);

    // stage 两个文件
    await git.stage(['notes.txt', 'src/main.rs']);
    final staged = await git.status();
    expect(staged.where((e) => e.hasStagedChanges).length, 2);

    // 暂存 diff 非空
    final d = await git.diff(path: 'notes.txt', staged: true);
    expect(d, contains('+hello'));

    // 提交
    final summary = await git.commit('feat: 初始内容');
    expect(summary, contains('feat: 初始内容'));

    final clean = await git.status();
    expect(clean, isEmpty, reason: '提交后工作区干净');

    final log = await git.log(limit: 5);
    expect(log.length, 2, reason: 'init + feat 两次提交');
    expect(log.first, contains('feat: 初始内容'));
  });

  test('background change scans preserve the process failure contract',
      () async {
    final missing = GitCli(root: p.join(repo.path, 'removed'));
    await expectLater(
      missing.changedSearchPaths(),
      throwsA(allOf(
        isA<ProcessException>(),
        isA<GitRunFailure>().having((e) => e.status, 'status', 'unavailable'),
      )),
    );
  });

  test('默认 Git runner 登记 PID，取消后回收进程树并拒绝旧请求', () async {
    final core = AlulaCore.load();
    final commands = AlulaGitRunner(core);
    addTearDown(commands.close);
    final exe =
        p.join(repo.path, '.git', Platform.isWindows ? 'slow.exe' : 'slow');
    final build = await Process.run('rustc', [
      '../tools/vscode-parity/fixtures/git-20/runner.rs',
      '-o',
      exe,
    ]);
    expect(build.exitCode, 0, reason: build.stderr.toString());
    final mode = File(p.join(repo.path, '.git', 'runner-mode'));
    mode.writeAsStringSync('slow');
    final tracked = GitCli(
      root: repo.path,
      commands: commands,
      resolveInstallation: () async => GitInstallation('ready', path: exe),
    );
    final cancelled = throwsA(
        isA<GitRunFailure>().having((e) => e.status, 'status', 'cancelled'));
    final pending = expectLater(tracked.status(), cancelled);
    List<AlulaManagedProcess> processes() => core.runtime
        .processSnapshot()
        .where((row) => row.kind == 'git' && row.workspace == repo.path)
        .toList();
    // The OS can add helper processes. Require the actual fixture parent
    // and its direct child, then check the whole tree on cancellation.
    Iterable<AlulaManagedProcess> fixture(List<AlulaManagedProcess> rows) =>
        rows.where((row) => row.name == p.basename(exe));
    var rows = processes();
    for (var i = 0; fixture(rows).length < 2 && i < 80; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      rows = processes();
    }
    expect(rows.map((row) => row.rootPid).toSet(), hasLength(1));
    final pair = fixture(rows);
    expect(pair.map((row) => row.pid).toSet(), hasLength(2));
    final parent = pair.singleWhere((row) => row.pid == row.rootPid);
    expect(parent.label, 'git status');
    expect(
        pair.singleWhere((row) => row.pid != parent.pid).parentPid, parent.pid);
    commands.close();
    await pending;
    expect(processes(), isEmpty);
    mode.writeAsStringSync('late');
    await expectLater(tracked.status(), cancelled);
    final fresh = AlulaGitRunner(core);
    addTearDown(fresh.close);
    await expectLater(
        fresh.execute(exe, repo.path, ['status'],
            timeout: const Duration(milliseconds: 150)),
        throwsA(
            isA<GitRunFailure>().having((e) => e.status, 'status', 'timeout')));
    expect(processes(), isEmpty);
    mode.writeAsStringSync('stdout');
    await expectLater(
        fresh.execute(exe, repo.path, ['status']),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'status', 'outputLimit')));
    mode.writeAsStringSync('verbose');
    await expectLater(
        fresh.execute(exe, repo.path, ['commit']),
        throwsA(isA<GitRunFailure>()
            .having((e) => e.status, 'status', 'writeUnknown')));
    expect(File(p.join(repo.path, '.git', 'finished')).existsSync(), isTrue);
    expect(processes(), isEmpty);
    expect((await git.status()).map((e) => e.path), contains('notes.txt'));
  });

  test('Git worker preserves binary blobs, UTF-8 BOM, CRLF and NUL', () async {
    const name = '路径 👩‍💻 e\u0301.txt';
    final bytes = [
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode('👩‍💻 e\u0301\r\n'),
      0,
      255
    ];
    File(p.join(repo.path, name)).writeAsBytesSync(bytes);
    await git.stage([name]);
    await git.commit('多字节 👩‍💻 e\u0301');
    final head = await git.historyHead();
    expect(
        await git.readFileVersion((commit: head!, path: name, exists: true),
            maxBytes: bytes.length),
        bytes);
  });

  test('unstage：暂存后可退回', () async {
    await git.stage(['notes.txt']);
    expect((await git.status()).where((e) => e.hasStagedChanges).length, 1);
    await git.unstage(['notes.txt']);
    expect((await git.status()).where((e) => e.hasStagedChanges).length, 0);
  });

  test('修改已跟踪文件：unstaged diff', () async {
    File('${repo.path}${Platform.pathSeparator}README.md')
        .writeAsStringSync('# changed\n');
    final entries = await git.status();
    final m = entries.where((e) => e.path == 'README.md').single;
    expect(m.hasUnstagedChanges, isTrue);
    expect(m.hasUnstagedChanges, isTrue);
    final d = await git.diff(path: 'README.md');
    expect(d, contains('# changed'));
  });

  test('mixed path keeps distinct index and working tree bytes', () async {
    final file = File('${repo.path}/README.md');
    await file.writeAsString('index version\n');
    await git.stage(['README.md', 'notes.txt']);
    await file.writeAsString('working version\n');
    final entries = await git.status();
    final mixed = entries.singleWhere((e) => e.path == 'README.md');
    expect((mixed.x, mixed.y), ('M', 'M'));
    expect(await git.diff(path: mixed.path, staged: true),
        contains('+index version'));
    expect(await git.diff(path: mixed.path), contains('+working version'));
    final index = await Process.run('git', ['show', ':README.md'],
        workingDirectory: repo.path, stdoutEncoding: null);
    expect(index.exitCode, 0);
    expect(index.stdout, 'index version\n'.codeUnits);
    expect(await file.readAsBytes(), 'working version\n'.codeUnits);
  });

  test('非仓库：isRepo false', () async {
    final notRepo = await Directory.systemTemp.createTemp('not_repo');
    try {
      expect(await GitCli(root: notRepo.path).isRepo(), isFalse);
    } finally {
      await notRepo.delete(recursive: true);
    }
  });
}

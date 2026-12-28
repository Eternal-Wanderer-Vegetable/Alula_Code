import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/github_auth.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';

void main() {
  // No ambient network in the normal suite. A separate invocation exercises
  // a public source without invoking an account or credentials provider.
  test('both GitHub transports derive the same destination in GIT-16', () {
    for (final protocol in ['https', 'ssh']) {
      final settings = GitHubGitSettings(
          (key) => key == 'github.gitProtocol' ? protocol : null);
      final source =
          GitCloneSource.parse(settings.remote('octocat/Hello-World'));
      expect(
          source.address,
          protocol == 'ssh'
              ? 'git@github.com:octocat/Hello-World.git'
              : 'https://github.com/octocat/Hello-World.git');
      expect(source.name, 'Hello-World');
    }
  });
  if (!const bool.fromEnvironment('ALULA_VERIFY_PUBLIC_CLONE')) return;
  test('public GitHub selection reaches GIT-16 and preserves the origin',
      () async {
    final scratch = Directory.systemTemp.createTempSync('alula-public-picker-');
    addTearDown(() => deleteWatchedFixture(scratch));
    final dir = scratch.resolveSymbolicLinksSync();
    final runner = AlulaGitRunner(AlulaCore.load());
    addTearDown(runner.close);
    final output = GitOutput();
    addTearDown(output.dispose);
    final git = GitCli(root: dir, commands: runner, output: output);
    final source = GitCloneSource.parse(
        GitHubGitSettings((_) => null).remote('octocat/Hello-World'));
    final target = await git.cloneRepository(source, current: () => true);
    expect(target, p.join(dir, 'Hello-World'));
    String read(List<String> args) {
      final r = Process.runSync('git', args, workingDirectory: target);
      expect(r.exitCode, 0);
      return (r.stdout as String).trim();
    }

    expect(read(['config', 'remote.origin.url']), source.address);
    expect(p.equals(read(['rev-parse', '--show-toplevel']), target), isTrue);
    expect(read(['status', '--porcelain']), isEmpty);
    expect(read(['rev-parse', 'HEAD']), read(['rev-parse', 'origin/HEAD']));
    expect(File(p.join(target, 'README')).existsSync(), isTrue);
  }, timeout: const Timeout(Duration(minutes: 3)));
}

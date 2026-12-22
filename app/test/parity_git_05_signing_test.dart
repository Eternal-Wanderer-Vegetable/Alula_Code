import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('real SSH signing honors Git defaults, sign-off and editor input',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula signing ');
    final root = temp.resolveSymbolicLinksSync();
    addTearDown(() => temp.deleteSync(recursive: true));
    String git(List<String> args) {
      final r = Process.runSync('git', args,
          workingDirectory: root, stdoutEncoding: utf8);
      expect(r.exitCode, 0, reason: r.stderr.toString());
      return r.stdout as String;
    }

    String metadata(String name) =>
        p.join(root, '.git', name).replaceAll('\\', '/');
    void config(String name, String value) => git(['config', name, value]);
    void stage(String text) {
      File(p.join(root, 'tracked')).writeAsStringSync('$text\n');
      git(['add', '--', 'tracked']);
    }

    git(['init', '-q', '-b', 'main']);
    config('user.name', 'Fixture');
    config('user.email', 'fixture@example.invalid');
    config('core.autocrlf', 'false');
    config('commit.gpgsign', 'false');
    config('gpg.format', 'ssh');
    final key = metadata('signing-key-canary');
    final bundled = p.normalize(p.join(git(['--exec-path']).trim(), '..', '..',
        '..', 'usr', 'bin', 'ssh-keygen.exe'));
    final program = Platform.isWindows && File(bundled).existsSync()
        ? bundled.replaceAll('\\', '/')
        : 'ssh-keygen';
    final generated = Process.runSync(
        program, ['-t', 'ed25519', '-q', '-f', key, '-C', 'fixture', '-N', ''],
        workingDirectory: root);
    expect(generated.exitCode, 0, reason: generated.stderr.toString());
    final allowed = metadata('allowed');
    File(allowed).writeAsStringSync(
        'fixture@example.invalid ${File('$key.pub').readAsStringSync()}');
    config('gpg.ssh.program', program);
    config('gpg.ssh.allowedSignersFile', allowed);
    config('user.signingkey', key);

    final runner = AlulaGitRunner(AlulaCore.load());
    final output = GitOutput();
    addTearDown(output.dispose);
    addTearDown(runner.close);
    final client = GitCli(root: root, commands: runner, output: output);
    void verify(bool signed, String message) {
      expect(git(['cat-file', 'commit', 'HEAD']).contains('\ngpgsig '), signed);
      if (signed) git(['verify-commit', 'HEAD']);
      expect(git(['log', '-1', '--format=%B']), '$message\n\n');
      expect(output.running, isEmpty);
    }

    stage('plain');
    await client.commit('plain', requireUserConfig: true);
    verify(false, 'plain');
    stage('setting');
    await client.commit('签名 😀',
        signCommit: true, signOff: true, requireUserConfig: true);
    verify(true, '签名 😀\n\nSigned-off-by: Fixture <fixture@example.invalid>');
    stage('config');
    config('commit.gpgsign', 'true');
    await client.commit('config', requireUserConfig: true);
    verify(true, 'config');
    config('commit.gpgsign', 'false');
    stage('editor');
    await client.commitInEditor(
        signCommit: true,
        requireUserConfig: true,
        verbose: true,
        edit: (text) async => 'editor\n$text');
    verify(true, 'editor');

    final head = git(['rev-parse', 'HEAD']);
    stage('preserve');
    for (final missingProgram in [true, false]) {
      config(
          'gpg.ssh.program', missingProgram ? 'absent-tool-canary' : program);
      config('user.signingkey',
          missingProgram ? key : metadata('absent-key-canary'));
      await expectLater(client.commit('draft-canary', signCommit: true),
          throwsA(isA<GitError>()));
      expect(git(['rev-parse', 'HEAD']), head);
      expect(git(['show', ':tracked']), 'preserve\n');
      expect(File(metadata('index.lock')).existsSync(), isFalse);
      expect(output.running, isEmpty);
      expect(output.exportDiagnostics(), isNot(contains('canary')));
    }
  });
}

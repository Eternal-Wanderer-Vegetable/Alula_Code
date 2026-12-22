import 'dart:io';

import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_discard.dart';
import 'package:alula_app/git/git_index_batch.dart';
import 'package:alula_app/git/git_resource.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  late GitCli git;
  late GitStatusSnapshot snapshot;
  File file(String name) => File(p.join(git.root, name));
  void run(List<String> args) {
    final result = Process.runSync('git', args, workingDirectory: git.root);
    expect(result.exitCode, 0, reason: result.stderr.toString());
  }

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('alula-clean-');
    final root = Directory(p.join(temp.path, 'repo'))..createSync();
    git = GitCli(root: root.path);
  });
  tearDown(() => temp.deleteSync(recursive: true));
  Future<void> seed() async {
    run(['init', '-q', '-b', 'main']);
    run(['config', 'core.autocrlf', 'false']);
    file('.gitignore').writeAsStringSync('*.keep\n');
    file('tracked').writeAsStringSync('index');
    run(['add', '.']);
    file('tracked').writeAsStringSync('disk');
    file('a.txt').writeAsStringSync('plain');
    file('folder/b 😀 [x]').createSync(recursive: true);
    file('folder/c.keep').writeAsStringSync('ignored');
    run(['init', '-q', 'nested']);
    file('nested/other').writeAsStringSync('other');
    snapshot = GitStatusSnapshot(git.root, 1, await git.readStatus());
  }

  test('mixed, separate and hidden groups target only visible exact resources',
      () async {
    await seed();
    List<String> paths(String command, GitUntrackedMode mode) =>
        gitIndexTargets(command, snapshot, mode, null)
            .map((t) => t.entry.path)
            .toList();
    expect(paths('git.cleanAll', GitUntrackedMode.mixed),
        unorderedEquals(['a.txt', 'tracked', 'folder/b 😀 [x]']));
    expect(paths('git.cleanAll', GitUntrackedMode.separate), ['tracked']);
    expect(paths('git.cleanAllUntracked', GitUntrackedMode.hidden), isEmpty);
    expect(paths('git.cleanAllUntracked', GitUntrackedMode.separate),
        unorderedEquals(['a.txt', 'folder/b 😀 [x]']));
    final result = await discardGitFiles(
        git: git,
        before: snapshot,
        live: snapshot,
        targets: gitIndexTargets(
            'git.cleanAll', snapshot, GitUntrackedMode.mixed, null),
        current: () => true,
        dirty: (_) => false,
        trash: false,
        confirm: (dialog) async {
          expect((dialog as GitDiscardDialog).files, hasLength(3));
          file('folder/new').writeAsStringSync('added after confirmation');
          return GitDiscardChoice.all;
        });
    expect(result!.failures, isEmpty);
    expect(file('tracked').readAsStringSync(), 'index');
    expect(file('a.txt').existsSync(), isFalse);
    expect(file('folder/b 😀 [x]').existsSync(), isFalse);
    expect(file('folder/c.keep').readAsStringSync(), 'ignored');
    expect(file('nested/other').readAsStringSync(), 'other');
    expect(file('folder/new').existsSync(), isTrue);
  });
  for (final action in ['cancel', 'confirm', 'changed', 'denied']) {
    test(
        'trash failure requests permanent deletion only for residual paths: $action',
        () async {
      await seed();
      final calls = <String>[];
      var dialogs = 0;
      final result = await discardGitFiles(
          git: git,
          before: snapshot,
          live: snapshot,
          // Recycle one sibling before forcing the second item to fail.
          targets: gitIndexTargets('git.cleanAllUntracked', snapshot,
                  GitUntrackedMode.separate, null)
              .reversed
              .toList(),
          current: () => true,
          dirty: (_) => false,
          trash: true,
          confirm: (widget) async {
            final dialog = widget as GitDiscardDialog;
            if (++dialogs == 1) {
              expect(dialog.trash, isTrue);
              return GitDiscardChoice.all;
            }
            expect(dialog.retry, isTrue);
            expect(dialog.trash, isFalse);
            expect(dialog.files.single.entry.path, 'a.txt');
            if (action == 'changed') {
              file('a.txt').writeAsStringSync('external');
            }
            return action == 'cancel' ? null : GitDiscardChoice.all;
          },
          remove: (root, path, trash) async {
            expect(root, git.root);
            calls.add('$trash:$path');
            if (path == 'a.txt' && (trash || action == 'denied')) {
              throw const FileSystemException('busy');
            }
            await file(path).delete();
          });
      expect(dialogs, 2);
      expect(calls.where((s) => s.endsWith('folder/b 😀 [x]')),
          ['true:folder/b 😀 [x]']);
      expect(calls.contains('false:a.txt'),
          action == 'confirm' || action == 'denied');
      expect(result!.failures.length, action == 'confirm' ? 0 : 1);
      if (action == 'confirm') {
        expect(file('a.txt').existsSync(), isFalse);
      } else {
        expect(file('a.txt').readAsStringSync(),
            action == 'changed' ? 'external' : 'plain');
      }
      expect(file('tracked').readAsStringSync(), 'disk');
      expect(file('folder/c.keep').readAsStringSync(), 'ignored');
    });
  }
}

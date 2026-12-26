import 'package:alula_app/git/git_actions.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:alula_app/git/git_output.dart';
import 'package:alula_app/git/git_status_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _head = '0123456789abcdef0123456789abcdef01234567';
const _merge = GitBranchStatus(merging: true, operationHead: _head);
const _rebase = GitBranchStatus(rebasing: true, operationHead: _head);
const _pick = GitBranchStatus(cherryPicking: true, operationHead: _head);

void main() {
  late GitOutput output;
  late Map<String, Object?> settings;
  setUp(() {
    output = GitOutput();
    settings = {};
    addTearDown(output.dispose);
  });

  GitActions actions(
    GitBranchStatus tracking, {
    List<String> changes = const [],
    String root = 'repo',
    String branch = 'main',
  }) =>
      GitActions(
        GitStatusSnapshot(root, 1, (
          branch: branch,
          head: _head,
          tracking: tracking,
          metadata: const <String>[],
          entries: [
            for (final xy in changes)
              GitStatusEntry(x: xy[0], y: xy[1], path: 'path$xy'),
          ],
        )),
        (key) => settings[key],
        output,
      );

  test(
      'merge and rebase can continue without staged changes only after resolution',
      () {
    settings['git.suggestSmartCommit'] = false;
    settings['git.postCommitCommand'] = 'push';
    for (final (tracking, hint) in [(_merge, '继续合并'), (_rebase, '继续变基')]) {
      final branch = tracking.rebasing ? 'HEAD' : 'main';
      final blocked = actions(tracking, changes: ['UU', 'M '], branch: branch);
      expect(blocked.primary, GitAction.commit);
      expect(blocked.title, '继续');
      expect(blocked.hint, contains('冲突'));
      expect(blocked.canStartCommit, isFalse);
      expect(blocked.canAcceptInput, isFalse);
      expect(blocked.canCommit, isFalse);
      for (final changes in [
        <String>[],
        ['M ']
      ]) {
        final ready = actions(tracking, changes: changes, branch: branch);
        expect(ready.title, '继续');
        expect(ready.hint, hint);
        expect(ready.canAcceptInput, isTrue);
        expect(ready.canCommit, isTrue);
        expect(ready.menu, isFalse);
        expect(ready.postCommit, isNull);
        expect(ready.canAmend, isFalse);
      }
    }
    expect(actions(_merge).branchLabel, 'main!');
    expect(actions(_rebase, branch: 'HEAD').branchLabel, '01234567!（正在变基）');
    settings['git.showActionButton'] = {'commit': false};
    expect(actions(_merge).primary, isNull);
    expect(actions(_merge).canAcceptInput, isTrue);
    settings['git.showCommitInput'] = false;
    expect(actions(_rebase).canAcceptInput, isFalse);
  });

  test(
      'a cherry-pick uses ordinary commit readiness and never offers history changes',
      () {
    expect(actions(_pick).continuing, isFalse);
    expect(actions(_pick).canAcceptInput, isFalse);
    expect(actions(_pick).primary, GitAction.publish);
    expect(actions(_pick, changes: ['AA', 'M ']).canCommit, isFalse);
    final ready = actions(_pick, changes: ['M ']);
    expect(ready.primary, GitAction.commit);
    expect(ready.title, '提交');
    expect(ready.branchLabel, 'main+');
    expect(ready.canCommit, isTrue);
    expect(ready.menu, isFalse);
    expect(ready.canAmend, isFalse);

    final ended = actions(const GitBranchStatus(), changes: ['M ']);
    expect(ended.canAmend, isTrue);
    expect(ended.menu, isTrue);
  });

  test('rebase progress follows the replay and incomplete state blocks commit',
      () {
    final active = actions(
        const GitBranchStatus(
            rebasing: true, operationHead: _head, rebaseProgress: '2/3'),
        branch: 'HEAD');
    expect(active.branchLabel, '01234567!（正在变基 2/3）');
    expect(active.canCommit, isTrue);
    final stopped = actions(const GitBranchStatus(rebasePending: true),
        changes: ['M '], branch: 'HEAD');
    expect(stopped.hint, contains('变基状态不完整'));
    expect(stopped.canCommit, isFalse);
    expect(stopped.canAcceptInput, isFalse);
    expect(stopped.canAmend, isFalse);
    expect(stopped.canCommitAll, isFalse);
  });

  test('an operation marker with no validated object never authorizes a write',
      () {
    for (final tracking in const [
      GitBranchStatus(merging: true),
      GitBranchStatus(rebasing: true),
      GitBranchStatus(cherryPicking: true),
      GitBranchStatus(merging: true, operationHead: ''),
    ]) {
      final pending = actions(tracking, changes: ['M ']);
      expect(pending.canStartCommit, isFalse);
      expect(pending.canCommit, isFalse);
      expect(pending.canCommitAll, isFalse);
      expect(pending.canAmend, isFalse);
      expect(pending.hint, contains('暂不可用'));
    }
  });

  test('running writes disable only their own repository until they finish',
      () {
    for (final command in ['merge', 'rebase', 'cherry-pick']) {
      final op = output.begin('repo', [command, '--abort'])!;
      final running = actions(_merge);
      expect(running.busy, isTrue);
      expect(running.hint, startsWith('正在'));
      expect(running.canCommit, isFalse);
      expect(actions(_merge, root: 'other').canCommit, isTrue);
      op.complete(1);
      expect(actions(_merge).canCommit, isTrue);
    }
  });

  testWidgets(
      'the main button keeps its commit route and hides amend and undo during operations',
      (tester) async {
    var commits = 0;
    Future<void> show(GitBranchStatus tracking) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: GitActionButton(
            actions: actions(tracking, changes: ['M ']),
            commit: ({bool signOff = false}) {
              commits++;
            },
            commitStaged: ({bool signOff = false}) =>
                fail('unexpected staged commit'),
            commitAll: ({bool signOff = false}) =>
                fail('unexpected commit all'),
            noVerify: (_) => fail('unexpected no-verify'),
            amend: (_) => fail('unexpected amend'),
            undoCommit: () => fail('unexpected undo'),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final button = find.byKey(const ValueKey('commit-button'));
    final menu = find.byKey(const ValueKey('git-commit-menu'));
    for (final tracking in [_merge, _rebase, _pick]) {
      await show(tracking);
      expect(menu, findsNothing);
      expect(find.text(tracking.cherryPicking ? '提交' : '继续'), findsOneWidget);
      await tester.tap(button);
    }
    expect(commits, 3);
    await show(const GitBranchStatus(rebasing: true));
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await show(const GitBranchStatus());
    expect(menu, findsOneWidget);
  });
}

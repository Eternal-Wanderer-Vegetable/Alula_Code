part of 'parity_ter_04_panel_test.dart';

void registerChangeTests() {
  TerminalMutation set(String value) => (
        variable: 'ALULA_CHANGE_TEST',
        kind: TerminalMutationKind.replace,
        value: value
      );
  Future<void> wait(
      WidgetTester tester, bool Function() done, String reason) async {
    for (var i = 0; i < 380 && !done(); i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    expect(done(), isTrue, reason: reason);
    await tester.pumpAndSettle();
  }

  Future<void> see(_Host host, PanelTerminal item, String text) => wait(
      host.tester,
      () => item.controller.screen.visibleText.contains(text),
      text);
  Future<void> close(_Host host) async {
    final model = host.model;
    var done = false;
    final pending = host.commands
        .execute(killAllTerminalsCommand)
        .whenComplete(() => done = true);
    await wait(host.tester, () => done, 'drain sessions');
    expect(await pending, CommandExecutionStatus.executed);
    expect(model.items, isEmpty);
  }

  test('parity-ter-08-changes scope, order, redaction and bounds', () {
    var notifications = 0;
    final sources = TerminalContributions(() => notifications++);
    const key = 'ALULA_CHANGE_TEST';
    const append =
        (variable: key, kind: TerminalMutationKind.append, value: '-secret');
    const prepend =
        (variable: key, kind: TerminalMutationKind.prepend, value: 'local-');
    const remove =
        (variable: 'UNRELATED', kind: TerminalMutationKind.remove, value: '');
    final env = <String, String>{};
    TerminalEnvironmentSnapshot resolve(String root) {
      env
        ..clear()
        ..addAll({key: 'base', 'UNRELATED': 'x'});
      return sources.apply(
          environment: env,
          configured: [],
          profile: [],
          root: root,
          resourceUri: null,
          windows: true,
          command: ['shell']);
    }

    sources.replace('fixture', [append]);
    sources.replace('fixture', [prepend], root: 'project');
    final before = resolve('project');
    expect(env[key], 'local-base-secret');
    expect(before.count, 2);
    expect(before.summary, isNot(contains('secret')));
    final other = resolve('other');
    expect(other.count, 1);
    expect(env[key], 'base-secret');
    sources.replace('fixture', [remove, append]);
    expect(before.changes(resolve('project')), '新增 1 项，修改 0 项，撤销 0 项');
    expect(env.containsKey('UNRELATED'), isFalse);
    sources.replace('fixture', [append]);
    expect(() => sources.replace('bad', [set('x' * (96 * 1024))]),
        throwsArgumentError);
    expect(() => sources.replace('bad', List.filled(257, append)),
        throwsArgumentError);
    expect(before.changes(resolve('project')), isNull);
    sources.retainRoots(['other']);
    expect(sources.sourceCount, 1);
    expect(before.changes(resolve('project')), '新增 0 项，修改 0 项，撤销 1 项');
    expect(other.changes(resolve('other')), isNull);
    sources.close();
    expect(() => resolve('project'), throwsStateError);
    expect(notifications, 4);
  });

  testWidgets(
      'parity-ter-08-changes update idle, preserve written data, revert and revoke',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    await host.invoke(newTerminalCommand);
    final model = host.model;
    final written = model.active!;
    await see(host, written, 'ENV=;');
    written.controller.send('keep\r');
    await see(host, written, 'ONE=keep');
    await host.invoke(newTerminalCommand);
    final idle = model.active!;
    await see(host, idle, 'ENV=;');
    await host.invoke(switchTerminalCommand, arguments: written.id);
    for (final value in ['first', 'second', 'final']) {
      model.contributions.replace('fixture', [set(value)]);
    }
    await wait(tester, () => model.items.last != idle, 'idle replacement');
    final updated = model.items.last;
    expect(updated.id, idle.id);
    expect(updated.pid, isNot(idle.pid));
    expect(model.active, same(written));
    expect(written.environmentChanges, contains('新增 1'));
    expect(written.details, isNot(contains('ALULA_CHANGE_TEST')));
    await see(host, updated, 'ENV=final;');
    written.controller.send('env\r');
    await see(host, written, 'STILL=;');
    expect(await tester.runAsync(() => alive(idle.pid)), isFalse);
    await host.invoke(newTerminalCommand);
    final fresh = model.active!;
    await see(host, fresh, 'ENV=final;');
    expect(fresh.environmentChanges, isNull);
    fresh.controller.send('keep\r');
    await see(host, fresh, 'ONE=keep');
    model.contributions.replace('fixture', []);
    await wait(
        tester,
        () =>
            written.environmentChanges == null &&
            fresh.environmentChanges != null,
        'revoked');
    expect(fresh.environmentChanges, contains('撤销 1'));
    expect(model.active, same(fresh));
    await wait(tester, () => model.items[1] != updated, 'revert idle');
    await see(host, model.items[1], 'ENV=;');
    await close(host);
  });

  testWidgets('parity-ter-08-changes reject relaunch while a job runs',
      (tester) async {
    final host = _Host(tester);
    await host.mount();
    await host.invoke(newTerminalCommand);
    final model = host.model;
    final shell = model.active!;
    await see(host, shell, 'START-ONE');
    shell.controller.send('child\r');
    await tester.runAsync(() async {
      final clock = Stopwatch()..start();
      while (!await shell.controller.hasChildProcesses()) {
        if (clock.elapsed > const Duration(seconds: 10)) fail('child');
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    model.contributions.replace('fixture', [set('secret-value')]);
    await wait(tester, () => shell.environmentChanges != null, 'stale');
    final pending = host.commands.execute(relaunchTerminalCommand);
    await tester.pumpAndSettle();
    expect(find.textContaining('secret-value'), findsNothing);
    expect(find.textContaining('新增 1'), findsWidgets);
    await tester.tap(find.text('保留当前会话'));
    await tester.pumpAndSettle();
    await pending;
    expect(model.active, same(shell));
    expect(await tester.runAsync(() => shell.controller.hasChildProcesses()),
        isTrue);
    expect(shell.details, isNot(contains('secret-value')));
    expect(model.focus.hasFocus, isTrue);
    await close(host);
  });

  testWidgets('parity-ter-08-changes manual apply after settings change',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {
      'terminal.integrated.environmentChangesRelaunch': false,
      'terminal.integrated.env.windows': {'ALULA_CHANGE_TEST': 'original'}
    });
    await host.invoke(newTerminalCommand);
    final model = host.model;
    final old = model.active!;
    await see(host, old, 'ENV=original;');
    final file = File(p.join(host.dir.path, 'settings.json'));
    final settings = jsonDecode(file.readAsStringSync()) as Map;
    settings['terminal.integrated.env.windows'] = {
      'ALULA_CHANGE_TEST': 'latest'
    };
    file.writeAsStringSync(jsonEncode(settings));
    await host.invoke('workbench.files.action.refreshFilesExplorer');
    await wait(
        tester, () => old.environmentChanges != null, 'settings notification');
    expect(model.active, same(old));
    expect(old.environmentChanges, contains('修改 1'));
    await tester.tap(find.byKey(const ValueKey('terminal-environment')));
    await tester.pumpAndSettle();
    expect(find.textContaining('latest'), findsNothing);
    await tester
        .tap(find.byKey(const ValueKey('terminal-environment-relaunch')));
    await wait(tester, () => model.active != null && model.active != old,
        'manual replacement');
    expect(model.active!.id, old.id);
    expect(model.active!.environmentChanges, isNull);
    await see(host, model.active!, 'ENV=latest;');
    await close(host);
  });

  testWidgets('parity-ter-08-changes root teardown cancels pending updates',
      (tester) async {
    final host = _Host(tester);
    await host.mount(
        project: true, settings: {'security.workspace.trust.enabled': false});
    await host.invoke(newTerminalCommand);
    final model = host.model;
    final item = model.active!;
    final root = p.join(host.dir.path, 'project');
    await see(host, item, 'DIR=project');
    final contributions = model.contributions;
    contributions.replace('fixture', [set('transient')], root: root);
    await host.invoke('removeRootFolder', arguments: root);
    await wait(tester, () => item.controller.closed && model.items.isEmpty,
        'removed root');
    await tester.pump(const Duration(seconds: 1));
    expect(item.snapshot, isNull);
    expect(contributions.sourceCount, 0);
    expect(contributions.closed, isTrue);
    expect(
        () => contributions.replace('old', [set('ignored')]), throwsStateError);
    expect(model.items, isEmpty);
    await tester.runAsync(
        () => item.controller.done.timeout(const Duration(seconds: 10)));
    expect(await tester.runAsync(() => alive(item.pid)), isFalse);
  });
}

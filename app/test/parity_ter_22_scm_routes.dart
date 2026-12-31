part of 'parity_ter_04_panel_test.dart';

void registerScmRouteTests() {
  if (!Platform.isWindows) return;

  testWidgets(
      'parity-ter-22-routes SCM menus use one repository, reload settings and reject closed roots',
      (tester) async {
    const setting = 'terminal.sourceControlRepositoriesKind';
    const external = 'scm.openInTerminal';
    const integrated = 'scm.openInIntegratedTerminal';
    final fixture = _ExplorerFixture(tester);
    final host = fixture.host;
    final dir = host.dir.resolveSymbolicLinksSync();
    final left = p.join(dir, 'left root', 'same');
    final right = p.join(dir, 'right root', 'same');
    final roots = [left, right];
    final workspace = File(p.join(dir, 'pair.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          for (final path in roots) {'path': path}
        ]
      }));
    await tester.runAsync(() async {
      for (final root in roots) {
        Directory(root).createSync(recursive: true);
        final result = await Process.run(
            'git', ['init', '-q', '-b', root == left ? 'left' : 'right'],
            workingDirectory: root);
        expect(result.exitCode, 0, reason: result.stderr.toString());
        File(p.join(root, 'file.txt')).writeAsStringSync('test');
      }
      final trust = WorkspaceTrustStore(applicationDataDirectory: dir);
      await trust.setTrustForPaths([...roots, workspace.path], trusted: true);
    });
    final calls = <String>[];
    await host.mount(
        autoFolder: workspace.path,
        external: (launch) async => calls.add(launch.cwd),
        settings: {
          'security.workspace.trust.enabled': false,
          'scm.repositories.selectionMode': 'multiple',
          'terminal.explorerKind': 'external',
          setting: 'both',
        });
    final commands = host.commands;
    Finder row(String path) => find.byKey(ValueKey(('git-repository', path)));
    Finder action(String id) => find.byKey(ValueKey(id));
    Future<void> wait(bool Function() ready, String reason) async {
      for (var i = 0; i < 400 && !ready(); i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
      }
      expect(ready(), isTrue, reason: reason);
      await tester.pumpAndSettle();
    }

    Future<void> menu(String path, List<String> expected) async {
      await tester.tap(row(path),
          kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      for (final id in [external, integrated]) {
        expect(
            action(id), expected.contains(id) ? findsOneWidget : findsNothing,
            reason: id);
      }
      if (expected.length == 2) {
        expect(tester.getTopLeft(action(expected.first)).dy,
            lessThan(tester.getTopLeft(action(expected.last)).dy));
      }
    }

    Future<void> choose(String id) async {
      await tester.ensureVisible(action(id));
      await tester.pumpAndSettle();
      await tester.tap(action(id));
      await tester.pumpAndSettle();
    }

    Future<void> configure(String? value) async {
      final file = File(p.join(dir, 'settings.json'));
      final settings = jsonDecode(file.readAsStringSync()) as Map;
      if (value == null) {
        settings.remove(setting);
      } else {
        settings[setting] = value;
      }
      file.writeAsStringSync(jsonEncode(settings));
      await fixture.run('workbench.files.action.refreshFilesExplorer');
      await fixture.run('workbench.scm.repositories.focus');
      await wait(() => row(right).evaluate().isNotEmpty, 'SCM settings reload');
    }

    await fixture.run('workbench.scm.repositories.focus');
    await wait(
        () =>
            commands.context['gitOpenRepositoryCount'] == 2 &&
            row(left).evaluate().isNotEmpty &&
            row(right).evaluate().isNotEmpty,
        'discover both repositories');
    expect(commands.context['scmVisibleRepositoryCount'], 2);
    await menu(right, [external, integrated]);
    await choose(external);
    await wait(() => calls.isNotEmpty, 'external repository launch');
    expect(calls, [right]);
    expect(commands.context['terminalCount'], 0);

    await configure('external');
    await menu(left, [external]);
    await choose(external);
    await wait(() => calls.length >= 2, 'external only');
    expect(calls, [right, left]);

    // Removing the SCM setting restores integrated even while Explorer uses external.
    await configure(null);
    await menu(left, [integrated]);
    await choose(integrated);
    await wait(
        () =>
            commands.context['terminalCount'] == 1 &&
            commands.context['terminalStarting'] == false,
        'integrated repository launch');
    final model = host.model;
    expect(model.active, same(model.items.single));
    await fixture.cwd(model.active!, left);
    expect(model.focus.hasFocus, isTrue);
    await commands.executePositional(integrated, [right, left]);
    expect(model.items, hasLength(1), reason: 'SCM list is not focused');
    await fixture.run(killAllTerminalsCommand);

    var closed = false;
    final closing = commands
        .execute('git.close', arguments: right)
        .whenComplete(() => closed = true);
    await wait(() => closed && commands.context['gitOpenRepositoryCount'] == 1,
        'close right repository');
    expect(await closing, CommandExecutionStatus.executed);
    expect(row(right), findsNothing);
    await host.invoke(external, arguments: right);
    await host.invoke(integrated, arguments: Uri.file(right));
    expect(calls, [right, left]);
    await tester.runAsync(() => commands.executePositional(external, [
          {'rootUri': Uri.file(left)},
          {'rootUri': Uri.file(right)}
        ]));
    await tester.pumpAndSettle();
    expect(calls, [right, left, left]);
    expect(commands.context['terminalCount'], 0);
  });
}

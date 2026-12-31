part of 'parity_ter_04_panel_test.dart';

void registerRouteTests() {
  const integrated = 'openInIntegratedTerminal';
  const external = 'openInTerminal';
  const setting = 'terminal.explorerKind';
  Finder key(String id) => find.byKey(ValueKey(id));

  Future<void> menu(
      _ExplorerFixture f, String path, List<String> expected) async {
    final tester = f.tester;
    await tester.tap(f.row(path),
        kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('路径操作…').last);
    await tester.pumpAndSettle();
    for (final id in [integrated, external]) {
      expect(key(id), expected.contains(id) ? findsOneWidget : findsNothing,
          reason: id);
    }
    if (expected.length == 2) {
      expect(tester.getTopLeft(key(integrated)).dy,
          lessThan(tester.getTopLeft(key(external)).dy));
    }
  }

  Future<void> choose(
      WidgetTester tester, String id, bool Function() ready) async {
    await tester.tap(key(id));
    for (var i = 0; i < 300 && !ready(); i++) {
      await tester.pump(const Duration(milliseconds: 30));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(ready(), isTrue, reason: id);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'parity-ter-22-routes Explorer external deduplicates A A B without losing B',
      (tester) async {
    final f = _ExplorerFixture(tester);
    final calls = <ExternalTerminalLaunch>[];
    await f.mount(settings: {
      setting: 'both',
      'terminal.sourceControlRepositoriesKind': 'integrated'
    }, external: (plan) async => calls.add(plan));
    await f.select([f.other, f.first, f.second]);
    await menu(f, f.first, [integrated, external]);
    await choose(tester, external, () => calls.length >= 2);
    expect(calls.map((e) => e.cwd), [f.left, f.right]);
    expect(f.host.commands.context['terminalCount'], 0);
    expect(f.host.commands.context['terminalViewShowing'], false);
    for (final id in [
      integrated,
      external,
      'scm.openInIntegratedTerminal',
      'scm.openInTerminal'
    ]) {
      expect(f.host.commands.byId(id)!.showInPalette, isFalse);
    }
    await tester.runAsync(() async {
      for (final plan in calls) {
        expect(p.basename(plan.executable), 'cmd.exe');
        final request = ExternalTerminalLaunch(
            plan.executable,
            const ['/d', '/u', '/c', 'cd>result.log'],
            plan.cwd,
            plan.environment);
        await request.start(hidden: true);
        final output = File(p.join(plan.cwd, 'result.log'));
        await until(() {
          try {
            final bytes = output.readAsBytesSync();
            return bytes.length >= 2 &&
                bytes.length.isEven &&
                bytes.buffer.asUint16List().last == 10;
          } on FileSystemException {
            return false;
          }
        }, () => 'no cwd printed');
        expect(
            String.fromCharCodes(output.readAsBytesSync().buffer.asUint16List())
                .trimRight(),
            plan.cwd);
      }
    });
  });

  testWidgets(
      'parity-ter-22-routes Explorer folder, Windows Terminal label, reset and stale targets',
      (tester) async {
    final f = _ExplorerFixture(tester);
    final calls = <String>[];
    await f.mount(settings: {
      setting: 'external',
      'terminal.external.windowsExec': r'C:\fixture\wt.exe'
    }, external: (plan) async => calls.add(plan.cwd));
    await menu(f, f.folder, [external]);
    expect(find.text('在 Windows 终端中打开'), findsOneWidget);
    await choose(tester, external, () => calls.isNotEmpty);
    expect(calls, [f.folder]);
    await menu(f, f.folder, [external]);
    Directory(f.folder).deleteSync();
    await choose(tester, external,
        () => find.textContaining('所选文件或目录已变化').evaluate().isNotEmpty);
    expect(calls, [f.folder]);
    final file = File(p.join(f.host.dir.path, 'settings.json'));
    final values = jsonDecode(file.readAsStringSync()) as Map;
    values.remove(setting);
    values.remove('terminal.external.windowsExec');
    file.writeAsStringSync(jsonEncode(values));
    await f.run('workbench.files.action.refreshFilesExplorer');
    await menu(f, f.second, [integrated]);
    await choose(tester, integrated,
        () => f.host.commands.context['terminalCount'] == 1);
    await f.cwd(f.host.model.active!, f.right);
    expect(f.host.model.focus.hasFocus, isTrue);
    await f.run(killAllTerminalsCommand);
    expect(calls, [f.folder]);
  });

  testWidgets(
      'parity-ter-22-routes direct resource command and host failure never switch hosts',
      (tester) async {
    final f = _ExplorerFixture(tester);
    final calls = <String>[];
    await f.mount(external: (plan) async {
      calls.add(plan.cwd);
      throw const ProcessException('secret-executable', []);
    });
    await f.host.invoke(external, arguments: Uri.file(f.first));
    expect(calls, [f.left]);
    expect(find.textContaining('外部终端启动失败'), findsWidgets);
    expect(find.textContaining('secret-executable'), findsNothing);
    await f.host.invoke(external, arguments: Uri.parse('untitled:missing'));
    await f.host.invoke(external, arguments: 'not-absolute');
    await f.host.invoke(external, arguments: '${f.left}\x00');
    await f.host.invoke(external, arguments: 'file:///malformed%00');
    expect(calls, [f.left]);
    expect(f.host.commands.context['terminalCount'], 0);
  });
}

part of 'parity_ter_04_panel_test.dart';

class _ExplorerFixture {
  _ExplorerFixture(this.tester) : host = _Host(tester);
  final WidgetTester tester;
  final _Host host;
  late final String left, right, first, second, other, folder;
  bool multi = false;
  Finder row(String path) => multi
      ? find.byKey(ValueKey((p.isWithin(left, path) ? left : right, path)))
      : find.byKey(ValueKey('explorer-node:$path'));
  Future<void> mount(
      {bool restricted = false,
      bool allow = false,
      Future<void> Function(ExternalTerminalLaunch)? external,
      Map<String, Object?> settings = const {}}) async {
    final spec = jsonDecode(
        File('../tools/vscode-parity/fixtures/fs-08/path-actions.json')
            .readAsStringSync()) as Map;
    String local(String path) => p.joinAll([host.dir.path, ...path.split('/')]);
    final roots = (spec['workspaceFolders'] as List).cast<String>().map(local);
    left = roots.first;
    right = roots.last;
    final files = (spec['files'] as List).cast<String>().map(local);
    first = files.first;
    second = files.last;
    other = p.join(left, 'another.txt');
    for (final path in [first, second, other]) {
      File(path).createSync(recursive: true);
    }
    folder = p.join(left, r'目录 🐙 ${workspaceFolder}');
    Directory(folder).createSync();
    if (restricted) {
      final file = File(p.join(left, '.vscode', 'settings.json'))
        ..createSync(recursive: true);
      file.writeAsStringSync(
          jsonEncode({'terminal.integrated.allowInUntrustedWorkspace': true}));
    }
    if (!restricted) {
      final trust =
          WorkspaceTrustStore(applicationDataDirectory: host.dir.path);
      await tester
          .runAsync(() => trust.setTrustForPaths([left, right], trusted: true));
    }
    await host.mount(autoFolder: left, external: external, settings: {
      ...settings,
      if (allow) 'terminal.integrated.allowInUntrustedWorkspace': true,
      'terminal.integrated.cwd': p.join(host.dir.path, 'wrong'),
    });
    if (!restricted) {
      final add = host.commands.execute('workbench.action.addRootFolder');
      await tester.pumpAndSettle();
      await tester.enterText(
          find.descendant(
              of: find.byType(AlertDialog), matching: find.byType(TextField)),
          right);
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await tester.pumpAndSettle();
      await add;
      multi = true;
    }
    await host.invoke('workbench.view.explorer');
  }

  Future<void> select(List<String> paths) async {
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    for (final path in paths) {
      await tester.tap(row(path), kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  }

  Future<void> open(String path,
      {int? count, String? warning, VoidCallback? before}) async {
    await tester.tap(row(path),
        kind: PointerDeviceKind.mouse, buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('路径操作…').last);
    await tester.pumpAndSettle();
    before?.call();
    await tester.runAsync(() => tester.tap(find.text('在集成终端中打开').last));
    for (var i = 0; i < 400; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      if (warning == null
          ? host.commands.context['terminalCount'] == count &&
              host.commands.context['terminalStarting'] == false
          : find.textContaining(warning).evaluate().isNotEmpty) {
        await tester.pumpAndSettle();
        return;
      }
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    fail(
        'Expected $count or $warning, got ${host.commands.context["terminalCount"]} ${tester.widgetList<Text>(find.byType(Text)).map((w) => w.data).whereType<String>().where((s) => s.contains("终端"))}');
  }

  // Explorer menus complete in the widget zone. Advance that clock while
  // waiting for bridge reads and process shutdown on the real event loop.
  Future<void> run(String command) async {
    CommandExecutionStatus? status;
    final done = host.commands.execute(command).then((value) => status = value);
    for (var i = 0; i < 400 && status == null; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
    }
    expect(status, CommandExecutionStatus.executed, reason: command);
    await done;
    await tester.pumpAndSettle();
  }

  Future<void> cwd(PanelTerminal item, String path) async {
    Future<void> see(String value) async {
      for (var i = 0; i < 300; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        if (item.controller.screen.visibleText
            .replaceAll('\n', '')
            .contains(value)) {
          return;
        }
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)));
      }
      fail(
          'Expected $path / $value got ${item.controller.screen.visibleText} ${item.controller.error}');
    }

    await see('START-ONE');
    item.controller.send('pwd\r');
    await see('CWD64=${base64Encode(utf8.encode(path))}');
  }
}

void registerExplorerTests() {
  testWidgets(
      'parity-ter-08-explorer two roots preserve selection order and clicked instance',
      (tester) async {
    final f = _ExplorerFixture(tester);
    await f.mount();
    await f.select([f.first, f.second]);
    await f.open(f.first, count: 2);
    final model = f.host.model;
    expect(model.active, same(model.items.first));
    await f.cwd(model.items.first, f.left);
    await f.cwd(model.items.last, f.right);
    await f.host.invoke(switchTerminalCommand, arguments: model.items.last.id);
    await f.run(relaunchTerminalCommand);
    await f.cwd(model.active!, f.right);
    expect(model.items, hasLength(2));
    await f.run(killAllTerminalsCommand);
  });
  testWidgets('parity-ter-08-explorer first duplicate ends the ordered batch',
      (tester) async {
    final f = _ExplorerFixture(tester);
    await f.mount();
    await f.select([f.other, f.first, f.second]);
    await f.open(f.first, count: 1);
    await f.cwd(f.host.model.active!, f.left);
    expect(f.host.model.items, hasLength(1));
    await f.run(killAllTerminalsCommand);
  });
  testWidgets('parity-ter-08-explorer literal directory and removed target',
      (tester) async {
    final f = _ExplorerFixture(tester);
    await f.mount();
    await f.open(f.folder, count: 1);
    final shell = f.host.model.active!;
    await f.cwd(shell, f.folder);
    await f.run(closeTerminalCommand);
    expect(shell.controller.closed, isTrue);
    await f.open(f.folder,
        warning: '所选文件或目录已变化', before: () => Directory(f.folder).deleteSync());
    expect(f.host.commands.context['terminalCount'], 0);
  });
  testWidgets(
      'parity-ter-08-explorer restricted folder cannot grant itself permission',
      (tester) async {
    final f = _ExplorerFixture(tester);
    await f.mount(restricted: true);
    await f.open(f.first, warning: '受限模式下无法');
    expect(f.host.commands.context['terminalCount'], 0);
  });
  testWidgets(
      'parity-ter-08-explorer explicit user setting allows restricted cwd',
      (tester) async {
    final f = _ExplorerFixture(tester);
    await f.mount(restricted: true, allow: true);
    await f.open(f.first, count: 1);
    await f.cwd(f.host.model.active!, f.left);
    await f.run(killAllTerminalsCommand);
  });
}

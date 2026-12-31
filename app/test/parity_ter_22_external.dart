part of 'parity_ter_04_panel_test.dart';

void registerExternalTests() {
  const id = openNativeConsoleCommand;

  test(
      'parity-ter-22-external application scope, arguments and host environment',
      () {
    ExternalTerminalLaunch plan(String os,
        {String? program, bool debian = false}) {
      final name = 'terminal.external.${os == 'macos' ? 'osx' : os}Exec';
      return ExternalTerminalLaunch.resolve(
          platform: os,
          directory: null,
          debian: debian,
          settings: ConfigurationLayers(
              user: {if (program != null) name: program},
              workspace: {name: 'project.exe'},
              folder: {name: 'folder.exe'}),
          host: const {
            'USERPROFILE': r'd:\A B & 🐙',
            'HOME': '/A B & 🐙',
            'VSCODE_IPC_HOOK_CLI': 'private',
            'ELECTRON_RUN_AS_NODE': '1',
            'VSCODE_PORTABLE': 'keep',
            'SNAP': 'remove',
            'SENTINEL': 'hello'
          });
    }

    final wt = plan('windows', program: r'C:\with space\wt.exe');
    expect(wt.cwd, r'D:\A B & 🐙');
    expect(wt.arguments, ['-d', '.']);
    expect(
        wt.environment.keys,
        unorderedEquals(
            ['USERPROFILE', 'HOME', 'VSCODE_PORTABLE', 'SENTINEL']));
    expect(plan('windows', program: 'cmder').arguments, [wt.cwd]);
    expect(plan('windows').executable, r'C:\Windows\System32\cmd.exe');
    expect(plan('linux', debian: true).executable, 'x-terminal-emulator');
    expect(plan('linux', program: '/opt/ghostty').arguments,
        ['--working-directory=/A B & 🐙']);
    expect(plan('macos').arguments, ['-a', 'Terminal.app', '/A B & 🐙']);
    final custom = plan('macos', program: '/Applications/Example Terminal.app');
    expect(custom.executable, '/usr/bin/open');
    expect(custom.arguments,
        ['-a', '/Applications/Example Terminal.app', '/A B & 🐙']);
    for (final bad in [
      'cmd.exe /c dir',
      'program.cmd',
      'folder/tool.exe',
      'foo\x00.exe'
    ]) {
      expect(() => plan('windows', program: bad),
          throwsA(ExternalTerminalFailure.invalid));
    }
    for (final os in [
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows
    ]) {
      expect(KeybindingSet.defaultsFor(os)[id],
          os == TargetPlatform.macOS ? 'cmd+shift+c' : 'ctrl+shift+c');
    }
  });

  if (!Platform.isWindows) return;

  // Only the test harness supplies these fixed, self-terminating arguments.
  // No file name, environment value or user setting enters the script text.
  Future<void> probe(ExternalTerminalLaunch plan, {bool custom = false}) async {
    expect(plan.arguments, isEmpty);
    const script =
        r'''[IO.File]::WriteAllLines('report.txt', @([Environment]::CurrentDirectory,$env:ALULA_EXTERNAL_SENTINEL),[Text.Encoding]::Unicode)''';
    final args = custom
        ? ['-NoProfile', '-NonInteractive', '-Command', script]
        : ['/d', '/u', '/c', '(cd&set ALULA_EXTERNAL_SENTINEL)>report.txt'];
    final dir = Directory(plan.cwd);
    final file = File(p.join(dir.path, 'report.txt'));
    final request = ExternalTerminalLaunch(plan.executable, args, plan.cwd,
        {...plan.environment, 'ALULA_EXTERNAL_SENTINEL': '外部 🐙'});
    await request.start(hidden: true, isCurrent: () => true);
    await until(() {
      try {
        final data = file.readAsBytesSync();
        return data.length.isEven &&
            data.buffer.asUint16List().where((u) => u == 10).length == 2;
      } on FileSystemException {
        return false;
      }
    }, () => 'external probe did not print both lines');
    final units = (await file.readAsBytes()).buffer.asUint16List();
    final lines = const LineSplitter()
        .convert(String.fromCharCodes(units).replaceFirst('\uFEFF', ''));
    expect(
        lines, [dir.path, custom ? '外部 🐙' : 'ALULA_EXTERNAL_SENTINEL=外部 🐙']);
  }

  testWidgets(
      'parity-ter-22-external empty home, shortcut context and real default',
      (tester) async {
    final host = _Host(tester);
    final calls = <ExternalTerminalLaunch>[];
    await host.mount(external: (launch) async => calls.add(launch));
    final keys = KeybindingSet.load();
    final context = host.commands.context;
    String? match() => keys
        .bindingForChord(parseChord('ctrl+shift+c')!,
            matchesWhen: context.matches)
        ?.commandId;
    expect(match(), id);
    context.setValues({'isSessionsWindow': true});
    expect(match(), isNot(id));
    context.setValues({'isSessionsWindow': false, 'terminalFocus': true});
    expect(match(), isNot(id));
    context.setValues({'terminalFocus': false});
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    final plan = calls.single;
    expect(plan.cwd, p.join(host.dir.path, 'home'));
    expect(p.basename(plan.executable), 'cmd.exe');
    expect(context['terminalCount'], 0);
    expect(context['terminalViewShowing'], false);
    await tester.runAsync(() => probe(plan));
  });

  testWidgets(
      'parity-ter-22-external custom program, literal project path, no integrated overlay',
      (tester) async {
    final host = _Host(tester);
    final root =
        Directory(p.join(host.dir.path, r'目录 🐙 & mkdir INJECTED & %PATH%'))
          ..createSync();
    final settings = File(p.join(root.path, '.vscode', 'settings.json'))
      ..createSync(recursive: true);
    settings.writeAsStringSync(
        jsonEncode({'terminal.external.windowsExec': 'wrong.exe'}));
    final calls = <ExternalTerminalLaunch>[];
    await host.mount(
        autoFolder: root.path,
        external: (launch) async => calls.add(launch),
        settings: {
          'terminal.external.windowsExec': _ps,
          'terminal.integrated.env.windows': {
            'ALULA_INTEGRATED_FIXTURE': 'integrated'
          },
          'terminal.integrated.cwd': p.join(host.dir.path, 'wrong')
        });
    await host.invoke(id);
    final plan = calls.single;
    expect(plan.executable, _ps);
    expect(plan.cwd, root.path);
    expect(plan.environment.containsKey('ALULA_INTEGRATED_FIXTURE'), isFalse);
    await tester.runAsync(() => probe(plan, custom: true));
    expect(Directory(p.join(root.path, 'INJECTED')).existsSync(), isFalse);
    expect(host.commands.context['terminalCount'], 0);
  });

  testWidgets('parity-ter-22-external active file without a workspace',
      (tester) async {
    final host = _Host(tester);
    final calls = <ExternalTerminalLaunch>[];
    final file = File(p.join(host.dir.path, 'single 🐙', 'document.txt'))
      ..createSync(recursive: true);
    await host.mount(
        startupFile: file.path, external: (launch) async => calls.add(launch));
    for (var i = 0;
        i < 200 && find.text('document.txt').evaluate().isEmpty;
        i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(find.text('document.txt'), findsWidgets);
    expect(host.commands.byId(id)!.showInPalette, isTrue);
    await host.invoke(id);
    expect(calls.single.cwd, file.parent.path);
    expect(host.commands.context['terminalCount'], 0);
  });

  testWidgets('parity-ter-22-external multi-root selection and cancellation',
      (tester) async {
    final host = _Host(tester);
    final other = Directory(p.join(host.dir.path, 'second'))..createSync();
    final calls = <ExternalTerminalLaunch>[];
    await host.mount(
        project: true, external: (launch) async => calls.add(launch));
    final add = host.commands.execute('workbench.action.addRootFolder');
    await tester.pumpAndSettle();
    await tester.enterText(
        find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(TextField)),
        other.path);
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await tester.pumpAndSettle();
    await add;
    final cancel = host.commands.execute(id);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('qi-second')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await cancel;
    expect(calls, isEmpty);
    final select = host.commands.execute(id);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('qi-second')));
    await tester.pumpAndSettle();
    await select;
    expect(calls.single.cwd, other.path);
    expect(host.commands.context['terminalCount'], 0);
  });

  testWidgets(
      'parity-ter-22-external missing application, bad directory and invalid executable',
      (tester) async {
    final host = _Host(tester);
    final missing = p.join(host.dir.path, 'missing-secret.exe');
    await host.mount(settings: {'terminal.external.windowsExec': missing});
    await host.invoke(id);
    expect(find.textContaining('找不到外部终端程序'), findsWidgets);
    expect(find.textContaining('missing-secret'), findsNothing);
    expect(host.commands.context['terminalCount'], 0);
    expect(host.commands.context['terminalViewShowing'], false);
    await tester.runAsync(() async {
      await expectLater(
          ExternalTerminalLaunch(_ps, [], missing, Platform.environment)
              .start(hidden: true),
          throwsA(ExternalTerminalFailure.directory));
      File(missing).writeAsStringSync('invalid');
      // The invalid executable would throw if a stale request reached CreateProcess.
      await ExternalTerminalLaunch(
              missing, [], host.dir.path, Platform.environment)
          .start(hidden: true, isCurrent: () => false);
      await expectLater(
          ExternalTerminalLaunch(
                  missing, [], host.dir.path, Platform.environment)
              .start(hidden: true),
          throwsA(ExternalTerminalFailure.launch));
    });
  });
}

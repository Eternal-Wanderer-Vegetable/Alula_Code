part of 'parity_ter_04_panel_test.dart';

class _RecentProbe extends _Probe {
  _RecentProbe(super.home);
  @override
  Map<String, String> get environment =>
      {...super.environment, 'HOME': home, 'APPDATA': home};
}

void _terminalPickerTests() {
  if (!Platform.isWindows) return;
  const prefix = 'parity-ter-16-picker';
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  final picker = find.byKey(const ValueKey('quick-input'));
  final input = find.descendant(of: picker, matching: find.byType(TextField));
  final writes = <String>[];
  Future<void> wait(WidgetTester t, bool Function() ready, String label) async {
    for (var i = 0; i < 180 && !ready(); i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 25));
    }
    expect(ready(), isTrue, reason: label);
    await t.pumpAndSettle();
  }

  Future<_Host> start(WidgetTester t, {bool editor = false}) async {
    final host = _Host(t);
    final probe = _RecentProbe(p.join(host.dir.path, 'home'));
    writes.clear();
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final file = File(terminalShellSource('pwsh',
            windows: true, environment: probe.environment)!
        .path);
    file.createSync(recursive: true);
    file.writeAsStringSync('echo now\nfrom-native\n');
    const fixture = _rawInputSetup +
        r'''
function Osc($body){ [Console]::Write(([char]27).ToString()+']633;'+$body+[char]7) }
[Console]::Write(([char]27).ToString()+'[?2004h')
Osc 'A'
[Console]::Write('PREVIEW> ')
Osc 'B'
[Console]::WriteLine('echo now')
Osc 'E;echo now'
Osc 'C'
[Console]::WriteLine('SAMPLE-OUTPUT')
for($i=0;$i -lt 45;$i++){ [Console]::WriteLine('line '+$i) }
Osc 'D;0'
Osc 'A'
[Console]::Write('READY> ')
Osc 'B'
while($true){
  $b=$inputStream.ReadByte()
  if($b -lt 0){break}
  [Console]::Write($b.ToString('X2'))
}
''';
    await host.mount(probe: probe, settings: {
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoProfile',
            '-NoLogo',
            '-EncodedCommand',
            base64Encode(
                Uint16List.fromList(fixture.codeUnits).buffer.asUint8List())
          ]
        }
      }
    });
    await host.invoke(
        editor ? 'workbench.action.createTerminalEditor' : newTerminalCommand);
    final model = t
        .widget<TerminalEditorDropZone>(
            find.byType(TerminalEditorDropZone).first)
        .model;
    final item = editor ? model.editorSessions.single : model.active!;
    await host.see(item, 'READY>');
    await t.runAsync(() async {
      final history = model.history!;
      history.session('pwsh').record([
        {'command': 'alpha beta'},
        {'command': 'one\ntwo'},
        {'cwd': r"C:\A B's"}
      ]);
      await history.flush();
    });
    return host;
  }

  Future<CommandExecutionStatus>? pending;
  Future<void> show(_Host host,
      {bool directories = false, bool shortcut = false}) async {
    final t = host.tester;
    final last = pending;
    if (last != null) {
      expect(await t.runAsync(() => last.timeout(const Duration(seconds: 4))),
          CommandExecutionStatus.executed);
      pending = null;
    }
    await t.runAsync(() async {
      if (shortcut) {
        await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (!directories) await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
        await t.sendKeyEvent(
            directories ? LogicalKeyboardKey.keyG : LogicalKeyboardKey.keyR);
        if (!directories) await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
        await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      } else {
        pending = host.commands.execute(
            directories ? terminalRecentDirectory : terminalRecentCommand);
      }
    });
    await wait(t, () => picker.evaluate().isNotEmpty, 'open picker');
    expect(host.commands.context['inTerminalRunCommandPicker'], isTrue);
  }

  Future<void> filter(WidgetTester t, String text) async {
    await t.enterText(input, text);
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, LogicalKeyboardKey key,
      {bool alt = false}) async {
    await t.runAsync(() async {
      if (alt) await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(key);
      if (alt) await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    });
    await t.pumpAndSettle();
  }

  Future<void> button(WidgetTester t, String label) async {
    final target =
        find.descendant(of: picker, matching: find.byTooltip(label)).first;
    await t.runAsync(() => t.tap(target));
    await t.pumpAndSettle();
  }

  String hex(String text) => utf8
      .encode(text)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
  testWidgets('$prefix preview, fuzzy, pin, copy, remove and cancel',
      (t) async {
    final host = await start(t);
    final item = host.model.active!;
    final screen = item.controller.screen;
    final version = item.controller.inputVersion;
    final original = screen.viewport;
    await show(host, shortcut: true);
    await wait(t, () => screen.visibleText.contains('PREVIEW>'),
        'preview current prompt');
    expect(find.text('echo now', findRichText: true), findsOneWidget);
    await filter(t, 'abt');
    expect(find.text('无匹配项'), findsOneWidget);
    await button(t, '模糊搜索');
    await button(t, '复制命令');
    await wait(t, () => writes.isNotEmpty, 'copy');
    expect(writes, ['alpha beta']);
    await button(t, '固定');
    await filter(t, '');
    await wait(t, () => find.text('已固定').evaluate().isNotEmpty, 'pin');
    await filter(t, 'one⏎');
    await button(t, '复制命令');
    await wait(t, () => writes.length == 2, 'copy raw lines');
    expect(writes.last, 'one\ntwo');
    await button(t, '从历史记录中移除');
    await wait(t, () => find.text('无匹配项').evaluate().isNotEmpty, 'remove');
    await press(t, LogicalKeyboardKey.escape);
    await wait(
        t,
        () => screen.viewport == original && item.focus.hasPrimaryFocus,
        'restore');
    expect(item.controller.inputVersion, version);
    expect(host.commands.context['inTerminalRunCommandPicker'], isFalse);
    await host.invoke(killAllTerminalsCommand);
  }, variant: windows);

  testWidgets(
      '$prefix bracketed Alt insert, quoted cd and confirmed command bytes',
      (t) async {
    final host = await start(t);
    final item = host.model.active!;
    await show(host);
    await filter(t, 'one');
    await press(t, LogicalKeyboardKey.enter, alt: true);
    await host.see(item, hex('\x1b[200~one\ntwo\x1b[201~'));
    await wait(t, () => item.focus.hasPrimaryFocus, 'after insertion');
    await show(host, directories: true, shortcut: true);
    await press(t, LogicalKeyboardKey.enter);
    final echo = hex("\x1b[200~one\ntwo\x1b[201~cd 'C:\\A B''s'\r");
    await wait(
        t,
        () => item.controller.screen.visibleText
            .replaceAll('\n', '')
            .contains(echo),
        'exact insertion and quoted directory bytes');
    await wait(t, () => item.focus.hasPrimaryFocus, 'after cd');
    await show(host);
    await filter(t, 'alpha');
    final version = item.controller.inputVersion;
    await press(t, LogicalKeyboardKey.enter);
    await wait(t, () => find.text('运行此历史命令？').evaluate().isNotEmpty, 'confirm');
    expect(item.controller.inputVersion, version);
    await t.runAsync(() => t.tap(find.text('运行').last));
    await t.pumpAndSettle();
    await wait(t, () => item.controller.inputVersion > version, 'submitted');
    await wait(
        t,
        () => item.controller.screen.visibleText
            .replaceAll('\n', '')
            .contains(echo + hex('alpha beta\r')),
        'entire input in order');
    expect(item.controller.inputVersion, version + 1);
    await host.invoke(killAllTerminalsCommand);
  }, variant: windows);

  testWidgets(
      '$prefix cancel prevents execution and multiline requires explicit confirmation',
      (t) async {
    final host = await start(t);
    final item = host.model.active!;
    final version = item.controller.inputVersion;
    for (final confirm in [false, true]) {
      await show(host);
      await filter(t, 'one⏎');
      await press(t, LogicalKeyboardKey.enter);
      await wait(t, () => find.text('运行此历史命令？').evaluate().isNotEmpty,
          'multiline confirmation');
      expect(find.text('one\ntwo'), findsOneWidget);
      expect(item.controller.inputVersion, version);
      await t.runAsync(() => t.tap(find.text(confirm ? '运行' : '取消').last));
      await t.pumpAndSettle();
    }
    await host.see(item, hex('one\rtwo\r'));
    expect(item.controller.inputVersion, version + 1);
    await host.invoke(killAllTerminalsCommand);
  }, variant: windows);

  testWidgets('$prefix expired previous and native, clear, close without input',
      (t) async {
    final host = await start(t);
    final item = host.model.active!;
    final history = host.model.history!;
    final version = item.controller.inputVersion;
    await show(host);
    await filter(t, 'alpha');
    await t.runAsync(() => history.remove('alpha beta'));
    await press(t, LogicalKeyboardKey.enter, alt: true);
    await wait(t, () => item.focus.hasPrimaryFocus, 'expired restore');
    expect(item.controller.inputVersion, version);
    await show(host);
    await filter(t, 'native');
    final file = File(terminalShellSource('pwsh',
            windows: true, environment: history.environment!)!
        .path);
    file.writeAsStringSync('changed\n');
    await press(t, LogicalKeyboardKey.enter, alt: true);
    await wait(t, () => item.focus.hasPrimaryFocus, 'native restore');
    expect(item.controller.inputVersion, version);
    await show(host);
    await button(t, '清除上一会话历史记录');
    await wait(t, () => find.text('先前会话').evaluate().isEmpty, 'cleared');
    expect(file.readAsStringSync(), 'changed\n');
    await host.invoke(killAllTerminalsCommand);
    await wait(t, () => picker.evaluate().isEmpty, 'closed');
    expect(item.controller.inputVersion, version);
  }, variant: windows);

  testWidgets('$prefix blur and target change revoke pending actions',
      (t) async {
    final host = await start(t);
    final first = host.model.active!;
    final version = first.controller.inputVersion;
    final window = t.state(find.byType(WorkbenchPage)) as WindowListener;
    await show(host);
    window.onWindowBlur();
    await wait(t, () => picker.evaluate().isEmpty, 'blur closes picker');
    window.onWindowFocus();
    await t.pumpAndSettle();
    await show(host);
    await filter(t, 'alpha');
    await press(t, LogicalKeyboardKey.enter);
    await wait(
        t, () => find.text('运行此历史命令？').evaluate().isNotEmpty, 'before blur');
    window.onWindowBlur();
    window.onWindowFocus();
    await t.pumpAndSettle();
    if (find.text('运行此历史命令？').evaluate().isNotEmpty) {
      await t.runAsync(() => t.tap(find.text('运行').last));
      await t.pumpAndSettle();
    }
    await show(host);
    await host.invoke(newTerminalCommand);
    final second = host.model.active!;
    await host.see(second, 'READY>');
    expect(second, same(host.model.active));
    expect(second, isNot(same(first)));
    await wait(t, () => picker.evaluate().isEmpty, 'changed active terminal');
    expect(first.controller.inputVersion, version);
    expect(second.controller.inputVersion, 0);
    await host.invoke(killAllTerminalsCommand);
  }, variant: windows);

  testWidgets('$prefix resize retires old command ranges', (t) async {
    final host = await start(t);
    final item = host.model.active!;
    final before = item.controller.resizeCount;
    await host.invoke('workbench.action.terminal.moveToEditor');
    await wait(
        t, () => item.controller.resizeCount > before, 'editor resize request');
    await wait(
        t,
        () =>
            item.controller.screen.height > 48 &&
            item.controller.screen.visibleText.contains('READY>'),
        'editor resize frame');
    // The new dimensions can arrive before ConPTY repaints the old prompt.
    // Wait for output produced after the resize before requesting a snapshot.
    expect(item.controller.send('sync'), isTrue);
    await host.see(item, hex('sync'));
    await wait(t, () => item.focus.hasPrimaryFocus, 'editor focused');
    final version = item.controller.inputVersion;
    await show(host);
    await filter(t, 'echo');
    expect(find.text('echo now', findRichText: true), findsOneWidget);
    expect(find.byTooltip('查看命令输出'), findsNothing);
    await press(t, LogicalKeyboardKey.escape);
    await wait(t, () => item.focus.hasPrimaryFocus, 'restored after reflow');
    expect(item.controller.inputVersion, version);
    await host.invoke(killAllTerminalsCommand);
  }, variant: windows);

  testWidgets('$prefix editor cancel and read-only output', (t) async {
    final host = await start(t, editor: true);
    final model = t
        .widget<TerminalEditorDropZone>(
            find.byType(TerminalEditorDropZone).first)
        .model;
    final item = model.editorSessions.single;
    await wait(t, () => item.focus.hasPrimaryFocus, 'moved');
    expect(host.commands.context['terminalEditorFocus'], isTrue);
    final version = item.controller.inputVersion;
    await show(host);
    await press(t, LogicalKeyboardKey.escape);
    await wait(t, () => item.focus.hasPrimaryFocus, 'restored editor focus');
    await show(host);
    await filter(t, 'echo now');
    expect(find.byTooltip('查看命令输出'), findsOneWidget,
        reason: (await t.runAsync(item.controller.commands)).toString());
    await button(t, '查看命令输出');
    final field = find.byType(RustTextInputField);
    await wait(t, () => field.evaluate().isNotEmpty, 'output editor');
    expect(
        t.widget<RustTextInputField>(field.first).inputWindow.document.readOnly,
        isTrue);
    final text = t
        .widget<RustTextInputField>(field.first)
        .inputWindow
        .document
        .resync()
        .content;
    expect(
        text,
        ['SAMPLE-OUTPUT', for (var i = 0; i < 45; i++) 'line $i', '']
            .join('\n'));
    expect(item.controller.inputVersion, version);
    await host.invoke(killAllTerminalsCommand);
  }, variant: windows);

  testWidgets(
      '$prefix detached directory picker only accepts the original owner',
      (t) async {
    final f = _TerminalWindowFixture(t);
    await f.mount();
    await f.move();
    final window = t.state(find.byType(WorkbenchPage)) as WindowListener;
    final version = f.item.controller.inputVersion;
    await t.runAsync(() async {
      f.item.controller.history!.record([
        {'cwd': r'C:\two words'}
      ]);
      await f.model.history!.flush();
    });
    expect(await f.request('recent', {'directories': 'true'}), isFalse);
    window.onWindowBlur();
    final accepted =
        await t.runAsync(() => f.request('recent', {'directories': true}));
    expect(accepted, isTrue);
    expect(await f.request('focus', {'focused': false}), isTrue);
    window.onWindowFocus();
    await wait(t, () => picker.evaluate().isNotEmpty,
        'owner presents directory picker');
    expect(find.text(r'C:\two words', findRichText: true), findsOneWidget);
    expect(await f.request('recent', {'directories': true}), isFalse);
    final count = f.updates.where((op) => op == 'focus').length;
    await press(t, LogicalKeyboardKey.escape);
    await wait(t, () => f.updates.where((op) => op == 'focus').length > count,
        'return focus');
    expect(f.item.controller.inputVersion, version);
    expect(await f.request('focus', {'focused': true}), isTrue);
    window.onWindowBlur();
    expect(await t.runAsync(() => f.request('recent', {'directories': true})),
        isTrue);
    expect(await f.request('focus', {'focused': false}), isTrue);
    window.onWindowFocus();
    await wait(t, () => picker.evaluate().isNotEmpty, 'second handoff');
    await press(t, LogicalKeyboardKey.enter);
    await f.host.see(f.item, r"ONE=cd 'C:\two words'");
    expect(f.item.controller.inputVersion, version + 1);
    expect(await f.request('focus', {'focused': true}), isTrue);
    expect(await f.settle(f.request('restore')), isTrue);
    expect(await f.request('recent', {'directories': true}), isFalse);
    await f.host.invoke('workbench.action.terminal.killEditor');
  }, variant: windows);
}

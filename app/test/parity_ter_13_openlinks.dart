part of 'parity_ter_04_panel_test.dart';

void _terminalOpenLinksTests() {
  if (!Platform.isWindows) return;
  const prefix = 'parity-ter-13-openlinks';
  final windows = TargetPlatformVariant.only(TargetPlatform.windows);
  final picker = find.byKey(const ValueKey('quick-input'));
  final input = find.descendant(of: picker, matching: find.byType(TextField));
  final consent = find.byKey(const ValueKey('terminal-link-open'));
  Future<void> wait(WidgetTester t, bool Function() ready, String why) async {
    for (var i = 0; i < 160 && !ready(); i++) {
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 25));
    }
    expect(ready(), isTrue, reason: why);
    await t.pump(const Duration(milliseconds: 300));
  }

  Future<void> press(WidgetTester t, LogicalKeyboardKey key) async {
    await t.runAsync(() async {
      await t.sendKeyEvent(key);
    });
    await t.pumpAndSettle();
  }

  Future<void> show(WidgetTester t) async {
    await t.runAsync(() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyO);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });
    await wait(t, () => picker.evaluate().isNotEmpty, 'terminal picker');
  }

  Future<void> send(_Host h, String value) async {
    final item = h.model.active!;
    expect(item.controller.send('$value\r'), isTrue);
    await h.see(item, 'ONE=$value');
  }

  Future<void> last(_Host h, String command) async {
    await h.tester.runAsync(() async {
      unawaited(h.commands.execute(command));
    });
  }

  testWidgets(
      '$prefix ConPTY picker cancel, URL trust and local browser handoff',
      (t) async {
    final h = _Host(t);
    final opened = <String>[];
    await h.mount(
        links: TerminalLinkServices(external: (url) async {
      opened.add('external:$url');
      return true;
    }, localhost: (url) async {
      opened.add('local:$url');
      return false;
    }));
    await h.invoke(newTerminalCommand);
    final item = h.model.active!;
    await send(h, 'https://example.org/one');
    await send(h, 'localhost:8989/a');
    final version = item.controller.inputVersion;
    await show(t);
    await press(t, LogicalKeyboardKey.escape);
    expect(item.focus.hasPrimaryFocus, isTrue);
    expect(opened, isEmpty);
    await show(t);
    await t.enterText(input, 'example.org');
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.enter);
    await wait(t, () => consent.evaluate().isNotEmpty, 'confirm actual URL');
    expect(find.text('打开外部链接？'), findsOneWidget);
    expect(opened, isEmpty);
    await press(t, LogicalKeyboardKey.escape);
    expect(item.focus.hasPrimaryFocus, isTrue);
    await show(t);
    await t.enterText(input, 'example.org');
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.enter);
    await wait(t, () => consent.evaluate().isNotEmpty, 'repeat consent');
    await t.tap(consent);
    await wait(t, () => opened.isNotEmpty, 'browser');
    await last(h, terminalUrlLink);
    await wait(
        t, () => consent.evaluate().isNotEmpty, 'localhost confirmation');
    expect(find.text('打开本机服务链接？'), findsOneWidget);
    await t.tap(consent);
    await wait(t, () => opened.length == 2, 'P12 hook');
    expect(opened,
        ['external:https://example.org/one', 'local:http://localhost:8989/a']);
    expect(item.controller.inputVersion, version);
    await h.invoke(killAllTerminalsCommand);
  }, variant: windows);
  testWidgets('$prefix modifier and unresolved word use literal Quick Open',
      (t) async {
    final h = _Host(t);
    await h.mount(project: true);
    await h.invoke(newTerminalCommand);
    await send(h, 'needle');
    final item = h.model.active!;
    final screen = item.controller.screen;
    final y = screen.rows.indexWhere((r) => r.text.contains('ONE=needle'));
    final view = find.byType(TerminalViewport);
    final grid = _terminalGridRect(t, view);
    final metrics = t.widget<TerminalViewport>(view).metrics;
    final at =
        grid.topLeft + Offset(6.5 * metrics.width, (y + .5) * metrics.height);
    final version = item.controller.inputVersion;
    await t.runAsync(() async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.tapAt(at, kind: PointerDeviceKind.mouse);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });
    await wait(
        t,
        () =>
            input.evaluate().isNotEmpty &&
            t.widget<TextField>(input).controller?.text == 'ONE=needle',
        'word search');
    await press(t, LogicalKeyboardKey.escape);
    expect(item.focus.hasPrimaryFocus, isTrue);
    expect(item.controller.inputVersion, version);
    await h.invoke(killAllTerminalsCommand);
  }, variant: windows);
  testWidgets('$prefix choose one file across launch directory and both roots',
      (t) async {
    final f = _ExplorerFixture(t);
    await f.mount();
    await f.open(f.folder, count: 1);
    final paths = <String>[];
    for (final dir in [f.folder, f.left, f.right]) {
      final file = File(p.join(dir, 'same.txt'))..writeAsStringSync(dir);
      paths.add(file.path);
    }
    final item = f.host.model.active!;
    await f.cwd(item, f.folder);
    expect(item.controller.send('./same.txt:1:1\r'), isTrue);
    await wait(
        t,
        () => item.controller.screen.visibleText.contains('ONE=./same.txt:1:1'),
        'echo');
    await last(f.host, terminalFileLink);
    await wait(t, () => picker.evaluate().isNotEmpty, 'three targets');
    for (final path in paths) {
      expect(find.text(path, findRichText: true), findsOneWidget);
    }
    await t.enterText(input, paths.last);
    await t.pumpAndSettle();
    await press(t, LogicalKeyboardKey.enter);
    final field = find.byType(RustTextInputField);
    await wait(
        t,
        () =>
            field.evaluate().isNotEmpty &&
            t
                    .widget<RustTextInputField>(field)
                    .inputWindow
                    .document
                    .resync()
                    .content ==
                f.right,
        'right root');
    await f.run(killAllTerminalsCommand);
  }, variant: windows);

  testWidgets('$prefix ConPTY file position, CRLF and UTF-16', (t) async {
    final h = _Host(t);
    await h.mount(project: true);
    File(p.join(h.dir.path, 'project', 'sample.txt'))
        .writeAsStringSync('foo\r\n😀xyz');
    await h.invoke(newTerminalCommand);
    await send(h, './sample.txt:2:3');
    await last(h, terminalFileLink);
    final field = find.byType(RustTextInputField);
    await wait(
        t,
        () =>
            field.evaluate().isNotEmpty &&
            t
                .widget<RustTextInputField>(field)
                .inputWindow
                .document
                .resync()
                .content
                .contains('xyz'),
        'file editor');
    await t.pumpAndSettle();
    final window = t.widget<RustTextInputField>(field).inputWindow;
    expect(window.initialValue.selection.extentOffset + window.startUtf16,
        window.document.resync().content.indexOf('xyz'));
    expect(t.widget<RustTextInputField>(field).focusNode!.hasFocus, isTrue);
    await h.invoke(killAllTerminalsCommand);
  }, variant: windows);
  testWidgets(
      '$prefix deleted between detection and acceptance searches workspace',
      (t) async {
    final h = _Host(t);
    await h.mount(project: true);
    final original = t
        .widget<RustTextInputField>(find.byType(RustTextInputField))
        .inputWindow
        .document;
    final file = File(p.join(h.dir.path, 'project', 'stale.txt'))
      ..writeAsStringSync('old');
    await h.invoke(newTerminalCommand);
    await send(h, './stale.txt:3:2');
    await show(t);
    await t.enterText(input, 'stale.txt');
    await t.pumpAndSettle();
    expect(find.text('文件'), findsWidgets);
    file.deleteSync();
    await press(t, LogicalKeyboardKey.enter);
    await wait(
        t,
        () =>
            input.evaluate().isNotEmpty &&
            t.widget<TextField>(input).controller?.text == 'stale.txt:3:2',
        'file search');
    expect(
        t
            .widget<RustTextInputField>(find.byType(RustTextInputField))
            .inputWindow
            .document,
        same(original));
    await press(t, LogicalKeyboardKey.escape);
    await h.invoke(killAllTerminalsCommand);
  }, variant: windows);
  testWidgets(
      '$prefix invalid scheme settings and session close revoke consent',
      (t) async {
    final h = _Host(t);
    final opened = <Uri>[];
    await h.mount(
        settings: {
          'terminal.integrated.allowedLinkSchemes': ['https']
        },
        links: TerminalLinkServices(external: (url) async {
          opened.add(url);
          return true;
        }));
    await h.invoke(newTerminalCommand);
    await send(h, 'http://example.org/a');
    await h.invoke(terminalUrlLink);
    expect(consent, findsNothing);
    await send(h, 'https://example.org/b');
    await last(h, terminalUrlLink);
    await wait(t, () => consent.evaluate().isNotEmpty, 'consent');
    await h.invoke(killAllTerminalsCommand);
    await wait(t, () => consent.evaluate().isEmpty, 'revoke');
    expect(opened, isEmpty);
  }, variant: windows);
  testWidgets(
      '$prefix auxiliary renderer cannot supply a URI or stale coordinates',
      (t) async {
    final f = _TerminalWindowFixture(t);
    await f.mount();
    await f.move();
    const target = 'https://example.org/sample';
    expect(await f.request('input', {'text': '$target\r'}), isTrue);
    await f.host.see(f.item, 'ONE=$target');
    final screen = f.item.controller.screen;
    final y = screen.rows.indexWhere((r) => r.text.contains('ONE=$target'));
    final revision = screen.revision;
    for (final data in [
      {'revision': revision, 'target': 'https://example.org'},
      {'revision': revision, 'command': 'workbench.action.quit'},
      {
        'revision': revision,
        'cell': [-1, 0]
      },
      {
        'revision': revision - 1,
        'cell': [0, 0]
      },
    ]) {
      expect(await f.request('openLink', data), isFalse);
    }
    expect(await f.request('focus', {'focused': false}), isTrue);
    expect(
        await f.request('openLink', {
          'revision': revision,
          'cell': [0, 0]
        }),
        isFalse);
    expect(await f.request('focus', {'focused': true}), isTrue);
    final window = t.state(find.byType(WorkbenchPage)) as WindowListener;
    window.onWindowBlur();
    expect(
        await t.runAsync(() => f.request('openLink', {
              'revision': revision,
              'cell': [6, y]
            })),
        isTrue);
    expect(await f.request('focus', {'focused': false}), isTrue);
    window.onWindowFocus();
    await wait(
        t, () => consent.evaluate().isNotEmpty, 'main window validates cell');
    expect(find.text(target), findsOneWidget);
    final count = f.updates.where((op) => op == 'focus').length;
    await press(t, LogicalKeyboardKey.escape);
    await wait(t, () => f.updates.where((op) => op == 'focus').length > count,
        'restore focus');
    expect(await f.request('focus', {'focused': true}), isTrue);
    expect(await f.settle(f.request('restore')), isTrue);
    await f.host.invoke(killAllTerminalsCommand);
  }, variant: windows);
}

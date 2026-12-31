part of 'parity_ter_04_panel_test.dart';

void registerIdentityTests() {
  test('parity-ter-04-identity title sources, templates and bounds', () {
    TerminalIdentity sample({bool override = false}) => TerminalIdentity(
        profile: 'Shell',
        executable: r'C:\Windows\System32\cmd.exe',
        cwd: r'D:\Work\src',
        home: r'C:\Users\Test',
        root: r'D:\Work',
        windows: true,
        overrideName: override,
        icon: null,
        color: null,
        setting: (key) => const {
              'title': r'${sequence}',
              'description':
                  r'${process}${separator}${task}${separator}${cwdFolder}',
              'defaultIcon': 'terminal-cmd',
              'defaultColor': 'terminal.ansiGreen',
            }[key]);
    final plain = sample();
    expect(plain.title, 'cmd');
    expect(plain.description, 'cmd - src');
    expect(plain.icon, 'terminal-cmd');
    expect(plain.color, 'terminal.ansiGreen');
    expect(plain.updateSequence(r'C:\bin\build.exe'), isTrue);
    expect(plain.title, 'build');
    expect(plain.updateSequence('build'), isFalse);
    final fixed = sample(override: true)..updateSequence('dynamic');
    expect(fixed.title, 'Shell');
    fixed.rename(' \u202eA\tB\r\nC\u0000 ');
    expect(fixed.title, 'ABC');
    fixed.rename(' ');
    expect(fixed.title, 'Shell');
    plain.rename('x' * 254 + '👩🏾‍💻');
    expect(plain.title, 'x' * 254 + '…');
    plain.restore();
    plain.updateSequence('');
    expect(plain.title, 'cmd');
  });

  testWidgets('parity-ter-04-identity product icon override and high contrast',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('ter04-icon-');
    addTearDown(() => root.deleteSync(recursive: true));
    final theme = (await tester.runAsync(() async {
      final font = await rootBundle.load('assets/outline_symbols/codicon.ttf');
      File(p.join(root.path, 'test.ttf')).writeAsBytesSync(
          font.buffer.asUint8List(font.offsetInBytes, font.lengthInBytes));
      final path = p.join(root.path, 'theme.json');
      File(path).writeAsStringSync(jsonEncode({
        'fonts': [
          {
            'id': 'terminal-test',
            'src': [
              {'path': 'test.ttf', 'format': 'truetype'}
            ]
          }
        ],
        'iconDefinitions': {
          'terminal-cmd': {'fontCharacter': r'\ea87'}
        }
      }));
      return ProductIconTheme.load((
        id: 'terminal-test',
        label: 'Terminal test',
        description: null,
        root: root.path,
        path: path
      ));
    }))!;
    final colors = resolveTerminalProfileColors(
        'Default High Contrast', const {}, const {});
    expect(colors['terminal.ansiRed'], 0xffcd0000);
    await tester.pumpWidget(MaterialApp(
        home: ProductIconThemeScope(
            theme: theme,
            child: ProductIcon('terminal-cmd',
                color: Color(colors['terminal.ansiRed']!)))));
    final text = tester.widget<RichText>(find.descendant(
        of: find.byType(ProductIcon), matching: find.byType(RichText)));
    expect(text.text.toPlainText(), String.fromCharCode(0xea87));
    expect(text.text.style!.color, const Color(0xffcd0000));
  });

  if (!Platform.isWindows) return;

  testWidgets(
      'parity-ter-04-identity two shells keep distinct names, icons and exit status',
      (tester) async {
    final host = _Host(tester);
    await host.mount(settings: {
      'workbench.colorTheme': 'Default High Contrast',
      'terminal.integrated.tabs.title': r'${sequence}',
      'terminal.integrated.tabs.description': r'${process}',
      'terminal.integrated.tabs.defaultIcon': 'terminal-powershell',
    });
    Future<PanelTerminal> open() async {
      await host.invoke(newTerminalWithProfile,
          arguments: {'profileName': 'Beta', 'waitOnExit': true});
      final item = host.model.active!;
      await host.see(item, 'START-TWO');
      return item;
    }

    Future<void> title(PanelTerminal item, String value) async {
      item.controller.send('title=$value\r');
      await tester.runAsync(() => until(
          () => item.identity.sequence == value,
          () =>
              'OSC ${item.identity.sequence} / ${item.controller.screen.visibleText}'));
      await tester.pumpAndSettle();
    }

    final one = await open(), two = await open();
    expect(one.name, two.name);
    await title(one, 'Same');
    await title(two, 'Same');
    expect(one.label, '1: Same');
    expect(two.label, '2: Same');
    await host
        .invoke(renameTerminalWithArg, arguments: {'name': 'Fixed 👩🏾‍💻'});
    await title(two, 'Another');
    expect(two.label, '2: Fixed 👩🏾‍💻');
    expect(one.label, '1: Same');
    final palette = find.byKey(const ValueKey('quick-input'));
    final field =
        find.descendant(of: palette, matching: find.byType(TextField));
    Future<void> change(String id, String text, {bool cancel = false}) async {
      final done = host.commands.execute(id);
      await tester.pumpAndSettle();
      await tester.enterText(field, text);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(
          cancel ? LogicalKeyboardKey.escape : LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      await done;
    }

    await change(renameTerminalCommand, 'cancelled', cancel: true);
    expect(two.label, '2: Fixed 👩🏾‍💻');
    await change(renameTerminalCommand, '');
    expect(two.label, '2: Another');
    await change(changeTerminalIcon, 'terminal-cmd');
    await change(changeTerminalColor, '红色');
    final glyph = tester
        .widget<ProductIcon>(find.byKey(const ValueKey('terminal-icon-2')));
    expect(glyph.id, 'terminal-cmd');
    expect(glyph.color, const Color(0xffcd0000));
    expect(one.identity.color, isNull);
    await host.invoke(resetTerminalIdentity);
    expect(two.identity.icon, 'terminal-powershell');
    expect(two.identity.color, isNull);
    tester.view.physicalSize = const Size(940, 800);
    await tester.pumpAndSettle();
    await host.invoke('workbench.action.positionPanelRight');
    expect(tester.getSize(find.byType(TerminalPanel)).width, lessThan(320));
    await host.invoke(renameTerminalWithArg, arguments: {'name': '🦊' * 300});
    expect(two.identity.title.length, lessThanOrEqualTo(256));
    expect(two.identity.title, endsWith('…'));
    expect(tester.takeException(), isNull);
    final selector = find.byKey(const ValueKey('terminal-switch'));
    void checkStatus(String expected) {
      final tooltip = tester.widget<PopupMenuButton<int>>(selector).tooltip!;
      expect(tooltip, contains('PID ${two.pid}'));
      expect(tooltip, contains(expected));
      expect(tooltip, isNot(contains('PID ${one.pid}')));
      expect(find.bySemanticsLabel(RegExp('PID ${two.pid}\\)')), findsWidgets);
    }

    checkStatus('运行中');
    two.controller.send('q\r');
    await tester.runAsync(
        () => two.controller.done.timeout(const Duration(seconds: 10)));
    await tester.pumpAndSettle();
    checkStatus('已退出 (17)');
    await host.invoke(closeTerminalCommand);
    expect(host.model.active, same(one));
    expect(find.bySemanticsLabel(RegExp('PID ${one.pid}\\)')), findsWidgets);
  });
}

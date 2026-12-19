import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/context_keys.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

void main() {
  final fixtures = jsonDecode(
    File('test/fixtures/parity-cfg-09-context-keys.json').readAsStringSync(),
  ) as List<dynamic>;
  group('parity-cfg-09 pinned Code-OSS expressions', () {
    for (final fixture in fixtures.cast<Map<String, dynamic>>()) {
      test(fixture['label'] as String, () {
        if (fixture['platform'] == 'windows') {
          debugDefaultTargetPlatformOverride = TargetPlatform.windows;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
        }
        final context = ContextKeyService();
        addTearDown(context.dispose);
        context.setValues(fixture['values'] as Map<String, dynamic>);
        final expression = fixture['when'] as String;
        final result = fixture['result'] as bool?;
        expect(
          ContextKeyService.validationError(expression),
          result == null ? isA<FormatException>() : isNull,
        );
        expect(context.matches(expression), result ?? false);
      });
    }
  });

  test('existing double-quoted conditions and escaped strings still work', () {
    final context = ContextKeyService();
    addTearDown(context.dispose);
    expect(context.matches(null), isTrue);
    expect(context.matches(' '), isTrue);
    context.setValue('focusedView', '');
    expect(context.matches('focusedView != ""'), isFalse);
    context.setValue('focusedView', 'some "view"');
    expect(context.matches(r'focusedView == "some \"view\""'), isTrue);
  });

  testWidgets('parity-cfg-09 menu and keyboard use the same changing context',
      (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const command = 'help.about';
    const fallback = 'fixture.fallback';
    const expression =
        r"sampleName =~ /^alula\/.+$/i && score >= 2 && tier in allowed";
    final directory = Directory.systemTemp.createTempSync('alula-when-');
    final keys = File(p.join(directory.path, 'keybindings.json'));
    final keybindings = jsonEncode([
      {'key': 'f9', 'command': fallback},
      {'key': 'f9', 'command': command, 'when': expression},
      {'key': 'f9', 'command': command, 'when': 'score >= 2 && ('},
      {'key': 'f9', 'command': '-$fallback', 'when': false},
    ]);
    keys.writeAsStringSync(keybindings);
    final conditionIssues =
        KeybindingSet.load(userJson: keybindings).conditionIssues;
    expect(conditionIssues.map((issue) => issue.entryNumber), [3, 4]);
    expect(conditionIssues.first.column, greaterThan(0));
    expect(conditionIssues.last.command, '-$fallback');

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        sessionStore:
            SessionStore(path: p.join(directory.path, 'session.json')),
        layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
        keybindingsStore: KeybindingsStore(path: keys.path),
        recentHistoryPath: p.join(directory.path, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      directory.deleteSync(recursive: true);
    });
    await tester.pumpAndSettle();

    final invoked = <String>[];
    commands.register(Command(
      id: command,
      title: '关于 Alula Code',
      category: '帮助',
      when: expression,
      run: () async => invoked.add(command),
    ));
    commands.register(Command(
      id: fallback,
      title: '备用动作',
      category: '测试',
      run: () async => invoked.add(fallback),
    ));
    commands.context.setValues({
      'sampleName': 'Alula/one',
      'score': '1.5px',
      'tier': 'stable',
      'allowed': {'stable': false},
    });
    await tester.pumpAndSettle();

    final menuAction = find.textContaining('关于 Alula Code', findRichText: true);
    Future<void> openHelp() async {
      await tester.tap(find.byMaterialTooltip('帮助'));
      await tester.pumpAndSettle();
    }

    await openHelp();
    expect(menuAction, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pump();
    expect(invoked, [fallback]);

    commands.context.setValue('score', '2.5px');
    await tester.pumpAndSettle();
    await openHelp();
    expect(menuAction, findsOneWidget);
    await tester.tap(menuAction);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pump();
    expect(invoked, [fallback, command, command]);

    commands.context.setValue('allowed', <String>[]);
    await tester.pumpAndSettle();
    await openHelp();
    expect(menuAction, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pump();
    expect(invoked, [fallback, command, command, fallback]);

    await commands.execute('notifications.showList');
    await tester.pumpAndSettle();
    expect(find.textContaining('第 3 项（help.about'), findsWidgets);
    expect(find.textContaining('第 4 项（-fixture.fallback'), findsWidgets);
    expect(find.textContaining(keys.path), findsWidgets);
  });
}

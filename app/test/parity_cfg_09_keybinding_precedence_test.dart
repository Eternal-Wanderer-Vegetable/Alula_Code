import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/context_keys.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  final fixture = jsonDecode(
    File('test/fixtures/parity-cfg-09-priority.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  group('parity-cfg-09 fixed Code-OSS priority', () {
    for (final row in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
      test(row['label'] as String, () {
        final group = fixture['groups'][row['group']] as Map<String, dynamic>;
        final key = group['key'] as String;
        final keybindings = KeybindingSet.load(
          platform: TargetPlatform.windows,
          userJson: jsonEncode([
            ...group['user'] as List,
            for (var i = 0; i < (group['generatedUserRules'] as int? ?? 0); i++)
              {'key': key, 'command': 'fixture.tag$i', 'when': 'tag$i'},
          ]),
        );
        final context = ContextKeyService();
        addTearDown(context.dispose);
        final values = row['values'] as Map<String, dynamic>;
        context.setValues({
          ...values,
          'editorTextFocus': values['editor'] == true,
          'mergeEditorActive': values['merge'] == true,
          'referenceSearchVisible': values['peek'] == true,
          'workspaceSearchHasResults': values['results'] == true,
        });
        expect(
          keybindings
              .bindingForChord(parseChord(key)!, matchesWhen: context.matches)
              ?.commandId,
          row['command'],
        );
      });
    }
  });

  test('same command can carry different arguments on the same chord', () {
    final keys = KeybindingSet.load(userJson: '''
      [
        {"key":"f9", "command":"fixture.open", "args":"default"},
        {"key":"f9", "command":"fixture.open", "args":"editor", "when":"editorTextFocus"}
      ]
    ''');
    final context = ContextKeyService();
    addTearDown(context.dispose);
    final chord = parseChord('f9')!;
    KeybindingBinding? winner() =>
        keys.bindingForChord(chord, matchesWhen: context.matches);
    expect(winner()?.arguments, 'default');
    context.setValue('editorTextFocus', true);
    expect(winner()?.arguments, 'editor');
  });

  setUp(mockNativeDragDrop);
  testWidgets('parity-cfg-09 real focus selects editor, tree and input rules',
      (tester) async {
    tester.view
      ..physicalSize = const Size(1440, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final directory = Directory.systemTemp.createTempSync('alula-priority-');
    final workspace = Directory(p.join(directory.path, 'workspace'))
      ..createSync();
    Directory(p.join(workspace.path, 'subfolder')).createSync();
    File(p.join(workspace.path, 'sample.txt')).writeAsStringSync('😀 input');
    final overrides = File(p.join(directory.path, 'keybindings.json'))
      ..writeAsStringSync(jsonEncode([
        {
          'key': 'ctrl+c',
          'command': 'fixture.editor',
          'when': 'editorTextFocus'
        },
        {
          'key': 'ctrl+c',
          'command': 'fixture.tree',
          'when': 'filesExplorerFocus'
        },
        {'key': 'f9', 'command': 'fixture.fallback'},
        {'key': 'f9', 'command': 'help.about', 'when': 'editorTextFocus'},
        {
          'key': 'f9',
          'command': 'fixture.input',
          'when': 'inputFocus && !editorTextFocus'
        },
      ]));
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        sessionStore:
            SessionStore(path: p.join(directory.path, 'session.json')),
        layoutStore: LayoutStore(path: p.join(directory.path, 'layout.json')),
        recentHistoryPath: p.join(directory.path, 'recent.json'),
        keybindingsStore: KeybindingsStore(path: overrides.path),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      directory.deleteSync(recursive: true);
    });
    await tester.pumpAndSettle();

    final calls = <String>[];
    for (final id in [
      'fixture.editor',
      'fixture.tree',
      'fixture.input',
      'fixture.fallback',
      'help.about'
    ]) {
      commands.register(Command(
        id: id,
        title: id,
        category: 'CFG-09',
        enablement: id == 'help.about' ? 'fixtureAboutEnabled' : null,
        run: () async => calls.add(id),
      ));
    }

    Future<void> send(LogicalKeyboardKey key, {bool control = false}) async {
      if (control) {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      }
      await tester.sendKeyEvent(key);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await tester.tap(find.text('sample.txt').first);
    await tester.pumpAndSettle();
    final editor =
        tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    editor.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    expect(commands.context['activeEditorTextFocus'], isTrue);
    await send(LogicalKeyboardKey.keyC, control: true);
    expect(calls, ['fixture.editor']);
    await send(LogicalKeyboardKey.f9);
    expect(calls, ['fixture.editor']);

    await tester.tap(find.byMaterialTooltip('帮助'));
    await tester.pumpAndSettle();
    final about = find.textContaining('关于 Alula Code', findRichText: true);
    final menuButton =
        find.ancestor(of: about, matching: find.byType(MenuItemButton));
    expect(tester.widget<MenuItemButton>(menuButton).enabled, isFalse);
    await send(LogicalKeyboardKey.escape);
    editor.focusNode!.requestFocus();
    await tester.pumpAndSettle();

    commands.context.setValue('fixtureAboutEnabled', true);
    await tester.pumpAndSettle();
    await send(LogicalKeyboardKey.f9);
    expect(calls, ['fixture.editor', 'help.about']);
    String aboutLabel() => tester
        .widget<AlulaTitleBar>(find.byType(AlulaTitleBar))
        .menus
        .expand((menu) => menu.$2)
        .firstWhere((item) => item.commandId == 'help.about')
        .label;
    expect(aboutLabel(), endsWith('F9'));

    await tester.tap(find.text('subfolder').first);
    await tester.pumpAndSettle();
    expect(commands.context['activeEditorTextFocus'], isFalse);
    expect(commands.context['filesExplorerFocus'], isTrue);
    expect(aboutLabel(), isNot(contains('F9')));
    await send(LogicalKeyboardKey.keyC, control: true);
    await send(LogicalKeyboardKey.f9);
    expect(calls,
        ['fixture.editor', 'help.about', 'fixture.tree', 'fixture.fallback']);

    await commands.execute('view.search');
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('search-input'));
    await tester.enterText(search, 'alpha');
    await tester.pumpAndSettle();
    expect(commands.context['inputFocus'], isTrue);
    expect(commands.context['activeEditorTextFocus'], isFalse);
    await send(LogicalKeyboardKey.keyA, control: true);
    expect(tester.widget<TextField>(search).controller!.selection,
        const TextSelection(baseOffset: 0, extentOffset: 5));
    await send(LogicalKeyboardKey.f9);
    expect(calls, [
      'fixture.editor',
      'help.about',
      'fixture.tree',
      'fixture.fallback',
      'fixture.input',
    ]);

    editor.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    expect(commands.context['activeEditorTextFocus'], isTrue);
    await send(LogicalKeyboardKey.keyC, control: true);
    expect(calls.last, 'fixture.editor');
    expect(calls, hasLength(6));
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

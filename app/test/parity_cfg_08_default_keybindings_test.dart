import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _openFile = 'workbench.action.files.openFile';
const _openDefaults = 'workbench.action.openDefaultKeybindingsFile';
const _referencesNext = 'references-view.next';
const _revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.macOS,
  ]) {
    test('parity-cfg-08 $platform reference and default resolution', () async {
      final catalog = jsonDecode(await rootBundle.loadString(
        'assets/default_keybindings/${platform.name}.json',
      )) as Map<String, Object?>;
      expect(catalog['revision'], _revision);
      final rows = (catalog['bindings']! as List).cast<Map<String, Object?>>();
      expect(rows.length, greaterThan(1000));
      final builtin = rows.where((row) => row['source'] != 'core').toList();
      expect(builtin.map((row) => row['source']).toSet(), {
        'vscode.git',
        'vscode.markdown-language-features',
        'vscode.references-view',
      });
      expect(builtin.every((row) => (row['weight']! as int) >= 300), isTrue);
      final bound = KeybindingSet.load(platform: platform);
      final contents = await KeybindingSet.defaultJson(platform: platform);
      final defaults = (decodeJsonc(contents) as List).cast<Map>();
      final declaredCommands = defaults.map((row) => row['command']).toSet();

      for (final row in rows.where((row) => row['dispatched'] == true)) {
        final key = row['key']! as String;
        final sequence = parseChordSequence(key);
        final when = row['when'] == 'true' ? null : row['when'];
        final binding = sequence == null
            ? bound.bindingForChord(
                parseChord(key)!,
                matchesWhen: (condition) => condition == when,
              )
            : bound.bindingForSequence(sequence.chords);
        expect(binding?.commandId, row['command'], reason: key);
        expect(binding?.when, when, reason: key);
        expect(bound.shortcutFor(row['command']! as String), isNotNull);
      }

      final primary = platform == TargetPlatform.macOS ? 'cmd' : 'ctrl';
      final open = rows.singleWhere((row) => row['command'] == _openFile);
      expect(open, containsPair('key', '$primary+o'));
      expect(open, containsPair('when', 'true'));
      expect(open, containsPair('weight', 200));
      expect(open, containsPair('source', 'core'));
      expect(open, containsPair('dispatched', true));
      expect(bound.commandForChord(parseChord('$primary+o')!), _openFile);
      expect(bound.commandForChord(parseChord('f1')!), showCommandsCommandId);
      expect(bound.shortcutFor(_openFile),
          platform == TargetPlatform.macOS ? 'Meta+O' : 'Ctrl+O');

      final close = rows.where(
          (row) => row['command'] == 'workbench.action.closeActiveEditor');
      expect(
          close.map((row) => row['key']),
          unorderedEquals([
            '$primary+w',
            if (platform == TargetPlatform.windows) 'ctrl+f4',
          ]));
      if (platform == TargetPlatform.windows) {
        expect(close.firstWhere((row) => row['key'] == 'ctrl+f4'),
            containsPair('platformOverride', true));
      }
      if (platform == TargetPlatform.linux) {
        expect(catalog['unboundPlatformOverrides'],
            contains(quickOpenViewCommandId));
        expect(declaredCommands, isNot(contains(quickOpenViewCommandId)));
      } else {
        expect(bound.commandForChord(parseChord('ctrl+q')!),
            quickOpenViewCommandId);
      }
      expect(catalog['unbound'], contains(_openDefaults));
      expect(bound.shortcutFor(_openDefaults), isNull);
      expect(declaredCommands, isNot(contains(_openDefaults)));
      for (final id in [
        'references-view.findReferences',
        _referencesNext,
        'references-view.prev',
      ]) {
        final pinned = rows.singleWhere((row) => row['command'] == id);
        expect(
            defaults,
            contains(allOf(
              containsPair('command', id),
              containsPair('key', pinned['key']),
              containsPair('when', pinned['when']),
            )));
      }
      expect(
          bound
              .bindingForChord(parseChord('f4')!, matchesWhen: (_) => true)
              ?.commandId,
          _referencesNext);
      expect(rows.singleWhere((row) => row['command'] == _referencesNext),
          containsPair('weight', 301));
      expect(
        defaults,
        contains(allOf(
          containsPair('key', '$primary+o'),
          containsPair('command', _openFile),
        )),
      );
      expect(contents, contains('// - $_openDefaults'));
      expect(contents, contains('"source":"vscode.references-view"'));
      expect(contents,
          contains('vscode-userdata:<profile>/User/keybindings.json'));

      final user = KeybindingSet.load(
        platform: platform,
        userJson: '[{"key":"f6","command":"$_openFile"}]',
      );
      expect(user.shortcutFor(_openFile), 'F6');
      expect(user.commandForChord(parseChord('$primary+o')!), _openFile);
      expect(await KeybindingSet.defaultJson(platform: platform), contents);
    });
  }

  testWidgets(
    'parity-cfg-08 palette, dispatch and read-only default editor',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync('alula-cfg08-');
      final user = File(p.join(dir.path, 'keybindings.json'));
      final session = SessionStore(path: p.join(dir.path, 'session.json'));
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          sessionStore: session,
          layoutStore: LayoutStore(path: p.join(dir.path, 'layout.json')),
          keybindingsStore: KeybindingsStore(path: user.path),
          recentHistoryPath: p.join(dir.path, 'recent.json'),
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        dir.deleteSync(recursive: true);
      });
      await tester.pumpAndSettle();

      final mac = defaultTargetPlatform == TargetPlatform.macOS;
      final modifier =
          mac ? LogicalKeyboardKey.metaLeft : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final picker = find.byKey(const ValueKey('quick-input'));
      final input =
          find.descendant(of: picker, matching: find.byType(TextField));
      await tester.enterText(input, '>打开文件');
      await tester.pumpAndSettle();
      expect(
          find.descendant(
            of: picker,
            matching: find.text(mac ? 'Meta+O' : 'Ctrl+O'),
          ),
          findsOneWidget);
      await tester.enterText(input, '>打开默认键盘快捷方式');
      await tester.pumpAndSettle();
      expect(find.textContaining('打开默认键盘快捷方式'), findsWidgets);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AlertDialog, '打开文件'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '取消'));
      await tester.pumpAndSettle();

      Future<void> toggleZen() async {
        await tester.sendKeyDownEvent(modifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
        await tester.sendKeyUpEvent(modifier);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        await tester.pumpAndSettle();
      }

      await toggleZen();
      expect(commands.context['inZenMode'], isTrue);
      await toggleZen();
      expect(commands.context['inZenMode'], isFalse);

      Future<void> openDefaults() async {
        expect(await tester.runAsync(() => commands.execute(_openDefaults)),
            CommandExecutionStatus.executed);
        await tester.pumpAndSettle();
      }

      await openDefaults();
      final editor = find.byType(RustTextInputField);
      final document =
          tester.widget<RustTextInputField>(editor.last).inputWindow.document;
      final text = document.resync().content;
      expect(text, contains(_revision));
      expect(document.readOnly, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await commands.execute(saveFileCommandId);
      await tester.pumpAndSettle();
      expect(document.resync().content, text);
      expect(document.isDirty, isFalse);
      expect(user.existsSync(), isFalse);
      await openDefaults();
      expect(
          tester.widget<RustTextInputField>(editor.last).inputWindow.document,
          same(document));
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
    }),
  );
}

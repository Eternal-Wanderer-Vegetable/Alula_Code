import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/keybindings_table.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/modal_editor.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  test('parity-cfg-11: bound rows, labels, source and unbound commands', () {
    final fixture = jsonDecode(
      File('test/fixtures/parity-cfg-11-keybindings-table.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final keys = KeybindingSet.load(
      platform: TargetPlatform.windows,
      userJson: jsonEncode(fixture['rules']),
    );
    final commands = (fixture['commands'] as List).cast<Map<String, dynamic>>();
    final included = {
      for (final command in commands) command['id'],
      'fixture.unknown'
    };
    final rows = keybindingTableRows(keys, [
      for (final command in commands)
        Command(
          id: command['id'] as String,
          title: command['title'] as String,
          category: command['category'] as String,
          run: () async {},
        ),
    ]);
    expect([
      for (final row in rows.where((row) => included.contains(row.command)))
        [
          row.command,
          row.label,
          row.keybinding?.toLowerCase(),
          row.when,
          row.user
        ],
    ], fixture['rows']);
    expect(rows.any((row) => row.command.isEmpty), isFalse);
  });

  setUp(mockNativeDragDrop);
  for (final mode in ModalEditorUseMode.values) {
    testWidgets('parity-cfg-11: shortcuts table in ${mode.name} mode',
        (tester) async {
      tester.view
        ..physicalSize = const Size(1440, 920)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('alula-cfg11-');
      final root = Directory.fromUri(temp.uri.resolve('workspace/'))
        ..createSync();
      File.fromUri(root.uri.resolve('readme.txt'))
          .writeAsStringSync('Original focus');
      final file = File.fromUri(temp.uri.resolve('user-keys.json'))
        ..writeAsStringSync(
          '[{"key":"f10","command":"fixture.action","when":"editorTextFocus"}]',
        );
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          sessionStore:
              SessionStore(path: temp.uri.resolve('session.json').toFilePath()),
          layoutStore:
              LayoutStore(path: temp.uri.resolve('layout.json').toFilePath()),
          recentHistoryPath: temp.uri.resolve('recent.json').toFilePath(),
          keybindingsStore: KeybindingsStore(path: file.path),
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(temp));
      });
      await tester.pumpAndSettle();
      commands.register(Command(
        id: 'fixture.action',
        title: 'Test',
        category: 'AAA',
        run: () async {},
      ));
      await tester.tap(find.text('readme.txt').first);
      await tester.pumpAndSettle();
      final previous = tester
          .widget<RustTextInputField>(find.byType(RustTextInputField))
          .focusNode!;
      previous.requestFocus();
      await tester.pumpAndSettle();

      final palette = find.byKey(const ValueKey('quick-input'));
      Future<void> fromPalette(String name) async {
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(of: palette, matching: find.byType(TextField)),
          name,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('qi-首选项: $name')));
        await tester.pumpAndSettle();
      }

      await fromPalette('选择模态编辑器模式');
      await tester.tap(find.byKey(ValueKey('qi-${mode.name}')));
      await tester.pumpAndSettle();

      const tableTitle = '打开键盘快捷方式';
      if (mode == ModalEditorUseMode.off) {
        await tester.tap(find.text('文件(F)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('首选项'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(keybindingsTableName));
        await tester.pumpAndSettle();
      } else {
        await fromPalette(tableTitle);
      }
      final table = find.byType(KeybindingsTable);
      final modal = find.byType(ModalEditorDialog);
      expect(table, findsOneWidget);
      expect(modal,
          mode == ModalEditorUseMode.off ? findsNothing : findsOneWidget);
      for (final header in ['命令', '键位', 'When', '来源']) {
        expect(find.descendant(of: table, matching: find.text(header)),
            findsOneWidget);
      }
      final list = find.byKey(const ValueKey('keybindings-table-list'));
      ScrollPosition scrollPosition() => tester
          .state<ScrollableState>(
              find.descendant(of: list, matching: find.byType(Scrollable)))
          .position;
      Future<void> reachEnd() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pumpAndSettle();
        expect(scrollPosition().pixels, greaterThan(0));
        expect(scrollPosition().pixels,
            closeTo(scrollPosition().maxScrollExtent, 0.01));
        expect(find.descendant(of: table, matching: find.text('未绑定')),
            findsWidgets);
      }

      await reachEnd();
      if (mode != ModalEditorUseMode.off) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(table, findsNothing);
        expect(previous.hasPrimaryFocus, isTrue);
        await fromPalette(tableTitle);
      }
      if (mode == ModalEditorUseMode.some) {
        await reachEnd();
        final offset = scrollPosition().pixels;
        await tester
            .tap(find.byKey(const ValueKey('modal-editor-move-to-tab')));
        await tester.pumpAndSettle();
        expect(modal, findsNothing);
        expect(table, findsOneWidget);
        expect(scrollPosition().pixels,
            closeTo(offset.clamp(0.0, scrollPosition().maxScrollExtent), 0.01));
        expect(find.descendant(of: table, matching: find.text('未绑定')),
            findsWidgets);
      }

      await tester
          .tap(find.byKey(const ValueKey('keybindings-table-open-json')));
      await tester.pumpAndSettle();
      expect(modal, findsNothing);
      final editor = find.byType(RustTextInputField);
      final editable =
          find.descendant(of: editor, matching: find.byType(EditableText));
      const override =
          '[{"key":"f9","command":"fixture.action","when":"editorTextFocus"}]';
      await tester.enterText(editable, override);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(file.readAsStringSync(), override);

      await fromPalette(tableTitle);
      expect(table, findsOneWidget);
      expect(modal, findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      Finder fixtureRow(String key) => find.byKey(ValueKey<KeybindingTableRow>((
            command: 'fixture.action',
            label: 'AAA: Test',
            keybinding: key,
            when: 'editorTextFocus',
            user: true,
          )));
      for (var tick = 0;
          tick < 120 && fixtureRow('F9').evaluate().isEmpty;
          tick++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(fixtureRow('F9'), findsOneWidget);
      expect(fixtureRow('F10'), findsNothing);
      expect(tester.takeException(), isNull);
    }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
  }
}

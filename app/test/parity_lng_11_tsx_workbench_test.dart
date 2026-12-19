import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

enum _Mode {
  tsx,
  tsxBraces,
  jsx,
  astralTag,
  tagsDisabled,
  jsDoc,
  noReturns,
  docDisabled,
  multiTsx,
  multiJsx,
  multiReversed,
  moved,
  stale,
  multiDisabled
}

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  final modes = ValueVariant(_Mode.values.toSet());
  testWidgets('native JSX and JSDoc preserve editing behavior', (tester) async {
    final mode = modes.currentValue!;
    final docMode =
        const {_Mode.jsDoc, _Mode.noReturns, _Mode.docDisabled}.contains(mode);
    final multi = const {
      _Mode.multiTsx,
      _Mode.multiJsx,
      _Mode.multiReversed,
      _Mode.moved,
      _Mode.stale,
      _Mode.multiDisabled
    }.contains(mode);
    final reversed = mode == _Mode.multiReversed;
    final tag = mode == _Mode.astralTag ? '𐐀' : '';
    final jsx = mode == _Mode.jsx ||
        tag.isNotEmpty ||
        mode == _Mode.multiJsx ||
        reversed;
    final braces = mode == _Mode.tsxBraces;
    final lastTag = jsx ? 'Bar' : 'Foo';
    final original = multi
        ? 'const a = <Foo\nconst b = <$lastTag'
        : docMode
            ? '  /* */\n  export function add(left, right) { return left + right; }\n'
            : jsx
                ? 'export const element = /* 😀 */ <$tag'
                : 'function Card(p: { title: string; count?: number }) { return null; }\n'
                    'export const identity = <T,(x: T) => x;\n'
                    'export const name = <Ca />;\n'
                    'export const props = <Card title="ok" />;\n'
                    'export const candidate = <Card ti />;\n'
                    'export const element = /* 😀 */ <Card title="ok"';
    final scratch = Directory.systemTemp.createTempSync('alula-tsx-');
    final root = Directory(p.join(scratch.path, '标签😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(Directory parent, String name, String data) =>
        File(p.join(parent.path, name))..writeAsStringSync(data);
    String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    final file = write(
        root,
        docMode
            ? 'entry.js'
            : jsx
                ? 'entry.jsx'
                : 'entry.tsx',
        disk(original));
    write(root, 'tsconfig.json',
        '{"compilerOptions":{"jsx":"preserve","allowJs":true,"checkJs":true}}');
    write(
        profile,
        'settings.json',
        jsonEncode({
          'editor.quickSuggestions': false,
          'editor.wordBasedSuggestions': 'off',
          'editor.tabSize': 2,
          'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
          if (mode == _Mode.tagsDisabled) 'typescript.autoClosingTags': false,
          if (mode == _Mode.multiDisabled)
            'js/ts.autoClosingTags.enabled': false,
          if (braces)
            'typescript.preferences.jsxAttributeCompletionStyle': 'braces',
          if (mode == _Mode.noReturns)
            'js/ts.suggest.jsdoc.generateReturns': false,
          if (mode == _Mode.docDisabled)
            'javascript.suggest.completeJSDocs': false,
        }));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await deleteWatchedFixture(scratch, tester: tester);
    });

    const id = 436001;
    final store = SessionStore(path: p.join(profile.path, 'session.json'));
    void restoreEditor() => store.save({
          'v': 1,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': id,
              'docs': [
                {'id': id, 'path': file.path}
              ]
            },
          ],
        });
    restoreEditor();
    tester.view.physicalSize = const Size(1500, 1060);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CommandService commands;
    Future<void> start() => tester.pumpWidget(MaterialApp(
          home: WorkbenchPage(
            autoFolder: root.path,
            useDesktopStartupEditor: true,
            workspaceTrustStore: trust,
            onCommandServiceReady: (service) => commands = service,
            layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
            sessionStore: store,
            keybindingsStore:
                KeybindingsStore(path: p.join(profile.path, 'keys.json')),
            recentHistoryPath: p.join(profile.path, 'recent.json'),
          ),
        ));
    await start();

    Future<void> until(bool Function() condition, String reason) async {
      for (var pass = 0; !condition() && pass < 620; pass++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(condition(), isTrue, reason: reason);
    }

    Future<void> execute(String command) async {
      CommandExecutionStatus? status;
      final result = commands.execute(command).then((value) => status = value);
      await until(() => status != null, command);
      expect(await result, CommandExecutionStatus.executed);
    }

    final native = AlulaCore.load();
    await until(
      () =>
          native.typescript.status(id)?['alive'] == true &&
          native.typescript
              .trace(id)
              .toString()
              .contains('projectLoadingFinish'),
      'native service has loaded the project',
    );
    final input = find.byType(RustTextInputField);
    final editable = find
        .descendant(of: input.first, matching: find.byType(EditableText))
        .first;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    String text() => tester
        .widget<RustTextInputField>(input.first)
        .inputWindow
        .document
        .resync()
        .content;

    Future<void> place(String prefix, {bool last = false}) async {
      await tester.showKeyboard(editable);
      final value = controller().value;
      final index =
          last ? value.text.lastIndexOf(prefix) : value.text.indexOf(prefix);
      expect(index, isNonNegative, reason: prefix);
      tester.testTextInput.updateEditingValue(value.copyWith(
        selection: TextSelection.collapsed(offset: index + prefix.length),
      ));
      await tester.pump();
    }

    Future<void> type(String typed) async {
      final value = controller().value;
      final offset = value.selection.extentOffset;
      tester.testTextInput.updateEditingValue(value.copyWith(
        text: value.text.replaceRange(offset, offset, typed),
        selection: TextSelection.collapsed(offset: offset + typed.length),
      ));
      await tester.pump();
    }

    Future<void> nextPlaceholder() async {
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }

    Future<void> settleTypeServer() async {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 220)));
      await tester.pump(const Duration(milliseconds: 150));
    }

    if (multi) {
      await place(reversed ? '<Bar' : '<Foo');
      await execute(
          reversed ? 'editor.addCursorAbove' : 'editor.addCursorBelow');
      List<TextSelection> others() =>
          tester.widget<RustTextInputField>(input.first).additionalSelections;
      expect(others().single.extentOffset, reversed ? 14 : 29);
      await type('>');
      final typed = 'const a = <Foo>\nconst b = <$lastTag>';
      expect(text(), typed);
      expect(controller().selection.extentOffset, reversed ? 31 : 15);
      expect(others().single.extentOffset, reversed ? 15 : 31);
      if (mode == _Mode.stale) {
        await tester.pump(const Duration(milliseconds: 101));
        await type('x');
        await settleTypeServer();
        expect(text(), typed.replaceAll('>', '>x'));
        return;
      }
      if (mode == _Mode.multiDisabled) {
        await settleTypeServer();
        expect(text(), typed);
        return;
      }
      const closing = '</Foo>';
      final firstOnly = typed.replaceFirst('>', '>$closing');
      final bottom = 31 + closing.length;
      if (mode == _Mode.moved) {
        await execute('editor.cursorUndo');
        expect(others(), isEmpty);
        await place('<Foo>', last: true);
        expect(controller().selection.extentOffset, 31);
        await until(
            () => text() == firstOnly, 'only the original trigger closes');
        expect(controller().selection.extentOffset, 15);
      } else {
        await until(() => text() == typed.replaceAll('>', '>$closing'),
            'the last JSX response is inserted at both active positions');
        expect(controller().selection.extentOffset, reversed ? bottom : 15);
        expect(others().single.extentOffset, reversed ? 15 : bottom);
      }
      await execute('editor.undo');
      await until(
          () => text() == original, 'one undo restores both opening tags');
      expect(controller().selection.extentOffset, reversed ? 29 : 14);
      expect(others().single.extentOffset, reversed ? 14 : 29);
      await execute('editor.redo');
      final moved = mode == _Mode.moved;
      expect(text(), moved ? firstOnly : typed.replaceAll('>', '>$closing'));
      expect(controller().selection.extentOffset, reversed ? bottom : 15);
      expect(others().map((s) => s.extentOffset),
          moved ? <int>[] : [reversed ? 15 : bottom]);
      expect(file.readAsBytesSync(), utf8.encode(disk(original)));
      return;
    }

    if (docMode) {
      await place('/*');
      await type('*');
      final row = find.widgetWithText(ListTile, '/** */');
      final typed = original.replaceFirst('/* */', '/** */');
      await until(() => text() == typed, 'typed comment opener is committed');
      if (mode == _Mode.docDisabled) {
        await execute('editor.completion');
        expect(row, findsNothing);
        expect(text(), typed);
        return;
      }
      await until(() => row.evaluate().isNotEmpty,
          'asterisk triggers the native template');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(() => text().contains('@param {*} left'),
          'template has inferred JS parameters');
      final expected = typed.replaceFirst(
        '/** */',
        '/**\n   * \n   * @param {*} left \n   * @param {*} right \n'
            '${mode == _Mode.noReturns ? '' : '   * @returns \n'}   */',
      );
      expect(text(), expected);
      await until(
        () => controller().selection.textInside(controller().text) == '*',
        'first tab stop selects the inferred type',
      );
      await nextPlaceholder();
      expect(controller().selection.extentOffset,
          expected.indexOf('left \n') + 'left '.length);
      await nextPlaceholder();
      expect(controller().selection.textInside(controller().text), '*');
      await nextPlaceholder();
      expect(controller().selection.extentOffset,
          expected.indexOf('right \n') + 'right '.length);
      await nextPlaceholder();
      final afterParams = mode == _Mode.noReturns
          ? expected.indexOf('   * \n') + '   * '.length
          : expected.indexOf('@returns ') + '@returns '.length;
      expect(controller().selection.extentOffset, afterParams);
      if (mode != _Mode.noReturns) await nextPlaceholder();
      expect(controller().selection.extentOffset,
          expected.indexOf('   * \n') + '   * '.length);
      await execute('editor.undo');
      await until(() => text() == typed, 'one undo restores the typed comment');
      return;
    }

    if (mode == _Mode.tsx || braces) {
      await place('name = <Ca');
      await execute('editor.completion');
      final component = find.widgetWithText(ListTile, 'Card').hitTestable();
      await until(
          () => component.evaluate().isNotEmpty, 'native component name');
      await tester.tap(component);
      await until(
          () => text() == original.replaceFirst('name = <Ca', 'name = <Card'),
          'component completion inserts the native tag name');
      await execute('editor.undo');
      await until(() => text() == original, 'undo the tag name suggestion');
      await place('candidate = <Card ti');
      await execute('editor.completion');
      final property = find.widgetWithText(ListTile, 'title').hitTestable();
      await until(
          () => property.evaluate().isNotEmpty, 'native component attribute');
      await tester.tap(property);
      final attribute = braces ? 'title={}' : 'title=""';
      final completed = original.replaceFirst(
          'candidate = <Card ti', 'candidate = <Card $attribute');
      await until(() => property.evaluate().isEmpty, 'attribute picker closes');
      expect(text(), completed);
      final valueStart = completed.indexOf('candidate = <Card $attribute') +
          'candidate = <Card title='.length +
          1;
      expect(controller().selection.extentOffset, valueStart);
      await execute('editor.undo');
      await until(() => text() == original, 'undo the attribute suggestion');
      await place('<Card tit');
      await execute('editor.action.showHover');
      await until(
        () => find
            .textContaining('title: string', findRichText: true)
            .evaluate()
            .isNotEmpty,
        'hover reports the component property type',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    }
    final prefix = jsx ? '/* 😀 */ <$tag' : '/* 😀 */ <Card title="ok"';
    await place(prefix);
    await type('>');
    if (mode == _Mode.tagsDisabled) {
      await settleTypeServer();
      expect(text(), '$original>');
      return;
    }
    final closed = jsx ? '</$tag>' : '</Card>';
    final expected = '$original>$closed';
    await until(() => text() == expected, 'native JSX closing tag');
    expect(controller().selection.extentOffset, original.length + 1);

    if (mode == _Mode.tsx) {
      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(modifier);
      await until(
          () =>
              file.readAsBytesSync().length ==
              utf8.encode(disk(expected)).length,
          'explicit save commits the closed tag');
      expect(file.readAsBytesSync(), utf8.encode(disk(expected)));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      restoreEditor();
      await start();
      await until(() => input.evaluate().isNotEmpty, 'reopen saved JSX');
      expect(text(), expected);
      await place('<T,');
      await type('>');
      await settleTypeServer();
      expect(text(), expected.replaceFirst('<T,', '<T,>'));
    } else {
      await execute('editor.undo');
      await until(() => text() == original,
          'one undo removes the automatic closing tag and keypress');
      final change =
          commands.execute('workbench.action.editor.changeLanguageMode');
      final filter = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
      await until(() => filter.evaluate().isNotEmpty, 'language mode selector');
      await tester.enterText(filter, 'Plain Text');
      final plain = find.byKey(const ValueKey('qi-Plain Text')).hitTestable();
      await until(() => plain.evaluate().isNotEmpty, 'find Plain Text mode');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(await change, CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
      await place(prefix);
      await type('>');
      await settleTypeServer();
      expect(text(), '$original>');
    }
  }, variant: modes, skip: !runtime);
}

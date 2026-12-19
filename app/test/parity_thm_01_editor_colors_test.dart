import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/explorer_preview.dart';
import 'helpers/native_drag_drop.dart';

Finder key(String value) => find.byKey(ValueKey(value));

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets(
      'parity-thm-01 editor theme preserves split views and Rust document history',
      (tester) async {
    const original = 'alpha 😀 beta\nsecond\n';
    const dirty = 'alpha 😀 changed\nsecond\n';
    final originalDisk = original.replaceAll('\n', '\r\n');
    final dirtyDisk = dirty.replaceAll('\n', '\r\n');
    final directory = Directory.systemTemp.createTempSync('thm-editor-');
    String path(String name) => p.join(directory.path, name);
    final project = Directory(path('project'))..createSync();
    final sample = File(p.join(project.path, 'sample.txt'))
      ..writeAsStringSync(originalDisk);
    final other = File(p.join(project.path, 'other.txt'))
      ..writeAsStringSync('other editor\n');
    final settings = File(path('settings.json'));
    void setTheme(String id) => settings.writeAsStringSync(
          jsonEncode({'workbench.colorTheme': id}),
          flush: true,
        );
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 550));
      await tester.runAsync(() => directory.delete(recursive: true));
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    Future<void> waitFor(bool Function() test) async {
      for (var attempt = 0; attempt < 28; attempt++) {
        await tester.pump(const Duration(milliseconds: 75));
        if (test()) return;
        await tester.runAsync(() => Future<void>.delayed(
              const Duration(milliseconds: 50),
            ));
      }
      expect(test(), isTrue);
    }

    setTheme('Dark 2026');
    await tester.pumpWidget(AlulaApp(
      autoFolder: project.path,
      startupFile: sample.path,
      keybindingsStore: KeybindingsStore(path: path('keybindings.json')),
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      recentHistoryPath: path('recent.json'),
    ));
    final strip = key('editor-tab-strip-editor');
    Finder tabLabel(String name) => find.descendant(
          of: strip,
          matching: find.text(name),
        );
    await waitFor(() => tabLabel('sample.txt').evaluate().isNotEmpty);
    await openPinnedExplorerFile(
        tester, find.text(p.basename(other.path)).first);
    await waitFor(() => tabLabel('other.txt').evaluate().isNotEmpty);
    await tester.tap(tabLabel('sample.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.byMaterialTooltip('拆分编辑器'));
    await tester.pumpAndSettle();

    final originalGroup = key('editor-group-surface-editor');
    final splitGroup = key('editor-group-surface-editor-2');
    expect(originalGroup, findsOneWidget);
    expect(splitGroup, findsOneWidget);
    final areas = [originalGroup, splitGroup];
    final bounds = areas.map(tester.getRect).toList();

    final focusEditor = find.descendant(
      of: splitGroup,
      matching: find.byType(RustTextInputField),
    );
    final inputState = tester.state<RustTextInputFieldState>(focusEditor);
    final input = tester.widget<RustTextInputField>(focusEditor);
    final doc = input.inputWindow.document;
    expect(doc.readRange(0, maxLenUtf16: 256).text, original);
    inputState.requestFocus();
    await tester.pump();
    final selection = TextSelection(
      baseOffset: dirty.indexOf('changed'),
      extentOffset: dirty.indexOf('changed') + 'changed'.length,
    );
    tester.testTextInput.updateEditingValue(
      TextEditingValue(text: dirty, selection: selection),
    );
    await waitFor(() => doc.readRange(0, maxLenUtf16: 256).text == dirty);
    expect(doc.isDirty, isTrue);
    expect(sample.readAsStringSync(), originalDisk);
    final version = doc.version;

    void verifyEditorSurface(int background, int text, int selection) {
      for (final finder in areas) {
        expect(tester.widget<Container>(finder).color, Color(background));
      }
      expect(tester.widget<RustTextInputField>(focusEditor).style?.color,
          Color(text));
      final edit = tester.widget<EditableText>(find.descendant(
        of: focusEditor,
        matching: find.byType(EditableText),
      ));
      expect(edit.selectionColor, Color(selection));
    }

    BoxDecoration tabDecoration(String region, int id) {
      final finder = find.descendant(
        of: key('editor-tab-strip-$region'),
        matching: key('tab-$id'),
      );
      return tester.widget<Container>(finder).decoration! as BoxDecoration;
    }

    final id = doc.id;
    verifyEditorSurface(0xff121314, 0xffbbbebf, 0xdd276782);
    expect(tabDecoration('editor-2', id).color, const Color(0xff121314));
    expect((tabDecoration('editor-2', id).border as Border).top.color,
        const Color(0xff3994bc));

    setTheme('Light 2026');
    await waitFor(() =>
        WorkbenchColors.of(tester.element(splitGroup)).id == 'Light 2026');
    verifyEditorSurface(0xffffffff, 0xff202020, 0x400069cc);
    expect(tabDecoration('editor-2', id).color, Colors.white);
    expect((tabDecoration('editor-2', id).border as Border).top.color,
        Colors.black);
    final inactive = find.descendant(
      of: strip,
      matching: find.text('other.txt'),
    );
    expect(tester.widget<Text>(inactive).style?.color, const Color(0xffbbbbbb));
    expect(areas.map(tester.getRect), bounds);
    expect(
        tester.state<RustTextInputFieldState>(focusEditor), same(inputState));
    expect(
        tester.widget<RustTextInputField>(focusEditor).inputWindow.document.id,
        id);
    expect(doc.readRange(0, maxLenUtf16: 256).text, dirty);
    expect(doc.version, version);
    expect(doc.isDirty, isTrue);
    expect(inputState.editingValue.selection, selection);
    expect(tester.widget<RustTextInputField>(focusEditor).focusNode?.hasFocus,
        isTrue);
    expect(sample.readAsStringSync(), originalDisk);

    Future<void> ctrl(LogicalKeyboardKey letter) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(letter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await ctrl(LogicalKeyboardKey.keyZ);
    await waitFor(() => doc.readRange(0, maxLenUtf16: 256).text == original);
    await ctrl(LogicalKeyboardKey.keyY);
    await waitFor(() => doc.readRange(0, maxLenUtf16: 256).text == dirty);
    await ctrl(LogicalKeyboardKey.keyS);
    await waitFor(() => sample.readAsStringSync() == dirtyDisk && !doc.isDirty);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/editor/workspace_edit.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  testWidgets('SRC-10 commits, retries and undoes exact bytes across files',
      (tester) async {
    mockNativeDragDrop();
    final temp = Directory.systemTemp.createTempSync('alula-src10-commit-');
    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    final original = utf8.encode('\ufeffneedle\r\n😀\r\n');
    final replaced = utf8.encode('\ufeffEDIT\r\n😀\r\n');
    File fixture(String name) =>
        File(p.join(root.path, name))..writeAsBytesSync(original);
    final good = fixture('a-good.txt');
    final dirty = fixture('b-dirty.txt');
    final changed = fixture('c-conflict.txt');
    final readOnly = fixture('d-readonly.txt');
    final version = fixture('e-version.txt');
    final undoConflict = fixture('f-undo-conflict.txt');
    final external = utf8.encode('external\r\n');
    final laterExternal = utf8.encode('later external\r\n');
    final diskWithDirty = utf8.encode('\ufeffEDIT\r\n😀\r\nunsaved\r\n');

    void setReadOnly(bool value) {
      final result = Platform.isWindows
          ? Process.runSync('attrib', [value ? '+R' : '-R', readOnly.path])
          : Process.runSync('chmod', [value ? 'a-w' : 'u+w', readOnly.path]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    tester.view.physicalSize = const Size(1360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      setReadOnly(false);
      await flushLocalHistory(tester, temp);
      await tester.runAsync(() => temp.delete(recursive: true));
    });
    setReadOnly(true);

    late CommandService commands;
    var replaceDiskOnce = true;
    var editBufferOnce = true;
    var versionEdited = false;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        autoLsp: false,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        onCommandServiceReady: (value) => commands = value,
        beforeDocumentWrite: (path) async {
          if (path == changed.path && replaceDiskOnce) {
            replaceDiskOnce = false;
            changed.writeAsBytesSync(external);
          }
          if (path == version.path && editBufferOnce) {
            editBufferOnce = false;
            final dynamic state = tester.state(find.byType(WorkbenchPage));
            versionEdited = state.applyWorkspaceEdit(WorkspaceEdit([
              WorkspaceDocumentEdit(
                uri: localFileUri(version.path),
                edits: const [
                  WorkspaceTextEdit(
                    range: WorkspaceTextRange(
                      start: WorkspaceTextPosition(0, 0),
                      end: WorkspaceTextPosition(0, 0),
                    ),
                    newText: 'new version\n',
                  ),
                ],
              ),
            ])) as bool;
          }
        },
      ),
    ));

    Future<void> waitFor(bool Function() condition) async {
      for (var i = 0; i < 200 && !condition(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue);
    }

    final editor = find.byType(RustTextInputField);
    String editorText() =>
        tester.widget<RustTextInputField>(editor).inputWindow.text;
    Future<void> open(File file) async {
      await commands.execute('workbench.action.quickOpen',
          arguments: file.path);
      final row = find.byKey(ValueKey('qi-${p.basename(file.path)}'));
      await waitFor(() => row.evaluate().isNotEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await waitFor(() =>
          find.byKey(const ValueKey('quick-input')).evaluate().isEmpty &&
          editor.evaluate().isNotEmpty);
    }

    const dirtyBefore = 'needle\n😀\nunsaved\n';
    await tester.pump(const Duration(milliseconds: 600));
    await open(version);
    await open(dirty);
    await tester.enterText(
        find.descendant(of: editor, matching: find.byType(EditableText)),
        dirtyBefore);
    await tester.pumpAndSettle();
    expect(editorText(), dirtyBefore);

    final all = find.byKey(const ValueKey('search-replace-all'));
    final review = find.byKey(const ValueKey('search-replace-preview-dialog'));
    final undo = find.byKey(const ValueKey('search-replace-undo'));
    final retry = find.byKey(const ValueKey('search-replace-retry'));
    final details = find.byKey(const ValueKey('search-replace-details'));
    bool result(String message) => find.text(message).evaluate().isNotEmpty;
    await commands.execute('view.search');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('search-replace-toggle')));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('search-replace-input')), 'EDIT');
    await tester.enterText(
        find.byKey(const ValueKey('search-input')), 'needle');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await waitFor(() => tester.widget<IconButton>(all).onPressed != null);
    await tester.tap(all);
    await waitFor(() => review.evaluate().isNotEmpty);
    expect(dirty.readAsBytesSync(), original);
    await tester.tap(find.widgetWithText(FilledButton, '替换并保存'));
    await waitFor(
        () => result('已保存 3 · 失败 3 · 已撤销 0') && review.evaluate().isEmpty);
    expect(versionEdited, isTrue);
    expect(good.readAsBytesSync(), replaced);
    expect(dirty.readAsBytesSync(), diskWithDirty);
    expect(changed.readAsBytesSync(), external);
    expect(readOnly.readAsBytesSync(), original);
    expect(version.readAsBytesSync(), original);
    expect(undoConflict.readAsBytesSync(), replaced);
    expect(editorText(), 'EDIT\n😀\nunsaved\n');

    await tester.tap(details);
    await tester.pumpAndSettle();
    final report =
        tester.widget<SelectableText>(find.byType(SelectableText).last);
    expect(report.data, contains(changed.path));
    expect(report.data, contains(readOnly.path));
    expect(report.data, contains('文件缓冲在预览后已变化'));
    await tester.tap(find.text('关闭').last);
    await tester.pumpAndSettle();

    setReadOnly(false);
    await tester.tap(retry);
    await waitFor(() =>
        result('已保存 4 · 失败 2 · 已撤销 0') &&
        tester.widget<TextButton>(undo).onPressed != null);
    expect(readOnly.readAsBytesSync(), replaced);
    expect(changed.readAsBytesSync(), external);
    expect(version.readAsBytesSync(), original);

    undoConflict.writeAsBytesSync(laterExternal);
    await tester.tap(undo);
    await waitFor(() => result('已保存 1 · 失败 3 · 已撤销 3'));
    expect(good.readAsBytesSync(), original);
    expect(readOnly.readAsBytesSync(), original);
    expect(dirty.readAsBytesSync(), original);
    expect(editorText(), dirtyBefore);
    expect(undoConflict.readAsBytesSync(), laterExternal);
    expect(changed.readAsBytesSync(), external);
    expect(version.readAsBytesSync(), original);
  }, skip: !_hasRipgrep());
}

bool _hasRipgrep() {
  try {
    return Process.runSync('rg', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

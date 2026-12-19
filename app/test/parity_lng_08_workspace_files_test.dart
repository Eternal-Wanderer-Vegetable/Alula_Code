import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/editor/workspace_edit.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  testWidgets(
      'Ordered workspace resource edits preserve dirty buffers and undo',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-08-files-');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    tester.view.physicalSize = const Size(1700, 930);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    File file(String relative) => File(p.join(scratch.path, relative));
    File write(String relative, String text) => file(relative)
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    final source = write('left/dirty.rs', '😀old\n');
    final keep = write('right/keep.rs', 'keep\n');
    final ignoredSource = write('right/ignored.rs', 'ignored\n');
    final overwritten = write('right/overwrite.rs', 'before overwrite\n');
    final removed = write('right/remove.rs', 'remove\n');
    final moved = file('right/moved.rs');
    final added = file('right/sub/created.rs');
    final untouched = file('right/missing.rs');
    final workspace = write(
        'roots.code-workspace',
        jsonEncode({
          'folders': [
            {'path': 'left'},
            {'path': 'right'},
          ],
        }));
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': source.path},
            ],
          },
        ],
      });

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 650));
    final fields = find.byType(RustTextInputField);
    await tester.tap(fields);
    await tester.pump();
    final editor = tester.widget<RustTextInputField>(fields);
    final original = editor.inputWindow.document;
    const dirty = '😀old\n// unsaved draft\n';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: dirty,
      selection: TextSelection.collapsed(offset: 2),
    ));
    await tester.pumpAndSettle();
    expect(original.resync().content, dirty);
    final sourceVersion = original.version;

    final dynamic state = tester.state(find.byType(WorkbenchPage));
    String uri(File file) => workbenchFileUri(file.path);
    Map<String, Object?> create(File file,
            {Map<String, bool>? options, String? annotation}) =>
        {
          'kind': 'create',
          'uri': uri(file),
          if (options != null) 'options': options,
          if (annotation != null) 'annotationId': annotation,
        };
    Map<String, Object?> rename(File before, File after,
            {Map<String, bool>? options}) =>
        {
          'kind': 'rename',
          'oldUri': uri(before),
          'newUri': uri(after),
          if (options != null) 'options': options,
        };
    Map<String, Object?> delete(File file, {Map<String, bool>? options}) => {
          'kind': 'delete',
          'uri': uri(file),
          if (options != null) 'options': options,
        };
    Map<String, Object?> text(
            File file, int line, int start, int end, String value,
            {int? version}) =>
        {
          'textDocument': {'uri': uri(file), 'version': version},
          'edits': [
            {
              'range': {
                'start': {'line': line, 'character': start},
                'end': {'line': line, 'character': end},
              },
              'newText': value,
            },
          ],
        };
    WorkspaceEdit edit(List<Map<String, Object?>> changes) =>
        WorkspaceEdit.fromLspJson({
          'documentChanges': changes,
          'changeAnnotations': {
            'new': {
              'label': '新增工作区资源',
              'description': '生成一个 Rust 文件',
              'needsConfirmation': true,
            },
          },
        });
    final success = edit([
      create(added, annotation: 'new'),
      text(added, 0, 0, 0, 'fn created() {}\n'),
      rename(source, moved),
      text(moved, 0, 2, 5, 'new', version: sourceVersion),
      create(keep, options: {'ignoreIfExists': true}),
      rename(ignoredSource, keep, options: {'ignoreIfExists': true}),
      create(overwritten, options: {'overwrite': true, 'ignoreIfExists': true}),
      delete(removed),
      delete(untouched, options: {'ignoreIfNotExists': true}),
    ]);
    final dialog = find.byKey(const ValueKey('workspace-resource-edit-review'));
    Future<bool> submit(WorkspaceEdit value,
        {bool confirm = true, void Function()? intervening}) async {
      final pending = state.reviewWorkspaceEdit(value) as Future<bool>;
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      intervening?.call();
      await tester.tap(find.byKey(ValueKey(
        confirm
            ? 'workspace-resource-edit-apply'
            : 'workspace-resource-edit-cancel',
      )));
      await tester.pumpAndSettle();
      return pending;
    }

    expect(await submit(success, confirm: false), isFalse);
    expect(source.readAsStringSync(), '😀old\n');
    expect(original.resync().content, dirty);
    expect(added.existsSync(), isFalse);

    // Step three is invalid after both a file creation and an actual rename.
    expect(
        await submit(edit([
          create(added),
          rename(source, moved),
          text(moved, 90, 0, 0, 'invalid', version: sourceVersion),
        ])),
        isFalse);
    expect(find.textContaining('第 3 步未应用'), findsOneWidget);
    expect(source.readAsStringSync(), '😀old\n');
    expect(moved.existsSync(), isFalse);
    expect(added.parent.existsSync(), isFalse);
    expect(original.version, sourceVersion);
    expect(original.resync().content, dirty);

    expect(
        await submit(
          edit([create(added), rename(source, moved)]),
          intervening: () => moved.writeAsStringSync('external file\n'),
        ),
        isFalse);
    expect(added.existsSync(), isFalse);
    expect(moved.readAsStringSync(), 'external file\n');
    expect(original.resync().content, dirty);
    moved.deleteSync();

    expect(await submit(edit([create(added), delete(source)])), isFalse);
    expect(added.parent.existsSync(), isFalse);
    expect(source.readAsStringSync(), '😀old\n');
    expect(original.resync().content, dirty);

    final request = state.reviewWorkspaceEdit(success) as Future<bool>;
    await tester.pumpAndSettle();
    expect(find.textContaining('新增工作区资源'), findsOneWidget);
    expect(find.byKey(const ValueKey('workspace-resource-edit-step-0')),
        findsOneWidget);
    expect(added.existsSync(), isFalse);
    await tester
        .tap(find.byKey(const ValueKey('workspace-resource-edit-apply')));
    await tester.pumpAndSettle();
    expect(await request, isTrue);
    expect(source.existsSync(), isFalse);
    expect(moved.readAsStringSync(), '😀old\n');
    expect(original.resync().content, '😀new\n// unsaved draft\n');
    expect(added.readAsStringSync(), '');
    expect(find.text('created.rs •'), findsOneWidget);
    expect(find.byKey(const ValueKey('tab-12')), findsOneWidget);
    Finder tree(File file) => find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<(String, String)> &&
              nativeTestPath(key.value.$2) == nativeTestPath(file.path);
        });
    if (tree(moved).evaluate().isEmpty) {
      final root = find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            key.value.startsWith('workspace-root:') &&
            nativeTestPath(key.value.substring('workspace-root:'.length)) ==
                nativeTestPath(moved.parent.path);
      });
      await tester.tap(root);
      await tester.pumpAndSettle();
    }
    expect(tree(moved), findsOneWidget);
    expect(tree(source), findsNothing);
    expect(keep.readAsStringSync(), 'keep\n');
    expect(ignoredSource.readAsStringSync(), 'ignored\n');
    expect(overwritten.readAsStringSync(), '');
    expect(removed.existsSync(), isFalse);

    Future<void> history({bool redo = false}) async {
      final active = tester.widget<EditableText>(find.descendant(
        of: fields,
        matching: find.byType(EditableText),
      ));
      active.focusNode.requestFocus();
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (redo) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      if (redo) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await history();
    expect(source.readAsStringSync(), '😀old\n');
    expect(moved.existsSync(), isFalse);
    expect(added.parent.existsSync(), isFalse);
    expect(overwritten.readAsStringSync(), 'before overwrite\n');
    expect(removed.readAsStringSync(), 'remove\n');
    expect(original.resync().content, dirty);
    expect(find.byKey(const ValueKey('tab-12')), findsOneWidget);

    await history(redo: true);
    expect(source.existsSync(), isFalse);
    expect(moved.readAsStringSync(), '😀old\n');
    expect(added.existsSync(), isTrue);
    expect(original.resync().content, '😀new\n// unsaved draft\n');
    expect(removed.existsSync(), isFalse);
  });
}

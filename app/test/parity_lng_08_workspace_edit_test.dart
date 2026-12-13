import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/editor/workspace_edit.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

Map<String, Object?> _textEdit(
  int start,
  int end,
  String text, {
  String? annotation,
}) =>
    {
      'range': {
        'start': {'line': 0, 'character': start},
        'end': {'line': 0, 'character': end},
      },
      'newText': text,
      if (annotation != null) 'annotationId': annotation,
    };

Map<String, Object?> _document(
  String uri,
  int? version,
  List<Map<String, Object?>> edits,
) =>
    {
      'textDocument': {'uri': uri, 'version': version},
      'edits': edits,
    };

List<int> _utf16Le(String text) => [
      0xff,
      0xfe,
      for (final unit in text.codeUnits) ...[unit & 0xff, unit >> 8],
    ];

void main() {
  setUp(mockNativeDragDrop);

  test('WorkspaceEdit honors documentChanges and validates annotations', () {
    const uri = 'file:///workspace/target.rs';
    final annotated = _textEdit(2, 4, 'use', annotation: 'confirm');
    final parsed = WorkspaceEdit.fromLspJson({
      'changes': {
        'file:///unused.rs': [_textEdit(0, 0, 'unused')],
      },
      'documentChanges': [
        _document(uri, 7, [annotated]),
      ],
      'changeAnnotations': {
        'confirm': {
          'label': 'Rename usage',
          'description': 'Generated file',
          'needsConfirmation': true,
        },
      },
    });
    final document = parsed.documents.single;
    expect(document.uri, uri);
    expect(document.version, 7);
    final annotation = document.edits.single.annotation!;
    expect(annotation.id, 'confirm');
    expect(annotation.label, 'Rename usage');
    expect(annotation.description, 'Generated file');
    expect(annotation.needsConfirmation, isTrue);
    expect(
      () => WorkspaceEdit.fromLspJson({
        'documentChanges': [
          _document(uri, 7, [annotated])
        ],
      }),
      throwsA(isA<WorkspaceEditException>()),
    );
    expect(
      () => WorkspaceEdit.fromLspJson({
        'documentChanges': [
          {'kind': 'delete', 'uri': uri},
        ],
      }),
      throwsA(isA<WorkspaceEditException>()),
    );
  });

  testWidgets(
      'WorkspaceEdit previews cross-root text atomically and preserves disk encoding',
      (tester) async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-lng-08-workspace');
    tester.view.physicalSize = const Size(1680, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    File write(String relative, List<int> bytes) =>
        File(p.join(scratch.path, relative))
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes);
    const leftDiskText = '😀old\r\nbase\r\n';
    const rightDiskText = '🧪cold\r\nline\r\n';
    final leftBytes = [0xef, 0xbb, 0xbf, ...utf8.encode(leftDiskText)];
    final rightBytes = _utf16Le(rightDiskText);
    final left = write('left/dirty.rs', leftBytes);
    final right = write('right/unopened.rs', rightBytes);
    final skipped = write('right/skipped.rs', utf8.encode('skip\n'));
    final readonly = write('right/readonly.rs', utf8.encode('locked\n'));
    ProcessResult makeReadonly(bool value) => Platform.isWindows
        ? Process.runSync('attrib.exe', [value ? '+R' : '-R', readonly.path])
        : Process.runSync('chmod', [value ? 'a-w' : 'u+w', readonly.path]);
    expect(makeReadonly(true).exitCode, 0);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      if (readonly.existsSync()) makeReadonly(false);
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final workspace = write(
        'two.code-workspace',
        utf8.encode(jsonEncode({
          'folders': [
            {'path': 'left'},
            {'path': 'right'},
          ],
        })));
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final layout = LayoutStore(path: p.join(profile.path, 'layout.json'))
      ..save(defaultLayout()..splitLeaf('editor', 'editor-2', Axis.horizontal));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          for (final region in ['editor', 'editor-2'])
            {
              'region': region,
              'active': 2,
              'docs': [
                {'id': 2, 'path': left.path},
              ],
            },
        ],
      });
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: layout,
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 620));
    Finder editor(String region) => find.descendant(
          of: find.byKey(ValueKey('editor-body-drop-$region')),
          matching: find.byType(RustTextInputField),
        );
    RustTextInputField field(String region) => tester.widget(editor(region));
    EditableText input(String region) => tester.widget(
          find.descendant(
              of: editor(region), matching: find.byType(EditableText)),
        );
    const primary = 'editor';
    const other = 'editor-2';
    expect(field(primary).inputWindow.document.id,
        field(other).inputWindow.document.id);
    expect(field(primary).inputWindow.text, '😀old\nbase\n');
    await tester.tap(editor(primary));
    await tester.pump();
    const dirty = '😀old\nbase\n// user draft\n';
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: dirty,
      selection: TextSelection.collapsed(offset: 2),
    ));
    await tester.pumpAndSettle();
    expect(field(primary).inputWindow.document.resync().content, dirty);
    expect(field(other).inputWindow.document.resync().content, dirty);
    expect(left.readAsBytesSync(), leftBytes);

    final dynamic state = tester.state(find.byType(WorkbenchPage));
    Finder reviewItem(String key) =>
        find.byKey(ValueKey('workbench-bulk-edit-preview-$key'));
    final editable = field(primary).inputWindow.document;
    final leftUri = workbenchFileUri(left.path);
    final rightUri = workbenchFileUri(right.path);
    final skippedUri = workbenchFileUri(skipped.path);
    final readonlyUri = workbenchFileUri(readonly.path);
    WorkspaceEdit edit(List<Map<String, Object?>> documents) =>
        WorkspaceEdit.fromLspJson({
          'documentChanges': documents,
          'changeAnnotations': {
            'confirm': {
              'label': 'Generated text',
              'description': 'Confirm the unopened file change',
              'needsConfirmation': true,
            },
          },
        });
    Map<String, Object?> leftChange(List<Map<String, Object?>> edits,
            {int? version}) =>
        _document(leftUri, version ?? editable.version, edits);
    Future<bool> review(WorkspaceEdit value) =>
        state.reviewWorkspaceEdit(value) as Future<bool>;

    Future<void> reject(WorkspaceEdit value,
        {void Function()? changeAfterReview}) async {
      final rejected = review(value);
      await tester.pumpAndSettle();
      expect(reviewItem('dialog'), findsOneWidget);
      changeAfterReview?.call();
      await tester.tap(reviewItem('apply'));
      await tester.pumpAndSettle();
      expect(reviewItem('error'), findsOneWidget);
      expect(editable.resync().content, dirty);
      expect(left.readAsBytesSync(), leftBytes);
      expect(find.text('unopened.rs •'), findsNothing);
      await tester.tap(reviewItem('discard'));
      await tester.pumpAndSettle();
      expect(await rejected, isFalse);
    }

    await reject(edit([
      leftChange([_textEdit(2, 5, 'new'), _textEdit(3, 5, 'overlap')]),
      _document(rightUri, null, [_textEdit(2, 6, 'warm')]),
    ]));
    await reject(edit([
      leftChange([_textEdit(2, 5, 'new')], version: editable.version + 1),
      _document(rightUri, null, [_textEdit(2, 6, 'warm')]),
    ]));
    await reject(edit([
      leftChange([_textEdit(2, 5, 'new')]),
      _document(readonlyUri, null, [_textEdit(0, 6, 'unlock')]),
    ]));
    await reject(edit([
      leftChange([_textEdit(2, 5, 'new')]),
      _document(rightUri, 1, [_textEdit(2, 6, 'warm')]),
    ]));
    final changedDisk = _utf16Le('🧪external\r\nline\r\n');
    await reject(
      edit([
        leftChange([_textEdit(2, 5, 'new')]),
        _document(rightUri, null, [_textEdit(2, 6, 'warm')]),
      ]),
      changeAfterReview: () => right.writeAsBytesSync(changedDisk),
    );
    expect(right.readAsBytesSync(), changedDisk);
    right.writeAsBytesSync(rightBytes);

    final cancelled = review(edit([
      leftChange([_textEdit(2, 5, 'new')]),
      _document(rightUri, null, [_textEdit(2, 6, 'warm')]),
    ]));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(await cancelled, isFalse);
    expect(editable.resync().content, dirty);
    expect(right.readAsBytesSync(), rightBytes);

    final request = edit([
      leftChange([_textEdit(2, 5, 'new')]),
      _document(
          rightUri, null, [_textEdit(2, 6, 'warm', annotation: 'confirm')]),
      _document(skippedUri, null,
          [_textEdit(0, 4, 'ignored', annotation: 'confirm')]),
    ]);
    expect(state.applyWorkspaceEdit(request), isFalse);
    final applied = review(request);
    await tester.pumpAndSettle();
    await tester.tap(reviewItem('resource-1'));
    await tester.pumpAndSettle();
    final check = reviewItem('edit-checkbox-1-0');
    expect(tester.widget<CheckboxListTile>(check).value, isFalse);
    expect(find.textContaining('Generated text（需确认）'), findsOneWidget);
    expect(find.textContaining('Confirm the unopened file change'),
        findsOneWidget);
    await tester.tap(check);
    await tester.pumpAndSettle();
    await tester.tap(reviewItem('preview'));
    await tester.pumpAndSettle();
    expect(
        find.byKey(
            const ValueKey('workbench-bulk-edit-preview-multidiff-dialog')),
        findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(reviewItem('apply'));
    await tester.pumpAndSettle();
    expect(await applied, isTrue);
    const edited = '😀new\nbase\n// user draft\n';
    expect(field(primary).inputWindow.text, edited);
    expect(field(other).inputWindow.text, edited);
    expect(left.readAsBytesSync(), leftBytes);
    expect(right.readAsBytesSync(), rightBytes);
    expect(skipped.readAsStringSync(), 'skip\n');
    expect(readonly.readAsStringSync(), 'locked\n');
    stdout.writeln(jsonEncode({
      'leftBefore': base64.encode(leftBytes),
      'leftAfterApply': base64.encode(left.readAsBytesSync()),
      'rightBefore': base64.encode(rightBytes),
      'rightAfterApply': base64.encode(right.readAsBytesSync()),
    }));

    Future<void> chord(LogicalKeyboardKey key, {bool shift = false}) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    input(primary).focusNode.requestFocus();
    await tester.pumpAndSettle();
    await chord(LogicalKeyboardKey.keyZ);
    expect(field(primary).inputWindow.text, dirty);
    expect(field(other).inputWindow.text, dirty);
    await chord(LogicalKeyboardKey.keyZ, shift: true);
    expect(field(primary).inputWindow.text, edited);
    expect(field(other).inputWindow.text, edited);

    await tester.tap(find.text('unopened.rs •'));
    await tester.pumpAndSettle();
    expect(field(primary).inputWindow.text, '🧪warm\nline\n');
    input(primary).focusNode.requestFocus();
    await tester.pumpAndSettle();
    await chord(LogicalKeyboardKey.keyZ);
    expect(field(primary).inputWindow.text, '🧪cold\nline\n');
    await chord(LogicalKeyboardKey.keyZ, shift: true);
    expect(field(primary).inputWindow.text, '🧪warm\nline\n');
    await chord(LogicalKeyboardKey.keyS);
    for (var attempt = 0;
        attempt < 40 && right.readAsBytesSync()[6] != 0x77;
        attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(right.readAsBytesSync(), _utf16Le('🧪warm\r\nline\r\n'));
    expect(left.readAsBytesSync(), leftBytes);
    stdout.writeln(
        jsonEncode({'rightAfterSave': base64.encode(right.readAsBytesSync())}));
  });
}

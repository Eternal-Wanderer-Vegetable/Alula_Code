import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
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

const _source = '''pub mod branch;
pub trait Shape { fn area(&self)->u32; }
pub struct Circle;
impl Shape for Circle { fn area(&self)->u32 { branch::answer() } }
#[test]
fn works() { assert_eq!(Circle.area(),42); }
''';

// Keep the ordinary suite offline. Pass --dart-define=ALULA_REAL_RA=true
// to fetch documentChanges through the same native rename client as F2.
const _live = bool.fromEnvironment('ALULA_REAL_RA');

Future<WorkspaceEdit> _moduleRename(
  AlulaDoc doc,
  Directory root,
  File lib,
  File old,
  File moved,
) async {
  // Captured by tools/vscode-parity/p08-ra-ffi.py with rust-analyzer 1.97.1.
  final captured = {
    'documentChanges': [
      {
        'textDocument': {
          'uri': workbenchFileUri(lib.path),
          'version': doc.version
        },
        'edits': [
          for (final (line, start) in [(0, 8), (3, 46)])
            {
              'range': {
                'start': {'line': line, 'character': start},
                'end': {'line': line, 'character': start + 6},
              },
              'newText': 'renamed',
            }
        ],
      },
      {
        'kind': 'rename',
        'oldUri': workbenchFileUri(old.path),
        'newUri': workbenchFileUri(moved.path),
      }
    ],
  };
  if (!_live) return WorkspaceEdit.fromLspJson(captured);
  final lsp = doc.core.lsp;
  lsp.start(doc.id, root.path, ['rust-analyzer']);
  try {
    final elapsed = Stopwatch()..start();
    while (lsp.workspaceStatus(root.path).state != 'ready') {
      if (elapsed.elapsed.inSeconds > 12) {
        fail('rust-analyzer startup timed out');
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(lsp.attachRunning(doc.id, root.path), isTrue);
    lsp.setUri(doc.id, workbenchFileUri(lib.path));
    lsp.didOpen(doc.id);
    while (elapsed.elapsed.inSeconds < 45) {
      try {
        final reply = await lsp.renameSymbol(doc.id, 9, 'renamed');
        final payload = reply?['edit'] as Map<String, Object?>?;
        if (payload != null) {
          final edit = WorkspaceEdit.fromLspJson(payload);
          if (edit.hasResourceChanges) {
            final changes = edit.orderedChanges;
            expect(changes, hasLength(2));
            final text = changes.first as WorkspaceDocumentEdit;
            final move = changes.last as WorkspaceResourceEdit;
            expect(Uri.parse(text.uri), Uri.parse(workbenchFileUri(lib.path)));
            expect(text.version, doc.version);
            expect(
                text.edits.map((e) => (
                      e.range.start.line,
                      e.range.start.character,
                      e.range.end.line,
                      e.range.end.character,
                      e.newText
                    )),
                [
                  (0, 8, 0, 14, 'renamed'),
                  (3, 46, 3, 52, 'renamed'),
                ]);
            expect(move.operation, WorkspaceResourceOperation.rename);
            expect(Uri.parse(move.uri), Uri.parse(workbenchFileUri(old.path)));
            expect(Uri.parse(move.newUri!),
                Uri.parse(workbenchFileUri(moved.path)));
            return edit;
          }
        }
      } on AlulaException catch (error) {
        if (error.code != 'RenameFailed' ||
            !error.detail.contains('No references found at position')) {
          rethrow;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    fail('rust-analyzer never returned a module rename');
  } finally {
    lsp.shutdownWorkspace(root.path);
    if (Platform.isWindows) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }
}

void main() {
  setUp(mockNativeDragDrop);
  for (final race in [true, false]) {
    testWidgets('Rust module rename (live=$_live, concurrent view=$race)',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-module-');
      final workspace = Directory(p.join(scratch.path, 'crate'))..createSync();
      final src = Directory(p.join(workspace.path, 'src'))..createSync();
      File(p.join(workspace.path, 'Cargo.toml')).writeAsStringSync(
          '[package]\nname="p08_563"\nversion="0.1.0"\nedition="2021"\n');
      final lib = File(p.join(src.path, 'lib.rs'))..writeAsStringSync(_source);
      final old = File(p.join(src.path, 'branch.rs'))
        ..writeAsStringSync('pub fn answer() -> u32 { 42 }\n');
      final moved = File(p.join(src.path, 'renamed.rs'));
      final moduleBytes = old.readAsBytesSync();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(scratch));
      });
      tester.view.physicalSize = const Size(1650, 940);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = SessionStore(path: p.join(scratch.path, 'session.json'))
        ..save({
          'v': 1,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 12,
              'docs': [
                {'id': 12, 'path': lib.path},
              ],
            },
          ],
        });
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: WorkbenchPage(
          autoFolder: workspace.path,
          layoutStore: LayoutStore(path: p.join(scratch.path, 'layout.json')),
          sessionStore: session,
          keybindingsStore:
              KeybindingsStore(path: p.join(scratch.path, 'keys.json')),
          recentHistoryPath: p.join(scratch.path, 'recent.json'),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 650));
      final fields = find.byType(RustTextInputField);
      final doc =
          tester.widget<RustTextInputField>(fields).inputWindow.document;
      final dynamic state = tester.state(find.byType(WorkbenchPage));
      final edit = (await tester.runAsync(
        () => _moduleRename(doc, workspace, lib, old, moved),
      ))!;
      final priorVersion = doc.version;
      const typed = '// 💡\r\n';
      var transaction = 0;
      var writtenVersion = 0;
      var observedMove = false;
      state.debugAfterResourceCommit = (int id) {
        transaction = id;
        observedMove = !old.existsSync() && moved.existsSync();
        if (!race) return;
        final other = doc.core.retainDocumentView(doc.id);
        try {
          writtenVersion = other.apply([const TextOp.insert(0, typed)]);
        } finally {
          other.close();
        }
      };
      Future<bool> confirm(
          {bool apply = true, void Function()? intervene}) async {
        final pending =
            state.reviewWorkspaceEdit(edit, linkedUndo: true) as Future<bool>;
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('workspace-resource-edit-review')),
            findsOneWidget);
        expect(find.textContaining('lib.rs（2 项）'), findsOneWidget);
        expect(find.textContaining('renamed.rs'), findsOneWidget);
        intervene?.call();
        await tester.tap(find.byKey(ValueKey(
          apply
              ? 'workspace-resource-edit-apply'
              : 'workspace-resource-edit-cancel',
        )));
        await tester.pumpAndSettle();
        return pending;
      }

      void check(String text, {bool renamed = false}) {
        final window = tester.widget<RustTextInputField>(fields).inputWindow;
        expect(window.text, text);
        expect(window.version, doc.version);
        expect(doc.resync().content, text);
        expect(window.version, doc.version);
        expect(lib.readAsBytesSync(), utf8.encode(_source));
        expect((renamed ? moved : old).readAsBytesSync(), moduleBytes);
        expect((renamed ? old : moved).existsSync(), isFalse);
        expect(
            workspace.listSync().where(
                (e) => p.basename(e.path).startsWith('.alula-resource-edit-')),
            isEmpty);
      }

      expect(await confirm(apply: false), isFalse);
      check(_source);
      expect(
          await confirm(intervene: () => moved.writeAsStringSync('external')),
          isFalse);
      expect(moved.readAsStringSync(), 'external');
      moved.deleteSync();
      expect(transaction, 0);
      check(_source);

      expect(await confirm(), !race);
      expect(observedMove, isTrue);
      expect(transaction, greaterThan(0));
      if (race) {
        expect(writtenVersion, greaterThan(priorVersion));
        expect(doc.version, writtenVersion);
        check('$typed$_source');
        expect(find.textContaining('文档版本已变化'), findsOneWidget);
        expect(find.text('lib.rs •'), findsOneWidget);
        expect(
            () => doc.core.workspace
                .resourceEditAction(transaction, ResourceEditAction.commit),
            throwsA(isA<AlulaException>()
                .having((e) => e.code, 'code', 'UnknownResourceEdit')));
        return;
      }

      Future<void> history({bool redo = false}) async {
        tester
            .widget<EditableText>(find.descendant(
                of: fields, matching: find.byType(EditableText)))
            .focusNode
            .requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        if (redo) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
        if (redo) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pumpAndSettle();
      }

      final renamed = _source.replaceAll('branch', 'renamed');
      check(renamed, renamed: true);
      await history();
      check(_source);
      await history(redo: true);
      check(renamed, renamed: true);
    });
  }
}

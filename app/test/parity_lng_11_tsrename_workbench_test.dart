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

const _caller = 'import { count as current } from "@old/math";\n';
const _draft = '$_caller/* 😀 */ const draft = current;\n';
const _declaration = '/** API. */\nexport const count = 4;\n';
const _relative = 'import { count } from "../src/math";\nconsole.log(count);\n';
const _barrel = 'export { count } from "./math";\n';

enum _Mode { symbol, prompt, always, never, closedWorkspace }

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  final modes = ValueVariant(_Mode.values.toSet());
  testWidgets('native TS rename and file move preserve previews and history',
      (tester) async {
    final mode = modes.currentValue!;
    final extension = mode == _Mode.always ? 'js' : 'ts';
    final scratch = Directory.systemTemp.createTempSync('alula-tsrename-');
    final root = Directory(p.join(scratch.path, '项目😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File fixture(String path) =>
        File(p.joinAll([root.path, ...path.split('/')]));
    File write(File file, String text) {
      file.parent.createSync(recursive: true);
      return file..writeAsStringSync(text);
    }

    String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    write(fixture('tsconfig.json'),
        '{"compilerOptions":{"allowJs":true,"module":"Preserve","moduleResolution":"Bundler","paths":{"@old/*":["./src/*"],"@new/*":["./new/*"]},"strict":true},"exclude":["excluded"]}');
    final declaration =
        write(fixture('src/math.$extension'), disk(_declaration));
    final caller = write(fixture('consumer/main.$extension'), disk(_caller));
    final relative =
        write(fixture('consumer/other.$extension'), disk(_relative));
    final barrel = write(fixture('src/index.$extension'), disk(_barrel));
    final excluded =
        write(fixture('excluded/omit.$extension'), disk(_relative));
    final moved = fixture('new/math.$extension');
    moved.parent.createSync();
    write(
        File(p.join(profile.path, 'settings.json')),
        jsonEncode({
          'editor.quickSuggestions': false,
          'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
          'js/ts.updateImportsOnFileMove.enabled': switch (mode) {
            _Mode.symbol => 'prompt',
            _Mode.closedWorkspace => 'always',
            _ => mode.name,
          },
        }));

    const callerId = 434001;
    const declarationId = 434002;
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': callerId,
            'docs': [
              if (mode != _Mode.closedWorkspace)
                {'id': callerId, 'path': caller.path},
              if (mode == _Mode.symbol)
                {'id': declarationId, 'path': declaration.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1500, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    Future<void> until(bool Function() condition, String reason) async {
      for (var attempt = 0; !condition() && attempt < 550; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(condition(), isTrue, reason: reason);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? status;
      final future = commands.execute(id).then((value) => status = value);
      await until(() => status != null, id);
      expect(await future, CommandExecutionStatus.executed, reason: id);
    }

    final core = AlulaCore.load();
    final editor = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    EditableText input() => tester.widget<EditableText>(editable);
    AlulaDoc active() =>
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    Finder row(FileSystemEntity file) =>
        find.byKey(ValueKey('explorer-node:${file.path}'));
    final preview =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-dialog'));
    final apply =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
    final close =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-close'));
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    Future<void> shortcut(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }

    if (mode == _Mode.closedWorkspace) {
      await until(
        () =>
            row(declaration.parent).evaluate().isNotEmpty &&
            row(moved.parent).evaluate().isNotEmpty,
        'Explorer roots settle without a JS or TS editor',
      );
      expect(core.typescript.status(callerId), isNull);
      final movedFile = fixture('new/src/math.ts');
      await tester.tap(row(declaration.parent));
      final explorer = find.byKey(const ValueKey('explorer-tree-focus'));
      final focus = tester.widget<Focus>(explorer).focusNode!;
      focus.requestFocus();
      await tester.pump();
      await shortcut(LogicalKeyboardKey.keyX);
      await tester.tap(row(moved.parent));
      focus.requestFocus();
      await tester.pump();
      await shortcut(LogicalKeyboardKey.keyV);
      await until(movedFile.existsSync,
          'move a directory through a transient project document');
      expect(declaration.existsSync(), isFalse);
      await execute(saveAllEditorsCommandId);
      final expected = disk(_caller.replaceFirst('@old/math', '@new/src/math'));
      expect(caller.readAsBytesSync(), utf8.encode(expected));
      expect(fixture('new/src/index.ts').readAsBytesSync(),
          utf8.encode(disk(_barrel)));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      return;
    }

    await until(
        () =>
            core.typescript.status(callerId)?['alive'] == true &&
            active().id == callerId,
        'native JS/TS service attached');
    final buffer = active();
    String draftText() => buffer.resync().content;
    await tester.showKeyboard(editable);
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: _draft,
      selection: TextSelection.collapsed(offset: _draft.length),
    ));
    await until(() => draftText() == _draft, 'preserve an unsaved caller');

    if (mode == _Mode.symbol) {
      await tester.tap(find.text('math.ts').first);
      await until(
          () =>
              active().id == declarationId &&
              commands.isEnabled('editor.action.rename'),
          'activate declaration');
      await tester.showKeyboard(editable);
      final value = input().controller.value;
      tester.testTextInput.updateEditingValue(value.copyWith(
        selection:
            TextSelection.collapsed(offset: value.text.indexOf('count') + 2),
      ));
      await tester.pump();
      final first = commands.execute('editor.action.rename');
      final renameInput = find.widgetWithText(TextField, '重命名符号');
      await until(
          () => renameInput.evaluate().isNotEmpty, 'symbol rename name prompt');
      expect(
          tester
              .widget<TextField>(renameInput)
              .controller!
              .selection
              .textInside(
                  tester.widget<TextField>(renameInput).controller!.text),
          'count');
      await tester.enterText(renameInput, 'total');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(
          () => preview.evaluate().isNotEmpty, 'cross-file symbol preview');
      expect(
          find.descendant(
              of: preview, matching: find.textContaining('omit.ts')),
          findsNothing);
      await tester.tap(apply);
      await until(
          () => draftText() == _draft.replaceFirst('count as', 'total as'),
          'unsaved alias use remains while its import follows the symbol');
      expect(await first, CommandExecutionStatus.executed);
      expect(declaration.readAsBytesSync(), utf8.encode(disk(_declaration)));
      expect(caller.readAsBytesSync(), utf8.encode(disk(_caller)));
      await execute('editor.undo');
      await until(() => draftText() == _draft, 'restore linked symbol edits');
    } else {
      await until(
          () =>
              row(declaration.parent).evaluate().isNotEmpty &&
              row(moved.parent).evaluate().isNotEmpty,
          'Explorer roots settle');
      await tester.tap(row(declaration.parent));
      await until(
          () => row(declaration).evaluate().isNotEmpty, 'show the move source');
      final treeFocus = tester
          .widget<Focus>(
            find.byKey(const ValueKey('explorer-tree-focus')),
          )
          .focusNode!;
      Future<void> move() async {
        await tester.tap(row(declaration));
        treeFocus.requestFocus();
        await tester.pump();
        await shortcut(LogicalKeyboardKey.keyX);
        await tester.tap(row(moved.parent));
        treeFocus.requestFocus();
        await tester.pump();
        await shortcut(LogicalKeyboardKey.keyV);
      }

      if (mode == _Mode.prompt) {
        await move();
        await until(() => preview.evaluate().isNotEmpty,
            'preview path edits before moving');
        expect(declaration.existsSync(), isTrue);
        expect(moved.existsSync(), isFalse);
        expect(
            find.descendant(
                of: preview, matching: find.textContaining('omit.ts')),
            findsNothing);
        // Replacing a cold file after the snapshot disables the whole transaction.
        relative.writeAsStringSync(disk('$_relative// concurrent disk edit\n'));
        await tester.tap(apply);
        await until(() => find.textContaining('工作区编辑未应用').evaluate().isNotEmpty,
            'concurrent disk edit blocks all changes');
        expect(moved.existsSync(), isFalse);
        expect(draftText(), _draft);
        await tester.tap(close);
        await until(() => preview.evaluate().isEmpty, 'cancel the transaction');
        relative.writeAsStringSync(disk(_relative));
      }

      await move();
      if (mode == _Mode.prompt) {
        await until(() => preview.evaluate().isNotEmpty, 'reopen the preview');
        await tester.tap(apply);
      }
      await until(moved.existsSync, 'file is relocated');
      expect(declaration.existsSync(), isFalse);
      expect(moved.readAsBytesSync(), utf8.encode(disk(_declaration)));
      expect(excluded.readAsBytesSync(), utf8.encode(disk(_relative)));
      if (mode == _Mode.never) {
        expect(draftText(), _draft);
      } else {
        final updatedDraft = _draft.replaceFirst('@old/math', '@new/math');
        await until(
            () => draftText() == updatedDraft, 'update the unsaved caller');
        if (mode == _Mode.prompt) {
          await execute(saveAllEditorsCommandId);
          await until(
              () => listEquals(
                  caller.readAsBytesSync(), utf8.encode(disk(updatedDraft))),
              'saved caller preserves BOM and CRLF');
          expect(
              relative.readAsBytesSync(),
              utf8.encode(
                  disk(_relative.replaceFirst('../src/math', '../new/math'))));
          expect(barrel.readAsBytesSync(),
              utf8.encode(disk(_barrel.replaceFirst('./math', '../new/math'))));
          expect(excluded.readAsBytesSync(), utf8.encode(disk(_relative)));
        } else {
          treeFocus.requestFocus();
          await tester.pump();
          declaration.writeAsStringSync('export const collision = 9;\n');
          await shortcut(LogicalKeyboardKey.keyZ);
          await until(
            () => find.textContaining('无法恢复工作区文件编辑').evaluate().isNotEmpty,
            'an undo collision preserves both files',
          );
          expect(
              declaration.readAsStringSync(), 'export const collision = 9;\n');
          expect(moved.existsSync(), isTrue);
          expect(draftText(), updatedDraft);
          declaration.deleteSync();
          await shortcut(LogicalKeyboardKey.keyZ);
          await until(() => declaration.existsSync() && draftText() == _draft,
              'Explorer Undo restores paths and all buffers together');
          expect(moved.existsSync(), isFalse);
          expect(
              declaration.readAsBytesSync(), utf8.encode(disk(_declaration)));
          expect(relative.readAsBytesSync(), utf8.encode(disk(_relative)));
        }
      }
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
  }, variant: modes, skip: !runtime);
}

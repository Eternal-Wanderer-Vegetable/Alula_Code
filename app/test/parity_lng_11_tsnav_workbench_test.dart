import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/definition_peek.dart';
import 'package:alula_app/workbench/editor_hover.dart';
import 'package:alula_app/workbench/editor_signature_help.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(
    p.join('native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'),
  ).existsSync();

  testWidgets('native JS and TS navigation uses the common editor routes', (
    tester,
  ) async {
    final scratch = Directory.systemTemp.createTempSync(
      'alula-tsnav-workbench-',
    );
    final left = Directory(p.join(scratch.path, '左😀'))..createSync();
    final right = Directory(p.join(scratch.path, 'right'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(Directory root, String file, String text) {
      final result = File(p.join(root.path, file));
      result.parent.createSync(recursive: true);
      return result..writeAsStringSync(text);
    }

    final workspace = write(
      scratch,
      'both.code-workspace',
      jsonEncode({
        'folders': [
          {'path': p.basename(left.path)},
          {'path': p.basename(right.path)},
        ],
        'settings': {
          'js/ts.preferGoToSourceDefinition': true,
          'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
        },
      }),
    );
    for (final (root, filename) in [
      (left, 'tsconfig.json'),
      (right, 'jsconfig.json'),
    ]) {
      write(
        root,
        filename,
        jsonEncode({
          'compilerOptions': {
            'module': 'Preserve',
            'moduleResolution': 'Bundler',
            'paths': {
              '@api': ['./api'],
            },
          },
        }),
      );
    }
    final api = write(
      left,
      'api.ts',
      '\ufeff/** Number overload. */\r\n'
          'export function render(value: number, pad: number): string;\r\n'
          '/** Text overload. @param style label style. */\r\n'
          'export function render(value: string, style: boolean): string;\r\n'
          'export function render(value: string | number, style: boolean | number) { return String(value); }\r\n',
    );
    write(
      left,
      'node_modules/types-only/package.json',
      '{"name":"types-only","types":"index.d.ts"}',
    );
    write(
      left,
      'node_modules/types-only/index.d.ts',
      'declare const marker: string; export default marker;',
    );
    final caller = write(
      left,
      'entry.ts',
      "import { render as label } from '@api';\r\n"
          "import marker from 'types-only';\r\n"
          'export const saved = label(1, 3);\r\n',
    );
    write(
      right,
      'api.js',
      'export function render() { return "right implementation"; }\n',
    );
    final js = write(
      right,
      'caller.js',
      "import { render as label } from '@api';\nlabel();\n",
    );

    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(scratch.path, trusted: true));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workspaceFile': workspace.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': caller.path},
              {'id': 13, 'path': api.path},
              {'id': 14, 'path': js.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CommandService commands;
    await tester.pumpWidget(
      MaterialApp(
        home: WorkbenchPage(
          autoFolder: workspace.path,
          useDesktopStartupEditor: true,
          workspaceTrustStore: trust,
          onCommandServiceReady: (value) => commands = value,
          layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
          sessionStore: session,
          keybindingsStore: KeybindingsStore(
            path: p.join(profile.path, 'keys.json'),
          ),
          recentHistoryPath: p.join(profile.path, 'recent.json'),
        ),
      ),
    );

    Future<void> until(bool Function() check, String reason) async {
      for (var step = 0; step < 600; step++) {
        if (check()) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(check(), isTrue, reason: reason);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? status;
      final request = commands.execute(id).then((value) => status = value);
      await until(() => status != null, id);
      expect(await request, CommandExecutionStatus.executed, reason: id);
    }

    final inputWidget = find
        .descendant(
          of: find.byType(RustTextInputField),
          matching: find.byType(EditableText),
        )
        .first;
    EditableText input() => tester.widget<EditableText>(inputWidget);
    RustTextInputField editor() => tester.widget<RustTextInputField>(
          find.byType(RustTextInputField).first,
        );
    AlulaDoc active() => editor().inputWindow.document;
    String text() => active().readRange(0, maxLenUtf16: 4096).text;
    Future<void> caret(String word, {bool last = true}) async {
      await tester.showKeyboard(inputWidget);
      final previous = input().controller.value;
      final index =
          last ? previous.text.lastIndexOf(word) : previous.text.indexOf(word);
      expect(index, greaterThanOrEqualTo(0), reason: word);
      tester.testTextInput.updateEditingValue(
        previous.copyWith(
          selection: TextSelection.collapsed(offset: index + 1),
        ),
      );
      await tester.pump();
    }

    final native = AlulaCore.load();
    await until(
      () =>
          native.typescript.status(12)?['alive'] == true &&
          native.typescript.status(14)?['alive'] == true,
      'both TypeScript roots attach',
    );

    await tester.showKeyboard(inputWidget);
    final draft =
        "${input().controller.text}/* 😀 */ export const draft = label('draft', true);\nconsole.log(marker);\n";
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: draft,
        selection: TextSelection.collapsed(offset: draft.length),
      ),
    );
    await until(
      () => text().contains('export const draft'),
      'unsaved edit is in Rust',
    );
    expect(caller.readAsStringSync(), isNot(contains('export const draft')));

    await caret('label');
    await execute('editor.action.showHover');
    final hover = find.byType(EditorHoverPopup);
    await until(
      () =>
          hover.evaluate().isNotEmpty &&
          tester.widget<EditorHoverPopup>(hover).parts.any(
                (part) => part.contents.any(
                  (content) => content.text.contains('Text overload.'),
                ),
              ),
      'native Quick Info displays overload documentation',
    );

    await caret('true');
    await execute('editor.action.triggerParameterHints');
    final signature = find.byType(EditorSignatureHelpPopup);
    await until(
      () => signature.evaluate().isNotEmpty,
      'native signature help popup',
    );
    final shown = tester.widget<EditorSignatureHelpPopup>(signature);
    expect(shown.snapshot.activeParameter, 1);
    expect(
      shown.snapshot.signatures[shown.selected].label,
      contains('style: boolean'),
    );
    expect(
      shown.snapshot.signatures[shown.selected].parameters[1].documentation
          ?.text,
      contains('label style.'),
    );
    await execute('showPrevParameterHint');
    expect(tester.widget<EditorSignatureHelpPopup>(signature).selected, 0);
    await execute('closeParameterHints');

    await caret('label');
    await execute('editor.action.peekDefinition');
    final peek = find.byType(DefinitionPeek);
    await until(
      () => peek.evaluate().isNotEmpty,
      'definition is shown in Peek',
    );
    final target = tester.widget<DefinitionPeek>(peek).entries.single;
    expect(localFilePathKey(target.path), localFilePathKey(api.path));
    expect(target.target.line, 3);
    await execute('closeReferenceSearch');

    await execute('editor.action.referenceSearch.trigger');
    await until(
      () => peek.evaluate().isNotEmpty,
      'native references fill the Peek list',
    );
    expect(tester.widget<DefinitionPeek>(peek).entries.length, 3);
    await execute('closeReferenceSearch');

    await execute('editor.action.revealDefinition');
    await until(
      () => active().id == 13 && input().focusNode.hasPrimaryFocus,
      'F12 navigates to the declaration and focuses its editor',
    );
    await execute(navigateBackCommandId);
    await until(
      () =>
          active().id == 12 &&
          text().contains('export const draft') &&
          input().focusNode.hasPrimaryFocus,
      'Back restores and focuses the unsaved calling document',
    );

    await caret('marker');
    await execute('typescript.goToSourceDefinition');
    expect(active().id, 12);
    await execute('editor.action.revealDefinition');
    await until(
      () => text().contains('declare const marker'),
      'the preferred source route falls back to the declaration for F12',
    );
    await execute(navigateBackCommandId);
    await until(() => active().id == 12, 'return to the caller');

    await caret('label');
    await execute('typescript.goToSourceDefinition');
    await until(() => active().id == 13,
        'the explicit source command opens the implementation');
    await execute(navigateBackCommandId);
    await until(() => active().id == 12, 'return from the source definition');

    await tester.tap(find.byKey(const ValueKey('editor-tab-label-editor-13')));
    await execute('typescript.findAllFileReferences');
    await until(
      () => peek.evaluate().isNotEmpty,
      'file references open the common list',
    );
    expect(
      tester
          .widget<DefinitionPeek>(peek)
          .entries
          .map((entry) => localFilePathKey(entry.path)),
      contains(localFilePathKey(caller.path)),
    );
    await execute('closeReferenceSearch');

    final picker = find.byKey(const ValueKey('quick-input'));
    final symbols = commands.execute('workbench.action.showAllSymbols');
    await until(() => picker.evaluate().isNotEmpty, 'workspace symbol picker');
    final filter = find.descendant(
      of: picker,
      matching: find.byType(TextField),
    );
    await tester.enterText(filter, '#render');
    await until(
      () => find.text('render()', findRichText: true).evaluate().length >= 2,
      'workspace symbols from both TS roots',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(await symbols, CommandExecutionStatus.executed);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('editor-tab-label-editor-12')));
    await until(() => active().id == 12, 'the TypeScript caller is active');
    final outline = commands.execute('workbench.action.gotoSymbol');
    await until(() => picker.evaluate().isNotEmpty, 'document symbol picker');
    await tester.enterText(filter, '@draft');
    await until(
      () => find.text('draft', findRichText: true).evaluate().isNotEmpty,
      'navigation tree includes the unsaved draft',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(await outline, CommandExecutionStatus.executed);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('editor-tab-label-editor-14')));
    await until(() => active().id == 14, 'the JavaScript caller is active');
    await caret('label');
    await execute('editor.action.revealDefinition');
    await until(
      () => text().contains('right implementation'),
      'the JavaScript caller resolves the second project alias',
    );
  }, skip: !runtime);
}

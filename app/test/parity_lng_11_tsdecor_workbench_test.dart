import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/editor_highlight_tokens.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/definition_peek.dart';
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

const _source = 'export interface Shape { size(): number; }\n'
    'export class Circle implements Shape {size(){return 5}}\n'
    'export function distance(radius:number,scale:number){return radius*scale}\n'
    'export const measure=/* 😀 */distance(4,2)\n'
    'export const current: Shape=new Circle()\n';
const _formatSource = 'export const values=[1, 2]\n'
    'export function sum(a:number,b:number){return a+b}\n';
const _firstFormatted = 'export const values = [1,2];\n';
const _secondFormatted =
    'export function sum(a: number,b: number) { return a + b; }\n';
const _other = 'export const sample=1\n';

enum _Mode { format, display }

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  final modes = ValueVariant(_Mode.values.toSet());
  testWidgets('native formatting and semantic decorations follow editor scope',
      (tester) async {
    final mode = modes.currentValue!;
    final scratch = Directory.systemTemp.createTempSync('alula-tsdecor-');
    final root = Directory(p.join(scratch.path, '语义😀'))..createSync();
    final nested = Directory(p.join(root.path, 'nested'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(Directory parent, String name, String text) =>
        File(p.join(parent.path, name))..writeAsStringSync(text);
    String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    final initial = mode == _Mode.format ? _formatSource : _source;
    final file = write(root, 'decor.ts', disk(initial));
    write(root, 'tsconfig.json',
        '{"compilerOptions":{"strict":true},"include":["decor.ts"]}');
    write(nested, 'jsconfig.json',
        '{"compilerOptions":{"checkJs":true},"include":["other.js"]}');
    final other = write(nested, 'other.js', disk(_other));
    final settings = <String, Object?>{
      'editor.quickSuggestions': false,
      'editor.tabSize': 2,
      'editor.semanticHighlighting.enabled': true,
      'editor.formatOnType': mode == _Mode.format,
      'editor.formatOnSave': mode == _Mode.format,
      'js/ts.format.semicolons': 'insert',
      'js/ts.format.insertSpaceAfterCommaDelimiter': false,
      'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
      'js/ts.referencesCodeLens.enabled': true,
      'js/ts.implementationsCodeLens.enabled': true,
      'js/ts.inlayHints.variableTypes.enabled': true,
      'js/ts.inlayHints.parameterNames.enabled': 'all',
      '[javascript]': {
        'editor.semanticHighlighting.enabled': false,
        'js/ts.format.enabled': false,
        'js/ts.referencesCodeLens.enabled': false,
        'js/ts.implementationsCodeLens.enabled': false,
        'js/ts.inlayHints.variableTypes.enabled': false,
        'js/ts.inlayHints.parameterNames.enabled': 'none',
      },
    };
    final profileSettings =
        write(profile, 'settings.json', jsonEncode(settings));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    const id = 437001;
    const otherId = 437002;
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': id,
            'docs': [
              {'id': id, 'path': file.path},
              {'id': otherId, 'path': other.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1540, 1040);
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
    )));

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

    final core = AlulaCore.load();
    await until(
        () =>
            core.typescript.status(id)?['alive'] == true &&
            core.typescript.status(otherId)?['alive'] == true,
        'both scripts attach');

    final input = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: input, matching: find.byType(EditableText)).first;
    RustTextInputField field() => tester.widget<RustTextInputField>(input);
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    String text() => field().inputWindow.document.resync().content;
    bool classified(String name, String kind) {
      final offset = text().lastIndexOf(name);
      return field().syntaxVersion == field().inputWindow.version &&
          field().syntaxTokens.any((token) =>
              token.containsKey(semanticSyntaxFallbackKey) &&
              token['kind'] == kind &&
              token['start_utf16'] == offset &&
              token['end_utf16'] == offset + name.length);
    }

    bool hasSemantic() => field()
        .syntaxTokens
        .any((token) => token.containsKey(semanticSyntaxFallbackKey));
    Future<void> inputText(String value, int caret) async {
      await tester.showKeyboard(editable);
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: caret),
      ));
      await tester.pump();
    }

    if (mode == _Mode.format) {
      await until(
          () => commands.isEnabled('editor.action.formatDocument.multiple'),
          'native formatter registered');
      await execute('editor.action.formatSelection');
      final second = initial.substring(initial.indexOf('\n') + 1);
      await until(
          () => text() == '$_firstFormatted$second', 'format selection only');
      await execute('editor.undo');
      await until(() => text() == initial, 'one undo for formatting selection');
      await execute('editor.action.formatDocument');
      await until(() => text() == '$_firstFormatted$_secondFormatted',
          'format whole document');
      await execute('editor.undo');
      await until(() => text() == initial, 'one undo for formatting document');

      final beforeBrace = initial.replaceFirst('a+b}', 'a+b');
      await inputText(beforeBrace, beforeBrace.length - 1);
      await until(() => text() == beforeBrace, 'remove the brace');
      await inputText(initial, initial.length - 1);
      await until(() => text().endsWith(_secondFormatted),
          'typing brace uses native formatter');
      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(modifier);
      final saved = utf8.encode(disk('$_firstFormatted$_secondFormatted'));
      await until(() => listEquals(file.readAsBytesSync(), saved),
          'format on save writes the exact BOM and CRLF bytes');
      return;
    }

    final typeHint = find.text('number', findRichText: true);
    final radius = find.text('radius', findRichText: true);
    final implementation = find.widgetWithText(TextButton, '1 处实现');
    await until(() => classified('distance', 'function'),
        'semantic token at the UTF-16 call site');
    await until(
        () => typeHint.evaluate().isNotEmpty && radius.evaluate().isNotEmpty,
        'native type and parameter hints');
    await until(
        () => implementation.evaluate().isNotEmpty, 'implementation lens');
    List<String?>? referenceTitles;
    final commandsOnLine = tester
        .state<RustTextInputFieldState>(input)
        .codeLensCommands(2)
        .then((lenses) =>
            referenceTitles = lenses.map((lens) => lens.title).toList());
    await until(() => referenceTitles != null,
        'resolve reference lens on the function');
    expect(await commandsOnLine, contains('1 处引用'));
    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.pump();
    await tester.tap(radius.first);
    await tester.sendKeyUpEvent(modifier);
    await until(
        () => controller().selection.textInside(controller().text) == 'radius',
        'inlay link selects its native parameter declaration');

    await until(
      () =>
          field().codeLensProvider?.isCurrent() == true &&
          implementation.hitTestable().evaluate().isNotEmpty,
      'implementation lens is current after the inlay navigation',
    );
    await tester.tap(implementation.hitTestable());
    final peek = find.byType(DefinitionPeek);
    await until(
        () => peek.evaluate().isNotEmpty, 'implementation lens opens Peek');
    final target = tester.widget<DefinitionPeek>(peek).entries.single.target;
    expect(target.line, 1);
    expect(target.character, 13);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await until(() => peek.evaluate().isEmpty, 'close Peek');

    final edited = _source.replaceFirst('/* 😀 */', '/* 😀😀 */');
    await inputText(edited, edited.indexOf('distance(4,2)'));
    await until(
        () =>
            text() == edited &&
            classified('distance', 'function') &&
            radius.evaluate().isNotEmpty,
        'edit refreshes decorations at shifted UTF-16 positions');
    await tester
        .tap(find.byKey(const ValueKey('editor-tab-label-editor-437002')));
    await until(
        () =>
            text() == _other &&
            !hasSemantic() &&
            !commands.isEnabled('editor.action.formatDocument.multiple'),
        'nested JS project disables providers');
    expect(radius, findsNothing);
    expect(implementation, findsNothing);
    await tester
        .tap(find.byKey(const ValueKey('editor-tab-label-editor-437001')));
    await until(
        () =>
            text() == edited &&
            classified('distance', 'function') &&
            implementation.evaluate().isNotEmpty,
        'returning to TS restores its own decorations');

    profileSettings.writeAsStringSync(jsonEncode({
      ...settings,
      'editor.semanticHighlighting.enabled': false,
      'js/ts.referencesCodeLens.enabled': false,
      'js/ts.implementationsCodeLens.enabled': false,
      'js/ts.inlayHints.variableTypes.enabled': false,
      'js/ts.inlayHints.parameterNames.enabled': 'none',
    }));
    await until(
        () =>
            !hasSemantic() &&
            radius.evaluate().isEmpty &&
            implementation.evaluate().isEmpty,
        'live settings remove disabled decorations');
    expect(text(), edited);
  }, variant: modes, skip: !runtime);
}

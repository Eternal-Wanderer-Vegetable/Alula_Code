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

import 'helpers/local_history.dart';
import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

enum _ImportMode { plain, disabled, functionCall, javaScript }

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();

  final modes = ValueVariant(_ImportMode.values.toSet());
  testWidgets('TypeScript import suggestions resolve and undo one transaction',
      (tester) async {
    final mode = modes.currentValue!;
    final js = mode == _ImportMode.javaScript;
    final scratch = Directory.systemTemp.createTempSync('alula-ts-import-');
    final root = Directory(p.join(scratch.path, '工程😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(Directory parent, String path, String content) {
      final file = File(p.join(parent.path, path));
      file.parent.createSync(recursive: true);
      return file..writeAsStringSync(content);
    }

    final userSettings = <String, Object?>{
      'editor.wordBasedSuggestions': 'off',
      'editor.snippetSuggestions': 'none',
      'editor.quickSuggestions': false,
      'editor.suggest.insertMode': 'replace',
      'js/ts.suggest.autoImports': mode != _ImportMode.disabled,
      'js/ts.suggest.completeFunctionCalls': mode == _ImportMode.functionCall,
      'js/ts.preferences.importModuleSpecifier': 'non-relative',
      'js/ts.preferences.preferTypeOnlyAutoImports': true,
      'js/ts.preferences.quoteStyle': 'double',
      'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
    };
    write(profile, 'settings.json', jsonEncode(userSettings));
    write(root, js ? 'jsconfig.json' : 'tsconfig.json',
        '{"compilerOptions":{"allowJs":$js,"module":"Preserve","moduleResolution":"Bundler","paths":{"@lib/*":["./src/*"]},"verbatimModuleSyntax":true},"include":["**/*.ts","**/*.js"]}');
    write(root, 'package.json',
        '{"name":"fixture","dependencies":{"sample-pkg":"1.0.0"}}');
    write(root, 'node_modules/sample-pkg/package.json',
        '{"name":"sample-pkg","exports":{"./feature":{"types":"./public.d.ts"}}}');
    write(root, 'node_modules/sample-pkg/public.d.ts',
        'export declare function packageFeature(): number;\n');
    write(root, 'src/alpha.ts',
        'export const alpha = 1;\n/** Alpha documentation. */\nexport function duplicate(value: number) { return value; }\nexport type PublicShape = { a: number };\n');
    write(root, 'src/beta.ts',
        '/** Beta documentation. */\nexport function duplicate() { return "b"; }\n');
    final original = 'import { alpha } from "@lib/alpha";\n'
        '/* 😀 */ const result = dup;\n'
        '${js ? '' : 'let record: PublicSh;\n'}'
        'const feature = packageFeat;\n'
        'import { beta } from "./src/be";\n'
        'import { dup as lib } from "@lib/al";\n'
        'import { packageFeature as p } from "sample-pkg/fea";\n';
    String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    final source = write(root, js ? 'caller.js' : 'caller.ts', disk(original));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await flushLocalHistory(tester, profile);
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });

    const id = 432001;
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
              {'id': id, 'path': source.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1500, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (value) => commands = value,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    Future<void> until(bool Function() condition, String reason) async {
      for (var attempt = 0; attempt < 550 && !condition(); attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(condition(), isTrue, reason: reason);
    }

    final editor = find.byType(RustTextInputField).first;
    final input =
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    TextEditingController controller() =>
        tester.widget<EditableText>(input).controller;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    String text() => document().readRange(0, maxLenUtf16: 4096).text;
    final core = AlulaCore.load();
    await until(
        () =>
            core.typescript.status(id)?['alive'] == true &&
            core.typescript
                .trace(id)
                .toString()
                .contains('projectLoadingFinish'),
        'pinned tsserver has loaded the project');
    expect(text(), original);

    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    Future<void> undo(String expected) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(modifier);
      await until(() => text() == expected, 'one undo restores both edits');
    }

    Future<void> placeCaret(String part) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.showKeyboard(input);
      final current = controller().value;
      final index = current.text.indexOf(part);
      expect(index, greaterThanOrEqualTo(0), reason: part);
      tester.testTextInput.updateEditingValue(current.copyWith(
        selection: TextSelection.collapsed(offset: index + part.length),
      ));
      await tester.pump();
    }

    Future<void> suggest(String part, Finder row, {bool visible = true}) async {
      await placeCaret(part);
      CommandExecutionStatus? status;
      final request =
          commands.execute('editor.completion').then((value) => status = value);
      await until(() => status != null, 'completion command after $part');
      expect(await request, CommandExecutionStatus.executed, reason: part);
      expect(row, visible ? findsOneWidget : findsNothing,
          reason: 'completion at $part');
    }

    // A resolved path can repeat the label in the subtitle. Count each
    // candidate by its title, even when details arrive before the first pump.
    Finder row(String name) => find.byWidgetPredicate(
          (widget) =>
              widget is ListTile &&
              widget.title is Text &&
              (widget.title! as Text).data == name,
          description: 'completion row titled $name',
        );
    Finder from(String name, String origin) => find.ancestor(
          of: find.descendant(of: row(name), matching: find.text(origin)),
          matching: find.byType(ListTile),
        );
    final alpha = from('duplicate', '@lib/alpha');
    final beta = from('duplicate', '@lib/beta');
    Future<void> finish() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pumpAndSettle();
    }

    if (mode == _ImportMode.disabled) {
      await suggest('result = dup', alpha, visible: false);
      expect(beta, findsNothing);
      await suggest('./src/be', row('beta'));
      await tester.tap(row('beta'));
      await until(() => text().contains('"./src/beta"'),
          'path completion stays available');
      await undo(original);
      await finish();
      return;
    }
    await suggest('result = dup', alpha);
    expect(beta, findsOneWidget);
    expect(tester.getTopLeft(alpha).dy, lessThan(tester.getTopLeft(beta).dy));
    if (!js) {
      await tester
          .tap(find.byKey(const ValueKey('suggest-documentation-toggle')));
      await until(
          () =>
              find.textContaining('Alpha documentation.').evaluate().isNotEmpty,
          'detail is associated with the alpha export');
    }
    void typeX(TextEditingValue before) {
      final offset = before.selection.extentOffset;
      tester.testTextInput.updateEditingValue(before.copyWith(
        text: before.text.replaceRange(offset, offset, 'x'),
        selection: TextSelection.collapsed(offset: offset + 1),
      ));
    }

    final alphaWindow = tester.widget<RustTextInputField>(editor).inputWindow;
    await tester.tap(alpha);
    final completed = original
        .replaceFirst('{ alpha }', '{ alpha, duplicate }')
        .replaceFirst(
            'result = dup',
            mode == _ImportMode.functionCall
                ? 'result = duplicate(value)'
                : 'result = duplicate');
    if (mode == _ImportMode.plain) {
      // The documentation above came from the already-resolved alpha entry.
      // Type before the next frame can rebind the field to another window.
      expect(text(), completed);
      expect(alphaWindow.version, document().version);
      expect(alphaWindow.text, completed);
      expect(alphaWindow.pendingCount, 0);
      typeX(controller().value);
      expect(alphaWindow.pendingCount, 1);
      final typed =
          completed.replaceFirst('result = duplicate;', 'result = duplicatex;');
      await until(() => text() == typed, 'typing survives resolved acceptance');
      expect(alphaWindow.pendingCount, 0);
      expect(controller().text, typed);
      await undo(completed);
      await tester.pump();
    }
    await until(() => text() == completed,
        'existing import and invocation are updated');
    if (mode == _ImportMode.functionCall) {
      expect(controller().selection.textInside(controller().text), 'value');
      await undo(original);
      await finish();
      return;
    }
    await undo(original);
    if (js) {
      await finish();
      return;
    }

    await suggest('record: PublicSh', row('PublicShape'));
    await tester.tap(row('PublicShape'));
    final typed = original
        .replaceFirst('{ alpha }', '{ alpha, type PublicShape }')
        .replaceFirst('record: PublicSh', 'record: PublicShape');
    await until(() => text() == typed,
        'the existing value import gains an inline type import');
    await undo(original);

    final feature = from('packageFeature', 'sample-pkg/feature');
    await suggest('feature = packageFeat', feature);
    await tester.tap(feature);
    await until(
      () =>
          text().contains('feature = packageFeature;') &&
          text()
              .contains('import { packageFeature } from "sample-pkg/feature";'),
      'package subpath contributes a new import',
    );
    final withPackage = text();
    expect(withPackage, isNot(contains('\r')));
    await sendDefaultSaveChord(tester);
    await until(
        () => listEquals(
            source.readAsBytesSync(), utf8.encode(disk(withPackage))),
        'saving keeps CRLF and BOM');
    await undo(original);

    for (final (prefix, name, expected) in [
      ('./src/be', 'beta', '"./src/beta"'),
      ('dup as lib } from "@lib/al', 'alpha', '"@lib/alpha"'),
      ('sample-pkg/fea', 'feature', '"sample-pkg/feature"'),
    ]) {
      await suggest(prefix, row(name));
      final saved = text();
      await tester.tap(row(name));
      await until(() => text() != saved && text().contains(expected),
          'path insertion $expected');
      await undo(original);
    }

    await suggest('result = dup', alpha);
    int lastDetailsRequest() =>
        (core.typescript.trace(id)['trace'] as List)
            .whereType<Map>()
            .where((entry) =>
                entry['type'] == 'request' &&
                entry['command'] == 'completionEntryDetails')
            .map((entry) => entry['seq'] as int)
            .lastOrNull ??
        0;

    expect(tester.widget<ListTile>(beta).selected, isFalse);
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
    final pendingWindow = tester.widget<RustTextInputField>(editor).inputWindow;
    final version = document().version;
    final beforeTyping = controller().value;
    final gesture = await tester.startGesture(tester.getCenter(beta));
    final previous = lastDetailsRequest();
    // Waiting for the full tap can also finish a fast details request. Send
    // input as soon as the request is dispatched, before consuming the reply.
    final released = gesture.up();
    var request = previous;
    for (var turn = 0; request == previous && turn < 16; turn++) {
      await Future<void>.value();
      request = lastDetailsRequest();
    }
    typeX(beforeTyping);
    await released;
    expect(request, greaterThan(previous), reason: 'beta details requested');
    expect(document().version, version);
    expect(pendingWindow.pendingCount, 1);
    await until(() => text().contains('result = dupx;'),
        'new typing invalidates the pending acceptance');
    expect(pendingWindow.pendingCount, 0);
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 32));
    expect(text(), original.replaceFirst('result = dup', 'result = dupx'));
    await finish();
  }, skip: !runtime, variant: modes);
}

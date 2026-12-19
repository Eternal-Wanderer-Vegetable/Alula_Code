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
import 'helpers/save_chord.dart';

const _original = '/* 😀 header */\n'
    'import { zebra } from "./b"; // b comment\n'
    'import "./effect";\n'
    'import { unused } from "./a";\n'
    'import type { Shape } from "./b";\n'
    'import { a } from "./a"; // keep\n'
    'const x: Shape = {x: a + zebra};\n'
    'export {x};\n';

const _organized = '/* 😀 header */\n'
    'import { a } from "./a"; // keep\n'
    'import type { Shape } from "./b";\n'
    'import { zebra } from "./b"; // b comment\n'
    'import "./effect";\n'
    'const x: Shape = {x: a + zebra};\n'
    'export { x };\n';

const _sorted = '/* 😀 header */\n'
    'import { a, unused } from "./a";\n'
    'import type { Shape } from "./b";\n'
    'import { zebra } from "./b"; // b comment\n'
    'import "./effect";\n'
    'const x: Shape = {x: a + zebra};\n'
    'export { x };\n';

final _removed = _original.replaceFirst('import { unused } from "./a";\n', '');
const _suffix = '// unsaved draft\n';

enum _Mode {
  typeScript,
  javaScript,
  sortOnSave,
  removeOnSave,
  disabled,
  timeout
}

String _javascript(String text) => text
    .replaceFirst('import type { Shape } from "./b";\n', '')
    .replaceFirst('x: Shape', 'x');

String _disk(String contents) => '\ufeff${contents.replaceAll('\n', '\r\n')}';

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  final modes = ValueVariant(_Mode.values.toSet());

  testWidgets('native import actions share the editor and save transactions',
      (tester) async {
    final mode = modes.currentValue!;
    final js = mode == _Mode.javaScript;
    final timeout = mode == _Mode.timeout;
    final language = js ? 'javascript' : 'typescript';
    final scratch = Directory.systemTemp.createTempSync('alula-tsorganize-');
    final root = Directory(p.join(scratch.path, '整理😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(Directory parent, String path, String contents) {
      final file = File(p.join(parent.path, path));
      file.parent.createSync(recursive: true);
      return file..writeAsStringSync(contents);
    }

    String forLanguage(String text) => js ? _javascript(text) : text;
    final original = forLanguage(_original);
    final source = write(root, js ? 'source.js' : 'source.ts', _disk(original));
    write(root, 'tsconfig.json',
        '{"compilerOptions":{"module":"Preserve","moduleResolution":"Bundler","allowJs":true}}');
    write(root, 'a.ts', 'export const a = 1; export const unused = 2;\n');
    write(root, 'b.ts',
        'export const zebra = 5; export type Shape = { x: number };\n');
    write(root, 'effect.ts', 'console.log("effect");\n');
    final sdk = timeout
        ? write(profile, 'slow-sdk/lib/tsserver.js', _slowServer).parent
        : null;
    if (sdk != null) {
      write(sdk.parent, 'package.json',
          '{"name":"typescript","version":"6.0.3"}');
    }
    write(
        profile,
        'settings.json',
        jsonEncode({
          'editor.quickSuggestions': false,
          'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
          'js/ts.validate.enabled': false,
          if (sdk != null) 'js/ts.tsdk.path': sdk.path,
          'editor.codeActionsOnSave': switch (mode) {
            _Mode.disabled => {'source.organizeImports': 'never'},
            _Mode.sortOnSave => {'source.sortImports': 'explicit'},
            _Mode.removeOnSave => {'source.removeUnusedImports': 'explicit'},
            _ => {
                'source.organizeImports': 'explicit',
                'source.sortImports': 'explicit'
              },
          },
        }));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });

    const id = 433001;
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
              {'id': id, 'path': source.path}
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
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    Future<void> until(bool Function() test, String label) async {
      for (var attempt = 0; !test() && attempt < 650; attempt++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(test(), isTrue, reason: label);
    }

    final native = AlulaCore.load().typescript;
    await until(() => commands.isEnabled('$language.sortImports'),
        'native source actions are ready');
    if (sdk != null) {
      expect(p.normalize(native.status(id)!['sdkDirectory'] as String),
          p.normalize(sdk.path));
    }
    Iterable<Map> requests() =>
        (native.trace(id)['trace'] as List).whereType<Map>().where((message) =>
            message['type'] == 'request' &&
            message['command'] == 'organizeImports');
    final field = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: field, matching: find.byType(EditableText)).first;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    AlulaDoc doc() =>
        tester.widget<RustTextInputField>(field).inputWindow.document;
    String text() => doc().resync().content;
    expect(text(), original);
    await tester.showKeyboard(editable);
    Future<void> execute(String id) async {
      CommandExecutionStatus? status;
      final future = commands.execute(id).then((value) => status = value);
      await until(() => status != null, id);
      expect(await future, CommandExecutionStatus.executed, reason: id);
    }

    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    Future<void> undo(String expected) async {
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(modifier);
      await until(() => text() == expected, 'one undo restores the text');
      await tester.pump();
    }

    void selectExpression() {
      final value = controller().value;
      final start = value.text.indexOf('a + zebra');
      expect(start, greaterThanOrEqualTo(0));
      tester.testTextInput.updateEditingValue(value.copyWith(
        selection: TextSelection(
            baseOffset: start, extentOffset: start + 'a + zebra'.length),
      ));
    }

    if (mode == _Mode.typeScript || js) {
      for (final (command, expected) in [
        ('editor.action.organizeImports', _organized),
        ('$language.sortImports', _sorted),
        ('$language.removeUnusedImports', _removed),
      ]) {
        await tester.showKeyboard(editable);
        selectExpression();
        await tester.pump();
        await execute(command);
        await until(() => text() == forLanguage(expected), command);
        expect(
            controller().selection.textInside(controller().text), 'a + zebra');
        await undo(original);
      }

      final picker = commands.execute('editor.action.sourceAction');
      final organizeRow = find.text('组织导入');
      await until(() => organizeRow.evaluate().isNotEmpty,
          'native source action picker');
      expect(find.text('排序导入'), findsOneWidget);
      expect(find.text('移除未使用的导入'), findsOneWidget);
      await tester.tap(organizeRow);
      await until(() => text() == forLanguage(_organized),
          'organize through source actions');
      expect(await picker, CommandExecutionStatus.executed);
      await tester.pumpAndSettle();

      // A no-op response must neither consume an undo entry nor increment the version.
      final organizedVersion = doc().version;
      final alreadyOrganized = text();
      await execute('editor.action.organizeImports');
      expect(text(), alreadyOrganized);
      expect(doc().version, organizedVersion);
      expect(find.textContaining('没有需要更改的导入'), findsOneWidget);
      await undo(original);

      final permissions = Platform.isWindows ? 'attrib' : 'chmod';
      final readOnly = Platform.isWindows ? '+R' : 'a-w';
      final writable = Platform.isWindows ? '-R' : 'u+w';
      expect(Process.runSync(permissions, [readOnly, source.path]).exitCode, 0);
      try {
        final previousVersion = doc().version;
        await execute('editor.action.organizeImports');
        expect(doc().version, previousVersion);
        expect(source.readAsBytesSync(), utf8.encode(_disk(original)));
      } finally {
        expect(
            Process.runSync(permissions, [writable, source.path]).exitCode, 0);
      }
    }

    // Save a dirty snapshot and count native requests during that save only.
    await tester.showKeyboard(editable);
    final draft = original + _suffix;
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    ));
    await until(() => text() == draft, 'keystrokes reached the Rust document');
    final before = requests().length;
    final expected = forLanguage(switch (mode) {
          _Mode.disabled || _Mode.timeout => _original,
          _Mode.sortOnSave => _sorted,
          _Mode.removeOnSave => _removed,
          _ => _organized,
        }) +
        _suffix;
    await sendDefaultSaveChord(tester);
    if (timeout) {
      // The worker runs on wall time, but the save deadline is a Dart timer.
      // Advance the latter only once the worker has received its request.
      await until(() => requests().length > before, 'organizeImports sent');
      await tester.pump(const Duration(seconds: 2));
    }
    await until(
        () =>
            listEquals(source.readAsBytesSync(), utf8.encode(_disk(expected))),
        'save writes the expected snapshot');
    expect(text(), expected);
    expect(requests().length - before, mode == _Mode.disabled ? 0 : 1);
    if (timeout) {
      expect(find.textContaining('保存参与者超时'), findsOneWidget);
      await tester
          .runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
      await tester.pump(const Duration(milliseconds: 150));
      expect(text(), draft);
      expect(requests().length - before, 1);
      expect(source.readAsBytesSync(), utf8.encode(_disk(draft)));
    } else if (mode != _Mode.disabled) {
      await undo(draft);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
  }, variant: modes, skip: !runtime);
}

const _slowServer = r'''
const {createInterface} = require('node:readline');
const input = createInterface({input: process.stdin});
function respond(request, body) {
  const bytes = Buffer.from(JSON.stringify({
    type: 'response', seq: 0, request_seq: request.seq,
    success: true, command: request.command, body,
  }));
  process.stdout.write('Content-Length: ' + bytes.length + '\r\n\r\n');
  process.stdout.write(bytes);
}
input.on('line', (line) => {
  const request = JSON.parse(line);
  switch (request.command) {
    case 'status':
      respond(request, {version: '6.0.3'});
      break;
    case 'organizeImports':
      setTimeout(() => respond(request, [{
        fileName: request.arguments.scope.args.file,
        textChanges: [{
          start: {line: 1, offset: 1}, end: {line: 1, offset: 1},
          newText: '// late response\n',
        }],
      }]), 3200);
      break;
    default:
      respond(request, null);
  }
});
''';

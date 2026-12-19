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
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final native =
      Directory(p.join('..', 'scripts', 'html-language-server', 'node_modules'))
              .existsSync() &&
          File(p.join('native', 'tsserver',
                  Platform.isWindows ? 'node.exe' : 'node'))
              .existsSync();

  testWidgets('stylesheet providers isolate settings across dialects and roots',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng13-');
    final profile = p.join(scratch.path, 'profile');
    final left = p.join(scratch.path, 'left');
    final right = p.join(scratch.path, 'right');
    File write(String relative, String content) =>
        File(p.join(scratch.path, relative))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(content);
    File json(String relative, Object content) =>
        write(relative, jsonEncode(content));
    json('profile/settings.json', {'emmet.showExpandedAbbreviation': 'never'});
    Map<String, Object> custom(String property, String value) => {
          'version': 1.1,
          'properties': [
            {
              'name': property,
              'description': 'Custom description for $property',
              'values': [
                {'name': value}
              ]
            }
          ]
        };
    json('left/data.json', custom('alula-left', 'luminous'));
    final rightData = json('right/data.json', custom('alula-right', 'winter'));
    void leftConfig(bool scssValidation) {
      json('left/.vscode/settings.json', {
        'css.customData': ['data.json'],
        'css.lint.unknownProperties': 'ignore',
        'scss.lint.unknownProperties': 'error',
        'scss.validate': scssValidation,
      });
    }

    void rightConfig(bool lessValidation) {
      json('right/.vscode/settings.json', {
        'css.customData': ['data.json'],
        'less.validate': lessValidation,
        'less.lint.unknownProperties': 'warning',
      });
    }

    leftConfig(true);
    rightConfig(false);
    const cssText = ':root {--accent:red;}\n'
        '/*😀*/.a {color:rebe; colr-left:red; alula-left:lumi; alula-right:wint;}\n';
    const scssText = r'$accent: red;'
        '\n'
        '.a { color: rebe; colr-scss: red; }\n';
    const lessText = '@accent:red;\n.a { color: rebe; colr-less:red; }\n';
    final cssFile =
        write('left/main.css', '\ufeff${cssText.replaceAll('\n', '\r\n')}');
    final scssFile = write('left/theme.scss', scssText);
    final lessFile = write('right/theme.less', lessText);
    const htmlText = '<main>parallel HTML service</main>\n';
    final htmlFile = write('left/index.html', htmlText);
    final workspace = json('styles.code-workspace', {
      'folders': [
        {'path': 'left'},
        {'path': 'right'},
      ],
      'settings': {
        'editor.quickSuggestions': false,
        'editor.wordBasedSuggestions': 'off',
      },
    });
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile);
    await tester.runAsync(() =>
        trust.setTrustForPaths([left, right, workspace.path], trusted: true));
    final session = SessionStore(path: p.join(profile, 'session.json'))
      ..save({'v': 1, 'workbench.editor.useModal': 'off', 'groups': []});
    final core = AlulaCore.load();
    tester.view.physicalSize = const Size(1560, 1120);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        onCommandServiceReady: (service) => commands = service,
        layoutStore: LayoutStore(path: p.join(profile, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: p.join(profile, 'keys.json')),
        recentHistoryPath: p.join(profile, 'recent.json'),
      ),
    ));

    Future<void> until(bool Function() predicate, String reason) async {
      for (var count = 0; count < 420 && !predicate(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(predicate(), isTrue, reason: reason);
    }

    Future<void> command(String id, {Object? arguments}) async {
      CommandExecutionStatus? result;
      final pending = commands
          .execute(id, arguments: arguments)
          .then((value) => result = value);
      await until(() => result != null, id);
      expect(await pending, CommandExecutionStatus.executed);
    }

    final fields = find.byType(RustTextInputField);
    final field = fields.first;
    final editable =
        find.descendant(of: field, matching: find.byType(EditableText)).first;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(field).inputWindow.document;
    String status(String root) => core.lsp
        .workspaceStatus(root, family: WorkspaceLspFamily.stylesheet)
        .state;
    Set<int> processRoots(String root) => core.runtime
        .processSnapshot()
        .where((process) =>
            process.kind == 'languageServer' &&
            p.equals(process.workspace ?? '', root))
        .map((process) => process.rootPid)
        .toSet();
    Map<String, Object?>? warning(int id, String name) => core.lsp
        .diagnostics(id)
        .where((item) => item['message'] == "Unknown property: '$name'")
        .firstOrNull;

    Future<int> open(File file, String source) async {
      final label = find.text(p.basename(file.path)).hitTestable();
      await until(
          () => label.evaluate().isNotEmpty, 'Explorer has ${file.path}');
      await tester.tap(label.first);
      await until(
          () =>
              fields.evaluate().isNotEmpty &&
              editable.evaluate().isNotEmpty &&
              controller().text == source &&
              core.lsp.completionProvider(document().id).supported,
          '${file.path} has a native language provider');
      await command('workbench.action.pinEditor');
      return document().id;
    }

    Finder row(String label) => find.byWidgetPredicate((widget) =>
        widget is ListTile &&
        widget.title is Text &&
        (widget.title as Text).data == label);
    Future<void> caret(String text, [int? offset]) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.showKeyboard(editable);
      final selected = controller().value;
      final start = selected.text.indexOf(text);
      expect(start, greaterThanOrEqualTo(0), reason: text);
      tester.testTextInput.updateEditingValue(selected.copyWith(
          selection: TextSelection.collapsed(
              offset: start + (offset ?? text.length))));
      await tester.pump();
    }

    Future<void> suggest(String text, String label) async {
      await caret(text);
      await command('editor.completion');
      await until(
          () => row(label).evaluate().isNotEmpty, 'suggest $label at $text');
    }

    final cssId = await open(cssFile, cssText);
    await until(
        () => status(left) == 'ready', 'left stylesheet service is ready');
    expect(status(right), 'idle');
    final leftProcess = processRoots(left);
    expect(leftProcess, hasLength(1));
    await suggest('color:rebe', 'rebeccapurple');
    await suggest('alula-right:wint', 'winter');
    await suggest('alula-left:lumi', 'luminous');
    await caret('alula-left', 2);
    await command('editor.action.showHover');
    await until(
        () => find
            .textContaining('Custom description for alula-left',
                findRichText: true)
            .evaluate()
            .isNotEmpty,
        'hover comes from the left root custom data');
    expect(warning(cssId, 'colr-left'), isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    final scssId = await open(scssFile, scssText);
    await suggest('color: rebe', 'rebeccapurple');
    await until(() => warning(scssId, 'colr-scss')?['severity'] == 1,
        'SCSS applies its own error severity');
    expect(processRoots(left), leftProcess,
        reason: 'both dialects reuse the same service');
    expect(warning(cssId, 'colr-left'), isNull);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await open(htmlFile, htmlText);
    await until(
        () => core.lsp.workspaceStatus(left, html: true).state == 'ready',
        'HTML runs separately in the same root');
    final neighbors = processRoots(left);
    expect(neighbors, hasLength(2));
    expect(neighbors.containsAll(leftProcess), isTrue);
    final lessId = await open(lessFile, lessText);
    await suggest('color: rebe', 'rebeccapurple');
    await until(
        () => status(right) == 'ready', 'right stylesheet service is ready');
    expect(processRoots(right), hasLength(1));
    expect(warning(lessId, 'colr-less'), isNull);
    rightConfig(true);
    leftConfig(false);
    await until(
        () =>
            warning(lessId, 'colr-less')?['severity'] == 2 &&
            warning(scssId, 'colr-scss') == null,
        'right LESS validation and left SCSS validation refresh independently');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    expect(await open(cssFile, cssText), cssId);
    rightData.writeAsStringSync('{invalid data');
    await suggest('alula-left:lumi', 'luminous');
    await until(
        () => core.lsp.diagnostics(cssId).any((item) =>
            (item['message'] as String)
                .startsWith('CSS custom data data.json:')),
        'bad data in the right root produces a scoped warning');
    json('right/data.json', custom('alula-right', 'winter-refresh'));
    await suggest('alula-right:wint', 'winter-refresh');
    await until(
        () => core.lsp.diagnostics(cssId).every((item) =>
            !(item['message'] as String).startsWith('CSS custom data')),
        'a changed data file reloads and clears its warning');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await command('workbench.action.editor.changeLanguageMode',
        arguments: 'less');
    await until(() => warning(cssId, 'colr-left')?['source'] == 'less',
        'switching dialect reopens the document on the same language service');
    expect(processRoots(left), neighbors);
    expect(cssFile.readAsBytesSync(),
        utf8.encode('\ufeff${cssText.replaceAll('\n', '\r\n')}'));

    await tester.pumpWidget(const SizedBox.shrink());
    await until(
        () =>
            status(left) == 'idle' &&
            status(right) == 'idle' &&
            core.lsp.workspaceStatus(left, html: true).state == 'idle',
        'closing the workspace stops both stylesheet services');
    expect(processRoots(left), isEmpty);
    expect(processRoots(right), isEmpty);
  }, skip: !native);
}

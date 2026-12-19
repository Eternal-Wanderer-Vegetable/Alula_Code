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
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final hasRuntime = File(p.join(
          'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
      .existsSync();

  testWidgets(
      'native JS and TS validation flows into Problems by project scope',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-tsdiag-');
    final left = Directory(p.join(scratch.path, 'source😀'))..createSync();
    final right = Directory(p.join(scratch.path, 'other'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final workspace = File(p.join(scratch.path, 'both.code-workspace'));
    void settings(
        {bool project = false,
        bool validateJs = true,
        bool includeOther = true}) {
      workspace.writeAsStringSync(jsonEncode({
        'folders': [
          {'path': p.basename(left.path)},
          if (includeOther) {'path': p.basename(right.path)},
        ],
        'settings': {
          'js/ts.implicitProjectConfig.checkJs': true,
          'js/ts.tsserver.experimental.enableProjectDiagnostics': project,
          '[javascript]': {'js/ts.validate.enabled': validateJs},
        },
      }));
    }

    settings();
    final config = File(p.join(left.path, 'tsconfig.json'))
      ..writeAsStringSync(
          '{"compilerOptions":{"allowJs":true,"checkJs":true,"madeUpOption":true}}');
    final js = File(p.join(left.path, 'editor.js'))
      ..writeAsStringSync('const value = 1;\nvalue.leftProblem;\n');
    final entry = File(p.join(left.path, 'entry.ts'))
      ..writeAsStringSync(
          "import { broken } from './cross';\nexport const current = broken;\n");
    final cross = File(p.join(left.path, 'cross.ts'))
      ..writeAsStringSync(
          'const unusedValue = 0;\nexport const broken: number = "bad";\n');
    final other = File(p.join(right.path, 'other.js'))
      ..writeAsStringSync('const value = 1;\nvalue.otherProblem;\n');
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
              {'id': 12, 'path': js.path},
              {'id': 13, 'path': entry.path},
              {'id': 14, 'path': other.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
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
      for (var step = 0; step < 600; step++) {
        if (condition()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(condition(), isTrue, reason: reason);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? result;
      final future = commands.execute(id).then((value) => result = value);
      await until(() => result != null, id);
      expect(await future, CommandExecutionStatus.executed);
    }

    Finder problem(String text) => find.descendant(
          of: find.byKey(const ValueKey('problems-results-focus')),
          matching: find.textContaining(text, findRichText: true),
        );
    Finder tab(String label) => find.text(label, findRichText: true);
    bool shows(String text) => problem(text).evaluate().isNotEmpty;
    AlulaDoc active() => tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first)
        .inputWindow
        .document;
    final native = AlulaCore.load();
    await until(() => native.typescript.status(14)?['alive'] == true,
        'both roots connect');
    await execute('workbench.actions.view.problems');

    await until(
        () =>
            shows('leftProblem') &&
            shows('otherProblem') &&
            shows('Unknown compiler option'),
        'JS and config markers in Problems');
    expect(problem('is not assignable to type'), findsNothing);

    final input = find
        .descendant(
          of: find.byType(RustTextInputField),
          matching: find.byType(EditableText),
        )
        .first;
    await tester.showKeyboard(input);
    for (final member in ['discardedProblem', 'newProblem']) {
      final text = 'const value = 1;\nvalue.$member;\n';
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await until(() => shows('newProblem') && !shows('leftProblem'),
        'only the latest committed JS version is published');
    expect(problem('discardedProblem'), findsNothing);

    settings(project: true);
    await until(
        () => shows('is not assignable to type') && shows('unusedValue'),
        'live project scope includes unopened TS error and suggestion');

    await tester.tap(problem('is not assignable to type').first);
    await until(
        () =>
            tab('cross.ts').evaluate().isNotEmpty &&
            active()
                .readRange(0, maxLenUtf16: 4096)
                .text
                .contains('unusedValue'),
        'Problems opens the unopened TypeScript file');
    await until(
        () => shows('Unknown compiler option'), 'config remains visible');

    final removal = commands.execute('workbench.action.removeRootFolder');
    final picker = find.byKey(const ValueKey('quick-input'));
    await until(() => picker.evaluate().isNotEmpty, 'root picker opens');
    await tester
        .tap(find.descendant(of: picker, matching: find.text('other')).first);
    expect(await removal, CommandExecutionStatus.executed);
    await until(
        () =>
            native.typescript.status(14) == null &&
            !shows('otherProblem') &&
            shows('newProblem'),
        'removed root does not republish; other root retains current markers');

    settings(project: true, validateJs: false, includeOther: false);
    await until(
        () => !shows('newProblem') && shows('is not assignable to type'),
        'disabling JS validation leaves TS diagnostics active');
    expect(native.typescript.status(12)?['alive'], isTrue);

    await tester.tap(find.byKey(const ValueKey('editor-tab-label-editor-13')));
    await execute('typescript.goToProjectConfig');
    await until(
        () => active()
            .readRange(0, maxLenUtf16: 4096)
            .text
            .contains('madeUpOption'),
        'navigation remains available');
    config.writeAsStringSync(
        '{"compilerOptions":{"allowJs":true,"checkJs":true}}');
    cross.writeAsStringSync('export const broken: number = 42;\n');
    await execute('typescript.reloadProjects');
    await until(
        () =>
            !shows('Unknown compiler option') &&
            !shows('is not assignable to type') &&
            !shows('unusedValue'),
        'config reload and source repair clear the old diagnostics');
  }, skip: !hasRuntime);
}

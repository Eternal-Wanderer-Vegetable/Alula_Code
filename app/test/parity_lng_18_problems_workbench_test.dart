import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/problems_table.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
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
  test('tree grouping and table severity have stable UTF-16 range ties', () {
    Map<String, Object?> marker(String root, int severity, int col) => {
          '_resourceUri': 'file:///$root/index.ts',
          'file': 'index.ts',
          'severity': severity,
          'line': 3,
          'character': col,
        };
    final a = marker('a', 2, 1);
    final b = marker('b', 1, 3);
    final c = marker('a', 1, 9);
    final d = marker('a', 1, 3);
    final e = marker('a', 1, 3);
    final rows = [a, b, c, d, e];
    expect(orderProblemRows(rows, table: false), [d, e, c, a, b]);
    expect(orderProblemRows(rows, table: true), [d, e, c, b, a]);
    expect(rows, [a, b, c, d, e]);
    final resumed = marker('alpha', 2, 3)
      ..['_resourcePath'] = '/alpha/index.ts'
      ..['_resourceSeverity'] = 1;
    final zed = marker('z', 1, 3)..['_resourcePath'] = '/z/index.ts';
    // The error was on the previous page. Its remaining warning still
    // belongs to the higher-priority group.
    expect(orderProblemRows([zed, resumed], table: false), [resumed, zed]);
    expect(orderProblemRows([resumed, zed], table: true), [zed, resumed]);
  });

  test('Problems tree uses the runtime collator on decoded resource paths', () {
    expect(compareProblemPaths('/éast/index.ts', '/z/index.ts'), isNegative);
    expect(compareProblemPaths('/alpha/index.ts', '/éast/index.ts'), isNegative);
  }, skip: !const bool.fromEnvironment('intl4x.brittle_i18n_testing'));

  final runtime = Directory(p.join('..', 'scripts', 'html-language-server',
              'node_modules', 'vscode-json-languageservice'))
          .existsSync() &&
      File(p.join(
              'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node'))
          .existsSync();

  testWidgets(
      'JS, TS and JSON share Problems across roots, filters and shrinking pages',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-problems-');
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(String name, String text) => File(p.join(scratch.path, name))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    final workspace = write(
        'demo.code-workspace',
        jsonEncode({
          'folders': [
            {'path': 'left', 'name': 'client'},
            {'path': 'right', 'name': 'server'},
          ],
          'settings': {
            'js/ts.implicitProjectConfig.checkJs': true,
            'js/ts.tsserver.experimental.enableProjectDiagnostics': true,
            // This project has no dependencies. A background typings update
            // invalidates the diagnostic snapshot and its page cursor.
            'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
            'problems.defaultViewMode': 'table',
            'json.schemas': [
              {
                'fileMatch': ['*data.json'],
                'schema': {
                  'required': ['missingField']
                }
              }
            ],
          },
        }));
    write('left/tsconfig.json',
        '{"compilerOptions":{"allowJs":true,"checkJs":true,"noEmit":true}}');
    final left = write('left/main.js', '\ufeff// 😀\r\n(1).leftProblem;\r\n');
    final right = write('right/main.js', '// @ts-check\n(1).rightProblem;\n');
    final entry = write('left/entry.ts', 'export const ok = 1;\n');
    final json = write('right/data.json', '{"title":"😀"}\n');
    final unopened = write('left/batch.ts',
        List.generate(130, (i) => 'void missingSymbol$i;').join('\n'));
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
            'active': 15,
            'docs': [
              {'id': 12, 'path': left.path},
              {'id': 13, 'path': entry.path},
              {'id': 14, 'path': right.path},
              {'id': 15, 'path': json.path},
            ]
          }
        ],
      });
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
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
    )));
    final filter = find.byKey(const ValueKey('problems-text-filter'));
    final results = find.byKey(const ValueKey('problems-results-focus'));
    final next = find.byKey(const ValueKey('problems-workspace-next-page'));
    final first = find.byKey(const ValueKey('problems-workspace-first-page'));
    final table = find.byKey(const ValueKey('problems-table'));
    Finder row(String text) => find.descendant(
        of: results, matching: find.textContaining(text, findRichText: true));
    int total() => tester
        .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
        .problems
        .total;
    Future<void> until(bool Function() condition, String reason) async {
      for (var i = 0; i < 700; i++) {
        if (condition()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      fail(
          '$reason, total=${total()}, rows=${tester.widgetList<Text>(find.descendant(of: results, matching: find.byType(Text))).take(22).map((w) => w.data ?? w.textSpan?.toPlainText())}');
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? status;
      final result = commands.execute(id).then((value) => status = value);
      await until(() => status != null, id);
      expect(await result, CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> query(String value) async {
      await tester.enterText(filter, value);
      await tester.pumpAndSettle();
    }

    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    final core = AlulaCore.load();
    const mainJsIds = [12, 14];
    await until(
        () => mainJsIds
            .every((id) => core.typescript.status(id)?['alive'] == true),
        'both roots connected');
    await execute('workbench.actions.view.problems');
    await until(() => next.evaluate().isNotEmpty && total() == 133,
        '130 unopened TS, two JS errors and a JSON warning');
    expect(table, findsOneWidget);
    await tester.pumpAndSettle();
    String? counts() => tester
        .widget<Text>(find.byKey(const ValueKey('problems-filter-count')))
        .data;
    expect(counts(), '131 / 133');
    expect(
        find.byWidgetPredicate((widget) =>
            widget.key.toString().contains('editor-tab-label-editor-')),
        findsNWidgets(4));
    await query('@source:ts 2339');
    expect(find.text('2 / 133'), findsOneWidget);
    expect(row('client/main.js'), findsOneWidget);
    expect(row('server/main.js'), findsOneWidget);
    await ctrl(LogicalKeyboardKey.arrowDown);
    await ctrl(LogicalKeyboardKey.keyC);
    Map marker() => (jsonDecode(copied!) as List).single as Map;
    expect(marker()['resource'], endsWith('/left/main.js'));
    expect(marker()['severity'], 8);
    expect(marker()['source'], 'ts');
    expect(marker()['code'].toString(), '2339');
    expect(marker()['startLineNumber'], 2);
    expect(marker()['startColumn'], 5);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    await ctrl(LogicalKeyboardKey.keyC);
    expect(marker()['resource'], endsWith('/right/main.js'));
    expect(marker()['message'], contains('rightProblem'));
    await execute(
        'workbench.actions.table.workbench.panel.markers.view.viewAsTree');
    expect(tester.widget<Focus>(results).focusNode!.hasFocus, isTrue);
    expect(table, findsNothing);
    // Switching views can overlap a project refresh. Collapse the two
    // published groups, not an intermediate tree missing the second root.
    await until(
        () =>
            total() == 133 &&
            row('leftProblem').evaluate().isNotEmpty &&
            row('rightProblem').evaluate().isNotEmpty,
        'both JS groups republished in the tree');
    await execute(
        'workbench.actions.treeView.workbench.panel.markers.view.collapseAll');
    expect(row('leftProblem'), findsNothing);
    expect(row('rightProblem'), findsNothing);
    expect(tester.widget<Focus>(results).focusNode!.hasFocus, isTrue);
    await query('leftProblem');
    await ctrl(LogicalKeyboardKey.arrowDown);
    expect(row('leftProblem'), findsOneWidget);
    await query('missingField');
    await ctrl(LogicalKeyboardKey.arrowDown);
    await ctrl(LogicalKeyboardKey.keyC);
    expect(marker()['resource'], endsWith('/right/data.json'));
    expect(marker()['severity'], 4);
    expect(row('missingField'), findsOneWidget);
    await execute(
        'workbench.actions.workbench.panel.markers.view.toggleWarnings');
    expect(find.text('没有匹配的诊断'), findsOneWidget);
    await tester.tap(find.text('清除筛选'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(filter).focusNode!.hasPrimaryFocus, isTrue);
    for (final id in mainJsIds) {
      expect(core.typescript.status(id)?['typeAcquisitionEnabled'], isFalse,
          reason: 'automatic typings acquisition for main.js ($id)');
    }
    expect(counts(), '131 / 133');
    expect(tester.widget<TextButton>(next).onPressed, isNotNull);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(first, findsOneWidget);
    expect(find.text('5 / 133'), findsOneWidget);
    await tester.tap(first);
    await tester.pumpAndSettle();
    await query('missingSymbol129');
    await ctrl(LogicalKeyboardKey.arrowDown);
    expect(row('missingSymbol129'), findsOneWidget);
    await ctrl(LogicalKeyboardKey.keyC);
    expect(marker()['resource'], endsWith('/left/batch.ts'));
    unopened.writeAsStringSync('void stillMissing;\n');
    await execute('typescript.reloadProjects');
    await until(
        () => total() == 4 && find.text('没有匹配的诊断').evaluate().isNotEmpty,
        'repaired page drops stale selection');
    expect(next, findsNothing);
    expect(first, findsNothing);
    expect(tester.widget<Focus>(results).focusNode!.hasFocus, isTrue);
    copied = null;
    await ctrl(LogicalKeyboardKey.keyC);
    expect(copied, isNull);
    await query('stillMissing');
    expect(row('stillMissing'), findsOneWidget);
    unopened.deleteSync();
    await execute('typescript.reloadProjects');
    await until(
        () => total() == 3 && find.text('没有匹配的诊断').evaluate().isNotEmpty,
        'deleted unopened file is removed');
    await tester.tap(find.text('清除筛选'));
    await tester.pumpAndSettle();
    expect(row('missingField'), findsOneWidget);
    expect(tester.widget<TextField>(filter).focusNode!.hasPrimaryFocus, isTrue);
    expect(left.readAsBytesSync(),
        utf8.encode('\ufeff// 😀\r\n(1).leftProblem;\r\n'));
  },
      skip: !runtime,
      variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/diagnostic_navigation_peek.dart';
import 'package:alula_app/workbench/status_bar.dart';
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
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const _script = 'import { Item } from "./lib";\n'
    'export const value: Item = { /* 😀 */ name: 1 };\n'
    'materialize(2);\n';
const _library = 'export interface Item { /* 😀 */ name: string }\n'
    'export function materialize(x: number) { return x; }\n';

void main() {
  setUp(mockNativeDragDrop);
  final runtime = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();

  testWidgets('F8 follows live problems.sortOrder for mixed CSS diagnostics',
      (tester) async {
    const text = '/* 😀 */ .demo {\n  colr: red;\n  margin: 0px;\n}\n';
    final bytes = utf8.encode('\ufeff${text.replaceAll('\n', '\r\n')}');
    final scratch = Directory.systemTemp.createTempSync('alula-mixed-css-');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final root = Directory(p.join(scratch.path, 'root'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final file = File(p.join(root.path, 'sample.css'))..writeAsBytesSync(bytes);
    final settings = File(p.join(profile.path, 'settings.json'));
    void configure(String order) {
      settings.writeAsStringSync(jsonEncode({
        'problems.sortOrder': order,
        'css.lint.unknownProperties': 'warning',
        'css.lint.zeroUnits': 'error',
        // A visible, independent signal that the same settings file reloaded.
        'editor.folding': order == 'position',
      }));
    }

    configure('severity');
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 563018,
            'docs': [
              {'id': 563018, 'path': file.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1540, 1120);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late CommandService navCommands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        onCommandServiceReady: (value) => navCommands = value,
        autoFolder: root.path,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));

    final field = find.byType(RustTextInputField);
    final editable =
        find.descendant(of: field, matching: find.byType(EditableText)).first;
    RustTextInputField editor() => tester.widget<RustTextInputField>(field);
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    final peek = find.byType(DiagnosticNavigationPeek);
    int total() => tester
        .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
        .problems
        .total;
    Future<void> until(bool Function() ready, String reason) async {
      for (var pass = 0; !ready() && pass < 620; pass++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(ready(), isTrue, reason: reason);
    }

    Future<void> waitFor(String order) => until(
        () =>
            editable.evaluate().isNotEmpty &&
            editor().enableCodeFolding == (order == 'position') &&
            total() == 2,
        'CSS diagnostics and $order settings');

    await waitFor('severity');
    final opening = navCommands.execute('workbench.actions.view.problems');
    await tester.pumpAndSettle();
    expect(await opening, CommandExecutionStatus.executed);
    final document = editor().inputWindow.document;
    final version = document.version;
    const warning = (code: 'unknownProperties', severity: 2, token: 'colr');
    const error = (code: 'zeroUnits', severity: 1, token: '0px');
    for (final order in ['severity', 'position']) {
      if (order == 'position') {
        configure(order);
        await waitFor(order);
      }
      await tester.showKeyboard(editable);
      tester.testTextInput.updateEditingValue(controller()
          .value
          .copyWith(selection: const TextSelection.collapsed(offset: 0)));
      await tester.pumpAndSettle();
      final expected =
          order == 'position' ? [warning, error] : [error, warning];
      final visited = <String>[];
      for (final (back, rank) in [
        (false, 1),
        (false, 2),
        (false, 1),
        (true, 2),
        (true, 1),
      ]) {
        await tester.showKeyboard(editable);
        if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f8);
        if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        final marker = expected[rank - 1];
        for (var i = 0; i < 100; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (controller().selection.textInside(text) == marker.token) break;
          await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 12)));
        }
        await tester.pump(const Duration(milliseconds: 50));
        await tester.pumpAndSettle(
          const Duration(milliseconds: 16),
          EnginePhase.sendSemanticsUpdate,
          const Duration(seconds: 3),
        );
        expect(navCommands.context['markersNavigationVisible'], isTrue);
        expect(navCommands.context['editorTextFocus'], isTrue);
        expect(peek, findsOneWidget);
        final selection = controller().selection;
        expect(selection.start, text.indexOf(marker.token));
        expect(selection.textInside(text), marker.token);
        final detail = tester.widget<DiagnosticNavigationPeek>(peek);
        expect(detail.source, 'css');
        expect(detail.code, marker.code);
        expect(detail.severity, marker.severity);
        expect(detail.ordinal, rank);
        expect(detail.total, 2);
        expect(detail.isStale, isFalse);
        expect(detail.message, isNotEmpty);
        expect(find.byKey(const ValueKey('diagnostic-peek-message')),
            findsOneWidget);
        expect(find.byKey(const ValueKey('rust-editor-inline-overlay')),
            findsOneWidget);
        visited.add(selection.textInside(text));
      }
      debugPrint(
          'P08 LNG-18 $order F8 x3 Shift+F8 x2 $visited details=${visited.length}');
      if (order == 'severity') {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester
            .tap(find.descendant(of: peek, matching: find.byMaterialTooltip('关闭诊断详情')));
      }
      await tester.pumpAndSettle();
      expect(peek, findsNothing);
      expect(navCommands.context['markersNavigationVisible'], isFalse);
      expect(navCommands.context['editorTextFocus'], isTrue);
      expect(editor().inputWindow.document.id, document.id);
      expect(document.version, version);
      expect(document.resync().content, text);
      expect(document.isDirty, isFalse);
      expect(file.readAsBytesSync(), bytes);
    }

    controller().selection = const TextSelection.collapsed(offset: 0);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f8);
    await until(() => peek.evaluate().isNotEmpty, 'CSS warning reopened');
    final warningDetail = tester.widget<DiagnosticNavigationPeek>(peek);
    expect(warningDetail.code, warning.code);
    final old = warningDetail.onQuickFix!;
    await tester
        .tap(find.descendant(of: peek, matching: find.byMaterialTooltip('快速修复')));
    final choice = find.text("Rename to 'color'");
    await until(() => choice.evaluate().isNotEmpty, 'CSS fixes from details');
    await tester.pumpAndSettle();
    await tester.tap(choice);
    final apply =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
    await until(() => apply.evaluate().isNotEmpty, 'CSS preview');
    await tester.pumpAndSettle();
    await tester.tap(apply);
    final fixed = text.replaceFirst('colr', 'color');
    await until(
        () =>
            document.resync().content == fixed &&
            total() == 1 &&
            peek.evaluate().isEmpty,
        'CSS edit invalidated the old warning');
    expect(document.isDirty, isTrue);
    expect(file.readAsBytesSync(), bytes);
    expect(await navCommands.execute('editor.undo'),
        CommandExecutionStatus.executed);
    await until(
        () => document.resync().content == text && total() == 2, 'CSS undo');
    old();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-input')), findsNothing);
    expect(apply, findsNothing);
    expect(document.version, greaterThan(version));
    expect(document.isDirty, isFalse);
    expect(document.resync().content, text);
    expect(file.readAsBytesSync(), bytes);
  },
      skip: !runtime ||
          !Directory(p.join(
                  '..', 'scripts', 'html-language-server', 'node_modules'))
              .existsSync(),
      variant: const TargetPlatformVariant({TargetPlatform.windows}));
  testWidgets(
      'F8, related locations, panel fixes and decorations share a TS snapshot',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-tsfix-');
    final root = Directory(p.join(scratch.path, '修复😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    File write(Directory parent, String name, String text) =>
        File(p.join(parent.path, name))..writeAsStringSync(text);

    String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
    final inputFile = write(root, 'entry.ts', disk(_script));
    write(root, 'lib.ts', disk(_library));
    write(root, 'tsconfig.json',
        '{"compilerOptions":{"module":"Preserve","moduleResolution":"Bundler","strict":true}}');
    write(
        profile,
        'settings.json',
        jsonEncode({
          'editor.quickSuggestions': false,
          'editor.tabSize': 2,
          'js/ts.tsserver.automaticTypeAcquisition.enabled': false,
          'js/ts.preferences.quoteStyle': 'double',
        }));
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
            'active': 435001,
            'docs': [
              {'id': 435001, 'path': inputFile.path}
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1540, 1120);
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
      for (var pass = 0; !condition() && pass < 620; pass++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 12)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(condition(), isTrue, reason: reason);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? status;
      final result = commands.execute(id).then((value) => status = value);
      await until(() => status != null, id);
      expect(await result, CommandExecutionStatus.executed);
    }

    final editor = find.byType(RustTextInputField).first;
    final editable =
        find.descendant(of: editor, matching: find.byType(EditableText)).first;
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(editor).inputWindow.document;
    final preview =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-dialog'));
    final apply =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
    await until(
        () => commands.isEnabled('editor.action.quickFix'), 'TS attached');
    final original = document();
    final peek = find.byType(DiagnosticNavigationPeek);
    DiagnosticNavigationPeek detail() =>
        tester.widget<DiagnosticNavigationPeek>(peek);
    int total() => tester
        .widget<AlulaStatusBar>(find.byType(AlulaStatusBar))
        .problems
        .total;
    final problems = find.byKey(const ValueKey('problems-results-focus'));
    Finder row(String text) => find.descendant(
        of: problems, matching: find.textContaining(text, findRichText: true));
    Future<void> step({bool back = false}) async {
      await tester.showKeyboard(editable);
      if (back) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f8);
      if (back) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(peek, findsOneWidget);
    }

    await execute('workbench.actions.view.problems');
    await until(() => total() == 2 && row('materialize').evaluate().isNotEmpty,
        'TS2322 and TS2304');
    expect(row('lib.ts (1,'), findsOneWidget);
    await step();
    expect(detail().code, '2322');
    expect(detail().severity, 1);
    expect(detail().ordinal, 1);
    expect(detail().total, 2);
    expect(controller().selection.textInside(_script), 'name');
    expect(
        tester.widget<RustTextInputField>(editor).rangeDecorations.any((d) =>
            d.documentVersion == original.version &&
            d.startUtf16 == _script.indexOf('name') &&
            d.endUtf16 == _script.indexOf('name') + 4 &&
            d.underlineColor == const Color(0xFFFF5370)),
        isTrue);
    final beforeReload = detail().onQuickFix!;
    await execute('typescript.reloadProjects');
    await until(() => total() == 2 && peek.evaluate().isEmpty,
        'reload invalidates the previous diagnostic');
    beforeReload();
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('quick-input'));
    expect(picker, findsNothing);
    await step();
    expect(detail().ordinal, 1);
    await step(back: true);
    expect(detail().ordinal, 2);
    expect(detail().code, '2304');
    Future<void> permission(bool readOnly) async {
      final result = await tester.runAsync(() => Platform.isWindows
          ? Process.run('attrib', [readOnly ? '+R' : '-R', inputFile.path])
          : Process.run('chmod', [readOnly ? '444' : '644', inputFile.path]));
      expect(result!.exitCode, 0);
    }

    await permission(true);
    try {
      detail().onQuickFix!();
      await until(
          () => find
              .textContaining('只读文件，无法应用快速修复', findRichText: true)
              .evaluate()
              .isNotEmpty,
          'read-only quick fix blocked');
      expect(picker, findsNothing);
      expect(controller().selection.textInside(_script), 'materialize');
    } finally {
      await permission(false);
    }
    await step();
    expect(detail().ordinal, 1);
    final link = find.descendant(of: peek, matching: find.byType(TextButton));
    await tester.ensureVisible(link);
    await tester.tap(link);
    await until(
        () =>
            document().id != original.id &&
            controller().selection.textInside(_library) == 'name',
        'exact related range');
    expect(controller().selection.start, _library.indexOf('name'));
    expect(peek, findsNothing);
    await tester
        .tap(find.byKey(const ValueKey('editor-tab-label-editor-435001')));
    await until(
        () => document().id == original.id && total() == 2, 'back to entry');
    final filter = find.byKey(const ValueKey('problems-text-filter'));
    await tester.enterText(filter, '2304');
    await tester.pumpAndSettle();
    // Opening lib.ts can invalidate the previous snapshot while the filter
    // settles. Wait for the matching diagnostic, not just an empty frame.
    await until(() => row('materialize').evaluate().isNotEmpty,
        'filtered TS2304 after returning to entry.ts');
    expect(row('materialize'), findsOneWidget);
    expect(row('lib.ts (1,'), findsNothing);
    expect(total(), 2);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    final choice = find.textContaining(
        RegExp('Update import|Add import|Import .* from'),
        findRichText: true);
    await until(
        () => choice.evaluate().isNotEmpty, 'focused diagnostic quick fixes');
    await tester.tap(choice.first);
    await until(() => preview.evaluate().isNotEmpty, 'versioned edit preview');
    await tester.tap(apply);
    await until(
        () =>
            original.resync().content.contains('Item, materialize') &&
            total() == 1,
        'one diagnostic after import');
    expect(row('materialize'), findsNothing);
    expect(find.text('没有匹配的诊断'), findsOneWidget);
    await tester.enterText(filter, '');
    await tester.pumpAndSettle();
    await step();
    expect(detail().code, '2322');
    await execute('workbench.action.splitEditorRight');
    await tester.pumpAndSettle();
    final views = find.byType(RustTextInputField);
    expect(views, findsNWidgets(2));
    bool marked(RustTextInputField view) => view.rangeDecorations
        .any((d) => d.underlineColor == const Color(0xFFFF5370));
    expect(tester.widgetList<RustTextInputField>(views).every(marked), isTrue);
    expect(total(), 1);
    await step();
    final old = detail().onQuickFix!;
    await tester.showKeyboard(editable);
    final repaired =
        original.resync().content.replaceFirst('name: 1', 'name: "ok"');
    tester.testTextInput.updateEditingValue(TextEditingValue(
        text: repaired,
        selection: TextSelection.collapsed(offset: repaired.length)));
    await tester.pump();
    await until(
        () => total() == 0 && peek.evaluate().isEmpty, 'no stale marker');
    expect(tester.widgetList<RustTextInputField>(views).any(marked), isFalse);
    old();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick-input')), findsNothing);
    expect(original.resync().content, repaired);
    expect(inputFile.readAsBytesSync(), utf8.encode(disk(_script)));
  },
      skip: !runtime,
      variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

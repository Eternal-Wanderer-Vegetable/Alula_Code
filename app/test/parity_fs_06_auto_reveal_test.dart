import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/explorer_view_rules.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  test('reveal exclusions match absolute paths and conditional siblings', () {
    final root = p.absolute('workspace');
    final absolute = p.join(root, 'generated', 'locked.txt');
    final rules = ExplorerRevealExcludes(ConfigurationLayers(
      user: {
        'explorer.autoRevealExclude': {
          absolute: true,
          '**/*.js': {'when': r'$(basename).ts'},
        },
      },
      workspace: const {
        'explorer.autoRevealExclude': {'**/node_modules': false},
      },
    ));
    final generated = p.join(root, 'lib', 'example.js');
    expect(rules.matches(absolute, root), isTrue);
    expect(rules.matches(generated, root), isFalse);
    expect(
      rules.matches(generated, root,
          hasSibling: (name) => name == 'example.ts'),
      isTrue,
    );
    expect(rules.matches(p.join(root, 'node_modules'), root), isFalse);
    expect(rules.matches(p.join(root, 'bower_components'), root), isTrue);
  });

  testWidgets(
      'FS-06 follows the active resource using the pinned reveal fixture',
      (tester) async {
    await runZoned(() => _checkAutoReveal(tester),
        zoneValues: {#test.allowFormatting: true});
  });
}

Future<void> _checkAutoReveal(WidgetTester tester) async {
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/fs-06/auto-reveal.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final temp = Directory.systemTemp.createTempSync('alula-auto-reveal-');
  final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
  String path(String name) =>
      p.normalize(p.joinAll([workspace.path, ...name.split('/')]));
  final settingsFile = File(p.join(temp.path, 'settings.json'));
  final userSettings = <String, dynamic>{};
  final manifest = File(path('parity.code-workspace'))
    ..writeAsStringSync(jsonEncode({
      'folders': [
        for (final name in fixture['folders'] as List) {'path': name}
      ],
      'settings': fixture['workspaceSettings'],
    }));

  final contents = fixture['contents'] as Map<String, dynamic>;
  for (final name in (fixture['files'] as List).cast<String>()) {
    File(path(name))
      ..createSync(recursive: true)
      ..writeAsStringSync(contents[name] as String? ?? name);
  }
  tester.view.physicalSize = const Size(1100, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() => temp.delete(recursive: true));
  });

  late CommandService commands;
  await tester.pumpWidget(MaterialApp(
    home: WorkbenchPage(
      autoFolder: manifest.path,
      layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
      sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
      keybindingsStore: KeybindingsStore(path: p.join(temp.path, 'keys.json')),
      recentHistoryPath: p.join(temp.path, 'recent.json'),
      onCommandServiceReady: (service) => commands = service,
    ),
  ));
  await tester.pumpAndSettle();

  final tree = find.byKey(const ValueKey('explorer-tree-focus'));
  final scroll = tester
      .widget<CustomScrollView>(find.descendant(
        of: tree,
        matching: find.byType(CustomScrollView),
      ))
      .controller!;
  Finder row(String name) => find.descendant(
        of: tree,
        matching: find.byWidgetPredicate((widget) {
          final key = widget.key;
          if (key is! ValueKey<(String, String)>) return false;
          final (root, resource) = key.value;
          return nativeTestPath(root) ==
                  nativeTestPath(path(name.split('/').first)) &&
              nativeTestPath(resource) == nativeTestPath(path(name));
        }),
      );
  void expectSelected(String name, Object step) {
    expect(
      find.descendant(
        of: row(name),
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.selected == true,
        ),
      ),
      findsOneWidget,
      reason: '$step',
    );
  }

  Future<void> open(String name) async {
    final pending = commands.execute('workbench.action.files.openFile');
    await tester.pumpAndSettle();
    final input = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(input, path(name));
    await tester.tap(find.widgetWithText(FilledButton, '打开'));
    await tester.pumpAndSettle();
    expect(await pending, CommandExecutionStatus.executed);
    final editor =
        tester.widget<RustTextInputField>(find.byType(RustTextInputField));
    expect(editor.inputWindow.document.resync().content, name);
    expect(editor.focusNode?.hasFocus, isTrue);
  }

  for (final step in (fixture['steps'] as List).cast<Map<String, dynamic>>()) {
    final previousOffset = scroll.offset;
    if (step['settings'] case final Map<String, dynamic> change) {
      userSettings.addAll(change);
      settingsFile.writeAsStringSync(jsonEncode(userSettings));
      await tester.tap(find.byMaterialTooltip('刷新资源管理器'));
      await tester.pumpAndSettle();
    }
    if (step['open'] case final String name) await open(name);
    if (step['manual'] == true) {
      expect(
        await commands
            .execute('workbench.files.action.showActiveFileInExplorer'),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
      expect(tester.widget<Focus>(tree).focusNode?.hasFocus, isTrue);
    }
    if (step['selection'] case final String name) expectSelected(name, step);
    if (step['collapsed'] case final String name) {
      expect(
        find.descendant(
          of: row('z-root/$name'),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.expanded == false,
          ),
        ),
        findsOneWidget,
        reason: '$step',
      );
    }
    if (step['noScroll'] == true) expect(scroll.offset, previousOffset);
    if (step['offscreenSelected'] case final String name) {
      expect(row(name).hitTestable(), findsNothing);
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expectSelected(name, step);
      scroll.jumpTo(previousOffset);
      await tester.pumpAndSettle();
    }
    if (step['scrolled'] == true) {
      expect(scroll.offset, isNot(previousOffset), reason: '$step');
      expect(row(step['selection'] as String).hitTestable(), findsOneWidget);
    }
  }

  // Explicit tab/command arguments resolve against the requested resource,
  // even while another editor owns focus.
  expect(
    await commands.execute('revealInExplorer',
        arguments: path('a-root/beta/same.txt')),
    CommandExecutionStatus.executed,
  );
  await tester.pumpAndSettle();
  expectSelected('a-root/beta/same.txt', 'explicit reveal of another tab');
  expect(
    tester
        .widget<RustTextInputField>(find.byType(RustTextInputField))
        .inputWindow
        .document
        .resync()
        .content,
    'z-root/alpha/same.txt',
  );
}

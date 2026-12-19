import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/command_history.dart';
import 'package:alula_app/workbench/command_history_store.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/sidebar_view_locations.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late CommandService commands;
  late CommandHistoryStore history;
  late LayoutStore layoutStore;
  late SessionStore sessionStore;
  const activeEditors = 'workbench.action.showEditorsInActiveGroup';
  const recentEditors = 'workbench.action.showAllEditorsByMostRecentlyUsed';

  setUp(() {
    temp = Directory.systemTemp.createTempSync('alula-quick-contributions-');
    history = CommandHistoryStore(path: '${temp.path}/history.json');
    layoutStore = LayoutStore(path: '${temp.path}/layout.json');
    sessionStore = SessionStore(path: '${temp.path}/session.json');
  });

  Future<void> mount(WidgetTester tester) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => temp.delete(recursive: true));
    });
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        layoutStore: layoutStore,
        sessionStore: sessionStore,
        keybindingsStore: KeybindingsStore(path: '${temp.path}/keys.json'),
        commandHistoryStore: history,
        onCommandServiceReady: (value) => commands = value,
      ),
    ));
    await tester.pumpAndSettle();
  }

  final picker = find.byKey(const ValueKey('quick-input'));
  final input = find.descendant(of: picker, matching: find.byType(TextField));
  Finder row(String label) =>
      find.descendant(of: picker, matching: find.byKey(ValueKey('qi-$label')));

  Future<void> run(WidgetTester tester, String id, {Object? arguments}) async {
    expect(await commands.execute(id, arguments: arguments),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
  }

  Future<void> query(WidgetTester tester, String value) async {
    await tester.enterText(input, value);
    await tester.pumpAndSettle();
  }

  Future<void> dismiss(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
  }

  testWidgets(
      'F1 resolves canonical and old IDs, deduplicates MRU and opens views',
      (tester) async {
    final layout = WorkbenchLayout();
    addTearDown(layout.dispose);
    expect(layout.moveSidebarView('search', panelSidebarViewLocation), isTrue);
    layoutStore.save(layout.root);
    history.save(CommandHistory(commandIds: [
      'file.save',
      saveFileCommandId,
      'view.commandPalette',
    ]));
    await mount(tester);
    final editor = tester
        .widget<RustTextInputField>(find.byType(RustTextInputField).first);
    editor.focusNode!.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    await query(tester, 'file.save');
    expect(row('文件: 保存'), findsOneWidget);
    expect(find.descendant(of: picker, matching: find.text('Ctrl+S')),
        findsOneWidget);
    await query(tester, quickOpenViewCommandId);
    expect(row('查看: 快速打开视图'), findsNothing);
    await query(tester, openViewCommandId);
    expect(row('查看: 打开视图'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, 'view ');
    expect(history.load().commandIds,
        [openViewCommandId, saveFileCommandId, showCommandsCommandId]);

    await query(tester, 'view 面板');
    expect(row('搜索'), findsOneWidget);
    expect(row('问题'), findsOneWidget);
    expect(row('资源管理器'), findsNothing);
    await query(tester, 'view 没有此视图');
    expect(find.text('没有匹配的视图'), findsOneWidget);
    await dismiss(tester);
    expect(editor.focusNode!.hasFocus, isTrue);

    await run(tester, quickOpenCommandId, arguments: 'view 搜索');
    expect(row('搜索'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'workbench search view');
  });

  testWidgets('editor prefixes select the right group, order and focus',
      (tester) async {
    final layout = defaultLayout()
      ..splitLeaf('editor', 'editor-2', Axis.horizontal);
    layoutStore.save(layout);
    final files = [
      for (final name in ['alpha', 'bravo', 'charlie'])
        File('${temp.path}/$name.txt')..writeAsStringSync('$name fixture\n'),
    ];
    sessionStore.save({
      'v': 1,
      'workspace': temp.path,
      'focused': 'editor',
      'groups': [
        {
          'region': 'editor',
          'active': 11,
          'docs': [
            {'id': 10, 'path': files[0].path},
            {'id': 11, 'path': files[1].path},
          ],
        },
        {
          'region': 'editor-2',
          'active': 12,
          'docs': [
            {'id': 12, 'path': files[2].path},
          ],
        },
      ],
    });
    await mount(tester);
    final before = FocusManager.instance.primaryFocus;
    double y(String name) => tester.getTopLeft(row('$name.txt')).dy;
    Future<void> switchPrefix(String value) async {
      await tester.enterText(input, value);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, value);
    }

    await run(tester, activeEditors);
    expect(row('charlie.txt'), findsNothing);
    expect(y('bravo'), lessThan(y('alpha')));
    await switchPrefix('edt ');
    expect(y('alpha'), lessThan(y('bravo')));
    expect(y('bravo'), lessThan(y('charlie')));
    await switchPrefix('edt mru ');
    expect(y('bravo'), lessThan(y('alpha')));
    await switchPrefix('?');
    final mode = find.text('按标签顺序显示所有编辑器');
    await tester.scrollUntilVisible(mode, 100,
        scrollable: find.descendant(
            of: find.descendant(of: picker, matching: find.byType(ListView)),
            matching: find.byType(Scrollable)));
    expect(mode, findsOneWidget);
    expect(find.text('按最近使用顺序显示活动组编辑器'), findsOneWidget);
    await dismiss(tester);
    expect(FocusManager.instance.primaryFocus, same(before));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyP);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, 'edt ');
    await query(tester, 'edt charlie');
    expect(row('alpha.txt'), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 650));
    expect(sessionStore.tryLoad()?['focused'], 'editor-2');

    await run(tester, recentEditors);
    expect(y('charlie'), lessThan(y('bravo')));
    await dismiss(tester);
  });

  testWidgets('Ctrl+Q quick view cycles before accepting on release',
      (tester) async {
    await mount(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(input, findsNothing);
    expect(
        tester.widget<Container>(row('资源管理器')).color, const Color(0xFF297AA0));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await tester.pumpAndSettle();
    expect(tester.widget<Container>(row('搜索')).color, const Color(0xFF297AA0));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'workbench search view');
  });

  test('Quick Access keeps platform-specific keybindings separate', () {
    final windows = KeybindingSet.load(platform: TargetPlatform.windows);
    final linux = KeybindingSet.load(platform: TargetPlatform.linux);
    final mac = KeybindingSet.load(platform: TargetPlatform.macOS);
    expect(windows.shortcutFor(quickOpenViewCommandId), 'Ctrl+Q');
    expect(linux.shortcutFor(quickOpenViewCommandId), isNull);
    expect(mac.shortcutFor(quickOpenViewCommandId), 'Ctrl+Q');
    expect(windows.shortcutFor(showAllEditorsCommandId), 'Ctrl+K Ctrl+P');
    expect(linux.shortcutFor(showAllEditorsCommandId), 'Ctrl+K Ctrl+P');
    expect(mac.commandForChord(parseChord('cmd+alt+tab')!),
        showAllEditorsCommandId);
  });
}

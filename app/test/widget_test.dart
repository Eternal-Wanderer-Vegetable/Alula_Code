// 工作台 UI 冒烟测试：应用能构建并进入 W1 工作台（标题栏 + 五大区），
// 核心加载成功时状态栏就绪；autoFolder 打开 fixture 工程后文件树自动装载根目录条目。
import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/main.dart';
import 'package:alula_app/workbench/product_icons.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_grid.dart' show WorkbenchGrid;
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/recent_history_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/window_chrome_configuration.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'helpers/temp_repo.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';

import 'helpers/explorer_preview.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

Future<void> _waitForWidget(
  WidgetTester tester,
  Finder finder, {
  required String reason,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final stopwatch = Stopwatch()..start();
  while (finder.evaluate().isEmpty && stopwatch.elapsed < timeout) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await tester.pump();
  }
  expect(finder, findsOneWidget, reason: reason);
}

/// 带修饰键的按键（tester.sendKeyEvent 在本 SDK 版本无修饰键参数）。
Future<void> pressChord(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool control = false,
  bool shift = false,
  bool alt = false,
}) async {
  if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyEvent(key);
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

Future<void> setFileReadOnlyForTest(File file, bool value) async {
  final result = Platform.isWindows
      ? await Process.run('attrib', [value ? '+R' : '-R', file.path])
      : await Process.run('chmod', [value ? 'a-w' : 'u+w', file.path]);
  if (result.exitCode != 0) {
    throw StateError('设置只读属性失败：${result.stderr}');
  }
}

Directory createP025Workspace(Directory temp, {String content = 'seed\n'}) {
  final workspace = Directory('${temp.path}/p02.5-workspace')..createSync();
  File('${workspace.path}/note.txt').writeAsStringSync(content);
  return workspace;
}

Future<void> openP025Note(
  WidgetTester tester,
  Directory workspace,
  LayoutStore layout,
  SessionStore session,
  KeybindingsStore keybindings,
) async {
  mockNativeDragDrop();
  addTearDown(() => flushLocalHistory(tester, File(session.resolvePath()).parent));
  await tester.pumpWidget(AlulaApp(
    autoFolder: workspace.path,
    layoutStore: layout,
    sessionStore: session,
    keybindingsStore: keybindings,
  ));
  await Future<void>.delayed(const Duration(milliseconds: 700));
  await tester.pump();
  await tester.tap(find.text('note.txt').first);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  await tester.pump();
}

/// 仓库相对的 fixture 工程（CI 是 Linux，不能写死 Windows 绝对路径）。
// 换行符（字符串拼接用，避免脚本转义问题）
const String kNL = '\n';

final fixtureRoot = '${Directory.current.path}/test/fixtures/rust-mini';

void main() {
  // 布局与会话 journal 都指向临时文件：测试不读写真实 ~/.alula/*
  late Directory tmp;
  late LayoutStore store;
  late SessionStore session;
  late KeybindingsStore keybindings;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('alula_widget_test');
    final base = tmp.path.replaceAll(r'\', '/');
    store = LayoutStore(path: '$base/layout.json');
    session = SessionStore(path: '$base/session.json');
    keybindings = KeybindingsStore(path: '$base/keybindings.json');
  });
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  testWidgets('应用构建并显示工作台（W1 布局骨架）', (tester) async {
    await tester.pumpWidget(AlulaApp(
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar)).windowTitle,
      contains('Alula Code'),
      reason: '默认工作台标题包含应用名',
    );
    expect(find.text('文件(F)'), findsOneWidget); // 标题栏菜单与 mnemonic
    await tester.tap(find.text('查看(V)'));
    await tester.pumpAndSettle();
    expect(find.text('外观(A)'), findsOneWidget);
    await tester.tap(find.text('外观(A)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('切换侧栏(S)'), findsOneWidget,
        reason: '工作台菜单应提供真实的 View > Appearance 子菜单');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('editor-group-more-actions-editor')));
    await tester.pumpAndSettle();
    expect(find.text('校验一致性'), findsOneWidget,
        reason: '编辑器的更多操作菜单应提供「校验一致性」');
    expect(find.byIcon(ProductIcons.resolve('explorer-view-icon')), findsOneWidget,
        reason: '活动栏应有资源管理器');
  });

  testWidgets('empty folder section collapses and opens the folder picker',
      (tester) async {
    await tester.pumpWidget(AlulaApp(
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pumpAndSettle();
    final heading = find.text('无打开的文件夹');
    final open = find.byKey(const ValueKey('explorer-open-folder'));
    expect(open, findsOneWidget);
    expect(tester.getSize(open).height, greaterThanOrEqualTo(26));
    await tester.tap(heading);
    await tester.pumpAndSettle();
    expect(open, findsNothing);
    await tester.tap(heading);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('文件夹路径'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('文件夹路径'), findsNothing);
    expect(open, findsOneWidget);
  });

  testWidgets('File 菜单按默认分组排序并服从编辑器上下文（P05.4）', (tester) async {
    final workspace = createP025Workspace(tmp);
    await tester.runAsync(() async {
      await tester.pumpWidget(AlulaApp(
        autoFolder: workspace.path,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await tester.pump();

      await tester.tap(find.text('文件(F)'));
      await tester.pump(const Duration(milliseconds: 300));
      final newTextFile = find.textContaining('新建文本文件(N)');
      expect(newTextFile, findsOneWidget);
      expect(find.text('打开文件夹(O)'), findsOneWidget);
      expect(find.textContaining('保存(S)'), findsOneWidget,
          reason: 'the startup untitled document is an active editor');
      expect(find.textContaining('另存为…(A)'), findsOneWidget);
      final revert = find.ancestor(
        of: find.textContaining('从磁盘还原(R)'),
        matching: find.byType(MenuItemButton),
      );
      expect(tester.widget<MenuItemButton>(revert).onPressed, isNull);
      expect(
        tester.getTopLeft(newTextFile).dy,
        lessThan(tester.getTopLeft(find.text('打开文件夹(O)')).dy),
      );
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Padding && widget.child is Divider,
        ),
        findsNWidgets(3),
        reason: 'New, Open, Save, and Close occupy separate visible groups',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 300));
    });

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(() async {
      await openP025Note(tester, workspace, store, session, keybindings);
      await tester.tap(find.text('文件(F)'));
      await tester.pump(const Duration(milliseconds: 300));

      final openFolder = find.text('打开文件夹(O)');
      final newTextFile = find.textContaining('新建文本文件(N)');
      final save = find.textContaining('保存(S)');
      final saveAs = find.textContaining('另存为…(A)');
      final revert = find.text('从磁盘还原(R)');
      expect(newTextFile, findsOneWidget);
      expect(openFolder, findsOneWidget);
      expect(save, findsOneWidget);
      expect(saveAs, findsOneWidget);
      expect(revert, findsOneWidget);
      expect(tester.getTopLeft(newTextFile).dy,
          lessThan(tester.getTopLeft(openFolder).dy));
      expect(tester.getTopLeft(openFolder).dy,
          lessThan(tester.getTopLeft(save).dy));
      expect(tester.getTopLeft(save).dy,
          lessThan(tester.getTopLeft(saveAs).dy));
      expect(tester.getTopLeft(saveAs).dy,
          lessThan(tester.getTopLeft(revert).dy));
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Padding && widget.child is Divider,
        ),
        findsNWidgets(3),
        reason: 'New, Open, Save, and Revert belong to separate groups',
      );
      expect(find.textContaining('比较活动文件'), findsNothing);
      expect(find.textContaining('使用编码'), findsNothing);
      expect(find.textContaining('选择行尾'), findsNothing);
    });
  });

  testWidgets('主窗经典和紧凑菜单共享导航、选择和用户键位', (tester) async {
    mockNativeDragDrop();
    final workspace = createP025Workspace(tmp, content: 'A中文🐙\r\nB\r\n');
    File(keybindings.resolvePath()).writeAsStringSync('''[
      {"key":"ctrl+alt+k","command":"workbench.action.gotoLine"}
    ]''');

    Finder input() => find.descendant(
      of: find.byType(RustTextInputField),
      matching: find.byType(EditableText),
    ).first;
    Finder label(String prefix) =>
        find.textContaining(prefix, findRichText: true);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await tester.runAsync(() async {
      await openP025Note(tester, workspace, store, session, keybindings);
      await tester.tap(input());
      await tester.pumpAndSettle();
    });
    final field = tester.widget<EditableText>(input());
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    expect(title.menus.map((menu) => menu.$1), [
      '文件(&&F)', '编辑(&&E)', '选择(&&S)', '查看(&&V)', '转到(&&G)', '终端(&&T)', '帮助(&&H)',
    ]);

    await pressChord(tester, LogicalKeyboardKey.keyS, alt: true);
    await tester.pumpAndSettle();
    expect(label('全选(S)'), findsOneWidget);
    // The open menu's access key wins over the top-level Selection access key.
    await press(LogicalKeyboardKey.keyS);
    expect(label('全选(S)'), findsNothing);
    expect(field.focusNode.hasFocus, isTrue);
    expect(field.controller.selection.start, 0);
    expect(field.controller.selection.end, field.controller.text.length);

    final gotoLine = label('转到行/列…(L)    Ctrl+Alt+K');
    await pressChord(tester, LogicalKeyboardKey.keyG, alt: true);
    await tester.pumpAndSettle();
    expect(gotoLine, findsOneWidget);
    final back = find.ancestor(of: label('后退(B)'), matching: find.byType(MenuItemButton));
    expect(tester.widget<MenuItemButton>(back).onPressed, isNull);
    await press(LogicalKeyboardKey.escape);
    expect(gotoLine, findsNothing);
    expect(field.focusNode.hasFocus, isTrue);

    expect(await title.commands.execute(toggleMenuBarCommandId),
        CommandExecutionStatus.executed);
    await tester.pumpAndSettle();
    final compact = find.byKey(const ValueKey('activity-application-menu'));
    await tester.tap(compact);
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.keyG);
    expect(gotoLine, findsOneWidget);
    await press(LogicalKeyboardKey.keyL);
    expect(gotoLine, findsNothing);
    final quickInput = find.byWidgetPredicate((widget) =>
        widget is TextField && widget.controller?.text == ':');
    expect(quickInput, findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    expect(field.focusNode.hasFocus, isTrue);

    await tester.tap(compact);
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.escape);
    expect(label('转到(G)'), findsNothing);
    expect(field.focusNode.hasFocus, isTrue);

    await tester.tap(compact);
    await tester.pumpAndSettle();
    await press(LogicalKeyboardKey.keyV);
    await press(LogicalKeyboardKey.keyA);
    expect(label('菜单栏(M)'), findsOneWidget);
    await press(LogicalKeyboardKey.keyM);
    expect(compact, findsNothing);
    expect(label('转到(G)'), findsOneWidget);
    expect(field.focusNode.hasFocus, isTrue);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('New Text File creates independent documents in the focused group',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final workspace = createP025Workspace(tmp);
    final created = File('${workspace.path}/created.txt');

    String activeEditorText() {
      final editable = find.descendant(
        of: find.byKey(const ValueKey('rust-bounded-text-input')),
        matching: find.byType(EditableText),
      );
      return tester.widget<EditableText>(editable).controller.text;
    }

    await tester.runAsync(() async {
      await openP025Note(tester, workspace, store, session, keybindings);

      String currentWindowTitle() =>
          tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar)).windowTitle;

      expect(currentWindowTitle(), 'note.txt - p02.5-workspace - Alula Code');

      await pressChord(tester, LogicalKeyboardKey.keyN, control: true);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const ValueKey('tab-3')), findsOneWidget,
          reason: 'Ctrl+N creates a separate untitled document');
      expect(find.text('未命名-3'), findsOneWidget);
      expect(currentWindowTitle(), '未命名-3 - p02.5-workspace - Alula Code');
      final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
      await tester.enterText(editor, 'first new document');
      await tester.pump(const Duration(milliseconds: 100));
      expect(currentWindowTitle(), '● 未命名-3 - p02.5-workspace - Alula Code');

      await pressChord(tester, LogicalKeyboardKey.keyN, control: true);
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.byKey(const ValueKey('tab-4')), findsOneWidget);
      expect(activeEditorText(), isEmpty,
          reason: 'each New Text File starts with empty content');
      await tester.enterText(editor, 'second new document');
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('文件(F)'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.textContaining('新建文本文件(N)'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tab-5')), findsOneWidget,
          reason: 'the File menu invokes the same new-document command');

      await pressChord(tester, LogicalKeyboardKey.keyP,
          control: true, shift: true);
      await tester.pump(const Duration(milliseconds: 200));
      final paletteInput = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
      await tester.enterText(paletteInput, '新建文本文件');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byKey(const ValueKey('qi-文件: 新建文本文件')), findsOneWidget);
      await pressChord(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tab-6')), findsOneWidget,
          reason: 'the Command Palette invokes the same new-document command');

      await tester.tap(find.byKey(const ValueKey('tab-3')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(activeEditorText(), 'first new document');
      await tester.tap(find.text('文件(F)'));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.tap(find.textContaining('另存为…(A)'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('save-as-path')),
        created.path,
      );
      await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(created.readAsStringSync(), 'first new document');
      expect(currentWindowTitle(), 'created.txt - p02.5-workspace - Alula Code');

      await tester.tap(find.byKey(const ValueKey('tab-4')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(activeEditorText(), 'second new document',
          reason: 'saving another untitled document does not replace this one');
      expect(currentWindowTitle(), '● 未命名-4 - p02.5-workspace - Alula Code');
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await tester.pump();
    });

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(() async {
      await tester.pumpWidget(AlulaApp(
        autoFolder: workspace.path,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.byKey(const ValueKey('tab-3')), findsOneWidget,
          reason: 'the saved document is restored from its path');
      expect(find.byKey(const ValueKey('tab-4')), findsOneWidget,
          reason: 'dirty untitled text is restored from the session journal');
      expect(find.byKey(const ValueKey('tab-5')), findsOneWidget,
          reason: 'the second untitled document is restored independently');
      expect(find.byKey(const ValueKey('tab-6')), findsOneWidget,
          reason: 'the Command Palette document is restored independently');
      await tester.tap(find.byKey(const ValueKey('tab-4')));
      await tester.pump(const Duration(milliseconds: 100));
      final editor = find.descendant(
        of: find.byKey(const ValueKey('rust-bounded-text-input')),
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(editor).controller.text,
          'second new document');
    });
  });

  testWidgets('窗口控制按钮：windowControls 开启时渲染（W1-3）', (tester) async {
    await tester.pumpWidget(AlulaApp(
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
      windowChromeConfiguration:
          WindowChromeConfiguration.forPlatform(TargetPlatform.linux),
      windowControls: true,
    ));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byMaterialTooltip('最小化'), findsOneWidget);
    expect(find.byMaterialTooltip('最大化'), findsOneWidget);
    expect(find.byMaterialTooltip('关闭'), findsOneWidget);
  });

  testWidgets('W2-1 标签条：拖动排序与中键关闭', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 650);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    // 打开两个文件（+ 未命名）→ 3 个标签；docId：未命名=1、Cargo.toml=2、main.rs=3
    await openPinnedExplorerFile(tester, find.text('Cargo.toml'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('src'));
    await tester.pump(const Duration(milliseconds: 300));
    await openPinnedExplorerFile(tester, find.text('main.rs'));
    await tester.pump(const Duration(milliseconds: 300));

    double leftOf(String key) =>
        tester.getTopLeft(find.byKey(ValueKey(key))).dx;
    expect(leftOf('tab-1'), lessThan(leftOf('tab-2')),
        reason: '初始顺序：未命名 在 Cargo.toml 前');

    // 鼠标拖 tab-3（main.rs）到 tab-1（未命名）上 → 变为第一个
    final iconDrag = await tester.startGesture(
      tester.getCenter(
        find.byKey(const ValueKey('editor-tab-file-icon-editor-3')),
      ),
      kind: PointerDeviceKind.mouse,
    );
    final firstTab = tester.getRect(find.byKey(const ValueKey('tab-1')));
    await iconDrag.moveTo(Offset(firstTab.left + 8, firstTab.center.dy));
    await iconDrag.up();
    await tester.pump();
    expect(leftOf('tab-3'), lessThan(leftOf('tab-1')),
        reason: '拖动排序后 main.rs 应在 未命名 前');
    expect(leftOf('tab-2'), greaterThan(leftOf('tab-1')),
        reason: 'Cargo.toml 排在 未命名 后（相对顺序保持）');

    // 中键关闭 tab-1（未命名）
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('tab-1'))),
      buttons: kMiddleMouseButton,
    );
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('tab-1')), findsNothing,
        reason: '中键应关闭标签');
    expect(find.byKey(const ValueKey('tab-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('tab-3')), findsOneWidget);
  });

  testWidgets('W2-2 编辑器组：拆分复制活动文档/打开文件/清空自动并组', (tester) async {
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    // 组 1 打开 Cargo.toml
    await openPinnedExplorerFile(tester, find.text('Cargo.toml'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('打开文件夹后，从文件树选择文件'), findsNothing);

    // 拆分 → 新组 editor-2 获焦并复制 Cargo.toml 活动视图。
    await tester.tap(find.byMaterialTooltip('拆分编辑器'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('打开文件夹后，从文件树选择文件'), findsNothing,
        reason: '新组应复制活动文档');
    expect(
      find.byKey(const ValueKey('editor-tab-strip-editor-2')),
      findsOneWidget,
    );
    expect(find.byMaterialTooltip('拆分编辑器'), findsOneWidget);
    expect(find.byType(RustTextInputField), findsNWidgets(2));

    // 文件打开进「焦点组」（新组）
    await tester.tap(find.text('src'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('main.rs'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('main.rs'), findsNWidgets(3),
        reason: '树 + 新组标签 + 面包屑各一处');
    expect(find.text('打开文件夹后，从文件树选择文件'), findsNothing);

    // 关闭新组新开的 main.rs 后，复制的 Cargo.toml 仍留在新组。
    final closeMainTab = find.byKey(const ValueKey('close-tab-editor-2-3'));
    await tester.ensureVisible(closeMainTab);
    await tester.pump();
    await tester.tap(closeMainTab);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('tab-3')), findsNothing);
    expect(
      find.byKey(const ValueKey('editor-tab-strip-editor-2')),
      findsOneWidget,
    );
    expect(find.byMaterialTooltip('拆分编辑器'), findsOneWidget);

    // 关闭复制的 Cargo.toml → 组清空 → 自动摘除并组。
    final closeCopiedTab = find.byKey(const ValueKey('close-tab-editor-2-2'));
    await tester.ensureVisible(closeCopiedTab);
    await tester.pump();
    await tester.tap(closeCopiedTab);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byMaterialTooltip('拆分编辑器'), findsOneWidget,
        reason: '空组应自动摘除');
    expect(find.text('打开文件夹后，从文件树选择文件'), findsNothing,
        reason: '回到单组且组 1 仍有 Cargo.toml');
  });

  testWidgets('W2-3 面包屑目录在选择器内展开', (tester) async {
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    // 展开并打开 main.rs → 面包屑出现 src › main.rs（工作区根以下，对标 VS Code）
    await tester.tap(find.text('src').first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('main.rs').first);
    await tester.pump(const Duration(milliseconds: 300));

    final bc = find.byKey(const ValueKey('breadcrumb-editor'));
    expect(bc, findsOneWidget);
    expect(find.descendant(of: bc, matching: find.text('src')), findsOneWidget);
    expect(
        find.descendant(of: bc, matching: find.text('main.rs')),
        findsOneWidget);

    // 在文件树里收起 src → main.rs 只剩面包屑一处
    await tester.tap(find.text('src').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('main.rs'), findsNWidgets(2),
        reason: '树已收起，剩标签 + 面包屑两处');

    await tester.tap(find.descendant(of: bc, matching: find.text('src')));
    await tester.pumpAndSettle();
    final rows = find.byWidgetPredicate((w) => w is PopupMenuItem<String>);
    final folder = find.descendant(of: rows, matching: find.text('src/'));
    expect(folder, findsOneWidget);
    expect(Focus.of(tester.element(folder)).hasPrimaryFocus, isTrue);
    expect(find.text('main.rs'), findsNWidgets(2));

    await tester.tap(folder);
    await tester.pumpAndSettle();
    expect(find.descendant(of: rows, matching: find.text('main.rs')),
        findsOneWidget);
    expect(find.text('main.rs'), findsNWidgets(3),
        reason: '新出现的 main.rs 位于选择器中');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(rows, findsNothing);
    expect(find.text('main.rs'), findsNWidgets(2));
  });

  testWidgets('W2-4 journal：重启恢复标签与未保存内容', (tester) async {
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    // 打开 Cargo.toml 并做未保存编辑
    await tester.tap(find.text('Cargo.toml'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(find.byType(TextField), '// dirty edit\n');
    await tester.pump(const Duration(milliseconds: 700)); // 越过 500ms 防抖

    // 卸载（dispose 冲写 journal）→ 「重启」
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 600));

    // 标签恢复：树与面包屑使用原文件名，未保存标签带 dirty 标记。
    expect(find.text('Cargo.toml'), findsNWidgets(2),
        reason: '重启后 Cargo.toml 应恢复在文件树和面包屑中');
    expect(find.text('Cargo.toml •'), findsOneWidget,
        reason: 'journal 恢复的本地编辑继续标记为未保存');
    // 未保存编辑内容恢复，并与磁盘版本保持可区分。
    final editor = tester.widget<TextField>(find.byType(TextField));
    expect(editor.controller!.text, contains('// dirty edit'),
        reason: '未保存编辑内容应从 journal 恢复');
  });

  testWidgets('W3-1 命令面板：Ctrl+Shift+P 打开 → 筛选 → 回车执行拆分',
      (tester) async {
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    await pressChord(tester, LogicalKeyboardKey.keyP, control: true, shift: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('quick-input')), findsOneWidget);

    // 输入过滤：'拆分' 应命中「编辑器: 拆分编辑器」
    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('quick-input')),
            matching: find.byType(TextField)),
        '拆分');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('qi-编辑器: 拆分编辑器')), findsOneWidget);

    // 回车执行 → 出现两个编辑器组（两个拆分按钮）
    await pressChord(tester, LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('quick-input')), findsNothing,
        reason: '执行后面板关闭');
    expect(
      find.byKey(const ValueKey('editor-tab-strip-editor-2')),
      findsOneWidget,
    );
    expect(find.byMaterialTooltip('拆分编辑器'), findsOneWidget);
  });

  testWidgets('Command Center 打开文件搜索并可切换到命令模式', (tester) async {
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.byKey(const ValueKey('command-center-control')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('quick-input')), findsOneWidget);

    final picker = find.byKey(const ValueKey('quick-input'));
    final field = find.descendant(of: picker, matching: find.byType(TextField));
    final input = tester.widget<TextField>(field);
    expect(input.controller!.text, isEmpty);
    expect(input.decoration!.hintText, '文件名、路径或 path:行:列');
    await tester.enterText(field, '>拆分');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('qi-编辑器: 拆分编辑器')), findsOneWidget);

    await pressChord(tester, LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('quick-input')), findsNothing);
    expect(
      find.byKey(const ValueKey('editor-tab-strip-editor-2')),
      findsOneWidget,
    );
    expect(find.byMaterialTooltip('拆分编辑器'), findsOneWidget);
    final primaryFocus = FocusManager.instance.primaryFocus;
    expect(primaryFocus, isNotNull);
    expect(
      primaryFocus!.context!.findAncestorWidgetOfExactType<Scaffold>(),
      isNotNull,
      reason: '执行后应把焦点交还给工作台',
    );
  });

  testWidgets('Command Center initial modes dispatch existing Quick Access',
      (tester) async {
    mockNativeDragDrop();
    expect(
      RecentHistoryStore(path: '${session.resolvePath()}.recent-history')
          .recordFile('$fixtureRoot/src/main.rs'),
      isTrue,
    );
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.text('src'));
    await tester.pump(const Duration(milliseconds: 300));
    await openPinnedExplorerFile(tester, find.text('main.rs'));
    await tester.pump(const Duration(milliseconds: 400));
    final rust = tester.state<RustTextInputFieldState>(
        find.byType(RustTextInputField));
    rust.requestFocus();
    await tester.pump();
    final editorFocus = FocusManager.instance.primaryFocus;
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    final commandCenter = find.byKey(const ValueKey('command-center-control'));
    final picker = find.byKey(const ValueKey('quick-input'));
    final field = find.descendant(of: picker, matching: find.byType(TextField));

    Finder row(String label) => find.byKey(ValueKey('qi-$label'));
    Future<void> waitForRow(String label) async {
      final item = row(label);
      for (var attempt = 0; attempt < 100 && item.evaluate().isEmpty; attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(item, findsOneWidget);
    }

    Future<void> expectModes({String value = ''}) async {
      await waitForRow('转到文件');
      expect(tester.widget<TextField>(field).controller!.text, value);
      expect(row('转到文件'), findsOneWidget);
      expect(row('显示并运行命令'), findsOneWidget);
      expect(row('转到编辑器中的符号'), findsOneWidget);
      expect(row('更多'), findsOneWidget);
      await waitForRow('main.rs');
    }

    Future<void> refresh() async {
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump();
    }

    Future<void> escape() async {
      await pressChord(tester, LogicalKeyboardKey.escape);
      await refresh();
      expect(picker, findsNothing);
    }

    Future<void> type(String value) async {
      await tester.enterText(field, value);
      await refresh();
    }

    await title.commands.execute(quickOpenCommandId);
    await refresh();
    expect(row('转到文件'), findsNothing);
    await waitForRow('main.rs');
    await escape();

    await tester.tap(commandCenter);
    await refresh();
    await expectModes();
    await pressChord(tester, LogicalKeyboardKey.enter);
    await refresh();
    expect(picker, findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(row('转到文件'), findsNothing);
    await waitForRow('main.rs');
    await escape();

    await tester.tap(commandCenter);
    await refresh();
    await expectModes();
    await type('main');
    expect(row('转到文件'), findsNothing);
    await waitForRow('main.rs');
    await type('  ');
    await expectModes(value: '  ');
    await type('');
    await expectModes();

    await tester.tap(row('显示并运行命令'));
    await refresh();
    expect(tester.widget<TextField>(field).controller!.text, '>');
    expect(tester.widget<TextField>(field).decoration!.hintText,
        '输入命令名（> 前缀可省）');
    await type('>打开命令中心');
    expect(row('查看: 打开命令中心'), findsNothing);
    await type('');
    await expectModes();

    await tester.tap(row('转到编辑器中的符号'));
    await refresh();
    expect(tester.widget<TextField>(field).controller!.text, '@');
    await type('');
    await expectModes();

    await tester.tap(row('更多'));
    await refresh();
    expect(tester.widget<TextField>(field).controller!.text, '?');
    expect(row(':'), findsOneWidget);
    await type('');
    await expectModes();
    await tester.tap(row('更多'));
    await refresh();
    await tester.tap(row('…'));
    await refresh();
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    expect(row('转到文件'), findsNothing);
    await waitForRow('main.rs');
    await escape();
    expect(FocusManager.instance.primaryFocus, same(editorFocus));
  });

  testWidgets('Quick Access shares its custom chrome origin across providers',
      (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1240, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> mount(WorkbenchTitleBarMode mode) async {
      await tester.pumpWidget(AlulaApp(
        autoFolder: fixtureRoot,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
        windowChromeConfiguration: WindowChromeConfiguration(
          mode: mode,
          targetPlatform: TargetPlatform.windows,
        ),
      ));
      await tester.pump(const Duration(milliseconds: 650));
    }

    final picker = find.byKey(const ValueKey('quick-input'));
    final field = find.descendant(of: picker, matching: find.byType(TextField));

    void expectSurface(double width, double top, {bool filePicker = false}) {
      const color = Color(0xFF202122);
      final surface = find.descendant(
        of: picker,
        matching: find.byWidgetPredicate((widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color == color),
      );
      final box = tester.getRect(surface);
      final contentWidth = width * .62 < 600 ? width * .62 : 600;
      expect(box.top, closeTo(top, .01));
      expect(box.width, closeTo(contentWidth + (filePicker ? 2 : 0), .01));
      expect(box.center.dx, closeTo(width / 2 + (filePicker ? 1 : 0), .01));
    }

    Future<void> settlePicker() async {
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump(const Duration(milliseconds: 240));
    }

    Future<void> close() async {
      await pressChord(tester, LogicalKeyboardKey.escape);
      await settlePicker();
      expect(picker, findsNothing);
    }

    await mount(WorkbenchTitleBarMode.custom);
    await tester.tap(find.text('src'));
    await tester.pump(const Duration(milliseconds: 300));
    await openPinnedExplorerFile(tester, find.text('main.rs'));
    await tester.pump(const Duration(milliseconds: 350));
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    final center = find.byKey(const ValueKey('command-center-control'));
    await tester.tap(center);
    await settlePicker();
    expectSurface(1240, 6);
    for (final prefix in ['>', '@', '@:', '#', ':', '::', '?', '']) {
      await tester.enterText(field, prefix);
      await settlePicker();
      expect(tester.widget<TextField>(field).controller!.text, prefix);
      expectSurface(1240, 6);
    }

    await tester.enterText(field, 'main');
    tester.view.physicalSize = const Size(710, 850);
    await settlePicker();
    expect(tester.widget<TextField>(field).controller!.text, 'main');
    expectSurface(710, 6);
    await close();

    tester.view.physicalSize = const Size(1240, 850);
    await tester.pump();
    await title.commands.execute(quickOpenCommandId);
    await settlePicker();
    expectSurface(1240, 6, filePicker: true);
    await close();

    await title.commands.execute('workbench.action.toggleZenMode');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(center);
    await settlePicker();
    expectSurface(1240, 6);
    await close();
    await title.commands.execute('workbench.action.toggleZenMode');
    await tester.pump(const Duration(milliseconds: 700));

    await mount(WorkbenchTitleBarMode.native);
    final nativeTitle = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    await nativeTitle.commands.execute(quickOpenCommandId);
    await settlePicker();
    expectSurface(1240, 56, filePicker: true);
    await close();
  });

  testWidgets('P05.401 自定义布局的快速输入位置即时更新并恢复', (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1240, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();

    Future<void> mount() async {
      await tester.pumpWidget(
        AlulaApp(
          autoFolder: fixtureRoot,
          layoutStore: store,
          sessionStore: session,
          keybindingsStore: keybindings,
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
    }

    final customize = find.byKey(const ValueKey('layout-customization-picker'));
    final trigger = find.byKey(const ValueKey('layout-customization-trigger'));
    final commandCenter = find.byKey(const ValueKey('command-center-control'));
    final quickInput = find.byKey(const ValueKey('quick-input'));
    final surface = find.descendant(
      of: quickInput,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color ==
                const Color(0xFF202122),
      ),
    );
    final field = find.descendant(
      of: quickInput,
      matching: find.byType(TextField),
    );

    Finder option(String suffix) => find.byKey(
      ValueKey('layout-customization-workbench.action.alignQuickInput$suffix'),
    );
    void expectPosition(String selected, double top) {
      expect(tester.getRect(customize).top, top);
      for (final suffix in ['Top', 'Center']) {
        final state = find.byKey(
          ValueKey(
            'layout-customization-state-workbench.action.alignQuickInput$suffix',
          ),
        );
        expect(
          tester
              .getSemantics(state)
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          suffix == selected ? Tristate.isTrue : Tristate.isFalse,
        );
      }
    }

    Future<void> choose(String suffix) async {
      await tester.ensureVisible(option(suffix));
      await tester.tap(option(suffix));
      await tester.pumpAndSettle();
    }

    Future<void> settleQuickInput() async {
      await tester.pump(const Duration(milliseconds: 240));
      await tester.pump(const Duration(milliseconds: 240));
    }

    await mount();
    await tester.tap(find.text('src'));
    await tester.pump(const Duration(milliseconds: 300));
    await openPinnedExplorerFile(tester, find.text('main.rs'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(option('Center'), findsOneWidget);
    expectPosition('Top', 6);
    final first = tester.getRect(customize);
    await choose('Center');
    expectPosition('Center', 225);
    expect(tester.getRect(customize).left, first.left);
    expect(tester.getRect(customize).width, first.width);
    await pressChord(tester, LogicalKeyboardKey.escape);
    expect(customize, findsNothing);

    await tester.tap(commandCenter);
    await settleQuickInput();
    for (final prefix in ['>', '@', '@:', '#', ':', '::', '?', '']) {
      await tester.enterText(field, prefix);
      await settleQuickInput();
      expect(tester.getRect(surface).top, closeTo(225, .01));
      expect(tester.widget<TextField>(field).controller!.text, prefix);
    }
    await tester.enterText(field, 'main');
    tester.view.physicalSize = const Size(1000, 740);
    await settleQuickInput();
    expect(tester.getRect(surface).top, closeTo(185, .01));
    expect(tester.widget<TextField>(field).controller!.text, 'main');
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 250));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await mount();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expectPosition('Center', 185);
    await choose('Top');
    expectPosition('Top', 6);
    await pressChord(tester, LogicalKeyboardKey.escape);
    expect(customize, findsNothing);
    semantics.dispose();
  });

  testWidgets('Command Center history controls track Back and Forward in Zen',
      (tester) async {
    mockNativeDragDrop();
    final source = '\uFEFF${List.generate(121, (index) {
      final number = (index + 1).toString().padLeft(3, '0');
      return '$number sample line 中文 🐙\r\n';
    }).join()}';
    final workspace = createP025Workspace(tmp, content: source);
    final sample = File('${workspace.path}/note.txt');
    final diskBytes = sample.readAsBytesSync();
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AlulaApp(
      autoFolder: workspace.path,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 700));
    await openPinnedExplorerFile(tester, find.text('note.txt').first);
    await tester.pump(const Duration(milliseconds: 400));

    final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
    final controller = tester.widget<TextField>(editor).controller!;
    final primary = tester.state<RustTextInputFieldState>(
        find.byType(RustTextInputField));
    primary.requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(
      controller.value.copyWith(
        selection: const TextSelection.collapsed(offset: 0),
      ),
    );
    await tester.pumpAndSettle();
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    final back = find.byKey(const ValueKey('command-center-back'));
    final forward = find.byKey(const ValueKey('command-center-forward'));

    void expectState(bool canBack, bool canForward, int caret) {
      expect(back, findsOneWidget);
      expect(forward, findsOneWidget);
      expect(tester.widget<InkWell>(back).onTap != null, canBack);
      expect(tester.widget<InkWell>(forward).onTap != null, canForward);
      final field = tester.widget<TextField>(editor);
      expect(field.controller!.selection.extentOffset, caret);
      expect(field.focusNode?.hasFocus, isTrue);
    }

    Future<void> go(String value) async {
      final result = title.commands.execute('workbench.action.gotoLine');
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
      await tester.enterText(field, value);
      await tester.pumpAndSettle();
      await pressChord(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(await result, CommandExecutionStatus.executed);
    }

    expectState(false, false, 0);
    await go(':18:6');
    expectState(true, false, 379);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expectState(false, true, 0);
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expectState(true, false, 379);
    await tester.tap(back);
    await tester.pumpAndSettle();
    await go(':27:3');
    expectState(true, false, 574);

    tester.view.physicalSize = const Size(650, 900);
    await tester.pump();
    final search = find.byKey(const ValueKey('command-center-control'));
    expect(tester.getRect(back).right,
        lessThanOrEqualTo(tester.getRect(forward).left));
    expect(tester.getRect(forward).right,
        lessThanOrEqualTo(tester.getRect(search).left));
    expect(tester.getRect(search).width, greaterThan(28));

    await title.commands.execute('workbench.action.toggleZenMode');
    await tester.pump(const Duration(milliseconds: 700));
    expectState(true, false, 574);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expectState(false, true, 0);
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expectState(true, false, 574);
    await title.commands.execute('workbench.action.toggleZenMode');
    await tester.pump(const Duration(milliseconds: 700));
    await title.commands.execute('workbench.action.closeAllEditors');
    await tester.pumpAndSettle();
    expect(editor, findsNothing);
    expect(tester.widget<InkWell>(back).onTap, isNotNull);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expectState(false, true, 0);
    await tester.tap(forward);
    await tester.pumpAndSettle();
    expectState(true, false, 574);
    expect(sample.readAsBytesSync(), diskBytes);
  });

  testWidgets('P05.393 标题栏布局按钮跟随区域、位置与 Zen 切换',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(650, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    const sidebar = 'view.toggleSidebar';
    const panel = 'view.togglePanel';
    const secondary = 'workbench.action.toggleAuxiliaryBar';
    const regions = {
      sidebar: 'sidebar',
      panel: 'panel',
      secondary: 'secondarySidebar',
    };
    final menu = find.byKey(const ValueKey('layout-controls-control'));
    final search = find.byKey(const ValueKey('command-center-control'));
    final back = find.byKey(const ValueKey('command-center-back'));
    final forward = find.byKey(const ValueKey('command-center-forward'));

    Finder button(String id) => find.byKey(ValueKey('title-layout-toggle-$id'));
    Finder region(String id) =>
        find.byKey(ValueKey('wb-region-${regions[id]}'));

    void expectState(String id, bool active) {
      expect(region(id), active ? findsOneWidget : findsNothing);
      final node =
          tester.getSemantics(find.byKey(ValueKey('title-layout-state-$id')));
      final data = node.getSemanticsData();
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isToggled,
          active ? Tristate.isTrue : Tristate.isFalse);
    }

    void expectOrder(List<String> ids) {
      expect(tester.getRect(back).right,
          lessThanOrEqualTo(tester.getRect(forward).left));
      expect(tester.getRect(forward).right,
          lessThanOrEqualTo(tester.getRect(search).left));
      expect(tester.getRect(search).width, greaterThan(28));
      var previous = tester.getRect(search);
      for (final control in [
        button(ids.first),
        menu,
        ...ids.skip(1).map(button),
      ]) {
        expect(control, findsOneWidget);
        final rect = tester.getRect(control);
        expect(previous.right, lessThanOrEqualTo(rect.left));
        previous = rect;
      }
    }

    expectOrder([sidebar, panel, secondary]);
    final original = {
      for (final id in regions.keys) id: region(id).evaluate().isNotEmpty,
    };
    for (final id in regions.keys) {
      expectState(id, original[id]!);
      await tester.tap(button(id));
      await tester.pumpAndSettle();
      expectState(id, !original[id]!);
      await tester.tap(button(id));
      await tester.pumpAndSettle();
      expectState(id, original[id]!);
    }

    await pressChord(tester, LogicalKeyboardKey.keyB, control: true);
    expectState(sidebar, !original[sidebar]!);
    await pressChord(tester, LogicalKeyboardKey.keyB, control: true);
    expectState(sidebar, original[sidebar]!);

    await title.commands.execute('workbench.action.toggleSidebarPosition');
    await tester.pumpAndSettle();
    expectOrder([secondary, panel, sidebar]);
    expect(tester.getRect(region(sidebar)).left,
        greaterThan(tester.getRect(search).left));
    await title.commands.execute('workbench.action.toggleSidebarPosition');
    await tester.pumpAndSettle();
    expectOrder([sidebar, panel, secondary]);

    await title.commands.execute('workbench.action.toggleZenMode');
    await tester.pump(const Duration(milliseconds: 700));
    for (final id in regions.keys) {
      expectState(id, false);
      await tester.tap(button(id));
      await tester.pumpAndSettle();
      expectState(id, true);
      expect(title.commands.context['inZenMode'], isTrue);
      expect(find.byKey(const ValueKey('wb-region-activity')), findsNothing);
      await tester.tap(button(id));
      await tester.pumpAndSettle();
      expectState(id, false);
    }
    await title.commands.execute('workbench.action.toggleZenMode');
    await tester.pump(const Duration(milliseconds: 700));
    for (final entry in original.entries) {
      expectState(entry.key, entry.value);
    }

    tester.view.physicalSize = const Size(520, 900);
    await tester.pumpAndSettle();
    expect(menu, findsOneWidget);
    expect(tester.getRect(search).width, greaterThan(0));
    for (final id in regions.keys) {
      expect(button(id), findsNothing);
    }
    semantics.dispose();
  });

  testWidgets('P05.394 通用面板显隐在活动面板与编辑器之间交还焦点',
      (tester) async {
    mockNativeDragDrop();
    final workspace = createP025Workspace(tmp);
    final sample = File('${workspace.path}/note.txt');
    final diskBytes = sample.readAsBytesSync();
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AlulaApp(
      autoFolder: workspace.path,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 700));
    await openPinnedExplorerFile(tester, find.text('note.txt').first);
    await tester.pump(const Duration(milliseconds: 400));

    final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
    final primary = tester.state<RustTextInputFieldState>(
      find.byType(RustTextInputField),
    );
    primary.requestFocus();
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('wb-region-panel'));
    final problems = find.byKey(const ValueKey('problems-panel-focus'));
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    const toggleId = 'view.togglePanel';
    final titleToggle = find.byKey(const ValueKey('title-layout-toggle-$toggleId'));

    bool panelHasFocus() {
      final region = panel.evaluate().single;
      var found = false;
      FocusManager.instance.primaryFocus?.context?.visitAncestorElements(
        (element) {
          found = identical(element, region);
          return !found;
        },
      );
      return found;
    }

    void expectEditorFocus() {
      expect(tester.widget<TextField>(editor).focusNode?.hasFocus, isTrue);
    }

    void expectProblemsFocus() {
      expect(panel, findsOneWidget);
      expect(tester.widget<Focus>(problems).focusNode?.hasFocus, isTrue);
      expect(panelHasFocus(), isTrue);
    }

    Future<void> shortcut() async {
      await pressChord(tester, LogicalKeyboardKey.keyJ, control: true);
      await tester.pumpAndSettle();
    }

    expect(panel, findsNothing);
    expectEditorFocus();
    await shortcut();
    expectProblemsFocus();
    await shortcut();
    expect(panel, findsNothing);
    expectEditorFocus();

    await tester.tap(titleToggle);
    await tester.pumpAndSettle();
    expectProblemsFocus();
    await tester.tap(titleToggle);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expectEditorFocus();

    final status = find.byType(AlulaStatusBar);
    await tester.tap(find.descendant(
      of: status,
      matching: find.byIcon(Icons.keyboard_arrow_up),
    ));
    await tester.pumpAndSettle();
    expectProblemsFocus();
    await shortcut();
    expectEditorFocus();

    await tester.tap(find.text('查看(V)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观(A)'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('切换面板(P)'));
    await tester.pumpAndSettle();
    expectProblemsFocus();
    await shortcut();
    expectEditorFocus();

    tester.view.physicalSize = const Size(520, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('layout-controls-control')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('layout-control-view.togglePanel')),
    );
    await tester.pumpAndSettle();
    expectProblemsFocus();
    await shortcut();
    expectEditorFocus();
    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();

    await title.commands.execute(toggleId);
    await title.commands.execute(toggleId);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expectEditorFocus();

    await pressChord(tester, LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    final query = find.descendant(
      of: find.byKey(const ValueKey('quick-input')),
      matching: find.byType(TextField),
    );
    await tester.enterText(query, '切换面板');
    await tester.pumpAndSettle();
    await pressChord(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectProblemsFocus();

    final tabs = find.descendant(of: panel, matching: find.byType(TabBar));
    await tester.tap(find.descendant(of: tabs, matching: find.text('补全')));
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(tabs).controller!.index, 1);
    await shortcut();
    expectEditorFocus();
    await shortcut();
    expect(tester.widget<TabBar>(tabs).controller!.index, 1);
    expect(panelHasFocus(), isTrue);
    await shortcut();
    expectEditorFocus();

    await title.commands.execute('workbench.action.toggleZenMode');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(titleToggle);
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(tabs).controller!.index, 1);
    expect(panelHasFocus(), isTrue);
    await tester.tap(titleToggle);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expectEditorFocus();
    await title.commands.execute('workbench.action.toggleZenMode');
    await tester.pump(const Duration(milliseconds: 700));
    expect(panel, findsNothing);
    expectEditorFocus();
    expect(sample.readAsBytesSync(), diskBytes);
  });

  testWidgets('P05.396 自定义布局选择器保持打开并跟随区域和焦点',
      (tester) async {
    mockNativeDragDrop();
    final semantics = tester.ensureSemantics();
    final workspace = createP025Workspace(tmp);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AlulaApp(
      autoFolder: workspace.path,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 700));
    await openPinnedExplorerFile(tester, find.text('note.txt').first);
    await tester.pump(const Duration(milliseconds: 400));
    final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
    tester.state<RustTextInputFieldState>(
      find.byType(RustTextInputField),
    ).requestFocus();
    await tester.pumpAndSettle();

    const id = 'workbench.action.customizeLayout';
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    final sidebar = find.byKey(const ValueKey('wb-region-sidebar'));
    final secondary = find.byKey(const ValueKey('wb-region-secondarySidebar'));
    final panel = find.byKey(const ValueKey('wb-region-panel'));
    final problems = find.byKey(const ValueKey('problems-panel-focus'));
    final close = find.byKey(const ValueKey('layout-customization-close'));
    final panelRow =
        find.byKey(const ValueKey('layout-customization-view.togglePanel'));
    expect(title.commands.byId(id), isNotNull);

    Future<void> openFromMenu() async {
      tester.view.physicalSize = const Size(520, 900);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('layout-controls-control')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('layout-control-$id')));
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(1200, 900);
      await tester.pumpAndSettle();
    }

    Future<void> openFromPalette() async {
      await pressChord(tester, LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final filter = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField),
      );
      await tester.enterText(filter, '自定义布局');
      await tester.pumpAndSettle();
      await pressChord(tester, LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    void expectEditorFocus() =>
        expect(tester.widget<TextField>(editor).focusNode?.hasFocus, isTrue);

    void expectPicker() {
      expect(picker, findsOneWidget);
      expect(tester.getRect(picker).top, 6);
      expect(find.descendant(of: picker, matching: find.byType(TextField)),
          findsNothing);
      expect(find.descendant(of: picker, matching: find.text('自定义布局')),
          findsOneWidget);
    }

    void expectPanelChecked(bool checked) {
      final state = find.descendant(
        of: picker,
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.label == '面板',
        ),
      );
      final data = tester.getSemantics(state).getSemanticsData();
      expect(data.flagsCollection.isToggled,
          checked ? Tristate.isTrue : Tristate.isFalse);
    }

    expect(sidebar, findsOneWidget);
    expect(secondary, findsNothing);
    expect(panel, findsNothing);
    await openFromMenu();
    expectPicker();
    await pressChord(tester, LogicalKeyboardKey.arrowDown);
    await pressChord(tester, LogicalKeyboardKey.arrowDown);
    await pressChord(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectPicker();
    expect(sidebar, findsOneWidget);
    expect(secondary, findsOneWidget);
    await pressChord(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(secondary, findsNothing);

    final editorBounds =
        tester.getRect(find.byKey(const ValueKey('wb-region-editor')));
    await tester.tapAt(Offset(editorBounds.center.dx, editorBounds.bottom - 15));
    await tester.pumpAndSettle();
    expectPicker();
    expectEditorFocus();
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expectEditorFocus();

    await openFromPalette();
    expectPicker();
    expectPanelChecked(false);
    await tester.tap(panelRow);
    await tester.pumpAndSettle();
    expectPicker();
    expect(panel, findsOneWidget);
    expectPanelChecked(true);
    expect(tester.widget<Focus>(problems).focusNode?.hasFocus, isTrue);
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(panel, findsOneWidget);
    expect(tester.widget<Focus>(problems).focusNode?.hasFocus, isTrue);

    await title.commands.execute(id);
    await tester.pumpAndSettle();
    expectPicker();
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(panel, findsOneWidget);
    expect(tester.widget<Focus>(problems).focusNode?.hasFocus, isTrue);
    semantics.dispose();
  });

  testWidgets('P05.397 默认标题栏直接打开和关闭自定义布局',
      (tester) async {
    mockNativeDragDrop();
    final workspace = createP025Workspace(tmp);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AlulaApp(
      autoFolder: workspace.path,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 700));
    await openPinnedExplorerFile(tester, find.text('note.txt').first);
    await tester.pump(const Duration(milliseconds: 400));
    final editor = find.byKey(const ValueKey('rust-bounded-text-input'));
    tester.state<RustTextInputFieldState>(
      find.byType(RustTextInputField),
    ).requestFocus();
    await tester.pumpAndSettle();

    final trigger = find.byKey(const ValueKey('layout-customization-trigger'));
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    final layout = find.byKey(const ValueKey('layout-controls-control'));
    final search = find.byKey(const ValueKey('command-center-control'));

    void expectEditorFocus() =>
        expect(tester.widget<TextField>(editor).focusNode?.hasFocus, isTrue);

    void expectToolbar() {
      expect(trigger, findsOneWidget);
      expect(tester.getSize(trigger), const Size(22, 22));
      expect(tester.getRect(search).right,
          lessThanOrEqualTo(tester.getRect(trigger).left));
      for (final id in [
        'view.toggleSidebar',
        'view.togglePanel',
        'workbench.action.toggleAuxiliaryBar',
      ]) {
        expect(find.byKey(ValueKey('title-layout-toggle-$id')), findsOneWidget);
      }
    }

    expectToolbar();
    expectEditorFocus();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(tester.getRect(picker).top, 6);
    expect(tester.getRect(picker).right, lessThan(tester.getRect(trigger).left));
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expectEditorFocus();

    final triggerFocus = tester.widget<InkWell>(trigger).focusNode!;
    triggerFocus.requestFocus();
    await tester.pumpAndSettle();
    await pressChord(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(triggerFocus.hasFocus, isTrue);
    tester.widget<TextField>(editor).focusNode!.requestFocus();
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(650, 900);
    await tester.pumpAndSettle();
    expectToolbar();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expectEditorFocus();

    tester.view.physicalSize = const Size(520, 900);
    await tester.pumpAndSettle();
    expect(trigger, findsNothing);
    await tester.tap(layout);
    await tester.pumpAndSettle();
    final fallback = find.byKey(
      const ValueKey('layout-control-workbench.action.customizeLayout'),
    );
    expect(fallback, findsOneWidget);
    await tester.tap(fallback);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
  });

  testWidgets('P05.398 自定义布局选择主侧栏位置并保留选中状态',
      (tester) async {
    mockNativeDragDrop();
    final semantics = tester.ensureSemantics();
    final workspace = createP025Workspace(tmp);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AlulaApp(
      autoFolder: workspace.path,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 700));
    await openPinnedExplorerFile(tester, find.text('note.txt').first);
    await tester.pump(const Duration(milliseconds: 400));

    const leftId = 'workbench.action.moveSideBarLeft';
    const rightId = 'workbench.action.moveSideBarRight';
    final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
    final trigger = find.byKey(const ValueKey('layout-customization-trigger'));
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    final secondaryVisibility = find.byKey(const ValueKey(
      'layout-customization-workbench.action.toggleAuxiliaryBar',
    ));
    final sidebar = find.byKey(const ValueKey('wb-region-sidebar'));
    final auxiliary = find.byKey(const ValueKey('wb-region-secondarySidebar'));
    final primaryButton =
        find.byKey(const ValueKey('title-layout-toggle-view.toggleSidebar'));
    final secondaryButton = find.byKey(const ValueKey(
      'title-layout-toggle-workbench.action.toggleAuxiliaryBar',
    ));
    final left = find.byKey(const ValueKey('layout-customization-$leftId'));
    final right = find.byKey(const ValueKey('layout-customization-$rightId'));

    void expectPosition({required bool onRight}) {
      expect(picker, findsOneWidget);
      final primary = tester.getRect(sidebar);
      final secondary = tester.getRect(auxiliary);
      expect(primary.left > secondary.left, onRight);
      final primaryX = tester.getRect(primaryButton).left;
      final secondaryX = tester.getRect(secondaryButton).left;
      expect(primaryX > secondaryX, onRight);
      for (final (id, active) in [(leftId, !onRight), (rightId, onRight)]) {
        final finder = find.byKey(ValueKey('layout-customization-state-$id'));
        final data = tester.getSemantics(finder).getSemanticsData();
        expect(
          data.flagsCollection.isSelected,
          active ? Tristate.isTrue : Tristate.isFalse,
        );
      }
    }

    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.tap(secondaryVisibility);
    await tester.pumpAndSettle();
    expect(left, findsOneWidget);
    expect(right, findsOneWidget);
    expect(find.descendant(of: picker, matching: find.text('主侧栏位置')),
        findsOneWidget);
    expectPosition(onRight: false);
    final originalPrimary = tester.getRect(sidebar);
    final originalAuxiliary = tester.getRect(auxiliary);

    await tester.tap(right);
    await tester.pumpAndSettle();
    expectPosition(onRight: true);
    final movedPrimary = tester.getRect(sidebar);
    final movedAuxiliary = tester.getRect(auxiliary);
    expect(movedPrimary.size, originalPrimary.size);
    expect(movedAuxiliary.width, closeTo(originalAuxiliary.width, 0.000001));
    expect(movedAuxiliary.height, originalAuxiliary.height);
    await tester.tap(right);
    await tester.pumpAndSettle();
    expect(tester.getRect(sidebar), movedPrimary);
    expect(tester.getRect(auxiliary), movedAuxiliary);

    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    for (var step = 0; step < 5; step++) {
      await pressChord(tester, LogicalKeyboardKey.arrowDown);
    }
    await pressChord(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectPosition(onRight: false);
    expect(tester.getRect(sidebar), originalPrimary);
    expect(tester.getRect(auxiliary), originalAuxiliary);

    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(await title.commands.execute(rightId), CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 650));
    expect(store.tryLoad()!.sideBarPosition?.name, 'right');
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expectPosition(onRight: true);
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await pressChord(tester, LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    final quickInput = find.byKey(const ValueKey('quick-input'));
    final query = find.descendant(
      of: quickInput,
      matching: find.byType(TextField),
    );
    await tester.enterText(query, '主侧栏移到');
    await tester.pumpAndSettle();
    expect(find.text('查看: 将主侧栏移到左侧'), findsOneWidget);
    expect(find.text('查看: 将主侧栏移到右侧'), findsNothing);
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    semantics.dispose();
  });

  testWidgets('P05.399 自定义布局设置底部面板四种对齐', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 700));
    final trigger = find.byKey(const ValueKey('layout-customization-trigger'));
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    final panel = find.byKey(const ValueKey('wb-region-panel'));
    final editor = find.byKey(const ValueKey('wb-region-editor'));
    final secondary = find.byKey(const ValueKey(
      'layout-customization-workbench.action.toggleAuxiliaryBar',
    ));
    final panelToggle =
        find.byKey(const ValueKey('layout-customization-view.togglePanel'));
    const alignments = ['Left', 'Right', 'Center', 'Justify'];

    Finder row(String suffix) => find.byKey(
          ValueKey('layout-customization-workbench.action.alignPanel$suffix'),
        );
    void expectActive(String suffix) {
      expect(picker, findsOneWidget);
      for (final name in alignments) {
        final sem = tester
            .getSemantics(find.byKey(ValueKey(
              'layout-customization-state-workbench.action.alignPanel$name',
            )))
            .getSemanticsData();
        expect(
          sem.flagsCollection.isSelected,
          name == suffix ? Tristate.isTrue : Tristate.isFalse,
        );
      }
    }

    Future<void> choose(String suffix) async {
      await tester.ensureVisible(row(suffix));
      await tester.tap(row(suffix));
      await tester.pumpAndSettle();
      expectActive(suffix);
    }

    await tester.tap(trigger);
    await tester.pumpAndSettle();
    await tester.tap(secondary);
    await tester.pumpAndSettle();
    await tester.tap(panelToggle);
    await tester.pumpAndSettle();
    expect(row('Left'), findsOneWidget);
    expectActive('Center');
    final content = tester.getRect(editor);
    final centered = tester.getRect(panel);
    expect(centered.left, closeTo(content.left, 1));
    expect(centered.right, closeTo(content.right, 1));

    await choose('Left');
    final left = tester.getRect(panel);
    expect(left.left, lessThan(centered.left));
    expect(left.right, closeTo(centered.right, 1));
    await choose('Right');
    final right = tester.getRect(panel);
    expect(right.left, closeTo(centered.left, 1));
    expect(right.right, greaterThan(centered.right));
    await choose('Justify');
    final full = tester.getRect(panel);
    expect(full.left, closeTo(left.left, 1));
    expect(full.right, closeTo(right.right, 1));
    await choose('Justify');
    expect(tester.getRect(panel), full);
    final justifiedEditor = tester.getRect(editor);
    expect(justifiedEditor.left, closeTo(content.left, 1));
    expect(justifiedEditor.right, closeTo(content.right, 1));
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    for (var step = 0; step < 9; step++) {
      await pressChord(tester, LogicalKeyboardKey.arrowDown);
    }
    await pressChord(tester, LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expectActive('Center');
    expect(tester.getRect(panel), centered);

    await tester.tap(panelToggle);
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    tester.view.physicalSize = const Size(650, 355);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final pickerBottom = tester.getRect(picker).bottom;
    expect(pickerBottom, lessThanOrEqualTo(355));
    expect(tester.getRect(row('Justify')).bottom, greaterThan(pickerBottom));
    final options = find.descendant(
      of: picker,
      matching: find.byType(SingleChildScrollView),
    );
    expect(row('Justify').hitTestable(), findsNothing);
    await tester.dragUntilVisible(
      row('Justify').hitTestable(),
      options,
      const Offset(0, -64),
      maxIteration: 6,
    );
    await tester.pumpAndSettle();
    expect(row('Justify').hitTestable(), findsOneWidget);
    expect(
      find.byKey(const ValueKey('layout-customization-close')).hitTestable(),
      findsOneWidget,
    );
    await choose('Justify');
    await tester.pump(const Duration(milliseconds: 650));
    expect(store.tryLoad()!.panelAlignment?.name, 'justify');

    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    await tester.tap(panelToggle);
    await tester.pumpAndSettle();
    expectActive('Justify');
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    expect(panel, findsOneWidget);
    semantics.dispose();
  });

  testWidgets('P05.402 自定义布局恢复活动栏位置并跨禅模式保存显隐', (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1240, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();

    Future<void> mount() async {
      await tester.pumpWidget(
        AlulaApp(
          autoFolder: fixtureRoot,
          layoutStore: store,
          sessionStore: session,
          keybindingsStore: keybindings,
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
    }

    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    final trigger = find.byKey(const ValueKey('layout-customization-trigger'));
    final activity = find.byKey(const ValueKey('wb-region-activity'));
    final sidebar = find.byKey(const ValueKey('wb-region-sidebar'));
    const command = 'workbench.action.toggleActivityBarVisibility';
    final row = find.byKey(const ValueKey('layout-customization-$command'));
    final rowState = find.byKey(
      const ValueKey('layout-customization-state-$command'),
    );

    Future<void> execute(String id) async {
      final chrome = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
      expect(
        await chrome.commands.execute(id),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
    }

    void expectConfigured(bool visible) {
      expect(picker, findsOneWidget);
      expect(
        tester
            .getSemantics(rowState)
            .getSemanticsData()
            .flagsCollection
            .isToggled,
        visible ? Tristate.isTrue : Tristate.isFalse,
      );
    }

    Future<void> toggle() async {
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    await mount();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);
    for (final (id, location) in [
      ('default', 'side'),
      ('top', 'top'),
      ('bottom', 'bottom'),
    ]) {
      await execute('workbench.action.activityBarLocation.$id');
      final original = tester.getRect(activity);
      expectConfigured(true);
      expect(original.width < original.height, location == 'side');
      if (location == 'side') {
        await pressChord(tester, LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
      } else {
        await toggle();
      }
      expectConfigured(false);
      expect(activity, findsNothing);
      expect(sidebar, findsOneWidget);
      await toggle();
      expectConfigured(true);
      expect(tester.getRect(activity), original);
    }

    final bottom = tester.getRect(activity);
    await execute('workbench.action.activityBarLocation.hide');
    await tester.pump(const Duration(milliseconds: 650));
    expect(store.tryLoad()!.activityBarLocation?.name, 'hidden');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await mount();
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expectConfigured(false);
    await toggle();
    expectConfigured(true);
    expect(tester.getRect(activity), bottom);

    const zen = 'workbench.action.toggleZenMode';
    await execute(zen);
    expectConfigured(true);
    expect(activity, findsNothing);
    await toggle();
    expectConfigured(false);
    await execute(zen);
    expectConfigured(false);
    expect(activity, findsNothing);
    expect(sidebar, findsOneWidget);

    await execute(zen);
    await toggle();
    expectConfigured(true);
    expect(activity, findsNothing);
    await execute(zen);
    expectConfigured(true);
    expect(tester.getRect(activity), bottom);
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    semantics.dispose();
  });

  testWidgets('P05.403 状态栏显隐保留布局和禅模式选择', (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1240, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();

    Future<void> mount() async {
      await tester.pumpWidget(
        AlulaApp(
          autoFolder: fixtureRoot,
          layoutStore: store,
          sessionStore: session,
          keybindingsStore: keybindings,
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
    }

    const statusCommand = 'workbench.action.toggleStatusbarVisibility';
    const zen = 'workbench.action.toggleZenMode';
    final status = find.byType(AlulaStatusBar);
    final editor = find.byKey(const ValueKey('wb-region-editor'));
    final sidebar = find.byKey(const ValueKey('wb-region-sidebar'));
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    final trigger = find.byKey(const ValueKey('layout-customization-trigger'));
    final row = find.byKey(
      const ValueKey('layout-customization-$statusCommand'),
    );
    final rowState = find.byKey(
      const ValueKey('layout-customization-state-$statusCommand'),
    );

    void expectStatus({required bool configured, required bool visible}) {
      expect(picker, findsOneWidget);
      expect(status, visible ? findsOneWidget : findsNothing);
      expect(
        tester
            .getSemantics(rowState)
            .getSemanticsData()
            .flagsCollection
            .isToggled,
        configured ? Tristate.isTrue : Tristate.isFalse,
      );
    }

    Future<void> execute(String id) async {
      final title = tester.widget<AlulaTitleBar>(find.byType(AlulaTitleBar));
      expect(await title.commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> choose() async {
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    await mount();
    final originalBar = tester.getRect(status);
    final originalEditor = tester.getRect(editor);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);
    expectStatus(configured: true, visible: true);
    await choose();
    expectStatus(configured: false, visible: false);
    expect(sidebar, findsOneWidget);
    expect(
      tester.getRect(editor).height,
      closeTo(originalEditor.height + originalBar.height, .001),
    );
    await choose();
    expectStatus(configured: true, visible: true);
    expect(tester.getRect(status), originalBar);
    expect(tester.getRect(editor), originalEditor);

    await execute(zen);
    expectStatus(configured: true, visible: false);
    await choose();
    expectStatus(configured: true, visible: false);
    await execute(zen);
    expectStatus(configured: true, visible: true);

    await choose();
    expectStatus(configured: false, visible: false);
    await execute(zen);
    expectStatus(configured: false, visible: false);
    await choose();
    expectStatus(configured: true, visible: true);
    await execute(zen);
    expectStatus(configured: true, visible: true);
    expect(tester.getRect(status), originalBar);

    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await pressChord(tester, LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    final palette = find.byKey(const ValueKey('quick-input'));
    final query = find.descendant(
      of: palette,
      matching: find.byType(TextField),
    );
    await tester.enterText(query, '切换状态栏可见性');
    await tester.pumpAndSettle();
    final action = find.text('查看: 切换状态栏可见性');
    expect(action, findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(status, findsNothing);

    await tester.tap(find.text('查看(V)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观(A)'));
    await tester.pumpAndSettle();
    final item = find.ancestor(
      of: find.textContaining('状态栏(T)'),
      matching: find.byType(MenuItemButton),
    );
    expect(tester.widget<MenuItemButton>(item).leadingIcon, isA<SizedBox>());
    await tester.tap(item);
    await tester.pumpAndSettle();
    expect(tester.getRect(status), originalBar);
    await execute(statusCommand);
    expect(status, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await mount();
    expect(status, findsNothing);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expectStatus(configured: false, visible: false);
    await choose();
    expectStatus(configured: true, visible: true);
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    semantics.dispose();
  });

  testWidgets('P05.404 菜单栏切换后复用活动栏应用菜单和命令', (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1240, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();

    Future<void> mount() async {
      await tester.pumpWidget(
        AlulaApp(
          autoFolder: fixtureRoot,
          layoutStore: store,
          sessionStore: session,
          keybindingsStore: keybindings,
          windowChromeConfiguration: const WindowChromeConfiguration(
            mode: WorkbenchTitleBarMode.custom,
            targetPlatform: TargetPlatform.windows,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
    }

    const menuCommand = 'workbench.action.toggleMenuBar';
    final chrome = find.byType(AlulaTitleBar);
    final trigger = find.byKey(const ValueKey('layout-customization-trigger'));
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    final row = find.byKey(const ValueKey('layout-customization-$menuCommand'));
    final rowState = find.byKey(
      const ValueKey('layout-customization-state-$menuCommand'),
    );
    final applicationMenu = find.byKey(
      const ValueKey('activity-application-menu'),
    );
    final activity = find.byKey(const ValueKey('wb-region-activity'));
    final classicFile = find.descendant(
      of: chrome,
      matching: find.text('文件(F)'),
    );

    Future<void> execute(String id) async {
      final commands = tester.widget<AlulaTitleBar>(chrome).commands;
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    void expectPreference(bool expanded) {
      expect(picker, findsOneWidget);
      expect(
        tester
            .getSemantics(rowState)
            .getSemanticsData()
            .flagsCollection
            .isToggled,
        expanded ? Tristate.isTrue : Tristate.isFalse,
      );
    }

    void expectCompactPlacement() {
      expect(classicFile, findsNothing);
      expect(applicationMenu, findsOneWidget);
      final bounds = tester.getRect(find.descendant(
        of: activity,
        matching: find.byKey(const ValueKey('activity-bar-checklist-menu')),
      ));
      final button = tester.getRect(applicationMenu);
      expect(bounds.contains(button.center), isTrue);
      expect(button.top, bounds.top);
      expect(button.left, bounds.left);
    }

    await mount();
    expect(classicFile, findsOneWidget);
    expect(applicationMenu, findsNothing);
    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);
    expectPreference(true);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expectPreference(false);
    expectCompactPlacement();
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await tester.tap(applicationMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看(V)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观(A)'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('菜单栏(M)'));
    await tester.pumpAndSettle();
    expect(classicFile, findsOneWidget);
    expect(applicationMenu, findsNothing);

    await execute(menuCommand);
    expectCompactPlacement();
    for (final location in ['top', 'bottom']) {
      await execute('workbench.action.activityBarLocation.$location');
      expectCompactPlacement();
    }
    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await mount();
    expectCompactPlacement();

    await execute('workbench.action.activityBarLocation.hide');
    expect(activity, findsNothing);
    expect(applicationMenu, findsNothing);
    expect(classicFile, findsNothing);
    await pressChord(tester, LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    final palette = find.byKey(const ValueKey('quick-input'));
    final query = find.descendant(
      of: palette,
      matching: find.byType(TextField),
    );
    await tester.enterText(query, '切换菜单栏');
    await tester.pumpAndSettle();
    final action = find.text('查看: 切换菜单栏');
    expect(action, findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(classicFile, findsOneWidget);
    expect(applicationMenu, findsNothing);
    semantics.dispose();
  });

  testWidgets('P05.405 布局密度即时收缩主窗栏并保留活动栏大小与偏好', (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1240, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();

    Future<void> mount() async {
      await tester.pumpWidget(
        AlulaApp(
          autoFolder: fixtureRoot,
          layoutStore: store,
          sessionStore: session,
          keybindingsStore: keybindings,
          windowChromeConfiguration: const WindowChromeConfiguration(
            mode: WorkbenchTitleBarMode.custom,
            targetPlatform: TargetPlatform.windows,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
    }

    const commandPrefix = 'workbench.action.setLayoutDensity';
    final titleBar = find.byType(AlulaTitleBar);
    final activity = find.byKey(const ValueKey('wb-region-activity'));
    final editor = find.byKey(const ValueKey('wb-region-editor'));
    final statusBar = find.byType(AlulaStatusBar);
    final customize = find.byKey(
      const ValueKey('layout-customization-trigger'),
    );
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    Finder row(String name) =>
        find.byKey(ValueKey('layout-customization-$commandPrefix.$name'));
    Finder state(String name) =>
        find.byKey(ValueKey('layout-customization-state-$commandPrefix.$name'));

    void expectSelected(String name, bool selected) {
      expect(
        tester
            .getSemantics(state(name))
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        selected ? Tristate.isTrue : Tristate.isFalse,
      );
    }

    Future<void> execute(String id) async {
      final commands = tester.widget<AlulaTitleBar>(titleBar).commands;
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    await mount();
    final initialActivity = tester.getRect(activity);
    final initialEditor = tester.getRect(editor);
    final initialStatus = tester.getRect(statusBar);
    expect(initialActivity.width, closeTo(48, .01));
    expect(initialStatus.height, 28);
    await tester.tap(customize);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(row('compact'), findsOneWidget);
    await tester.ensureVisible(row('default'));
    await tester.pumpAndSettle();
    expectSelected('default', true);
    await tester.ensureVisible(row('compact'));
    await tester.pumpAndSettle();
    await tester.tap(row('compact'));
    await tester.pumpAndSettle();
    expectSelected('compact', true);
    expect(tester.getRect(activity).width, closeTo(40, .01));
    expect(tester.getRect(statusBar).height, 22);
    final compactEditor = tester.getRect(editor);
    expect(compactEditor.width, greaterThan(initialEditor.width));
    expect(compactEditor.height - initialEditor.height, closeTo(10, .01));
    await tester.tap(row('compact'));
    await tester.pumpAndSettle();
    expect(tester.getRect(editor), compactEditor);
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    await execute('workbench.action.activityBarLocation.top');
    expect(tester.getRect(activity).height, closeTo(44, .01));
    await execute('workbench.action.activityBarLocation.bottom');
    expect(tester.getRect(activity).height, closeTo(44, .01));
    await execute('workbench.action.activityBarLocation.hide');
    expect(activity, findsNothing);
    await execute('workbench.action.activityBarLocation.default');
    expect(tester.getRect(activity).width, closeTo(40, .01));

    await tester.pump(const Duration(milliseconds: 650));
    final saved = store.tryLoad()!;
    expect(saved.toJson()['layoutDensity'], 'compact');
    expect(saved.activityBarSize?.jsonValue, 'default');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await mount();
    expect(tester.getRect(activity).width, closeTo(40, .01));
    expect(tester.getRect(statusBar).height, 22);
    await tester.tap(find.text('查看(V)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观(A)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('布局密度'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('默认').last);
    await tester.pumpAndSettle();
    expect(tester.getRect(activity), initialActivity);
    expect(tester.getRect(statusBar), initialStatus);
    expect(tester.getRect(editor), initialEditor);
    await tester.tapAt(
      tester.getCenter(activity),
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity Bar Size'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-bar-size-compact')));
    await tester.pumpAndSettle();
    expect(tester.getRect(activity).width, closeTo(36, .01));
    await execute('$commandPrefix.compact');
    expect(tester.getRect(activity).width, closeTo(32, .01));
    await execute('$commandPrefix.default');
    expect(tester.getRect(activity).width, closeTo(36, .01));
    await tester.pump(const Duration(milliseconds: 650));
    expect(store.tryLoad()!.activityBarSize?.jsonValue, 'compact');
    expect(store.tryLoad()!.toJson()['layoutDensity'], 'default');
    semantics.dispose();
  });

  testWidgets('P05.406 一次恢复默认同步七项偏好并保持选择器', (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1260, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Future<void> mount() async {
      await tester.pumpWidget(
        AlulaApp(
          autoFolder: fixtureRoot,
          layoutStore: store,
          sessionStore: session,
          keybindingsStore: keybindings,
          windowChromeConfiguration: const WindowChromeConfiguration(
            mode: WorkbenchTitleBarMode.custom,
            targetPlatform: TargetPlatform.windows,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 650));
    }

    final title = find.byType(AlulaTitleBar);
    final trigger = find.byKey(const ValueKey('layout-customization-trigger'));
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    final restore = find.byKey(
      const ValueKey('layout-customization-restore-defaults'),
    );
    final close = find.byKey(const ValueKey('layout-customization-close'));
    final activity = find.byKey(const ValueKey('wb-region-activity'));
    final sidebar = find.byKey(const ValueKey('wb-region-sidebar'));
    final secondary = find.byKey(const ValueKey('wb-region-secondarySidebar'));
    final editor = find.byKey(const ValueKey('wb-region-editor'));
    final panel = find.byKey(const ValueKey('wb-region-panel'));
    final status = find.byType(AlulaStatusBar);
    final compact = find.byKey(const ValueKey('activity-application-menu'));
    final fileMenu = find.text('文件(F)');

    Future<void> execute(String id) async {
      final commands = tester.widget<AlulaTitleBar>(title).commands;
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    void expectRestored() {
      expect(activity, findsOneWidget);
      expect(tester.getRect(activity).width, closeTo(36, .01));
      expect(
        tester.getRect(sidebar).left,
        lessThan(tester.getRect(editor).left),
      );
      expect(
        tester.getRect(panel).top,
        greaterThan(tester.getRect(editor).top),
      );
      expect(secondary, findsOneWidget);
      expect(tester.getRect(status).height, 28);
      expect(fileMenu, findsOneWidget);
      expect(compact, findsNothing);
      expect(
        tester
            .widget<AlulaTitleBar>(title)
            .commands
            .context['isMainEditorCenteredLayout'],
        true,
      );
    }

    await mount();
    await tester.tapAt(
      tester.getCenter(activity),
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity Bar Size'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('activity-bar-size-compact')));
    await tester.pumpAndSettle();

    for (final id in [
      'workbench.action.activityBarLocation.bottom',
      movePrimarySideBarRightCommandId,
      'workbench.actions.view.problems',
      'workbench.action.alignPanelLeft',
      'workbench.action.positionPanelRight',
      'workbench.action.toggleAuxiliaryBar',
      'workbench.action.toggleCenteredLayout',
      alignQuickInputCenterCommandId,
      compactLayoutDensityCommandId,
      toggleStatusBarVisibilityCommandId,
      toggleMenuBarCommandId,
    ]) {
      await execute(id);
    }
    expect(panel, findsOneWidget);
    expect(status, findsNothing);
    expect(compact, findsOneWidget);
    expect(tester.getRect(activity).height, 44);

    await tester.tap(trigger);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(tester.getRect(picker).top, greaterThan(120));
    expect(restore, findsOneWidget);

    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(tester.getRect(picker).top, 6);
    expectRestored();
    final normal = [
      for (final f in [activity, sidebar, editor, panel, status])
        tester.getRect(f),
    ];
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect([
      for (final f in [activity, sidebar, editor, panel, status])
        tester.getRect(f),
    ], normal);

    tester.view.physicalSize = const Size(650, 455);
    await tester.pumpAndSettle();
    expect(restore.hitTestable(), findsOneWidget);
    expect(close.hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(1260, 920);
    await tester.pumpAndSettle();
    await pressChord(tester, LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
    await tester.pump(const Duration(milliseconds: 650));
    final saved = store.tryLoad()!.toJson();
    expect(saved['activityBarLocation'], 'side');
    expect(saved['activityBarSize'], 'compact');
    expect(saved['sideBarPosition'], 'left');
    expect(saved['panelAlignment'], 'center');
    expect(saved['layoutDensity'], 'default');
    expect(store.loadQuickInputPosition().name, 'top');
    expect(store.loadStatusBarVisibility(), true);
    expect(store.loadCompactMenuBar(), false);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await mount();
    expectRestored();
  });

  testWidgets('P05.408 主窗底部间距跟随密度和状态栏', (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1240, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AlulaApp(
        autoFolder: fixtureRoot,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
        windowChromeConfiguration: const WindowChromeConfiguration(
          mode: WorkbenchTitleBarMode.custom,
          targetPlatform: TargetPlatform.windows,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));

    final title = find.byType(AlulaTitleBar);
    final status = find.byType(AlulaStatusBar);
    final editor = find.byKey(const ValueKey('wb-region-editor'));
    final panel = find.byKey(const ValueKey('wb-region-panel'));
    Finder region(String name) => find.byKey(ValueKey('wb-region-$name'));

    void expectGutter(double gap) {
      final limit = status.evaluate().isEmpty
          ? tester.view.physicalSize.height
          : tester.getRect(status).top;
      final visibleBottom = [
        for (final name in [
          'activity',
          'sidebar',
          'editor',
          'secondarySidebar',
          'panel',
        ])
          if (region(name).evaluate().isNotEmpty)
            tester.getRect(region(name)).bottom,
      ].reduce((a, b) => a > b ? a : b);
      expect(limit - visibleBottom, closeTo(gap, .01));
    }

    Future<void> execute(String id) async {
      final commands = tester.widget<AlulaTitleBar>(title).commands;
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    expect(status, findsOneWidget);
    expectGutter(4);
    final editorWithStatus = tester.getRect(editor);

    await execute(toggleStatusBarVisibilityCommandId);
    expect(status, findsNothing);
    expectGutter(4);
    expect(tester.getRect(editor).height - editorWithStatus.height,
        closeTo(28, .001));
    await execute(toggleStatusBarVisibilityCommandId);

    await execute('workbench.actions.view.problems');
    expect(panel, findsOneWidget);
    for (final position in ['Top', 'Right', 'Bottom']) {
      await execute('workbench.action.positionPanel$position');
      expectGutter(4);
    }

    await execute(compactLayoutDensityCommandId);
    expectGutter(0);
    await execute(toggleStatusBarVisibilityCommandId);
    expect(status, findsNothing);
    expectGutter(0);
    await execute(defaultLayoutDensityCommandId);
    expectGutter(4);

    await execute('workbench.action.toggleZenMode');
    expect(panel, findsNothing);
    expect(status, findsNothing);
    expectGutter(4);
    await execute(compactLayoutDensityCommandId);
    expectGutter(0);
    await execute('workbench.action.toggleZenMode');
    expect(panel, findsOneWidget);
    expectGutter(0);
  });

  testWidgets('P05.409 主窗两侧间距跟随密度与活动栏位置', (tester) async {
    mockNativeDragDrop();
    tester.view.physicalSize = const Size(1240, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AlulaApp(
        autoFolder: fixtureRoot,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
        windowChromeConfiguration: const WindowChromeConfiguration(
          mode: WorkbenchTitleBarMode.custom,
          targetPlatform: TargetPlatform.windows,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 650));

    final title = find.byType(AlulaTitleBar);
    final activity = find.byKey(const ValueKey('activity-bar-checklist-menu'));
    Finder region(String name) => find.byKey(ValueKey('wb-region-$name'));
    final activityAllocation = region('activity');
    final primary = region('sidebar');
    final secondary = region('secondarySidebar');
    final panel = region('panel');
    final editor = region('editor');

    void expectGutters(double width) {
      final visible = [
        activity,
        primary,
        secondary,
        panel,
        editor,
      ].where((finder) => finder.evaluate().isNotEmpty).map(tester.getRect);
      final left = visible
          .map((rect) => rect.left)
          .reduce((a, b) => a < b ? a : b);
      final right = visible
          .map((rect) => rect.right)
          .reduce((a, b) => a > b ? a : b);
      expect(left, closeTo(width, .01));
      expect(tester.view.physicalSize.width - right, closeTo(width, .01));
    }

    Future<void> execute(String id) async {
      final commands = tester.widget<AlulaTitleBar>(title).commands;
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    const side = 'view.toggleSidebar';
    const flip = 'workbench.action.toggleSidebarPosition';
    const aux = 'workbench.action.toggleAuxiliaryBar';
    const moveRail = 'workbench.action.activityBarLocation';
    const maximize = 'workbench.action.toggleMaximizedPanel';

    expectGutters(4);
    expect(tester.getRect(activityAllocation).width, 48);
    expect(tester.getRect(activity).width, 44);
    expect(tester.getRect(primary).left, 48);

    await execute(aux);
    await execute(flip);
    expectGutters(4);
    expect(tester.getRect(activity).right, 1236);
    expect(tester.getRect(primary).right, 1192);
    expect(tester.getRect(secondary).left, 4);

    await execute(side);
    expect(primary, findsNothing);
    expectGutters(4);
    expect(tester.getRect(activity).width, 44);
    await execute('$moveRail.hide');
    expect(activity, findsNothing);
    expectGutters(4);

    await execute(side);
    for (final location in ['top', 'bottom']) {
      await execute('$moveRail.$location');
      expectGutters(4);
      expect(tester.getRect(activity).height, 44);
      expect(tester.getRect(activity).right, 1236);
    }
    await execute('$moveRail.default');
    expectGutters(4);

    await execute('workbench.actions.view.problems');
    await execute('workbench.action.positionPanelRight');
    expectGutters(4);
    expect(tester.getRect(primary).left - tester.getRect(panel).right,
        closeTo(4, 0.000001));
    expect(tester.getRect(activity).width, 44);
    await execute(flip);
    expectGutters(4);
    expect(tester.getRect(activity).width, 44);
    await execute('workbench.action.positionPanelLeft');
    expectGutters(4);
    expect(tester.getRect(panel).left - tester.getRect(primary).right,
        closeTo(4, 0.000001));
    expect(tester.getRect(activity).width, 44);
    await execute('workbench.action.positionPanelBottom');
    await execute(flip);
    await execute(maximize);
    expect(panel, findsOneWidget);
    expectGutters(4);
    await execute(maximize);
    expectGutters(4);

    await execute('workbench.action.toggleZenMode');
    expect(activity, findsNothing);
    expect(panel, findsNothing);
    final zen = tester.getRect(find.byType(WorkbenchGrid));
    expect(zen.left, 4);
    expect(zen.right, 1236);
    await execute('workbench.action.toggleZenMode');

    await execute(compactLayoutDensityCommandId);
    expectGutters(0);
    expect(tester.getRect(activityAllocation).width, 40);
    expect(tester.getRect(activity).width, 40);
    await execute(flip);
    expectGutters(0);
    expect(tester.getRect(primary).left, 40);
  });

  testWidgets('P05.9 标题栏布局控制切换侧栏与面板并同步现有入口',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(580, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    final layoutControl = find.byKey(const ValueKey('layout-controls-control'));
    final sidebarRegion = find.byKey(const ValueKey('wb-region-sidebar'));
    final panelRegion = find.byKey(const ValueKey('wb-region-panel'));
    final sidebarItem =
        find.byKey(const ValueKey('layout-control-view.toggleSidebar'));
    final panelItem =
        find.byKey(const ValueKey('layout-control-view.togglePanel'));

    expect(sidebarRegion, findsOneWidget);
    expect(panelRegion, findsNothing, reason: '面板默认折叠');
    final statusBar = find.byType(AlulaStatusBar);
    bool statusPanelCollapsed() =>
        tester.widget<AlulaStatusBar>(statusBar).panelCollapsed;
    final panelArrow = find.descendant(
      of: statusBar,
      matching: find.byIcon(Icons.keyboard_arrow_up),
    );
    expect(statusPanelCollapsed(), isTrue);
    await tester.tap(panelArrow);
    await tester.pumpAndSettle();
    expect(panelRegion, findsOneWidget);
    expect(statusPanelCollapsed(), isFalse, reason: '状态栏点击应同步面板展开图标');
    await pressChord(tester, LogicalKeyboardKey.keyJ, control: true);
    await tester.pumpAndSettle();
    expect(panelRegion, findsNothing);
    expect(statusPanelCollapsed(), isTrue, reason: '快捷键折叠应同步状态栏');

    await tester.tap(layoutControl);
    await tester.pumpAndSettle();
    expect(
      tester.widget<MenuItemButton>(sidebarItem).leadingIcon,
      isA<Icon>(),
      reason: '展开的侧栏应显示选中状态',
    );
    expect(
      tester.widget<MenuItemButton>(panelItem).leadingIcon,
      isA<SizedBox>(),
      reason: '折叠的面板应显示未选中状态',
    );
    await tester.tap(sidebarItem);
    await tester.pumpAndSettle();
    expect(sidebarRegion, findsNothing);

    await tester.tap(layoutControl);
    await tester.pumpAndSettle();
    expect(
      tester.widget<MenuItemButton>(sidebarItem).leadingIcon,
      isA<SizedBox>(),
      reason: '再次打开菜单时读取最新侧栏状态',
    );
    await tester.tap(panelItem);
    await tester.pumpAndSettle();
    expect(panelRegion, findsOneWidget);
    expect(statusPanelCollapsed(), isFalse, reason: '布局菜单展开应同步状态栏');
    expect(
      find.descendant(
        of: statusBar,
        matching: find.byIcon(Icons.keyboard_arrow_down),
      ),
      findsOneWidget,
    );

    // View > Appearance 和默认快捷键仍执行相同的注册命令。
    if (find.text('查看(V)').evaluate().isEmpty) {
      await tester.tap(find.byKey(const ValueKey('title-menu-overflow')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('查看(V)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('外观(A)'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('切换面板(P)'));
    await tester.pumpAndSettle();
    expect(panelRegion, findsNothing);
    expect(statusPanelCollapsed(), isTrue, reason: '外观菜单折叠应同步状态栏');
    await pressChord(tester, LogicalKeyboardKey.keyB, control: true);
    expect(sidebarRegion, findsOneWidget);
  });

  testWidgets(
    'narrow workbench title keeps the command center, menus and controls in reach',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      for (final width in [680.0, 640.0, 520.0, 1024.0, 1200.0]) {
        tester.view.physicalSize = Size(width, 720);
        await tester.pumpWidget(AlulaApp(
          autoFolder: fixtureRoot,
          layoutStore: store,
          sessionStore: session,
          keybindingsStore: keybindings,
          windowControls: true,
        ));
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.takeException(), isNull, reason: 'width $width');
        final titleBar = find.byType(AlulaTitleBar);
        final titleBounds = tester.getRect(titleBar);
        final center = find.byKey(const ValueKey('command-center-control'));
        final layout = find.byKey(const ValueKey('layout-controls-control'));
        final close =
            find.descendant(of: titleBar, matching: find.byMaterialTooltip('关闭'));
        final fileMenu = find.descendant(
          of: titleBar,
          matching: find.byMaterialTooltip('文件'),
        );
        final overflow = find.byKey(const ValueKey('title-menu-overflow'));
        final menuEntry = fileMenu.evaluate().isEmpty ? overflow : fileMenu;
        final controls = [center, layout, menuEntry];
        if (Theme.of(tester.element(titleBar)).platform ==
            TargetPlatform.linux) {
          controls.add(close);
        }
        for (final control in controls) {
          expect(control, findsOneWidget, reason: 'width $width');
          final rect = tester.getRect(control);
          expect(rect.width, greaterThan(0));
          expect(rect.left, greaterThanOrEqualTo(titleBounds.left));
          expect(rect.right, lessThanOrEqualTo(titleBounds.right));
        }
        if (controls.contains(close)) {
          expect(tester.getRect(close).right, closeTo(titleBounds.right, 0.01));
        }
        final centerBounds = tester.getRect(center);
        expect(tester.getRect(menuEntry).right, lessThan(centerBounds.left));
        if (Theme.of(tester.element(titleBar)).platform ==
            TargetPlatform.windows) {
          if (width == 680 || width == 1200) {
            expect(centerBounds.left, closeTo(width == 680 ? 172.8 : 397.6, 1));
            expect(centerBounds.right, closeTo(width == 680 ? 422.4 : 855.2, 1));
          }
        }
        if (width <= 680) {
          expect(fileMenu, findsNothing);
          await tester.tap(overflow);
          await tester.pumpAndSettle();
          await tester.tap(find.text('文件(F)'));
          await tester.pumpAndSettle();
          expect(find.text('打开文件夹(O)'), findsOneWidget);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.text('打开文件夹(O)'), findsNothing);
        }
        if (width >= 1024) {
          expect(centerBounds.width, greaterThan(240));
          expect(centerBounds.width, lessThanOrEqualTo(width * 0.38 + 2));
        }
        await tester.tap(center);
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('quick-input')), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.tap(layout);
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey(width >= 600
              ? 'layout-customization-picker'
              : 'layout-control-view.togglePanel')),
          findsOneWidget,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      }
    },
    variant: const TargetPlatformVariant(
        {TargetPlatform.windows, TargetPlatform.linux}),
  );


  for (final withEditor in [true, false]) {
    testWidgets(
      'panel shortcut retains the Problems reopen route (editor: $withEditor)',
      (tester) async {
        late CommandService commands;
        await tester.pumpWidget(
          MaterialApp(
            home: WorkbenchPage(
              layoutStore: store,
              sessionStore: session,
              keybindingsStore: keybindings,
              onCommandServiceReady: (value) => commands = value,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final editor = find.byType(RustTextInputField);
        if (withEditor) {
          await pressChord(tester, LogicalKeyboardKey.keyN, control: true);
          await tester.pumpAndSettle();
          expect(editor, findsOneWidget);
        } else {
          final result = await commands.execute(
            'workbench.action.closeAllEditors',
          );
          expect(result, CommandExecutionStatus.executed);
          await tester.pumpAndSettle();
          expect(editor, findsNothing);
        }
        final panel = find.byKey(const ValueKey('wb-region-panel'));
        final problemsFocus = find.byKey(
          const ValueKey('problems-panel-focus'),
        );
        bool hasProblemsFocus() =>
            tester.widget<Focus>(problemsFocus).focusNode!.hasFocus;

        await tester.tap(find.byKey(const ValueKey('status-problems')));
        await tester.pumpAndSettle();
        expect(panel, findsOneWidget);
        expect(problemsFocus, findsOneWidget);
        expect(hasProblemsFocus(), isTrue);

        await pressChord(tester, LogicalKeyboardKey.keyJ, control: true);
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        if (withEditor) {
          expect(
            tester.widget<RustTextInputField>(editor).focusNode?.hasFocus,
            isTrue,
          );
        }

        await pressChord(
          tester,
          LogicalKeyboardKey.keyM,
          control: true,
          shift: true,
        );
        await tester.pumpAndSettle();
        expect(panel, findsOneWidget);
        expect(hasProblemsFocus(), isTrue);

        final status = find.byType(AlulaStatusBar);
        await tester.tap(
          find.descendant(
            of: status,
            matching: find.byIcon(Icons.keyboard_arrow_down),
          ),
        );
        await tester.pumpAndSettle();
        expect(panel, findsNothing);
        if (withEditor) {
          expect(
            tester.widget<RustTextInputField>(editor).focusNode?.hasFocus,
            isTrue,
          );
        }

        await pressChord(
          tester,
          LogicalKeyboardKey.keyM,
          control: true,
          shift: true,
        );
        await tester.pumpAndSettle();
        expect(panel, findsOneWidget);
        expect(hasProblemsFocus(), isTrue);

        if (withEditor) {
          await pressChord(tester, LogicalKeyboardKey.keyM,
              control: true, shift: true);
          await tester.pumpAndSettle();
          expect(panel, findsNothing);
          expect(
            await commands.execute('workbench.action.closeAllEditors'),
            CommandExecutionStatus.executed,
          );
          await tester.pumpAndSettle();
          expect(editor, findsNothing);

          await tester.tap(find.byKey(const ValueKey('status-problems')));
          await tester.pumpAndSettle();
          expect(hasProblemsFocus(), isTrue);
          await pressChord(tester, LogicalKeyboardKey.keyJ, control: true);
          await tester.pumpAndSettle();
          expect(panel, findsNothing);

          await pressChord(tester, LogicalKeyboardKey.keyM,
              control: true, shift: true);
          await tester.pumpAndSettle();
          expect(panel, findsOneWidget);
          expect(hasProblemsFocus(), isTrue);
        }
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.linux,
      }),
    );
  }

  testWidgets('W3-1 快速打开：Ctrl+P → 筛选文件 → 回车打开', (tester) async {
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    await pressChord(tester, LogicalKeyboardKey.keyP, control: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('quick-input')), findsOneWidget);

    await tester.enterText(
        find.descendant(
            of: find.byKey(const ValueKey('quick-input')),
            matching: find.byType(TextField)),
        'main');
    for (var attempt = 0; attempt < 100; attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump();
      if (find.byKey(const ValueKey('qi-main.rs')).evaluate().isNotEmpty) break;
    }
    expect(find.byKey(const ValueKey('qi-main.rs')), findsOneWidget);
    await pressChord(tester, LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey('quick-input')), findsNothing);
    expect(find.text('main.rs'), findsNWidgets(3));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('explorer-tree-focus')),
        matching: find.byWidgetPredicate((widget) =>
            widget is Semantics && widget.properties.selected == true),
      ),
      findsOneWidget,
    );
  });

  testWidgets('W3-2 keybindings.json：重绑定与移除', (tester) async {
    File(keybindings.resolvePath()).writeAsStringSync(
        '[{"key":"ctrl+i","command":"view.quickOpen"},'
        '{"key":"ctrl+p","command":"-view.quickOpen"}]');
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    // 旧键位 Ctrl+P 已被移除：不再打开面板
    await pressChord(tester, LogicalKeyboardKey.keyP, control: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('quick-input')), findsNothing,
        reason: '-command 移除后 Ctrl+P 不应触发');

    // 新键位 Ctrl+I 打开快速打开
    await pressChord(tester, LogicalKeyboardKey.keyI, control: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('quick-input')), findsOneWidget,
        reason: '重绑定后的 Ctrl+I 应生效');
  });

  testWidgets('feat-010 撤销/重做/查找替换端到端（含 FFI 一致性）', (tester) async {
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    // 打开 Cargo.toml 并编辑
    await tester.tap(find.text('Cargo.toml'));
    await tester.pump(const Duration(milliseconds: 300));
    final editor = tester.widget<TextField>(find.byType(TextField));
    final before = editor.controller!.text;
    await tester.enterText(find.byType(TextField), '${before}XX');
    await tester.pump(const Duration(milliseconds: 100));

    // 撤销：回退到编辑前
    await pressChord(tester, LogicalKeyboardKey.keyZ, control: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .controller!
            .text,
        before,
        reason: 'Ctrl+Z 应回退到编辑前');

    // 重做：恢复编辑（Ctrl+Shift+Z）
    await pressChord(tester, LogicalKeyboardKey.keyZ,
        control: true, shift: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .controller!
            .text,
        '${before}XX',
        reason: 'Ctrl+Shift+Z 应恢复编辑');

    // 查找替换：Ctrl+H 打开（含替换字段）→ 全部替换 workspace → WORKSPACE
    await pressChord(tester, LogicalKeyboardKey.keyH, control: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('find-bar')), findsOneWidget);

    final bar = find.byKey(const ValueKey('find-bar'));
    await tester.enterText(
        find.descendant(of: bar, matching: find.byType(TextField)).first,
        'workspace');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.descendant(of: bar, matching: find.textContaining('/')),
        findsOneWidget,
        reason: '应有匹配计数（x/y）');

    await tester.enterText(
        find.descendant(of: bar, matching: find.byType(TextField)).at(1),
        'WORKSPACE');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byMaterialTooltip('全部替换'));
    await tester.pump(const Duration(milliseconds: 200));

    final after = tester
        .widget<TextField>(find.byType(TextField).first)
        .controller!
        .text;
    expect(after, contains('WORKSPACE'));
    expect(after.contains('workspace'), isFalse,
        reason: '区分大小写模式下 workspace 应全部被替换');

    // FFI 一致性：撤销全部替换 → 文本恢复（经 diff→FFI 反向同步）。
    // 先把焦点点回编辑器（替换输入框的原生 undo 只管自己的文本）。
    await tester.tap(find.byType(TextField).first);
    await tester.pump(const Duration(milliseconds: 100));
    await pressChord(tester, LogicalKeyboardKey.keyZ, control: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(
        tester
            .widget<TextField>(find.byType(TextField).first)
            .controller!
            .text,
        '${before}XX',
        reason: '撤销应恢复替换前文本（Rust 侧经 diff 反向同步）');
  });

  testWidgets('P04.22 Ctrl+Delete/Backspace 删除单词并可撤销重做保存', (tester) async {
    await tester.runAsync(() async {
      const sample = 'fn main() { println!("linux-save-ok"); }\n';
      final workspace = createP025Workspace(tmp, content: sample);
      await openP025Note(tester, workspace, store, session, keybindings);
      await tester.tap(find.byType(EditableText).first);
      await tester.pump();
      await pressChord(tester, LogicalKeyboardKey.home, control: true);
      await pressChord(tester, LogicalKeyboardKey.delete, control: true);

      final file = File('${workspace.path}/note.txt');
      const firstWordDeleted = ' main() { println!("linux-save-ok"); }\n';
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(file.readAsStringSync(), firstWordDeleted);

      await pressChord(tester, LogicalKeyboardKey.keyZ, control: true);
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(file.readAsStringSync(), sample);

      final editorController =
          tester.widget<TextField>(find.byType(TextField).first).controller!;
      editorController.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 2,
      );
      await tester.pump();
      await pressChord(tester, LogicalKeyboardKey.delete, control: true);
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(file.readAsStringSync(), firstWordDeleted);

      await pressChord(tester, LogicalKeyboardKey.keyZ, control: true);
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(file.readAsStringSync(), sample);

      await pressChord(tester, LogicalKeyboardKey.keyZ,
          control: true, shift: true);
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(file.readAsStringSync(), firstWordDeleted);

      await pressChord(tester, LogicalKeyboardKey.end, control: true);
      await pressChord(tester, LogicalKeyboardKey.backspace, control: true);
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        file.readAsStringSync(),
        firstWordDeleted.substring(0, firstWordDeleted.length - 1),
      );

      await pressChord(tester, LogicalKeyboardKey.keyZ, control: true);
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(file.readAsStringSync(), firstWordDeleted);
    });
  });

  testWidgets('P04.22 多光标单词删除按倒序同步并可撤销', (tester) async {
    await tester.runAsync(() async {
      const sample = 'one two\none three\n';
      final workspace = createP025Workspace(tmp, content: sample);
      await openP025Note(tester, workspace, store, session, keybindings);
      await tester.tap(find.byType(EditableText).first);
      await tester.pump();
      await pressChord(tester, LogicalKeyboardKey.home, control: true);
      await pressChord(
        tester,
        LogicalKeyboardKey.arrowDown,
        control: true,
        alt: true,
      );
      await pressChord(tester, LogicalKeyboardKey.delete, control: true);

      final file = File('${workspace.path}/note.txt');
      const deleted = ' two\n three\n';
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(file.readAsStringSync(), deleted);

      await pressChord(tester, LogicalKeyboardKey.keyZ, control: true);
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 300));
      expect(file.readAsStringSync(), sample);
    });
  });

  testWidgets('feat-git 面板：视图切换/状态/暂存/提交', (tester) async {
    mockNativeDragDrop();
    // 真实 git 子进程需要 runAsync（widget 测试默认假 async zone）
    await tester.runAsync(() async {
      final repo = await createTempRepo(
          prefix: 'alula_git_widget', extraFiles: {'hello.py': 'print(1)\n'});
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() async {
          for (var attempt = 0; attempt < 50; attempt++) {
            if (!repo.existsSync()) return;
            try {
              await repo.delete(recursive: true);
              return;
            } on FileSystemException {
              if (attempt == 49) rethrow;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
          }
        });
      });
      await tester.pumpWidget(AlulaApp(
        autoFolder: repo.path,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
      ));
      await _waitForWidget(tester, find.text('hello.py'),
          reason: 'Explorer has loaded the temporary workspace before switching');
      await tester.tap(find.byMaterialTooltip('源代码管理'));
      await _waitForWidget(tester, find.byKey(const ValueKey('git-w-hello.py')),
          reason: 'Git status has published the untracked fixture row');

      expect(find.text('源代码管理'), findsWidgets);
      expect(find.text('main'), findsOneWidget, reason: '分支名展示');
      expect(find.text('hello.py'), findsOneWidget, reason: '未跟踪文件列出');
      expect(find.text('更改（1）'), findsOneWidget);

      // 暂存 hello.py
      await tester.tap(find.byMaterialTooltip('暂存'));
      final stagedHeading = find.text('暂存的更改（1）');
      final stagedWait = Stopwatch()..start();
      while (stagedHeading.evaluate().isEmpty &&
          stagedWait.elapsed < const Duration(seconds: 10)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
      expect(stagedHeading, findsOneWidget, reason: '暂存操作应在 10 秒内显示暂存区');

      // 提交
      await tester.enterText(
          find.byKey(const ValueKey('commit-input')), 'test: widget 提交');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('commit-button')));
      await _waitForWidget(
        tester,
        find.text('工作区干净'),
        reason: '提交后无更改',
      );

      // 真 git 验证：仓库应有两个提交
      final log = await Process.run('git', ['log', '--oneline'],
          workingDirectory: repo.path);
      final lines = (log.stdout as String)
          .split('\n')
          .where((l) => l.isNotEmpty)
          .length;
      expect(lines, 2);
    });
  });

  testWidgets('Git changes list opens resources without staging on Space',
      (tester) async {
    mockNativeDragDrop();
    await tester.runAsync(() async {
      final repo = await createTempRepo(
        prefix: 'alula_git_keyboard',
        extraFiles: {
          'alpha.txt': 'alpha\n',
          'beta.txt': 'beta\n',
        },
      );
      final seed = await Process.run('git', ['add', 'alpha.txt', 'beta.txt'],
          workingDirectory: repo.path);
      expect(seed.exitCode, 0);
      final commit = await Process.run('git', ['commit', '-m', 'seed changes'],
          workingDirectory: repo.path);
      expect(commit.exitCode, 0);
      File('${repo.path}/alpha.txt').writeAsStringSync('alpha changed\n');
      File('${repo.path}/beta.txt').writeAsStringSync('beta changed\n');
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() async {
          for (var attempt = 0; attempt < 50; attempt++) {
            if (!repo.existsSync()) return;
            try {
              await repo.delete(recursive: true);
              return;
            } on FileSystemException {
              if (attempt == 49) rethrow;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
          }
        });
      });
      await tester.pumpWidget(AlulaApp(
        autoFolder: repo.path,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
      ));
      await _waitForWidget(tester, find.text('alpha.txt'),
          reason: 'Explorer has mounted the keyboard fixture');
      await tester.tap(find.byMaterialTooltip('源代码管理'));
      await _waitForWidget(tester, find.byKey(const ValueKey('git-w-beta.txt')),
          reason: 'The repository snapshot has published both changed files');

      final listFocus = tester
          .widget<Focus>(find.byKey(const ValueKey('git-changes-list-focus')))
          .focusNode!;
      listFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      final alphaRow = find.byKey(const ValueKey('git-w-alpha.txt'));
      expect(tester.widget<ListTile>(alphaRow).selected, isFalse);
      expect(tester.widget<Semantics>(find.byKey(
          const ValueKey('git-focus-w-alpha.txt'))).properties.focused, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await _waitForWidget(tester, find.text('beta.txt（工作区）'),
          reason: 'Space opens the focused Git change diff');
      await tester.pump();
      expect(listFocus.hasFocus, isTrue,
          reason: 'first Space open must not autofocus the diff');
      final rowFocus = Focus.of(tester.element(find.descendant(
        of: find.byKey(const ValueKey('git-w-beta.txt')),
        matching: find.text('beta.txt'),
      )));
      rowFocus.requestFocus();
      await tester.pump();
      expect(rowFocus.hasPrimaryFocus, isTrue,
          reason: 'Exercise Enter from a row reached through focus traversal');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      final diffFocus = tester
          .widget<Focus>(find.byKey(const ValueKey('git-diff-panel-focus')))
          .focusNode!;
      final focusWait = Stopwatch()..start();
      while (!diffFocus.hasFocus &&
          focusWait.elapsed < const Duration(seconds: 10)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
      expect(diffFocus.hasFocus, isTrue,
          reason: 'Enter transfers focus after the asynchronous Git diff opens');
      listFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await _waitForWidget(tester, find.text('alpha.txt（工作区）'),
          reason: 'Space opens the focused resource and retains list focus');
      await tester.pump();
      expect(listFocus.hasFocus, isTrue);
      final alphaBeforeSelection =
          File('${repo.path}/alpha.txt').readAsBytesSync();
      final betaBeforeSelection =
          File('${repo.path}/beta.txt').readAsBytesSync();
      final treeBeforeSelection = await Process.run('git', ['ls-files', '--stage', '-z'],
          workingDirectory: repo.path);
      expect(treeBeforeSelection.exitCode, 0,
          reason: '${treeBeforeSelection.stderr}');
      final toggleModifier = Theme.of(tester.element(alphaRow)).platform ==
              TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(toggleModifier);
      await tester.tap(find.byKey(const ValueKey('git-w-beta.txt')));
      await tester.sendKeyUpEvent(toggleModifier);
      await tester.pump();
      expect(tester.widget<ListTile>(alphaRow).selected, isTrue);
      expect(
          tester
              .widget<ListTile>(find.byKey(const ValueKey('git-w-beta.txt')))
              .selected,
          isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(alphaRow);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(tester.widget<ListTile>(alphaRow).selected, isTrue);
      expect(
          tester
              .widget<ListTile>(find.byKey(const ValueKey('git-w-beta.txt')))
              .selected,
          isTrue);
      final treeAfterSelection = await Process.run('git', ['ls-files', '--stage', '-z'],
          workingDirectory: repo.path);
      expect(treeAfterSelection.exitCode, 0,
          reason: '${treeAfterSelection.stderr}');
      expect(treeAfterSelection.stdout, treeBeforeSelection.stdout,
          reason: 'SCM modifier selection preserves the exact Git index tree');
      expect(File('${repo.path}/alpha.txt').readAsBytesSync(),
          alphaBeforeSelection);
      expect(File('${repo.path}/beta.txt').readAsBytesSync(),
          betaBeforeSelection);
      expect(find.text('alpha.txt（工作区）'), findsOneWidget,
          reason: 'Modifier selection must not open another resource');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(tester.widget<ListTile>(alphaRow).selected, isTrue);
      expect(
          tester
              .widget<ListTile>(find.byKey(const ValueKey('git-w-beta.txt')))
              .selected,
          isFalse);
      final before = await Process.run('git', ['diff', '--cached', '--name-only'],
          workingDirectory: repo.path);
      expect(before.exitCode, 0);
      expect((before.stdout as String).trim(), isEmpty,
          reason: 'Space never modifies the Git index');
      final menuPointer = await tester.startGesture(
        tester.getCenter(alphaRow),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await menuPointer.up();
      await tester.pump();
      expect(find.byKey(const ValueKey('scm-context-open')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 300));
      final treeAfterMenu = await Process.run('git', ['ls-files', '--stage', '-z'],
          workingDirectory: repo.path);
      expect(treeAfterMenu.exitCode, 0);
      expect(treeAfterMenu.stdout, treeBeforeSelection.stdout,
          reason: 'Context menu cancellation never mutates the Git index');
      expect(File('${repo.path}/alpha.txt').readAsBytesSync(),
          alphaBeforeSelection);
      expect(File('${repo.path}/beta.txt').readAsBytesSync(),
          betaBeforeSelection);
      expect(listFocus.hasFocus, isTrue);
      final stageMenuPointer = await tester.startGesture(
        tester.getCenter(alphaRow),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await stageMenuPointer.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('scm-context-stage')));
      await _waitForWidget(tester, find.text('暂存的更改（1）'),
          reason: 'Explicit stage action still stages the file');
      expect(find.byKey(const ValueKey('git-s-alpha.txt')), findsOneWidget);
    });
  });

  testWidgets('feat-search 搜索视图：Ctrl+Shift+F/流式结果/点击跳行', (tester) async {
    mockNativeDragDrop();
    await tester.runAsync(() async {
      final repo = await createTempRepo(
          prefix: 'alula_search_widget',
          extraFiles: {'src/needle.py': 'find the needle here\n'});
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() async {
          for (var attempt = 0; attempt < 50; attempt++) {
            if (!repo.existsSync()) return;
            try {
              await repo.delete(recursive: true);
              return;
            } on FileSystemException {
              if (attempt == 49) rethrow;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
          }
        });
      });
      await tester.pumpWidget(AlulaApp(
        autoFolder: repo.path,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await tester.pump();

      // 键位 Ctrl+Shift+F 切到搜索视图
      await pressChord(tester, LogicalKeyboardKey.keyF, control: true, shift: true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const ValueKey('search-input')), findsOneWidget);

      // 输入并提交（onSubmitted）
      await tester.enterText(
          find.byKey(const ValueKey('search-input')), 'needle');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await _waitForWidget(
        tester,
        find.textContaining('find the needle here'),
        reason: '命中行文本应出现在结果列表',
      );
      expect(find.text('needle.py'), findsOneWidget,
          reason: '文件名展示');

      final status = tester.widget<Text>(
        find.byKey(const ValueKey('search-status')),
      );
      final exactRanges = status.data!.contains('ripgrep');

      // 点击命中 → 打开文件
      final hit = find.ancestor(
        of: find.text('src/needle.py · 行 1'),
        matching: find.byType(ListTile),
      );
      await tester.ensureVisible(hit);
      await tester.pump();
      await tester.tap(hit);
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await tester.pump();

      final editor =
          tester.widget<TextField>(find.byType(TextField).last);
      expect(editor.controller!.text, contains('find the needle here'),
          reason: '命中文件应在编辑器打开（.last 排除侧栏搜索框）');
      final controller = editor.controller!;
      if (exactRanges) {
        expect(controller.selection.textInside(controller.text), 'needle');
      } else {
        expect(controller.selection, const TextSelection.collapsed(offset: 0));
      }
    });
  });

  testWidgets('feat-filewatch 外部修改：干净文档自动重载', (tester) async {
    await tester.runAsync(() async {
      final repo = await createTempRepo(
          prefix: 'alula_fw_widget', extraFiles: {'watch.txt': 'v1$kNL'});
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() async {
          for (var attempt = 0; attempt < 50; attempt++) {
            if (!repo.existsSync()) return;
            try {
              await repo.delete(recursive: true);
              return;
            } on FileSystemException {
              if (attempt == 49) rethrow;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
          }
        });
      });
      await tester.pumpWidget(AlulaApp(
        autoFolder: repo.path,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await tester.pump();

      // 打开 watch.txt
      await tester.tap(find.text('watch.txt'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();
      expect(
          tester
              .widget<TextField>(find.byType(TextField).last)
              .controller!
              .text,
          'v1$kNL');

      // 外部修改磁盘文件
      File('${repo.path}/watch.txt').writeAsStringSync('v2 external$kNL');
      // 防抖 600ms + 事件延迟 + 重载
      await Future<void>.delayed(const Duration(milliseconds: 1800));
      await tester.pump();

      expect(
          tester
              .widget<TextField>(find.byType(TextField).last)
              .controller!
              .text,
          'v2 external$kNL',
          reason: '干净文档应在磁盘外部修改后自动重载');
    });
  });

  testWidgets('P02.5 干净文档外部重载保留光标、选区和滚动位置', (tester) async {
    final workspace = createP025Workspace(
      tmp,
      content: List.generate(120, (i) => 'line $i seed').join('\n'),
    );
    final file = File('${workspace.path}/note.txt');
    await tester.runAsync(() async {
      await openP025Note(tester, workspace, store, session, keybindings);
      final editor = find.byType(TextField).first;
      final field = tester.widget<TextField>(editor);
      final controller = field.controller!;
      final scroll = field.scrollController!;
      controller.selection =
          const TextSelection(baseOffset: 12, extentOffset: 20);
      await tester.pump();
      scroll.jumpTo(scroll.position.maxScrollExtent);
      await tester.pump();
      final priorScroll = scroll.offset;
      expect(priorScroll, greaterThan(0));

      final replacement =
          List.generate(120, (i) => 'external $i changed').join('\n');
      file.writeAsStringSync(replacement);
      await Future<void>.delayed(const Duration(milliseconds: 1900));
      await tester.pump();

      expect(controller.text, replacement);
      expect(controller.selection.baseOffset, 12);
      expect(controller.selection.extentOffset, 20);
      expect(scroll.offset, closeTo(priorScroll, 1));
      expect(find.byKey(const ValueKey('disk-state-2')), findsNothing);
    });
  });

  testWidgets('P02.5 脏文档外部冲突先保留两侧，确认后才覆盖磁盘', (tester) async {
    final workspace = createP025Workspace(tmp);
    final file = File('${workspace.path}/note.txt');
    await tester.runAsync(() async {
      await openP025Note(tester, workspace, store, session, keybindings);
      final editor = find.byType(TextField).first;
      const localText = 'local unsaved version\n';
      const externalText = 'external disk version\n';
      await tester.enterText(editor, localText);
      await tester.pump(const Duration(milliseconds: 100));
      file.writeAsStringSync(externalText);
      await Future<void>.delayed(const Duration(milliseconds: 1900));
      await tester.pump();

      expect(tester.widget<TextField>(editor).controller!.text, localText);
      expect(file.readAsStringSync(), externalText);
      expect(find.byKey(const ValueKey('disk-state-2')), findsOneWidget);
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      expect(find.byKey(const ValueKey('external-conflict-dialog')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('external-conflict-cancel')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.widget<TextField>(editor).controller!.text, localText);
      expect(file.readAsStringSync(), externalText, reason: '取消冲突处理不改写任一侧');

      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.tap(
          find.byKey(const ValueKey('external-conflict-confirm-overwrite')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(file.readAsStringSync(), localText);
      expect(find.byKey(const ValueKey('disk-state-2')), findsNothing);
    });
  });

  testWidgets('P02.5 恢复的未保存文本与当前磁盘不同时要求显式处理', (tester) async {
    final workspace = createP025Workspace(tmp);
    final file = File('${workspace.path}/note.txt');
    await tester.runAsync(() async {
      await openP025Note(tester, workspace, store, session, keybindings);
      const localText = 'recovered local version\n';
      const externalText = 'changed while the editor was closed\n';
      await tester.enterText(find.byType(TextField).first, localText);
      await Future<void>.delayed(const Duration(milliseconds: 650));
      await tester.pump();
      file.writeAsStringSync(externalText);
      await Future<void>.delayed(const Duration(milliseconds: 1900));
      await tester.pump();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(AlulaApp(
        autoFolder: workspace.path,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await tester.pump();

      final editor = find.byType(TextField).first;
      expect(tester.widget<TextField>(editor).controller!.text, localText);
      expect(file.readAsStringSync(), externalText);
      expect(find.byKey(const ValueKey('disk-state-2')), findsOneWidget);
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      expect(find.byKey(const ValueKey('external-conflict-dialog')),
          findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('external-conflict-cancel')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.widget<TextField>(editor).controller!.text, localText);
      expect(file.readAsStringSync(), externalText);
    });
  });

  testWidgets('P02.5 外部删除后继续编辑并可另存为', (tester) async {
    final workspace = createP025Workspace(tmp);
    final file = File('${workspace.path}/note.txt');
    await tester.runAsync(() async {
      await openP025Note(tester, workspace, store, session, keybindings);
      file.deleteSync();
      await Future<void>.delayed(const Duration(milliseconds: 1900));
      await tester.pump();
      expect(find.byKey(const ValueKey('disk-state-2')), findsOneWidget);

      final editor = find.byType(TextField).first;
      const localText = 'orphan buffer remains editable\n';
      await tester.enterText(editor, localText);
      await tester.pump(const Duration(milliseconds: 150));
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump();
      expect(file.existsSync(), isFalse, reason: '普通保存不会静默重建已删除的路径');
      expect(tester.widget<TextField>(editor).controller!.text, localText);

      await tester.tap(find.byKey(const ValueKey('external-save-as')));
      await tester.pump(const Duration(milliseconds: 100));
      final target = File('${workspace.path}/recovered.txt');
      await tester.enterText(
          find.byKey(const ValueKey('save-as-path')), target.path);
      await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(target.readAsStringSync(), localText);
      expect(file.existsSync(), isFalse);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tab-2')),
          matching: find.text('recovered.txt'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('disk-state-2')), findsNothing);
    });
  });

  testWidgets('P02.5 外部重命名后旧标签保留缓冲区', (tester) async {
    final workspace = createP025Workspace(tmp);
    final file = File('${workspace.path}/note.txt');
    await tester.runAsync(() async {
      await openP025Note(tester, workspace, store, session, keybindings);
      final moved = File('${workspace.path}/moved.txt');
      file.renameSync(moved.path);
      await Future<void>.delayed(const Duration(milliseconds: 1900));
      await tester.pump();
      expect(find.byKey(const ValueKey('disk-state-2')), findsOneWidget);
      expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          'seed\n');
      expect(file.existsSync(), isFalse);
      expect(moved.readAsStringSync(), 'seed\n');
    });
  });

  testWidgets('P02.5 只读保存失败保留磁盘字节并提供另存', (tester) async {
    final workspace = createP025Workspace(tmp);
    final file = File('${workspace.path}/note.txt');
    addTearDown(() async {
      if (file.existsSync()) await setFileReadOnlyForTest(file, false);
    });
    await tester.runAsync(() async {
      await openP025Note(tester, workspace, store, session, keybindings);
      await setFileReadOnlyForTest(file, true);
      final editor = find.byType(TextField).first;
      const localText = 'edited in memory\n';
      await tester.enterText(editor, localText);
      await tester.pump(const Duration(milliseconds: 100));
      await pressChord(tester, LogicalKeyboardKey.keyS, control: true);
      await tester.pump(const Duration(milliseconds: 250));

      expect(file.readAsStringSync(), 'seed\n');
      expect(tester.widget<TextField>(editor).controller!.text, localText);
      expect(find.byKey(const ValueKey('disk-state-2')), findsOneWidget);
      expect(find.textContaining('只读文件'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('external-save-as')));
      await tester.pump(const Duration(milliseconds: 100));
      final target = File('${workspace.path}/writable-copy.txt');
      await tester.enterText(
          find.byKey(const ValueKey('save-as-path')), target.path);
      await tester.tap(find.byKey(const ValueKey('save-as-confirm')));
      await tester.pump(const Duration(milliseconds: 350));
      expect(target.readAsStringSync(), localText);
      expect(file.readAsStringSync(), 'seed\n');
    });
  });

  testWidgets('feat-outline 大纲：符号列表与点击跳转', (tester) async {
    mockNativeDragDrop();
    await tester.runAsync(() async {
      final repo = await createTempRepo(
          prefix: 'alula_outline_widget',
          extraFiles: {
            'src/lib.rs': 'pub struct Point {$kNL'
                '    x: i32,$kNL'
                '}$kNL$kNL'
                'pub fn make_point() -> Point {$kNL'
                '    Point { x: 1 }$kNL'
                '}$kNL'
          });
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() async {
          for (var attempt = 0; attempt < 50; attempt++) {
            if (!repo.existsSync()) return;
            try {
              await repo.delete(recursive: true);
              return;
            } on FileSystemException {
              if (attempt == 49) rethrow;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
          }
        });
      });
      await tester.pumpWidget(AlulaApp(
        autoFolder: repo.path,
        layoutStore: store,
        sessionStore: session,
        keybindingsStore: keybindings,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await tester.pump();
      // 等文件监视器的「建仓事件余波」防抖完成（会触发一次树重建）
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      await tester.pump();

      // 打开 src/lib.rs
      await tester.tap(find.text('src'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();

      await tester.tap(find.text('lib.rs'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();

      // 切到大纲视图
      await tester.tap(find.byMaterialTooltip('大纲'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await tester.pump();

      expect(find.text('make_point'), findsOneWidget,
          reason: '大纲应列出函数符号');
      expect(
        find.descendant(
          of: find.byType(ListTile),
          matching: find.text('Point'),
        ),
        findsOneWidget,
        reason: '大纲应列出结构体符号',
      );

      // 点击 make_point → 编辑器光标跳到该符号起始处
      await tester.tap(find.text('make_point'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tester.pump();

      final editor = tester.widget<TextField>(find.byType(TextField).last);
      final expected =
          editor.controller!.text.indexOf('pub fn make_point');
      expect(editor.controller!.selection.baseOffset, expected,
          reason: '点击大纲符号应把光标跳到定义起始');
    });
  });

  testWidgets('autoFolder：文件树自动装载 fixture 工程根目录', (tester) async {
    // 依赖 app/native 的核心动态库与 fixture 目录存在（仓库内默认满足）
    await tester.pumpWidget(AlulaApp(
      autoFolder: fixtureRoot,
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    // 越过 100ms 延迟触发 + listDir FFI + setState
    await tester.pump(const Duration(milliseconds: 500));

    for (final key in ['explorer-folder-heading', 'command-center-control']) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.text('rust-mini'),
        ),
        findsOneWidget,
        reason: '$key 应显示打开的文件夹名',
      );
    }
    expect(
      tester.getRect(find.text('Cargo.toml')).bottom,
      lessThan(tester.getRect(find.byKey(const ValueKey('explorer-outline-header'))).top),
    );
    expect(find.text('Cargo.toml'), findsOneWidget,
        reason: '树根应列出 Cargo.toml');
    expect(find.text('src'), findsOneWidget, reason: '树根应列出 src 目录');
  });


  testWidgets('P02.6 损坏的会话 journal 显示恢复失败提示', (tester) async {
    File(session.resolvePath()).writeAsStringSync('{broken journal');
    await tester.pumpWidget(AlulaApp(
      layoutStore: store,
      sessionStore: session,
      keybindingsStore: keybindings,
    ));
    await tester.pump(const Duration(milliseconds: 500));

    expect(
        find.byKey(const ValueKey('journal-recovery-banner')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('journal-recovery-banner')),
        matching: find.textContaining('journal 和备份均无法校验'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('关闭提示'));
    await tester.pump();
    expect(find.byKey(const ValueKey('journal-recovery-banner')), findsNothing);
  });
}

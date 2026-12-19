import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:alula_app/editor/editor_rendering.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/title_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:alula_app/workbench/desktop_window.dart';

void main() {
  late Directory temp;
  late Directory workspace;
  late LayoutStore layoutStore;
  late SessionStore sessionStore;
  CommandService? commands;

  String baseOf() => temp.path.replaceAll(r'\', '/');

  Finder zenStrip(String region) =>
      find.byKey(ValueKey('editor-tab-strip-$region'));

  Future<void> mountPage(WidgetTester tester,
      {bool windowControls = false}) async {
    tester.view.physicalSize = const Size(2400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: layoutStore,
        sessionStore: sessionStore,
        keybindingsStore:
            KeybindingsStore(path: '${baseOf()}/keybindings.json'),
        windowControls: windowControls,
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));
    expect(commands, isNotNull);
  }

  Future<void> prepareWorkspace(
    WidgetTester tester, {
    bool zenMode = false,
    bool windowControls = false,
    Map<String, bool>? regions,
    Object? zenPreviousCollapsed,
  }) async {
    temp = Directory.systemTemp.createTempSync('alula-zen-mode');
    workspace = Directory('${temp.path}/workspace')..createSync();
    final base = temp.path.replaceAll(r'\', '/');
    layoutStore = LayoutStore(path: '$base/layout.json');
    if (regions != null) {
      final initial = WorkbenchLayout();
      for (final region in regions.entries) {
        initial.setRegionCollapsed(region.key, !region.value);
      }
      layoutStore.save(initial.root);
      initial.dispose();
    }
    sessionStore = SessionStore(path: '$base/session.json');
    File('${baseOf()}/session.json').writeAsStringSync(jsonEncode({
      'v': 1,
      'editorTabMode': 'multiple',
      'zenMode': zenMode,
      if (zenPreviousCollapsed != null)
        'zenPreviousCollapsed': zenPreviousCollapsed,
      if (regions != null) 'workspace': workspace.path,
      'groups': <Object?>[],
    }));
    File('${workspace.path}/main.rs')
        .writeAsStringSync('fn main() {\n    let value = 1;\n}\n');
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      for (var attempt = 0; attempt < 50; attempt++) {
        if (!temp.existsSync()) return;
        try {
          await temp.delete(recursive: true);
          return;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    });
    await mountPage(tester, windowControls: windowControls);
  }

  Future<void> execute(WidgetTester tester, String command) async {
    expect(
      await commands!.execute(command),
      CommandExecutionStatus.executed,
      reason: '$command is registered and callable',
    );
    await tester.pump(const Duration(milliseconds: 700));
  }

  Future<void> pressEscape(WidgetTester tester) async {
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  }

  Future<RustTextInputFieldState> openEditor(WidgetTester tester) async {
    await tester.tap(find.text('main.rs').first);
    await tester.pump(const Duration(milliseconds: 400));
    final state =
        tester.state<RustTextInputFieldState>(find.byType(RustTextInputField));
    state.requestFocus();
    await tester.pump();
    return state;
  }

  void Function(bool) installNativeFullscreen(
    WidgetTester tester,
    List<bool> requests, {
    bool fullscreen = false,
    bool Function()? isVisible,
  }) {
    var state = fullscreen;
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('window_manager');
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'isFullScreen':
          return state;
        case 'isVisible':
          return isVisible?.call() ?? true;
        case 'setFullScreen':
          state = (call.arguments as Map)['isFullScreen'] as bool;
          requests.add(state);
          return null;
        case 'isMaximized':
        case 'isMinimized':
        case 'isFocused':
        case 'isAlwaysOnTop':
          return false;
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    return (value) {
      state = value;
    };
  }

  testWidgets('P05.430 Zen keeps independent tab display preferences',
      (tester) async {
    await prepareWorkspace(tester);
    await openEditor(tester);
    final original = File('${workspace.path}/main.rs').readAsBytesSync();
    await execute(tester, 'workbench.action.files.newUntitledFile');
    const draft = 'unsaved 🐙\nsecond line';
    final edit = find.byType(RustTextInputField);
    final state = tester.state<RustTextInputFieldState>(edit);
    await tester.enterText(
      find.descendant(of: edit, matching: find.byType(TextField)).first,
      draft,
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    final editing = state.editingValue;

    Finder tabs() => find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> &&
              key.value.startsWith('editor-tab-label-editor-');
        });

    Future<void> palette(String title,
        {required bool offered, bool select = false}) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final picker = find.byKey(const ValueKey('quick-input'));
      await tester.enterText(
        find.descendant(of: picker, matching: find.byType(TextField)),
        title,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('qi-查看: $title')),
          offered ? findsOneWidget : findsNothing);
      await tester.sendKeyEvent(
        select ? LogicalKeyboardKey.enter : LogicalKeyboardKey.escape,
      );
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
    }

    const toggleZen = 'workbench.action.toggleZenMode';
    const normalSingle = 'workbench.action.showEditorTab';
    const zenSingle = 'workbench.action.zenShowEditorTab';
    const zenMultiple = 'workbench.action.zenShowMultipleEditorTabs';
    const zenNone = 'workbench.action.zenHideEditorTabs';
    expect(commands!.byId(zenNone)?.id, zenNone);
    expect(commands!.isVisible(zenMultiple), isFalse);
    expect(tabs().evaluate().length, greaterThan(1));
    await execute(tester, normalSingle);
    expect(tabs(), findsOneWidget);

    await execute(tester, toggleZen);
    expect(tabs().evaluate().length, greaterThan(1));
    expect(commands!.isVisible(normalSingle), isFalse);
    expect(commands!.isVisible(zenSingle), isTrue);
    await palette('仅显示活动编辑器标签', offered: false);
    await palette('在禅模式中显示多个编辑器标签', offered: false);
    await palette('在禅模式中隐藏编辑器标签', offered: true, select: true);
    expect(tabs(), findsNothing);
    expect(state.editingValue, editing);
    await palette('在禅模式中隐藏编辑器标签', offered: false);
    await palette('在禅模式中仅显示活动编辑器标签',
        offered: true, select: true);
    expect(tabs(), findsOneWidget);
    await execute(tester, zenNone);
    expect(tabs(), findsNothing);

    await execute(tester, toggleZen);
    expect(tabs(), findsOneWidget);
    expect(commands!.isVisible(zenNone), isFalse);
    expect(commands!.isVisible(normalSingle), isTrue);
    expect(state.editingValue, editing);
    expect(sessionStore.tryLoad()?['editorTabMode'], 'single');
    expect(sessionStore.tryLoad()?['zenEditorTabMode'], 'none');
    await execute(tester, toggleZen);
    expect(tabs(), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await mountPage(tester);
    expect(commands!.isVisible(zenNone), isTrue);
    expect(tabs(), findsNothing);
    await execute(tester, toggleZen);
    expect(tabs(), findsOneWidget);
    expect(tester.state<RustTextInputFieldState>(edit).editingValue.text,
        draft);
    expect(File('${workspace.path}/main.rs').readAsBytesSync(), original);
  });

  testWidgets('P05.400 自定义布局模式同步原生全屏、Zen 与居中', (tester) async {
    final semantics = tester.ensureSemantics();
    final requests = <bool>[];
    final nativeChanged = installNativeFullscreen(tester, requests);
    await prepareWorkspace(tester, windowControls: true);
    await openEditor(tester);
    final originalEditor = tester.getRect(zenStrip('editor'));

    const full = 'workbench.action.toggleFullScreen';
    const zen = 'workbench.action.toggleZenMode';
    const center = 'workbench.action.toggleCenteredLayout';
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    Finder option(String id) =>
        find.byKey(ValueKey('layout-customization-$id'));

    void expectModes({
      bool fullscreen = false,
      bool zenMode = false,
      bool centered = false,
    }) {
      expect(picker, findsOneWidget);
      for (final (id, active) in [
        (full, fullscreen),
        (zen, zenMode),
        (center, centered),
      ]) {
        final state = find.byKey(ValueKey('layout-customization-state-$id'));
        expect(
          tester
              .getSemantics(state)
              .getSemanticsData()
              .flagsCollection
              .isToggled,
          active ? Tristate.isTrue : Tristate.isFalse,
        );
      }
      expect(
        find.byType(AlulaStatusBar),
        zenMode ? findsNothing : findsOneWidget,
      );
    }

    Future<void> choose(String id) async {
      await tester.tap(option(id));
      await tester.pumpAndSettle();
    }

    await execute(tester, 'workbench.action.customizeLayout');
    expect(option(full), findsOneWidget);
    expect(KeybindingSet.defaultsFor(TargetPlatform.windows)[full], 'f11');
    expect(KeybindingSet.defaultsFor(TargetPlatform.linux)[full], 'f11');
    expect(KeybindingSet.defaultsFor(TargetPlatform.macOS)[full], 'ctrl+cmd+f');
    expectModes();
    await choose(center);
    expectModes(centered: true);
    expect(
      tester.getRect(zenStrip('editor')).width,
      lessThan(originalEditor.width),
    );
    await choose(center);
    expectModes();
    expect(tester.getRect(zenStrip('editor')), originalEditor);

    await choose(full);
    expectModes(fullscreen: true);
    expect(requests, [true]);
    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expectModes();
    expect(requests, [true, false]);

    await choose(full);
    await choose(zen);
    expectModes(fullscreen: true, zenMode: true, centered: true);
    expect(requests, [true, false, true]);
    await choose(zen);
    expectModes(fullscreen: true);
    expect(requests, [true, false, true]);
    await choose(full);
    expectModes();

    await choose(zen);
    expectModes(fullscreen: true, zenMode: true, centered: true);
    nativeChanged(false);
    final listener = tester.state(find.byType(WorkbenchPage)) as WindowListener;
    listener.onWindowLeaveFullScreen();
    await tester.pumpAndSettle();
    expectModes();
    expect(requests, [true, false, true, false, true]);
    await pressEscape(tester);
    expect(picker, findsNothing);
    expect(tester.getRect(zenStrip('editor')), originalEditor);
    semantics.dispose();
  });

  testWidgets('P05.404 全屏经典菜单可用 Alt 或访问键临时显示', (tester) async {
    final requests = <bool>[];
    installNativeFullscreen(tester, requests);
    await prepareWorkspace(tester, windowControls: true);
    await openEditor(tester);
    final file = find.text('文件(F)', findRichText: true);
    final newFile = find.textContaining('新建文本文件', findRichText: true);
    expect(file, findsOneWidget);
    final editorFocus = FocusManager.instance.primaryFocus;

    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(requests, [true]);
    expect(file, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(file, findsOneWidget);
    await pressEscape(tester);
    expect(file, findsNothing);
    expect(FocusManager.instance.primaryFocus, same(editorFocus));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pumpAndSettle();
    expect(file, findsOneWidget);
    expect(newFile, findsOneWidget);
    await pressEscape(tester);
    expect(file, findsNothing);
    expect(FocusManager.instance.primaryFocus, same(editorFocus));

    await tester.sendKeyEvent(LogicalKeyboardKey.f11);
    await tester.pumpAndSettle();
    expect(requests, [true, false]);
    expect(file, findsOneWidget);
    await execute(tester, 'workbench.action.toggleZenMode');
    expect(file, findsNothing);
    await execute(tester, 'workbench.action.toggleZenMode');
    expect(file, findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('P05.406 恢复默认移回纵向面板并保留顶部面板和禅模式', (tester) async {
    final requests = <bool>[];
    installNativeFullscreen(tester, requests);
    await prepareWorkspace(tester, windowControls: true);
    await openEditor(tester);
    final picker = find.byKey(const ValueKey('layout-customization-picker'));
    final restore = find.byKey(
      const ValueKey('layout-customization-restore-defaults'),
    );
    final sidebar = find.byKey(const ValueKey('wb-region-sidebar'));
    final editor = find.byKey(const ValueKey('wb-region-editor'));
    final panel = find.byKey(const ValueKey('wb-region-panel'));
    final status = find.byType(AlulaStatusBar);

    await execute(tester, 'workbench.action.positionPanelRight');
    await execute(tester, toggleStatusBarVisibilityCommandId);
    await execute(tester, toggleMenuBarCommandId);
    await execute(tester, 'workbench.action.toggleZenMode');
    expect(requests, [true]);
    expect(panel, findsNothing);
    expect(status, findsNothing);
    expect(sidebar, findsNothing);

    await execute(tester, customizeLayoutCommandId);
    expect(picker, findsOneWidget);
    expect(restore, findsOneWidget);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(requests, [true]);
    expect(status, findsOneWidget);
    expect(sidebar, findsNothing);
    expect(panel, findsOneWidget);
    expect(tester.getRect(panel).top, greaterThan(tester.getRect(editor).top));

    await pressEscape(tester);
    expect(picker, findsNothing);
    await execute(tester, 'workbench.action.toggleZenMode');
    expect(requests, [true, false]);
    expect(sidebar, findsOneWidget);
    expect(panel, findsOneWidget);
    expect(status, findsOneWidget);

    await execute(tester, 'workbench.action.positionPanelTop');
    await execute(tester, togglePanelCommandId);
    expect(panel, findsNothing);
    await execute(tester, customizeLayoutCommandId);
    await tester.tap(restore);
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(panel, findsNothing);
    await pressEscape(tester);
    await execute(tester, togglePanelCommandId);
    expect(panel, findsOneWidget);
    expect(tester.getRect(panel).top, lessThan(tester.getRect(editor).top));
    expect(requests, [true, false]);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  for (final alreadyFullscreen in [false, true]) {
    testWidgets(
      'zen only restores fullscreen when it entered it ($alreadyFullscreen)',
      (tester) async {
        final requests = <bool>[];
        installNativeFullscreen(tester, requests,
            fullscreen: alreadyFullscreen);
        await prepareWorkspace(tester, windowControls: true);
        await execute(tester, 'workbench.action.toggleZenMode');
        expect(find.byType(AlulaStatusBar), findsNothing);
        expect(requests, alreadyFullscreen ? isEmpty : [true]);

        await execute(tester, 'workbench.action.toggleZenMode');
        expect(find.byType(AlulaStatusBar), findsOneWidget);
        expect(requests, alreadyFullscreen ? isEmpty : [true, false]);
      },
    );
  }

  testWidgets('externally leaving Zen-owned fullscreen restores the shell',
      (tester) async {
    final requests = <bool>[];
    final nativeChanged = installNativeFullscreen(tester, requests);
    await prepareWorkspace(tester, windowControls: true);
    await execute(tester, 'workbench.action.toggleZenMode');
    expect(find.byType(AlulaStatusBar), findsNothing);

    nativeChanged(false);
    final listener = tester.state(find.byType(WorkbenchPage)) as WindowListener;
    listener.onWindowLeaveFullScreen();
    await tester.pumpAndSettle();
    expect(find.byType(AlulaStatusBar), findsOneWidget);
    expect(requests, [true]);
  });

  testWidgets('viewport changes recover an unreported fullscreen exit',
      (tester) async {
    final requests = <bool>[];
    final nativeChanged = installNativeFullscreen(tester, requests);
    await prepareWorkspace(tester, windowControls: true);
    await execute(tester, 'workbench.action.toggleZenMode');

    tester.view.physicalSize = const Size(2300, 1000);
    await tester.pumpAndSettle();
    expect(find.byType(AlulaStatusBar), findsNothing);

    nativeChanged(false);
    tester.view.physicalSize = const Size(1150, 750);
    tester.view.physicalSize = const Size(1149, 749);
    await tester.pumpAndSettle();
    expect(find.byType(AlulaStatusBar), findsOneWidget);
    expect(requests, [true]);
  });

  testWidgets(
    'toggling zen mode hides the status bar and centers the editor',
    (tester) async {
      await prepareWorkspace(tester);
      expect(find.byType(AlulaStatusBar), findsOneWidget);
      expect(zenStrip('editor'), findsOneWidget);

      await execute(tester, 'workbench.action.toggleZenMode');
      await tester.pumpAndSettle();
      expect(find.byType(AlulaStatusBar), findsNothing,
          reason: 'zen mode hides the status bar');
      expect(zenStrip('editor'), findsOneWidget,
          reason: 'the editor remains visible');

      final editorRect = tester.getRect(zenStrip('editor'));
      expect(editorRect.left, greaterThan(0),
          reason: 'the centered editor leaves side margins');
      expect(editorRect.width, lessThan(2400),
          reason: 'the centered editor is width-limited');

      await pressEscape(tester);
      expect(find.byType(AlulaStatusBar), findsNothing);
      await pressEscape(tester);
      expect(find.byType(AlulaStatusBar), findsOneWidget,
          reason:
              'the second Escape exits zen mode and restores the status bar');
      expect(zenStrip('editor'), findsOneWidget);
    },
  );

  testWidgets(
    'zen mode persists across a session restore',
    (tester) async {
      final requests = <bool>[];
      installNativeFullscreen(tester, requests);
      await prepareWorkspace(tester, zenMode: true, windowControls: true);
      await tester.pumpAndSettle();
      expect(requests, [true]);
      expect(find.byType(AlulaStatusBar), findsNothing,
          reason: 'a zen-mode session restores without the status bar');
      final editorRect = tester.getRect(zenStrip('editor'));
      expect(editorRect.width, lessThan(2400),
          reason: 'the centered editor restores');

      await pressEscape(tester);
      expect(requests, [true]);
      await pressEscape(tester);
      expect(find.byType(AlulaStatusBar), findsOneWidget);
      expect(requests, [true, false]);
    },
  );

  testWidgets('restored zen waits until the native window is shown',
      (tester) async {
    final requests = <bool>[];
    var visible = false;
    installNativeFullscreen(tester, requests, isVisible: () => visible);
    await prepareWorkspace(tester, zenMode: true, windowControls: true);
    await tester.pumpAndSettle();
    expect(find.byType(AlulaStatusBar), findsNothing);
    expect(requests, isEmpty);

    visible = true;
    final listener = tester.state(find.byType(WorkbenchPage)) as WindowListener;
    listener.onWindowEvent('show');
    await tester.pumpAndSettle();
    expect(requests, [true]);
    expect(find.byType(AlulaStatusBar), findsNothing);
  });

  testWidgets('zen chord timeout and invalid second key preserve editor state',
      (tester) async {
    await prepareWorkspace(tester);
    final editor = await openEditor(tester);
    const caret = TextSelection.collapsed(offset: 3);
    editor.setSelection(caret);
    await execute(tester, 'workbench.action.toggleZenMode');

    await pressEscape(tester);
    expect(find.byType(AlulaStatusBar), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(editor.editingValue.selection, caret);
    expect(find.byType(AlulaStatusBar), findsNothing);

    await pressEscape(tester);
    await tester.pump(const Duration(milliseconds: 5200));
    await pressEscape(tester);
    expect(find.byType(AlulaStatusBar), findsNothing);
    await pressEscape(tester);
    expect(find.byType(AlulaStatusBar), findsOneWidget);
    expect(editor.widget.focusNode!.hasFocus, isTrue);
    expect(editor.editingValue.selection, caret);
  });

  testWidgets('a repeated Escape can finish the held zen chord',
      (tester) async {
    await prepareWorkspace(tester);
    final editor = await openEditor(tester);
    await execute(tester, 'workbench.action.toggleZenMode');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    final stayedInZen = find.byType(AlulaStatusBar).evaluate().isEmpty;
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(stayedInZen, isTrue);
    expect(find.byType(AlulaStatusBar), findsOneWidget);
    expect(editor.widget.focusNode!.hasFocus, isTrue);
  });

  for (final overlay in ['quick open', 'find']) {
    testWidgets('Escape closes $overlay before starting the zen chord',
        (tester) async {
      await prepareWorkspace(tester);
      final editor = await openEditor(tester);
      await execute(tester, 'workbench.action.toggleZenMode');
      final overlayInput = overlay == 'find'
          ? find.byKey(const ValueKey('find-query-input'))
          : find.byWidgetPredicate((widget) =>
              widget is TextField &&
              widget.focusNode?.debugLabel == 'quick-input-field');
      await execute(tester,
          overlay == 'find' ? 'editor.find' : 'workbench.action.quickOpen');
      expect(overlayInput, findsOneWidget);
      await tester.tap(overlayInput);
      await tester.pump();
      final input = find.descendant(
          of: overlayInput, matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      await pressEscape(tester);
      expect(overlayInput, findsNothing);
      expect(find.byType(AlulaStatusBar), findsNothing);
      expect(editor.widget.focusNode!.hasFocus, isTrue);

      await pressEscape(tester);
      expect(find.byType(AlulaStatusBar), findsNothing);
      await pressEscape(tester);
      expect(find.byType(AlulaStatusBar), findsOneWidget);
      expect(editor.widget.focusNode!.hasFocus, isTrue);
    });
  }

  testWidgets(
      'leaving zen or losing main window focus clears its pending chord',
      (tester) async {
    await prepareWorkspace(tester);
    await execute(tester, 'workbench.action.toggleZenMode');
    await pressEscape(tester);
    expect(find.byType(AlulaStatusBar), findsNothing);
    await execute(tester, 'workbench.action.toggleZenMode');
    await execute(tester, 'workbench.action.toggleZenMode');
    await pressEscape(tester);
    expect(find.byType(AlulaStatusBar), findsNothing);

    final listener = tester.state(find.byType(WorkbenchPage)) as WindowListener;
    listener.onWindowBlur();
    listener.onWindowFocus();
    await pressEscape(tester);
    expect(find.byType(AlulaStatusBar), findsNothing);
    await pressEscape(tester);
    expect(find.byType(AlulaStatusBar), findsOneWidget);
  });

  const layoutCases = {
    'panel visible': {
      'activity': false,
      'sidebar': true,
      'secondarySidebar': false,
      'panel': true,
    },
    'secondary sidebar visible': {
      'activity': true,
      'sidebar': false,
      'secondarySidebar': true,
      'panel': false,
    },
  };

  Finder region(String name) => find.byKey(ValueKey('wb-region-$name'));

  void expectRegions(Map<String, bool> visibility) {
    for (final state in visibility.entries) {
      expect(region(state.key), state.value ? findsOneWidget : findsNothing,
          reason: state.key);
    }
  }

  Map<String, Rect> visibleRegionBounds(
    WidgetTester tester,
    Map<String, bool> visibility,
  ) =>
      {
        for (final state in visibility.entries)
          if (state.value) state.key: tester.getRect(region(state.key)),
      };

  for (final layout in layoutCases.entries) {
    testWidgets('Zen restores independent shell regions with ${layout.key}',
        (tester) async {
      await prepareWorkspace(tester, regions: layout.value);
      expectRegions(layout.value);
      final before = visibleRegionBounds(tester, layout.value);

      await execute(tester, 'workbench.action.toggleZenMode');
      expectRegions({for (final key in layout.value.keys) key: false});
      await execute(tester, 'workbench.action.toggleZenMode');
      expectRegions(layout.value);
      expect(visibleRegionBounds(tester, layout.value), before);
    });

    testWidgets(
        'Zen recovers the original shell after restart with ${layout.key}',
        (tester) async {
      await prepareWorkspace(tester, regions: layout.value);
      final before = visibleRegionBounds(tester, layout.value);
      await execute(tester, 'workbench.action.toggleZenMode');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      final journal = sessionStore.tryLoad()!;
      expect(journal['zenMode'], isTrue);

      await mountPage(tester);
      expectRegions({for (final key in layout.value.keys) key: false});
      await execute(tester, 'workbench.action.toggleZenMode');
      expectRegions(layout.value);
      expect(visibleRegionBounds(tester, layout.value), before);
      expect(journal['zenPreviousCollapsed'],
          {for (final entry in layout.value.entries) entry.key: !entry.value});
      expect(
          sessionStore.tryLoad()!.containsKey('zenPreviousCollapsed'), false);
    });
  }

  testWidgets(
      'restoring Zen uses defaults for missing and invalid region values',
      (tester) async {
    const hidden = {
      'activity': false,
      'sidebar': false,
      'secondarySidebar': false,
      'panel': false,
    };
    await prepareWorkspace(
      tester,
      zenMode: true,
      regions: hidden,
      zenPreviousCollapsed: {
        'activity': true,
        'sidebar': 'bad',
        'ignored': false,
      },
    );
    expectRegions(hidden);
    await execute(tester, 'workbench.action.toggleZenMode');
    expectRegions({
      'activity': false,
      'sidebar': true,
      'secondarySidebar': false,
      'panel': false,
    });
  });

  testWidgets(
    'Zen hides line numbers in visible and newly opened editors',
    (tester) async {
      await prepareWorkspace(tester);
      final source = File('${workspace.path}/main.rs');
      final original = source.readAsBytesSync();
      final editor = await openEditor(tester);
      final document = editor.widget.inputWindow.document;
      final version = document.version;
      final content = document.resync().content;

      List<bool> numberModes() => tester
          .widgetList<RustTextInputField>(find.byType(RustTextInputField))
          .map((field) => field.showLineNumbers)
          .toList();

      List<EditorGutterPainter> gutters() => tester
          .widgetList<CustomPaint>(find.byWidgetPredicate((widget) =>
              widget is CustomPaint && widget.painter is EditorGutterPainter))
          .map((paint) => paint.painter! as EditorGutterPainter)
          .toList();

      await execute(tester, 'workbench.action.splitEditorRight');
      expect(numberModes(), [true, true]);
      expect(gutters().where((gutter) => gutter.showLineNumbers), hasLength(2));

      await execute(tester, 'workbench.action.toggleZenMode');
      expect(numberModes(), [false, false]);
      expect(gutters().where((gutter) => gutter.showLineNumbers), isEmpty);
      expect(gutters().any((gutter) => gutter.foldableLineIndices.contains(0)),
          isTrue,
          reason: 'a Rust fold control keeps its gutter in Zen');

      await execute(tester, 'workbench.action.files.newUntitledFile');
      expect(numberModes(), [false, false]);
      expect(gutters().where((gutter) => gutter.showLineNumbers), isEmpty);

      await execute(tester, 'workbench.action.toggleZenMode');
      expect(numberModes(), [true, true]);
      expect(gutters().where((gutter) => gutter.showLineNumbers), hasLength(2));
      expect(document.resync().content, content);
      expect(document.version, version);
      expect(document.isDirty, isFalse);
      expect(source.readAsBytesSync(), original);
    },
  );

  testWidgets('Command Palette placement stays at the window top in Zen',
      (tester) async {
    await prepareWorkspace(tester);
    final card = find.byKey(const ValueKey('quick-input'));

    Rect paintedCard() {
      final style = tester.widget<Container>(card).decoration;
      return tester.getRect(find.descendant(
        of: card,
        matching: find.byWidgetPredicate((widget) =>
            widget is DecoratedBox && identical(widget.decoration, style)),
      ));
    }

    Future<void> expectCommandPalette() async {
      await execute(tester, showCommandsCommandId);
      final bounds = paintedCard();
      expect(bounds.top, 6);
      expect(bounds.center.dx, 1200);
      final input =
          find.descendant(of: card, matching: find.byType(EditableText));
      expect(tester.widget<EditableText>(input).focusNode.hasFocus, isTrue);
      await pressEscape(tester);
      expect(card, findsNothing);
    }

    await expectCommandPalette();
    await execute(tester, 'workbench.action.toggleZenMode');
    await expectCommandPalette();
    await execute(tester, 'workbench.action.toggleZenMode');
    await expectCommandPalette();

    await execute(tester, quickOpenCommandId);
    expect(paintedCard().top, 6);
    await pressEscape(tester);
  });

  testWidgets('Zen keeps the default title bar and Command Center reachable',
      (tester) async {
    await prepareWorkspace(tester);
    await openEditor(tester);
    final title = find.byType(AlulaTitleBar);
    final commandCenter = find.byKey(const ValueKey('command-center-control'));
    final status = find.byType(AlulaStatusBar);
    final initialTitle = tester.getRect(title);
    final initialCenter = tester.getRect(commandCenter);
    expect(initialTitle.top, 0);
    expect(initialTitle.height, 35);
    expect(status, findsOneWidget);

    await execute(tester, 'workbench.action.toggleZenMode');
    expect(status, findsNothing);
    expect(tester.getRect(title), initialTitle);
    expect(tester.getRect(commandCenter), initialCenter);
    tester
        .state<RustTextInputFieldState>(find.byType(RustTextInputField))
        .requestFocus();
    await tester.pump();
    final editorFocus = FocusManager.instance.primaryFocus;
    expect(
      editorFocus?.context
          ?.findAncestorWidgetOfExactType<RustTextInputField>(),
      isNotNull,
    );
    await tester.tap(commandCenter, kind: PointerDeviceKind.mouse);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final card = find.byKey(const ValueKey('quick-input'));
    expect(card, findsOneWidget);
    final field =
        find.descendant(of: card, matching: find.byType(EditableText));
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(card, findsNothing);
    expect(FocusManager.instance.primaryFocus, same(editorFocus));
    expect(status, findsNothing);

    final buttonFocus = tester.widget<InkWell>(commandCenter).focusNode!;
    buttonFocus.requestFocus();
    await tester.pump();
    expect(buttonFocus.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(card, findsOneWidget);
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(card, findsNothing);
    expect(FocusManager.instance.primaryFocus, same(editorFocus));

    await execute(tester, 'workbench.action.toggleZenMode');
    expect(status, findsOneWidget);
    expect(tester.getRect(title), initialTitle);
    expect(tester.getRect(commandCenter), initialCenter);
  });

  testWidgets('the default split toolbar follows the active editor group',
      (tester) async {
    await prepareWorkspace(tester);
    await openEditor(tester);
    final firstGroup = zenStrip('editor');
    final secondGroup = zenStrip('editor-2');
    final split = find.byMaterialTooltip('拆分编辑器');
    expect(find.descendant(of: firstGroup, matching: split), findsOneWidget);
    await tester.tap(split);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(secondGroup).dx,
        greaterThan(tester.getTopLeft(firstGroup).dx));
    expect(tester.getTopLeft(secondGroup).dy, tester.getTopLeft(firstGroup).dy);
    expect(find.descendant(of: firstGroup, matching: split), findsNothing);
    expect(find.descendant(of: secondGroup, matching: split), findsOneWidget);

    final leftBounds = tester.getRect(firstGroup);
    await tester.tapAt(Offset(leftBounds.center.dx, leftBounds.bottom + 56));
    await tester.pumpAndSettle();
    expect(find.descendant(of: firstGroup, matching: split), findsOneWidget);
    expect(find.descendant(of: secondGroup, matching: split), findsNothing);
  });

  testWidgets('Zen centers proportionally and follows the editor columns',
      (tester) async {
    await prepareWorkspace(tester);
    await openEditor(tester);
    await execute(tester, 'workbench.action.toggleZenMode');

    final first = zenStrip('editor');
    final second = zenStrip('editor-2');
    const outerGutter = 4.0;
    void expectCentered(Finder tabStrip, double viewportWidth) {
      final gridWidth = viewportWidth - 2 * outerGutter;
      final expectedMargin = (gridWidth * 0.1909).floorToDouble();
      final bounds = tester.getRect(tabStrip);
      expect(bounds.left, closeTo(outerGutter + expectedMargin, 0.01));
      expect(bounds.right,
          closeTo(viewportWidth - outerGutter - expectedMargin, 0.01));
    }

    void expectColumns(double viewportWidth) {
      final left = tester.getRect(first);
      final right = tester.getRect(second);
      expect(left.left, closeTo(outerGutter, 0.01));
      expect(right.right, closeTo(viewportWidth - outerGutter, 0.01));
      expect(right.left, greaterThan(left.left));
      expect(right.top, closeTo(left.top, 0.01));
    }

    expectCentered(first, 2400);
    tester.view.physicalSize = const Size(960, 800);
    await tester.pumpAndSettle();
    expectCentered(first, 960);

    await execute(tester, 'workbench.action.splitEditorRight');
    expectColumns(960);
    await execute(tester, 'workbench.action.toggleMaximizeEditorGroup');
    expect(first, findsNothing);
    expectCentered(second, 960);
    await execute(tester, 'workbench.action.toggleMaximizeEditorGroup');
    expectColumns(960);
    await execute(tester, 'workbench.action.closeAllEditors');
    expect(second, findsNothing);
    expectCentered(first, 960);

    await execute(tester, 'workbench.action.splitEditorDown');
    expectCentered(first, 960);
    expectCentered(second, 960);
    expect(
        tester.getTopLeft(second).dy, greaterThan(tester.getTopLeft(first).dy));
    await execute(tester, 'workbench.action.toggleZenMode');
    expect(find.byType(AlulaStatusBar), findsOneWidget);
    expect(second, findsOneWidget);
  });

  testWidgets(
    'standalone centered layout follows editor groups and preserves the shell',
    (tester) async {
      await prepareWorkspace(tester);
      final editor = await openEditor(tester);
      final first = zenStrip('editor');
      final second = zenStrip('editor-2');
      final sideBar = find.byKey(const ValueKey('wb-region-sidebar'));
      const center = 'workbench.action.toggleCenteredLayout';
      final editorBounds = tester.getRect(first);
      final sidebarBounds = tester.getRect(sideBar);
      final margin = (editorBounds.width * 0.1909).floorToDouble();

      void expectCentered(Finder strip) {
        final bounds = tester.getRect(strip);
        expect(bounds.left, closeTo(editorBounds.left + margin, .01));
        expect(bounds.right, closeTo(editorBounds.right - margin, .01));
      }

      await execute(tester, center);
      expectCentered(first);
      expect(tester.state<RustTextInputFieldState>(
          find.byType(RustTextInputField)), same(editor));
      expect(tester.getRect(sideBar), sidebarBounds);
      expect(commands!.context['isMainEditorCenteredLayout'], true);

      await execute(tester, 'view.togglePanel');
      expect(find.byKey(const ValueKey('wb-region-panel')), findsOneWidget);
      expectCentered(first);
      await execute(tester, 'view.togglePanel');

      await execute(tester, 'workbench.action.splitEditorRight');
      expect(tester.getTopLeft(first).dx, closeTo(editorBounds.left, .01));
      expect(tester.getTopRight(second).dx, closeTo(editorBounds.right, .01));
      expect(commands!.context['isMainEditorCenteredLayout'], true);

      await execute(tester, 'workbench.action.toggleMaximizeEditorGroup');
      expect(first, findsNothing);
      expectCentered(second);
      await execute(tester, 'workbench.action.toggleMaximizeEditorGroup');
      expect(tester.getTopRight(second).dx, closeTo(editorBounds.right, .01));

      await execute(tester, 'workbench.action.closeAllEditors');
      expect(second, findsNothing);
      expectCentered(first);
      await execute(tester, 'workbench.action.splitEditorDown');
      expectCentered(first);
      expectCentered(second);
      expect(tester.getTopLeft(second).dy, greaterThan(editorBounds.top));

      await execute(tester, 'workbench.action.toggleZenMode');
      await execute(tester, 'workbench.action.toggleZenMode');
      expectCentered(first);
      expect(tester.getRect(sideBar), sidebarBounds);
      Future<MenuItemButton> centeredMenu() async {
        await tester.tap(find.text('查看(V)'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('外观(A)'));
        await tester.pumpAndSettle();
        final item = find
            .ancestor(
              of: find.text('居中布局(C)'),
              matching: find.byType(MenuItemButton),
            )
            .first;
        return tester.widget<MenuItemButton>(item);
      }

      expect((await centeredMenu()).leadingIcon, isA<Icon>());
      await tester.tap(find.text('居中布局(C)'));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(first).dx, closeTo(editorBounds.left, .01));
      expect(tester.getTopRight(first).dx, closeTo(editorBounds.right, .01));
      expect(commands!.context['isMainEditorCenteredLayout'], false);
      expect((await centeredMenu()).leadingIcon, isA<SizedBox>());
      await pressEscape(tester);
    },
  );

  testWidgets('centered layout belongs to each workspace across remounts',
      (tester) async {
    await prepareWorkspace(tester);
    final workspaceA = workspace;
    final workspaceB = Directory('${baseOf()}/workspace-b')..createSync();
    const center = 'workbench.action.toggleCenteredLayout';

    Future<void> remount(Directory folder) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      workspace = folder;
      await mountPage(tester);
    }

    Future<void> switchWorkspace(Directory folder) async {
      expect(
        await commands!.execute('file.openRecent', arguments: {
          'path': folder.path,
          'kind': 'workspace',
        }),
        CommandExecutionStatus.executed,
      );
      await tester.pump(const Duration(milliseconds: 700));
    }

    bool requested() =>
        commands!.context['isMainEditorCenteredLayout'] == true;

    expect(requested(), isFalse);
    await execute(tester, center);
    expect(requested(), isTrue);
    final centered = tester.getRect(zenStrip('editor'));

    await remount(workspaceA);
    expect(requested(), isTrue);
    expect(tester.getRect(zenStrip('editor')), centered);
    await switchWorkspace(workspaceB);
    expect(requested(), isFalse);
    expect(tester.getRect(zenStrip('editor')).width, greaterThan(centered.width));
    const zen = 'workbench.action.toggleZenMode';
    await execute(tester, zen);
    expect(requested(), isTrue);
    await execute(tester, center);
    expect(requested(), isFalse);
    await execute(tester, center);
    expect(requested(), isTrue);
    await execute(tester, zen);
    expect(requested(), isFalse);

    await switchWorkspace(workspaceA);
    expect(requested(), isTrue);
    expect(tester.getRect(zenStrip('editor')), centered);
    await execute(tester, zen);
    await execute(tester, center);
    expect(requested(), isFalse);
    await execute(tester, zen);
    expect(requested(), isFalse);
    await remount(workspaceA);
    expect(requested(), isFalse);
  });

  testWidgets('sash size and editor focus survive density, Zen and restart',
      (tester) async {
    await prepareWorkspace(tester, regions: {'sidebar': true, 'panel': true});
    final editor = await openEditor(tester);
    const toggleZen = 'workbench.action.toggleZenMode';
    const focusPanel = 'workbench.action.focusPanel';
    final panel = find.byKey(const ValueKey('wb-region-panel'));
    final editorRegion = find.byKey(const ValueKey('wb-region-editor'));
    final sash = find.byKey(
      const ValueKey('wb-div-panel-alignment-editor-row-panel'),
    );
    double height(Finder target) => tester.getSize(target).height;
    double panelShare() => height(panel) / (height(panel) + height(editorRegion));

    await tester.drag(sash, const Offset(0, -65));
    await tester.pump();
    final share = panelShare();
    expect(editor.widget.focusNode!.hasFocus, isTrue);

    await execute(tester, compactLayoutDensityCommandId);
    tester.view.devicePixelRatio = 1.25;
    tester.view.physicalSize = const Size(1250, 800);
    await tester.pump();
    expect(panelShare(), closeTo(share, 0.002));
    await execute(tester, toggleZen);
    expect(panel, findsNothing);
    await execute(tester, toggleZen);
    expect(panelShare(), closeTo(share, 0.002));
    expect(editor.widget.focusNode!.hasFocus, isTrue);

    await execute(tester, focusPanel);
    expect(editor.widget.focusNode!.hasFocus, isFalse);
    await tester.drag(sash, Offset(0, height(panel) - 20));
    await tester.pump(const Duration(milliseconds: 700));
    expect(panel, findsNothing);
    expect(editor.widget.focusNode!.hasFocus, isTrue);
    expect(layoutStore.tryLoad()?.leafOf('panel')?.collapsed, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
    await mountPage(tester);
    expect(panel, findsNothing);
    final restored =
        tester.state<RustTextInputFieldState>(find.byType(RustTextInputField));
    expect(restored.widget.focusNode!.hasFocus, isTrue);
    await tester.drag(
      find.byKey(const ValueKey('wb-edge-panel-alignment-editor-row-panel')),
      const Offset(0, -65),
    );
    await tester.pump();
    expect(panelShare(), closeTo(share, 0.002));
    expect(restored.widget.focusNode!.hasFocus, isTrue);
  });

  testWidgets('centered margin sashes resize together, with Alt, and reset',
      (tester) async {
    await prepareWorkspace(tester);
    final editor = await openEditor(tester);
    final strip = zenStrip('editor');
    final area = tester.getRect(strip);
    const center = 'workbench.action.toggleCenteredLayout';
    Finder sash(String side) =>
        find.byKey(ValueKey('centered-editor-margin-$side'));

    void expectMargins(double left, double right) {
      final bounds = tester.getRect(strip);
      expect(bounds.left - area.left, closeTo(left, 0.01));
      expect(area.right - bounds.right, closeTo(right, 0.01));
    }

    await execute(tester, center);
    final editorFocus = FocusManager.instance.primaryFocus;
    expect(
      editorFocus?.context?.findAncestorWidgetOfExactType<RustTextInputField>(),
      isNotNull,
    );
    expect(sash('left'), findsOneWidget);
    expect(sash('right'), findsOneWidget);
    final margin = (area.width * 0.1909).floorToDouble();
    expectMargins(margin, margin);

    await tester.drag(sash('left'), const Offset(45, 0),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expectMargins(margin + 45, margin + 45);
    expect(FocusManager.instance.primaryFocus, same(editorFocus),
        reason: 'plain drag');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    try {
      await tester.drag(sash('right'), const Offset(52, 0),
          kind: PointerDeviceKind.mouse);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    }
    await tester.pumpAndSettle();
    expectMargins(margin + 45, margin - 7);
    expect(
        tester.state<RustTextInputFieldState>(find.byType(RustTextInputField)),
        same(editor));

    expect(FocusManager.instance.primaryFocus, same(editorFocus));

    await execute(tester, center);
    expect(sash('left'), findsNothing);
    expectMargins(0, 0);
    await execute(tester, center);
    expectMargins(margin + 45, margin - 7);

    await tester.tap(sash('right'), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 70));
    await tester.tap(sash('right'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expectMargins(margin, margin);

    await tester.drag(sash('left'), Offset(area.width, 0),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(tester.getRect(strip).width, closeTo(220, 0.01));
  });

  testWidgets('centered margin resize rebases Alt and keeps profile ratio',
      (tester) async {
    await prepareWorkspace(tester);
    final workspaceB = Directory('${baseOf()}/centered-b')..createSync();
    final strip = zenStrip('editor');
    final area = tester.getRect(strip);
    const center = 'workbench.action.toggleCenteredLayout';
    await execute(tester, center);
    final left = find.byKey(const ValueKey('centered-editor-margin-left'));
    expect(left, findsOneWidget);
    final initial = tester.getRect(strip);
    final pointer = await tester.startGesture(tester.getCenter(left),
        kind: PointerDeviceKind.mouse);
    await pointer.moveBy(const Offset(37, 0));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    try {
      await pointer.moveBy(const Offset(29, 0));
      await tester.pump();
      await pointer.up();
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    }
    await tester.pumpAndSettle();
    final moved = tester.getRect(strip);
    expect(moved.left - initial.left, closeTo(66, 0.01));
    expect(initial.right - moved.right, closeTo(37, 0.01));

    expect(
        await commands!.execute('file.openRecent', arguments: {
          'path': workspaceB.path,
          'kind': 'workspace',
        }),
        CommandExecutionStatus.executed);
    await tester.pump(const Duration(milliseconds: 700));
    expect(left, findsNothing);
    expect(tester.getRect(strip), area);
    await execute(tester, center);
    expect(tester.getRect(strip), moved);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
    workspace = workspaceB;
    await mountPage(tester);
    expect(tester.getRect(strip), moved);
  });

  testWidgets('Alt activates the down split on the default Zen toolbar',
      (tester) async {
    await prepareWorkspace(tester);
    await openEditor(tester);
    await execute(tester, 'workbench.action.toggleZenMode');
    final firstGroup = zenStrip('editor');
    final secondGroup = zenStrip('editor-2');
    final split = find.byMaterialTooltip('拆分编辑器');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    try {
      await tester.pump();
      await tester.tap(split);
      await tester.pumpAndSettle();
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    }
    expect(tester.getTopLeft(secondGroup).dx, tester.getTopLeft(firstGroup).dx);
    expect(tester.getTopLeft(secondGroup).dy,
        greaterThan(tester.getTopLeft(firstGroup).dy));
    expect(find.byType(RustTextInputField), findsNWidgets(2));
  });

  testWidgets(
    'the zen toggle round-trips through the registered command',
    (tester) async {
      await prepareWorkspace(tester);
      await execute(tester, 'workbench.action.toggleZenMode');
      expect(find.byType(AlulaStatusBar), findsNothing);
      await execute(tester, 'workbench.action.toggleZenMode');
      expect(find.byType(AlulaStatusBar), findsOneWidget);
    },
  );
}

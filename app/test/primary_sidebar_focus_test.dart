import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'P05.415 the primary sidebar command restores and focuses its active view',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-primary-focus-');
    addTearDown(() => temp.deleteSync(recursive: true));
    late CommandService commands;
    const command = 'workbench.action.focusSideBar';
    const toggle = 'workbench.action.toggleSidebarVisibility';
    const legacyToggle = 'view.toggleSidebar';
    const zen = 'workbench.action.toggleZenMode';

    final sidebar = find.byKey(const ValueKey('wb-region-sidebar'));
    final editor = find.byKey(const ValueKey('wb-region-editor'));
    final tree = find.byKey(const ValueKey('explorer-tree-focus'));
    final search = find.byKey(const ValueKey('search-input'));
    final explorer = find.byKey(const ValueKey('builtin-view-focus-explorer'));
    final palette = find.byKey(const ValueKey('quick-input'));

    Future<void> mount({
      required bool workspaceOpen,
      bool legacyBinding = false,
    }) async {
      final profileName = legacyBinding
          ? 'legacy-binding'
          : workspaceOpen
              ? 'with-workspace'
              : 'empty';
      final profile = Directory('${temp.path}/$profileName')
        ..createSync(recursive: true);
      final workspace = Directory('${profile.path}/workspace')..createSync();
      final sample = File('${workspace.path}/one.txt')
        ..writeAsStringSync('first line\nsecond line\n');
      final session = SessionStore(path: '${profile.path}/session.json');
      expect(
        session.save({
          'v': 1,
          if (workspaceOpen) 'workspace': workspace.path,
          'groups': [
            {
              'region': 'editor',
              'active': 10,
              'docs': [
                {'id': 10, 'path': sample.path},
              ],
            },
          ],
        }),
        isTrue,
      );
      final keybindings =
          KeybindingsStore(path: '${profile.path}/keybindings.json');
      if (legacyBinding) {
        File(keybindings.resolvePath()).writeAsStringSync(jsonEncode([
          {'key': 'f9', 'command': legacyToggle},
        ]));
      }
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          layoutStore: LayoutStore(path: '${profile.path}/layout.json'),
          sessionStore: session,
          keybindingsStore: keybindings,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> invoke(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    Future<void> focusEditor() async {
      final node = tester
          .widget<RustTextInputField>(find.byType(RustTextInputField).first)
          .focusNode!;
      node.requestFocus();
      await tester.pump();
      expect(node.hasPrimaryFocus, isTrue);
    }

    Future<void> pressShortcut([
      LogicalKeyboardKey key = LogicalKeyboardKey.digit0,
    ]) async {
      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(modifier);
      await tester.pumpAndSettle();
    }

    Future<void> chooseFromPalette() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      expect(palette, findsOneWidget);
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        '将焦点移到主侧栏',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('qi-查看: 将焦点移到主侧栏')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
    }

    await mount(workspaceOpen: true);
    expect(commands.byId(command), isNotNull);
    expect(commands.byId(toggle)?.id, toggle);
    expect(commands.byId(legacyToggle)?.id, toggle);
    expect(sidebar, findsOneWidget);
    await focusEditor();
    await pressShortcut(LogicalKeyboardKey.keyB);
    expect(sidebar, findsNothing);
    expect(
      tester
          .widget<RustTextInputField>(find.byType(RustTextInputField).first)
          .focusNode!
          .hasPrimaryFocus,
      isTrue,
    );
    await pressShortcut(LogicalKeyboardKey.keyB);
    expect(sidebar, findsOneWidget);
    await invoke(command);
    expect(tester.widget<Focus>(tree).focusNode!.hasPrimaryFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.f1);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: palette, matching: find.byType(TextField)),
      '切换主侧栏可见性',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('qi-查看: 切换主侧栏可见性')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(sidebar, findsNothing);
    expect(
      tester
          .widget<RustTextInputField>(find.byType(RustTextInputField).first)
          .focusNode!
          .hasPrimaryFocus,
      isTrue,
    );
    await pressShortcut(LogicalKeyboardKey.keyB);
    expect(sidebar, findsOneWidget);
    await invoke(toggle);
    expect(sidebar, findsNothing);
    await focusEditor();
    await pressShortcut();
    expect(tester.widget<Focus>(tree).focusNode!.hasPrimaryFocus, isTrue);

    await invoke('view.search');
    await focusEditor();
    await chooseFromPalette();
    expect(tester.widget<TextField>(search).focusNode!.hasPrimaryFocus, isTrue);
    await invoke('workbench.action.moveSideBarRight');
    await invoke(toggle);
    expect(sidebar, findsNothing);
    await invoke(zen);
    await focusEditor();
    await pressShortcut();
    expect(tester.widget<TextField>(search).focusNode!.hasPrimaryFocus, isTrue);
    expect(tester.getRect(sidebar).left,
        greaterThan(tester.getRect(editor).right - .01));
    await invoke(zen);
    expect(sidebar, findsOneWidget);
    expect(tester.widget<TextField>(search).focusNode!.hasPrimaryFocus, isTrue);

    await invoke(toggle);
    expect(sidebar, findsNothing);
    await invoke(zen);
    await pressShortcut(LogicalKeyboardKey.keyB);
    expect(sidebar, findsOneWidget);
    expect(
      tester
          .widget<RustTextInputField>(find.byType(RustTextInputField).first)
          .focusNode!
          .hasPrimaryFocus,
      isTrue,
    );
    await invoke(zen);
    expect(sidebar, findsOneWidget);
    expect(tester.getRect(sidebar).left,
        greaterThan(tester.getRect(editor).right - .01));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await mount(workspaceOpen: false);
    if (sidebar.evaluate().isNotEmpty) await invoke(toggle);
    await focusEditor();
    await chooseFromPalette();
    expect(tree, findsNothing);
    expect(tester.widget<Focus>(explorer).focusNode!.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await mount(workspaceOpen: true, legacyBinding: true);
    await focusEditor();
    await pressShortcut(LogicalKeyboardKey.keyB);
    expect(sidebar, findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(sidebar, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.f9);
    await tester.pumpAndSettle();
    expect(sidebar, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.linux,
        TargetPlatform.macOS,
      }));
}

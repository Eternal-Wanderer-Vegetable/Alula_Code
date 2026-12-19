import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/notifications.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/status_bar.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:alula_app/workbench/desktop_window.dart';

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() => zenModeSettingsTests();

void zenModeSettingsTests({bool desktop = false}) {
  testWidgets('CFG-07 applies Zen settings and restores the underlying layout',
      (tester) async {
    final temporary = Directory.systemTemp.createTempSync('alula-zen-options-');
    final profile = Directory(p.join(temporary.path, 'profile'))..createSync();
    final root = Directory(p.join(temporary.path, 'project'))..createSync();
    final source = File(p.join(root.path, 'main.rs'))
      ..writeAsStringSync('fn main() {}\n');
    final settings = File(p.join(profile.path, 'settings.json'));
    final keys =
        KeybindingsStore(path: p.join(profile.path, 'keybindings.json'));
    final layout = LayoutStore(path: p.join(profile.path, 'layout.json'));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workbench.editor.useModal': 'off',
        'workbench.startupEditor': 'none',
        'groups': [],
      });
    final layoutFixture = WorkbenchLayout();
    const shell = ['activity', 'sidebar', 'secondarySidebar', 'panel'];
    for (final part in shell) {
      layoutFixture.setRegionCollapsed(part, false);
    }
    layout.save(layoutFixture.root);
    layoutFixture.dispose();
    tester.view.physicalSize = const Size(1900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var mockFullscreen = false;
    const channel = MethodChannel('window_manager');
    final messenger = tester.binding.defaultBinaryMessenger;
    if (!desktop) {
      mockNativeDragDrop();
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'isVisible':
            return true;
          case 'isFullScreen':
            return mockFullscreen;
          case 'setFullScreen':
            mockFullscreen = (call.arguments as Map)['isFullScreen'] as bool;
            return null;
          case 'isMaximized':
          case 'isMinimized':
          case 'isFocused':
            return false;
          default:
            return null;
        }
      });
    }
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      if (desktop && await windowManager.isFullScreen()) {
        await windowManager.setFullScreen(false);
      }
      if (!desktop) messenger.setMockMethodCallHandler(channel, null);
      await tester.runAsync(() => deleteWatchedFixture(temporary));
    });

    const quiet = {
      'zenMode.fullScreen': false,
      'zenMode.centerLayout': false,
      'zenMode.showTabs': 'single',
      'zenMode.hideStatusBar': false,
      'zenMode.hideActivityBar': false,
      'zenMode.hideLineNumbers': false,
      'zenMode.restore': true,
      'zenMode.silentNotifications': false,
    };
    settings.writeAsStringSync(jsonEncode(quiet));
    late CommandService commands;
    late NotificationCenter notifications;
    final editor = find.byType(RustTextInputField);
    final status = find.byType(AlulaStatusBar);
    final leftMargin = find.byKey(
      const ValueKey('centered-editor-margin-left'),
    );
    Finder region(String id) => find.byKey(ValueKey('wb-region-$id'));
    Iterable<Element> tabs() => find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> &&
              key.value.startsWith('editor-tab-label-editor-');
        }).evaluate();

    Future<void> settleUntil(bool Function() ready) async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
        if (ready()) {
          await tester.pumpAndSettle();
          return;
        }
      }
      fail('Zen workbench did not reach the expected state');
    }

    Future<void> mount({bool first = false}) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      notifications = NotificationCenter();
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          startupFile: first ? source.path : null,
          useDesktopStartupEditor: true,
          layoutStore: layout,
          sessionStore: session,
          keybindingsStore: keys,
          windowControls: true,
          notifications: notifications,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await settleUntil(() => editor.evaluate().isNotEmpty);
    }

    Future<void> execute(String id) async {
      expect(await commands.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 350));
    }

    Future<void> writeSettings(Map<String, Object?> values) async {
      await tester.runAsync(() => settings.writeAsString(jsonEncode(values)));
    }

    Future<void> expectFullscreen(bool enabled) async {
      for (var i = 0; i < 50; i++) {
        final actual =
            desktop ? await windowManager.isFullScreen() : mockFullscreen;
        if (actual == enabled) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pumpAndSettle();
      }
      expect(desktop ? await windowManager.isFullScreen() : mockFullscreen,
          enabled);
    }

    bool lineNumbers() =>
        tester.widget<RustTextInputField>(editor).showLineNumbers;
    TextEditingValue editing() =>
        tester.state<RustTextInputFieldState>(editor).editingValue;
    void expectFocus() {
      expect(tester.widget<RustTextInputField>(editor).focusNode!.hasFocus,
          isTrue);
    }

    const toggle = 'workbench.action.toggleZenMode';
    await mount(first: true);
    await execute('workbench.action.files.newUntitledFile');
    const draft = TextEditingValue(
      text: '😀draft\nsecond',
      selection: TextSelection.collapsed(offset: 4),
    );
    final input = find.descendant(
      of: editor,
      matching: find.byType(EditableText),
    );
    await tester.showKeyboard(input);
    tester.testTextInput.updateEditingValue(draft);
    await tester.pumpAndSettle();
    expect(editing(), draft);
    expectFocus();
    expect(tabs(), hasLength(2));
    for (final part in shell) {
      expect(region(part), findsOneWidget, reason: part);
    }

    await execute(toggle);
    expect(commands.context['inZenMode'], isTrue);
    expect(region('activity'), findsOneWidget);
    expect(status, findsOneWidget);
    for (final part in shell.skip(1)) {
      expect(region(part), findsNothing, reason: part);
    }
    expect(leftMargin, findsNothing);
    expect(tabs(), hasLength(1));
    expect(lineNumbers(), isTrue);
    expect(notifications.doNotDisturb, isFalse);
    await expectFullscreen(false);
    expect(editing(), draft);
    expectFocus();

    await writeSettings({
      'zenMode.fullScreen': true,
      'zenMode.centerLayout': true,
      'zenMode.showTabs': 'none',
      'zenMode.hideStatusBar': true,
      'zenMode.hideActivityBar': true,
      'zenMode.hideLineNumbers': true,
      'zenMode.restore': true,
      'zenMode.silentNotifications': true,
    });
    await settleUntil(() => tabs().isEmpty && notifications.doNotDisturb);
    expect(status, findsNothing);
    expect(region('activity'), findsNothing);
    expect(leftMargin, findsOneWidget);
    expect(lineNumbers(), isFalse);
    await expectFullscreen(false);
    expect(editing(), draft);
    expectFocus();

    await mount();
    expect(commands.context['inZenMode'], isTrue);
    expect(tabs(), isEmpty);
    expect(status, findsNothing);
    expect(notifications.doNotDisturb, isTrue);
    await expectFullscreen(true);
    expect(editing(), draft);
    expectFocus();
    await execute(toggle);
    expect(commands.context['inZenMode'], isFalse);
    expect(tabs(), hasLength(2));
    expect(status, findsOneWidget);
    for (final part in shell) {
      expect(region(part), findsOneWidget, reason: part);
    }
    expect(leftMargin, findsNothing);
    expect(lineNumbers(), isTrue);
    expect(notifications.doNotDisturb, isFalse);
    await expectFullscreen(false);
    expect(editing(), draft);
    expectFocus();
    expect(source.readAsStringSync(), 'fn main() {}\n');

    await writeSettings({...quiet, 'zenMode.restore': false});
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 400));
    await execute(toggle);
    expect(commands.context['inZenMode'], isTrue);
    expect(tabs(), hasLength(1));
    await expectFullscreen(false);
    await mount();
    expect(commands.context['inZenMode'], isFalse);
    expect(status, findsOneWidget);
    expect(tabs(), hasLength(2));
    for (final part in shell) {
      expect(region(part), findsOneWidget, reason: part);
    }
    expect(editing(), draft);
    expectFocus();
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

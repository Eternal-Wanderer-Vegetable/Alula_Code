import 'dart:io';
import 'dart:ui' show CheckedState;

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/walkthrough.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late LayoutStore layoutStore;
  late SessionStore sessionStore;
  late KeybindingsStore keybindingsStore;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('alula_walkthrough_widget');
    final root = temp.path.replaceAll(r'\', '/');
    layoutStore = LayoutStore(path: '$root/layout.json');
    sessionStore = SessionStore(path: '$root/session.json');
    keybindingsStore = KeybindingsStore(path: '$root/keybindings.json');
  });

  tearDown(() async {
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  testWidgets(
      'welcome opens walkthrough, completion persists, and reset clears it',
      (tester) async {
    final count = Platform.isWindows ? 6 : 5;
    CommandService? commands;
    await _mount(
      tester,
      layoutStore: layoutStore,
      sessionStore: sessionStore,
      keybindingsStore: keybindingsStore,
      onCommands: (service) => commands = service,
    );
    try {
      await commands!.execute('workbench.action.welcome');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('welcome-section-Walkthroughs')),
          findsOneWidget);
      expect(find.text('0 / $count 个步骤已完成'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('welcome-walkthrough-open')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('walkthrough-page')), findsOneWidget);
      expect(find.byKey(const ValueKey('walkthrough-current-create-edit-file')),
          findsOneWidget);
      expect(
        tester
            .widget<CheckboxListTile>(find
                .byKey(const ValueKey('walkthrough-complete-create-edit-file')))
            .value,
        isFalse,
      );

      await tester.tap(
          find.byKey(const ValueKey('walkthrough-complete-create-edit-file')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(find
                .byKey(const ValueKey('walkthrough-complete-create-edit-file')))
            .value,
        isTrue,
      );

      await tester.tap(find.byKey(const ValueKey('walkthrough-back-welcome')));
      await tester.pumpAndSettle();
      expect(find.text('1 / $count 个步骤已完成'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
    } finally {
      await _unmount(tester);
    }

    await _mount(
      tester,
      layoutStore: layoutStore,
      sessionStore: sessionStore,
      keybindingsStore: keybindingsStore,
      onCommands: (service) => commands = service,
    );
    try {
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('welcome-page')), findsOneWidget);
      expect(find.text('1 / $count 个步骤已完成'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('welcome-walkthrough-open')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('walkthrough-current-open-folder')),
          findsOneWidget);

      await commands!.execute('resetGettingStartedProgress');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('walkthrough-back-welcome')));
      await tester.pumpAndSettle();
      expect(find.text('0 / $count 个步骤已完成'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('walkthrough-current-create-edit-file')),
          findsOneWidget);
    } finally {
      await _unmount(tester);
    }
  });

  testWidgets('P05.468 canonical Welcome opens and reveals the current page',
      (tester) async {
    CommandService? commands;
    await _mount(
      tester,
      layoutStore: layoutStore,
      sessionStore: sessionStore,
      keybindingsStore: keybindingsStore,
      onCommands: (service) => commands = service,
    );
    try {
      const canonical = 'workbench.action.openWalkthrough';
      const legacy = 'workbench.action.welcome';
      final welcome = find.byKey(const ValueKey('welcome-page'));
      final walkthrough = find.byKey(const ValueKey('walkthrough-page'));
      final step = find.byKey(const ValueKey('walkthrough-current-quick-open'));
      final palette = find.byKey(const ValueKey('quick-input'));

      expect(
        await commands!.execute(canonical),
        CommandExecutionStatus.executed,
      );
      await tester.pumpAndSettle();
      expect(welcome, findsOneWidget);
      expect(walkthrough, findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        '欢迎',
      );
      await tester.pumpAndSettle();
      final item = find.byKey(const ValueKey('qi-帮助: 欢迎'));
      expect(item, findsOneWidget);
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(welcome, findsOneWidget);

      final help = find.text('帮助(H)');
      if (help.evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('title-menu-overflow')));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(help);
      await tester.pumpAndSettle();
      await tester.tap(help);
      await tester.pumpAndSettle();
      await tester.tap(find.text('欢迎(W)'));
      await tester.pumpAndSettle();
      expect(welcome, findsOneWidget);

      await commands!.execute(legacy);
      await tester.pumpAndSettle();
      expect(welcome, findsNothing);
      await commands!.execute(legacy);
      await tester.pumpAndSettle();
      expect(welcome, findsOneWidget);

      await commands!.execute(canonical, arguments: <String, Object?>{
        'category': alulaGettingStartedWalkthroughId,
        'step': 'quick-open',
      });
      await tester.pumpAndSettle();
      expect(welcome, findsNothing);
      expect(walkthrough, findsOneWidget);
      expect(step, findsOneWidget);

      await commands!.execute(canonical);
      await tester.pumpAndSettle();
      expect(walkthrough, findsOneWidget);
      expect(step, findsOneWidget);
    } finally {
      await _unmount(tester);
    }
  });

  testWidgets('P05.469 walkthrough works inside a narrow editor group',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(700, 680));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    CommandService? commands;
    await _mount(
      tester,
      layoutStore: layoutStore,
      sessionStore: sessionStore,
      keybindingsStore: keybindingsStore,
      onCommands: (service) => commands = service,
    );
    try {
      await commands!.execute(
        'workbench.action.openWalkthrough',
        arguments: alulaGettingStartedWalkthroughId,
      );
      await tester.pumpAndSettle();
      final step = find.byKey(const ValueKey('walkthrough-step-quick-open'));
      final steps = find.descendant(
        of: find.byKey(const ValueKey('walkthrough-page')),
        matching: find.byType(CustomScrollView),
      );
      await tester.scrollUntilVisible(
        step,
        72,
        scrollable: find.descendant(
          of: steps,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(step);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('walkthrough-current-quick-open')),
          findsOneWidget);

      final next = find.byKey(const ValueKey('walkthrough-next'));
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('walkthrough-current-quick-open')),
          findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      await _unmount(tester);
    }
  });

  testWidgets('P05.470 Welcome splits in all four directions and closes a copy',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    CommandService? commands;
    await _mount(
      tester,
      layoutStore: layoutStore,
      sessionStore: sessionStore,
      keybindingsStore: keybindingsStore,
      onCommands: (service) => commands = service,
    );

    final origin = find.byKey(const ValueKey('wb-region-editor'));
    final copy = find.byKey(const ValueKey('wb-region-editor-2'));
    final welcome = find.byKey(const ValueKey('welcome-page'));
    try {
      await commands!.execute('workbench.action.openWalkthrough');
      await tester.pumpAndSettle();
      for (final direction in ['Left', 'Right', 'Up', 'Down']) {
        final split = commands!.byId('workbench.action.splitEditor$direction')!;
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('quick-input')),
            matching: find.byType(TextField),
          ),
          split.title,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(ValueKey('qi-${split.label}')), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 700));
        expect(sessionStore.tryLoad()?['focused'], 'editor-2');
        expect(find.descendant(of: origin, matching: welcome), findsOneWidget);
        expect(find.descendant(of: copy, matching: welcome), findsOneWidget);
        final from = tester.getCenter(origin);
        final to = tester.getCenter(copy);
        switch (direction) {
          case 'Left':
            expect(to.dx, lessThan(from.dx));
          case 'Right':
            expect(to.dx, greaterThan(from.dx));
          case 'Up':
            expect(to.dy, lessThan(from.dy));
          case 'Down':
            expect(to.dy, greaterThan(from.dy));
        }

        await commands!.execute('workbench.action.closeActiveEditor');
        await tester.pumpAndSettle();
        expect(copy, findsNothing);
        expect(welcome, findsOneWidget);
        expect(find.byKey(const ValueKey('tab-1')), findsOneWidget);
      }
    } finally {
      await _unmount(tester);
    }
  });

  testWidgets('P05.470 canonical Welcome moves the resource to eligible groups',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 840));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    CommandService? commands;
    await _mount(
      tester,
      layoutStore: layoutStore,
      sessionStore: sessionStore,
      keybindingsStore: keybindingsStore,
      onCommands: (service) => commands = service,
    );
    Future<void> run(String id) async {
      expect(await commands!.execute(id), CommandExecutionStatus.executed);
      await tester.pumpAndSettle();
    }

    const open = 'workbench.action.openWalkthrough';
    const lock = 'workbench.action.lockEditorGroup';
    final left = find.byKey(const ValueKey('welcome-editor-tab-editor'));
    final right = find.byKey(const ValueKey('welcome-editor-tab-editor-2'));
    final rightText =
        find.byKey(const ValueKey('editor-tab-label-editor-2-2'));
    final leftText = find.byKey(const ValueKey('editor-tab-label-editor-1'));
    try {
      await run(open);
      await run('workbench.action.newGroupRight');
      await run('workbench.action.files.newUntitledFile');
      expect(rightText, findsOneWidget);
      await run(lock);
      await run(open);
      expect(left, findsOneWidget);
      expect(right, findsNothing);
      await tester.tap(find.byKey(const ValueKey('unlock-editor-group-editor-2')));
      await tester.pumpAndSettle();
      await tester.tap(rightText);
      await tester.pumpAndSettle();
      await run(open);
      expect(left, findsNothing);
      expect(right, findsOneWidget);
      expect(leftText, findsOneWidget);
      expect(rightText, findsOneWidget);

      final copy = find.byKey(const ValueKey('welcome-editor-tab-editor-3'));
      await run('workbench.action.splitEditorLeft');
      expect(right, findsOneWidget);
      expect(copy, findsOneWidget);
      await run(open);
      expect(right, findsNothing);
      expect(copy, findsOneWidget);
      await run('workbench.action.closeActiveEditor');
      expect(copy, findsNothing);
      await run(lock);
      await tester.tap(leftText);
      await tester.pumpAndSettle();
      await run(lock);
      await run(open);
      expect(find.byKey(const ValueKey('welcome-editor-tab-editor-3')),
          findsOneWidget);
      expect(left, findsNothing);
      expect(right, findsNothing);
      expect(leftText, findsOneWidget);
      expect(rightText, findsOneWidget);
    } finally {
      await _unmount(tester);
    }
  });

  testWidgets('argument routing, QuickInput selection, and checkbox semantics',
      (tester) async {
    CommandService? commands;
    await _mount(
      tester,
      layoutStore: layoutStore,
      sessionStore: sessionStore,
      keybindingsStore: keybindingsStore,
      onCommands: (service) => commands = service,
    );
    try {
      await commands!.execute(
        'workbench.action.openWalkthrough',
        arguments: <String, Object?>{
          'category': alulaGettingStartedWalkthroughId,
          'step': 'quick-open',
        },
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('walkthrough-current-quick-open')),
          findsOneWidget);

      final semantics = tester.ensureSemantics();
      final checkbox = tester.getSemantics(
        find.byKey(const ValueKey('walkthrough-checkbox-semantics-quick-open')),
      );
      expect(
        checkbox.getSemanticsData().flagsCollection.isChecked,
        CheckedState.isFalse,
      );
      semantics.dispose();

      await commands!.execute(
        'welcome.markStepComplete',
        arguments: 'quick-open',
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(
                find.byKey(const ValueKey('walkthrough-complete-quick-open')))
            .value,
        isTrue,
      );

      final picker = commands!.execute('welcome.showAllWalkthroughs');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick-input')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('qi-开始使用 Alula Code')));
      await picker;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('walkthrough-page')), findsOneWidget);
      expect(find.byKey(const ValueKey('walkthrough-current-create-edit-file')),
          findsOneWidget);
    } finally {
      await _unmount(tester);
    }
  });
}

Future<void> _mount(
  WidgetTester tester, {
  required LayoutStore layoutStore,
  required SessionStore sessionStore,
  required KeybindingsStore keybindingsStore,
  required void Function(CommandService) onCommands,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: WorkbenchPage(
      layoutStore: layoutStore,
      sessionStore: sessionStore,
      keybindingsStore: keybindingsStore,
      onCommandServiceReady: onCommands,
    ),
  ));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

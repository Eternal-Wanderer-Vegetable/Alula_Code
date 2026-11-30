import 'dart:io';
import 'dart:ui' show CheckedState;

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/walkthrough.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/material.dart';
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
      expect(find.text('0 / 5 个步骤已完成'), findsOneWidget);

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
      expect(find.text('1 / 5 个步骤已完成'), findsOneWidget);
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
      expect(find.text('1 / 5 个步骤已完成'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('welcome-walkthrough-open')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(find
                .byKey(const ValueKey('walkthrough-complete-create-edit-file')))
            .value,
        isTrue,
      );

      await commands!.execute('resetGettingStartedProgress');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(find
                .byKey(const ValueKey('walkthrough-complete-create-edit-file')))
            .value,
        isFalse,
      );
      await tester.tap(find.byKey(const ValueKey('walkthrough-back-welcome')));
      await tester.pumpAndSettle();
      expect(find.text('0 / 5 个步骤已完成'), findsOneWidget);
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

      await tester.tap(find.text('帮助(H)'));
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

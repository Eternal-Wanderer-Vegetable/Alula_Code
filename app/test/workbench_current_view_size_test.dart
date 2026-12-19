import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/sidebar_view_locations.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'P05.436 current view size follows the focus captured before the palette',
      (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final temp =
        Directory.systemTemp.createTempSync('alula-current-view-size-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = temp.path.replaceAll(r'\', '/');
    final sample = File('$root/size.txt')
      ..writeAsStringSync('\uFEFFfirst 中文 🐙\r\nsecond line\r\n');
    final original = sample.readAsBytesSync();
    final layout = LayoutStore(path: '$root/layout.json');
    final session = SessionStore(path: '$root/session.json');
    final bindings = KeybindingsStore(path: '$root/keybindings.json');
    final workbenchLayout = WorkbenchLayout();
    expect(
      workbenchLayout.moveSidebarView('search', secondarySidebarViewLocation),
      isTrue,
    );
    layout.save(workbenchLayout.root);
    workbenchLayout.dispose();
    expect(
      session.save({
        'v': 1,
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
    late CommandService commands;
    Future<void> mount() async {
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          layoutStore: layout,
          sessionStore: session,
          keybindingsStore: bindings,
          onCommandServiceReady: (service) => commands = service,
        ),
      ));
      await tester.pumpAndSettle();
    }

    const increase = 'workbench.action.increaseViewSize';
    const decrease = 'workbench.action.decreaseViewSize';
    const resizeStep = 60.0;
    const tolerance = .01;
    Finder region(String id) => find.byKey(ValueKey('wb-region-$id'));
    Size bounds(String id) => tester.getSize(region(id));

    Future<void> invoke(String id) async {
      final result = commands.execute(id);
      await tester.pumpAndSettle();
      expect(await result, CommandExecutionStatus.executed, reason: id);
    }

    Future<void> fromPalette(String title) async {
      await tester.sendKeyEvent(LogicalKeyboardKey.f1);
      await tester.pumpAndSettle();
      final palette = find.byKey(const ValueKey('quick-input'));
      expect(palette, findsOneWidget);
      await tester.enterText(
        find.descendant(of: palette, matching: find.byType(TextField)),
        title,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('qi-查看: $title')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(palette, findsNothing);
    }

    await mount();
    expect(commands.byId(increase)?.shortcut, isNull);
    expect(commands.byId(decrease)?.shortcut, isNull);
    expect(commands.byId(increase)?.id, increase);
    expect(commands.byId(decrease)?.id, decrease);
    const primary = 'sidebar';
    const secondary = 'secondarySidebar';
    const panel = 'panel';

    Future<FocusNode> focusEditor(String id) async {
      final field = tester.widget<RustTextInputField>(
        find.descendant(
            of: region(id), matching: find.byType(RustTextInputField)),
      );
      final focus = field.focusNode!;
      focus.requestFocus();
      await tester.pump();
      expect(focus.hasPrimaryFocus, isTrue);
      return focus;
    }

    Future<void> measure(String id, Size delta, {bool palette = false}) async {
      final before = bounds(id);
      final stableFocus = FocusManager.instance.primaryFocus;
      expect(stableFocus, isNotNull);
      if (palette) {
        await fromPalette('增大当前视图尺寸');
      } else {
        await invoke(increase);
      }
      expect(bounds(id).width, closeTo(before.width + delta.width, tolerance));
      expect(
          bounds(id).height, closeTo(before.height + delta.height, tolerance));
      expect(FocusManager.instance.primaryFocus, same(stableFocus));
      if (palette) {
        await fromPalette('减小当前视图尺寸');
      } else {
        await invoke(decrease);
      }
      expect(bounds(id).width, closeTo(before.width, tolerance));
      expect(bounds(id).height, closeTo(before.height, tolerance));
      expect(FocusManager.instance.primaryFocus, same(stableFocus));
    }

    await invoke('workbench.action.focusSideBar');
    await measure(primary, const Size(resizeStep, 0), palette: true);

    await invoke('workbench.action.focusAuxiliaryBar');
    final search = find.descendant(
      of: region(secondary),
      matching: find.byKey(const ValueKey('search-input')),
    );
    final searchFocus = tester.widget<TextField>(search).focusNode!;
    expect(searchFocus.hasPrimaryFocus, isTrue);
    await measure(secondary, const Size(resizeStep, 0), palette: true);
    expect(searchFocus.hasPrimaryFocus, isTrue);

    await invoke('workbench.action.focusStatusBar');
    await measure('editor', Size.zero, palette: true);
    await invoke('workbench.action.focusActivityBar');
    await measure('editor', Size.zero, palette: true);

    await invoke('workbench.actions.view.problems');
    for (final (position, delta) in [
      ('Bottom', const Size(0, resizeStep)),
      ('Top', const Size(0, resizeStep)),
      ('Right', const Size(resizeStep, 0)),
      ('Left', const Size(resizeStep, 0)),
    ]) {
      await invoke('workbench.action.positionPanel$position');
      await invoke('workbench.action.focusPanel');
      await measure(panel, delta, palette: position == 'Bottom');
    }

    await invoke('workbench.action.positionPanelBottom');
    await invoke('workbench.action.toggleMaximizedPanel');
    expect(region('editor'), findsNothing);
    await invoke('workbench.action.focusPanel');
    await measure(panel, Size.zero);
    await invoke('workbench.action.toggleMaximizedPanel');
    final editorFocus = await focusEditor('editor');
    await measure('editor', const Size(resizeStep, resizeStep), palette: true);
    expect(editorFocus.hasPrimaryFocus, isTrue);

    await invoke('workbench.action.splitEditorRight');
    await focusEditor('editor-2');
    await measure('editor-2', const Size(resizeStep, resizeStep));

    await invoke('workbench.action.splitEditorDown');
    await focusEditor('editor-3');
    await measure('editor-3', const Size(resizeStep, resizeStep),
        palette: true);

    await invoke('workbench.action.toggleMaximizeEditorGroup');
    expect(region('editor'), findsNothing);
    await focusEditor('editor-3');
    await invoke(increase);
    expect(region('editor'), findsOneWidget);
    expect(bounds('editor').width, closeTo(editorGroupMinimumWidth, tolerance));
    expect(bounds('editor-2').height,
        closeTo(editorGroupMinimumHeight, tolerance));

    expect(sample.readAsBytesSync(), orderedEquals(original));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

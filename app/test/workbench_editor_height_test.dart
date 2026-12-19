import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('P05.434 editor height follows the active split axis and limits',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final temp = Directory.systemTemp.createTempSync('alula-editor-height-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final root = temp.path.replaceAll(r'\', '/');
    final sample = File('$root/height.txt')
      ..writeAsStringSync('\uFEFFfirst 中文 🐙\r\nsecond line\r\n');
    final original = sample.readAsBytesSync();
    final layout = LayoutStore(path: '$root/layout.json');
    final session = SessionStore(path: '$root/session.json');
    final bindings = KeybindingsStore(path: '$root/keybindings.json');
    layout.save(defaultLayout());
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

    const increase = 'workbench.action.increaseViewHeight';
    const decrease = 'workbench.action.decreaseViewHeight';
    const resizeStep = 60.0;
    const tolerance = .01;
    Finder region(String id) => find.byKey(ValueKey('wb-region-$id'));
    Size bounds(String id) => tester.getSize(region(id));
    double height(String id) => bounds(id).height;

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
    final initial = bounds('editor');
    await invoke(increase);
    await invoke(decrease);
    expect(bounds('editor'), initial);

    await invoke('workbench.actions.view.problems');
    await invoke('workbench.action.focusPanel');
    final panelFocus = FocusManager.instance.primaryFocus;
    expect(panelFocus, isNotNull);
    final editor = bounds('editor');
    final panel = height('panel');
    await fromPalette('增加编辑器高度');
    expect(height('editor'), closeTo(editor.height + resizeStep, tolerance));
    expect(height('panel'), closeTo(panel - resizeStep, tolerance));
    expect(bounds('editor').width, editor.width);
    expect(FocusManager.instance.primaryFocus, same(panelFocus));
    await fromPalette('减小编辑器高度');
    expect(height('editor'), closeTo(editor.height, tolerance));
    expect(height('panel'), closeTo(panel, tolerance));

    await invoke('workbench.action.positionPanelTop');
    final upper = height('editor');
    await invoke(increase);
    expect(height('editor'), closeTo(upper + resizeStep, tolerance));
    await invoke(decrease);
    expect(height('editor'), closeTo(upper, tolerance));
    await invoke('workbench.action.positionPanelRight');
    final side = bounds('editor');
    await invoke(increase);
    expect(bounds('editor'), side);
    await invoke('workbench.action.positionPanelBottom');

    await invoke('workbench.action.splitEditorRight');
    final row = height('editor');
    await invoke(increase);
    expect(height('editor'), closeTo(row + resizeStep, tolerance));
    expect(height('editor-2'), closeTo(row + resizeStep, tolerance));
    await invoke(decrease);
    expect(height('editor'), closeTo(row, tolerance));

    await invoke('workbench.action.splitEditorDown');
    await invoke('workbench.action.splitEditorDown');
    final first = height('editor-2');
    final second = height('editor-3');
    final last = height('editor-4');
    final panelBefore = bounds('panel');
    await invoke(increase);
    expect(height('editor-4'), closeTo(last + resizeStep, tolerance));
    expect(height('editor-3'), closeTo(second - resizeStep, tolerance));
    expect(height('editor-2'), closeTo(first, tolerance));
    expect(height('editor'), closeTo(row, tolerance));
    expect(bounds('panel'), panelBefore);
    await invoke(decrease);
    expect(height('editor-4'), closeTo(last, tolerance));
    expect(height('editor-3'), closeTo(second, tolerance));

    await invoke('workbench.action.toggleMaximizeEditorGroup');
    expect(region('editor-2'), findsNothing);
    expect(height('editor-4'), closeTo(row, tolerance));
    await invoke(increase);
    expect(region('editor-2'), findsOneWidget);
    expect(height('editor-2'), closeTo(editorGroupMinimumHeight, tolerance));
    expect(height('editor-3'), closeTo(editorGroupMinimumHeight, tolerance));
    expect(height('editor'), closeTo(row, tolerance));
    final afterRestore = height('editor-4');
    expect(
      afterRestore,
      closeTo(row - 2 * (editorGroupMinimumHeight + workbenchDividerThickness),
          tolerance),
    );
    expect(
        tester.widgetList<RustTextInputField>(find.byType(RustTextInputField)),
        hasLength(4));

    await invoke('workbench.action.toggleMaximizedPanel');
    final maximizedPanel = bounds('panel');
    expect(region('editor-4'), findsNothing);
    await invoke(increase);
    expect(bounds('panel'), maximizedPanel);
    expect(region('editor-4'), findsNothing);
    await invoke('workbench.action.toggleMaximizedPanel');
    expect(height('editor-4'), closeTo(afterRestore, tolerance));

    await tester.pump(const Duration(milliseconds: 650));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await mount();
    expect(height('editor-4'), closeTo(afterRestore, tolerance));
    expect(sample.readAsBytesSync(), orderedEquals(original));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

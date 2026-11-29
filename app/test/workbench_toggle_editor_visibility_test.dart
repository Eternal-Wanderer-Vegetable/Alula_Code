import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_controller.dart';
import 'package:alula_app/workbench/layout_model.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/panel_alignment.dart';
import 'package:alula_app/workbench/panel_position.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'P05.426 the editor visibility command toggles reversible layouts',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync(
        'alula-editor-visibility-',
      );
      addTearDown(() => temp.deleteSync(recursive: true));
      final document = File('${temp.path}/one.txt')
        ..writeAsStringSync('\uFEFFfirst 🐙\r\nsecond\r\n');
      final bytes = document.readAsBytesSync();
      const id = 'workbench.action.toggleEditorVisibility';
      const label = '切换编辑器区域可见性';
      const cases = [
        (PanelPosition.bottom, PanelAlignment.center, true, true),
        (PanelPosition.top, PanelAlignment.center, false, true),
        (PanelPosition.right, PanelAlignment.left, false, true),
        (PanelPosition.left, PanelAlignment.left, false, true),
        (PanelPosition.bottom, PanelAlignment.left, false, false),
        (PanelPosition.top, PanelAlignment.left, false, false),
      ];
      final panel = find.byKey(const ValueKey('wb-region-panel'));
      final editor = find.byKey(const ValueKey('wb-region-editor'));
      final input = find.byType(RustTextInputField).first;
      final palette = find.byKey(const ValueKey('quick-input'));
      late CommandService commands;

      bool shown(Finder finder) {
        if (finder.evaluate().isEmpty) return false;
        final size = tester.getSize(finder);
        return size.width > 0 && size.height > 0;
      }

      Future<void> choose({required bool available}) async {
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(of: palette, matching: find.byType(TextField)),
          label,
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('qi-查看: $label')),
          available ? findsOneWidget : findsNothing,
        );
        await tester.sendKeyEvent(
          available ? LogicalKeyboardKey.enter : LogicalKeyboardKey.escape,
        );
        await tester.pumpAndSettle();
        expect(palette, findsNothing);
      }

      for (final (position, alignment, panelHidden, available) in cases) {
        final profile = Directory(
          '${temp.path}/${position.name}-${alignment.name}',
        )..createSync();
        final layoutStore = LayoutStore(path: '${profile.path}/layout.json');
        final layout = WorkbenchLayout()
          ..setPanelAlignment(alignment)
          ..setPanelPosition(position)
          ..setRegionCollapsed('panel', panelHidden);
        layoutStore.save(layout.root);
        layout.dispose();
        final session = SessionStore(path: '${profile.path}/session.json');
        expect(
          session.save({
            'v': 1,
            'workspace': temp.path,
            'groups': [
              {
                'region': 'editor',
                'active': 10,
                'docs': [
                  {'id': 10, 'path': document.path},
                ],
              },
            ],
          }),
          isTrue,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: WorkbenchPage(
              layoutStore: layoutStore,
              sessionStore: session,
              keybindingsStore: KeybindingsStore(
                path: '${profile.path}/keybindings.json',
              ),
              onCommandServiceReady: (value) => commands = value,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(commands.byId(id), isNotNull);
        expect(commands.byId(id)!.shortcut, isNull);
        expect(commands.isEnabled(id), available);
        expect(shown(editor), isTrue);
        expect(shown(panel), !panelHidden);
        tester.widget<RustTextInputField>(input).focusNode!.requestFocus();
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pumpAndSettle();
        final before =
            tester.state<RustTextInputFieldState>(input).editingValue;
        final panelBefore = panelHidden ? null : tester.getRect(panel);
        final editorBefore = tester.getRect(editor);

        await choose(available: available);
        if (available) {
          expect(shown(editor), isFalse, reason: position.name);
          expect(shown(panel), isTrue, reason: position.name);
          final hiddenInput =
              find.byType(RustTextInputField, skipOffstage: false).first;
          final hiddenFocus =
              tester.widget<RustTextInputField>(hiddenInput).focusNode!;
          expect(hiddenFocus.canRequestFocus, isFalse, reason: position.name);
          expect(hiddenFocus.hasFocus, isFalse, reason: position.name);
          await choose(available: true);
          expect(shown(editor), isTrue);
          expect(shown(panel), isTrue);
          if (panelBefore != null) {
            expect(tester.getRect(editor), editorBefore);
            expect(tester.getRect(panel), panelBefore);
          }
          expect(
            tester.state<RustTextInputFieldState>(input).editingValue,
            before,
          );
          if (panelHidden) {
            tester.widget<RustTextInputField>(input).focusNode!.requestFocus();
            await tester.pumpAndSettle();
            const maximize = 'workbench.action.toggleMaximizedPanel';
            expect(await commands.execute(maximize),
                CommandExecutionStatus.executed);
            await tester.pumpAndSettle();
            expect(hiddenFocus.hasFocus, isFalse);
            expect(shown(editor), isFalse);
            expect(await commands.execute(maximize),
                CommandExecutionStatus.executed);
            await tester.pumpAndSettle();
            expect(shown(editor), isTrue);
          }
        } else {
          expect(await commands.execute(id), CommandExecutionStatus.hidden);
          expect(tester.getRect(editor), editorBefore);
          expect(tester.getRect(panel), panelBefore);
        }
        expect(document.readAsBytesSync(), bytes);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );
}

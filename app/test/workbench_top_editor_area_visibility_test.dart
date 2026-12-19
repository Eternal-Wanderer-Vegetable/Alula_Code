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
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'P05.427 top noncenter editor visibility can always be restored',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final temp = Directory.systemTemp.createTempSync('alula-top-editor-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final document = File('${temp.path}/one.txt')
        ..writeAsStringSync('\uFEFFfirst 🐙\r\nsecond\r\n');
      final other = File('${temp.path}/other.txt')
        ..writeAsStringSync('other document\r\n');
      final bytes = document.readAsBytesSync();
      const draftOriginal = 'original draft\n';
      const draftText = 'unsaved draft 🐙\nsecond line\n';
      final draft = File('${temp.path}/draft.txt')
        ..writeAsStringSync(draftOriginal);

      const id = 'workbench.action.toggleEditorVisibility';
      const label = '切换编辑器区域可见性';
      const cases = [
        (
          name: 'left',
          alignment: PanelAlignment.left,
          sides: true,
          panel: true,
        ),
        (
          name: 'right',
          alignment: PanelAlignment.right,
          sides: true,
          panel: true,
        ),
        (
          name: 'justify',
          alignment: PanelAlignment.justify,
          sides: true,
          panel: true,
        ),
        (
          name: 'no-sides',
          alignment: PanelAlignment.left,
          sides: false,
          panel: true,
        ),
        (
          name: 'panel-hidden',
          alignment: PanelAlignment.left,
          sides: true,
          panel: false,
        ),
      ];
      final panel = find.byKey(const ValueKey('wb-region-panel'));
      final editor = find.byKey(const ValueKey('wb-region-editor'));
      final secondEditor = find.byKey(const ValueKey('wb-region-editor-2'));
      final primary = find.byKey(const ValueKey('wb-region-sidebar'));
      final secondary = find.byKey(
        const ValueKey('wb-region-secondarySidebar'),
      );
      final palette = find.byKey(const ValueKey('quick-input'));
      final input = find
          .descendant(of: editor, matching: find.byType(RustTextInputField))
          .first;
      late CommandService commands;

      Future<void> choose() async {
        await tester.sendKeyEvent(LogicalKeyboardKey.f1);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(of: palette, matching: find.byType(TextField)),
          label,
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('qi-查看: $label')), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(palette, findsNothing);
      }

      Future<void> invoke(String command) async {
        expect(
          await commands.execute(command),
          CommandExecutionStatus.executed,
        );
        await tester.pumpAndSettle();
      }

      for (final mode in cases) {
        final profile = Directory('${temp.path}/${mode.name}')..createSync();
        final layoutStore = LayoutStore(path: '${profile.path}/layout.json');
        final layout = WorkbenchLayout()
          ..setPanelAlignment(mode.alignment)
          ..setPanelPosition(PanelPosition.top)
          ..setRegionCollapsed('panel', !mode.panel)
          ..setRegionCollapsed('sidebar', !mode.sides)
          ..setRegionCollapsed('secondarySidebar', !mode.sides);
        final split = mode.name == 'justify';
        if (split) {
          expect(
            layout.splitRegion('editor', 'editor-2', Axis.horizontal),
            isTrue,
          );
        }
        layoutStore.save(layout.root);
        layout.dispose();
        final session = SessionStore(path: '${profile.path}/session.json');
        expect(
          session.save({
            'v': 1,
            'workspace': temp.path,
            'focused': 'editor',
            'groups': [
              {
                'region': 'editor',
                'active': 10,
                'docs': [
                  {
                    'id': 10,
                    'path': mode.name == 'left' ? draft.path : document.path,
                  },
                ],
              },
              if (split)
                {
                  'region': 'editor-2',
                  'active': 11,
                  'docs': [
                    {'id': 11, 'path': other.path},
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
        expect(commands.isEnabled(id), isTrue, reason: mode.name);
        expect(
          commands.isEnabled('workbench.action.toggleMaximizedPanel'),
          isFalse,
          reason: mode.name,
        );
        expect(editor, findsOneWidget);
        if (split) expect(secondEditor, findsOneWidget);
        final focus = tester.widget<RustTextInputField>(input).focusNode!;
        focus.requestFocus();
        await tester.pumpAndSettle();
        if (mode.name == 'left') {
          await tester.enterText(
            find.descendant(of: editor, matching: find.byType(TextField)).first,
            draftText,
          );
          await tester.pumpAndSettle();
          expect(draft.readAsStringSync(), draftOriginal);
        }
        await tester.pump(const Duration(milliseconds: 650));
        await tester.pumpAndSettle();
        final normalTree = layoutStore.tryLoad()!.toJson();
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pumpAndSettle();
        final before =
            tester.state<RustTextInputFieldState>(input).editingValue;
        final editorRect = tester.getRect(editor);
        final panelRect = mode.panel ? tester.getRect(panel) : null;
        final sideWidths = [
          if (mode.sides) tester.getSize(primary).width,
          if (mode.sides) tester.getSize(secondary).width,
        ];

        await choose();
        expect(editor, findsNothing, reason: mode.name);
        expect(secondEditor, findsNothing);
        expect(panel, findsOneWidget);
        if (!mode.sides) {
          expect(primary, findsNothing);
          expect(secondary, findsNothing);
          expect(
            find.byKey(const ValueKey('wb-region-activity')),
            findsOneWidget,
          );
        }
        expect(focus.canRequestFocus, isFalse);
        expect(focus.hasFocus, isFalse);
        if (mode.panel) {
          await tester.pump(const Duration(milliseconds: 650));
          await tester.pumpAndSettle();
          expect(layoutStore.tryLoad()!.toJson(), normalTree);
          if (mode.sides) {
            expect(tester.getRect(panel), panelRect);
            final primaryWidth = tester.getSize(primary).width;
            final secondaryWidth = tester.getSize(secondary).width;
            if (mode.alignment != PanelAlignment.right) {
              expect(primaryWidth, greaterThan(sideWidths[0]));
            }
            if (mode.alignment != PanelAlignment.left) {
              expect(secondaryWidth, greaterThan(sideWidths[1]));
            }
          } else {
            expect(
              tester.getSize(panel).height,
              greaterThan(panelRect!.height),
            );
          }
        }

        await choose();
        expect(editor, findsOneWidget);
        if (split) expect(secondEditor, findsOneWidget);
        if (panelRect != null) {
          expect(tester.getRect(panel), panelRect);
          expect(tester.getRect(editor), editorRect);
        }
        expect(focus.hasPrimaryFocus, isTrue);
        expect(
          tester.state<RustTextInputFieldState>(input).editingValue,
          before,
        );

        await choose();
        expect(editor, findsNothing);
        await invoke(switch (mode.name) {
          'right' => 'workbench.action.positionPanelRight',
          'justify' => 'workbench.action.alignPanelCenter',
          _ => 'workbench.action.closePanel',
        });
        expect(editor, findsOneWidget);
        expect(
          tester.state<RustTextInputFieldState>(input).editingValue,
          before,
        );
        if (mode.name == 'left') {
          expect(draft.readAsStringSync(), draftOriginal);
          await invoke('file.save');
          expect(draft.readAsStringSync(), draftText);
        }
        expect(document.readAsBytesSync(), bytes);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );
}

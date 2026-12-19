import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/fs-05/navigation.json',
  ).readAsStringSync()) as Map<String, dynamic>;

  for (final scenario
      in (fixture['cases'] as List).cast<Map<String, dynamic>>()) {
    testWidgets('FS-05 ${scenario['name']}', (tester) async {
      final temp = Directory.systemTemp.createTempSync('alula-fs05-');
      final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
      final paths = <String, String>{};
      for (final file in (fixture['files'] as List).cast<String>()) {
        final path = p.joinAll([workspace.path, ...file.split('/')]);
        File(path)
          ..createSync(recursive: true)
          ..writeAsStringSync(file);
        paths[p.basename(path)] = path;
      }
      final folder = fixture['folder'] as String;
      paths[folder] = p.join(workspace.path, folder);

      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => temp.delete(recursive: true));
      });
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: workspace.path,
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
          sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
          keybindingsStore:
              KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 600));

      const keys = {
        'ArrowDown': LogicalKeyboardKey.arrowDown,
        'ArrowUp': LogicalKeyboardKey.arrowUp,
        'ArrowLeft': LogicalKeyboardKey.arrowLeft,
        'ArrowRight': LogicalKeyboardKey.arrowRight,
        'End': LogicalKeyboardKey.end,
        'Enter': LogicalKeyboardKey.enter,
        'Home': LogicalKeyboardKey.home,
        'Mod': LogicalKeyboardKey.controlLeft,
        'Shift': LogicalKeyboardKey.shiftLeft,
      };
      Finder row(String name) => explorerFileNode(paths[name]!);
      Future<void> waitForWatch(String name, {required bool present}) async {
        for (var attempt = 0; attempt < 60; attempt++) {
          if (row(name).evaluate().isNotEmpty == present) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(row(name), present ? findsOneWidget : findsNothing);
      }

      for (final step
          in (scenario['steps'] as List).cast<Map<String, dynamic>>()) {
        if (step['pause'] case final int delay) {
          await tester.pump(Duration(milliseconds: delay));
          continue;
        }
        if (step['key'] case final String chord) {
          final parts = chord.split('+');
          final modifiers =
              parts.take(parts.length - 1).map((part) => keys[part]!);
          for (final modifier in modifiers) {
            await tester.sendKeyDownEvent(modifier);
          }
          final key = parts.last;
          await tester.sendKeyEvent(
            keys[key] ?? LogicalKeyboardKey(key.codeUnitAt(0)),
            character: key.length == 1 ? key : null,
          );
          for (final modifier in modifiers.toList().reversed) {
            await tester.sendKeyUpEvent(modifier);
          }
        } else if (step['click'] case final String name) {
          final modifier = keys[step['modifier']];
          if (modifier != null) await tester.sendKeyDownEvent(modifier);
          await tester.tap(row(name));
          if (modifier != null) await tester.sendKeyUpEvent(modifier);
        } else if (step['write'] case final String name) {
          final path =
              paths.putIfAbsent(name, () => p.join(workspace.path, name));
          File(path).writeAsStringSync('new');
          await waitForWatch(name, present: true);
        } else if (step['remove'] case final String name) {
          File(paths[name]!).deleteSync();
          await waitForWatch(name, present: false);
        }
        await tester.pump();
        final rows = <String, Semantics>{
          for (final name in paths.keys)
            if (row(name).evaluate().isNotEmpty)
              name: tester.widget<Semantics>(find.descendant(
                of: row(name),
                matching: find.byWidgetPredicate(
                  (widget) =>
                      widget is Semantics && widget.properties.selected != null,
                ),
              )),
        };
        expect(
            rows.entries
                .where((e) => e.value.properties.focused == true)
                .map((e) => e.key),
            step['focus'] == null ? isEmpty : [step['focus']],
            reason: step.toString());
        expect(
            rows.entries
                .where((e) => e.value.properties.selected == true)
                .map((e) => e.key)
                .toList()
              ..sort(),
            step['selection'],
            reason: step.toString());
        expect(rows[folder]!.properties.expanded, step['open'],
            reason: step.toString());
      }
    });
  }
}

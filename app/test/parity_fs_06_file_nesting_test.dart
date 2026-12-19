import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/configuration/configuration_layers.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/explorer_file_nesting.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  test('malformed rules leave usable rules and unmatched files visible', () {
    final nesting = ExplorerFileNesting(
        const ConfigurationLayers(user: {
          'explorer.fileNesting.enabled': true,
          'explorer.fileNesting.patterns': {
            'bad**.json': 'plain.txt',
            'sample.*.json': r'$(capture).txt, invalid.*.*',
            'plain.txt': 42,
            'cycle-a': 'cycle-b',
            'cycle-b': 'cycle-a',
          },
        }),
        caseSensitive: false);
    expect(
      nesting.group([
        'SAMPLE.A.JSON',
        'a.txt',
        'invalid.a.b',
        'plain.txt',
        'bad.json',
        'cycle-a',
        'cycle-b',
        '.env',
      ], 'workspace'),
      {
        'SAMPLE.A.JSON': ['a.txt']
      },
    );
  });

  testWidgets('FS-06 file nesting matches the shared Explorer fixture',
      (tester) async {
    final fixture = jsonDecode(File(
      '../tools/vscode-parity/fixtures/fs-06/file-nesting.json',
    ).readAsStringSync()) as Map<String, dynamic>;
    final temp = Directory.systemTemp.createTempSync('alula-file-nesting-');
    final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
    final settings = File(p.join(temp.path, 'settings.json'));
    final configuration = <String, dynamic>{'explorer.autoReveal': false};
    settings.writeAsStringSync(jsonEncode(configuration));
    String path(String relative) =>
        p.joinAll([workspace.path, ...relative.split('/')]);

    for (final file in (fixture['files'] as List).cast<String>()) {
      File(path(file))
        ..createSync(recursive: true)
        ..writeAsStringSync(file);
    }
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => temp.delete(recursive: true));
    });

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
        sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
        keybindingsStore:
            KeybindingsStore(path: p.join(temp.path, 'keys.json')),
        recentHistoryPath: p.join(temp.path, 'recent.json'),
        onCommandServiceReady: (service) => commands = service,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 600));

    Finder row(String name) =>
        find.byKey(ValueKey('explorer-node:${path(name)}'));
    Finder twistie(String name) =>
        find.byKey(ValueKey('explorer-file-nest:${path(name)}'));
    double indent(String name) {
      final contents = tester.widget<InkWell>(row(name)).child! as Container;
      return (contents.padding! as EdgeInsets).left;
    }

    bool? expanded(String name) => tester
        .widgetList<Semantics>(
          find.descendant(of: row(name), matching: find.byType(Semantics)),
        )
        .map((widget) => widget.properties.expanded)
        .whereType<bool>()
        .firstOrNull;

    final renameField = find.descendant(
      of: find.byKey(const ValueKey('quick-input')),
      matching: find.byType(TextField),
    );
    for (final step
        in (fixture['steps'] as List).cast<Map<String, dynamic>>()) {
      if (step['settings'] case final Map<String, dynamic> change) {
        configuration.addAll(change);
        final contents =
            const JsonEncoder.withIndent('  ').convert(configuration);
        if (!settings.existsSync()) {
          unawaited(commands.execute('workbench.action.openSettingsJson'));
          await tester.pumpAndSettle();
          await tester.enterText(
              find.descendant(
                of: find.byKey(const ValueKey('modal-editor-dialog')),
                matching: find.byKey(const ValueKey('rust-bounded-text-input')),
              ),
              contents);
          await sendDefaultSaveChord(tester);
          await tester.pumpAndSettle();
          expect(jsonDecode(settings.readAsStringSync()), configuration);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          settings.writeAsStringSync(contents);
          await tester.tap(find.byMaterialTooltip('刷新资源管理器'));
        }
      } else if (step['folder'] case final String folder) {
        await tester.tap(row(folder));
      } else if (step['toggle'] case final String name) {
        await tester.tap(twistie(name));
      } else if (step['open'] case final String name) {
        await tester.tap(row(name));
        await tester.pumpAndSettle();
        final editor =
            tester.widget<RustTextInputField>(find.byType(RustTextInputField));
        expect(editor.inputWindow.document.resync().content, name);
        if (name == 'main.ts') {
          final tree = find.byKey(const ValueKey('explorer-tree-focus'));
          tester.widget<Focus>(tree).focusNode!.requestFocus();
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pumpAndSettle();
          expect(expanded(name), isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
          await tester.pumpAndSettle();
          expect(expanded(name), isFalse);
        }
      } else if (step['rename'] case final List names) {
        final [old, next] = names.cast<String>();
        await tester.tap(row(old), buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PopupMenuItem<String>, '重命名…'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(renameField).controller!.text, old);
        await tester.enterText(renameField, next);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(File(path(old)).existsSync(), isFalse);
        expect(File(path(next)).readAsStringSync(), 'main.js');
      }
      await tester.pumpAndSettle();

      for (final name in (step['flat'] as List? ?? const []).cast<String>()) {
        expect(indent(name), indent('unrelated.txt'), reason: '$step');
      }
      for (final MapEntry(:key, :value)
          in (step['groups'] as Map<String, dynamic>? ?? const {}).entries) {
        expect(expanded(key), value, reason: '$step');
      }
      for (final MapEntry(:key, :value)
          in (step['nested'] as Map<String, dynamic>? ?? const {}).entries) {
        final names = (value as List).cast<String>();
        for (final name in names) {
          expect(indent(name), indent(key) + 14, reason: '$step');
          expect(tester.getTopLeft(row(name)).dy,
              greaterThan(tester.getTopLeft(row(key)).dy));
        }
      }
      for (final name in [
        ...(step['missing'] as List? ?? const []),
        ...(step['hidden'] as List? ?? const []),
      ].cast<String>()) {
        expect(row(name), findsNothing, reason: '$step');
      }
    }
  });
}

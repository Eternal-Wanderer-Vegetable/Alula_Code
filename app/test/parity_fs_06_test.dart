import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/local_history.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';
import 'helpers/save_chord.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets('FS-06 compact folders preserve segment targets and expansion',
      (tester) {
    final watches = _NativeDirectoryWatches();
    return IOOverrides.runWithIOOverrides(
      () => _exerciseCompactFolders(tester, watches),
      watches,
    );
  });
}

Future<void> _exerciseCompactFolders(
  WidgetTester tester,
  _NativeDirectoryWatches watches,
) async {
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/fs-06/compact-folders.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final temp = Directory.systemTemp.createTempSync('alula-fs06-');
  final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
  final settings = File(p.join(temp.path, 'settings.json'));
  String path(String relative) =>
      p.joinAll([workspace.path, ...relative.split('/')]);
  for (final name in (fixture['files'] as List).cast<String>()) {
    File(path(name))
      ..createSync(recursive: true)
      ..writeAsStringSync(name);
  }

  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
    await flushLocalHistory(tester, temp);
    await tester.runAsync(() => temp.delete(recursive: true));
  });
  late CommandService commands;
  await tester.pumpWidget(MaterialApp(
    home: WorkbenchPage(
      autoFolder: workspace.path,
      layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
      sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
      keybindingsStore: KeybindingsStore(path: p.join(temp.path, 'keys.json')),
      recentHistoryPath: p.join(temp.path, 'recent.json'),
      onCommandServiceReady: (service) => commands = service,
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));

  const keys = {
    'ArrowLeft': LogicalKeyboardKey.arrowLeft,
    'ArrowRight': LogicalKeyboardKey.arrowRight,
    'Home': LogicalKeyboardKey.home,
    'End': LogicalKeyboardKey.end,
  };
  const segmentPrefix = 'explorer-compact-segment:';
  Finder tree = find.byKey(const ValueKey('explorer-tree-focus'));
  Finder label(String name) =>
      find.descendant(of: tree, matching: find.text(name));
  Finder row(String name) => find.ancestor(
        of: label(name),
        matching: find.byWidgetPredicate((widget) {
          final key = widget.key;
          return widget is InkWell &&
              key is ValueKey<String> &&
              key.value.startsWith('explorer-node:');
        }),
      );
  Finder segments(Finder row) => find.descendant(
        of: row,
        matching: find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> && key.value.startsWith(segmentPrefix);
        }),
      );
  final renameInput = find.descendant(
    of: find.byKey(const ValueKey('quick-input')),
    matching: find.byType(TextField),
  );
  final refresh = find.byMaterialTooltip('刷新资源管理器');

  Future<void> waitUntil(bool Function() ready, String reason) async {
    for (var attempt = 0; attempt < 75; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (ready()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    expect(ready(), isTrue, reason: reason);
  }

  for (final step in (fixture['steps'] as List).cast<Map<String, dynamic>>()) {
    if (step['click'] case final String name) {
      await tester.tap(label(name));
    } else if (step['key'] case final String key) {
      await tester.sendKeyEvent(keys[key]!);
    } else if (step.containsKey('rename') ||
        step.containsKey('renameFocused')) {
      final name = (step['rename'] ?? step['renameFocused']) as String;
      if (step.containsKey('rename')) {
        await tester.tap(label(name), buttons: kSecondaryMouseButton);
      } else {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.f10);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      }
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, '重命名…'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(renameInput).controller!.text, name);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
    } else if (step['compact'] case final bool compact) {
      final jsonc = '''{
          // Explorer preferences
          "explorer.compactFolders": $compact,
        }''';
      if (compact) {
        settings.writeAsStringSync(jsonc);
        await tester.tap(refresh);
      } else {
        unawaited(commands.execute('workbench.action.openSettingsJson'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('modal-editor-dialog')),
            matching: find.byKey(const ValueKey('rust-bounded-text-input')),
          ),
          jsonc,
        );
        await sendDefaultSaveChord(tester);
        await tester.pumpAndSettle();
        expect(settings.readAsStringSync(), jsonc);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
    } else if (step['mkdir'] case final String directory) {
      // Linux discovers and subscribes to each directory asynchronously.
      final parent = p.dirname(path(directory));
      await waitUntil(() => watches.covers(parent), 'Native watch for $parent');
      Directory(path(directory)).createSync();
      await waitUntil(() => segments(row('one')).evaluate().isEmpty,
          'Split the compact row after creating $directory');
    } else if (step['rmdir'] case final String directory) {
      Directory(path(directory)).deleteSync();
      await waitUntil(() => segments(row('one')).evaluate().isNotEmpty,
          'Recombine the compact row after removing $directory');
    } else if (step['refresh'] == true) {
      await tester.tap(refresh);
    }
    await tester.pumpAndSettle();

    if (step['row'] case final List<dynamic> names) {
      final display = row(names.first as String);
      final compactLabels = segments(display).evaluate().map((element) {
        final key = element.widget.key! as ValueKey<String>;
        return p.basename(key.value.substring(segmentPrefix.length));
      });
      expect(compactLabels, names.length > 1 ? names : isEmpty,
          reason: '$step');
      final semantics = find.descendant(
        of: display,
        matching: find.byWidgetPredicate((widget) =>
            widget is Semantics && widget.properties.expanded != null),
      );
      expect(
          tester.widget<Semantics>(semantics).properties.expanded, step['open'],
          reason: '$step');
    }
    if (step['active'] case final String name) {
      final segment = find.ancestor(
        of: label(name),
        matching: segments(row(name)),
      );
      final semantics =
          find.descendant(of: segment, matching: find.byType(Semantics));
      expect(tester.widget<Semantics>(semantics).properties.focused, isTrue,
          reason: '$step');
    }
    for (final name in (step['visible'] as List? ?? []).cast<String>()) {
      expect(label(name), findsOneWidget, reason: '$step');
    }
  }
}

final class _NativeDirectoryWatches extends IOOverrides {
  final _subscriptions = <String, bool>{};

  @override
  Stream<FileSystemEvent> fsWatch(String path, int events, bool recursive) {
    final stream = super.fsWatch(path, events, recursive);
    _subscriptions[path] = recursive;
    return stream;
  }

  bool covers(String directory) => _subscriptions.entries.any(
        (entry) =>
            p.equals(entry.key, directory) ||
            (entry.value && p.isWithin(entry.key, directory)),
      );
}

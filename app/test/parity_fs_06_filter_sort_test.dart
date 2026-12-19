import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets('FS-06 filter and sort the same resources as the pinned Explorer',
      (tester) async {
    // intl4x normally substitutes UTF-16 comparison inside a test zone.
    await runZoned(() => _checkFilterSort(tester),
        zoneValues: {#test.allowFormatting: true});
  },
      variant: TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }));
}

Future<void> _checkFilterSort(WidgetTester tester) async {
  final fixture = jsonDecode(File(
    '../tools/vscode-parity/fixtures/fs-06/filter-sort.json',
  ).readAsStringSync()) as Map<String, dynamic>;
  final temp = Directory.systemTemp.createTempSync('alula-filter-sort-');
  final workspace = Directory(p.join(temp.path, 'workspace'))..createSync();
  String path(String name) => p.joinAll([workspace.path, ...name.split('/')]);
  final settingsFile = File(p.join(temp.path, 'settings.json'));
  final userSettings = <String, dynamic>{};
  final manifest = File(path('parity.code-workspace'))
    ..writeAsStringSync(jsonEncode({
      'folders': [
        for (final name in fixture['folders'] as List) {'path': name}
      ],
      'settings': fixture['workspaceSettings'],
    }));

  final contents = fixture['contents'] as Map<String, dynamic>;
  for (final name in (fixture['files'] as List).cast<String>()) {
    File(path(name))
      ..createSync(recursive: true)
      ..writeAsStringSync(contents[name] as String? ?? name);
  }
  for (final MapEntry(:key, :value)
      in (fixture['modified'] as Map<String, dynamic>).entries) {
    final stamp = DateTime.fromMillisecondsSinceEpoch(
        (1700000000 + (value as int)) * 1000);
    File(path(key)).setLastModifiedSync(stamp);
  }

  tester.view.physicalSize = const Size(1200, 1200);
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
      autoFolder: manifest.path,
      layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
      sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
      keybindingsStore: KeybindingsStore(path: p.join(temp.path, 'keys.json')),
      recentHistoryPath: p.join(temp.path, 'recent.json'),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 600));

  Finder row(String name) => find.byWidgetPredicate((widget) {
        final segments = name.split('/');
        final key = widget.key;
        if (segments.length == 1 && key is ValueKey<String>) {
          return key.value.startsWith('workspace-root:') &&
              nativeTestPath(key.value.substring('workspace-root:'.length)) ==
                  nativeTestPath(path(name));
        }
        if (key is ValueKey<(String, String)>) {
          final (root, file) = key.value;
          return nativeTestPath(root) == nativeTestPath(path(segments.first)) &&
              nativeTestPath(file) == nativeTestPath(path(name));
        }
        return false;
      });
  bool present(String name) => row(name).evaluate().isNotEmpty;
  Iterable<String> names(Map<String, dynamic> step, String key) =>
      (step[key] as List? ?? const []).cast<String>();

  Future<void> waitForWatch(bool Function() ready,
      {void Function()? retry}) async {
    for (var attempt = 0; attempt < 70 && !ready(); attempt++) {
      retry?.call();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  for (final step in (fixture['steps'] as List).cast<Map<String, dynamic>>()) {
    if (step['settings'] case final Map<String, dynamic> change) {
      userSettings.addAll(change);
      settingsFile.writeAsStringSync(jsonEncode(userSettings));
      await tester.tap(find.byMaterialTooltip('刷新资源管理器'));
    }
    if (step['write'] case final Map<String, dynamic> writes) {
      for (final MapEntry(:key, :value) in writes.entries) {
        File(path(key)).writeAsStringSync(value as String);
      }
    }
    if (step['remove'] case final String removed) {
      File(path(removed)).deleteSync();
    }
    if (step['expand'] case final String folder) {
      await tester.tap(row(folder));
    }
    if (step['select'] case final String selected) {
      final modifier = defaultTargetPlatform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.tap(row(selected));
      await tester.sendKeyUpEvent(modifier);
    }
    if (step['open'] case final String name) {
      await tester.tap(row(name));
      await tester.pumpAndSettle();
      final editor =
          tester.widget<RustTextInputField>(find.byType(RustTextInputField));
      expect(editor.inputWindow.document.resync().content, name);
    }
    await tester.pumpAndSettle();

    if (step['expand'] == 'z-root/area') {
      // Recursive watcher startup registers descendants asynchronously on Linux.
      const probeName = 'z-root/area/watch-ready.txt';
      final probe = File(path(probeName));
      await waitForWatch(() => present(probeName),
          retry: () => probe.writeAsStringSync('watch ready'));
      expect(row(probeName), findsOneWidget);
      probe.deleteSync();
      await waitForWatch(() => !present(probeName));
      expect(row(probeName), findsNothing);
    }
    if (step.containsKey('write') || step.containsKey('remove')) {
      await waitForWatch(() =>
          names(step, 'visible').every(present) &&
          !names(step, 'hidden').any(present));
    }
    for (final name in names(step, 'visible')) {
      expect(row(name), findsOneWidget, reason: '$name in $step');
    }
    for (final name in names(step, 'hidden')) {
      expect(row(name), findsNothing, reason: '$step');
    }
    for (final name in [
      ...names(step, 'selected'),
      ...names(step, 'restoredSelection')
    ]) {
      expect(
        find.descendant(
          of: row(name),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected == true,
          ),
        ),
        findsOneWidget,
        reason: '$step',
      );
    }
    final positions = names(step, 'order')
        .map((name) => tester.getTopLeft(row(name)).dy)
        .toList();
    expect(positions, orderedEquals(positions.toList()..sort()),
        reason: '$step');
  }
}

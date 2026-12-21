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
import 'helpers/local_history.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  testWidgets('FS-07 Explorer decorations track file and Git state', (
    tester,
  ) async {
    final fixture = jsonDecode(
      File('../tools/vscode-parity/fixtures/fs-07/decorations.json')
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(
      (fixture['reference'] as Map)['commit'],
      '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e',
    );
    final temp = Directory.systemTemp.createTempSync('alula-fs-07-');
    final root = Directory(p.join(temp.path, 'workspace'))..createSync();
    final file = File(p.join(root.path, 'tracked.txt'))
      ..writeAsStringSync('before');
    final readonlyFile = File(p.join(root.path, 'readonly.txt'))
      ..writeAsStringSync('read only');
    final link = Link(p.join(root.path, 'linked.txt'));
    var linked = false;
    await tester.runAsync(() async {
      if (Platform.isWindows) {
        await Process.run('attrib', ['+R', readonlyFile.path]);
      } else {
        await Process.run('chmod', ['444', readonlyFile.path]);
      }
      try {
        await link.create(file.path);
        linked = true;
      } on FileSystemException {
        // Windows without Developer Mode or link privilege.
      }
    });
    await tester.runAsync(() async {
      final git = await Process.start(
          'git',
          [
            'init',
            '-q',
          ],
          workingDirectory: root.path);
      expect(await git.exitCode, 0);
      await Process.run(
          'git',
          [
            'config',
            'user.email',
            'test@example.com',
          ],
          workingDirectory: root.path);
      await Process.run(
          'git',
          [
            'config',
            'user.name',
            'FS-07 Test',
          ],
          workingDirectory: root.path);
      await Process.run(
          'git',
          [
            'add',
            'tracked.txt',
            'readonly.txt',
          ],
          workingDirectory: root.path);
      if (linked) {
        await Process.run(
            'git',
            [
              'add',
              'linked.txt',
            ],
            workingDirectory: root.path);
      }
      await Process.run(
          'git',
          [
            'commit',
            '-qm',
            'baseline',
          ],
          workingDirectory: root.path);
    });

    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, temp);
      await tester.runAsync(() => temp.delete(recursive: true));
    });

    await tester.pumpWidget(
      MaterialApp(
        home: WorkbenchPage(
          autoFolder: root.path,
          layoutStore: LayoutStore(path: p.join(temp.path, 'layout.json')),
          sessionStore: SessionStore(path: p.join(temp.path, 'session.json')),
          keybindingsStore: KeybindingsStore(
            path: p.join(temp.path, 'keys.json'),
          ),
          recentHistoryPath: p.join(temp.path, 'recent.json'),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));

    Finder row(String name) =>
        find.byKey(ValueKey('explorer-node:${p.join(root.path, name)}'));
    Finder dirty(String name) => find.byKey(
          ValueKey('explorer-dirty-decoration:${p.join(root.path, name)}'),
        );
    Finder scm(String name) => find.byKey(
          ValueKey('explorer-scm-decoration:${p.join(root.path, name)}'),
        );
    Finder readonly(String name) => find.byKey(
          ValueKey('explorer-readonly-decoration:${p.join(root.path, name)}'),
        );
    Finder symlink(String name) => find.byKey(
          ValueKey('explorer-symlink-decoration:${p.join(root.path, name)}'),
        );

    expect(row('tracked.txt'), findsOneWidget);
    expect(dirty('tracked.txt'), findsNothing);
    expect(scm('tracked.txt'), findsNothing);
    expect(readonly('readonly.txt'), findsOneWidget);
    if (linked) expect(symlink('linked.txt'), findsOneWidget);

    await tester.tap(row('tracked.txt'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(RustTextInputField), 'unsaved edit');
    await tester.pump();
    expect(dirty('tracked.txt'), findsOneWidget);

    final untracked = File(p.join(root.path, 'untracked.txt'))
      ..writeAsStringSync('new');
    for (var attempt = 0; attempt < 30; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (row('untracked.txt').evaluate().isNotEmpty &&
          scm('untracked.txt').evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }
    expect(row('untracked.txt'), findsOneWidget);
    expect(scm('untracked.txt'), findsOneWidget);
    expect(tester.widget<Text>(scm('untracked.txt')).data, 'U');

    final modifier = defaultTargetPlatform == TargetPlatform.macOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(modifier);
    await tester.pumpAndSettle();
    expect(dirty('tracked.txt'), findsNothing);

    await tester.runAsync(() async {
      file.writeAsStringSync('external change');
      for (var attempt = 0; attempt < 30; attempt++) {
        final result = await Process.run(
            'git',
            [
              'status',
              '--porcelain',
            ],
            workingDirectory: root.path);
        if ((result.stdout as String).contains('tracked.txt')) return;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    for (var attempt = 0;
        attempt < 30 && scm('tracked.txt').evaluate().isEmpty;
        attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }
    expect(scm('tracked.txt'), findsOneWidget);
    expect(tester.widget<Text>(scm('tracked.txt')).data, 'M');
    final tabMark = find.byWidgetPredicate((w) =>
        w is Text &&
        w.key is ValueKey<String> &&
        (w.key as ValueKey<String>).value.startsWith('tab-scm-decoration-'));
    expect(tabMark, findsOneWidget);
    expect(tester.widget<Text>(tabMark).data, 'M');
    await tester.runAsync(
      () => Process.run(
          'git',
          [
            'restore',
            'tracked.txt',
          ],
          workingDirectory: root.path),
    );
    for (var attempt = 0;
        attempt < 30 && scm('tracked.txt').evaluate().isNotEmpty;
        attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }
    expect(scm('tracked.txt'), findsNothing);
    expect(tabMark, findsNothing);

    await tester.runAsync(() async {
      await Process.run(
          'git',
          [
            'add',
            'untracked.txt',
          ],
          workingDirectory: root.path);
      await Process.run(
          'git',
          [
            'reset',
            '-q',
            'untracked.txt',
          ],
          workingDirectory: root.path);
    });
    untracked.deleteSync();
    await tester.tap(find.byMaterialTooltip('刷新资源管理器'));
    await tester.pumpAndSettle();
    expect(row('untracked.txt'), findsNothing);
    expect(scm('untracked.txt'), findsNothing);

    await tester.runAsync(() async {
      if (Platform.isWindows) {
        await Process.run('attrib', ['-R', readonlyFile.path]);
      } else {
        await Process.run('chmod', ['644', readonlyFile.path]);
      }
    });
    await tester.tap(find.byMaterialTooltip('刷新资源管理器'));
    await tester.pumpAndSettle();
    expect(readonly('readonly.txt'), findsNothing);
  },
      variant: TargetPlatformVariant({
        TargetPlatform.linux,
        TargetPlatform.macOS,
        TargetPlatform.windows,
      }));
}

import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/path_actions.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/fs-08/path-actions.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;

  final nativeFile = Platform.environment['ALULA_FS08_NATIVE_FILE'];
  if (Platform.isWindows && nativeFile != null) {
    test('Windows Shell selects the fixture file', () async {
      expect(File(nativeFile).existsSync(), isTrue);
      expect(
        await WorkbenchPathActions.revealInFileManager(
          nativeFile,
          platform: TargetPlatform.windows,
        ),
        isTrue,
      );
    });
  }

  test(
    'macOS and Linux reveal commands preserve separate path arguments',
    () {
      const path = r'C:\workspace with spaces\notes 🐙.txt';

      final mac = WorkbenchPathActions.revealCommands(
        path,
        platform: TargetPlatform.macOS,
      ).single;
      expect(mac.executable, '/usr/bin/open');
      expect(mac.arguments, ['-R', path]);

      final linux = WorkbenchPathActions.revealCommands(
        '/tmp/workspace with spaces/notes 🐙.txt',
        platform: TargetPlatform.linux,
      );
      expect(linux.first.executable, 'gdbus');
      expect(linux.first.arguments.last, "''");
      expect(
        linux.first.arguments[linux.first.arguments.length - 2],
        "['file:///tmp/workspace%20with%20spaces/notes%20%F0%9F%90%99.txt']",
      );
      expect(linux.last.executable, 'xdg-open');
      expect(linux.last.arguments, ['/tmp/workspace with spaces']);
    },
  );

  testWidgets(
    'Explorer copies and reveals the clicked same-name resource from its owning root',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final temp = Directory.systemTemp.createTempSync('alula-fs-08-paths-');
      expect(
        (fixture['reference'] as Map<String, dynamic>)['commit'],
        '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e',
      );
      final folders = (fixture['workspaceFolders'] as List).cast<String>();
      final paths = (fixture['files'] as List).cast<String>();
      String local(String path) => p.joinAll([temp.path, ...path.split('/')]);
      final first = Directory(local(folders.first))
        ..createSync(recursive: true);
      final second = Directory(local(folders.last))
        ..createSync(recursive: true);
      final firstFile = File(local(paths[0]))
        ..createSync(recursive: true)
        ..writeAsStringSync('left');
      final secondFile = File(local(paths[1]))
        ..createSync(recursive: true)
        ..writeAsStringSync('right');
      final session = SessionStore(path: p.join(temp.path, 'session.json'));
      final layout = LayoutStore(path: p.join(temp.path, 'layout.json'));
      final keys = KeybindingsStore(path: p.join(temp.path, 'keys.json'));
      final clipboardWrites = <String>[];
      String? revealedPath;
      final terminalDirectories = <String>[];
      CommandService? commands;

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboardWrites.add(
              (call.arguments as Map<Object?, Object?>)['text']! as String,
            );
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 100));
        if (temp.existsSync()) await temp.delete(recursive: true);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: WorkbenchPage(
            autoFolder: first.path,
            layoutStore: layout,
            sessionStore: session,
            keybindingsStore: keys,
            useDesktopStartupEditor: true,
            onCommandServiceReady: (service) => commands = service,
            openIntegratedTerminal: ({required cwd, required openGitSession}) async {
              expect(await openGitSession(), isNull);
              terminalDirectories.add(cwd);
            },
            explorerPathRevealer: (path) async {
              revealedPath = path;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final addRoot = commands!.execute('workbench.action.addRootFolder');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        second.path,
      );
      await tester.tap(find.widgetWithText(FilledButton, '添加'));
      await tester.pumpAndSettle();
      await addRoot;

      Future<void> rightClick(String root, String path) async {
        await tester.tap(
          find.byKey(ValueKey((p.normalize(root), p.normalize(path)))),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await tester.pumpAndSettle();
      }

      Future<void> choose(String label) async {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      Future<void> choosePathAction(String label) async {
        await choose('路径操作…');
        await choose(label);
      }

      await rightClick(second.path, secondFile.path);
      await choose('路径操作…');
      expect(find.text('在系统文件管理器中显示'), findsOneWidget);
      await choose('复制路径');
      expect(clipboardWrites.last, secondFile.path);

      await rightClick(second.path, secondFile.path);
      await choosePathAction('复制相对路径');
      expect(
        clipboardWrites.last,
        p.relative(secondFile.path, from: second.path),
      );

      final secondFileRow = find.byKey(
          ValueKey((p.normalize(second.path), p.normalize(secondFile.path))));
      await tester.tap(secondFileRow);
      await tester.pump();
      await tester.tap(secondFileRow);
      await tester.pumpAndSettle();
      await commands!.execute(copyRelativeFilePathCommandId);
      await tester.pumpAndSettle();
      expect(
        clipboardWrites.last,
        p.relative(secondFile.path, from: second.path),
      );

      await rightClick(second.path, secondFile.path);
      await choosePathAction('在系统文件管理器中显示');
      expect(revealedPath, secondFile.path);

      await rightClick(first.path, firstFile.path);
      await choosePathAction('复制路径');
      expect(clipboardWrites.last, firstFile.path);

      await rightClick(second.path, secondFile.path);
      await choosePathAction('在集成终端中打开');
      await tester.tap(
        find.byKey(ValueKey('workspace-root:${first.path}')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await choosePathAction('在集成终端中打开');
      expect(terminalDirectories, [second.path, first.path]);

      expect(firstFile.readAsStringSync(), 'left');
      expect(secondFile.readAsStringSync(), 'right');
    },
  );
}

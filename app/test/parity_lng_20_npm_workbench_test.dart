import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/npm_manifest.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers/material_tooltip.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

const source =
    '{"name":"demo😀",\n"scripts":{"build app":"echo one","test":"echo test"},\n"dependencies":{"sample":""}}';
void main() {
  setUp(mockNativeDragDrop);
  test('manifest UTF-16 positions, invalid input and duplicate scripts', () {
    final text = '\ufeff${source.replaceAll("\n", "\r\n")}';
    final manifest = NpmManifest.parse(text)!;
    expect(manifest.scriptsOffset, text.indexOf('"scripts"'));
    expect(
        manifest.at(text.indexOf('one'))!.start, text.indexOf('"build app"'));
    expect(manifest.at(text.indexOf('sample'))!.group, 'dependencies');
    for (final invalid in [
      '{',
      '[]',
      '{"scripts":{"a":1}}',
      '{"scripts":{"a":"b","a":"c"}}',
      ' ' * (npmManifestLimit + 1)
    ]) {
      expect(NpmManifest.parse(invalid), isNull);
    }
  });
  test('lock precedence and P11 task arguments without executables or network',
      () async {
    final root = Directory.systemTemp.createTempSync('npm-lock-');
    addTearDown(() => root.deleteSync(recursive: true));
    final nested = p.join(root.path, 'apps', 'ui', 'package.json');
    NpmOptions options([Map<String, Object?> settings = const {}]) =>
        NpmOptions((key) => settings[key.substring(4)]);
    expect((await NpmTools.detect(root.path, options())).manager, 'npm');
    for (final (file, pm) in [
      ('bun.lockb', 'bun'),
      ('bun.lock', 'bun'),
      ('yarn.lock', 'yarn'),
      ('shrinkwrap.yaml', 'pnpm'),
      ('pnpm-lock.yaml', 'pnpm'),
      ('package-lock.json', 'npm')
    ]) {
      File(p.join(root.path, file)).createSync();
      final tools = await NpmTools.detect(root.path, options());
      expect(tools.manager, pm);
      expect(tools.multipleLocks, !file.startsWith('bun.'));
      final task = tools.plan(root.path, nested, script: 'build app');
      expect(task.cwd, p.dirname(nested));
      expect(task.argv, [pm, 'run', 'build app']);
      expect(task.definition,
          {'type': 'npm', 'path': 'apps/ui', 'script': 'build app'});
    }
    final tools = await NpmTools.detect(
        root.path,
        options({
          'packageManager': 'yarn',
          'scriptRunner': 'node',
          'runSilent': true
        }));
    expect(tools.plan(root.path, nested).argv, ['yarn', 'install', '--silent']);
    expect(tools.plan(root.path, nested, script: 'a ; b').argv,
        ['node', '--run', 'a ; b']);
    final vp = await NpmTools.detect(
        root.path, options({'scriptRunner': 'vp', 'runSilent': true}));
    expect(vp.plan(root.path, nested, script: 'a', debug: true).argv,
        ['vp', 'run', '--silent', 'a']);
    expect(
        options({
          'scriptExplorerExclude': ['^pre']
        }).hides('pretest'),
        isTrue);
    expect(
        options({'exclude': 'apps/**'}).excludes(p.dirname(nested), root.path),
        isTrue);
    expect(
        await npmManifests(
            root.path, options({'autoDetect': 'off'}), () => true).toList(),
        isEmpty);
    expect(await npmLocalInfo(root.path, nested, '../../bad'), isNull);
    expect(await npmRegistryVersion('../bad'), isNull);
  });
  for (final trusted in [true, false]) {
    testWidgets(
        'multi-root npm commands, dirty scripts and P11 preview trusted=$trusted',
        (tester) async {
      final scratch = Directory.systemTemp.createTempSync('alula-npm-');
      final root = Directory(p.join(scratch.path, '修复😀'))..createSync();
      final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
      File write(Directory parent, String name, String text) =>
          File(p.join(parent.path, name))..writeAsStringSync(text);

      String disk(String text) => '\ufeff${text.replaceAll('\n', '\r\n')}';
      final left = Directory(p.join(root.path, 'left'))..createSync();
      final right = Directory(p.join(root.path, 'right'))..createSync();
      final workspace = write(
          root,
          'npm.code-workspace',
          jsonEncode({
            'folders': [
              {'path': 'right'},
              {'path': 'left'}
            ]
          }));

      final inputFile = write(left, 'package.json', disk(source));
      write(left, 'yarn.lock', '');
      final other =
          write(right, 'package.json', disk(source.replaceFirst('one', 'two')));
      write(right, 'pnpm-lock.yaml', '');
      final modules = Directory(p.join(left.path, 'node_modules', 'sample'))
        ..createSync(recursive: true);
      write(modules, 'package.json',
          '{"name":"sample","version":"1.4.2","description":"local example"}');
      write(profile, 'settings.json',
          '{"npm.fetchOnlinePackageInfo":false,"npm.enableRunFromFolder":true}');
      final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
      await tester.runAsync(() => trust.setTrust(root.path, trusted: trusted));
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await tester.runAsync(() => deleteWatchedFixture(scratch));
      });
      final session = SessionStore(path: p.join(profile.path, 'session.json'))
        ..save({
          'v': 1,
          'workspaceFile': workspace.path,
          'focused': 'editor',
          'workbench.editor.useModal': 'off',
          'groups': [
            {
              'region': 'editor',
              'active': 435001,
              'docs': [
                {'id': 435001, 'path': inputFile.path}
              ],
            },
          ],
        });
      tester.view.physicalSize = const Size(1540, 1120);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late CommandService commands;
      await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
          autoFolder: workspace.path,
          useDesktopStartupEditor: true,
          workspaceTrustStore: trust,
          onCommandServiceReady: (service) => commands = service,
          layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
          sessionStore: session,
          keybindingsStore:
              KeybindingsStore(path: p.join(profile.path, 'keys.json')),
          recentHistoryPath: p.join(profile.path, 'recent.json'),
        ),
      ));

      Future<void> until(bool Function() condition, String reason) async {
        for (var pass = 0; !condition() && pass < 620; pass++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(condition(), isTrue, reason: reason);
      }

      Future<void> execute(String id) async {
        CommandExecutionStatus? status;
        final result = commands.execute(id).then((value) => status = value);
        await until(() => status != null, id);
        expect(await result, CommandExecutionStatus.executed);
        await tester.pumpAndSettle();
      }

      final editor = find.byType(RustTextInputField).first;
      final editable = find
          .descendant(of: editor, matching: find.byType(EditableText))
          .first;
      TextEditingController controller() =>
          tester.widget<EditableText>(editable).controller;
      AlulaDoc document() =>
          tester.widget<RustTextInputField>(editor).inputWindow.document;
      await until(() => editable.evaluate().isNotEmpty, 'open source');
      await until(() => commands.context['npm:showScriptExplorer'] == true,
          'manifest discovery enables the hidden view');
      final tree = find.byKey(const ValueKey('npm-script-tree'));
      final header = find.byKey(const ValueKey('npm-tree-header'));
      Finder node(String path) => find.byKey(ValueKey('npm-node-$path'));
      expect(commands.isVisible('npm.focus'), isTrue);
      expect(tree, findsNothing);
      expect(header, findsNothing);
      await tester.showKeyboard(editable);

      for (final id in [
        'openScript',
        'refresh',
        'packageManager',
        'runScript',
        'runInstall',
        'runSelectedScript',
        'runScriptFromFolder',
        'debugScript',
        'scriptRunner',
        'runScriptFromHover',
        'debugScriptFromHover'
      ]) {
        expect(commands.registry.byId('npm.$id')!.showInPalette, isFalse);
      }
      Future<void> caret(int offset) async {
        await tester.showKeyboard(editable);
        tester.testTextInput.updateEditingValue(controller()
            .value
            .copyWith(selection: TextSelection.collapsed(offset: offset)));
        await tester.pump();
      }

      await caret(source.indexOf('build app') + 2);
      await execute('editor.action.showHover');
      await until(
          () => find.text('调试脚本').evaluate().isNotEmpty, 'script hover');
      await tester.tap(find.text('调试脚本'));
      await tester.pump();
      if (!trusted) {
        await execute('npm.runSelectedScript');
        expect(find.byType(AlertDialog), findsNothing);
        expect(inputFile.readAsBytesSync(), utf8.encode(disk(source)));
        await execute('npm.focus');
        await until(() => find.text('build app').evaluate().length == 2,
            'restricted tree');
        expect(find.byMaterialTooltip('脚本操作'), findsNothing);
        await tester.tap(find.widgetWithText(ListTile, 'echo two'));
        await until(
            () =>
                controller().text.contains('echo two') &&
                controller().selection.extentOffset ==
                    source.indexOf('"build app"'),
            'restricted mode still navigates');
        expect(find.byType(AlertDialog), findsNothing);
        return;
      }
      await until(() => find.textContaining('P11 调试').evaluate().isNotEmpty,
          'debug preview');
      expect(
          find.textContaining('["yarn","run","build app"]', findRichText: true),
          findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '关闭'));
      await tester.pumpAndSettle();
      await caret(source.indexOf('sample') + 2);
      await execute('editor.action.showHover');
      await until(() => find.textContaining('本地版本 1.4.2').evaluate().isNotEmpty,
          'dependency hover');
      expect(find.textContaining('registry.npmjs.org'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await caret(source.lastIndexOf('"'));
      await execute('editor.completion');
      await until(
          () => find.text('^1.4.2').evaluate().isNotEmpty, 'local versions');
      await tester.tap(find.text('^1.4.2'));
      final changed = source.replaceFirst('"sample":""', '"sample":"^1.4.2"');
      String text() => document().readRange(0, maxLenUtf16: 4096).text;
      await until(() => text() == changed,
          'version inserted using document transaction');
      expect(inputFile.readAsBytesSync(), utf8.encode(disk(source)));
      final fromFolder =
          commands.execute('npm.runScriptFromFolder', arguments: [right.uri]);
      await until(() => find.text('echo two').evaluate().isNotEmpty,
          'only the requested folder');
      expect(find.text('echo one'), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, '关闭'));
      await tester.pumpAndSettle();
      expect(await fromFolder, CommandExecutionStatus.executed);
      final request = commands.execute('npm.focus');
      await until(() => find.text('build app').evaluate().length == 2,
          'two workspace roots');
      expect(await request, CommandExecutionStatus.executed);
      expect(tree, findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(tester.getTopLeft(node(left.path)).dy,
          lessThan(tester.getTopLeft(node(right.path)).dy));
      await tester
          .tap(find.descendant(of: header, matching: find.byMaterialTooltip('全部折叠')));
      await tester.pump();
      expect(find.text('build app'), findsNothing);
      expect(node(other.path), findsNothing);
      await execute('npm.focus');
      expect(node(inputFile.path), findsNothing);
      for (final file in [inputFile, other]) {
        await tester.tap(node(file.parent.path));
        await tester.pump();
        expect(node(file.path), findsOneWidget);
        await tester.tap(node(file.path));
        await tester.pump();
      }
      expect(find.text('echo test'), findsNWidgets(2));
      final nested = Directory(p.join(right.path, 'apps', 'ui'))
        ..createSync(recursive: true);
      final hot = write(nested, 'package.json', '{"scripts":{"hot":"echo 3"}}');
      await until(
          () => find.text('echo 3').evaluate().isNotEmpty, 'watch create');
      expect(tester.getTopLeft(node(other.path)).dy,
          lessThan(tester.getTopLeft(node(hot.path)).dy));
      expect(find.text('hot '), findsOneWidget);
      expect(find.text('install '), findsOneWidget);
      hot.writeAsStringSync('{"scripts":{"hot":"echo 44"}}');
      await until(
          () => find.text('echo 44').evaluate().isNotEmpty, 'watch change');
      expect(find.text('echo 3'), findsNothing);
      hot.deleteSync();
      await until(() => node(hot.path).evaluate().isEmpty, 'watch delete');
      await tester.showKeyboard(editable);
      tester.testTextInput.updateEditingValue(controller().value.copyWith(
          text: changed.replaceFirst('echo one', 'dirty script'),
          selection: const TextSelection.collapsed(offset: 0)));
      await tester.pump();
      await until(() => find.text('dirty script').evaluate().isNotEmpty,
          'dirty buffer wins');
      expect(inputFile.readAsBytesSync(), utf8.encode(disk(source)));
      await execute('editor.undo');
      await until(() => find.text('echo one').evaluate().isNotEmpty,
          'undo invalidates tree');
      await execute('npm.refresh');
      final row = find.widgetWithText(ListTile, 'echo two');
      expect(row, findsOneWidget);
      await tester.tap(row);
      await until(
          () =>
              text().contains('echo two') &&
              controller().selection.extentOffset ==
                  source.indexOf('"build app"'),
          'navigate over emoji');
      await tester.pumpAndSettle();
      final run = commands.execute('npm.runSelectedScript');
      await until(() => find.textContaining('P11 任务').evaluate().isNotEmpty,
          'pnpm preview');
      expect(
          find.textContaining('["pnpm","run","build app"]', findRichText: true),
          findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, '关闭'));
      await tester.pumpAndSettle();
      expect(await run, CommandExecutionStatus.executed);
      expect(other.readAsBytesSync(),
          utf8.encode(disk(source.replaceFirst('one', 'two'))));
      write(profile, 'settings.json', '{"npm.autoDetect":"off"}');
      await until(() => find.text('npm.autoDetect 已关闭。').evaluate().isNotEmpty,
          'disabling auto detection invalidates cached packages');
      expect(commands.isVisible('npm.focus'), isTrue);
      write(profile, 'settings.json',
          '{"npm.scriptExplorerExclude":["^test\$"]}');
      await until(() => find.text('build app').evaluate().length == 2,
          'settings restore packages');
      expect(find.text('echo test'), findsNothing);
      other.deleteSync();
      await until(() => find.text('build app').evaluate().length == 1,
          'a single root shows manifests directly');
      expect(node(left.path), findsNothing);
      expect(node(inputFile.path), findsOneWidget);
      final sorted = [
        for (final name in ['z', 'a'])
          write(Directory(p.join(left.path, name))..createSync(),
              'package.json', disk(source)),
      ];
      await until(
          () => sorted.every((file) => node(file.path).evaluate().isNotEmpty),
          'single-root manifests appear');
      expect(tester.getTopLeft(node(sorted.last.path)).dy,
          lessThan(tester.getTopLeft(node(inputFile.path)).dy));
      expect(tester.getTopLeft(node(inputFile.path)).dy,
          lessThan(tester.getTopLeft(node(sorted.first.path)).dy));
      for (final file in sorted) {
        file.deleteSync();
      }
      inputFile.deleteSync();
      await until(() => find.text('未找到脚本。').evaluate().isNotEmpty,
          'removing every manifest clears the tree, ignoring node_modules');
      expect(commands.isVisible('npm.focus'), isTrue);
      expect(tree, findsOneWidget);
      expect(header, findsOneWidget);
    });
  }
}

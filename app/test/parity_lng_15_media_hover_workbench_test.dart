import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workbench/markdown_media_hover.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final native =
      Directory(p.join('..', 'scripts', 'html-language-server', 'node_modules'))
              .existsSync() &&
          File(p.join('native', 'tsserver',
                  Platform.isWindows ? 'node.exe' : 'node'))
              .existsSync();

  testWidgets(
      'Markdown media hover respects href, root, trust and network boundaries',
      (tester) async {
    final scratch =
        Directory.systemTemp.createTempSync('alula-markdown-hover-');
    final root = Directory(p.join(scratch.path, 'site'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final input = File(p.join(root.path, 'fixture.md'));
    const source = '🌟 ![alt](<./local logo.svg> "title")\n'
        '[video](./demo.mp4)\n![missing](gone.png)\n'
        '![remote](https://example.invalid/remote.png)\n'
        '![outside](../outside.svg)\n[notes](notes.md)\n';
    const svg =
        '<svg xmlns="http://www.w3.org/2000/svg" width="16" height="6"><rect width="16" height="6" fill="red"/></svg>';
    File(p.join(root.path, 'local logo.svg')).writeAsStringSync(svg);
    File(p.join(scratch.path, 'outside.svg')).writeAsStringSync(svg);
    File(p.join(root.path, 'demo.mp4')).writeAsStringSync('not a movie');
    final disk = utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}');
    input.writeAsBytesSync(disk);
    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'editor.hover.enabled': 'off',
      'markdown.suggest.paths.enabled': false,
    }));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(root.path, trusted: true));
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'workspace': root.path,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 440001,
            'docs': [
              {'id': 440001, 'path': input.path},
            ],
          }
        ],
      });

    tester.view.physicalSize = const Size(1560, 1120);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });

    late CommandService commands;
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: root.path,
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

    Future<void> until(bool Function() predicate, String description) async {
      for (var count = 0; count < 400 && !predicate(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(predicate(), isTrue, reason: description);
    }

    Future<void> execute(String command) async {
      CommandExecutionStatus? result;
      final requested =
          commands.execute(command).then((value) => result = value);
      await until(() => result != null, command);
      expect(await requested, CommandExecutionStatus.executed);
    }

    final fields = find.byType(RustTextInputField);
    final edit = find
        .descendant(of: fields.first, matching: find.byType(EditableText))
        .first;
    AlulaDoc document() =>
        tester.widget<RustTextInputField>(fields.first).inputWindow.document;
    TextEditingController controller() =>
        tester.widget<EditableText>(edit).controller;
    String text() => document().resync().content;

    final core = AlulaCore.load();
    await until(
        () =>
            fields.evaluate().isNotEmpty &&
            core.lsp.completionProvider(document().id).supported,
        'Markdown service attached');
    final popup = find.byKey(const ValueKey('editor-hover-popup'));
    final unavailable =
        find.byKey(const ValueKey('markdown-media-unavailable'));
    final image = find.descendant(of: popup, matching: find.byType(SvgPicture));
    Future<void> show(String part) async {
      if (popup.evaluate().isNotEmpty) {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pump();
      }
      await tester.showKeyboard(edit);
      final at = text().indexOf(part);
      expect(at, greaterThanOrEqualTo(0));
      tester.testTextInput.updateEditingValue(controller()
          .value
          .copyWith(selection: TextSelection.collapsed(offset: at + 1)));
      await tester.pump();
      await execute('editor.action.showHover');
    }

    await show('logo.svg');
    await until(() => image.evaluate().isNotEmpty,
        'explicit hover works when automatic hovers are off');
    expect(find.descendant(of: popup, matching: find.text('local logo.svg')),
        findsOneWidget);
    await show('demo.mp4');
    await until(() => unavailable.evaluate().isNotEmpty,
        'invalid video cannot start a player');
    expect(find.byKey(const ValueKey('markdown-video-hover')), findsOneWidget);
    await show('remote.png');
    await until(() => find.text('不自动加载远程媒体').evaluate().isNotEmpty,
        'no external preview');
    for (final name in ['gone.png', 'outside.svg']) {
      await show(name);
      await until(() => unavailable.evaluate().isNotEmpty, name);
      expect(image, findsNothing);
    }
    for (final part in ['title', 'notes.md', 'alt']) {
      await show(part);
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 45));
      expect(popup, findsNothing);
    }
    expect(input.readAsBytesSync(), disk);
  }, skip: !native);

  testWidgets('untrusted media descriptor does not open a local asset',
      (tester) async {
    const target = 'file:///tmp/test.png';
    const content =
        HoverContent(HoverFormat.markdown, '[![]($target|width=300)]($target)');
    final child = markdownMediaHover(const [content],
        roots: ['/tmp'], canRead: () => false);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
    expect(find.text('未受信任的工作区不加载媒体'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });
}

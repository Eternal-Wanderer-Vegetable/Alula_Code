import 'dart:async';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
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

  testWidgets('stylesheet navigation uses native ranges and rename is atomic',
      (tester) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng13-nav-');
    final root = Directory(p.join(scratch.path, 'workspace'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    const css = ':root { --ink: red; --occupied: blue; }\n'
        '/*😀*/.card { color: var(--ink); }\n'
        '.card:hover { color: var(--missing); }\n';
    const scss = '@use "./palette";\n' r'.card { color: palette.$tone; }' '\n';
    const palette = r'$tone: red;' '\n';
    const less = '@ink: red;\n'
        '/*😀*/.outer { @ink: blue; @taken: blue; color: @ink; }\n'
        '.second { color: @ink; }\n';
    File write(String name, String value) =>
        File(p.join(root.path, name))..writeAsStringSync(value);
    final cssFile =
        write('fixture.css', '\ufeff${css.replaceAll('\n', '\r\n')}');
    final scssFile = write('main.scss', scss);
    final lessFile =
        write('scope.less', '\ufeff${less.replaceAll('\n', '\r\n')}');
    final lessDisk = lessFile.readAsBytesSync();
    write('_palette.scss', palette);
    final disk = cssFile.readAsBytesSync();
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
            'active': 442001,
            'docs': [
              {'id': 442001, 'path': cssFile.path}
            ],
          }
        ],
      });

    tester.view.physicalSize = const Size(1520, 1080);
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

    Future<void> until(bool Function() condition, String reason) async {
      for (var count = 0; count < 400 && !condition(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 14)));
        await tester.pump(const Duration(milliseconds: 18));
      }
      expect(condition(), isTrue, reason: reason);
    }

    Future<void> execute(String id) async {
      CommandExecutionStatus? result;
      final command = commands.execute(id).then((value) => result = value);
      await until(() => result != null, id);
      expect(await command, CommandExecutionStatus.executed);
    }

    final fields = find.byType(RustTextInputField);
    final input = find
        .descendant(of: fields.first, matching: find.byType(EditableText))
        .first;
    TextEditingController controller() =>
        tester.widget<EditableText>(input).controller;
    AlulaDoc activeDoc() =>
        tester.widget<RustTextInputField>(fields.first).inputWindow.document;
    String text() => activeDoc().resync().content;
    final core = AlulaCore.load();
    await until(
        () =>
            fields.evaluate().isNotEmpty &&
            core.lsp.hasRenameProvider(activeDoc().id),
        'the stylesheet service advertises the native rename provider');
    expect(text(), css);
    final declaration = css.indexOf('--ink');
    final usage = css.indexOf('--ink', declaration + 1);
    Future<void> caret(int offset) async {
      await tester.showKeyboard(input);
      tester.testTextInput.updateEditingValue(controller()
          .value
          .copyWith(selection: TextSelection.collapsed(offset: offset)));
      await tester.pump();
    }

    await caret(usage + 3);
    await execute('editor.action.revealDefinition');
    await until(() => controller().selection.start == declaration,
        'definition navigates to the CSS custom property declaration');
    expect(
        controller().selection, TextSelection.collapsed(offset: declaration));

    final peek = find.byKey(const ValueKey('references-peek'));
    Finder count(int value) =>
        find.descendant(of: peek, matching: find.text('引用 ($value)'));
    await caret(usage + 3);
    await execute('editor.action.referenceSearch.trigger');
    await until(() => count(2).evaluate().isNotEmpty,
        'reference list includes both native ranges');
    await execute('closeReferenceSearch');
    await until(() => peek.evaluate().isEmpty, 'reference list closed');
    await caret(usage + 3);
    await execute('editor.action.peekReferencesWithoutDeclaration');
    await until(() => count(1).evaluate().isNotEmpty,
        'uses-only omits the declaration');
    await execute('closeReferenceSearch');
    await until(() => peek.evaluate().isEmpty, 'uses-only list closed');

    final quick = find.byKey(const ValueKey('quick-input'));
    final name = find.descendant(of: quick, matching: find.byType(TextField));
    final preview =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-dialog'));
    final apply =
        find.byKey(const ValueKey('workbench-bulk-edit-preview-apply'));
    Future<void> startRename(int offset) async {
      await caret(offset);
      unawaited(commands.execute('editor.action.rename'));
    }

    Future<void> submitRename(String replacement,
        {int? offset, String original = '--ink'}) async {
      await startRename(offset ?? usage + 3);
      await until(
          () => name.evaluate().isNotEmpty, 'provider returned a rename range');
      expect(tester.widget<TextField>(name).controller!.text, original);
      await tester.enterText(name, replacement);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await until(() => quick.evaluate().isEmpty, 'rename input closed');
    }

    await startRename(css.indexOf('--missing') + 3);
    await until(() => find.textContaining('拒绝在当前位置改名').evaluate().isNotEmpty,
        'an unresolved property produces the empty rename state');
    expect(quick, findsNothing);

    await submitRename('--occupied');
    await until(() => find.textContaining('未返回改名变更').evaluate().isNotEmpty,
        'conflicting rename returns no workspace edit');
    expect(preview, findsNothing);
    expect(text(), css);
    expect(cssFile.readAsBytesSync(), disk);

    await submitRename('--tone');
    await until(() => preview.evaluate().isNotEmpty,
        'native edits enter the bulk preview');
    expect(find.text('已选择 2 / 2 项'), findsOneWidget);
    await tester.tap(apply);
    await until(
        () =>
            preview.evaluate().isEmpty &&
            text() == css.replaceAll('--ink', '--tone'),
        'both native occurrences update in one transaction');
    expect(cssFile.readAsBytesSync(), disk);
    await execute('editor.undo');
    await until(() => text() == css, 'one undo restores both CSS edits');

    final lessTab = find.text(p.basename(lessFile.path)).hitTestable();
    await until(() => lessTab.evaluate().isNotEmpty, 'LESS file listed');
    await tester.tap(lessTab.first);
    await until(
        () => text() == less && core.lsp.hasRenameProvider(activeDoc().id),
        'LESS is attached');
    final local = less.indexOf('color: @ink') + 9;
    final version = activeDoc().version;
    await submitRename('@taken', offset: local, original: '@ink');
    await until(() => find.textContaining('同一作用域').evaluate().isNotEmpty,
        'collision leaves a name conflict hint');
    expect(preview, findsNothing);
    expect(text(), less);
    expect(activeDoc().version, version);
    expect(lessFile.readAsBytesSync(), lessDisk);

    await submitRename('@local', offset: local, original: '@ink');
    await until(
        () => preview.evaluate().isNotEmpty, 'only inner edits preview');
    expect(find.text('已选择 2 / 2 项'), findsOneWidget);
    await tester.tap(apply);
    final expected = less
        .replaceFirst('@ink: blue', '@local: blue')
        .replaceFirst('color: @ink', 'color: @local');
    await until(
        () => text() == expected, 'outer declaration and use unchanged');
    await execute('editor.undo');
    await until(() => text() == less, 'restore both local occurrences');
    expect(lessFile.readAsBytesSync(), lessDisk);

    final tab = find.text(p.basename(scssFile.path)).hitTestable();
    await until(() => tab.evaluate().isNotEmpty, 'SCSS source is in Explorer');
    await tester.tap(tab.first);
    await until(
        () => text() == scss && core.lsp.hasRenameProvider(activeDoc().id),
        'SCSS is attached to the existing stylesheet service');
    await caret(scss.indexOf('./palette') + 3);
    await execute('editor.action.openLink');
    await until(() => text() == palette,
        'native SCSS link opens the underscored partial');
  }, skip: !native);
}

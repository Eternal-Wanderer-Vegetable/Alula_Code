import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

enum _Mode { linked, close, format, disabled }

void main() {
  setUp(mockNativeDragDrop);
  final native = Directory(p.join(
        '..',
        'scripts',
        'html-language-server',
        'node_modules',
      )).existsSync() &&
      File(p.join(
        'native',
        'tsserver',
        Platform.isWindows ? 'node.exe' : 'node',
      )).existsSync();
  final variants = ValueVariant(_Mode.values.toSet());

  testWidgets(
      'native HTML pair editing, close tags, and formatting respect editor state',
      (tester) async {
    final mode = variants.currentValue!;
    const nested =
        '😀<card>\n  <card>inside</card>\n</card>\n<br>\n<!-- <card> -->\n';
    const before = '<aside>before</aside>\n';
    const block =
        '<section id="x"\n title="y"><!--keep--><p>value</p></section>\n';
    const after = '<footer>after</footer>\n';
    const formatted =
        '<section id="x"\n         title="y"><!--keep-->\n  <p>value</p>\n</section>';
    final source = switch (mode) {
      _Mode.linked => nested,
      _Mode.close => '😀<section',
      _Mode.format => before + block + after,
      _Mode.disabled => '<div>body</div>\n<aside',
    };
    final scratch = Directory.systemTemp.createTempSync('alula-htmledit-');
    final root = Directory(p.join(scratch.path, 'root'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final input = File(p.join(root.path, 'fixture.html'))
      ..writeAsStringSync('\ufeff${source.replaceAll('\n', '\r\n')}');
    File(p.join(profile.path, 'settings.json')).writeAsStringSync(jsonEncode({
      'editor.linkedEditing': mode == _Mode.linked,
      'html.autoClosingTags': mode != _Mode.disabled,
      'html.format.enable': mode != _Mode.disabled,
      'html.format.wrapAttributes': 'force-aligned',
      'html.format.extraLiners': '',
      'editor.quickSuggestions': false,
      'editor.tabSize': 2,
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
            'active': 439001,
            'docs': [
              {'id': 439001, 'path': input.path}
            ],
          },
        ],
      });

    tester.view.physicalSize = const Size(1500, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var clipboard = '';
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      return call.method == 'Clipboard.getData' ? {'text': clipboard} : null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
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
      for (var count = 0; count < 300 && !predicate(); count++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 12)));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(predicate(), isTrue, reason: description);
    }

    Future<CommandExecutionStatus> execute(String command) async {
      CommandExecutionStatus? result;
      final request = commands.execute(command).then((value) => result = value);
      await until(() => result != null, command);
      return request;
    }

    final fields = find.byType(RustTextInputField);
    final editable = find
        .descendant(of: fields.first, matching: find.byType(EditableText))
        .first;
    RustTextInputField field() =>
        tester.widget<RustTextInputField>(fields.first);
    TextEditingController controller() =>
        tester.widget<EditableText>(editable).controller;
    AlulaDoc document() => field().inputWindow.document;
    String text() => document().resync().content;
    final core = AlulaCore.load();
    await until(
      () =>
          fields.evaluate().isNotEmpty &&
          core.lsp.completionProvider(document().id).supported,
      'the real HTML service is attached',
    );
    expect(text(), source);
    await tester.showKeyboard(editable);

    Future<void> select(int start, [int? end]) async {
      await tester.showKeyboard(editable);
      tester.testTextInput.updateEditingValue(controller().value.copyWith(
            selection:
                TextSelection(baseOffset: start, extentOffset: end ?? start),
          ));
      await tester.pump();
    }

    Future<void> type(String inserted) async {
      final prior = controller().value;
      final range = prior.selection;
      tester.testTextInput.updateEditingValue(TextEditingValue(
        text: prior.text.replaceRange(range.start, range.end, inserted),
        selection:
            TextSelection.collapsed(offset: range.start + inserted.length),
      ));
      await tester.pump();
    }

    final linkedColor = WorkbenchColors.of(tester.element(fields.first))[
        'editor.linkedEditingBackground'];
    expect(linkedColor, isNotNull);
    List<(int, int)> ranges() => field()
        .rangeDecorations
        .where((range) =>
            range.documentVersion == document().version &&
            range.backgroundColor == linkedColor)
        .map((range) => (range.startUtf16, range.endUtf16))
        .toList();
    Future<void> paste(String value) async {
      clipboard = value;
      expect(await execute('editor.action.clipboardPasteAction'),
          CommandExecutionStatus.executed);
    }

    switch (mode) {
      case _Mode.linked:
        final inner = nested.indexOf('card>inside');
        final mirror = nested.indexOf('card>\n</card>');
        await select(inner + 2);
        await until(
            () =>
                ranges().contains((inner, inner + 4)) &&
                ranges().contains((mirror, mirror + 4)),
            'the inner same-name pair is decorated');
        expect(
            field().rangeDecorations.where((range) =>
                range.startUtf16 == inner && range.endUtf16 == inner + 4),
            hasLength(1),
            reason: 'linked and semantic backgrounds do not stack');
        await type('x');
        const changed =
            '😀<card>\n  <caxrd>inside</caxrd>\n</card>\n<br>\n<!-- <card> -->\n';
        expect(text(), changed);
        expect(controller().text, changed);
        expect(controller().selection.extentOffset, inner + 3);
        await select(inner, inner + 'caxrd'.length);
        await until(() => ranges().contains((inner, inner + 5)),
            'the edited pair retains its range');
        await paste('section');
        const pasted =
            '😀<card>\n  <section>inside</section>\n</card>\n<br>\n<!-- <card> -->\n';
        expect(text(), pasted);
        expect(controller().selection.extentOffset, inner + 'section'.length);
        expect(await execute('editor.undo'), CommandExecutionStatus.executed);
        await until(
            () => text() == changed, 'one undo restores both edited tags');
        await select(changed.indexOf('inside') + 3);
        await until(
            () => ranges().isEmpty, 'leaving a range dismisses linked editing');
        await paste('!');
        expect(text(), changed.replaceFirst('inside', 'ins!ide'));
      case _Mode.close:
        await select(source.length);
        await type('>');
        await until(() => text() == '😀<section></section>',
            'real service inserts the closing tag');
        expect(controller().selection.extentOffset, '😀<section>'.length);
        expect(await execute('editor.undo'), CommandExecutionStatus.executed);
        await until(() => text() == source,
            'a single undo reverts the opener and its close');
        await select(source.length);
        await type('>');
        await type('!');
        await tester.pump(const Duration(milliseconds: 260));
        expect(text(), '😀<section>!');
        await paste('<aside>');
        await until(() => text() == '😀<section>!<aside></aside>',
            'single-line paste can close a tag');
        await select(text().length);
        await paste('\n<footer>\n');
        await tester.pump(const Duration(milliseconds: 260));
        expect(text(), '😀<section>!<aside></aside>\n<footer>\n');
      case _Mode.format:
        await select(before.length, before.length + block.length);
        expect(await execute('editor.action.formatSelection'),
            CommandExecutionStatus.executed);
        await until(() => text() == '$before$formatted\n$after',
            'selected multiline attributes are formatted without changing either neighbor');
        expect(controller().selection.start, before.length);
        expect(
            controller().selection.end, before.length + formatted.length + 1);
        expect(await execute('editor.undo'), CommandExecutionStatus.executed);
        await until(
            () => text() == source, 'undo restores original range and text');
        expect(await execute('editor.action.formatDocument'),
            CommandExecutionStatus.executed);
        await until(() => text() == '$before$formatted\n${after.trimRight()}',
            'whole-document formatting applies the native formatter');
      case _Mode.disabled:
        await select(2);
        await tester.pump(const Duration(milliseconds: 200));
        expect(ranges(), isEmpty);
        await type('x');
        expect(text(), '<dxiv>body</div>\n<aside');
        await select(text().length);
        await type('>');
        await tester.pump(const Duration(milliseconds: 260));
        expect(text(), '<dxiv>body</div>\n<aside>');
        expect(commands.context['editorHasDocumentFormattingProvider'],
            isNot(true));
        expect(await execute('editor.action.formatDocument'),
            CommandExecutionStatus.executed);
        expect(text(), '<dxiv>body</div>\n<aside>');
    }

    expect(input.readAsBytesSync(),
        utf8.encode('\ufeff${source.replaceAll('\n', '\r\n')}'));
    expect(await execute(saveFileCommandId), CommandExecutionStatus.executed);
    // A file with no original line break has no CRLF preference to retain.
    final eol = source.contains('\n') ? '\r\n' : '\n';
    final savedBytes = utf8.encode('\ufeff${text().replaceAll('\n', eol)}');
    await until(
        () => base64Encode(input.readAsBytesSync()) == base64Encode(savedBytes),
        'explicit save preserves the BOM and detected line endings');
    await tester.pumpWidget(const SizedBox.shrink());
    // The highlight poll may still be pending after the server becomes idle.
    await tester.pump(const Duration(milliseconds: 20));
    await until(
        () => core.lsp.workspaceStatus(root.path, html: true).state == 'idle',
        'pending editing requests and the HTML process are released');
  }, variant: variants, skip: !native);
}

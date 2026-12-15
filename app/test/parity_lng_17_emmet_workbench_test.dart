import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/editor_suggest.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:alula_app/workbench/workspace_trust.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);
  final node = File(p.join(
    'native',
    'tsserver',
    Platform.isWindows ? 'node.exe' : 'node',
  )).existsSync();
  final helper = Directory(p.join(
    '..',
    'scripts',
    'html-language-server',
    'node_modules',
    '@vscode',
    'emmet-helper',
  )).existsSync();
  final runtime = node && helper;

  const actions = 'editor.emmet.action.';
  const input = ValueKey('emmet-tag-input');
  const preview = ValueKey('emmet-wrap-preview');
  const windows = TargetPlatformVariant({TargetPlatform.windows});

  testWidgets(
      'LNG-17 directional balance restores exact ranges and resets on movement',
      (tester) async {
    const source = '<div> <div a="">😀text</div> <br/> </div>\n';
    final fixture =
        await _Fixture.open(tester, filename: 'balance.html', text: source);
    final first = source.indexOf('<div a');
    final last = source.indexOf('</div>');
    final inner = source.indexOf('😀');
    await fixture.caret(last + 2);
    final before = fixture.document.version;
    Future<void> step(String mode, int anchor, int active) async {
      await fixture.execute(actions + mode);
      expect(fixture.selection.baseOffset, anchor, reason: mode);
      expect(fixture.selection.extentOffset, active, reason: mode);
      expect(fixture.document.version, before);
    }

    await step('matchTag', first + 1, first + 1);
    await step('matchTag', last + 2, last + 2);
    await step('balanceOut', last + 6, first);
    await step('balanceOut', 5, source.lastIndexOf('</div>'));
    await step('balanceIn', last + 6, first);
    await step('balanceIn', last + 2, last + 2);
    await fixture.caret(inner + 2);
    await step('balanceOut', inner, last);
    await fixture.caret(first + 2);
    await step('balanceIn', inner, last);
    await fixture.caret(source.indexOf('br'));
    await step('matchTag', source.indexOf('br'), source.indexOf('br'));
    expect(await fixture.commands.execute('editor.undo'),
        CommandExecutionStatus.disabled);
    expect(fixture.text, source);
    expect(fixture.document.version, before);
    await fixture.caret(first);
    await step(
        'nextEditPoint', source.indexOf('""') + 1, source.indexOf('""') + 1);
    await step(
        'prevEditPoint', source.indexOf('""') + 1, source.indexOf('""') + 1);
    final value = tester.widget<EditableText>(fixture.input).controller.value;
    final at = value.selection.extentOffset;
    tester.testTextInput.updateEditingValue(value.copyWith(
      text: value.text.replaceRange(at, at, 'X'),
      selection: TextSelection.collapsed(offset: at + 1),
    ));
    await fixture.until(() => fixture.text == source.replaceFirst('""', '"X"'),
        'edit at target');
    await fixture.execute('editor.undo');
    await fixture.until(
        () => fixture.text == source, 'only insertion is undone');
  }, skip: !runtime, variant: windows);

  testWidgets(
      'LNG-17 CSS items traverse selector, property, value and words both ways',
      (tester) async {
    const source = '.box { margin: 2px 4px; }\n';
    final fixture =
        await _Fixture.open(tester, filename: 'items.css', text: source);
    await fixture.caret(0);
    final before = fixture.document.version;
    const items = ['.box', 'margin: 2px 4px;', '2px 4px', '2px', '4px'];
    for (final direction in ['selectNextItem', 'selectPrevItem']) {
      final forward = direction == 'selectNextItem';
      if (!forward) await fixture.caret(source.length);
      for (final expected in forward ? items : items.reversed) {
        await fixture.execute(actions + direction);
        expect(fixture.selection.textInside(source), expected);
      }
      expect(fixture.document.version, before);
      expect(fixture.text, source);
    }
  }, skip: !runtime, variant: windows);

  testWidgets(
      'LNG-17 tag edits are atomic across carets, cancellation and undo',
      (tester) async {
    const original = '<p>👩‍💻</p>\n<p>é</p>\n';
    final fixture =
        await _Fixture.open(tester, filename: '多行.html', text: original);
    Future<void> prepare() async {
      await fixture.caret(2);
      await fixture.execute('editor.addCursorBelow');
    }

    Future<void> verify(String expected) async {
      await fixture.until(() => fixture.text == expected, 'both nodes updated');
      await fixture.execute('editor.undo');
      await fixture.until(() => fixture.text == original, 'single undo');
    }

    await prepare();
    final before = fixture.selection;
    final pending = fixture.commands.execute('${actions}updateTag');
    await fixture.until(
        () => find.byKey(input).evaluate().isNotEmpty, 'prompt');
    expect(tester.widget<TextField>(find.byKey(input)).controller!.text, 'p');
    await tester.enterText(find.byKey(input), 'section');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(await pending, CommandExecutionStatus.executed);
    expect(fixture.text, original);
    expect(fixture.selection, before);
    final rename = fixture.commands.execute('${actions}updateTag');
    await fixture.until(
        () => find.byKey(input).evaluate().isNotEmpty, 'rename again');
    await tester.enterText(find.byKey(input), 'b');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await fixture.until(() => fixture.text != original, 'applied rename');
    expect(await rename, CommandExecutionStatus.executed);
    await verify('<b>👩‍💻</b>\n<b>é</b>\n');
    for (final entry in const {
      'removeTag': '👩‍💻\né\n',
      'splitJoinTag': '<p/>\n<p/>\n',
      'toggleComment': '<!-- <p>👩‍💻</p> -->\n<!-- <p>é</p> -->\n',
    }.entries) {
      await prepare();
      await fixture.execute(actions + entry.key);
      await verify(entry.value);
    }
  }, skip: !runtime, variant: windows);

  test(
      'native edits win exact ties while distinct Emmet snippets use normal ranking',
      () {
    SuggestCandidate candidate(
            String label, String source, String text, int kind) =>
        SuggestCandidate(
            label: label,
            source: source,
            insertText: text,
            isSnippet: true,
            kind: kind,
            metadata: {
              'textEdit': {
                'newText': text,
                'range': {
                  'start': {'line': 0, 'character': 0},
                  'end': {'line': 0, 'character': 1}
                },
              }
            });
    for (final label in ['div', 'margin', 'padding', 'border']) {
      final native = candidate(label, 'LSP', 'original', 10);
      final duplicate = candidate(label, 'Emmet', 'original', 15);
      final emmet = candidate(label, 'Emmet', 'expanded', 15);
      final merged = mergeEmmetSuggestions([native], [duplicate, emmet, emmet]);
      for (final order in ['top', 'bottom', 'none']) {
        final options = SuggestOptions.fromConfiguration(
            (key) => key == 'editor.snippetSuggestions' ? order : null);
        final rows =
            rankSuggestions(merged, label, options, selectInitial: true);
        expect(
            rows.items,
            switch (order) {
              'top' => [emmet, native],
              'bottom' => [native, emmet],
              _ => [native],
            });
      }
      expect(mergeEmmetSuggestions([native], []), [native]);
    }
  });

  testWidgets('LNG-17 all six number commands preserve the unit and undo once',
      (tester) async {
    const original = '/* 😀 */ .a { left: -1.5rem; }';
    final fixture =
        await _Fixture.open(tester, filename: 'test.scss', text: original);
    for (final entry in const {
      'incrementNumberByOneTenth': '-1.4',
      'incrementNumberByOne': '-0.5',
      'incrementNumberByTen': '8.5',
      'decrementNumberByOneTenth': '-1.6',
      'decrementNumberByOne': '-2.5',
      'decrementNumberByTen': '-11.5',
    }.entries) {
      await fixture.caret(original.indexOf('1.5'));
      await fixture.execute(actions + entry.key);
      expect(fixture.text, original.replaceFirst('-1.5', entry.value));
      await fixture.execute('editor.undo');
      expect(fixture.text, original);
    }
  }, skip: !runtime, variant: windows);

  testWidgets(
      'LNG-17 math, CSS and image commands use versioned undoable edits',
      (tester) async {
    const original = '😀\n<style>.a{-webkit-flex: 0;flex: 4}</style>\n'
        '<img src="图@2x.svg"> <img src="missing.png"> -1.5*3px';
    final fixture =
        await _Fixture.open(tester, filename: '工具.html', text: original);
    File(p.join(fixture.workspace.path, '图@2x.svg'))
        .writeAsStringSync('<svg width="32" height="13"></svg>');
    final publicActions = fixture.commands.all
        .where((c) => c.id.startsWith(actions) && c.showInPalette);
    // The editor contributes expandAbbreviation in addition to the extension manifest.
    expect(
        publicActions.map((c) => c.id.substring(actions.length)),
        unorderedEquals([
          'expandAbbreviation',
          'wrapWithAbbreviation',
          'removeTag',
          'updateTag',
          'matchTag',
          'balanceIn',
          'balanceOut',
          'prevEditPoint',
          'nextEditPoint',
          'mergeLines',
          'selectPrevItem',
          'selectNextItem',
          'splitJoinTag',
          'toggleComment',
          'evaluateMathExpression',
          'updateImageSize',
          'incrementNumberByOneTenth',
          'incrementNumberByOne',
          'incrementNumberByTen',
          'decrementNumberByOneTenth',
          'decrementNumberByOne',
          'decrementNumberByTen',
          'reflectCSSValue',
        ]));
    for (final command
        in publicActions.where((c) => !c.id.endsWith('expandAbbreviation'))) {
      expect(command.when, 'editorActive && !editorReadonly',
          reason: command.id);
    }
    expect(fixture.commands.byId('emmet.expandAbbreviation')!.showInPalette,
        isFalse);
    expect(
        fixture.commands
            .byId('workbench.action.showEmmetCommands')!
            .showInPalette,
        isTrue);
    Future<void> verify(
        String mode, String anchor, String before, String after) async {
      await fixture.caret(original.indexOf(anchor));
      await fixture.execute(actions + mode);
      expect(fixture.text, original.replaceFirst(before, after));
      await fixture.execute('editor.undo');
      expect(fixture.text, original);
    }

    await verify('evaluateMathExpression', 'px', '-1.5*3', '-4.5');
    await verify('reflectCSSValue', '4}', 'flex: 0', 'flex: 4');
    await verify('updateImageSize', '图', 'svg"', 'svg" width="16" height="6"');
    await fixture.caret(original.indexOf('missing'));
    await fixture.execute('${actions}updateImageSize');
    expect(fixture.text, original);
    await fixture.execute('workbench.action.showEmmetCommands');
    await tester.pumpAndSettle();
    final filter = find.descendant(
        of: find.byKey(const ValueKey('quick-input')),
        matching: find.byType(TextField));
    expect(
        tester.widget<TextField>(filter).controller!.text, contains('Emmet'));
    await tester.enterText(filter, 'Emmet: 计算数学表达式');
    await tester.pumpAndSettle();
    expect(find.text('Emmet: 计算数学表达式'), findsWidgets);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(fixture.text, original);
  }, skip: !runtime, variant: windows);

  testWidgets('LNG-17 wrap preview never mutates the document on cancel',
      (tester) async {
    const original = '  one\n  two\n';
    final fixture =
        await _Fixture.open(tester, filename: 'wrap.html', text: original);
    await fixture.caret(2);
    await fixture.execute('editor.action.selectAll');
    final before = fixture.selection;
    final version = fixture.document.version;
    for (final accept in [false, true]) {
      final pending =
          fixture.commands.execute('${actions}wrapWithAbbreviation');
      await fixture.until(
          () => find.byKey(input).evaluate().isNotEmpty, 'wrap');
      await tester.enterText(find.byKey(input), 'ul>li*');
      await tester.pump(const Duration(milliseconds: 150));
      await fixture.until(
          () => find.byKey(preview).evaluate().isNotEmpty, 'preview');
      expect(tester.widget<Text>(find.byKey(preview)).data,
          '<ul>\n    <li>one</li>\n    <li>two</li>\n  </ul>');
      expect(fixture.text, original);
      expect(fixture.document.version, version);
      await tester.tap(find.text(accept ? '确定' : '取消').last);
      await tester.pumpAndSettle();
      if (accept) {
        await fixture.until(
            () =>
                fixture.text ==
                '  <ul>\n    <li>one</li>\n    <li>two</li>\n  </ul>\n',
            'apply wrap');
        await fixture.execute('editor.undo');
        await fixture.until(() => fixture.text == original, 'undo wrap');
      } else {
        expect(fixture.selection, before);
        expect(fixture.document.version, version);
      }
      expect(await pending, CommandExecutionStatus.executed);
    }
  }, skip: !runtime, variant: windows);

  testWidgets('LNG-17 merge lines respects node bounds and ignores scripts',
      (tester) async {
    const original =
        '<main>\n  <i>😀</i>\n</main>\n<script>const s = "<b>";</script>\n<bad';
    final fixture =
        await _Fixture.open(tester, filename: 'bounds.html', text: original);
    for (final offset in [original.indexOf('const'), original.length]) {
      await fixture.caret(offset);
      final selection = fixture.selection;
      await fixture.execute('${actions}removeTag');
      expect(fixture.text, original);
      expect(fixture.selection, selection);
    }
    await fixture.caret(2);
    await fixture.execute('${actions}mergeLines');
    expect(fixture.text,
        original.replaceFirst('>\n  <i>😀</i>\n<', '><i>😀</i><'));
    await fixture.execute('editor.undo');
    await fixture.until(() => fixture.text == original, 'undo merge');
  }, skip: !runtime, variant: windows);

  testWidgets('Emmet command, completion and Tab share the snippet transaction',
      (tester) async {
    const original = '<!-- 😀 -->\n  ul>li*2\n';
    const expanded =
        '<!-- 😀 -->\n  <ul>\n    <li></li>\n    <li></li>\n  </ul>\n';
    final fixture =
        await _Fixture.open(tester, filename: '索引 😀.html', text: original);
    await fixture.caret(original.lastIndexOf('\n'));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(() => fixture.text == original.replaceAll('*2', '*2 '),
        'disabled Emmet Tab uses normal indentation');
    await fixture.execute('editor.undo');
    await fixture.until(
        () => fixture.text == original, 'undo normal indentation');

    await fixture.caret(original.lastIndexOf('\n'));
    await fixture.execute('editor.emmet.action.expandAbbreviation');
    await fixture.until(
        () => fixture.text == expanded, 'expand the UTF-16 range');
    expect(fixture.selection.baseOffset, expanded.indexOf('</li>'));

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(
        () => fixture.selection.baseOffset == expanded.lastIndexOf('</li>'),
        'Tab moves to the second Emmet placeholder');
    await fixture.execute('editor.undo');
    await fixture.until(
        () => fixture.text == original, 'one undo restores the abbreviation');

    await fixture.caret(original.lastIndexOf('\n'));
    await fixture.execute('editor.completion');
    final candidate = find.byWidgetPredicate((widget) =>
        widget is ListTile &&
        widget.title is Text &&
        (widget.title as Text).data == 'ul>li*2');
    await fixture.until(
        () => candidate.evaluate().isNotEmpty, 'show the Emmet candidate');
    await tester.tap(candidate.first);
    await fixture.until(
        () => fixture.text == expanded, 'accept the candidate as a snippet');
    await fixture.execute('editor.undo');
    await fixture.until(() => fixture.text == original,
        'one undo restores the completion edit');
    expect(fixture.nativeProcesses, isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await fixture.until(() => fixture.nativeProcesses.isEmpty,
        'close the Emmet language worker');
  },
      skip: !runtime,
      variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets(
      'mapped Tab expands all carets and invalid input falls back to indentation',
      (tester) async {
    const original = 'p.note\np.note\n';
    final fixture = await _Fixture.open(
      tester,
      filename: 'notes.txt',
      text: original,
      tab: true,
    );
    await fixture.caret(original.indexOf('\n'));
    await fixture.execute('editor.addCursorBelow');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(
        () => fixture.text == '<p class="note"></p>\n<p class="note"></p>\n',
        'apply expansions at both caret ranges');
    await fixture.execute('editor.undo');
    await fixture.until(() => fixture.text == original,
        'both replacements share a single undo step');

    await fixture.edit('ul>>');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(() => fixture.text == 'ul>>  ',
        'invalid abbreviation leaves ordinary Tab');
  },
      skip: !runtime,
      variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('a user Tab shortcut takes priority over Emmet expansion',
      (tester) async {
    const original = 'ul>li';
    final fixture = await _Fixture.open(
      tester,
      filename: 'notes.txt',
      text: original,
      tab: true,
      overrideTab: true,
    );
    await fixture.caret(original.length);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await fixture.until(
      () =>
          fixture.selection ==
          const TextSelection(baseOffset: 0, extentOffset: 5),
      'execute the user Tab binding',
    );
    expect(fixture.text, original);
    expect(fixture.nativeProcesses, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  },
      skip: !runtime,
      variant: const TargetPlatformVariant({TargetPlatform.windows}));
}

final class _Fixture {
  _Fixture(this.tester, this.workspace);

  final WidgetTester tester;
  final Directory workspace;
  late CommandService commands;

  static Future<_Fixture> open(
    WidgetTester tester, {
    required String filename,
    required String text,
    bool tab = false,
    bool overrideTab = false,
  }) async {
    final scratch = Directory.systemTemp.createTempSync('alula-emmet-');
    final workspace = Directory(p.join(scratch.path, '项目 😀'))..createSync();
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    final file = File(p.join(workspace.path, filename))
      ..writeAsStringSync('\ufeff${text.replaceAll('\n', '\r\n')}');
    final settings = File(p.join(workspace.path, '.vscode', 'settings.json'));
    settings.parent.createSync();
    settings.writeAsStringSync(jsonEncode({
      'emmet.includeLanguages': {'plaintext': 'html'},
      'emmet.triggerExpansionOnTab': tab,
      'editor.quickSuggestions': false,
      'editor.wordBasedSuggestions': 'off',
      'editor.insertSpaces': true,
      'editor.tabSize': 2,
      'editor.detectIndentation': false,
    }));
    final keybindingsFile = File(p.join(profile.path, 'keybindings.json'));
    if (overrideTab) {
      keybindingsFile.writeAsStringSync(jsonEncode([
        {
          'key': 'tab',
          'command': 'editor.action.selectAll',
          'when': 'editorTextFocus'
        },
      ]));
    }
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    const id = 454221;
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': id,
            'docs': [
              {'id': id, 'path': file.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1540, 1040);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final fixture = _Fixture(tester, workspace);
    await tester.pumpWidget(MaterialApp(
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: false,
        useDesktopStartupEditor: true,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore: KeybindingsStore(path: keybindingsFile.path),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
        onCommandServiceReady: (service) => fixture.commands = service,
      ),
    ));
    await fixture.until(
      () => fixture.editor.evaluate().isNotEmpty && fixture.document.id == id,
      'restore document',
    );
    return fixture;
  }

  Finder get editor => find.byType(RustTextInputField).first;
  Finder get input =>
      find.descendant(of: editor, matching: find.byType(EditableText)).first;
  AlulaDoc get document =>
      tester.widget<RustTextInputField>(editor).inputWindow.document;
  String get text => document.resync().content;
  TextSelection get selection =>
      tester.widget<EditableText>(input).controller.selection;

  Set<int> get nativeProcesses => AlulaCore.load()
      .runtime
      .processSnapshot()
      .where((process) =>
          p.basenameWithoutExtension(process.label) == 'node' &&
          p.equals(process.workspace ?? '', workspace.path))
      .map((process) => process.rootPid)
      .toSet();

  Future<void> until(bool Function() condition, String reason) async {
    for (var attempt = 0; !condition() && attempt < 450; attempt++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 18));
    }
    if (condition()) return;
    final detail = editor.evaluate().isEmpty
        ? reason
        : '$reason. Text: ${jsonEncode(text)}; selection: $selection; workers: $nativeProcesses';
    fail(detail);
  }

  Future<void> execute(String command) async {
    CommandExecutionStatus? status;
    final pending = commands.execute(command).then((value) => status = value);
    await until(() => status != null, command);
    expect(await pending, CommandExecutionStatus.executed);
  }

  Future<void> caret(int offset) async {
    await tester.showKeyboard(input);
    final value = tester.widget<EditableText>(input).controller.value;
    tester.testTextInput.updateEditingValue(value.copyWith(
      selection: TextSelection.collapsed(offset: offset),
    ));
    await tester.pump();
  }

  Future<void> edit(String text) async {
    await tester.showKeyboard(input);
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ));
    await tester.pump();
  }
}

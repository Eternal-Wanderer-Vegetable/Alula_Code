import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/editor/save_participants.dart';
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
import 'package:alula_app/workbench/desktop_window.dart';

import 'helpers/local_history.dart';
import 'helpers/file_paths.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUp(mockNativeDragDrop);

  test('save whitespace honors accurate tokens and rightmost UTF-16 cursor',
      () {
    const lines = ['"😀  ', '/rx  ', 'x  ', '//   ', '  ', 'unknown  ', 'y  '];
    final input = lines.join('\r\n');
    final tokens = <Map<String, Object?>>[];
    final starts = <int>[];
    var offset = 0;
    for (final (index, type) in [
      'String',
      'RegEx',
      'Other',
      'Comment',
      'Other',
      null,
      'Other'
    ].indexed) {
      starts.add(offset);
      if (type != null) {
        tokens.add({
          'start_utf16': offset,
          'end_utf16': offset + lines[index].length,
          'token_type': type,
        });
      }
      offset += lines[index].length + 2;
    }
    final selective = trimSaveWhitespace(
      input,
      trimInStrings: false,
      tokens: tokens,
      cursors: [starts[6] + 3, starts[2] + 2, starts[2] + 1],
    );
    expect(
        selective.text, '"😀  \r\n/rx  \r\nx \r\n//\r\n\r\nunknown  \r\ny  ');
    expect(selective.operations!.map((op) => (op.offsetUtf16, op.lenUtf16)),
        [(starts[4], 2), (starts[3] + 2, 3), (starts[2] + 2, 1)]);
    expect(trimSaveWhitespace(input, trimInStrings: false).text, input);
    expect(trimSaveWhitespace(input, trimInStrings: true).text,
        '"😀\r\n/rx\r\nx\r\n//\r\n\r\nunknown\r\ny');
  });

  testWidgets('save preserves multiline strings and trims ordinary Rust code',
      (tester) async {
    const literal = 'const NOTE: &str = "😀  \nend";\n';
    const original = '${literal}const COUNT: u8 = 1;\n';
    const draft = '${literal}const COUNT: u8 = 2;  \n';
    const selective = '${literal}const COUNT: u8 = 2;\n';
    final fixture = await _SaveFixture.mount(tester, original, {
      'files.trimTrailingWhitespace': true,
      'files.trimTrailingWhitespaceInRegexAndStrings': false,
    });
    await fixture.input(draft);
    expect(fixture.text(), draft);
    expect(fixture.dirty(), isTrue);
    expect(fixture.disk(), original);
    await fixture.until(() {
      final editor = fixture.editor();
      return editor.syntaxVersion == editor.inputWindow.version &&
          editor.syntaxTokens.any((token) => token['token_type'] == 'String');
    });
    await fixture.save();
    await fixture.until(() => fixture.saved().isNotEmpty);

    final observed = fixture.text();
    expect(observed, selective);
    expect(fixture.source.readAsBytesSync(), utf8.encode(observed));
    expect(fixture.dirty(), isFalse);
    expect(fixture.saved(), hasLength(1));

    await fixture.undo();
    expect(fixture.text(), draft);
    expect(fixture.dirty(), isTrue);
    expect(fixture.disk(), observed);
  });

  testWidgets('delayed save only trims whitespace after the caret',
      (tester) async {
    final fixture = await _SaveFixture.mount(tester, 'let value = 1;\n', {
      'files.autoSave': 'afterDelay',
      'files.autoSaveDelay': 900,
      'files.trimTrailingWhitespace': true,
      'files.trimTrailingWhitespaceInRegexAndStrings': true,
    });
    const draft = '// 😀  \nlet value = 2;   \n';
    await fixture.input(draft, caret: draft.length - 3);
    await tester.pump(const Duration(seconds: 1));
    await fixture.until(() => fixture.saved().isNotEmpty);
    const saved = '// 😀\nlet value = 2; \n';
    expect(fixture.disk(), saved);
    expect(fixture.text(), saved);
    expect(
        fixture.editable().controller.selection.extentOffset, saved.length - 1);
    await fixture.undo();
    expect(fixture.text(), draft);
    expect(fixture.disk(), saved);
  });

  testWidgets('window blur organizes before one delayed write', (tester) async {
    const original = 'use pending;\nlet   value = 1;\n';
    const draft = 'use pending;\nlet   value = 2;\n';
    const organized = 'use ordered;\nlet   value = 2;\n';
    final fixture = await _SaveFixture.mount(tester, original, {
      'files.autoSave': 'afterDelay',
      'files.autoSaveDelay': 10000,
      'editor.codeActions.triggerOnFocusChange': true,
      'editor.codeActionsOnSave': {'source.organizeImports': 'always'},
    });
    await fixture.input(draft);
    expect(fixture.text(), draft);
    expect(fixture.dirty(), isTrue);
    expect(fixture.requests('textDocument/codeAction'), isEmpty);
    (tester.state(find.byType(WorkbenchPage)) as WindowListener).onWindowBlur();
    await tester.pump();

    await fixture.until(() => fixture
        .events()
        .any((event) => event.startsWith('workspace/executeCommand ')));
    expect(fixture.text(), organized);
    expect(fixture.requests('textDocument/codeAction'), hasLength(1));
    expect(fixture.saved(), isEmpty);
    expect(fixture.disk(), original);
    expect(fixture.dirty(), isTrue);

    await tester.pump(const Duration(seconds: 11));
    await fixture.until(() => fixture.saved().isNotEmpty);
    await tester.pump(const Duration(seconds: 11));
    final observed = fixture.text();
    final actions = fixture.requests('textDocument/codeAction').length;
    final commands = fixture
        .events()
        .where((event) => event.startsWith('workspace/executeCommand '));
    expect(observed, organized);
    expect(actions, 1);
    expect(commands, hasLength(actions));
    expect(fixture.saved(), hasLength(1));
    expect(fixture.source.readAsBytesSync(), utf8.encode(observed));
    expect(fixture.dirty(), isFalse);
    await fixture.undo();
    expect(fixture.text(), draft);
    expect(fixture.disk(), organized);
  });

  test('focus action policy accepts only always source entries in order', () {
    expect(
        SaveCodeActionKinds.onFocusChange(['source.organizeImports']).requested,
        isEmpty);
    final kinds = SaveCodeActionKinds.onFocusChange({
      'source.organizeImports': 'always',
      'source.fixAll': 'always',
      'source.explicit': 'explicit',
      'source.boolean': true,
      'source.fixAll.excluded': 'never',
      'quickfix': 'always',
    });
    expect(kinds.requested, ['source.organizeImports', 'source.fixAll']);
    expect(kinds.excluded, isEmpty);
  });

  for (final enabled in [true, false]) {
    testWidgets(
        'window changes skip ${enabled ? "explicit" : "disabled"} actions',
        (tester) async {
      const original = 'use pending;\n';
      const draft = 'use pending;\n// draft\n';
      final fixture = await _SaveFixture.mount(tester, original, {
        'files.autoSave': 'afterDelay',
        'files.autoSaveDelay': 10000,
        'editor.codeActions.triggerOnFocusChange': enabled,
        'editor.codeActionsOnSave': {
          'source.organizeImports': enabled ? 'explicit' : 'always'
        },
      });
      await fixture.input(draft);
      final listener =
          tester.state(find.byType(WorkbenchPage)) as WindowListener;
      listener.onWindowBlur();
      await tester.pump();
      listener.onWindowFocus();
      await tester.pump();
      expect(fixture.disk(), original);
      await tester.pump(const Duration(seconds: 11));
      await fixture.until(() => fixture.saved().isNotEmpty);
      expect(fixture.saved(), hasLength(1));
      expect(fixture.disk(), draft);
      expect(fixture.requests('textDocument/codeAction'), isEmpty);
    });
  }

  testWidgets('active editor change organizes the newly active model',
      (tester) async {
    const original = 'use pending;\n';
    final fixture = await _SaveFixture.mount(
        tester,
        original,
        {
          'files.autoSave': 'afterDelay',
          'files.autoSaveDelay': 10000,
          'editor.codeActions.triggerOnFocusChange': true,
          'editor.codeActionsOnSave': {'source.organizeImports': 'always'},
        },
        secondTab: true);
    await fixture.input('use pending;\n// draft\n');
    await tester.tap(find.byKey(const ValueKey('tab-13')));
    await tester.pumpAndSettle();
    expect(fixture.requests('textDocument/codeAction'), isEmpty);
    await tester.tap(find.byKey(const ValueKey('tab-12')));
    await tester.pumpAndSettle();
    await fixture.until(() => fixture.text() == 'use ordered;\n// draft\n');
    expect(fixture.requests('textDocument/codeAction'), hasLength(1));
    expect(fixture.disk(), original);
    expect(fixture.saved(), isEmpty);
    await tester.pump(const Duration(seconds: 11));
    await fixture.until(() => fixture.saved().isNotEmpty);
    expect(fixture.saved(), hasLength(1));
    expect(fixture.disk(), 'use ordered;\n// draft\n');
  });

  testWidgets(
      'concurrent typing cancels blur actions, refocusing uses the new draft',
      (tester) async {
    const original = 'use pending;\n';
    const newer = 'use pending;\n// 💡 latest\n';
    final fixture = await _SaveFixture.mount(tester, original, {
      'files.autoSave': 'afterDelay',
      'files.autoSaveDelay': 10000,
      'editor.codeActions.triggerOnFocusChange': true,
      'editor.codeActionsOnSave': {'source.organizeImports': 'always'},
    });
    await fixture.input('use pending;\n// first\n');
    final listener = tester.state(find.byType(WorkbenchPage)) as WindowListener;
    listener.onWindowBlur();
    await tester.pump();
    // Let the server see the request while the Flutter polling clock is paused.
    await tester.runAsync(() async {
      for (var i = 0;
          i < 100 && fixture.requests('textDocument/codeAction').isEmpty;
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(fixture.requests('textDocument/codeAction'), hasLength(1));
    await fixture.input(newer);
    await tester.pump(const Duration(milliseconds: 200));
    expect(fixture.text(), newer);
    expect(
        fixture
            .events()
            .where((event) => event.startsWith('workspace/executeCommand ')),
        isEmpty);
    listener.onWindowFocus();
    await tester.pump();
    await fixture.until(() => fixture
        .events()
        .any((event) => event.startsWith('workspace/executeCommand ')));
    expect(fixture.requests('textDocument/codeAction'), hasLength(2));
    expect(fixture.text(), 'use ordered;\n// 💡 latest\n');
    expect(fixture.disk(), original);
    expect(fixture.saved(), isEmpty);
    await tester.pump(const Duration(seconds: 11));
    await fixture.until(() => fixture.saved().isNotEmpty);
    expect(fixture.saved(), hasLength(1));
    expect(fixture.disk(), 'use ordered;\n// 💡 latest\n');
  });

  testWidgets('formats on type and groups ordered manual save participants',
      (tester) async {
    const original = 'use pending;\nfn work() { /* 😀 */ let   value = 1 }\n';
    final fixture = await _SaveFixture.mount(tester, original, {
      'editor.formatOnType': true,
      'editor.formatOnSave': true,
      'editor.codeActionsOnSave': {'source.organizeImports': 'explicit'},
      'files.trimFinalNewlines': true,
    });
    final initialHash = fixture.hash();
    final caret = original.indexOf('1 }') + 1;
    final inserted = original.replaceRange(caret, caret, ';');
    await fixture.input(inserted, caret: caret + 1);
    await fixture.until(() => fixture.text().contains('let value = 1;'));
    final onType = fixture.requests('textDocument/onTypeFormatting').single;
    expect(onType['ch'], ';');
    expect((onType['position'] as Map)['character'],
        inserted.split('\n')[1].indexOf(';') + 3);
    expect(fixture.disk(), original);
    await fixture.undo();
    expect(fixture.text(), inserted);
    await fixture.undo();
    expect(fixture.text(), original);

    final draft = original.replaceAll('value = 1', 'value = 2');
    await fixture.input(draft);
    final before = fixture.events().length;
    await fixture.save();
    await fixture.until(() => fixture.saved().length == 1);
    final after =
        fixture.events().skip(before).map((line) => line.split(' ').first);
    expect(
        after,
        containsAllInOrder([
          'textDocument/codeAction',
          'textDocument/didChange',
          'workspace/executeCommand',
          'textDocument/formatting',
          'textDocument/didChange',
          'textDocument/didSave',
        ]));
    expect(
        fixture
            .events()
            .where((line) => line.startsWith('workspace/executeCommand'))
            .single,
        contains('use ordered;'));
    expect(fixture.text(), contains('use ordered;'));
    expect(fixture.text(), contains('let value = 2'));
    expect(fixture.disk(), fixture.text());
    expect(fixture.hash(), isNot(initialHash));
    expect(fixture.dirty(), isFalse);
    await fixture.undo();
    expect(fixture.text(), draft);
    expect(fixture.dirty(), isTrue);
    expect(fixture.disk(), contains('use ordered;'));
  });

  testWidgets('after-delay autosave writes once without language participants',
      (tester) async {
    const original = 'use pending;\nlet   value = 1;\n';
    final fixture = await _SaveFixture.mount(tester, original, {
      'files.autoSave': 'afterDelay',
      'files.autoSaveDelay': 900,
      'editor.formatOnSave': true,
      'editor.codeActionsOnSave': {'source.organizeImports': 'always'},
    });
    const draft = 'use pending;\nlet   value = 2;\n';
    await fixture.input(draft);
    expect(fixture.disk(), original);
    await tester.pump(const Duration(milliseconds: 1100));
    await fixture.until(() => fixture.saved().length == 1);
    expect(fixture.disk(), draft);
    expect(fixture.text(), draft);
    expect(fixture.dirty(), isFalse);
    expect(fixture.requests('textDocument/formatting'), isEmpty);
    expect(fixture.requests('textDocument/codeAction'), isEmpty);
    await tester.pump(const Duration(seconds: 3));
    expect(fixture.saved(), hasLength(1));
  });

  for (final mode in ['onFocusChange', 'onWindowChange']) {
    testWidgets('$mode honors source policy and formats', (tester) async {
      const original = 'use pending;\nlet   value = 1;\n';
      final fixture = await _SaveFixture.mount(tester, original, {
        'files.autoSave': mode,
        'editor.formatOnSave': true,
        'editor.codeActionsOnSave': {
          'source.organizeImports':
              mode == 'onFocusChange' ? 'always' : 'explicit',
        },
      });
      await fixture.input('use pending;\nlet   value = 2;\n');
      expect(fixture.disk(), original);
      if (mode == 'onWindowChange') {
        (tester.state(find.byType(WorkbenchPage)) as WindowListener)
            .onWindowBlur();
      } else {
        fixture.editable().focusNode.unfocus();
      }
      await tester.pump();
      await fixture.until(() => fixture.saved().length == 1);
      final importName = mode == 'onFocusChange' ? 'ordered' : 'pending';
      expect(fixture.disk(), 'use $importName;\nlet value = 2;\n');
      expect(fixture.dirty(), isFalse);
      expect(fixture.requests('textDocument/codeAction'),
          hasLength(mode == 'onFocusChange' ? 1 : 0));
      expect(fixture.requests('textDocument/formatting'), hasLength(1));
    });
  }

  testWidgets('cleanup can restore the saved text during automatic save',
      (tester) async {
    const original = 'let value = 1;\n';
    final fixture = await _SaveFixture.mount(tester, original, {
      'files.autoSave': 'onFocusChange',
      'files.trimTrailingWhitespace': true,
    });
    final originalHash = fixture.hash();
    await fixture.input('let value = 1;   \n');
    expect(fixture.dirty(), isTrue);
    fixture.editable().focusNode.unfocus();
    await tester.pump();
    await fixture.until(() => fixture.saved().length == 1);
    expect(fixture.text(), original);
    expect(fixture.hash(), originalHash);
    expect(fixture.dirty(), isFalse);
    await fixture.undo();
    expect(fixture.text(), 'let value = 1;   \n');
    expect(fixture.dirty(), isTrue);
  });

  testWidgets('modified-lines save formats only the Git changes',
      (tester) async {
    const original = 'let   first = 1;\nlet   second = 2;\n';
    final fixture = await _SaveFixture.mount(
        tester,
        original,
        {
          'editor.formatOnSave': true,
          'editor.formatOnSaveMode': 'modifications',
        },
        git: true);
    const draft = 'let   first = 1;\nlet   second = 7;\n';
    await fixture.input(draft);
    await fixture.save();
    await fixture.until(() => fixture.saved().length == 1);
    expect(fixture.disk(), 'let   first = 1;\nlet second = 7;\n',
        reason: fixture.events().join('\n'));
    expect(fixture.requests('textDocument/formatting'), isEmpty);
    final edits = fixture.requests('textDocument/rangeFormatting');
    expect(edits, hasLength(1));
    expect(
        (edits.single['range'] as Map)['start'], {'line': 1, 'character': 0});
  });

  testWidgets('modificationsIfAvailable formats non-Git files as documents',
      (tester) async {
    final fixture = await _SaveFixture.mount(tester, 'let   value = 1;\n', {
      'editor.formatOnSave': true,
      'editor.formatOnSaveMode': 'modificationsIfAvailable',
    });
    await fixture.input('let   value = 2;\n');
    await fixture.save();
    await fixture.until(() => fixture.saved().length == 1);
    expect(fixture.requests('textDocument/formatting'), hasLength(1));
    expect(fixture.requests('textDocument/rangeFormatting'), isEmpty);
    expect(fixture.disk(), 'let value = 2;\n');
  });

  testWidgets('slow stale requests, timeout and failures preserve latest save',
      (tester) async {
    const original = 'let   value = 1;\n';
    final fixture = await _SaveFixture.mount(tester, original, {
      'editor.formatOnSave': true,
      'editor.codeActionsOnSave': {'source.organizeImports': 'explicit'},
    });
    const slow = '// slow\nlet   value = 2;\n';
    await fixture.input(slow);
    await fixture.save();
    await fixture
        .until(() => fixture.requests('textDocument/formatting').length == 1);
    expect(fixture.disk(), original);

    await fixture.input('let   value = 3;\n');
    await fixture.save();
    await fixture.until(() => fixture.saved().length == 1);
    fixture.release.createSync();
    await fixture
        .until(() => fixture.events().contains('late save formatting'));
    expect(fixture.disk(), 'let value = 3;\n');
    expect(fixture.text(), fixture.disk());
    expect(fixture.dirty(), isFalse);
    expect(fixture.events().where((line) => line == r'$/cancelRequest'),
        isNotEmpty);
    expect(fixture.saved(), hasLength(1));
    fixture.release.deleteSync();

    await fixture.input(slow);
    await fixture.save();
    await fixture
        .until(() => fixture.requests('textDocument/formatting').length == 3);
    await tester.pump(const Duration(seconds: 3));
    await fixture.until(() => fixture.saved().length == 2);
    expect(fixture.disk(), slow);
    expect(find.textContaining('保存参与者超时'), findsOneWidget);
    fixture.release.createSync();

    const failed = '// fail formatter\nlet   value = 4;\n';
    await fixture.input(failed);
    await fixture.save();
    await fixture.until(() => fixture.saved().length == 3);
    expect(fixture.disk(), failed);
    expect(fixture.dirty(), isFalse);
    expect(find.textContaining('格式器拒绝'), findsOneWidget);

    await fixture.input('// fail command\nuse pending;\nlet   value = 5;\n');
    await fixture.save();
    await fixture.until(() => fixture.saved().length == 4);
    expect(fixture.disk(), '// fail command\nuse ordered;\nlet value = 5;\n');
    expect(find.textContaining('保存命令失败'), findsOneWidget);
  });
}

class _SaveFixture {
  _SaveFixture(
      this.tester, this.workspace, this.source, this.trace, this.release);
  final WidgetTester tester;
  final Directory workspace;
  final File source;
  final File trace;
  final File release;
  late CommandService commands;

  static Future<_SaveFixture> mount(
    WidgetTester tester,
    String text,
    Map<String, Object?> settings, {
    bool git = false,
    bool secondTab = false,
  }) async {
    final scratch = Directory.systemTemp.createTempSync('alula-lng-09-save');
    final profile = Directory(p.join(scratch.path, 'profile'))..createSync();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await flushLocalHistory(tester, profile);
      await tester.runAsync(() => deleteWatchedFixture(scratch));
    });
    final workspace = Directory(p.join(scratch.path, 'workspace'))
      ..createSync();
    final source = File(p.join(workspace.path, 'source.rs'))
      ..writeAsStringSync(text);
    final other = File(p.join(workspace.path, 'other.txt'));
    if (secondTab) other.writeAsStringSync('other\n');
    final trace = File(p.join(scratch.path, 'save.log'));
    final release = File(p.join(scratch.path, 'save.save-release'));
    final fixture = _SaveFixture(tester, workspace, source, trace, release);
    if (git) {
      fixture.git(['init', '--quiet']);
      fixture.git(['add', 'source.rs']);
      fixture.git([
        '-c',
        'user.name=Alula Fixture',
        '-c',
        'user.email=fixture@example.invalid',
        '-c',
        'commit.gpgsign=false',
        'commit',
        '--quiet',
        '-m',
        'baseline'
      ]);
    }
    File(p.join(profile.path, 'settings.json'))
        .writeAsStringSync(jsonEncode(settings));
    final trust = WorkspaceTrustStore(applicationDataDirectory: profile.path);
    await tester.runAsync(() => trust.setTrust(workspace.path, trusted: true));
    final binary = Platform.isWindows
        ? 'async_completion_fake_lsp.exe'
        : 'async_completion_fake_lsp';
    final server = File.fromUri(
      Directory.current.parent.uri.resolve('target/debug/$binary'),
    );
    final session = SessionStore(path: p.join(profile.path, 'session.json'))
      ..save({
        'v': 1,
        'focused': 'editor',
        'workbench.editor.useModal': 'off',
        'groups': [
          {
            'region': 'editor',
            'active': 12,
            'docs': [
              {'id': 12, 'path': source.path},
              if (secondTab) {'id': 13, 'path': other.path},
            ],
          },
        ],
      });
    tester.view.physicalSize = const Size(1500, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(platform: TargetPlatform.windows),
      home: WorkbenchPage(
        autoFolder: workspace.path,
        autoLsp: true,
        languageServerCommand: [
          server.path,
          trace.path,
          '0',
          'save-participants'
        ],
        onCommandServiceReady: (commands) => fixture.commands = commands,
        workspaceTrustStore: trust,
        layoutStore: LayoutStore(path: p.join(profile.path, 'layout.json')),
        sessionStore: session,
        keybindingsStore:
            KeybindingsStore(path: p.join(profile.path, 'keys.json')),
        recentHistoryPath: p.join(profile.path, 'recent.json'),
      ),
    ));
    await fixture
        .until(() => fixture.requests('textDocument/didOpen').isNotEmpty);
    fixture.editable().focusNode.requestFocus();
    await tester.pumpAndSettle();
    return fixture;
  }

  String git(List<String> arguments) {
    final result =
        Process.runSync('git', arguments, workingDirectory: workspace.path);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    return (result.stdout as String).trim();
  }

  String hash() => git(['hash-object', '--no-filters', source.path]);
  String disk() => source.readAsStringSync();
  RustTextInputField editor() => tester.widget(find.byType(RustTextInputField));
  EditableText editable() => tester.widget(find.descendant(
      of: find.byType(RustTextInputField),
      matching: find.byType(EditableText)));
  String text() => editor().inputWindow.document.resync().content;
  bool dirty() => editor().inputWindow.document.isDirty;
  List<String> events() => trace.existsSync() ? trace.readAsLinesSync() : [];

  List<Map<String, Object?>> requests(String method) => [
        for (final line in events())
          if (line.startsWith('$method '))
            jsonDecode(line.substring(method.length + 1))
                as Map<String, Object?>,
      ];

  List<Map<String, Object?>> saved() => requests('textDocument/didSave');

  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 240 && !condition(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 12)),
      );
      await tester.pump(const Duration(milliseconds: 12));
    }
    expect(condition(), isTrue, reason: events().join('\n'));
  }

  Future<void> input(String text, {int? caret}) async {
    editable().focusNode.requestFocus();
    await tester.pump();
    tester.testTextInput.updateEditingValue(TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
    ));
    await tester.pump();
  }

  Future<void> save() async {
    unawaited(commands.execute(saveFileCommandId));
    await tester.pump();
  }

  Future<void> undo() async {
    editable().focusNode.requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }
}

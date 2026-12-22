import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/git/git_commit_input.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:alula_app/workbench/layout_store.dart';
import 'package:alula_app/workbench/session_store.dart';
import 'package:alula_app/workbench/workbench_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'helpers/file_paths.dart';
import 'helpers/local_history.dart';
import 'helpers/native_drag_drop.dart';

void main() {
  setUpAll(mockNativeDragDrop);

  const message = '中文😀abc\r\n正文😀\r\n七个字🙂abc';
  test('warnings use original UTF-16 ranges including CRLF and fallback', () {
    List<GitInputWarning> warnings(String text, {num? subject = 4}) =>
        gitInputWarnings(text, body: 6, subject: subject).toList();
    expect(warnings(''), isEmpty);
    final spaces = warnings(' \r\n  ').single;
    expect(spaces.code, 'empty_message');
    expect(spaces.range, const TextRange(start: 0, end: 5));
    expect(warnings('中文😀\r\n😀😀😀'), isEmpty);
    final all = warnings(message);
    expect(all.map((w) => w.line), [0, 2]);
    expect(all.map((w) => w.code), ['line_length', 'line_length']);
    expect(all.map((w) => w.range), [
      const TextRange(start: 0, end: 7),
      const TextRange(start: 15, end: 23)
    ]);
    expect(all.map((w) => w.limit), [4, 6]);
    expect(warnings(message, subject: null).first.limit, 6);
    expect(warnings('ok\n1234567\r\n').single.range,
        const TextRange(start: 3, end: 10));
  });

  test('accept shortcut only overrides insert line while SCM input has focus',
      () {
    for (final platform in [
      TargetPlatform.linux,
      TargetPlatform.windows,
      TargetPlatform.macOS
    ]) {
      final key = platform == TargetPlatform.macOS ? 'cmd+enter' : 'ctrl+enter';
      final chord = parseChord(key)!;
      String? resolve({bool focus = true, String? user}) =>
          KeybindingSet.load(platform: platform, userJson: user)
              .bindingForChord(chord,
                  matchesWhen: (when) =>
                      when == null || focus && when == 'scmRepository')
              ?.commandId;
      expect(resolve(), 'scm.acceptInput');
      expect(resolve(focus: false), 'editor.action.insertLineAfter');
      expect(resolve(user: '[{"key":"$key","command":"-scm.acceptInput"}]'),
          'editor.action.insertLineAfter');
    }
  });

  testWidgets(
      'input isolates two same-name roots, IME, paste, focus, settings and commit results',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final temp = Directory.systemTemp.createTempSync('alula-input-');
    final dir = temp.resolveSymbolicLinksSync();
    final profile = Directory(p.join(dir, 'profile'))..createSync();
    String path(String name) => p.join(profile.path, name);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 100));
      await flushLocalHistory(tester, profile);
      await deleteWatchedFixture(temp, tester: tester);
    });
    final left = p.join(dir, 'left', 'same'),
        right = p.join(dir, 'right', 'same');
    for (final root in [left, right]) {
      Directory(root).createSync(recursive: true);
      void git(List<String> args) {
        final result = Process.runSync('git', args, workingDirectory: root);
        expect(result.exitCode, 0, reason: result.stderr.toString());
      }

      git(['init', '-q', '-b', p.basename(p.dirname(root))]);
      git(['config', 'user.name', 'fixture']);
      git(['config', 'user.email', 'fixture@example.invalid']);
      git(['config', 'commit.gpgsign', 'false']);
      File(p.join(root, 'sample.txt')).writeAsStringSync('sample');
      git(['add', 'sample.txt']);
    }
    final manifest = File(p.join(dir, 'roots.code-workspace'))
      ..writeAsStringSync(jsonEncode({
        'folders': [
          {'path': left},
          {'path': right}
        ]
      }));

    void settings(
            {bool show = true,
            bool validate = false,
            num? subject = 4,
            bool action = true}) =>
        File(path('settings.json')).writeAsStringSync(jsonEncode({
          'security.workspace.trust.enabled': false,
          'git.autorefresh': false,
          'git.useEditorAsCommitInput': false,
          'scm.repositories.selectionMode': 'multiple',
          'git.inputValidation': validate,
          'git.inputValidationLength': 6,
          'git.inputValidationSubjectLength': subject,
          'git.showCommitInput': show,
          'scm.showActionButton': action,
          'scm.inputMinLineCount': 2,
          'scm.inputMaxLineCount': 5,
        }));
    settings();
    const next = 'workbench.scm.action.focusNextInput',
        previous = 'workbench.scm.action.focusPreviousInput';
    late CommandService commands;
    final input = find.byKey(const ValueKey('commit-input'));
    final warning = find.byKey(const ValueKey('commit-input-warning'));
    TextField field() => tester.widget<TextField>(input);
    String text() => field().controller!.text;
    Future<void> until(bool Function() ready, String label) async {
      for (var i = 0; i < 360; i++) {
        if (ready()) return;
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      fail(
          '$label branch=${commands.context["scmActiveRepositoryBranchName"]} focus=${commands.context["scmRepository"]}');
    }

    Future<void> focus(String branch, {String command = next}) async {
      var done = false;
      unawaited(commands.execute(command).then((_) => done = true));
      await until(
          () =>
              done &&
              input.evaluate().isNotEmpty &&
              field().focusNode!.hasFocus &&
              commands.context['scmActiveRepositoryBranchName'] == branch,
          command);
      await tester.pumpAndSettle();
      expect(commands.context['scmRepository'], true);
    }

    Future<void> ctrl(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    await tester.pumpWidget(MaterialApp(
        home: WorkbenchPage(
      autoFolder: manifest.path,
      autoLsp: false,
      layoutStore: LayoutStore(path: path('layout.json')),
      sessionStore: SessionStore(path: path('session.json')),
      keybindingsStore: KeybindingsStore(path: path('keys.json')),
      recentHistoryPath: path('recent.json'),
      onCommandServiceReady: (s) => commands = s,
    )));
    await tester.pumpAndSettle();
    await until(
        () => commands.context['scmVisibleRepositoryCount'] == 2, 'two roots');
    await focus('left');
    expect(field().minLines, 2);
    expect(field().maxLines, 5);
    await ctrl(LogicalKeyboardKey.enter);
    expect(find.text('提交信息不能为空'), findsOneWidget);
    await tester.showKeyboard(input);
    tester.testTextInput.updateEditingValue(const TextEditingValue(
        text: '中文',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 0, end: 2)));
    await tester.pump();
    await ctrl(LogicalKeyboardKey.enter);
    expect(
        field().controller!.value.composing, const TextRange(start: 0, end: 2));
    await tester.enterText(input, '中文😀abc');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? {'text': message.substring(7)}
            : null);
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await ctrl(LogicalKeyboardKey.keyV);
    await tester.pumpAndSettle();
    expect(text(), message);
    expect(find.text('提交信息不能为空'), findsNothing);
    expect(warning, findsNothing);
    settings(validate: true);
    await until(() => warning.evaluate().isNotEmpty, 'enable validation');
    expect(find.textContaining('第 3 行 超出 2'), findsOneWidget);
    await tester.tap(warning);
    await tester.pump();
    expect(field().controller!.selection.textInside(text()), '七个字🙂abc');
    field().controller!.selection = const TextSelection.collapsed(offset: 2);
    await tester.pump();
    expect(find.textContaining('主题 超出 3'), findsOneWidget);
    settings(validate: true, subject: null);
    await until(
        () => find.textContaining('主题 超出 1').evaluate().isNotEmpty, 'inherit');
    await focus('right');
    expect(text(), isEmpty);
    await tester.enterText(input, ' \r\n  ');
    await tester.pump();
    expect(find.textContaining('仅含空白'), findsOneWidget);
    await tester.enterText(input, '右侧');
    await focus('left', command: previous);
    expect(text(), message);
    settings(show: false);
    await until(() => input.evaluate().isEmpty, 'hide');
    await tester.pumpAndSettle();
    expect(commands.isEnabled('scm.acceptInput'), isFalse);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('commit-button')))
            .onPressed,
        isNull);
    settings(validate: true, action: false);
    await until(() => input.evaluate().isNotEmpty, 'show');
    expect(text(), message);
    await focus('left');
    final lock = File(p.join(left, '.git', 'index.lock'))..createSync();
    await ctrl(LogicalKeyboardKey.enter);
    await until(() => find.textContaining('index.lock').evaluate().isNotEmpty,
        'commit failed');
    expect(text(), message);
    expect(File(p.join(left, '.git', 'refs', 'heads', 'left')).existsSync(),
        isFalse);
    lock.deleteSync();
    await ctrl(LogicalKeyboardKey.enter);
    await until(() => input.evaluate().isNotEmpty && text().isEmpty,
        'success clears only left');
    final log = Process.runSync('git', ['log', '-1', '--format=%B'],
        workingDirectory: left, stdoutEncoding: utf8);
    expect(log.exitCode, 0);
    expect((log.stdout as String).trim().replaceAll('\r', ''),
        message.replaceAll('\r', ''));
    await focus('right');
    expect(text(), '右侧');
    expect(File(p.join(right, '.git', 'refs', 'heads', 'right')).existsSync(),
        isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}

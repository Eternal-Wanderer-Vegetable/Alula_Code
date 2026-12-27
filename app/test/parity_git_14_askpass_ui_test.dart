import 'dart:async';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/git/git_askpass.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const sample = 'synthetic-only-凭据😀';
  final input = find.byKey(const ValueKey('git-askpass-input'));
  final submit = find.byKey(const ValueKey('git-askpass-submit'));
  final cancel = find.byKey(const ValueKey('git-askpass-cancel'));
  final editor = find.byKey(const ValueKey('editor-a'));
  late GitAskpassController a, b;
  late List<LogicalKeyboardKey> editorKeys;

  GitAskpassPrompt request({
    String kind = 'password',
    String root = 'repo-A',
    String host = 'git.example.invalid',
    int pid = 1234,
    String fingerprint = '',
    Completer<void>? closed,
  }) =>
      GitAskpassPrompt(
          root: root,
          kind: kind,
          host: host,
          pid: pid,
          fingerprint: fingerprint,
          closed: (closed ?? Completer<void>()).future);

  setUp(() {
    a = GitAskpassController();
    b = GitAskpassController();
    editorKeys = [];
  });

  Future<void> mount(WidgetTester tester, {bool both = false}) async {
    Widget window(GitAskpassController owner, String id) => Expanded(
          child: Focus(
            onKeyEvent: (_, event) {
              if (event is KeyDownEvent) editorKeys.add(event.logicalKey);
              return KeyEventResult.ignored;
            },
            child: Stack(
              fit: StackFit.expand,
              key: ValueKey(id),
              children: [
                Align(
                  alignment: Alignment.bottomCenter,
                  child: TextField(key: ValueKey('editor-$id')),
                ),
                GitAskpassPanel(controller: owner),
              ],
            ),
          ),
        );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      a.dispose();
      b.dispose();
    });
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
      body: Row(children: [window(a, 'a'), if (both) window(b, 'b')]),
    )));
    await tester.pump();
  }

  testWidgets(
      'queue ownership survives identical PIDs, closed waiters and old callbacks',
      (tester) async {
    await mount(tester);
    await tester.enterText(editor, 'initial draft');
    final expired = Completer<void>();
    final first = a.prompt(request(kind: 'username'));
    final waiting = a.prompt(request(root: 'expired', closed: expired));
    final last =
        a.prompt(request(kind: 'passphrase', root: 'repo-B', host: '::1'));
    await tester.pump();
    expect(a.pendingCount, 3);
    expect(a.hasFocus, isFalse);
    expect(find.textContaining('repo-A'), findsOneWidget);
    expect(find.textContaining('Git PID 1234'), findsOneWidget);
    expect(find.textContaining('git.example.invalid'), findsOneWidget);
    expect(find.textContaining('repo-B'), findsNothing);
    expect(tester.widget<TextField>(input).obscureText, isTrue);
    await tester.enterText(input, sample);
    final stale = tester.widget<FilledButton>(submit).onPressed!;
    expired.complete();
    await tester.pump();
    expect(await waiting, isNull);
    expect(a.pendingCount, 2);
    expect(tester.widget<TextField>(input).controller!.text, sample);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(await first, sample);
    expect(a.pendingCount, 1);
    expect(a.hasFocus, isFalse);
    expect(find.textContaining('repo-B'), findsOneWidget);
    expect(find.textContaining('::1'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    stale();
    expect(a.pendingCount, 1);
    await tester.enterText(input, 'another response');
    await tester.tap(submit);
    await tester.pump();
    expect(await last, 'another response');
    expect(a.pendingCount, 0);
    expect(input, findsNothing);
  });

  testWidgets('separate windows never resolve one another even for one root',
      (tester) async {
    await mount(tester, both: true);
    final left = a.prompt(request());
    final right = b.prompt(request());
    await tester.pump();
    Finder within(String id) =>
        find.descendant(of: find.byKey(ValueKey(id)), matching: input);
    await tester.enterText(within('b'), sample);
    await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
    await tester.pump();
    expect(await right, sample);
    expect((a.pendingCount, b.pendingCount), (1, 0));
    expect(within('a'), findsOneWidget);
    expect(within('b'), findsNothing);
    await tester.enterText(within('a'), 'never submitted');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(await left, isNull);
    expect(a.pendingCount, 0);
  });

  testWidgets(
      'secrets stay out of clipboard, shortcuts, field diagnostics and editor input',
      (tester) async {
    await mount(tester);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final writes = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') writes.add(call.arguments);
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final result = a.prompt(request());
    await tester.pump();
    final field = tester.widget<TextField>(input);
    expect(field.obscureText, isTrue);
    expect(field.enableInteractiveSelection, isFalse);
    expect(field.contextMenuBuilder, isNull);
    expect(field.autofillHints, isNull);
    expect(field.enableIMEPersonalizedLearning, isFalse);
    expect(field.enableSuggestions, isFalse);
    expect(field.enableInlinePrediction, isFalse);
    expect(field.autocorrect, isFalse);
    expect(field.restorationId, isNull);
    await tester.enterText(input, sample);
    expect(a.hasFocus, isTrue);
    expect(field.controller.toString(), isNot(contains(sample)));
    expect(field.toStringDeep(), isNot(contains(sample)));
    field.controller!.selection =
        const TextSelection(baseOffset: 0, extentOffset: sample.length);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    for (final key in [
      LogicalKeyboardKey.keyC,
      LogicalKeyboardKey.keyX,
      LogicalKeyboardKey.insert,
      LogicalKeyboardKey.keyS
    ]) {
      await tester.sendKeyEvent(key);
    }
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(field.controller!.text, sample);
    expect(writes, isEmpty);
    expect(editorKeys, isEmpty);

    // Only the card intercepts pointer events. Clicking into the source
    // editor both restores editing and retires any earlier credential text.
    await tester.tap(editor);
    await tester.pump();
    await tester.enterText(editor, 'source stays editable');
    expect(a.hasFocus, isFalse);
    expect(find.text('source stays editable'), findsOneWidget);
    expect(field.controller!.text, isEmpty);
    await tester.tap(input);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await tester.tap(cancel);
    await tester.pump();
    expect(await result, isNull);
    expect(writes, isEmpty);
  });

  testWidgets(
      'active timeout, window focus loss and teardown retire private controls',
      (tester) async {
    await mount(tester);
    final expired = Completer<void>();
    final first = a.prompt(request(closed: expired));
    final next = a.prompt(request(pid: 4321));
    await tester.pump();
    await tester.enterText(input, sample);
    final previous = tester.widget<TextField>(input);
    expired.complete();
    await tester.pump();
    expect(await first, isNull);
    expect(previous.controller!.text, isEmpty);
    expect(a.hasFocus, isFalse);
    expect(find.textContaining('Git PID 4321'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    await tester.enterText(input, sample);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(a.hasFocus, isFalse);
    await tester.enterText(input, sample);
    final rest = a.prompt(request(kind: 'username'));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(await Future.wait([next, rest]), [null, null]);
    expect(a.pendingCount, 0);
    expect(a.hasFocus, isFalse);
  });

  testWidgets(
      'SSH confirmation shows sanitized target and fingerprint, with distinct no and cancel',
      (tester) async {
    await mount(tester);
    final fingerprint = 'SHA256:${'A' * 43}';
    final yes = a.prompt(request(kind: 'confirm', fingerprint: fingerprint));
    final no = a.prompt(request(
        kind: 'confirm', host: 'ssh://$sample@evil', fingerprint: sample));
    final abandoned = a.prompt(request(kind: 'confirm', host: ''));
    await tester.pump();
    expect(input, findsNothing);
    expect(find.textContaining(fingerprint), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('git-askpass-yes')));
    await tester.pump();
    expect(await yes, 'yes');
    expect(find.textContaining(sample), findsNothing);
    expect(find.text('目标 未知'), findsOneWidget);
    expect(find.text('未提供可核对的指纹'), findsOneWidget);
    final decline = find.byKey(const ValueKey('git-askpass-no'));
    tester.widget<TextButton>(decline).focusNode!.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(await no, 'no');
    await tester.tap(cancel);
    await tester.pump();
    expect(await abandoned, isNull);
    expect(find.byKey(const ValueKey('git-askpass-panel')), findsNothing);
  });

  testWidgets('a rejected byte sequence is cleared and never sent as a prefix',
      (tester) async {
    await mount(tester);
    final result = a.prompt(request());
    await tester.pump();
    final exact = '😀' * 1024;
    for (final invalid in ['${exact}x', 'abc\x00def']) {
      await tester.enterText(input, invalid);
      await tester.pump();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(find.textContaining('4096'), findsOneWidget);
      await tester.tap(submit);
      await tester.pump();
      expect(a.pendingCount, 1);
    }
    await tester.enterText(input, exact);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(await result, exact);
  });

  testWidgets('queue is bounded and disposal rejects further requests',
      (tester) async {
    await mount(tester);
    final replies = List.generate(GitAskpassController.capacity,
        (index) => a.prompt(request(pid: index + 1)));
    await tester.pump();
    expect(input, findsOneWidget);
    expect(await a.prompt(request(pid: 99)), isNull);
    expect(a.pendingCount, GitAskpassController.capacity);
    await tester.enterText(input, sample);
    a.dispose();
    await tester.pump();
    expect(await Future.wait(replies), everyElement(isNull));
    expect(a.pendingCount, 0);
    expect(input, findsNothing);
    expect(await a.prompt(request()), isNull);
  });
}

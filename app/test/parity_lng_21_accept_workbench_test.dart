import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/inline_suggestions.dart';
import 'package:alula_app/editor/rust_text_input_field.dart';
import 'package:alula_app/workbench/commands.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/inline_suggestion_host.dart';

void main() {
  const prefix = 'editor.action.inlineSuggest.';
  const word = '${prefix}acceptNextWord';
  const line = '${prefix}acceptNextLine';
  const commit = '${prefix}commit';
  const ctrl = LogicalKeyboardKey.controlLeft;
  const tab = LogicalKeyboardKey.tab;
  const right = LogicalKeyboardKey.arrowRight;
  final fixtures = jsonDecode(
      File('../tools/vscode-parity/fixtures/lng-21-accept.json')
          .readAsStringSync()) as List;
  Future<void> run(InlineHost host, String id) async {
    CommandExecutionStatus? status;
    final invoked = host.commands.execute(id).then((value) => status = value);
    for (int i = 0; status == null && i < 180; i++) {
      await host.tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)));
      await host.tester.pump(const Duration(milliseconds: 20));
    }
    expect(status, CommandExecutionStatus.executed, reason: id);
    await invoked;
    await host.tester.pumpAndSettle();
  }

  test(
      'word steps never split a grapheme even with a code-unit language regexp',
      () {
    expect(inlineAcceptLength('👩‍💻!', InlineAcceptKind.word, RegExp('.')), 5);
    expect(
        inlineAcceptLength('a\u0301!', InlineAcceptKind.word, RegExp('.')), 2);
  });

  test('desktop keys follow the platform and line acceptance is unbound', () {
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS
    ]) {
      final map = KeybindingSet.load(platform: platform);
      final chord = parseChord(platform == TargetPlatform.macOS
          ? 'cmd+arrowright'
          : 'ctrl+arrowright')!;
      expect(
          map
              .bindingForChord(chord,
                  matchesWhen: (when) =>
                      when?.contains('cursorBeforeGhostText') == true)
              ?.commandId,
          word);
      expect(map.defaultBoundCommands, isNot(contains(line)));
      expect(
          map
              .bindingForChord(parseChord('tab')!,
                  matchesWhen: (when) =>
                      when?.contains('inlineSuggestionVisible') == true)
              ?.commandId,
          commit);
    }
  });

  for (final (index, fixture) in fixtures.indexed) {
    testWidgets(
        'reference steps $index match text, caret, callback, remaining preview and undo stops',
        (tester) async {
      final host = InlineHost(tester);
      final events = <InlineAcceptance>[];
      final initial = fixture['initial'] as String;
      final raw = fixture['suggestion'] as String;
      final candidate = raw.replaceAll('\r\n', '\n');
      await host.open(initial,
          bom: true, provider: (_) async => [raw], onAccepted: events.add);
      final doc = host.view.inputWindow.document;
      final version = doc.version;
      final snapshots = [initial];
      await host.trigger();
      expect(host.preview, candidate);
      for (final step in fixture['steps'] as List) {
        final before = snapshots.last;
        final text = before + (step[1] as String);
        final total = text.length - initial.length;
        final rest = candidate.substring(total);
        final kind =
            step[0] == 'word' ? InlineAcceptKind.word : InlineAcceptKind.line;
        if (kind == InlineAcceptKind.word) {
          await host.chord(right, ctrl);
        } else {
          await run(host, line);
        }
        expect(doc.resync().content, text);
        expect(host.widget.controller.text, text);
        expect(host.widget.controller.selection,
            TextSelection.collapsed(offset: text.length));
        expect(host.preview, rest.isEmpty ? null : rest);
        expect(host.visible, rest.isNotEmpty);
        expect(doc.isDirty, true);
        expect(events, hasLength(snapshots.length));
        final event = events.last;
        expect(event.requestVersion, version);
        expect(event.candidate, candidate);
        expect(event.startUtf16, before.length);
        expect(event.endUtf16, text.length);
        expect(event.acceptedLength, total);
        if (rest.isEmpty) {
          expect(event.partial, isNull);
        } else {
          final expectedLength = step.length > 2 ? step[2] as int : total;
          final inserted = (step[1] as String).length;
          expect(event.partial!.length, expectedLength);
          expect(event.partial!.info,
              (kind: kind, acceptedLength: expectedLength));
          expect(event.partial!.stats, (
            characters: inserted,
            ratio: inserted / (inserted + rest.length),
            count: 1,
          ));
        }
        expect(event.kind, rest.isEmpty ? InlineAcceptKind.full : kind);
        snapshots.add(text);
      }
      expect(host.commands.isEnabled(commit), false);
      for (final previous in snapshots.reversed.skip(1)) {
        await run(host, 'editor.undo');
        expect(doc.resync().content, previous);
        expect(host.widget.controller.selection.extentOffset, previous.length);
        expect(host.visible, false);
      }
      expect(doc.isDirty, false);
      expect(events, hasLength(snapshots.length - 1));
    });
  }

  testWidgets(
      'Tab commits only the compatible selected suffix and saves the original BOM and EOL',
      (tester) async {
    final h = InlineHost(tester);
    final events = <InlineAcceptance>[];
    await h.open('A\r\n😀',
        bom: true,
        provider: (_) async => ['foo old', 'else', 'foo new\n  行'],
        onAccepted: events.add);
    await h.trigger();
    await h.chord(right, ctrl);
    expect(h.preview, ' old');
    await h.chord(LogicalKeyboardKey.bracketRight, LogicalKeyboardKey.altLeft);
    expect(h.preview, ' new\n  行');
    final when = KeybindingSet.defaultWhen[commit];
    expect(h.commands.context.matches(when), true);
    for (final key in [
      'editor.hasSelection',
      'editorHoverFocused',
      'editorTabMovesFocus',
      'suggestWidgetVisible'
    ]) {
      expect(h.commands.context.matches(when, overrides: {key: true}), false,
          reason: key);
    }
    await h.chord(tab);
    final doc = h.view.inputWindow.document;
    expect(doc.resync().content, 'A\n😀foo new\n  行');
    expect(events.map((e) => e.kind),
        [InlineAcceptKind.word, InlineAcceptKind.full]);
    expect(events.last.candidate, 'foo new\n  行');
    expect(events.last.startUtf16, 7);
    expect(events.last.acceptedLength, 'foo new\n  行'.length);
    expect(h.visible, false);
    await run(h, saveFileCommandId);
    expect(
        h.source.readAsBytesSync(), utf8.encode('\ufeffA\r\n😀foo new\r\n  行'));
    expect(doc.isDirty, false);
    await run(h, 'editor.undo');
    expect(doc.resync().content, 'A\n😀foo');
    await run(h, 'editor.redo');
    expect(doc.resync().content, 'A\n😀foo new\n  行');
    expect(events, hasLength(2));
  });

  testWidgets(
      'cancel after partial accept leaves only accepted bytes for copy and save',
      (tester) async {
    final h = InlineHost(tester);
    final events = <InlineAcceptance>[];
    await h.open('x',
        provider: (_) async => ['ok hidden'], onAccepted: events.add);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final writes = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await h.trigger();
    await run(h, word);
    expect(h.preview, ' hidden');
    await h.chord(LogicalKeyboardKey.escape);
    expect(h.visible, false);
    expect(writes, isEmpty);
    h.field.setSelection(const TextSelection(baseOffset: 0, extentOffset: 3));
    await tester.pumpAndSettle();
    await h.chord(LogicalKeyboardKey.keyC, ctrl);
    expect(writes, ['xok']);
    await run(h, saveFileCommandId);
    expect(h.source.readAsStringSync(), 'xok');
    expect(events, hasLength(1));
  });

  testWidgets('late obsolete request and IME reentry cannot accept the suffix',
      (tester) async {
    final h = InlineHost(tester);
    final events = <InlineAcceptance>[];
    final stale = Completer<List<String>>();
    int calls = 0;
    await h.open('a',
        provider: (_) async => ++calls == 1 ? stale.future : ['one two'],
        onAccepted: events.add);
    final old = h.commands.execute('${prefix}trigger');
    await tester.pump();
    await h.trigger();
    await run(h, word);
    stale.complete(['WRONG']);
    await old;
    await tester.pumpAndSettle();
    expect(h.preview, ' two');
    h.field.setEditingValue(const TextEditingValue(
        text: 'aone候',
        selection: TextSelection.collapsed(offset: 5),
        composing: TextRange(start: 4, end: 5)));
    await tester.pumpAndSettle();
    expect(h.visible, false);
    expect(h.commands.isEnabled(commit), false);
    expect(h.view.inputWindow.document.resync().content, 'aone');
    expect(events, hasLength(1));
  });

  testWidgets(
      'undo after a partial accept invalidates the remaining candidate and bindings',
      (tester) async {
    final host = InlineHost(tester);
    final seen = <InlineAcceptance>[];
    await host.open('v',
        provider: (_) async => ['alpha beta'], onAccepted: seen.add);
    await host.trigger();
    await run(host, word);
    expect(host.preview, ' beta');
    await run(host, 'editor.undo');
    expect(host.view.inputWindow.document.resync().content, 'v');
    expect(host.visible, false);
    expect(host.preview, isNull);
    expect(host.commands.isEnabled(commit), false);
    expect(seen, hasLength(1));
  });

  testWidgets('indentation and tab-focus settings keep Tab out of acceptance',
      (tester) async {
    final h = InlineHost(tester);
    final events = <InlineAcceptance>[];
    await h.open('',
        provider: (_) async => ['    skipped'], onAccepted: events.add);
    await h.trigger();
    expect(h.visible, true);
    expect(
        h.commands.context.matches(KeybindingSet.defaultWhen[commit]), false);
    await h.chord(tab);
    expect(events, isEmpty);
    expect(h.widget.controller.text, isNot(contains('skipped')));
  });

  testWidgets(
      'focus traversal and accessible navigation guard the shortcuts but not explicit commands',
      (tester) async {
    final h = InlineHost(tester);
    final events = <InlineAcceptance>[];
    await h.open('y',
        config: {
          'editor.tabFocusMode': true,
          'editor.accessibilitySupport': 'on'
        },
        provider: (_) async => ['ok suffix'],
        onAccepted: events.add);
    await h.trigger();
    expect(h.visible, true);
    expect(
        h.commands.context.matches(KeybindingSet.defaultWhen[commit]), false);
    expect(h.commands.context.matches(KeybindingSet.defaultWhen[word]), false);
    await h.chord(tab);
    expect(events, isEmpty);
    expect(h.widget.controller.text, 'y');
    await h.caret(1);
    await h.trigger();
    await run(h, commit);
    expect(h.widget.controller.text, 'yok suffix');
    expect(events.single.kind, InlineAcceptKind.full);
  });

  testWidgets('accepted text alone reaches the second editor view',
      (tester) async {
    final h = InlineHost(tester);
    await h.open('x', provider: (_) async => ['new secret']);
    await run(h, 'workbench.action.splitEditorRight');
    expect(h.input, findsNWidgets(2));
    final editors = tester.widgetList<EditableText>(h.editable);
    editors.last.focusNode.requestFocus();
    await tester.pumpAndSettle();
    tester
        .state<RustTextInputFieldState>(h.input.last)
        .setSelection(const TextSelection.collapsed(offset: 1));
    await tester.pumpAndSettle();
    await h.trigger();
    await run(h, word);
    expect(
        tester
            .widgetList<EditableText>(h.editable)
            .map((e) => e.controller.text),
        ['xnew', 'xnew']);
    expect(
        tester
            .widgetList<RustTextInputField>(h.input)
            .where((w) => w.caretOverlay is InlineGhostText),
        hasLength(1));
  });
}

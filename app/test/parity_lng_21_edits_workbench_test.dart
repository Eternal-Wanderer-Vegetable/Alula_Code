import 'dart:async';

import 'package:alula_app/editor/inline_suggestions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/inline_suggestion_host.dart';

void main() {
  const commit = 'editor.action.inlineSuggest.commit';
  const word = 'editor.action.inlineSuggest.acceptNextWord';
  const preview = ValueKey('inline-ghost-parts');
  const replacement = ValueKey('inline-edit-preview');
  for (final mode in ['prefix', 'subword', 'subwordSmart']) {
    for (final (source, caret, change, inserted, tail) in [
      ('fooBar', 3, const InlineEdit(0, 6, 'fooNextBar'), 'Next', 'NextBar'),
      ('abc', 1, const InlineEdit(0, 3, 'a_b_c'), '__', '_b_c'),
      ('go()', 2, const InlineEdit(2, 2, 'Now'), 'Now', 'Now()'),
    ]) {
      testWidgets(
          '$mode $source shows only inserted spans, one undo restores source',
          (tester) async {
        final h = InlineHost(tester);
        await h.open(source, mode: mode, editProvider: (_) async => [change]);
        await h.caret(caret);
        final doc = h.view.inputWindow.document;
        final version = doc.version;
        await h.trigger();
        expect(doc.version, version);
        expect(h.widget.controller.text, source);
        if (mode == 'prefix' && source != 'go()') {
          expect(h.visible, false);
          expect(h.commands.isEnabled(commit), false);
          return;
        }
        expect(h.preview, inserted);
        expect(tester.widget<Text>(find.byKey(preview)).textSpan!.toPlainText(),
            tail);
        expect(find.byKey(replacement), findsNothing);
        await h.chord(LogicalKeyboardKey.tab);
        expect(
            doc.resync().content,
            source.replaceRange(
                change.startUtf16, change.endUtf16, change.text));
        expect(h.visible, false);
        await h.commands.execute('editor.undo');
        await tester.pumpAndSettle();
        expect(doc.resync().content, source);
        expect(doc.isDirty, false);
        expect(h.source.readAsStringSync(), source);
      });
    }
  }
  testWidgets(
      'accepting a part rebases the next insertion and keeps undo boundaries',
      (tester) async {
    final events = <InlineAcceptance>[];
    final h = InlineHost(tester);
    await h.open('abc',
        editProvider: (_) async => [const InlineEdit(0, 3, 'a_b_c')],
        onAccepted: events.add);
    await h.caret(1);
    await h.trigger();
    await h.commands.execute(word);
    await tester.pumpAndSettle();
    expect(h.widget.controller.text, 'a_bc');
    expect(events.single.partial!.length, 2);
    expect(events.single.partial!.stats.characters, 1);
    expect(h.preview, '_');
    await h.chord(LogicalKeyboardKey.tab);
    expect(h.widget.controller.text, 'a_b_c');
    expect(events, hasLength(2));
    expect(events.last.kind, InlineAcceptKind.full);
    expect(events.last.partial, isNull);
    expect(events.last.acceptedLength, 5);
    for (final text in ['a_bc', 'abc']) {
      await h.commands.execute('editor.undo');
      await tester.pumpAndSettle();
      expect(h.widget.controller.text, text);
    }
  });
  testWidgets(
      'a replacement needs explicit preview and cancels on blur or Escape',
      (tester) async {
    final h = InlineHost(tester);
    var explicit = false;
    await h.open('old\r\n😀',
        bom: true,
        editProvider: (_) async => [
              InlineEdit(0, 3, 'new', isInlineEdit: explicit),
              const InlineEdit(5, 6, 'invalid', isInlineEdit: true),
              const InlineEdit(-1, 10, 'outside', isInlineEdit: true),
            ]);
    final disk = h.source.readAsBytesSync();
    await h.caret(1);
    final doc = h.view.inputWindow.document;
    final version = doc.version;
    await h.trigger();
    expect(h.visible, isFalse);
    explicit = true;
    await h.trigger();
    expect(h.preview, isNull);
    expect(find.byKey(replacement), findsOneWidget);
    await h.chord(LogicalKeyboardKey.escape);
    expect(find.byKey(replacement), findsNothing);
    await h.trigger();
    h.widget.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(h.visible, false);
    expect(doc.version, version);
    await h.caret(1);
    await h.trigger();
    await h.commands.execute(commit);
    await tester.pumpAndSettle();
    expect(doc.resync().content, 'new\n😀');
    await h.commands.execute('editor.undo');
    await tester.pumpAndSettle();
    expect(doc.resync().content, 'old\n😀');
    expect(h.source.readAsBytesSync(), disk);
  });
  testWidgets('stale range proposals after movement never reappear',
      (tester) async {
    final h = InlineHost(tester);
    final result = Completer<List<InlineEdit>>();
    await h.open('old', editProvider: (_) => result.future);
    final request = h.commands.execute('editor.action.inlineSuggest.trigger');
    await tester.pump();
    h.field.setSelection(const TextSelection.collapsed(offset: 1));
    await tester.pump();
    result.complete([const InlineEdit(0, 3, 'new', isInlineEdit: true)]);
    await request;
    await tester.pumpAndSettle();
    expect(h.visible, false);
    expect(h.widget.controller.text, 'old');
  });
}

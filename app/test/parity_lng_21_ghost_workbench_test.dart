import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/editor/inline_suggestions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/inline_suggestion_host.dart';

void main() {
  final fixture = jsonDecode(
      File('../tools/vscode-parity/fixtures/lng-21-ghost.json')
          .readAsStringSync()) as Map<String, dynamic>;
  List<String> candidates(String key) => (fixture[key] as List).cast<String>();
  const alt = LogicalKeyboardKey.altLeft;
  const next = LogicalKeyboardKey.bracketRight;
  const prev = LogicalKeyboardKey.bracketLeft;
  const escape = LogicalKeyboardKey.escape;
  final first = find.byKey(const ValueKey('inline-ghost-first'));
  final rest = find.byKey(const ValueKey('inline-ghost-rest'));

  test('bounded insertion protocol normalizes once before deduplication', () {
    expect(
        inlineCandidates(
            ['x\r\ny', 'x\ny', '\u0000', '\n' * 13, 'x' * 4097, '']),
        ['x\ny']);
    expect(inlineCandidates(List.generate(33, (i) => '$i')), hasLength(16));
  });

  testWidgets('no default provider and no phantom editing state',
      (tester) async {
    final host = InlineHost(tester);
    await host.open('none');
    await host.trigger();
    expect(host.visible, false);
    expect(first, findsNothing);
    expect(
        host.commands.isEnabled('editor.action.inlineSuggest.showNext'), false);
    expect(host.view.inputWindow.document.isDirty, false);
  });

  testWidgets(
      'UTF-16 replay paints and cycles without editing even across CRLF and BOM',
      (tester) async {
    final h = InlineHost(tester);
    final initial = fixture['initial'] as String;
    final offset = fixture['offsetUtf16'] as int;
    final requests = <InlineSuggestionRequest>[];
    await h.open(initial, bom: true, provider: (req) async {
      requests.add(req);
      return candidates(req.offsetUtf16 == offset ? 'items' : 'atBlank');
    });
    final bytes = h.source.readAsBytesSync();
    final doc = h.view.inputWindow.document;
    final version = doc.version;
    final original = doc.resync().content;
    expect(original, initial.replaceAll('\r\n', '\n'));
    await h.caret(offset);
    final value = h.widget.controller.value;
    await h.trigger();
    expect(requests.single.offsetUtf16, offset);
    expect(requests.single.explicit, true);
    expect(h.preview, 'tail');
    expect(tester.widget<Text>(first).data, 'tail');
    final anchor = tester.getTopLeft(first);
    expect(h.commands.context['cursorBeforeGhostText'], true);
    await h.chord(next, alt);
    expect(h.preview, ' {\n\tone\n}');
    expect(tester.widget<Text>(rest).data, '    one\n}');
    expect(tester.getTopLeft(rest).dy, greaterThan(anchor.dy));
    expect(tester.getTopLeft(rest).dx, lessThan(anchor.dx));
    await h.chord(next, alt);
    expect(h.preview, '\n  child');
    expect(tester.widget<Text>(rest).data, '  child');
    await h.chord(next, alt);
    expect(h.preview, 'tail');
    await h.chord(prev, alt);
    expect(h.preview, '\n  child');
    expect(h.widget.controller.value, value);
    expect(doc.version, version);
    expect(doc.isDirty, false);
    expect(h.commands.context['editorDirty'], false);
    expect(doc.resync().content, original);
    expect(h.source.readAsBytesSync(), bytes);
    await h.chord(escape);
    expect(h.visible, false);
    expect(rest, findsNothing);
    await h.caret(original.length);
    await h.trigger();
    expect(h.commands.context['inlineSuggestionHasIndentation'], true);
    expect(h.commands.context['inlineSuggestionHasIndentationLessThanTabSize'],
        false);
    await h.chord(next, alt);
    expect(h.commands.context['inlineSuggestionHasIndentationLessThanTabSize'],
        true);
    await h.chord(next, alt);
    expect(h.commands.context['inlineSuggestionHasIndentationLessThanTabSize'],
        false);
    h.field.setSelection(const TextSelection(baseOffset: 0, extentOffset: 2));
    await tester.pumpAndSettle();
    await h.trigger();
    expect(h.visible, false);
    await h.caret(2);
    await h.trigger();
    expect(requests, hasLength(2));
  });

  testWidgets(
      'live disable drops a visible session and the next explicit request',
      (tester) async {
    final h = InlineHost(tester);
    var calls = 0;
    await h.open('x', provider: (req) async {
      calls++;
      return ['y'];
    });
    await h.trigger();
    expect(h.visible, true);
    h.settings
        .writeAsStringSync(jsonEncode({'editor.inlineSuggest.enabled': false}));
    for (int i = 0; i < 120 && h.visible; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    expect(h.visible, false);
    await h.trigger();
    expect(calls, 1);
  });

  testWidgets(
      'switching documents cancels pending requests even at equal offsets',
      (tester) async {
    final h = InlineHost(tester);
    final stale = Completer<List<String>>();
    bool cancelled = false;
    await h.open('ghost', provider: (req) async {
      unawaited(req.cancelled.then((_) => cancelled = true));
      return stale.future;
    });
    final pending = h.commands.execute('editor.action.inlineSuggest.trigger');
    await tester.pump();
    await tester.tap(find.text('other.txt').first);
    await tester.pumpAndSettle();
    stale.complete(['lost']);
    await pending;
    await tester.pumpAndSettle();
    expect(cancelled, true);
    expect(h.widget.controller.text, 'other');
    expect(h.visible, false);
    expect(first, findsNothing);
  });

  testWidgets('disabled setting blocks even explicit requests', (tester) async {
    final h = InlineHost(tester);
    var calls = 0;
    await h.open('x', config: {'editor.inlineSuggest.enabled': false},
        provider: (req) async {
      calls++;
      return ['bad'];
    });
    await h.trigger();
    expect(calls, 0);
    expect(h.visible, false);
  });

  testWidgets(
      'blur, cancellation, superseded replies and IME never resurrect preview',
      (tester) async {
    final h = InlineHost(tester);
    final late = Completer<List<String>>();
    var cancelled = false;
    var count = 0;
    await h.open('x', provider: (req) async {
      count++;
      if (count == 1) {
        unawaited(req.cancelled.then((_) => cancelled = true));
        return late.future;
      }
      return req.explicit ? ['new'] : [];
    });
    final pending = h.commands.execute('editor.action.inlineSuggest.trigger');
    await tester.pump();
    await h.chord(escape);
    late.complete(['stale']);
    await pending;
    expect(cancelled, true);
    expect(h.visible, false);
    await h.trigger();
    expect(h.preview, 'new');
    h.widget.focusNode.unfocus();
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    expect(h.visible, false);
    await h.caret(1);
    await h.trigger();
    h.field.setEditingValue(const TextEditingValue(
        text: 'xy',
        selection: TextSelection.collapsed(offset: 2),
        composing: TextRange(start: 1, end: 2)));
    await tester.pumpAndSettle();
    await h.trigger();
    expect(h.visible, false);
    expect(count, 3);
  });

  testWidgets(
      'ordinary suggestions own the popup and typed edits invalidate the old version',
      (tester) async {
    final h = InlineHost(tester);
    final seen = <bool>[];
    await h.open('apple ap', provider: (req) async {
      seen.add(req.explicit);
      return req.explicit ? ['ples'] : [];
    });
    await h.trigger();
    expect(h.visible, true);
    final invoked = h.commands.execute('editor.completion');
    for (var i = 0;
        i < 120 && h.commands.context['suggestWidgetVisible'] != true;
        i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(h.commands.context['suggestWidgetVisible'], true);
    await invoked;
    await tester.pumpAndSettle();
    expect(h.visible, false);
    expect(h.commands.context['suggestWidgetVisible'], true);
    await h.trigger();
    expect(h.visible, false);
    await h.chord(escape);
    await h.trigger();
    expect(h.visible, true);
    h.field.setEditingValue(const TextEditingValue(
        text: 'apple az', selection: TextSelection.collapsed(offset: 8)));
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(h.visible, false);
    expect(seen, [true, true, false]);
    expect(h.view.inputWindow.document.isDirty, true);
  });
}

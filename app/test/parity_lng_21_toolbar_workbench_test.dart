import 'dart:convert';

import 'package:alula_app/editor/inline_suggestions.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/inline_suggestion_host.dart';

void main() {
  const key = 'editor.inlineSuggest.showToolbar';
  const command = 'editor.action.inlineSuggest.';
  const toggle = 'toggleAlwaysShowToolbar';
  final toolbar = find.byKey(const ValueKey('inline-toolbar'));
  Finder action(String id) => find.byKey(ValueKey('inline-action-$id'));

  testWidgets(
      'the onHover toolbar stays open under the pointer and persists its pin',
      (tester) async {
    final h = InlineHost(tester);
    await h.open('abc', provider: (_) async => ['foo bar\nline']);
    expect(h.commands.isEnabled('${command}showToolbar'), false);
    expect(h.commands.isEnabled('${command}jump'), false);
    await h.trigger();
    expect(toolbar, findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(
        tester.getCenter(find.byKey(const ValueKey('inline-ghost-hover'))));
    await tester.pumpAndSettle();
    expect(toolbar, findsOneWidget);
    await mouse.moveTo(tester.getCenter(action(toggle)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(toolbar, findsOneWidget);
    await tester.tap(action(toggle));
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    expect(jsonDecode(h.settings.readAsStringSync())[key], 'always');
    expect(toolbar, findsOneWidget);
    expect(h.widget.focusNode.hasFocus, true);
    await tester.tap(action('acceptNextWord'));
    await tester.pumpAndSettle();
    expect(h.widget.controller.text, 'abcfoo');
    await tester.tap(action('acceptNextLine'));
    await tester.pumpAndSettle();
    expect(h.widget.controller.text, 'abcfoo bar\n');
    await tester.tap(action('commit'));
    await tester.pumpAndSettle();
    expect(h.widget.controller.text, 'abcfoo bar\nline');
    expect(toolbar, findsNothing);
    expect(h.widget.focusNode.hasFocus, true);
    await h.trigger();
    expect(toolbar, findsOneWidget);
    await h.commands.execute(command + toggle);
    await tester.pumpAndSettle();
    expect(jsonDecode(h.settings.readAsStringSync())[key], 'onHover');
    expect(toolbar, findsNothing);
    expect(h.source.readAsStringSync(), 'abc');
  });

  testWidgets('keyboard menu cycles actions, closes independently and accepts',
      (tester) async {
    final h = InlineHost(tester);
    await h.open('a', provider: (_) async => ['one two']);
    await h.trigger();
    await h.chord(LogicalKeyboardKey.f10, LogicalKeyboardKey.altLeft);
    expect(toolbar, findsOneWidget);
    await h.chord(LogicalKeyboardKey.escape);
    expect(toolbar, findsNothing);
    expect(h.visible, true);
    await h.chord(LogicalKeyboardKey.f10, LogicalKeyboardKey.altLeft);
    await h.chord(LogicalKeyboardKey.arrowRight);
    expect(find.text('接受下一个词'), findsOneWidget);
    await h.chord(LogicalKeyboardKey.enter);
    expect(h.widget.controller.text, 'aone');
    expect(h.preview, ' two');
    expect(h.widget.focusNode.hasFocus, isTrue);
    await h.chord(LogicalKeyboardKey.escape);
    expect(h.visible, false);
  });

  testWidgets(
      'inline edit jump targets the original start without modifying text',
      (tester) async {
    final h = InlineHost(tester);
    await h.open('abc old here',
        config: {key: 'always'},
        editProvider: (_) async =>
            [const InlineEdit(4, 7, 'new', isInlineEdit: true)]);
    await h.trigger();
    expect(action('acceptNextWord'), findsNothing);
    expect(action('jump'), findsOneWidget);
    await tester.tap(action('jump'));
    await tester.pumpAndSettle();
    expect(h.widget.controller.selection.extentOffset, 4);
    expect(h.widget.controller.text, 'abc old here');
    expect(h.widget.focusNode.hasFocus, true);
    expect(h.visible, true);
    await tester.tap(action('hide'));
    await tester.pumpAndSettle();
    expect(toolbar, findsNothing);
    expect(h.widget.focusNode.hasFocus, true);
    expect(h.widget.controller.text, 'abc old here');
  });

  for (final disabled in [true, false]) {
    testWidgets('no toolbar for disabled=$disabled with never or empty results',
        (tester) async {
      final h = InlineHost(tester);
      var empty = true;
      await h.open('x',
          config: {
            'editor.inlineSuggest.enabled': !disabled,
            key: disabled ? 'always' : 'never'
          },
          provider: (_) async => empty ? [] : ['foo']);
      await h.trigger();
      expect(toolbar, findsNothing);
      expect(h.visible, false);
      empty = false;
      await h.trigger();
      expect(h.visible, !disabled);
      expect(h.commands.isEnabled('${command}showToolbar'), false);
      expect(h.commands.isEnabled('${command}jump'), false);
      expect(toolbar, findsNothing);
      expect(h.widget.controller.text, 'x');
      if (!disabled) {
        await h.commands.execute(command + toggle);
        await tester.pumpAndSettle();
        expect(jsonDecode(h.settings.readAsStringSync())[key], 'always');
        expect(toolbar, findsOneWidget);
      }
    });
  }
}

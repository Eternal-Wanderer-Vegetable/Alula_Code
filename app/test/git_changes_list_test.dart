import 'dart:async';

import 'package:alula_app/git/git_changes_list.dart';
import 'package:alula_app/git/git_cli.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

GitStatusEntry entry(String path, {bool staged = false, String? origPath}) =>
    GitStatusEntry(
        x: staged ? 'M' : ' ',
        y: staged ? ' ' : 'M',
        path: path,
        origPath: origPath);

Finder row(String path, {bool staged = false}) =>
    find.byKey(ValueKey('git-${staged ? 's' : 'w'}-$path'));

bool focused(WidgetTester tester, String path, {bool staged = false}) => tester
    .widget<Semantics>(
        find.byKey(ValueKey('git-focus-${staged ? 's' : 'w'}-$path')))
    .properties
    .focused!;

FocusNode listFocus(WidgetTester tester) => tester
    .widget<Focus>(find.byKey(const ValueKey('git-changes-list-focus')))
    .focusNode!;

Future<void> focusList(WidgetTester tester) async {
  listFocus(tester).requestFocus();
  await tester.pump();
}

Widget surface({
  required List<GitStatusEntry> entries,
  Future<void> Function(GitStatusEntry, {required bool preserveFocus})? onOpen,
  Future<void> Function(String)? onStage,
  Future<void> Function(String)? onUnstage,
  void Function(bool)? onOpenSide,
  Widget? sibling,
  double height = 180,
  TargetPlatform? platform,
}) =>
    MaterialApp(
      theme: ThemeData.dark(useMaterial3: true).copyWith(platform: platform),
      home: Scaffold(
        body: Column(children: [
          SizedBox(
            width: 400,
            height: height,
            child: GitChangesList(
              entries: entries,
              onOpen: (entry, {required preserveFocus, required staged}) async {
                onOpenSide?.call(staged);
                await onOpen?.call(entry, preserveFocus: preserveFocus);
              },
              onStage: onStage ?? (_) async {},
              onUnstage: onUnstage ?? (_) async {},
            ),
          ),
          if (sibling != null) sibling,
        ]),
      ),
    );

void main() {
  testWidgets('Enter and Space select focused row and pass preserveFocus',
      (tester) async {
    final opened = <(String, bool)>[];
    final actions = <String>[];
    await tester.pumpWidget(surface(
      entries: [entry('alpha.txt'), entry('beta.txt')],
      onOpen: (entry, {required preserveFocus}) async =>
          opened.add((entry.path, preserveFocus)),
      onStage: (path) async => actions.add(path),
      onUnstage: (path) async => actions.add(path),
    ));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(focused(tester, 'alpha.txt'), isTrue,
        reason: 'Initial Up focuses the first row');
    expect(tester.widget<ListTile>(row('alpha.txt')).selected, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester.widget<ListTile>(row('alpha.txt')).selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(focused(tester, 'beta.txt'), isTrue);
    expect(tester.widget<ListTile>(row('alpha.txt')).selected, isTrue);
    expect(tester.widget<ListTile>(row('beta.txt')).selected, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(tester.widget<ListTile>(row('alpha.txt')).selected, isFalse);
    expect(tester.widget<ListTile>(row('beta.txt')).selected, isTrue);
    expect(listFocus(tester).hasPrimaryFocus, isTrue);
    expect(opened, [('alpha.txt', false), ('beta.txt', true)]);
    expect(actions, isEmpty);
  });

  testWidgets('Enter from a focused row preserves its async focus owner',
      (tester) async {
    final pending = Completer<void>();
    final destination = FocusNode();
    addTearDown(destination.dispose);
    FocusNode? source;
    await tester.pumpWidget(surface(
      entries: [entry('alpha.txt')],
      sibling: TextButton(
          focusNode: destination, onPressed: () {}, child: const Text('Diff')),
      onOpen: (_, {required preserveFocus}) async {
        expect(preserveFocus, isFalse);
        source = FocusManager.instance.primaryFocus;
        await pending.future;
        if (FocusManager.instance.primaryFocus == source) {
          destination.requestFocus();
        }
      },
    ));
    final rowFocus = Focus.of(tester.element(find.text('alpha.txt')));
    rowFocus.requestFocus();
    await tester.pump();
    expect(rowFocus.hasPrimaryFocus, isTrue);
    expect(listFocus(tester).hasPrimaryFocus, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    pending.complete();
    await tester.pump();
    await tester.pump();
    expect(destination.hasPrimaryFocus, isTrue,
        reason: 'Internal focus normalization must not defeat the open guard');
  });

  testWidgets('pending Space never reclaims deliberate external focus',
      (tester) async {
    final pending = Completer<void>();
    final other = FocusNode();
    addTearDown(other.dispose);
    await tester.pumpWidget(surface(
      entries: [entry('alpha.txt')],
      sibling: TextButton(
          focusNode: other, onPressed: () {}, child: const Text('Other')),
      onOpen: (_, {required preserveFocus}) {
        expect(preserveFocus, isTrue);
        return pending.future;
      },
    ));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(listFocus(tester).hasPrimaryFocus, isTrue);
    await tester.tap(find.text('Other'));
    other.requestFocus();
    await tester.pump();
    expect(other.hasPrimaryFocus, isTrue);
    pending.complete();
    await tester.pump();
    expect(other.hasPrimaryFocus, isTrue);
    expect(listFocus(tester).hasFocus, isFalse);
  });

  testWidgets('hover leaves focus, selection and keyboard target unchanged',
      (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(surface(
      entries: [entry('alpha.txt'), entry('beta.txt')],
      onOpen: (entry, {required preserveFocus}) async => opened.add(entry.path),
    ));
    await tester.tap(row('alpha.txt'));
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 500));
    await mouse.moveTo(tester.getCenter(row('beta.txt')));
    await tester.pump();
    expect(focused(tester, 'alpha.txt'), isTrue);
    expect(focused(tester, 'beta.txt'), isFalse);
    expect(tester.widget<ListTile>(row('alpha.txt')).selected, isTrue);
    expect(tester.widget<ListTile>(row('beta.txt')).selected, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, ['alpha.txt', 'alpha.txt']);
    await mouse.removePointer();
  });

  testWidgets('Shift navigation previews a singleton without taking focus',
      (tester) async {
    final opened = <(String, bool)>[];
    final actions = <String>[];
    await tester.pumpWidget(surface(
      entries: [entry('alpha.txt'), entry('beta.txt')],
      onOpen: (entry, {required preserveFocus}) async =>
          opened.add((entry.path, preserveFocus)),
      onStage: (path) async => actions.add(path),
    ));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(focused(tester, 'beta.txt'), isTrue);
    expect(tester.widget<ListTile>(row('beta.txt')).selected, isTrue);
    expect(tester.widget<ListTile>(row('alpha.txt')).selected, isFalse);
    expect(opened, [('beta.txt', true)]);
    expect(actions, isEmpty);

    for (final modifier in [
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.metaLeft,
    ]) {
      await tester.sendKeyDownEvent(modifier);
      for (final key in [
        LogicalKeyboardKey.arrowDown,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.home,
        LogicalKeyboardKey.end,
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.space,
      ]) {
        await tester.sendKeyEvent(key);
      }
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
      expect(focused(tester, 'beta.txt'), isTrue);
      expect(tester.widget<ListTile>(row('beta.txt')).selected, isTrue);
    }
    expect(opened, [('beta.txt', true)]);
    expect(actions, isEmpty);
  });

  for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
    testWidgets('Control-click toggles resources on $platform', (tester) async {
      final opened = <String>[];
      await tester.pumpWidget(surface(
        platform: platform,
        entries: [entry('a'), entry('b'), entry('c')],
        onOpen: (entry, {required preserveFocus}) async =>
            opened.add(entry.path),
      ));
      await tester.tap(row('a'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(row('b'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(tester.widget<ListTile>(row('a')).selected, isTrue);
      expect(tester.widget<ListTile>(row('b')).selected, isTrue);
      expect(focused(tester, 'b'), isTrue);
      expect(opened, ['a']);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.tap(row('a'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(tester.widget<ListTile>(row('a')).selected, isFalse);
      expect(tester.widget<ListTile>(row('b')).selected, isTrue);
      expect(focused(tester, 'a'), isTrue);
      expect(opened, ['a']);
    });
  }

  testWidgets('Command-click toggles resources on macOS', (tester) async {
    final opened = <String>[];
    await tester.pumpWidget(surface(
      platform: TargetPlatform.macOS,
      entries: [entry('a'), entry('b')],
      onOpen: (entry, {required preserveFocus}) async => opened.add(entry.path),
    ));
    await tester.tap(row('a'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.tap(row('b'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();
    expect(tester.widget<ListTile>(row('a')).selected, isTrue);
    expect(tester.widget<ListTile>(row('b')).selected, isTrue);
    expect(focused(tester, 'b'), isTrue);
    expect(opened, ['a']);
  });

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.macOS,
  ]) {
    testWidgets('foreign modifier click does not open or select on $platform',
        (tester) async {
      final opened = <String>[];
      await tester.pumpWidget(surface(
        platform: platform,
        height: 300,
        entries: [entry('a'), entry('b')],
        onOpen: (entry, {required preserveFocus}) async =>
            opened.add(entry.path),
      ));
      await tester.tap(row('a'));
      final foreign = platform == TargetPlatform.macOS
          ? LogicalKeyboardKey.controlLeft
          : LogicalKeyboardKey.metaLeft;
      await tester.sendKeyDownEvent(foreign);
      await tester.tap(row('b'));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(row('b'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(foreign);
      await tester.pump();
      expect(tester.widget<ListTile>(row('a')).selected, isTrue);
      expect(tester.widget<ListTile>(row('b')).selected, isFalse);
      expect(opened, ['a']);
    });
  }

  testWidgets('Shift-click replaces only the anchor run and preserves islands',
      (tester) async {
    await tester.pumpWidget(surface(
      height: 600,
      entries: List.generate(9, (i) => entry('$i')),
    ));
    Future<void> click(String path, LogicalKeyboardKey? modifier) async {
      await tester.ensureVisible(row(path));
      if (modifier != null) await tester.sendKeyDownEvent(modifier);
      await tester.tap(row(path));
      if (modifier != null) await tester.sendKeyUpEvent(modifier);
    }

    await click('1', null);
    await click('4', LogicalKeyboardKey.controlLeft);
    await click('5', LogicalKeyboardKey.controlLeft);
    await click('8', LogicalKeyboardKey.controlLeft);
    await click('4', LogicalKeyboardKey.controlLeft);
    await click('4', LogicalKeyboardKey.controlLeft);
    await click('3', LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    for (final index in [1, 3, 4, 8]) {
      expect(tester.widget<ListTile>(row('$index')).selected, isTrue,
          reason: 'resource $index remains selected');
    }
    for (final index in [0, 2, 5, 6, 7]) {
      expect(tester.widget<ListTile>(row('$index')).selected, isFalse,
          reason: 'resource $index is outside the resulting selection');
    }
    expect(focused(tester, '3'), isTrue);
  });

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.linux,
    TargetPlatform.macOS,
  ]) {
    testWidgets('toggle plus Shift uses range selection on $platform',
        (tester) async {
      final opened = <String>[];
      await tester.pumpWidget(surface(
        platform: platform,
        height: 300,
        entries: List.generate(5, (i) => entry('$i')),
        onOpen: (entry, {required preserveFocus}) async =>
            opened.add(entry.path),
      ));
      final modifier = platform == TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.tap(row('1'));
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.tap(row('3'));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        expect(tester.widget<ListTile>(row('$i')).selected, i >= 1 && i <= 3);
      }
      expect(opened, ['1']);
    });
  }

  testWidgets('modifier selection moves keyboard focus from an outside control',
      (tester) async {
    final outside = FocusNode();
    addTearDown(outside.dispose);
    final opened = <(String, bool)>[];
    await tester.pumpWidget(surface(
      platform: TargetPlatform.windows,
      entries: [entry('a'), entry('b')],
      sibling: TextButton(
          focusNode: outside, onPressed: () {}, child: const Text('Outside')),
      onOpen: (entry, {required preserveFocus}) async =>
          opened.add((entry.path, preserveFocus)),
    ));
    outside.requestFocus();
    await tester.pump();
    expect(outside.hasPrimaryFocus, isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row('b'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(listFocus(tester).hasFocus, isTrue);
    expect(opened, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(opened, [('b', true)]);
  });

  testWidgets('refresh prunes multiselection and remaps staged resources',
      (tester) async {
    var entries = [entry('a'), entry('b'), entry('c')];
    Future<void> rebuild() => tester.pumpWidget(surface(
          entries: entries,
          height: 300,
          platform: TargetPlatform.windows,
        ));
    await rebuild();
    await tester.tap(row('a'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row('b'));
    await tester.tap(row('c'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    entries = [entry('c', staged: true), entry('a')];
    await rebuild();
    expect(row('b'), findsNothing);
    expect(tester.widget<ListTile>(row('a')).selected, isTrue);
    expect(tester.widget<ListTile>(row('c', staged: true)).selected, isTrue);
    expect(focused(tester, 'c', staged: true), isTrue);
    entries = [];
    await rebuild();
    expect(find.byType(ListTile), findsNothing);
    entries = [entry('b')];
    await rebuild();
    expect(tester.widget<ListTile>(row('b')).selected, isFalse);
    expect(focused(tester, 'b'), isFalse);
  });

  testWidgets('multiselection never batches an explicit row action',
      (tester) async {
    final staged = <String>[];
    final unstaged = <String>[];
    await tester.pumpWidget(surface(
      platform: TargetPlatform.windows,
      height: 300,
      entries: [entry('indexed', staged: true), entry('a'), entry('b')],
      onStage: (path) async => staged.add(path),
      onUnstage: (path) async => unstaged.add(path),
    ));
    await tester.tap(row('a'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row('b'));
    await tester.tap(row('indexed', staged: true));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('git-action-w-b')));
    await tester.pump();
    expect(staged, ['b']);
    expect(unstaged, isEmpty);
    await tester.tap(find.byKey(const ValueKey('git-action-s-indexed')));
    await tester.pump();
    expect(staged, ['b']);
    expect(unstaged, ['indexed']);
    expect(tester.widget<ListTile>(row('a')).selected, isTrue);
    expect(tester.widget<ListTile>(row('b')).selected, isTrue);
  });

  testWidgets('Shift arrows grow, shrink, remove, and stop at boundaries',
      (tester) async {
    await tester.pumpWidget(surface(
      entries: List.generate(4, (i) => entry('$i')),
    ));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(focused(tester, '1'), isTrue);
    expect(tester.widget<ListTile>(row('1')).selected, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(focused(tester, '2'), isTrue);
    expect(tester.widget<ListTile>(row('1')).selected, isTrue);
    expect(tester.widget<ListTile>(row('2')).selected, isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(focused(tester, '1'), isTrue);
    expect(tester.widget<ListTile>(row('1')).selected, isTrue);
    expect(tester.widget<ListTile>(row('2')).selected, isFalse);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(focused(tester, '0'), isTrue);
    expect(tester.widget<ListTile>(row('0')).selected, isTrue);
    expect(tester.widget<ListTile>(row('2')).selected, isFalse);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(focused(tester, '0'), isTrue);
    expect(tester.widget<ListTile>(row('0')).selected, isTrue);
    expect(tester.widget<ListTile>(row('2')).selected, isFalse);
  });

  testWidgets('select all previews a singleton and keeps focus and anchor',
      (tester) async {
    final opened = <(String, bool)>[];
    await tester.pumpWidget(surface(
      platform: TargetPlatform.windows,
      entries: [entry('only')],
      onOpen: (entry, {required preserveFocus}) async =>
          opened.add((entry.path, preserveFocus)),
    ));
    await focusList(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(opened, [('only', true)]);
    expect(listFocus(tester).hasPrimaryFocus, isTrue);
    expect(focused(tester, 'only'), isFalse);
    expect(tester.widget<ListTile>(row('only')).selected, isTrue);
  });

  testWidgets(
      'select all is scoped to list focus and Enter collapses selection',
      (tester) async {
    final opened = <(String, bool)>[];
    await tester.pumpWidget(surface(
      entries: List.generate(30, (i) => entry('$i')),
      onOpen: (entry, {required preserveFocus}) async =>
          opened.add((entry.path, preserveFocus)),
      sibling: TextButton(onPressed: () {}, child: const Text('Outside')),
    ));
    await tester.tap(find.text('Outside'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(tester.widget<ListTile>(row('0')).selected, isFalse,
        reason: 'select all is ignored outside list focus');

    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(tester.widget<ListTile>(row('0')).selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('git-focus-w-29')), findsOneWidget);
    expect(focused(tester, '29'), isTrue);
    final scroll = tester
        .widget<ListView>(find.byKey(const ValueKey('git-changes-list')))
        .controller!;
    expect(tester.widget<ListTile>(row('29')).selected, isTrue,
        reason: 'select-all includes offscreen resources');
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(row('0')).selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester.widget<ListTile>(row('29')).selected, isTrue);
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(tester.widget<ListTile>(row('0')).selected, isFalse);
    expect(opened, [('29', false)]);
  });

  testWidgets(
      'focused action activates once; navigation transfers focus to list',
      (tester) async {
    final opened = <String>[];
    final staged = <String>[];
    final unstaged = <String>[];
    await tester.pumpWidget(surface(
      entries: [
        entry('indexed.txt', staged: true),
        entry('alpha.txt'),
        entry('beta.txt')
      ],
      height: 240,
      onOpen: (entry, {required preserveFocus}) async => opened.add(entry.path),
      onStage: (path) async => staged.add(path),
      onUnstage: (path) async => unstaged.add(path),
    ));
    FocusNode actionFocus(String path, {bool staged = false}) {
      final button =
          find.byKey(ValueKey('git-action-${staged ? 's' : 'w'}-$path'));
      final icon = find.descendant(of: button, matching: find.byType(Icon));
      return Focus.of(tester.element(icon));
    }

    actionFocus('alpha.txt').requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.space);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.space);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(staged, ['alpha.txt', 'alpha.txt']);
    expect(opened, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(listFocus(tester).hasPrimaryFocus, isTrue);
    expect(focused(tester, 'beta.txt'), isTrue);
    expect(tester.widget<ListTile>(row('beta.txt')).selected, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, ['beta.txt']);

    actionFocus('indexed.txt', staged: true).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(unstaged, ['indexed.txt']);
    expect(opened, ['beta.txt']);
  });

  testWidgets('arrows, Home and End reveal focus across section headers',
      (tester) async {
    final entries = List.generate(
        40,
        (i) => entry('file-$i.txt',
            staged: i < 2, origPath: i == 39 ? 'old.txt' : null));
    await tester.pumpWidget(surface(entries: entries));
    await focusList(tester);
    final viewport =
        tester.getRect(find.byKey(const ValueKey('git-changes-list')));
    Future<void> expectVisible(String path, {bool staged = false}) async {
      await tester.pumpAndSettle();
      final target = tester.getRect(row(path, staged: staged));
      expect(target.top, greaterThanOrEqualTo(viewport.top));
      expect(target.bottom, lessThanOrEqualTo(viewport.bottom));
      expect(focused(tester, path, staged: staged), isTrue);
      expect(
          tester.widget<ListTile>(row(path, staged: staged)).selected, isFalse);
    }

    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await expectVisible('file-39.txt');
    await tester.sendKeyEvent(LogicalKeyboardKey.home);
    await expectVisible('file-0.txt', staged: true);
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await expectVisible('file-12.txt');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await expectVisible('file-11.txt');
    expect(tester.takeException(), isNull);
  });

  testWidgets('unchanged parent rebuild preserves manual list scrolling',
      (tester) async {
    final entries = List.generate(40, (i) => entry('file-$i.txt'));
    await tester.pumpWidget(surface(entries: entries));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    final list = find.byKey(const ValueKey('git-changes-list'));
    await tester.drag(list, const Offset(0, -500));
    await tester.pumpAndSettle();
    final scroll = tester.widget<ListView>(list).controller!;
    final before = scroll.offset;
    expect(before, greaterThan(0));
    await tester.pumpWidget(surface(entries: entries));
    await tester.pump();
    expect(scroll.offset, before,
        reason: 'Unrelated rebuilds must not reveal an offscreen focused row');
    expect(listFocus(tester).hasFocus, isTrue);
  });

  testWidgets(
      'focus and selection independently survive updates and clear on removal',
      (tester) async {
    var entries = [entry('alpha.txt'), entry('beta.txt')];
    final opened = <String>[];
    Future<void> rebuild() => tester.pumpWidget(surface(
          entries: entries,
          onOpen: (entry, {required preserveFocus}) async =>
              opened.add(entry.path),
        ));
    await rebuild();
    await tester.tap(row('alpha.txt'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pump();
    entries = [entry('beta.txt'), entry('alpha.txt')];
    await rebuild();
    expect(focused(tester, 'beta.txt'), isTrue);
    expect(tester.widget<ListTile>(row('alpha.txt')).selected, isTrue);
    entries = [
      entry('alpha.txt', staged: true),
      entry('beta.txt', staged: true)
    ];
    await rebuild();
    expect(focused(tester, 'beta.txt', staged: true), isTrue);
    expect(tester.widget<ListTile>(row('alpha.txt', staged: true)).selected,
        isTrue);
    expect(tester.widget<ListTile>(row('beta.txt', staged: true)).selected,
        isFalse);
    expect(row('beta.txt'), findsNothing);
    entries = [entry('alpha.txt', staged: true)];
    await rebuild();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened, ['alpha.txt'],
        reason: 'Removed focus does not reopen selection');
    expect(tester.widget<ListTile>(row('alpha.txt', staged: true)).selected,
        isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(focused(tester, 'alpha.txt', staged: true), isTrue);
    entries = [entry('beta.txt')];
    await rebuild();
    expect(focused(tester, 'beta.txt'), isFalse);
    expect(tester.widget<ListTile>(row('beta.txt')).selected, isFalse);
  });

  testWidgets('refresh and keyboard open retain the mixed resource side',
      (tester) async {
    final sides = <bool>[];
    const mixed = GitStatusEntry(x: 'M', y: 'M', path: 'both');
    Future<void> rebuild(List<GitStatusEntry> entries) => tester.pumpWidget(
        surface(entries: entries, height: 350, onOpenSide: sides.add));
    await rebuild([entry('index', staged: true), mixed, entry('work')]);
    expect(tester.getTopLeft(row('both', staged: true)).dy,
        lessThan(tester.getTopLeft(row('both')).dy));
    await tester.tap(row('both', staged: true));
    await tester.tap(row('both'));
    await rebuild([entry('work'), mixed, entry('index', staged: true)]);
    expect(focused(tester, 'both'), isTrue);
    expect(
        tester.widget<ListTile>(row('both', staged: true)).selected, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sides, [true, false, false]);
    await rebuild([entry('both', staged: true)]);
    expect(focused(tester, 'both', staged: true), isFalse);
    expect(
        tester.widget<ListTile>(row('both', staged: true)).selected, isFalse);
  });

  testWidgets(
      'mixed changes have independent selection, actions and group visibility',
      (tester) async {
    final staged = <String>[];
    final unstaged = <String>[];
    await tester.pumpWidget(surface(
      entries: const [GitStatusEntry(x: 'M', y: 'M', path: 'mixed.txt')],
      onStage: (path) async => staged.add(path),
      onUnstage: (path) async => unstaged.add(path),
    ));
    expect(row('mixed.txt', staged: true), findsOneWidget);
    expect(row('mixed.txt'), findsOneWidget);
    await tester.tap(row('mixed.txt'));
    await tester.pump();
    expect(focused(tester, 'mixed.txt'), isTrue);
    expect(tester.widget<ListTile>(row('mixed.txt', staged: true)).selected,
        isFalse);
    await tester.tap(find.byKey(const ValueKey('git-action-w-mixed.txt')));
    await tester.tap(find.byKey(const ValueKey('git-group-false')));
    await tester.pump();
    expect(row('mixed.txt'), findsNothing);
    expect(row('mixed.txt', staged: true), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('git-group-false')));
    await tester.pump();
    expect(row('mixed.txt'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('git-action-s-mixed.txt')));
    await tester.pump();
    expect(unstaged, ['mixed.txt']);
    expect(staged, ['mixed.txt']);
  });

  testWidgets(
      'secondary click targets row without changing selection or anchor',
      (tester) async {
    final opened = <String>[];
    final staged = <String>[];
    final unstaged = <String>[];
    await tester.pumpWidget(surface(
      platform: TargetPlatform.windows,
      height: 300,
      entries: [entry('a'), entry('b'), entry('c')],
      onOpen: (entry, {required preserveFocus}) async => opened.add(entry.path),
      onStage: (path) async => staged.add(path),
      onUnstage: (path) async => unstaged.add(path),
    ));
    await tester.tap(row('a'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row('b'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    await tester.tap(row('c'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(focused(tester, 'c'), isTrue);
    expect(tester.widget<ListTile>(row('a')).selected, isTrue);
    expect(tester.widget<ListTile>(row('b')).selected, isTrue);
    expect(tester.widget<ListTile>(row('c')).selected, isFalse);
    expect(opened, ['a']);
    expect(staged, isEmpty);
    expect(unstaged, isEmpty);
    expect(find.byKey(const ValueKey('scm-context-open')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('scm-context-open')));
    await tester.pumpAndSettle();
    expect(opened, ['a', 'c']);
    expect(staged, isEmpty);
    expect(unstaged, isEmpty);
    expect(tester.widget<ListTile>(row('a')).selected, isTrue);
    expect(tester.widget<ListTile>(row('b')).selected, isTrue);
    expect(tester.widget<ListTile>(row('c')).selected, isFalse);
  });

  testWidgets('context key opens only on keyup and cancellation is inert',
      (tester) async {
    final opened = <String>[];
    final staged = <String>[];
    await tester.pumpWidget(surface(
      entries: [entry('a'), entry('b')],
      onOpen: (entry, {required preserveFocus}) async => opened.add(entry.path),
      onStage: (path) async => staged.add(path),
    ));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.f10);
    await tester.pump();
    expect(find.byKey(const ValueKey('scm-context-open')), findsNothing,
        reason: 'the keydown must not open the popup');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scm-context-open')), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(staged, isEmpty);
    expect(focused(tester, 'a'), isTrue);
    expect(tester.widget<ListTile>(row('a')).selected, isFalse);
  });

  testWidgets('releasing Shift inside the popup cannot arm a later bare F10',
      (tester) async {
    await tester.pumpWidget(surface(entries: [entry('a')]));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.f10);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scm-context-open')), findsOneWidget);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scm-context-open')), findsNothing);
  });

  testWidgets('queued keyboard menu cannot outlive its focused target',
      (tester) async {
    await tester.pumpWidget(surface(entries: [entry('a'), entry('b')]));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scm-context-open')), findsNothing);
    expect(focused(tester, 'b'), isTrue);
  });

  testWidgets('pending menu action does not lock or close a newer menu',
      (tester) async {
    final pending = Completer<void>();
    final staged = <String>[];
    await tester.pumpWidget(surface(
      entries: [entry('a'), entry('b')],
      onStage: (path) {
        staged.add(path);
        return pending.future;
      },
    ));
    await tester.tap(row('a'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('scm-context-stage')));
    await tester.pumpAndSettle();
    expect(staged, ['a']);
    await tester.tap(row('b'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scm-context-open')), findsOneWidget);
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scm-context-open')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
  });

  testWidgets('context menu target cannot revive after removal and readd',
      (tester) async {
    var entries = [entry('a'), entry('b')];
    final staged = <String>[];
    Future<void> rebuild() => tester.pumpWidget(surface(
          entries: entries,
          onStage: (path) async => staged.add(path),
        ));
    await rebuild();
    await tester.tap(row('a'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    entries = [entry('b')];
    await rebuild();
    entries = [entry('a'), entry('b')];
    await rebuild();
    await tester.tap(find.byKey(const ValueKey('scm-context-stage')));
    await tester.pumpAndSettle();
    expect(staged, isEmpty);
    await tester.tap(row('a'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('scm-context-stage')));
    await tester.pumpAndSettle();
    expect(staged, ['a']);
  });

  testWidgets('unchanged refresh keeps context action valid and row scoped',
      (tester) async {
    var entries = [entry('a'), entry('b')];
    final staged = <String>[];
    Future<void> rebuild() => tester.pumpWidget(surface(
          platform: TargetPlatform.windows,
          entries: entries,
          onStage: (path) async => staged.add(path),
        ));
    await rebuild();
    await tester.tap(row('a'));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(row('b'));
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await tester.tap(row('b'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    entries = [entry('a'), entry('b')];
    await rebuild();
    await tester.tap(find.byKey(const ValueKey('scm-context-stage')));
    await tester.pumpAndSettle();
    expect(staged, ['b']);
    expect(tester.widget<ListTile>(row('a')).selected, isTrue);
    expect(tester.widget<ListTile>(row('b')).selected, isTrue);
  });

  testWidgets('context key reveals offscreen focus and opens once',
      (tester) async {
    final staged = <String>[];
    await tester.pumpWidget(surface(
      entries: List.generate(40, (i) => entry('$i')),
      onStage: (path) async => staged.add(path),
    ));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    final scroll = tester
        .widget<ListView>(find.byKey(const ValueKey('git-changes-list')))
        .controller!;
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.contextMenu);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.contextMenu);
    await tester.pump();
    expect(find.byKey(const ValueKey('scm-context-open')), findsNothing);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scm-context-open')), findsOneWidget);
    expect(scroll.offset, greaterThan(0));
    await tester.tap(find.byKey(const ValueKey('scm-context-stage')));
    await tester.pumpAndSettle();
    expect(staged, ['39']);
  });

  testWidgets('cancel preserves an explicitly acquired outside focus',
      (tester) async {
    final outside = FocusNode();
    addTearDown(outside.dispose);
    await tester.pumpWidget(surface(
      entries: [entry('a')],
      sibling: TextButton(
          focusNode: outside, onPressed: () {}, child: const Text('Outside')),
    ));
    await tester.tap(row('a'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    outside.requestFocus();
    await tester.pump();
    Navigator.of(tester.element(find.byKey(const ValueKey('scm-context-open'))))
        .pop();
    await tester.pumpAndSettle();
    expect(outside.hasPrimaryFocus, isTrue);
    expect(tester.widget<ListTile>(row('a')).selected, isFalse);
  });

  testWidgets('context menu action rejects an entry changed while open',
      (tester) async {
    var entries = [entry('a'), entry('b')];
    final opened = <String>[];
    final staged = <String>[];
    Future<void> rebuild() => tester.pumpWidget(surface(
          entries: entries,
          onOpen: (entry, {required preserveFocus}) async =>
              opened.add(entry.path),
          onStage: (path) async => staged.add(path),
        ));
    await rebuild();
    await tester.tap(row('a'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('scm-context-stage')), findsOneWidget);
    entries = [entry('a', staged: true), entry('b')];
    await rebuild();
    await tester.tap(find.byKey(const ValueKey('scm-context-stage')));
    await tester.pumpAndSettle();
    expect(staged, isEmpty);
    expect(opened, isEmpty);
  });

  testWidgets('pending Space completion after disposal does not restore focus',
      (tester) async {
    final pending = Completer<void>();
    await tester.pumpWidget(surface(
      entries: [entry('alpha.txt')],
      onOpen: (_, {required preserveFocus}) => pending.future,
    ));
    await focusList(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}

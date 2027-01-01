import 'dart:async';
import 'dart:ui' as ui;

import 'package:alula_app/terminal/terminal_find.dart';
import 'package:alula_app/terminal/terminal_find_bar.dart';
import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_keys.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'parity_ter_09_viewport_test.dart' as fixture;

const _id = 'parity-ter-10-find';
typedef _Json = Map<String, Object?>;

class _Surface extends ChangeNotifier
    implements TerminalSurface, TerminalSelectionSource {
  @override
  final screen = TerminalScreen(fixture.page()
    ..['base'] = 10
    ..['viewport'] = 10);
  @override
  bool closed = false;
  final requests = <_Json>[];
  Completer<_Json?>? pending;
  @override
  Future<_Json?> selection(_Json request) async {
    requests.add(request);
    if (request['extract'] == true) {
      expect(request['from'], [0, 10]);
      expect(request['to'], [4, 10]);
      return {'content': request['content'], 'text': 'ALULA'};
    }
    if (pending != null) return pending!.future;
    final query = request['find'];
    return {
      'content': request['content'],
      if (query == '[' && request['regex'] == true) 'error': 'InvalidRegex',
      'matches': query == 'ALULA'
          ? [
              [0, 0, 4, 0],
              [22, 4, 2, 5],
              [0, 10, 4, 10]
            ]
          : [],
    };
  }

  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {
    screen.viewport = (screen.viewport + lines).clamp(0, screen.base);
    notifyListeners();
  }

  @override
  bool send(String text) => throw StateError('Unexpected terminal input $text');
  void changed({bool close = false}) {
    screen.content++;
    closed = close;
    notifyListeners();
  }
}

final _input = find.byKey(const ValueKey('terminal-find-input'));
TerminalFind _state(WidgetTester t) =>
    t.widget<TerminalFindBar>(find.byType(TerminalFindBar)).state;
Future<void> _settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 90));
  await t.pumpAndSettle();
}

Future<(_Surface, FocusNode)> _mount(WidgetTester t,
    {double width = 420}) async {
  final owner = _Surface(), node = FocusNode();
  addTearDown(owner.dispose);
  addTearDown(node.dispose);
  await t.pumpWidget(MaterialApp(
      home: Material(
          child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                  width: width,
                  height: 160,
                  child:
                      TerminalViewport(focusNode: node, controller: owner))))));
  node.requestFocus();
  await t.pump();
  return (owner, node);
}

Future<void> _open(WidgetTester t) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(LogicalKeyboardKey.keyF);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await _settle(t);
  expect(_input, findsOneWidget);
}

void main() {
  testWidgets('$_id seed, history, wrapping, navigation and focus restoration',
      (t) async {
    final (surface, node) = await _mount(t);
    final drag = await t.startGesture(const Offset(1, 6));
    await drag.moveTo(const Offset(40, 6));
    await drag.up();
    await t.pumpAndSettle();
    await _open(t);
    final state = _state(t);
    expect(state.input.text, 'ALULA');
    expect(state.focus.hasPrimaryFocus, isTrue);
    expect(find.text('3/3'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.f3);
    await _settle(t);
    expect(state.index, 0);
    expect(surface.screen.viewport, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await _settle(t);
    expect(state.index, 2);
    expect(surface.screen.viewport, greaterThanOrEqualTo(6));
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await _settle(t);
    expect(state.index, 0);
    await t.tap(find.byKey(const ValueKey(terminalFindNext)));
    await _settle(t);
    expect(state.index, 1);
    expect(state.active!.start, (x: 22, y: 4));
    expect(state.active!.end, (x: 2, y: 5));
    expect(surface.requests.length, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(t);
    expect(_input, findsNothing);
    expect(node.hasPrimaryFocus, isTrue);
    expect(state.matches, isEmpty);
    await t.sendKeyEvent(LogicalKeyboardKey.f3);
    await _settle(t);
    expect(surface.requests[surface.requests.length - 2]['extract'], isTrue);
    expect(_state(t).index, 0);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(t);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('$_id narrow view, invalid pattern, options and no results',
      (t) async {
    final (surface, node) = await _mount(t, width: 216);
    TerminalViewport.findCommand(node, terminalFindFocus);
    await _settle(t);
    await t.enterText(_input, '[');
    for (final key in [
      LogicalKeyboardKey.keyR,
      LogicalKeyboardKey.keyC,
      LogicalKeyboardKey.keyW
    ]) {
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(key);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    }
    await _settle(t);
    final request = surface.requests.last;
    expect([request['regex'], request['whole'], request['sensitive']],
        [true, true, true]);
    expect(find.text('正则无效'), findsOneWidget);
    await t.enterText(_input, 'unlikely');
    await _settle(t);
    expect(find.text('无结果'), findsOneWidget);
    await t.enterText(_input, 'ALULA');
    await _settle(t);
    expect(find.text('3/3'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey(terminalFindHide)));
    await _settle(t);
    expect(node.hasPrimaryFocus, isTrue);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
      '$_id newer content suppresses stale results and close releases state',
      (t) async {
    final (surface, node) = await _mount(t);
    TerminalViewport.findCommand(node, terminalFindFocus);
    await _settle(t);
    final pending = surface.pending = Completer<_Json?>();
    await t.enterText(_input, 'ALULA');
    await _settle(t);
    for (var i = 0; i < 30; i++) {
      surface.changed();
    }
    await _settle(t);
    expect(surface.requests.length, 1);
    surface.pending = null;
    pending.complete({
      'content': 1,
      'matches': [
        [0, 0, 4, 0]
      ]
    });
    await _settle(t);
    final state = _state(t);
    expect(surface.requests.length, 2);
    expect(surface.requests.last['content'], surface.screen.content);
    expect(state.matches.length, 3);
    surface.changed();
    expect(state.matches, isEmpty);
    surface.changed(close: true);
    await _settle(t);
    expect(_input, findsNothing);
    expect(surface.requests.length, 2);
  });

  testWidgets(
      '$_id visible active and passive rectangles align across wrapped cells',
      (t) async {
    final (owner, node) = await _mount(t);
    TerminalViewport.findCommand(node, terminalFindFocus);
    await _settle(t);
    await t.enterText(_input, 'ALULA');
    await _settle(t);
    final state = _state(t);
    owner.screen.viewport = 0;
    state.index = 1;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    TerminalFindPainter(state, const TerminalMetrics(), null)
        .paint(canvas, const Size(216, 90));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(216, 90);
    final bytes = (await t
        .runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
    int alpha(int x, int y) => bytes.getUint8((y * 216 + x) * 4 + 3);
    expect(alpha(0, 0), greaterThan(0));
    expect(alpha(44, 17), alpha(0, 0));
    expect(alpha(45, 17), 0);
    expect(alpha(198, 72), greaterThan(alpha(0, 0)));
    expect(alpha(197, 72), 0);
    image.dispose();
    picture.dispose();
  });
}

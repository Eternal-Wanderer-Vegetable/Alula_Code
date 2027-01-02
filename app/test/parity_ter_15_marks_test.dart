import 'dart:async';
import 'dart:ui' as ui;

import 'package:alula_app/terminal/terminal_grid_painter.dart';
import 'package:alula_app/terminal/terminal_keys.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'parity_ter_09_viewport_test.dart' as fixture;

const prefix = 'parity-ter-15-marks';
typedef _Json = Map<String, Object?>;

class _Surface extends ChangeNotifier
    implements TerminalSurface, TerminalSelectionSource {
  @override
  final screen = TerminalScreen(fixture.page()
    ..['base'] = 15
    ..['viewport'] = 15
    ..['integration'] = {'protocol': '633', 'commands': true, 'marks': true});
  @override
  bool closed = false;
  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {
    screen.viewport = (screen.viewport + lines).clamp(0, screen.base);
    notifyListeners();
  }

  @override
  bool send(String text) {
    sent.add(text);
    return true;
  }

  final sent = <String>[];
  final queries = <_Json>[];
  final records = <_Json>[
    {
      'prompt': [0, 2],
      'executed': [0, 3],
      'end': [0, 3],
      'command': 'true',
      'exit': 0
    },
    {
      'prompt': [0, 3],
      'executed': [0, 4],
      'end': [0, 4],
      'command': '',
      'exit': null
    },
    {
      'prompt': [0, 4],
      'executed': [0, 5],
      'end': [0, 6],
      'command': 'false',
      'exit': 1
    },
    {
      'prompt': [0, 6],
      'executed': [0, 8],
      'end': [0, 19],
      'command': 'echo "one\ntwo"',
      'exit': 0
    },
  ];
  _Json? active;
  Completer<_Json?>? pending;
  @override
  Future<_Json?> selection(_Json query) async {
    queries.add(query);
    if (query['commands'] == true) {
      return {
        'commands': records,
        'active': active,
        'content': screen.content,
        'marks': [
          {
            'id': 'one',
            'at': [0, 1],
            'hidden': false
          },
          {
            'id': 'two',
            'at': [0, 8],
            'hidden': false
          },
          {
            'id': 'hidden',
            'at': [0, 10],
            'hidden': true
          },
        ]
      };
    }
    if (pending != null) return pending!.future;
    return {'content': screen.content, 'text': 'one🦊two\r\nthree'};
  }

  void update(
      {bool alternate = false, bool commands = true, bool marks = true}) {
    screen.apply(fixture.page()
      ..['revision'] = screen.revision + 1
      ..['base'] = 15
      ..['viewport'] = 15
      ..['alternate'] = alternate
      ..['integration'] = {'commands': commands, 'marks': marks});
    notifyListeners();
  }
}

class _Fixture {
  final surface = _Surface();
  final node = FocusNode();
  final writes = <String>[];
  Future<bool> run(String id) => TerminalViewport.markCommand(node, id);
  Future<void> mount(WidgetTester t) async {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        writes.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() =>
        messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    addTearDown(surface.dispose);
    addTearDown(node.dispose);
    await t.pumpWidget(MaterialApp(
        home: Material(
            child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                    width: 240,
                    height: 100,
                    child: TerminalViewport(
                        controller: surface, focusNode: node))))));
    node.requestFocus();
    await t.pump();
  }

  GridSelection? range(WidgetTester t) {
    final paint = t
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .firstWhere((w) => w.painter is TerminalGridPainter);
    return (paint.painter as TerminalGridPainter)
        .selection
        ?.projected(-surface.screen.viewport);
  }
}

void main() {
  test('$prefix platform bindings and renderer overrides', () {
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS
    ]) {
      final modifier = platform == TargetPlatform.macOS ? 'cmd' : 'ctrl';
      final map = {
        for (final (key, b) in KeybindingSet.terminalDefaultsFor(platform))
          key: b
      };
      expect(map['$modifier+arrowup']?.commandId, terminalPreviousCommand);
      expect(map['$modifier+arrowdown']?.commandId, terminalNextCommand);
      expect(map['$modifier+shift+arrowup']?.commandId,
          terminalSelectPreviousCommand);
      expect(map['$modifier+shift+arrowdown']?.commandId,
          terminalSelectNextCommand);
      expect(map['$modifier+arrowup']?.when,
          contains('!accessibilityModeEnabled'));
    }
    final settings = TerminalKeySettings.read((key) =>
        key == 'commandsToSkipShell' ? ['-$terminalPreviousCommand'] : null);
    expect(
        TerminalKeySettings.decode(settings.wire)
            .intercept(terminalPreviousCommand),
        isFalse);
  });
  testWidgets(
      '$prefix adjacent markers, viewport scroll, selection anchor and reverse',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    final s = f.surface;
    expect(await f.run(terminalPreviousCommand), isTrue);
    expect(s.screen.viewport, 5);
    await t.pump();
    Future<void> verifyHighlight(bool outline) async {
      final paint = t
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .firstWhere((w) => w.painter is TerminalGridPainter);
      final recorder = ui.PictureRecorder();
      paint.foregroundPainter!.paint(Canvas(recorder), const Size(240, 100));
      final picture = recorder.endRecording();
      final image = picture.toImageSync(240, 100);
      final bytes = await t.runAsync(() => image.toByteData());
      final rgba = bytes!.buffer.asUint8List();
      var different = 0;
      for (var y = 0; y < 100; y++) {
        for (var x = 0; x < 240; x++) {
          final edge =
              outline ? (y == 18 || y == 53 || x == 0 || x == 239) : x < 5;
          final visible = y >= 18 && y < 54 && edge;
          final at = 4 * (y * 240 + x);
          if (rgba[at + 3] != (visible ? 255 : 0) ||
              visible &&
                  (rgba[at] != 0 ||
                      rgba[at + 1] != 127 ||
                      rgba[at + 2] != 212)) {
            different++;
          }
        }
      }
      image.dispose();
      picture.dispose();
      expect(different, 0, reason: 'outline=$outline');
    }

    await verifyHighlight(true);
    await t.pump(const Duration(milliseconds: 351));
    await verifyHighlight(false);
    await f.run(terminalSelectPreviousCommand);
    await t.pump();
    expect(s.screen.viewport, 3);
    expect(f.range(t)?.start, (x: 0, y: 4));
    expect(f.range(t)?.end, (x: 23, y: 5));
    await f.run(terminalSelectPreviousCommand);
    await t.pump();
    expect(s.screen.viewport, 1);
    expect(f.range(t)?.start.y, 2);
    expect(f.range(t)?.end.y, 5);
    await f.run(terminalSelectNextCommand);
    await t.pump();
    expect(s.screen.viewport, 1);
    expect(f.range(t)?.start.y, 4);
    await f.run(terminalSelectNextCommand);
    await t.pump();
    expect(s.screen.viewport, 5);
    expect(f.range(t), isNull);
    await f.run(terminalNextCommand);
    expect(s.screen.viewport, 15);
    s.scroll(-11);
    await f.run(terminalPreviousCommand);
    expect(s.screen.viewport, 1);
    await f.run(terminalPreviousCommand);
    expect(s.screen.viewport, 0);
    await f.run(terminalNextCommand);
    expect(s.screen.viewport, 0);
    expect(f.writes, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('$prefix mark IDs, hidden marks and missing integration',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    final s = f.surface;
    s.update(commands: false);
    expect(await f.run(terminalPreviousCommand), isTrue);
    expect(s.screen.viewport, 7);
    expect(await TerminalViewport.scrollToMark(f.node, 'unknown'), isFalse);
    expect(
        await TerminalViewport.scrollToMark(f.node, 'one',
            end: 'two', highlight: true),
        isTrue);
    expect(s.screen.viewport, 1);
    expect(
        await TerminalViewport.scrollToMark(f.node, 'hidden', highlight: true),
        isTrue);
    expect(s.screen.viewport, 10);
    await t.pump();
    expect(
        t
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .firstWhere((w) => w.painter is TerminalGridPainter)
            .foregroundPainter,
        isNull);
    s.update(commands: false, marks: false);
    expect(await f.run(terminalPreviousCommand), isFalse);
    expect(await f.run(terminalSelectPreviousLine), isTrue);
    await t.pump();
    expect(f.range(t)?.start.y, 18);
    expect(f.range(t)?.end.y, 18);
    await f.run(terminalSelectNextLine);
    await t.pump();
    expect(f.range(t), isNull);
    s.update(alternate: true);
    for (final id in terminalMarkCommands.keys) {
      expect(await f.run(id), isFalse);
    }
    expect(f.writes, isEmpty);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
      '$prefix output excludes next prompt, no output and stale reads do not write',
      (t) async {
    final f = _Fixture();
    await f.mount(t);
    final s = f.surface;
    expect(await f.run(terminalCopyLast), isTrue);
    expect(await f.run(terminalCopyOutput), isTrue);
    expect(s.queries.last['from'], [0, 8]);
    expect(s.queries.last['to'], [23, 18]);
    expect(await f.run(terminalCopyBoth), isTrue);
    expect(f.writes, [
      'echo "one\ntwo"',
      'one🦊two\nthree\n',
      'echo "one\ntwo"\none🦊two\nthree\n'
    ]);
    s.pending = Completer<_Json?>();
    final pending = f.run(terminalCopyOutput);
    await t.pump();
    final content = s.screen.content;
    s.update();
    s.pending!.complete({'content': content, 'text': 'old'});
    expect(await pending, isFalse);
    s.pending = Completer<_Json?>();
    final switched = f.run(terminalCopyBoth);
    await t.pump();
    f.node.unfocus();
    await t.pump();
    f.node.requestFocus();
    await t.pump();
    s.pending!.complete({'content': s.screen.content, 'text': 'stale focus'});
    expect(await switched, isFalse);
    s.records.removeRange(1, s.records.length);
    expect(await f.run(terminalCopyOutput), isFalse);
    expect(await f.run(terminalCopyBoth), isFalse);
    s.records.clear();
    expect(await f.run(terminalCopyLast), isFalse);
    expect(await f.run(terminalPreviousCommand), isFalse);
    s.active = {
      'prompt': [0, 5],
      'executed': [0, 6]
    };
    expect(await f.run(terminalPreviousCommand), isTrue);
    expect(s.screen.viewport, 4);
    expect(f.writes, hasLength(3));
    await t.pumpWidget(const SizedBox());
  });
}

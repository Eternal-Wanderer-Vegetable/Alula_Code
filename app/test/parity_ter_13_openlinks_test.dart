import 'dart:io';

import 'package:alula_app/terminal/terminal_colors.dart';
import 'package:alula_app/terminal/terminal_keys.dart';
import 'package:alula_app/terminal/terminal_links.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:alula_app/workbench/keybindings.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'parity_ter_09_viewport_test.dart' as fixture;

const _prefix = 'parity-ter-13-openlinks';

class _Screen extends ChangeNotifier implements TerminalSurface {
  _Screen(List<String> lines, {String? explicit})
      : screen = TerminalScreen(fixture.page()
          ..['height'] = lines.length
          ..['rows'] = [for (final (i, s) in lines.indexed) fixture.line(i, s)]
          ..['links'] = explicit == null
              ? null
              : {
                  'targets': {'1': explicit},
                  'runs': [
                    [0, 0, lines.first.length, 1]
                  ]
                });
  @override
  final TerminalScreen screen;
  @override
  bool closed = false;
  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {}
  @override
  bool send(String text) => throw StateError('unexpected terminal input');
}

void main() {
  test('$_prefix only allowed, unambiguous destinations', () {
    const schemes = {
      'http',
      'https',
      'mailto',
      'file',
      'command',
      'javascript',
      'data'
    };
    for (final bad in [
      'command:workbench.action.quit',
      'javascript:alert(1)',
      'data:text/html,hi',
      'file:///a',
      'https://fake@real.org',
      'http://@real.org',
      'https://good.org\\evil',
      'https://bad:99999',
      'https://host/%0D%0A',
      'https://host/%xx',
      'https://a%2fb.org',
      'http:///page',
      'https://a/\u202eb',
      'mailto:a@b.org?subject=%0aX',
    ]) {
      expect(terminalExternalUri(bad, schemes), isNull, reason: bad);
    }
    expect(terminalExternalUri('http://localhost:9000', {'https'}), isNull);
    expect(terminalExternalUri('mailto:a@b.org', schemes),
        Uri.parse('mailto:a@b.org'));
    for (final name in [
      'localhost',
      '127.0.0.2',
      '[::1]',
      '0.0.0.0',
      'localhost.evil.org',
      'example.org'
    ]) {
      final uri =
          terminalExternalUri('http://$name:8901/test?q=a%20b', schemes);
      expect(terminalLocalUri(uri!), !name.endsWith('.org'), reason: name);
    }
  });
  test('$_prefix OSC 8 wins, then ordered providers, builtins and words',
      () async {
    final config = TerminalLinkContext(
        cwd: '/root',
        windows: false,
        wordSeparators: ' :',
        providers: [
          (s) => throw const FormatException(),
          (s) => [
                (start: -1, end: 40, target: 'ignored'),
                (start: 0, end: s.length, target: 'https://first.org')
              ],
          (s) => [(start: 0, end: s.length, target: 'https://second.org')],
        ]);
    for (final explicit in [
      null,
      'https://osc.org',
      'command:quit',
      'file:///work/x.rs#L2,3',
      'file://server/share/test'
    ]) {
      final s = _Screen(['http://a.org'], explicit: explicit);
      final d = TerminalLinkDetector(s, () => config);
      final hit = (await d.detect(includeWords: true)).single;
      expect(hit.target, explicit ?? 'https://first.org');
      if (hit.isFile) {
        expect(
            hit.location(config),
            explicit!.contains('server')
                ? null
                : (path: '/work/x.rs', line: 2, column: 3));
      }
      s.closed = true;
      expect(terminalLinkChoices([hit]), isEmpty);
      s.dispose();
    }
  });
  test('$_prefix multiple roots, missing files, folder and literal search',
      () async {
    final s = _Screen([
      './main.dart:8:2',
      './missing.txt:4',
      './folder',
      '>quit:bar',
      './main.dart:8:2'
    ]);
    final d = TerminalLinkDetector(
        s,
        () => TerminalLinkContext(
            cwd: '/A',
            windows: false,
            roots: ['/A', '/B'],
            wordSeparators: ' :'),
        probe: (path) async => path.endsWith('.dart')
            ? FileSystemEntityType.file
            : path == '/B/folder'
                ? FileSystemEntityType.directory
                : FileSystemEntityType.notFound);
    final hits = terminalLinkChoices(await d.detect(includeWords: true));
    expect(
        hits.where((e) => e.kind == TerminalLinkKind.file).map((e) => e.target),
        unorderedEquals(['/A/main.dart', '/B/main.dart']));
    expect(hits.first.spans.first.row, 4);
    expect(hits.singleWhere((e) => e.kind == TerminalLinkKind.directory).target,
        '/B/folder');
    expect(
        hits
            .where((e) => e.kind == TerminalLinkKind.search)
            .map((e) => e.searchQuery),
        unorderedEquals(['./missing.txt:4:1', 'quit', 'bar']));
    expect(
        (await d.detect(cell: (x: 2, y: 0), includeWords: true)), hasLength(2));
    s.dispose();
  });
  test('$_prefix picker shortcuts and skip-shell overrides', () {
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS
    ]) {
      final modifier = platform == TargetPlatform.macOS ? 'cmd' : 'ctrl';
      final keys = KeybindingSet.terminalDefaultsFor(platform)
          .where((p) => p.$2.commandId == terminalDetectedLink);
      expect(keys.map((e) => e.$1), ['$modifier+shift+o', '$modifier+shift+g']);
      expect(keys.first.$2.when, 'terminalFocus');
    }
    expect(
        TerminalKeySettings.read((_) => null).intercept(terminalDetectedLink),
        isTrue);
    expect(
        TerminalKeySettings.read((k) =>
                k == 'commandsToSkipShell' ? ['-$terminalDetectedLink'] : null)
            .intercept(terminalDetectedLink),
        isFalse);
  });

  testWidgets('$_prefix hover, drag, revision and modifier across renderers',
      (t) async {
    final s = _Screen(['https://example.org', 'abc', 'x', 'y', 'z']);
    final d = TerminalLinkDetector(s, () => TerminalLinkContext(cwd: '/'));
    final calls = <TerminalPosition>[];
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    for (final alt in [false, true]) {
      final a = TerminalAppearance.read(
          {},
          (k) => k == 'terminal.integrated.gpuAcceleration'
              ? 'off'
              : k == 'editor.multiCursorModifier' && alt
                  ? 'ctrlCmd'
                  : null);
      final colors = TerminalAppearance.decode(a.wire);
      expect(colors.pointer.altLink, alt);
      await t.pumpWidget(MaterialApp(
          home: Material(
              child: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                      width: 216,
                      height: 90,
                      child: TerminalViewport(
                          controller: s,
                          appearance: colors,
                          links: d,
                          openLink: calls.add))))));
      final key = alt
          ? LogicalKeyboardKey.altLeft
          : mac
              ? LogicalKeyboardKey.metaLeft
              : LogicalKeyboardKey.controlLeft;
      const at = Offset(45, 9);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(300, 300));
      await mouse.moveTo(at);
      await t.pump(const Duration(milliseconds: 120));
      expect(find.textContaining('单击打开链接'), findsOneWidget);
      expect(calls, isEmpty);
      await t.sendKeyDownEvent(key);
      await mouse.down(at);
      await mouse.moveTo(const Offset(90, 9));
      await mouse.moveTo(at);
      await mouse.up();
      await mouse.down(at);
      s.screen.revision++;
      await mouse.up();
      expect(calls, isEmpty);
      await mouse.down(at);
      await mouse.up();
      expect(calls, [(x: 5, y: 0)]);
      calls.clear();
      await t.sendKeyUpEvent(key);
      await mouse.removePointer();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
    }
    s.dispose();
  }, variant: TargetPlatformVariant.desktop());
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:alula_app/terminal/terminal_links.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:alula_app/terminal/terminal_viewport.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'parity_ter_09_viewport_test.dart' as fixture;

const prefix = 'parity-ter-13-detectlinks';
typedef _Json = Map<String, Object?>;

_Json _row(int y, String text, {bool wrapped = false}) {
  final spans = <List<int>>[];
  var x = 0, i = 0;
  for (final rune in text.runes) {
    final width = rune > 0xffff || (rune >= 0x4e00 && rune <= 0x9fff) ? 2 : 1;
    final units = rune > 0xffff ? 2 : 1;
    spans.add([x, x + width, i, i + units]);
    x += width;
    i += units;
  }
  return {
    'row': y,
    'text': text,
    'printed': x,
    'wrapped': wrapped,
    'spans': spans,
    'styles': [
      [x, 0, -1, -1]
    ]
  };
}

_Json _page(List<String> lines,
        {int revision = 1,
        Set<int> wrapped = const {},
        bool continues = false,
        bool integration = false,
        _Json? links}) =>
    fixture.page()
      ..['revision'] = revision
      ..['height'] = lines.length
      ..['rows'] = [
        for (final (i, s) in lines.indexed)
          _row(i, s, wrapped: wrapped.contains(i))
      ]
      ..['continues'] = continues
      ..['links'] = links
      ..['integration'] = {
        'commands': integration,
        'protocol': integration ? '633' : 'off'
      };

class _Surface extends ChangeNotifier
    implements TerminalSurface, TerminalSelectionSource {
  _Surface(_Json page) : screen = TerminalScreen(page);
  @override
  final TerminalScreen screen;
  _Json? metadata;
  @override
  Future<_Json?> selection(_Json request) async => metadata;
  @override
  bool closed = false;
  @override
  void resize(int cols, int rows) {}
  @override
  void scroll(int lines) {}
  @override
  bool send(String text) => throw StateError('no terminal input');
  void replace(String text) {
    screen.apply(_page([text], revision: screen.revision + 1));
    notifyListeners();
  }

  bool get observed => hasListeners;
}

TerminalLinkDetector _detector(_Surface s,
        {bool windows = false,
        List<String> roots = const [],
        TerminalFileProbe? probe,
        bool files = true,
        Duration? limit}) =>
    TerminalLinkDetector(
        s,
        () => TerminalLinkContext(
            cwd: windows ? r'C:\launch' : '/launch',
            windows: windows,
            roots: roots,
            home: windows ? r'C:\Users\Test' : '/home/test',
            fileLinks: files),
        probe: probe ?? (p) async => FileSystemEntityType.file,
        timeout: limit ?? const Duration(milliseconds: 300));

void main() {
  test('$prefix fixed parser ranges and file suffix positions', () async {
    for (final (src, windows, left, right, line, column) in [
      (r'(.\src\main.rs:42:3).', true, 1, 19, 42, 3),
      ('file:///C:/work%20dir/x.txt', true, 0, 27, null, null),
      (r'~\file.md', true, 0, 9, null, null),
      ('src/main.rs:8:4', false, 0, 15, 8, 4),
      ('../folder', false, 0, 9, null, null),
      ('/tmp/abc:23:7', false, 0, 13, 23, 7),
      ('./lib/main.dart:1', false, 0, 17, 1, null),
      ('./actual.rs:42:6', true, 0, 16, 42, 6),
      (r'C:\work dir\app.cpp(339, 12): error', true, 0, 28, 339, 12),
    ]) {
      final hit =
          (await _detector(_Surface(_page([src])), windows: windows).detect())
              .single;
      expect((
        hit.spans.single.start,
        hit.spans.single.end,
        hit.line,
        hit.column
      ), (
        left,
        right,
        line,
        column
      ), reason: src);
    }
  });

  test(
      '$prefix default ports, invalid authorities, and prior rows keep launch cwd',
      () async {
    final s = _Surface(_page([
      './old.dart',
      './new.dart',
      'localhost:80 https://localhost:443/ http://x:99999/a http://bad:123z'
    ], integration: true));
    s.metadata = {
      'content': 1,
      'cwd': '/new',
      'active': {
        'prompt': [0, 1],
        'cwd': '/new'
      }
    };
    final hits = await _detector(s).detect();
    expect(hits.map((e) => e.target), [
      'http://localhost:80',
      'https://localhost:443/',
      '/launch/old.dart',
      '/new/new.dart'
    ]);
    expect(hits.take(2).every((e) => e.kind == TerminalLinkKind.localPort),
        isTrue);
  });
  test(
      '$prefix Windows paths with spaces, compiler suffix, file URI and punctuation',
      () async {
    final s = _Surface(_page([
      r'文件 "C:\项目 a\代码.dart":17:9，',
      r'C:\work dir\app.cpp(339, 12): error',
      r'(.\src\main.rs:42:3).',
      'file:///C:/work%20dir/x.txt',
      r'~\file.md'
    ]));
    final links = await _detector(s, windows: true).detect();
    expect(links.map((l) => (l.target, l.line, l.column)), [
      (r'C:\项目 a\代码.dart', 17, 9),
      (r'C:\work dir\app.cpp', 339, 12),
      (r'C:\launch\src\main.rs', 42, 3),
      (r'C:\work dir\x.txt', null, null),
      (r'C:\Users\Test\file.md', null, null)
    ]);
    expect(links.first.spans.single.start, 3);
    expect(links.first.spans.single.left, 5);
    expect(links.first.text, r'"C:\项目 a\代码.dart":17:9');
  });

  test('$prefix command cwd, launch fallback and multiple workspace roots',
      () async {
    final s = _Surface(_page(
        ['src/main.rs:8:4', '"中文 文件.ts", line 12', '../folder'],
        integration: true));
    s.metadata = {
      'content': 1,
      'commands': [
        {
          'prompt': [0, 0],
          'cwd': '/first'
        }
      ],
      'active': {
        'prompt': [0, 1],
        'cwd': '/second/project'
      }
    };
    final d = _detector(s,
        roots: ['/one', '/two'],
        probe: (path) async => path.endsWith('folder')
            ? FileSystemEntityType.directory
            : FileSystemEntityType.file);
    final hits = await d.detect();
    expect(hits.map((l) => l.target),
        ['/first/src/main.rs', '/second/project/中文 文件.ts', '/second/folder']);
    expect(hits[1].line, 12);
    expect(hits.last.kind, TerminalLinkKind.directory);
    s.replace('./lib/main.dart:1');
    expect(hits.first.current, isFalse);
    final multi = await d.detect();
    expect(multi.map((l) => l.target),
        ['/launch/lib/main.dart', '/one/lib/main.dart', '/two/lib/main.dart']);
    expect((await _detector(s, files: false).detect()), isEmpty);
  });

  test('$prefix logical rows, UTF-16, balanced punctuation, IPv6 and loopback',
      () async {
    final s = _Surface(_page([
      '🦊中 (https://exam',
      'ple.org/x(a)).',
      'http://[::1]:5000/connect/token',
      'localhost:8080 127.0.0.1:3000 [::1]:42',
      'localhost:65536'
    ], wrapped: {
      1
    }));
    final links = await _detector(s, files: false).detect();
    expect(links.map((l) => l.target), [
      'https://example.org/x(a)',
      'http://[::1]:5000/connect/token',
      'http://localhost:8080',
      'http://127.0.0.1:3000',
      'http://[::1]:42'
    ]);
    expect(links.skip(1).every((l) => l.kind == TerminalLinkKind.localPort),
        isTrue);
    final first = links.first;
    expect(first.spans.length, 2);
    expect(first.spans.first.start, 5);
    expect(first.spans.first.left, 6);
    expect(first.contains(5, 0), isFalse);
    expect(first.contains(6, 0), isTrue);
    expect(first.contains(12, 1), isFalse);
    expect(first.contains(11, 1), isTrue);
  });

  test(
      '$prefix explicit links override text and survive a detached frame round trip',
      () async {
    final page = _page([
      'https://foo',
      'bar'
    ], wrapped: {
      1
    }, links: {
      'targets': {'1': 'https://elsewhere.test/explicit'},
      'runs': [
        [0, 0, 11, 1],
        [1, 0, 3, 1]
      ]
    });
    final s = _Surface(
        jsonDecode(jsonEncode(TerminalScreen(page).snapshot())) as _Json);
    final link = (await _detector(s).detect(cell: (x: 2, y: 1))).single;
    expect(link.kind, TerminalLinkKind.explicit);
    expect(link.text, 'https://foobar');
    expect(link.target, 'https://elsewhere.test/explicit');
    expect(link.spans.length, 2);
    s.replace('no links');
    expect(link.current, isFalse);
    expect(s.screen.links, isNull);
  });

  test('$prefix partial edges, oversize, no network and failed stat', () async {
    var stats = 0;
    final s = _Surface(_page([
      'https://left.test',
      r'\\host\share\x.rs',
      'file://host/share/x.rs',
      'https://example.org/${'z' * 2050}',
      'a/' * 1001,
      '/ ' * 1000,
      './missing.rs',
      'https://bottom.test'
    ], wrapped: {
      0
    }, continues: true));
    final hits = await _detector(s, windows: true, probe: (path) async {
      stats++;
      throw const FileSystemException();
    }).detect();
    expect(hits, isEmpty);
    expect(stats, 1);
  });

  test('$prefix slow probes, output eviction, cancellation and close',
      () async {
    for (final reason in ['cancel', 'replace', 'close', 'timeout']) {
      final s = _Surface(_page(['./old.dart']));
      final result = Completer<FileSystemEntityType>();
      final start = Completer<void>();
      final d = _detector(s, probe: (path) {
        start.complete();
        return result.future;
      },
          limit: reason == 'timeout'
              ? const Duration(milliseconds: 25)
              : const Duration(seconds: 3));
      final pending = d.detect();
      await start.future;
      if (reason == 'cancel') d.cancel();
      if (reason == 'replace') s.replace('new text');
      if (reason == 'close') {
        s.closed = true;
        s.replace('closed');
      }
      expect(await pending.timeout(const Duration(milliseconds: 500)), isEmpty);
      expect(s.observed, isFalse);
      result.complete(FileSystemEntityType.file);
      await Future<void>.delayed(Duration.zero);
    }
  });

  testWidgets('$prefix hover underlines the correct cells and cancels on exit',
      (t) async {
    final s = _Surface(_page(['see https://x.org.']));
    addTearDown(s.dispose);
    final d = _detector(s);
    await t.pumpWidget(MaterialApp(
        home: Material(
            child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                    width: 216,
                    height: 18,
                    child: TerminalViewport(controller: s, links: d))))));
    final line = find.byKey(const ValueKey('terminal-link-0-4'));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(250, 80));
    await mouse.moveTo(const Offset(45, 9));
    await t.pump(const Duration(milliseconds: 110));
    expect(t.getRect(line), const Rect.fromLTWH(36, 17, 117, 1));
    await mouse.moveTo(const Offset(260, 80));
    await t.pump();
    expect(line, findsNothing);
    await mouse.removePointer();
    await t.pumpWidget(const SizedBox.shrink());
    expect(s.observed, isFalse);
  });
}

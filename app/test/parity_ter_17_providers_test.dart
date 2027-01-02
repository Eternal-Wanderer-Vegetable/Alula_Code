import 'dart:async';

import 'package:alula_app/terminal/terminal_suggest.dart';
import 'package:alula_app/terminal/terminal_view_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'parity_ter_09_viewport_test.dart' as fixture;

const _prefix = 'parity-ter-17-providers';
typedef _Json = Map<String, Object?>;
const _method = TerminalCompletionKind.method;

class _Surface extends ChangeNotifier
    implements TerminalSurface, TerminalSelectionSource {
  _Surface([String value = '']) {
    edit(value);
  }
  @override
  final screen = TerminalScreen(fixture.page());
  @override
  bool closed = false;
  bool trusted = true, focused = true;
  int version = 0, reads = 0;
  TerminalSuggestSettings settings = const TerminalSuggestSettings();
  _Json active = {
    'input': [2, 0],
    'cwd': '/project',
    'cwdTrusted': false
  };
  TerminalSuggestContext context() => (
        trusted: trusted,
        focused: focused,
        version: version,
        settings: settings
      );
  void edit(String value, {int? cursor, bool integrated = true}) {
    screen.apply(fixture.page()
      ..['revision'] = screen.revision + 1
      ..['height'] = 1
      ..['integration'] = {
        'commands': integrated,
        'protocol': integrated ? '633' : 'off'
      }
      ..['cursor'] = [2 + (cursor ?? value.length), 0]
      ..['modes'] = {'visible': true}
      ..['rows'] = [
        fixture.line(0, '> $value')..['printed'] = 2 + value.length
      ]);
    notifyListeners();
  }

  @override
  Future<_Json> selection(_Json r) async {
    reads++;
    return {'content': screen.content, 'active': active};
  }

  @override
  void scroll(int lines) {}
  @override
  void resize(int cols, int rows) {}
  @override
  bool send(String text) => throw StateError('unexpected input');
  TerminalSuggestions bind(List<TerminalCompletionProvider> providers,
      {String shell = 'pwsh', int timeout = 1000}) {
    final s = TerminalSuggestions(this, context, shell, '/launch', providers,
        delay: const Duration(milliseconds: 5),
        automaticTimeout: Duration(milliseconds: timeout));
    addTearDown(() {
      s.dispose();
      dispose();
    });
    return s;
  }
}

void main() {
  test('$_prefix defaults, migration and provider gates', () {
    for (final (value, want) in <(Object?, (bool, bool, bool))>[
      (null, (false, false, false)),
      (false, (false, false, false)),
      (true, (true, true, false)),
      (
        {'commands': 'on', 'unknown': 'on', 'arguments': 'off'},
        (true, false, true)
      )
    ]) {
      final s = TerminalSuggestSettings.read(
          (k) => k.endsWith('.quickSuggestions') ? value : null);
      expect((s.commands, s.arguments, s.unknown), want);
      expect((s.enabled, s.triggers, s.allows('shell'), s.allows('lsp')),
          (true, false, true, false));
    }
  });

  test('$_prefix quoted UTF-16 input, pipelines, escaped whitespace and suffix',
      () {
    for (final (line, at, shell, word, command) in [
      ('', 0, 'pwsh', '', true),
      ('  git', 5, 'pwsh', 'git', true),
      ('git | ec', 8, 'bash', 'ec', true),
      ('git\nls', 6, 'bash', 'ls', true),
      ('cd "a b/dir"', 7, 'pwsh', 'a b', false),
      (r'cat a\ b', 8, 'bash', r'a\ b', false),
      ('cd a\x60 b', 7, 'pwsh', 'a\x60 b', false),
      ('echo 👋abc', 8, 'pwsh', '👋a', false),
      ("cd 'a b'", 7, 'bash', 'a b', false),
    ]) {
      final p = TerminalPrompt.parse(line, at, shell, '/cwd')!;
      expect((p.word, p.command), (word, command), reason: line);
      expect(p.suffix, line.substring(at));
    }
    final p = TerminalPrompt.parse('cd "a b/dir"', 7, 'pwsh', '/cwd')!;
    expect((p.quote, p.wordStart, p.wordEnd), ('"', 4, 11));
    expect(TerminalPrompt.parse('👋', 1, 'pwsh', '/cwd'), isNull);
    expect(TerminalPrompt.parse('x' * 4097, 1, 'bash', '/cwd'), isNull);
  });

  test('$_prefix wide spans, soft wrap and right prompt are cell based', () {
    final surface = _Surface();
    final first = fixture.line(0, '> 界ab')
      ..['printed'] = 6
      ..['spans'] = [
        [0, 1, 0, 1],
        [1, 2, 1, 2],
        [2, 4, 2, 3],
        [4, 5, 3, 4],
        [5, 6, 4, 5]
      ];
    surface.screen.apply(fixture.page()
      ..['revision'] = 3
      ..['height'] = 2
      ..['cols'] = 6
      ..['integration'] = {'commands': true, 'protocol': '633'}
      ..['modes'] = {'visible': true}
      ..['cursor'] = [1, 1]
      ..['rows'] = [
        first,
        fixture.line(1, 'cd  >>')
          ..['printed'] = 6
          ..['wrapped'] = true
      ]);
    surface.active['spans'] = [
      {
        'start': [4, 1],
        'end': [6, 1],
        'right': true
      }
    ];
    TerminalPrompt? read() => TerminalPrompt.read(surface.screen,
        {'content': 3, 'active': surface.active}, 'bash', '/launch');
    final p = read()!;
    expect((p.value, p.cursor, p.suffix), ('界abcd', 4, 'd'));
    surface.active['executed'] = [1, 1];
    expect(read(), isNull);
    surface.dispose();
  });

  test(
      '$_prefix concurrent fast and slow, ranking, dedup, kind and shell filters',
      () async {
    final f = _Surface('gi');
    final slow = Completer<List<TerminalCompletion>>();
    final ready = Completer<void>();
    var excluded = 0;
    f.settings = const TerminalSuggestSettings(providers: {'off': false});
    final model = f.bind([
      TerminalCompletionProvider('slow', (r) => slow.future, priority: 10),
      TerminalCompletionProvider('fast', (r) {
        expect((r.prompt.value, r.prompt.cursor, r.prompt.cwd, r.prompt.shell),
            ('gi', 2, '/project', 'pwsh'));
        expect((r.explicit, r.fallback), (true, true));
        return const [
          TerminalCompletion('Git', _method),
          TerminalCompletion('give', TerminalCompletionKind.argument),
          TerminalCompletion('bad', _method),
          TerminalCompletion('git\nquit', _method),
          TerminalCompletion('gi!', _method, start: 3)
        ];
      }),
      TerminalCompletionProvider('off', (r) {
        excluded++;
        return [];
      }),
      TerminalCompletionProvider('unix', (r) {
        excluded++;
        return [];
      }, shells: {'bash'}),
      TerminalCompletionProvider('broken', (r) => throw StateError('source')),
    ]);
    model.addListener(() {
      if (model.items.isNotEmpty && !ready.isCompleted) ready.complete();
    });
    final pending = model.request();
    await ready.future.timeout(const Duration(seconds: 2));
    expect(model.items.map((e) => e.item.label), ['Git', 'give']);
    expect(model.busy, isTrue);
    slow.complete(const [
      TerminalCompletion('git', _method),
      TerminalCompletion('gin', _method)
    ]);
    await pending;
    expect(model.items.map((e) => e.item.label), ['gin', 'git', 'give']);
    expect(model.items[1].provider, 'slow');
    await model.request(kinds: {TerminalCompletionKind.argument});
    expect(model.items.single.item.label, 'give');
    expect(excluded, 0);
    expect(model.busy, isFalse);
  });

  test(
      '$_prefix cancellation before delayed provider, frame, focus, cwd, trust and close',
      () async {
    final f = _Surface('a');
    final old = Completer<List<TerminalCompletion>>(),
        started = Completer<TerminalCompletionRequest>();
    final model = f.bind([
      TerminalCompletionProvider('source', (r) {
        if (r.prompt.value == 'a') {
          started.complete(r);
          return old.future;
        }
        return [TerminalCompletion(r.prompt.word, _method)];
      })
    ]);
    final first = model.request();
    final request = await started.future;
    model.input(true);
    expect(request.isCancelled, isTrue);
    await first.timeout(const Duration(milliseconds: 500));
    f.active['cwd'] = '/changed';
    f.edit('bee-tail', cursor: 3);
    await model.request();
    old.complete(const [TerminalCompletion('alpha', _method)]);
    await Future<void>.delayed(Duration.zero);
    expect(model.items.single.item.label, 'bee');
    expect((model.items.single.start, model.items.single.end), (0, 8));
    expect(model.prompt!.cwd, '/changed');
    f.version++;
    model.validate();
    expect(model.items, isEmpty);
    await model.request();
    f.focused = false;
    model.validate();
    expect(model.items, isEmpty);
    f.focused = true;
    await model.request();
    f.trusted = false;
    model.validate();
    expect(model.items, isEmpty);
    f.trusted = true;
    await model.request();
    f.closed = true;
    model.validate();
    expect(model.items, isEmpty);
  });

  test(
      '$_prefix manual empty, commands, argument and provider triggers, disabled and no integration',
      () async {
    final f = _Surface();
    final calls = <TerminalCompletionRequest>[];
    final s = f.bind([
      TerminalCompletionProvider('fast', (r) {
        calls.add(r);
        return [];
      }, triggers: {'::'})
    ]);
    await s.request(explicit: false);
    expect(calls, isEmpty);
    await s.request();
    expect(calls.single.prompt.value, '');
    f.settings = const TerminalSuggestSettings(commands: true, triggers: true);
    for (final (text, expected) in [
      ('gi', 2),
      ('git ', 2),
      ('git ab', 2),
      ('git -', 3),
      ('git cherry-', 3),
      ('git ::', 4),
      ('git dir/', 4)
    ]) {
      f.edit(text);
      await s.request(explicit: false);
      expect(calls.length, expected, reason: text);
    }
    await s.request(explicit: false, directories: true);
    expect(calls.map((r) => r.trigger), [null, null, '-', '::', '/']);
    f.settings = const TerminalSuggestSettings(arguments: true, unknown: true);
    f.edit('echo "a b" text', cursor: 9);
    await s.request(explicit: false);
    expect((calls.last.prompt.word, calls.last.fallback), ('a b', true));
    final before = f.reads;
    f.settings = const TerminalSuggestSettings(enabled: false);
    await s.request();
    f.settings = const TerminalSuggestSettings();
    f.trusted = false;
    await s.request();
    f.trusted = true;
    f.edit('git', integrated: false);
    await s.request();
    expect(f.reads, before);
  });

  test('$_prefix fixed kind priority, Git arguments and replacement safety',
      () async {
    final f = _Surface('git ');
    final s = f.bind([
      TerminalCompletionProvider(
          'fixture',
          (r) => const [
                TerminalCompletion('dev', TerminalCompletionKind.argument),
                TerminalCompletion('main', TerminalCompletionKind.argument),
                TerminalCompletion('--global', TerminalCompletionKind.option),
                TerminalCompletion('git', TerminalCompletionKind.method),
                TerminalCompletion('gz', TerminalCompletionKind.alias),
                TerminalCompletion('reject', TerminalCompletionKind.flag,
                    insertText: '\x1b[2J'),
                TerminalCompletion('invalid', TerminalCompletionKind.flag,
                    end: 42),
              ])
    ]);
    await s.request();
    expect(s.items.map((c) => c.item.label),
        ['git', 'gz', 'main', 'dev', '--global']);
    f.edit('other ');
    await s.request(kinds: {TerminalCompletionKind.argument});
    expect(s.items.map((c) => c.item.label), ['dev', 'main']);
  });

  test('$_prefix changed context revokes debounced and unresolved requests',
      () async {
    final f = _Surface()
      ..settings = const TerminalSuggestSettings(commands: true);
    var calls = 0;
    final pending = Completer<List<TerminalCompletion>>();
    final s = f.bind([
      TerminalCompletionProvider('fixture', (r) {
        calls++;
        return pending.future;
      })
    ]);
    s.input(true);
    f.edit('gi');
    f.version++;
    await Future<void>.delayed(const Duration(milliseconds: 25));
    expect(calls, 0);
    final work = s.request();
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);
    f.version++;
    pending.complete(const [TerminalCompletion('git', _method)]);
    await work;
    expect(s.items, isEmpty);
    expect(s.prompt, isNull);
  });

  test('$_prefix timeout, failure isolation, coalescing and bounded results',
      () async {
    final f = _Surface()
      ..settings = const TerminalSuggestSettings(commands: true);
    final slow = Completer<List<TerminalCompletion>>();
    final requests = <TerminalCompletionRequest>[];
    final model = f.bind([
      TerminalCompletionProvider('slow', (r) {
        requests.add(r);
        return slow.future;
      }),
      TerminalCompletionProvider(
          'many',
          (r) => Iterable.generate(
              10000, (i) => TerminalCompletion('abc$i', _method))),
      TerminalCompletionProvider(
          'broken', (r) async => throw const FormatException())
    ], timeout: 30);
    for (final s in ['a', 'ab', 'abc']) {
      model.input(true);
      f.edit(s);
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(requests.single.isCancelled, isTrue);
    expect(model.busy, isFalse);
    expect(model.items, hasLength(256));
    slow.complete(const [TerminalCompletion('abc', _method)]);
    await Future<void>.delayed(Duration.zero);
    expect(model.items.first.item.label, 'abc0');
    model.input(false);
    f.edit('abc');
    expect(model.items, isEmpty);
  });
}

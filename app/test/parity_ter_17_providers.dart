part of 'parity_ter_04_panel_test.dart';

void _terminalProviderTests() {
  if (!Platform.isWindows) return;
  const prefix = 'parity-ter-17-providers';
  const script = r'''
function Osc($data){[Console]::Write(([char]27).ToString()+']633;'+$data+[char]7)}
Osc 'A'
Osc 'P;Cwd=C:/work/active'
[Console]::Write('PROMPT> ')
Osc 'B'
$value=[Console]::ReadLine()
Osc 'C'
[Console]::WriteLine('RESULT='+$value)
Osc 'D;0'
$null=[Console]::ReadLine()
''';
  for (final mode in ['live', 'disabled', 'restricted', 'plain']) {
    testWidgets('$prefix Windows ConPTY $mode preserves input', (t) async {
      final h = _Host(t);
      final root = Directory(p.join(h.dir.path, 'workspace'))..createSync();
      if (mode != 'restricted') {
        final store = WorkspaceTrustStore(applicationDataDirectory: h.dir.path);
        await t
            .runAsync(() => store.setTrustForPaths([root.path], trusted: true));
        h.trustStore = _RunTrust(h.dir.path, (await t.runAsync(store.load))!);
      }
      final calls = <TerminalCompletionRequest>[];
      final slow = Completer<List<TerminalCompletion>>();
      var blocked = 0;
      final contents = mode == 'plain'
          ? script.replaceAll(RegExp("^Osc .+", multiLine: true), '')
          : script;
      await h.mount(autoFolder: root.path, providers: [
        TerminalCompletionProvider('fast', (request) {
          calls.add(request);
          return const [
            TerminalCompletion('git', TerminalCompletionKind.method)
          ];
        }),
        TerminalCompletionProvider('slow', (request) => slow.future),
        TerminalCompletionProvider('off', (request) {
          blocked++;
          return [];
        }),
        TerminalCompletionProvider(
            'failure', (request) => throw const FormatException()),
      ], settings: {
        'terminal.integrated.allowInUntrustedWorkspace': true,
        'terminal.integrated.suggest.enabled': mode != 'disabled',
        'terminal.integrated.suggest.quickSuggestions': {'commands': 'on'},
        'terminal.integrated.suggest.providers': {'off': false},
        'terminal.integrated.profiles.windows': {
          'Alpha': {
            'path': _ps,
            'args': [
              '-NoLogo',
              '-NoProfile',
              '-EncodedCommand',
              base64Encode(
                  Uint16List.fromList(contents.codeUnits).buffer.asUint8List())
            ]
          }
        }
      });
      await h.invoke(newTerminalCommand);
      final item = h.model.active!;
      await h.see(item, 'PROMPT>');
      final model = item.suggestions;
      final owner = item.controller;
      expect(item.focus.hasPrimaryFocus, isTrue);
      expect(owner.send('gi'), isTrue);
      await h.see(item, 'PROMPT> gi');
      if (mode == 'live') {
        await t.runAsync(() => until(
            () => model.items.isNotEmpty,
            () =>
                'missing live results, prompt=${model.prompt?.value} shell=${item.shellType} integration=${owner.screen.integration} cursor=${owner.screen.cursor} calls=${calls.length}'));
        expect(model.busy, isTrue);
        expect(model.items.single.item.label, 'git');
        final r = calls.last;
        expect((
          r.prompt.value,
          r.prompt.cursor,
          r.prompt.shell,
          r.prompt.cwd,
          r.prompt.cwdTrusted,
          r.explicit
        ), (
          'gi',
          2,
          'pwsh',
          'C:/work/active',
          false,
          false
        ));
      } else {
        await t.runAsync(
            () => model.request().timeout(const Duration(seconds: 2)));
        expect(model.items, isEmpty);
        expect(calls, isEmpty);
      }
      expect(blocked, 0);
      expect(owner.send('t\r'), isTrue);
      expect(model.items, isEmpty);
      slow.complete(
          const [TerminalCompletion('given', TerminalCompletionKind.method)]);
      await h.see(item, 'RESULT=git');
      expect(model.items, isEmpty);
      expect(model.busy, isFalse);
      await h.invoke(killAllTerminalsCommand);
      await model.request();
      expect(model.items, isEmpty);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  }
}

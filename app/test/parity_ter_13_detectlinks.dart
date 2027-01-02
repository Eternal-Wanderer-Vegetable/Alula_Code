part of 'parity_ter_04_panel_test.dart';

void _terminalDetectLinksTests() {
  if (!Platform.isWindows) return;
  testWidgets(
      'parity-ter-13-detectlinks detached window gets only current hint geometry',
      (t) async {
    final f = _TerminalWindowFixture(t);
    await f.mount();
    await f.move();
    const url = 'https://example.org/a';
    expect(await f.request('input', {'text': '$url\r'}), isTrue);
    await f.host.see(f.item, 'ONE=$url');
    final screen = f.item.controller.screen;
    final row = screen.rows.indexWhere((r) => r.text.contains('ONE=$url'));
    final revision = screen.revision;
    Future<Object?> hint(int x, int rev) => f.request('selection', {
          'query': <String, Object?>{
            'linkCell': [x, row],
            'revision': rev
          }
        });
    final result = await hint(6, revision);
    expect(result, {
      'revision': revision,
      'spans': [
        [row, 4, 4 + url.length, 4, 4 + url.length]
      ]
    });
    expect(await hint(-1, revision), isNull);
    expect(await hint(6, revision - 1), isNull);
    expect(await f.request('focus', {'focused': false}), isTrue);
    expect(await hint(6, revision), isFalse);
    expect(await f.request('focus', {'focused': true}), isTrue);
    expect(await f.settle(f.request('restore')), isTrue);
    expect(await hint(6, revision), isFalse);
    await f.host.invoke(killAllTerminalsCommand);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  testWidgets(
      'parity-ter-13-detectlinks ConPTY project and command directory, OSC 8, port, eviction',
      (t) async {
    final host = _Host(t);
    const source = r'''
function Osc($s){ [Console]::Write(([char]27).ToString()+']'+$s+[char]7) }
$null=[Console]::ReadLine()
[Console]::WriteLine('".\项目 文件.dart":21:4')
[Console]::WriteLine('BEFORE')
$null=[Console]::ReadLine()
$path=(Join-Path (Get-Location).Path 'child').Replace('\','/')
Osc ('633;P;Cwd='+$path)
Osc '633;A'
[Console]::Write('prompt> ')
Osc '633;B'
[Console]::WriteLine('sample')
Osc '633;C'
[Console]::WriteLine('./actual.rs:42:6')
[Console]::WriteLine('http://[::1]:9000/abc')
Osc '8;id=sample;https://example.org/x'
[Console]::Write('CLICKME')
Osc '8;;'
[Console]::WriteLine()
Osc '633;D;0'
[Console]::WriteLine('AFTER')
$null=[Console]::ReadLine()
for($i=0;$i -lt 100;$i++){[Console]::WriteLine('out '+$i)}
[Console]::WriteLine('SCROLLED')
$null=[Console]::ReadLine()
''';
    await host.mount(project: true, settings: {
      'terminal.integrated.profiles.windows': {
        'Alpha': {
          'path': _ps,
          'args': [
            '-NoLogo',
            '-NoProfile',
            '-EncodedCommand',
            base64Encode(
                Uint16List.fromList(source.codeUnits).buffer.asUint8List())
          ]
        }
      }
    });
    final root = p.join(host.dir.path, 'project');
    final first = File(p.join(root, '项目 文件.dart'))..writeAsStringSync('first');
    final sub = Directory(p.join(root, 'child'))..createSync();
    final second = File(p.join(sub.path, 'actual.rs'))
      ..writeAsStringSync('second');
    await host.invoke(newTerminalCommand);
    final item = host.model.active!;
    final owner = item.controller;
    expect(owner.send('\r'), isTrue);
    await host.see(item, 'BEFORE');
    final view = t.widget<TerminalViewport>(find.byType(TerminalViewport));
    expect(view.links, same(item.links));
    final fallback = (await t.runAsync(() => item.links.detect()))!.single;
    expect(fallback.target, first.path);
    expect((fallback.line, fallback.column), (21, 4));
    expect(owner.send('\r'), isTrue);
    await host.see(item, 'AFTER');
    expect(fallback.current, isFalse);
    final version = owner.inputVersion;
    final hits = (await t.runAsync(() => item.links.detect()))!;
    final file = hits.singleWhere((h) => h.target == second.path);
    expect((file.line, file.column), (42, 6));
    expect(hits.singleWhere((h) => h.kind == TerminalLinkKind.localPort).target,
        'http://[::1]:9000/abc');
    expect(hits.singleWhere((h) => h.kind == TerminalLinkKind.explicit).target,
        'https://example.org/x');
    expect(owner.inputVersion, version);
    expect(owner.send('\r'), isTrue);
    await host.see(item, 'SCROLLED');
    expect(file.current, isFalse);
    expect((await t.runAsync(() => item.links.detect()))!, isEmpty);
    await host.invoke(killAllTerminalsCommand);
    expect(await item.links.detect(), isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}

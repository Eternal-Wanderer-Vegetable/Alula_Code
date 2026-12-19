import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final runtime = p.absolute(
      'native', 'tsserver', Platform.isWindows ? 'node.exe' : 'node');
  final service = p.absolute('..', 'scripts', 'html-language-server');
  final native = File(runtime).existsSync() &&
      Directory(p.join(service, 'node_modules')).existsSync();

  test('HTML highlights reject cancelled and stale UTF-16 snapshots', () async {
    final core = AlulaCore.load();
    expect(core.abiVersion, expectedAbiVersion);
    final root = Directory.systemTemp.createTempSync('alula-highlights-');
    const text = '\uFEFF😀<section>section\r\n👩‍💻é</section>';
    final file = File(p.join(root.path, 'index.html'))..writeAsStringSync(text);
    final bytes = file.readAsBytesSync();
    final doc = core.openDoc(56912, text);
    addTearDown(() {
      core.lsp.shutdownWorkspace(root.path);
      doc.close();
      root.deleteSync(recursive: true);
    });
    core.lsp.setUri(doc.id, file.uri.toString());
    core.lsp.start(doc.id, root.path, [runtime, p.join(service, 'server.mjs')]);
    core.lsp.didOpen(doc.id, languageId: 'html');
    final start = text.indexOf('section');
    var current = true;
    Future<DocumentHighlights?> read(int offset) =>
        core.lsp.documentHighlights(doc.id, offset, isCurrent: () => current);
    final cancelled = read(start + 1);
    current = false;
    expect(await cancelled, isNull);
    current = true;
    final first = await read(start + 1);
    expect(first!.version, doc.version);
    expect(first.items, [
      (start: start, end: start + 7, kind: 2),
      (start: text.lastIndexOf('section'), end: text.length - 1, kind: 2),
    ]);
    final stale = read(start + 1);
    const prefix = '😀\r\n';
    doc.apply([const TextOp.insert(1, prefix)]);
    expect(await stale, isNull);
    final next = await read(start + prefix.length + 1);
    expect(next!.version, doc.version);
    expect(next.items.map((item) => item.start),
        first.items.map((item) => item.start + prefix.length));
    expect(doc.resync().content, text.replaceRange(1, 1, prefix));
    expect(file.readAsBytesSync(), bytes);
  }, skip: !native);
}

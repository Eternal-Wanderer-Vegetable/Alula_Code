import 'dart:async';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('unopened diagnostic transport keeps provider positions and version',
      () async {
    final core = AlulaCore.load();
    expect(core.abiVersion, expectedAbiVersion);
    final root = Directory.systemTemp.createTempSync('alula-unopened-ffi');
    final executable = p.join(
      Directory.current.parent.path,
      'target',
      'debug',
      Platform.isWindows
          ? 'async_completion_fake_lsp.exe'
          : 'async_completion_fake_lsp',
    );
    expect(File(executable).existsSync(), isTrue);
    const source = '\ufeff😀\r\nsource';
    const open = 'file:///E:/fixture/m_open.rs';
    final drive = Platform.isWindows ? 'e' : 'E';
    final before = 'file:///$drive:/fixture/a_unopened.rs';
    final after = 'file:///$drive:/fixture/z_unopened.rs';
    final doc = core.openDoc(987637, source);
    addTearDown(() {
      core.lsp.shutdownWorkspace(root.path);
      doc.close();
      root.deleteSync(recursive: true);
    });
    core.lsp.start(doc.id, root.path, [
      executable,
      p.join(root.path, 'requests.log'),
      '0',
      'unopened-diagnostics',
    ]);
    final firstSignal = Completer<void>();
    final nextSignal = Completer<void>();
    var signals = 0;
    final subscription = core.lsp.subscribeDiagnostics(doc.id, () {
      signals++;
      if (signals == 1) firstSignal.complete();
      if (signals == 2) nextSignal.complete();
    });
    expect(subscription, isNotNull);
    final watch = subscription!;
    addTearDown(watch.close);
    expect(core.lsp.subscribeDiagnostics(doc.id, () {}), isNull);

    core.lsp.setUri(doc.id, open);
    core.lsp.didOpen(doc.id, languageId: 'rust');

    final timer = Stopwatch()..start();
    WorkspaceDiagnosticCandidate? next;
    do {
      next = core.lsp.nextUnopenedDiagnostic(
        doc.id,
        cursorUri: open,
        openUris: const [open],
      );
      if (next?.uri == after) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    } while (timer.elapsed < const Duration(seconds: 3));
    expect(next, isNotNull);
    expect(next!.uri, after);
    expect(next.wrapped, isFalse);
    expect(next.unopenedTotal, 3);
    expect(next.unopenedBeforeFile, 1);
    expect(next.fileTotal, 2);
    expect(next.diagnostic['message'], '😀 later marker');
    expect(next.diagnostic['line'], 1);
    expect(next.diagnostic['character'], 3);
    expect(next.diagnostic['endCharacter'], 9);
    expect(next.diagnostic['code'], 30);
    expect(next.diagnostic.containsKey('documentVersion'), isFalse);
    for (final forward in [true, false]) {
      for (final byPosition in [true, false]) {
        final candidate = core.lsp.nextUnopenedDiagnostic(
          doc.id,
          cursorUri: open,
          openUris: [open, before],
          forward: forward,
          byPosition: byPosition,
        )!;
        expect(candidate.uri, after);
        expect(candidate.wrapped, !forward);
        expect(candidate.diagnostic['severity'], forward == byPosition ? 2 : 1);
        expect(candidate.diagnostic['line'], forward == byPosition ? 0 : 1);
        expect(candidate.unopenedTotal, 2);
      }
    }

    // The provider publishes the warning before the error. Sorting must
    // happen before the page break, including on a resumed locale-ordered tree.
    for (final table in [true, false]) {
      var comparisons = 0;
      final rows = <(String, int)>[];
      Map<String, Object?>? resume;
      do {
        final response = core.lsp.unopenedDiagnosticsPage(
          doc.id,
          openUris: [open],
          limit: 1,
          tableMode: table,
          comparePaths: (a, b) {
            comparisons++;
            return b.compareTo(a);
          },
          cursor: resume,
        );
        expect(response['status'], 'page');
        final row = (response['items'] as List).single as Map;
        rows.add((row['uri'] as String, row['diagnostic']['severity'] as int));
        resume = response['nextCursor'] as Map<String, Object?>?;
        expect(rows.length, lessThanOrEqualTo(3));
      } while (resume != null);
      expect(comparisons, table ? 0 : 1);
      expect(
          rows,
          table
              ? [(before, 1), (after, 1), (after, 2)]
              : [(after, 1), (after, 2), (before, 1)]);
    }

    final prev = core.lsp.nextUnopenedDiagnostic(
      doc.id,
      cursorUri: open,
      openUris: const [open],
      forward: false,
    );
    expect(prev?.uri, before);
    expect(prev?.wrapped, isFalse);
    expect(prev?.unopenedTotal, 3);
    expect(prev?.unopenedBeforeFile, 0);
    expect(prev?.fileTotal, 1);
    final wrapped = core.lsp.nextUnopenedDiagnostic(
      doc.id,
      cursorUri: after,
      openUris: const [open],
    );
    expect(wrapped?.uri, before);
    expect(wrapped?.wrapped, isTrue);
    expect(
        core.lsp.nextUnopenedDiagnostic(
          doc.id,
          cursorUri: null,
          openUris: [before, open, after],
        ),
        isNull);
    final firstPage = core.lsp.unopenedDiagnosticsPage(
      doc.id,
      openUris: const [open],
      limit: 1,
    );
    final snapshot = firstPage['snapshot'] as String;
    final cursor = firstPage['nextCursor'] as Map<String, Object?>;
    expect(firstPage['status'], 'page');
    expect(firstPage['counts'], {'errors': 2, 'warnings': 1, 'infos': 0});
    expect(firstPage['items'], hasLength(1));
    expect((firstPage['items'] as List).single['uri'], before);
    final nextPage = core.lsp.unopenedDiagnosticsPage(
      doc.id,
      openUris: const [open],
      limit: 2,
      cursor: cursor,
    );
    expect(nextPage['status'], 'page');
    expect(nextPage['snapshot'], snapshot);
    expect(nextPage.containsKey('counts'), isFalse);
    expect(nextPage['nextCursor'], isNull);
    expect(
        (nextPage['items'] as List).map((item) => item['uri']), [after, after]);
    expect(
      (nextPage['items'] as List).map((item) => item['diagnostic']['severity']),
      [2, 1],
    );
    final unchanged = core.lsp.unopenedDiagnosticsPage(
      doc.id,
      openUris: const [open, open],
      knownSnapshot: snapshot,
    );
    expect(unchanged, {'status': 'unchanged', 'snapshot': snapshot});
    final stale = core.lsp.unopenedDiagnosticsPage(
      doc.id,
      openUris: [open, before],
      cursor: cursor,
    );
    expect(stale['status'], 'stale');
    expect(stale['snapshot'], isNot(snapshot));
    expect(
      () => core.lsp.unopenedDiagnosticsPage(
        doc.id,
        openUris: const [open],
        cursor: {...cursor, 'markerIndex': 1000},
      ),
      throwsA(
        isA<AlulaException>().having(
          (error) => error.code,
          'code',
          'InvalidDiagnosticPage',
        ),
      ),
    );
    expect(
      () => core.lsp
          .unopenedDiagnosticsPage(doc.id, openUris: const [], limit: 0),
      throwsA(isA<AlulaException>().having(
        (error) => error.code,
        'code',
        'InvalidDiagnosticPage',
      )),
    );
    await firstSignal.future.timeout(const Duration(seconds: 3));
    expect(signals, 1);

    Future<void> publishFor(String uri) async {
      core.lsp.didClose(doc.id);
      core.lsp.setUri(doc.id, uri);
      core.lsp.didOpen(doc.id, languageId: 'rust');
      final timer = Stopwatch()..start();
      while (core.lsp.diagnostics(doc.id).isEmpty &&
          timer.elapsed < const Duration(seconds: 3)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(core.lsp.diagnostics(doc.id), isNotEmpty);
    }

    watch.resume();
    await publishFor('file:///E:/fixture/next.rs');
    await nextSignal.future.timeout(const Duration(seconds: 3));
    expect(signals, 2);

    watch.close();
    await publishFor('file:///E:/fixture/after_unsubscribe.rs');
    await Future<void>.delayed(Duration.zero);
    expect(signals, 2);
    expect(doc.resync().content, source);
    expect(doc.version, 1);
  });
}

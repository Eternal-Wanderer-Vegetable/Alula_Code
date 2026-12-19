import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

String nativeTestPath(String path) => p.normalize(p.absolute(path));

Directory createAliasedTempFixture(String prefix) {
  final container = Directory.systemTemp.createTempSync(prefix);
  if (!Platform.isWindows) {
    addTearDown(() => deleteWatchedFixture(container));
    return container;
  }
  final target = Directory(p.join(container.path, 'physical'))..createSync();
  final alias = Directory(p.join(container.path, 'junction'));
  addTearDown(() async {
    if (alias.existsSync()) await alias.delete();
    await deleteWatchedFixture(container);
  });
  final result = Process.runSync(
    'cmd.exe',
    ['/d', '/c', 'mklink', '/J', alias.path, target.path],
  );
  expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  return Directory(p.join(alias.path, 'fixture'))..createSync();
}

Future<void> deleteWatchedFixture(Directory directory,
    {WidgetTester? tester}) async {
  Future<bool> remove(int attempt) async {
    try {
      await directory.delete(recursive: true);
      return true;
    } on PathAccessException catch (error) {
      if (!Platform.isWindows ||
          error.osError?.errorCode != 32 ||
          attempt == 9) {
        rethrow;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return false;
    } on PathNotFoundException {
      if (!directory.existsSync()) return true;
      rethrow;
    }
  }

  // Native watch cancellation needs real time. A pending trust-store read
  // also needs the widget test's clock to resume and close its file handle.
  for (var attempt = 0;; attempt++) {
    if (tester == null) {
      if (await remove(attempt)) return;
    } else {
      final done = await tester.runAsync(() => remove(attempt));
      if (done != false) return; // runAsync reports exceptions to the binding.
      await tester.pump();
    }
  }
}

String workbenchFileUri(String path) {
  final normalized = nativeTestPath(path).replaceAll(r'\', '/');
  final uriPath = normalized.startsWith(RegExp(r'[A-Za-z]:/'))
      ? '${normalized[0].toLowerCase()}${normalized.substring(1)}'
      : normalized;
  return Uri.file(uriPath).toString();
}

Finder explorerFileNode(String path) => find.byWidgetPredicate((widget) {
      final key = widget.key;
      if (key is! ValueKey<String> || !key.value.startsWith('explorer-node:')) {
        return false;
      }
      return nativeTestPath(key.value.substring('explorer-node:'.length)) ==
          nativeTestPath(path);
    });

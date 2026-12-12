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

Future<void> deleteWatchedFixture(Directory directory) async {
  // Windows can keep a directory handle briefly after native watch cancellation.
  for (var attempt = 0;; attempt++) {
    try {
      await directory.delete(recursive: true);
      return;
    } on PathAccessException catch (error) {
      if (!Platform.isWindows ||
          error.osError?.errorCode != 32 ||
          attempt == 9) {
        rethrow;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    } on PathNotFoundException {
      if (!directory.existsSync()) return;
      rethrow;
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

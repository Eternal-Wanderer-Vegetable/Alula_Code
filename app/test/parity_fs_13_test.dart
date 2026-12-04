import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workspace/local_file_uri.dart';
import 'package:alula_app/workspace/workspace_watcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final vectors = (jsonDecode(
    File('test/fixtures/parity-fs-13.json').readAsStringSync(),
  ) as List)
      .cast<Map<String, Object?>>();
  for (final vector in vectors) {
    test('FS-13 ${vector['name']}', () {
      final windows = vector['platform'] == 'windows';
      final path = vector['path']! as String;
      final referenceUri = vector['uri']! as String;
      final candidate = vector['candidate']! as String;
      String key(String path) => localFilePathKey(path, windows: windows);
      final encoded = localFileUri(path, windows: windows);
      expect(
          key(localPathFromFileUri(referenceUri, windows: windows)), key(path));
      expect(key(localPathFromFileUri(encoded, windows: windows)), key(path));
      expect(
        localPathFromFileUri(encoded, windows: windows),
        windows ? anyOf(path, path.replaceFirst('C:', 'c:')) : path,
      );
      expect(key(path) == key(candidate), vector['equal']);
    });
  }

  test('FS-13 accepts localhost and normalizes Windows extended path keys', () {
    expect(
        localPathFromFileUri('file://localhost/tmp/100%2525', windows: false),
        '/tmp/100%25');
    expect(localPathFromFileUri('file://localhost/c%3A/a', windows: true),
        r'c:\a');
    expect(localPathFromFileUri('file://localhost/share/a', windows: true),
        r'\\localhost\share\a');
    expect(localFilePathKey(r'\\?\C:\Docs\a', windows: true),
        localFilePathKey(r'c:\docs\A', windows: true));
    expect(localFilePathKey(r'\\?\UNC\SERVER\Share\a', windows: true),
        localFilePathKey(r'\\server\share\A', windows: true));
  });

  test('FS-13 reports invalid local URIs as FormatException', () {
    for (final value in [
      'https://example.org/file',
      'file:relative.txt',
      'file://server',
      'file:///tmp/a%ZZ',
      'file:///tmp/a%FF',
      'file:///tmp/a%00',
      'file:///tmp/a%2Fb',
      'file:///tmp/raw space',
      'file:///tmp/a#fragment',
      'file:///tmp/a?query',
      'file://user@localhost/share/a',
      'file://localhost:99/share/a',
    ]) {
      for (final windows in [false, true]) {
        expect(() => localPathFromFileUri(value, windows: windows),
            throwsFormatException,
            reason: value);
      }
    }
    expect(() => localPathFromFileUri('file://server/share/a', windows: false),
        throwsFormatException);
    for (final uri in [
      'file://server/',
      'file:////server',
      'file://./pipe/name'
    ]) {
      expect(() => localPathFromFileUri(uri, windows: true),
          throwsFormatException);
    }
    expect(localPathFromFileUri('file:////server/share/a', windows: true),
        r'\\server\share\a');
    expect(() => localPathFromFileUri('file:///c:/dir/a%5Cb', windows: true),
        throwsFormatException);
  });

  test('FS-13 POSIX dot segments follow native symlink traversal', () {
    final temp = Directory.systemTemp.createTempSync('alula-fs-13');
    addTearDown(() => temp.deleteSync(recursive: true));
    final real = Directory('${temp.path}/parent/dir')
      ..createSync(recursive: true);
    Link('${temp.path}/link').createSync(real.path);
    File('${temp.path}/parent/target.txt')
        .writeAsStringSync('through the link');
    File('${temp.path}/target.txt').writeAsStringSync('at the workspace root');

    final path = '${temp.path}/link/../target.txt';
    final decoded = localPathFromFileUri(localFileUri(path));
    expect(decoded, path);
    expect(File(decoded).readAsStringSync(), 'through the link');
  }, skip: Platform.isWindows);

  test('FS-13 watcher accepts the round-tripped native workspace path',
      () async {
    final temp = Directory.systemTemp.createTempSync('alula-fs-13');
    addTearDown(() => temp.deleteSync(recursive: true));
    final workspace = Directory('${temp.path}/中文 100%25 #')..createSync();
    final decoded = localPathFromFileUri(localFileUri(workspace.absolute.path));
    final changed = Completer<void>();
    final watcher = WorkspaceWatcher(
      root: decoded,
      debounce: const Duration(milliseconds: 40),
      onChanged: (_) {
        if (!changed.isCompleted) changed.complete();
      },
    );
    addTearDown(watcher.stop);
    await watcher.start();
    File('${workspace.path}/changed.txt').writeAsStringSync('observed');
    await changed.future.timeout(const Duration(seconds: 5));
  });
}

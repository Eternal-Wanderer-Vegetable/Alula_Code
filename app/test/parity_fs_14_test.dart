import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/workspace/workspace_watcher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  const original = '\uFEFF😀\r\noriginal';
  const replacement = '\uFEFF😀\r\nreplacement';
  late Directory root;
  late File file;
  late AlulaWorkspace workspace;
  late AlulaDoc doc;

  setUp(() {
    root = Directory.systemTemp.createTempSync('alula-fs-14-');
    addTearDown(() => root.deleteSync(recursive: true));
    file = File(p.join(root.path, '文档 #.txt'))..writeAsStringSync(original);
    final core = AlulaCore.load();
    expect(core.abiVersion, expectedAbiVersion);
    workspace = AlulaWorkspace.of(core);
    doc = core.openDoc(73014, '😀\nreplacement');
    addTearDown(doc.close);
  });

  test('stat, list, read, atomic write and watch use the same local file',
      () async {
    final folder = Directory(p.join(root.path, 'folder'))..createSync();
    expect(workspace.stat(folder.path).kind, LocalFileKind.directory);
    final stat = workspace.stat(file.path);
    expect(stat.kind, LocalFileKind.file);
    expect(stat.size, utf8.encode(original).length);
    expect(stat.modifiedMilliseconds, greaterThan(0));
    expect(stat.readonly, isFalse);
    expect(stat.isSymlink, isFalse);
    final entries = workspace.listDir(root.path);
    expect(entries.map((row) => row['path']), [folder.path, file.path]);
    expect(entries.map((row) => row['is_dir']), [true, false]);

    final source = workspace.readFileDocument(file.path);
    expect(source.content, '😀\noriginal');
    expect(source.options.bom, isTrue);
    final observed = Completer<void>();
    final watcher = WorkspaceWatcher(
      root: root.path,
      debounce: const Duration(milliseconds: 30),
      onChanged: (_) {
        if (!observed.isCompleted) observed.complete();
      },
    );
    addTearDown(watcher.stop);
    await watcher.start();
    expect(watcher.isWatching, isTrue);
    doc.saveFile(file.path, options: source.options);
    await observed.future.timeout(const Duration(seconds: 5));
    expect(file.readAsBytesSync(), utf8.encode(replacement));
    expect(workspace.listDir(root.path).map((row) => row['path']),
        [folder.path, file.path]);
    await watcher.stop();
    expect(watcher.isWatching, isFalse);
  });

  test('missing and wrong target types have distinct errors', () {
    final missing = p.join(root.path, 'missing');
    expect(() => workspace.stat(missing), _fileError('NotFound'));
    expect(() => workspace.listDir(missing), _fileError('NotFound'));
    expect(() => workspace.readFile(missing), _fileError('NotFound'));
    expect(
        () => doc.saveFile(p.join(missing, 'new.txt')), _fileError('NotFound'));
    expect(() => workspace.listDir(file.path), _fileError('NotADirectory'));
    expect(() => workspace.readFile(root.path), _fileError('IsADirectory'));
    expect(() => doc.saveFile(root.path), _fileError('IsADirectory'));
    expect(file.readAsBytesSync(), utf8.encode(original));
    doc.saveFile(missing);
    expect(workspace.readFile(missing), '😀\nreplacement');
  });

  test('read-only target remains readable and keeps its original bytes', () {
    if (Platform.isWindows) {
      _run('attrib', ['+R', file.path]);
      addTearDown(() => _run('attrib', ['-R', file.path]));
    } else {
      _run('chmod', ['444', file.path]);
    }

    expect(workspace.stat(file.path).readonly, isTrue);
    expect(workspace.readFile(file.path), '😀\noriginal');
    expect(() => doc.saveFile(file.path), _fileError('ReadOnlyFile'));
    expect(file.readAsBytesSync(), utf8.encode(original));
    expect(root.listSync().map((entry) => entry.path), [file.path]);
  });

  test('denied directory is reported and failed staging preserves the file',
      () {
    try {
      _run('chmod', ['000', root.path]);
      expect(() => workspace.stat(file.path), _fileError('PermissionDenied'));
      expect(
          () => workspace.listDir(root.path), _fileError('PermissionDenied'));
      expect(
          () => workspace.readFile(file.path), _fileError('PermissionDenied'));
      expect(() => doc.saveFile(file.path), _fileError('PermissionDenied'));

      _run('chmod', ['500', root.path]);
      expect(workspace.readFile(file.path), '😀\noriginal');
      expect(() => doc.saveFile(file.path), _fileError('PermissionDenied'));
    } finally {
      _run('chmod', ['700', root.path]);
    }
    expect(file.readAsBytesSync(), utf8.encode(original));
    expect(root.listSync().map((entry) => entry.path), [file.path]);
  }, skip: Platform.isWindows || _run('id', ['-u']).trim() == '0');

  test('Windows ACL denies file I/O even with a writable parent', () {
    final account = _run('whoami', ['/user', '/fo', 'csv', '/nh']);
    final sid = RegExp(r'S-1-[\d-]+').firstMatch(account)!.group(0);
    _run('icacls', [file.path, '/deny', '*$sid:(RD,WD)']);
    try {
      expect(workspace.stat(file.path).readonly, isFalse);
      expect(
          () => workspace.readFile(file.path), _fileError('PermissionDenied'));
      expect(() => doc.saveFile(file.path), _fileError('PermissionDenied'));
    } finally {
      _run('icacls', [file.path, '/remove:d', '*$sid']);
    }
    expect(file.readAsBytesSync(), utf8.encode(original));
    expect(root.listSync().map((entry) => entry.path), [file.path]);
  }, skip: !Platform.isWindows);
}

Matcher _fileError(String code) =>
    throwsA(isA<AlulaException>().having((error) => error.code, 'code', code));

String _run(String executable, List<String> arguments) {
  final result = Process.runSync(executable, arguments);
  if (result.exitCode != 0) {
    throw ProcessException(executable, arguments,
        '${result.stdout}\n${result.stderr}', result.exitCode);
  }
  return result.stdout as String;
}

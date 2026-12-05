import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/explorer_delete.dart';
import 'package:path/path.dart' as p;

// Manual desktop probe. Every path is created here and is unique to this run.
Future<void> main(List<String> arguments) async {
  final fixture = jsonDecode(
    File('../tools/vscode-parity/fixtures/fs-02/delete.json')
        .readAsStringSync(),
  ) as Map<String, dynamic>;
  final bytes = utf8.encode(fixture['bytes'] as String);
  final sandbox = Directory.systemTemp.createTempSync('alula-fs02-native-');
  final file = File(p.join(
    sandbox.path,
    '${p.basename(sandbox.path)}-${fixture['file']}',
  ))
    ..writeAsBytesSync(bytes);
  try {
    final result = await deleteExplorerEntries(
      [(root: sandbox.path, path: file.path)],
      true,
    );
    if (arguments.contains('--expect-trash-failure')) {
      if (result.failures.length != 1 ||
          result.removed.isNotEmpty ||
          !file.existsSync() ||
          base64Encode(file.readAsBytesSync()) != base64Encode(bytes)) {
        throw StateError(
            'Expected trash to fail and preserve the original file');
      }
      stdout.writeln('Native trash failure preserved all source bytes');
      return;
    }
    if (result.failures.isNotEmpty ||
        result.removed.length != 1 ||
        file.existsSync()) {
      throw StateError('Native recycle failed: ${result.failures}');
    }
    if (Platform.isWindows) {
      const script = r'''
$ErrorActionPreference = 'Stop'
$shell = New-Object -ComObject Shell.Application
$bin = $shell.Namespace(10)
for ($count = 0; $count -lt 100; $count++) {
  $item = @($bin.Items() | Where-Object { $_.Name.StartsWith($env:ALULA_FIXTURE_ID + '-') })
  if ($item.Count -eq 1) { break }
  Start-Sleep -Milliseconds 50
}
if ($item.Count -ne 1) { throw "Expected exactly one matching Recycle Bin entry" }
$parent = $item[0].ExtendedProperty('System.Recycle.DeletedFrom')
$name = $item[0].ExtendedProperty('System.FileName')
$restored = Join-Path -Path $parent -ChildPath $name
$item[0].InvokeVerb('undelete')
for ($count = 0; $count -lt 100; $count++) {
  if (Test-Path -LiteralPath $restored) { exit 0 }
  Start-Sleep -Milliseconds 50
}
throw "The Recycle Bin entry did not restore to the original path"
''';
      final shell = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        script
      ], environment: {
        'ALULA_FIXTURE_ID': p.basename(sandbox.path),
      });
      if (shell.exitCode != 0) {
        throw StateError('Recycle Bin lookup/restore failed: ${shell.stderr}');
      }
    } else if (Platform.isLinux) {
      final dataHome = Platform.environment['XDG_DATA_HOME'] ??
          p.join(Platform.environment['HOME']!, '.local', 'share');
      final relative = p.basename(file.path);
      final trashRoot = p.join(dataHome, 'Trash');
      final info = File(p.join(trashRoot, 'info', '$relative.trashinfo'));
      final entry = File(p.join(trashRoot, 'files', relative));
      final original = info.readAsLinesSync().singleWhere(
            (line) => line.startsWith('Path='),
          );
      if (Uri.decodeComponent(original.substring(5)) != file.path ||
          !entry.existsSync()) {
        throw StateError(
            'The FreeDesktop trash record did not match the fixture');
      }
      entry.renameSync(file.path);
      info.deleteSync();
    } else {
      throw UnsupportedError('The read-back probe covers Windows and Linux');
    }
    if (base64Encode(file.readAsBytesSync()) != base64Encode(bytes)) {
      throw StateError('Restored bytes did not match the original fixture');
    }
    stdout.writeln('Native trash entry verified and restored byte for byte');
  } finally {
    sandbox.deleteSync(recursive: true);
  }
}

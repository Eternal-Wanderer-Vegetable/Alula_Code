import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// File system boundary for terminal discovery. No candidate shell is run.
abstract interface class TerminalProfileProbe {
  Map<String, String> get environment;
  Future<bool> executable(String path);
  Future<List<String>> children(String path);
  Future<List<String>> unixShells();
  Future<List<String>> distributions(Future<void> cancelled);
}

class DesktopProfileProbe implements TerminalProfileProbe {
  const DesktopProfileProbe();

  @override
  Map<String, String> get environment => Platform.environment;

  @override
  Future<bool> executable(String path) async {
    final stat = await File(path).stat();
    return stat.type == FileSystemEntityType.file &&
        (Platform.isWindows || stat.mode & 0x49 != 0);
  }

  @override
  Future<List<String>> children(String path) => Directory(path)
      .list(followLinks: false)
      .take(512)
      .map((entry) => p.basename(entry.path))
      .toList();

  @override
  Future<List<String>> unixShells() async {
    final file = await File('/etc/shells').open();
    try {
      final data = await file.read(65536);
      return const LineSplitter()
          .convert(utf8.decode(data, allowMalformed: true));
    } finally {
      await file.close();
    }
  }

  @override
  Future<List<String>> distributions(Future<void> cancelled) async {
    if (!Platform.isWindows) return const [];
    final build = RegExp(r'build\s+(\d+)', caseSensitive: false)
        .firstMatch(Platform.operatingSystemVersion)?[1];
    if (build != null && (int.tryParse(build) ?? 0) < 19041) return const [];
    final root = Platform.environment['SystemRoot'];
    if (root == null || !p.isAbsolute(root)) return const [];
    final folder = Platform.environment.containsKey('PROCESSOR_ARCHITEW6432')
        ? 'Sysnative'
        : 'System32';
    final tool = p.join(root, folder, 'wsl.exe');
    // Only the host system tool can be queried. Never use a configured path,
    // command interpreter, shell environment override or a distribution name.
    Process? child;
    var stopped = false;
    void stop() {
      stopped = true;
      child?.kill();
    }

    unawaited(cancelled.then((_) => stop()));
    final deadline = Timer(const Duration(seconds: 1), stop);
    try {
      if (!await File(tool).exists() || stopped) return const [];
      final proc = await Process.start(tool, const ['-l', '-q'],
          environment: const {'WSL_UTF8': '0'});
      child = proc;
      if (stopped) stop();
      final bytes = BytesBuilder(copy: false);
      final statuses = await Future.wait([
        proc.stdout.forEach((chunk) {
          if (bytes.length + chunk.length > 65536) {
            stop();
          } else {
            bytes.add(chunk);
          }
        }),
        proc.stderr.drain<void>(),
        proc.stdin.close(),
        proc.exitCode,
      ]);
      if (stopped || statuses.last != 0 || bytes.length.isOdd) return const [];
      final view = ByteData.sublistView(bytes.takeBytes());
      final text = String.fromCharCodes([
        for (var i = 0; i < view.lengthInBytes; i += 2)
          view.getUint16(i, Endian.little)
      ]);
      return const LineSplitter().convert(text.replaceFirst('\uFEFF', ''));
    } finally {
      deadline.cancel();
      child?.kill();
      child = null;
    }
  }
}

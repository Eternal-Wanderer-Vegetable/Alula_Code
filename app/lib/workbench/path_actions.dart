import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:path/path.dart' as p;

class FileManagerCommand {
  const FileManagerCommand(
    this.executable,
    this.arguments, {
    this.waitForExit = false,
  });

  final String executable;
  final List<String> arguments;
  final bool waitForExit;
}

class WorkbenchPathActions {
  const WorkbenchPathActions._();

  static String terminalWorkingDirectory(
    String path, {
    required bool isDirectory,
  }) =>
      isDirectory ? path : p.dirname(path);

  static List<FileManagerCommand> revealCommands(
    String path, {
    TargetPlatform? platform,
  }) {
    switch (platform ?? defaultTargetPlatform) {
      case TargetPlatform.windows:
        return const []; // Windows uses the Shell API directly.
      case TargetPlatform.macOS:
        return [
          FileManagerCommand(
            '/usr/bin/open',
            ['-R', path],
            waitForExit: true,
          ),
        ];
      case TargetPlatform.linux:
        final uri = Uri.file(path).toString().replaceAll("'", '%27');
        return [
          FileManagerCommand(
              'gdbus',
              [
                'call',
                '--session',
                '--timeout',
                '3',
                '--dest',
                'org.freedesktop.FileManager1',
                '--object-path',
                '/org/freedesktop/FileManager1',
                '--method',
                'org.freedesktop.FileManager1.ShowItems',
                "['$uri']",
                "''",
              ],
              waitForExit: true),
          FileManagerCommand('xdg-open', [p.dirname(path)]),
        ];
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
      case TargetPlatform.iOS:
        return const [];
    }
  }

  static Future<bool> revealInFileManager(
    String path, {
    TargetPlatform? platform,
  }) async {
    final target = platform ?? defaultTargetPlatform;
    if (target == TargetPlatform.windows) {
      return Platform.isWindows &&
          await Isolate.run(() => _selectInWindowsExplorer(path));
    }
    for (final command in revealCommands(path, platform: target)) {
      try {
        if (command.waitForExit) {
          final result = await Process.run(
            command.executable,
            command.arguments,
          );
          if (result.exitCode == 0) return true;
          continue;
        }
        await Process.start(
          command.executable,
          command.arguments,
          mode: ProcessStartMode.detached,
        );
        return true;
      } on ProcessException {
        // Try the next platform fallback when the preferred file-manager API
        // is unavailable.
      }
    }
    return false;
  }
}

bool _selectInWindowsExplorer(String path) {
  final ole = DynamicLibrary.open('ole32.dll');
  final shell = DynamicLibrary.open('shell32.dll');
  final initialize = ole.lookupFunction<Int32 Function(Pointer<Void>, Uint32),
      int Function(Pointer<Void>, int)>('CoInitializeEx');
  final uninitialize =
      ole.lookupFunction<Void Function(), void Function()>('CoUninitialize');
  final makeItem = shell.lookupFunction<Pointer<Void> Function(Pointer<Utf16>),
      Pointer<Void> Function(Pointer<Utf16>)>('ILCreateFromPathW');
  final freeItem = shell.lookupFunction<Void Function(Pointer<Void>),
      void Function(Pointer<Void>)>('ILFree');
  final select = shell.lookupFunction<
      Int32 Function(Pointer<Void>, Uint32, Pointer<Void>, Uint32),
      int Function(Pointer<Void>, int, Pointer<Void>, int)>(
    'SHOpenFolderAndSelectItems',
  );

  final result = initialize(nullptr, 2); // COINIT_APARTMENTTHREADED
  const changedMode = -2147417850; // RPC_E_CHANGED_MODE, already initialized.
  if (result < 0 && result != changedMode) return false;
  try {
    return using((arena) {
      final item = makeItem(path.toNativeUtf16(allocator: arena));
      if (item == nullptr) return false;
      try {
        return select(item, 0, nullptr, 0) == 0;
      } finally {
        freeItem(item);
      }
    });
  } finally {
    if (result >= 0) uninitialize();
  }
}

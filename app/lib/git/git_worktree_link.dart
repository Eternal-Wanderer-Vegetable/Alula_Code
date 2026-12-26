import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart' as win;

/// Match Node's directory links. Git treats a Windows symlink as a file,
/// whereas a junction still matches directory-only rules such as /cache/.
Future<void> createWorktreeDirectoryLink(
    String source, String destination) async {
  if (!Platform.isWindows) {
    await Link(destination).create(source);
    return;
  }
  await Isolate.run(() => _createJunction(source, destination));
}

void _createJunction(String source, String destination) {
  final local = RegExp(r'^[a-zA-Z]:\\');
  if (!local.hasMatch(source) ||
      !local.hasMatch(destination) ||
      source.contains('\x00') ||
      destination.contains('\x00')) {
    throw FileSystemException('Junctions require local drive paths', source);
  }
  // REPARSE_DATA_BUFFER, MountPointReparseBuffer. The offsets and lengths
  // are bytes relative to PathBuffer. Lengths exclude each UTF-16 terminator.
  final substitute = r'\??\' + source;
  final substituteBytes = substitute.length * 2;
  final printBytes = source.length * 2;
  final size = 16 + substituteBytes + 2 + printBytes + 2;
  if (size > 16384) throw FileSystemException('Junction path too long', source);

  using((arena) {
    final path = destination.toNativeUtf16(allocator: arena);
    final data = arena<Uint16>(size ~/ 2);
    data.cast<Uint32>()[0] = 0xa0000003; // IO_REPARSE_TAG_MOUNT_POINT
    data[2] = size - 8;
    data[3] = 0;
    data[4] = 0;
    data[5] = substituteBytes;
    data[6] = substituteBytes + 2;
    data[7] = printBytes;
    data
        .asTypedList(size ~/ 2)
        .setAll(8, [...substitute.codeUnits, 0, ...source.codeUnits, 0]);
    final returned = arena<Uint32>();

    Never fail(String operation) => throw FileSystemException(
        operation, destination, OSError('', win.GetLastError()));
    // An existing directory, even an empty one, belongs to someone else.
    if (win.CreateDirectory(path, nullptr) == 0) fail('CreateDirectory');
    var installed = false;
    try {
      final handle = win.CreateFile(
          path,
          win.GENERIC_WRITE,
          0,
          nullptr,
          win.OPEN_EXISTING,
          win.FILE_FLAG_BACKUP_SEMANTICS | win.FILE_FLAG_OPEN_REPARSE_POINT,
          0);
      if (handle == win.INVALID_HANDLE_VALUE) fail('CreateFile');
      try {
        if (win.DeviceIoControl(handle, win.FSCTL_SET_REPARSE_POINT, data, size,
                nullptr, 0, returned, nullptr) ==
            0) {
          fail('FSCTL_SET_REPARSE_POINT');
        }
        installed = true;
      } finally {
        win.CloseHandle(handle);
      }
    } finally {
      if (!installed) win.RemoveDirectory(path);
    }
  });
}

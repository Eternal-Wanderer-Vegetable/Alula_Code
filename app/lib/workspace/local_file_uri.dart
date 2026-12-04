import 'dart:io';

import 'package:path/path.dart' as p;

final _fileUri = RegExp(
  r'^file:(?://([^/?#]*)(/[^?#]*)|(/(?!/)[^?#]*))$',
  caseSensitive: false,
);
final _invalidUriText = RegExp(r'%(?![0-9a-fA-F]{2})|[\x00-\x20\x7f\\]');
final _invalidUncHost = RegExp(r'[\x00-\x20\x7f\\/:@?#%\[\]<>"|*]');
final _invalidWindowsSegment = RegExp(r'[\x00-\x1f\\/:*?"<>|]');
final _driveUri = RegExp(r'^file:///([A-Za-z]):');
final _driveSegment = RegExp(r'^[A-Za-z]:$');

/// Encodes an absolute filesystem path for transport.
String localFileUri(String absolutePath, {bool? windows}) {
  if (windows ?? Platform.isWindows) {
    final uri = Uri.file(p.windows.normalize(absolutePath), windows: true);
    if (!uri.isScheme('file')) {
      throw ArgumentError.value(
          absolutePath, 'absolutePath', 'Expected an absolute path');
    }
    return uri.toString().replaceFirstMapped(
          _driveUri,
          (match) => 'file:///${match[1]!.toLowerCase()}:',
        );
  }

  if (!absolutePath.startsWith('/')) {
    throw ArgumentError.value(
        absolutePath, 'absolutePath', 'Expected an absolute path');
  }
  // Uri.file removes dot segments, which can change what a path through a
  // POSIX symlink addresses. Leave their interpretation to the filesystem.
  return 'file://${absolutePath.split('/').map(Uri.encodeComponent).join('/')}';
}

/// Converts a bare file URI. Callers that accept a location fragment handle
/// it separately. Invalid input raises a [FormatException].
String localPathFromFileUri(String value, {bool? windows}) {
  final match = _fileUri.firstMatch(value);
  if (match == null || _invalidUriText.hasMatch(value)) {
    throw FormatException('Invalid local file URI', value);
  }
  var host = Uri.decodeComponent(match[1] ?? '');
  final rawPath = (match[2] ?? match[3])!;
  var segments =
      rawPath.substring(1).split('/').map(Uri.decodeComponent).toList();
  if (segments
      .any((segment) => segment.contains('/') || segment.contains('\u0000'))) {
    throw FormatException('Invalid segment in local file URI', value);
  }

  if (!(windows ?? Platform.isWindows)) {
    if (host.isNotEmpty && host.toLowerCase() != 'localhost') {
      throw FormatException('Non-local file URI authority', value);
    }
    return '/${segments.join('/')}';
  }

  // Older callers can supply Windows UNC paths as file:////server/share.
  if (host.isEmpty && rawPath.startsWith('//')) {
    host = segments[1];
    segments = segments.sublist(2);
    if (host.isEmpty) throw FormatException('Missing UNC server', value);
  }
  final hasDrive =
      segments.isNotEmpty && _driveSegment.hasMatch(segments.first);
  final isLocal =
      host.isEmpty || (host.toLowerCase() == 'localhost' && hasDrive);
  if (!isLocal &&
      (_invalidUncHost.hasMatch(host) ||
          host == '.' ||
          host == '..' ||
          hasDrive ||
          segments.isEmpty ||
          const {'', '.', '..'}.contains(segments.first))) {
    throw FormatException('Invalid UNC file URI authority or share', value);
  }
  if (segments.skip(hasDrive ? 1 : 0).any(_invalidWindowsSegment.hasMatch)) {
    throw FormatException('Invalid Windows file URI path', value);
  }

  final path = segments.join('\\');
  if (!isLocal) return '\\\\$host\\$path';
  if (!hasDrive) return '\\$path';
  return segments.length == 1 ? '$path\\' : path;
}

/// Comparison key for an absolute path. I/O retains the caller's spelling.
String localFilePathKey(String absolutePath, {bool? windows}) {
  if (!(windows ?? Platform.isWindows)) return absolutePath;

  var path = absolutePath.replaceAll('\\', '/').toLowerCase();
  if (path.startsWith('//?/unc/')) {
    path = '//${path.substring(8)}';
  } else if (path.startsWith('//?/') &&
      path.length >= 7 &&
      _driveSegment.hasMatch(path.substring(4, 6)) &&
      path[6] == '/') {
    path = path.substring(4);
  }
  return p.windows.normalize(path).replaceAll('\\', '/');
}

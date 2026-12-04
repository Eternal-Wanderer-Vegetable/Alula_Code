import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'recent_history_store.dart';

enum WindowOpenDisposition { configured, reuse, newWindow }

enum WindowOpenSource { dialog, recent }

typedef WorkbenchWindowLauncher = Future<void> Function(RecentHistoryEntry);

bool opensInNewWorkbenchWindow({
  required Object? setting,
  required RecentHistoryKind kind,
  required WindowOpenSource source,
  required TargetPlatform platform,
  required WindowOpenDisposition disposition,
}) {
  return switch (disposition) {
    WindowOpenDisposition.reuse => false,
    WindowOpenDisposition.newWindow => true,
    WindowOpenDisposition.configured => switch (setting) {
        'on' => true,
        'default' => kind == RecentHistoryKind.file &&
            source == WindowOpenSource.recent &&
            (platform == TargetPlatform.windows ||
                platform == TargetPlatform.linux),
        _ => false,
      },
  };
}

Object? readWindowOpenSetting(String settingsPath, RecentHistoryKind kind) {
  final key = switch (kind) {
    RecentHistoryKind.file => 'window.openFilesInNewWindow',
    RecentHistoryKind.workspace => 'window.openFoldersInNewWindow',
  };
  try {
    final file = File(settingsPath);
    if (file.lengthSync() > 1024 * 1024) return null;
    // Preserve strings while removing JSONC comments and trailing commas.
    final text = file
        .readAsStringSync()
        .replaceAllMapped(
          RegExp(r'"(?:[^"\\]|\\.)*"|//[^\r\n]*|/\*[\s\S]*?\*/'),
          (match) => match[0]!.startsWith('"') ? match[0]! : ' ',
        )
        .replaceAllMapped(
          RegExp(r'"(?:[^"\\]|\\.)*"|,(?=\s*[}\]])'),
          (match) => match[0] == ',' ? '' : match[0]!,
        );
    final settings = jsonDecode(text);
    return settings is Map<String, dynamic> ? settings[key] : null;
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

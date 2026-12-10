import 'dart:io';

import 'package:flutter/foundation.dart';

import 'jsonc.dart';
import 'recent_history_store.dart';

enum WindowOpenDisposition { configured, reuse, newWindow }

enum WindowOpenSource { dialog, recent }

typedef WorkbenchWindowLauncher = Future<void> Function(
  RecentHistoryEntry entry, {
  List<String>? additionalFiles,
});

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

String windowOpenSettingKey(RecentHistoryKind kind) => switch (kind) {
      RecentHistoryKind.file => 'window.openFilesInNewWindow',
      RecentHistoryKind.workspace => 'window.openFoldersInNewWindow',
    };

Object? readWindowOpenSetting(String settingsPath, RecentHistoryKind kind) {
  final key = windowOpenSettingKey(kind);
  try {
    final file = File(settingsPath);
    if (file.lengthSync() > 1024 * 1024) return null;
    final settings = decodeJsonc(file.readAsStringSync());
    return settings is Map<String, dynamic> ? settings[key] : null;
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

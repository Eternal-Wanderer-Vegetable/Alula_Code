import 'dart:async';

import 'package:super_drag_and_drop/super_drag_and_drop.dart';

Future<Uri?> readNativeResourceUri(DropItem item) async {
  final reader = item.dataReader;
  if (reader == null || !reader.canProvide(Formats.fileUri)) return null;
  final result = Completer<Uri?>();
  final progress = reader.getValue<Uri>(
    Formats.fileUri,
    (uri) {
      if (!result.isCompleted) result.complete(uri);
    },
    onError: (_) {
      if (!result.isCompleted) result.complete(null);
    },
  );
  if (progress == null) return null;
  return result.future.timeout(const Duration(seconds: 10), onTimeout: () {
    progress.cancel();
    return null;
  });
}

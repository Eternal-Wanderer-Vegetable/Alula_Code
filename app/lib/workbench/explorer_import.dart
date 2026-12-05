import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';
import 'explorer_copy.dart';

Future<(Directory, String)> stageExplorerImport(ExplorerCopyPlan plan) async {
  await validateExplorerCopies([plan]);
  return Isolate.run(() {
    final stage = Directory(plan.parent).createTempSync('.alula-import-');
    try {
      final copied =
          AlulaCore.load().workspace.copyEntry(plan.source, stage.path);
      return (stage, p.join(stage.path, copied.name));
    } catch (_) {
      stage.deleteSync(recursive: true);
      rethrow;
    }
  });
}

bool isSameExplorerImportTarget(FileStat before, FileStat after) =>
    before.type == after.type &&
    before.modified == after.modified &&
    before.changed == after.changed &&
    before.size == after.size &&
    before.mode == after.mode;

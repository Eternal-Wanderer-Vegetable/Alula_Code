import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../bridge/alula_core.dart';
import 'explorer_import.dart';

typedef ExplorerDeleteTarget = ({String root, String path});
typedef ExplorerDeleteBackup = ({
  ExplorerDeleteTarget target,
  Uint8List contents
});
typedef ExplorerDeleteFailure = ({ExplorerDeleteTarget target, String message});

const explorerDeleteUndoLimit = 5000000;
const explorerDeleteUndoMaxFiles = 256;

Future<
        ({
          List<ExplorerDeleteTarget> removed,
          List<ExplorerDeleteBackup> backups,
          List<ExplorerDeleteFailure> failures,
        })>
    deleteExplorerEntries(List<ExplorerDeleteTarget> targets, bool trash,
        {Map<String, FileStat> confirmed = const {}}) {
  return Isolate.run(() {
    final workspace = AlulaCore.load().workspace;
    final removed = <ExplorerDeleteTarget>[];
    final backups = <ExplorerDeleteBackup>[];
    final failures = <ExplorerDeleteFailure>[];
    var remainingBytes = explorerDeleteUndoLimit;
    for (final target in targets) {
      try {
        final before = confirmed[target.path];
        if (before != null &&
            (FileSystemEntity.typeSync(target.path, followLinks: false) !=
                    before.type ||
                !isSameExplorerImportTarget(
                    before, FileStat.statSync(target.path)))) {
          failures.add((target: target, message: '确认期间磁盘资源发生变化，请重新选择。'));
          continue;
        }
        final contents = workspace.deleteEntry(
          target.root,
          target.path,
          trash: trash,
          undoBudget:
              backups.length < explorerDeleteUndoMaxFiles ? remainingBytes : 0,
        );
        removed.add(target);
        if (contents != null) {
          backups.add((target: target, contents: contents));
          remainingBytes -= contents.length;
        }
      } on AlulaException catch (error) {
        failures.add((target: target, message: error.toString()));
      }
    }
    return (removed: removed, backups: backups, failures: failures);
  });
}

Future<List<ExplorerDeleteFailure>> restoreExplorerEntries(
  List<ExplorerDeleteBackup> backups,
) {
  return Isolate.run(() {
    final workspace = AlulaCore.load().workspace;
    final failures = <ExplorerDeleteFailure>[];
    for (final backup in backups) {
      final target = backup.target;
      try {
        workspace.restoreDeletedEntry(
          target.root,
          target.path,
          backup.contents,
        );
      } on AlulaException catch (error) {
        failures.add((target: target, message: error.toString()));
      }
    }
    return failures;
  });
}

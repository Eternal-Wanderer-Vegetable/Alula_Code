import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../bridge/alula_core.dart';
import '../workspace/local_file_uri.dart';

typedef ExplorerCopyPlan = ({String source, String parent});

Future<void> validateExplorerCopies(List<ExplorerCopyPlan> plans) {
  return Isolate.run(() {
    for (final plan in plans) {
      final type = FileSystemEntity.typeSync(plan.source, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        throw FileSystemException('Source could not be read', plan.source);
      }
      final parent = Directory(plan.parent).resolveSymbolicLinksSync();
      if (type == FileSystemEntityType.directory) {
        final source = Directory(plan.source).resolveSymbolicLinksSync();
        final sourceKey = localFilePathKey(source);
        final parentKey = localFilePathKey(parent);
        final prefix = sourceKey.endsWith('/') ? sourceKey : '$sourceKey/';
        if (parentKey == sourceKey || parentKey.startsWith(prefix)) {
          throw FileSystemException(
            'Cannot copy a directory into itself or its descendants',
            plan.source,
          );
        }
      }
    }
  });
}

Future<({String path, bool directory})> copyExplorerEntry(
    ExplorerCopyPlan plan) {
  return Isolate.run(() {
    final result =
        AlulaCore.load().workspace.copyEntry(plan.source, plan.parent);
    return (
      path: p.join(plan.parent, result.name),
      directory: result.directory
    );
  });
}

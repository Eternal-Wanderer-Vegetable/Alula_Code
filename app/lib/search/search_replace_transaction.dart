import 'dart:io';
import 'dart:typed_data';

import '../bridge/alula_core.dart';
import '../editor/workspace_edit.dart';

/// A captured file identity and its exact bytes for a confirmed replacement.
class SearchReplaceDiskFile {
  const SearchReplaceDiskFile({
    required this.path,
    required this.resolvedPath,
    required this.originalBytes,
    required this.originalDocument,
  });

  final String path;
  final String resolvedPath;
  final Uint8List originalBytes;
  final DecodedTextFile originalDocument;

  void verifyPath() {
    if (File(path).resolveSymbolicLinksSync() != resolvedPath) {
      throw const WorkspaceEditException('文件路径在预览后已变化。');
    }
  }

  void publish(AlulaCore core, File staged, Uint8List expected) {
    verifyPath();
    core.workspace.restoreFileSnapshot(resolvedPath, staged.path, expected);
  }
}

/// Encode through the same versioned document transaction and save used by
/// editors. The staged file is published only after the actual target is checked.
Uint8List stageSearchReplacement({
  required AlulaCore core,
  required int scratchDocumentId,
  required PlannedWorkspaceDocumentEdit change,
  required TextFileOptions options,
  required File staged,
  required int maxBytes,
}) {
  final draft = core.openDoc(scratchDocumentId, change.before);
  try {
    draft.version = core.applyWorkspaceEdit([
      AlulaWorkspaceEditDocument(
        id: draft.id,
        baseVersion: draft.version,
        ops: change.ops,
      ),
    ]).versions[draft.id]!;
    draft.saveFile(staged.path, options: options);
    if (staged.lengthSync() > maxBytes) {
      throw const WorkspaceEditException('替换输出超过本次撤销记录的字节上限。');
    }
    return staged.readAsBytesSync();
  } finally {
    draft.close();
  }
}

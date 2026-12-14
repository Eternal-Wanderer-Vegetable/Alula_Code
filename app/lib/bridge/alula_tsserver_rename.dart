part of 'alula_core.dart';

typedef TypeScriptRenameLocation = ({
  String file,
  int line,
  int column,
  int endLine,
  int endColumn,
  String prefix,
  String suffix,
});

typedef TypeScriptRenameResult = ({
  String? refusal,
  ({int start, int end})? trigger,
  String? fileToRename,
  String? fullDisplayName,
  List<TypeScriptRenameLocation> locations,
});

TypeScriptRenameResult? typeScriptRenameResult(
  Object? body,
  AlulaDoc document,
  int version,
) {
  if (body is! Map || body['info'] is! Map) return null;
  final info = body['info'] as Map;
  if (info['canRename'] != true) {
    final message = info['localizedErrorMessage'];
    return (
      refusal: message is String ? message : '语言服务拒绝在当前位置改名',
      trigger: null,
      fileToRename: null,
      fullDisplayName: null,
      locations: const [],
    );
  }
  final trigger = _tsCompletionSpan(info['triggerSpan']);
  if (trigger == null) return null;
  final start = document.positionOffset(trigger.line, trigger.column);
  final end = document.positionOffset(trigger.endLine, trigger.endColumn);
  if (start.version != version ||
      end.version != version ||
      start.line != trigger.line ||
      start.character != trigger.column ||
      end.line != trigger.endLine ||
      end.character != trigger.endColumn ||
      end.offsetUtf16 <= start.offsetUtf16) {
    return null;
  }
  final groups = body['locs'];
  if (groups is! List || groups.length > 128) return null;
  final locations = <TypeScriptRenameLocation>[];
  for (final group in groups) {
    if (group is! Map || group['file'] is! String || group['locs'] is! List) {
      return null;
    }
    final file = group['file'] as String;
    for (final entry in group['locs'] as List) {
      final span = _tsCompletionSpan(entry);
      if (span == null || entry is! Map || locations.length == 10000) {
        return null;
      }
      locations.add((
        file: file,
        line: span.line,
        column: span.column,
        endLine: span.endLine,
        endColumn: span.endColumn,
        prefix: entry['prefixText'] as String? ?? '',
        suffix: entry['suffixText'] as String? ?? '',
      ));
    }
  }
  return (
    refusal: null,
    trigger: (start: start.offsetUtf16, end: end.offsetUtf16),
    fileToRename: info['fileToRename'] as String?,
    fullDisplayName: info['fullDisplayName'] as String?,
    locations: locations,
  );
}

Map<String, List<TypeScriptDocumentEdit>>? typeScriptFileRenameEdits(
    Object? body) {
  if (body is! List || body.length > 128) return null;
  final files = <String, List<TypeScriptDocumentEdit>>{};
  var count = 0;
  for (final group in body) {
    if (group is! Map ||
        group['fileName'] is! String ||
        group['textChanges'] is! List ||
        group['isNewFile'] == true) {
      return null;
    }
    final file = group['fileName'] as String;
    final edits = files.putIfAbsent(file, () => []);
    for (final entry in group['textChanges'] as List) {
      final span = _tsCompletionSpan(entry);
      if (span == null ||
          entry is! Map ||
          entry['newText'] is! String ||
          ++count > 10000) {
        return null;
      }
      edits.add((
        line: span.line,
        column: span.column,
        endLine: span.endLine,
        endColumn: span.endColumn,
        text: (entry['newText'] as String).replaceAll('\r\n', '\n'),
      ));
    }
  }
  return files;
}

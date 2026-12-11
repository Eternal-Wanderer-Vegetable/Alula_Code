import 'package:flutter/foundation.dart' show TargetPlatform;

/// Composes the workbench and operating-system caption from window settings.
class WorkbenchWindowTitle {
  const WorkbenchWindowTitle._();

  static const _desktopTemplate =
      r'${dirty}${activeEditorShort}${separator}${rootName}${separator}${profileName}${separator}${appName}';
  static const _macTemplate =
      r'${activeEditorShort}${separator}${rootName}${separator}${profileName}';
  static final _nonSpaceWhitespace = RegExp(r'[^\S ]');

  static String compose({
    required TargetPlatform platform,
    required String? activeEditorName,
    required bool dirty,
    required String? workspaceName,
    String profileName = '',
    String appName = 'Alula Code',
    String? template,
    String? separator,
    Map<String, String?> variables = const {},
    bool appendEditorState = false,
  }) {
    final mac = platform == TargetPlatform.macOS;
    var format = template ?? (mac ? _macTemplate : _desktopTemplate);
    if (appendEditorState && !format.contains(r'${activeEditorState}')) {
      format += r'${separator}${activeEditorState}';
    }
    final editor = activeEditorName?.trim() ?? '';
    final result = _expand(format, separator ?? (mac ? ' — ' : ' - '), {
      ...variables,
      'activeEditorShort': editor,
      'rootName': workspaceName?.trim(),
      'profileName': profileName.trim(),
      'dirty': dirty && editor.isNotEmpty ? '● ' : '',
      'appName': appName.trim(),
    }).replaceAll(_nonSpaceWhitespace, ' ');
    return result.trim().isEmpty ? appName.trim() : result;
  }

  static String _expand(
    String format,
    String separator,
    Map<String, String?> variables,
  ) {
    final output = StringBuffer();
    var separatorPending = false;
    void write(String? value) {
      if (value == null || value.isEmpty) return;
      if (separatorPending && output.isNotEmpty) output.write(separator);
      separatorPending = false;
      output.write(value);
    }

    var readingVariable = false;
    var start = 0;
    for (var i = 0; i < format.length; i++) {
      final character = format.codeUnitAt(i);
      if (character == 0x24 || (readingVariable && character == 0x7b)) {
        write(format.substring(start, i));
        readingVariable = true;
        start = i + 1;
      } else if (readingVariable && character == 0x7d) {
        final name = format.substring(start, i);
        if (name == 'separator') {
          separatorPending = true;
        } else {
          write(variables[name]);
        }
        readingVariable = false;
        start = i + 1;
      }
    }
    if (!readingVariable) write(format.substring(start));
    return output.toString();
  }
}

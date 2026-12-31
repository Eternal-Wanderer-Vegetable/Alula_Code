import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../workbench/product_icons.dart';

const renameTerminalCommand = 'workbench.action.terminal.rename';
const renameTerminalWithArg = 'workbench.action.terminal.renameWithArg';
const changeTerminalIcon = 'workbench.action.terminal.changeIcon';
const changeTerminalColor = 'workbench.action.terminal.changeColor';
const resetTerminalIdentity = 'alula.terminal.resetAppearance';

const terminalColorChoices = {
  'terminal.ansiBlack': '黑色',
  'terminal.ansiRed': '红色',
  'terminal.ansiGreen': '绿色',
  'terminal.ansiYellow': '黄色',
  'terminal.ansiBlue': '蓝色',
  'terminal.ansiMagenta': '洋红色',
  'terminal.ansiCyan': '青色',
  'terminal.ansiWhite': '白色',
};

/// Never keep a launch plan, environment or command line for a tab label.
class TerminalIdentity {
  TerminalIdentity(
      {required String profile,
      required String executable,
      required String cwd,
      required String home,
      required String? root,
      required bool windows,
      required this.overrideName,
      required String? icon,
      required String? color,
      required Object? Function(String) setting})
      : profile = clean(profile),
        process = clean(windows
            ? p.windows.basenameWithoutExtension(executable)
            : p.posix.basename(executable)),
        _windows = windows,
        _title = template(setting('title'), r'${process}'),
        _description = template(setting('description'), ''),
        _separator = template(setting('separator'), ' - ')
            .characters
            .take(32)
            .toString() {
    final paths = windows ? p.windows : p.posix;
    final folder = root == null ? '' : paths.basename(root);
    final atHome = paths.equals(cwd, home);
    final display = atHome
        ? '~'
        : paths.isWithin(home, cwd)
            ? paths.join('~', paths.relative(cwd, from: home))
            : cwd;
    _values = {
      'process': process,
      'cwd': clean(display),
      'cwdFolder': root != null && !paths.equals(root, cwd)
          ? clean(paths.basename(cwd))
          : '',
      'workspaceFolder': clean(folder),
      'workspaceFolderName': clean(folder),
      'sequence': '',
      'shellType': process,
    };
    final fallback = setting('defaultIcon');
    final choice = icon ?? fallback;
    _baseIcon = choice is String && ProductIcons.registeredIds.contains(choice)
        ? choice
        : 'terminal';
    final tint = color ?? setting('defaultColor');
    _baseColor =
        tint is String && terminalColorChoices.containsKey(tint) ? tint : null;
  }

  final String profile, process;
  final bool overrideName, _windows;
  final String _title, _description, _separator;
  late final Map<String, String> _values;
  late final String _baseIcon;
  late final String? _baseColor;
  String? _manual, _icon, _color;
  String get icon => _icon ?? _baseIcon;
  String? get color => _color ?? _baseColor;
  String get sequence => _values['sequence']!;
  String get title {
    if (_manual != null) return _manual!;
    if (overrideName && profile.isNotEmpty) return profile;
    final label = _format(_title);
    return label.isNotEmpty
        ? label
        : process.isNotEmpty
            ? process
            : profile.isEmpty
                ? '终端'
                : profile;
  }

  String get description => _format(_description);

  void setDimensions(int? cols, int? rows) {
    _values['fixedDimensions'] = [
      if (cols != null) '↔$cols',
      if (rows != null) '↕$rows',
    ].join(' ');
  }

  static final _controls =
      RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]');
  static String clean(String text) {
    final safe = text.replaceAll(_controls, '').trim();
    if (safe.length <= 256) return safe;
    final out = StringBuffer();
    for (final cluster in safe.characters) {
      if (out.length + cluster.length > 255) return '$out…';
      out.write(cluster);
    }
    return out.toString();
  }

  static String template(Object? value, String fallback) =>
      value is String && value.length <= 1024 ? value : fallback;

  String _format(String pattern) {
    final parts = <String>[];
    for (final token in pattern.split(r'${separator}')) {
      final part = token.replaceAllMapped(
          RegExp(r'\$\{(\w+)\}'), (m) => _values[m[1]] ?? '');
      if (part.trim().isNotEmpty) parts.add(part);
    }
    return clean(parts.join(_separator));
  }

  bool updateSequence(String value) {
    var next = clean(value);
    if (_windows && RegExp(r'^[a-zA-Z]:\\.+\.[a-zA-Z]{1,3}$').hasMatch(next)) {
      next = p.windows.basenameWithoutExtension(next);
    }
    if (sequence == next) return false;
    _values['sequence'] = next;
    return true;
  }

  void rename(String value) {
    final next = clean(value);
    _manual = next.isEmpty ? null : next;
  }

  void setIcon(String? value) {
    if (value == null || ProductIcons.registeredIds.contains(value)) {
      _icon = value;
    }
  }

  void setColor(String? value) {
    if (value == null || terminalColorChoices.containsKey(value)) {
      _color = value;
    }
  }

  void restore() {
    _manual = null;
    _icon = null;
    _color = null;
  }

  void copyOverrides(TerminalIdentity source) {
    _manual = source._manual;
    _icon = source._icon;
    _color = source._color;
  }
}

import 'dart:convert';

import 'package:path/path.dart' as p;

import '../configuration/configuration_defaults.dart';
import '../configuration/configuration_layers.dart';
import '../workbench/jsonc_edit.dart';
import '../workbench/product_icons.dart';
import 'terminal_profile_detector.dart';

const selectDefaultTerminalProfile =
    'workbench.action.terminal.selectDefaultShell';
const newTerminalWithProfile = 'workbench.action.terminal.newWithProfile';

/// Preserve the distinction between a raw Windows command line and argv.
/// Expansion of workspace variables belongs to the launch environment.
class TerminalProfileLaunch {
  const TerminalProfileLaunch._(
      this.shell,
      this.args,
      this.rawArguments,
      this.env,
      this.cwd,
      this.icon,
      this.color,
      this.location,
      this.description);
  final DetectedShell shell;
  final List<String> args;
  final String? rawArguments;
  final Map<String, String?> env;
  final String? cwd;
  final String icon;
  final String? color;
  final String? location;
  final String description;
  String get name => shell.name;
  String get path => shell.path;
  String? get source => shell.settings['source'] as String?;
  String get windowsArguments => rawArguments ?? quoteWindowsArguments(args);

  static String quoteWindowsArguments(Iterable<String> arguments) =>
      arguments.map(_quote).join(' ');

  static String _quote(String arg) {
    if (arg.isNotEmpty && !arg.contains(RegExp(r'[\s"]'))) return arg;
    final out = StringBuffer('"');
    var slashes = 0;
    for (final unit in arg.codeUnits) {
      if (unit == 92) {
        slashes++;
      } else {
        out.write('\\' * (unit == 34 ? slashes * 2 + 1 : slashes));
        out.writeCharCode(unit);
        slashes = 0;
      }
    }
    return (out
          ..write('\\' * (slashes * 2))
          ..write('"'))
        .toString();
  }
}

const _ansi = {
  'terminal.ansiBlack',
  'terminal.ansiRed',
  'terminal.ansiGreen',
  'terminal.ansiYellow',
  'terminal.ansiBlue',
  'terminal.ansiMagenta',
  'terminal.ansiCyan',
  'terminal.ansiWhite',
};

/// One immutable list drives both the quick pick and new terminal dropdown.
class TerminalProfileMenu {
  TerminalProfileMenu._(
      this.entries, this.problems, this.defaultName, this.platformKey);
  final List<TerminalProfileLaunch> entries;
  final List<String> problems;
  final String? defaultName;
  final String platformKey;
  String get defaultKey => 'terminal.integrated.defaultProfile.$platformKey';
  String get profilesKey => 'terminal.integrated.profiles.$platformKey';

  Iterable<
      ({
        String label,
        String icon,
        String? color,
        String command,
        Map<String, String> arguments
      })> get dropdown sync* {
    for (final item in entries) {
      yield (
        label: item.name,
        icon: item.icon,
        color: item.color,
        command: newTerminalWithProfile,
        arguments: Map<String, String>.unmodifiable({'profileName': item.name})
      );
    }
  }

  static String keyFor(ConfigurationLayers layers) {
    final platform =
        (layers.defaults ?? ConfigurationDefaults.current).platform;
    return platform == ConfigurationPlatform.macOS ? 'osx' : platform.name;
  }

  factory TerminalProfileMenu.from(
      ConfigurationLayers layers, ShellDiscovery result,
      {String? location}) {
    final key = keyFor(layers);
    final windows = key == 'windows';
    final paths = p.Context(style: windows ? p.Style.windows : p.Style.posix);
    final entries = <TerminalProfileLaunch>[];
    final problems = <String>[];
    final id = 'terminal.integrated.profiles.$key';
    final explicit = layers
        .inspect(id)
        .layerValues
        .entries
        .where((e) => e.key != ConfigurationLayer.defaults)
        .map((e) => e.value)
        .whereType<Map>();
    for (final name in result.unavailable) {
      if (explicit.any((layer) => layer.containsKey(name))) {
        problems.add('$name 的 path 或 source 不可用');
      }
    }
    if (result.fellBack) problems.add('默认配置“${result.requested}”不可用');
    if (result.limited) problems.add('已达到终端配置探测上限');
    final all = [...result.profiles];
    final selected = result.selected;
    if (selected != null && !all.contains(selected)) all.add(selected);
    for (final shell in all) {
      final fields = shell.settings;
      void invalid(String field) => problems.add('${shell.name} 的 $field 无效');
      final args = fields['args'];
      final argv = <String>[];
      String? raw;
      bool string(Object? value) => value is String && !value.contains('\x00');
      if (args is List && args.every(string)) {
        argv.addAll(args.cast<String>());
      } else if (args is String && windows && string(args)) {
        raw = args;
      } else if (args != null) {
        invalid('args');
        continue;
      }
      final cwd = fields['cwd'];
      if (cwd != null && (!string(cwd) || cwd == '')) {
        invalid('cwd');
        continue;
      }
      final env = fields['env'];
      if (env != null &&
          (env is! Map ||
              !env.entries.every((e) =>
                  string(e.key) &&
                  e.key != '' &&
                  !(e.key as String).contains('=') &&
                  (e.value == null || string(e.value))))) {
        invalid('env');
        continue;
      }
      final icon = fields['icon'];
      final color = fields['color'];
      final validIcon =
          icon is String && ProductIcons.registeredIds.contains(icon);
      if (icon != null && !validIcon) invalid('icon');
      if (color != null && !_ansi.contains(color)) invalid('color');
      final label = [
        shell.fromPath ? paths.basename(shell.path) : shell.path,
        if (raw != null) raw,
        for (final arg in argv)
          if (arg.isEmpty || arg.contains(RegExp(r'[\s"]')))
            jsonEncode(arg)
          else
            arg,
      ].join(' ');
      entries.add(TerminalProfileLaunch._(
          shell,
          List.unmodifiable(argv),
          raw,
          Map<String, String?>.unmodifiable(env is Map ? env : const {}),
          cwd as String?,
          validIcon ? icon : 'terminal',
          _ansi.contains(color) ? color as String : null,
          location,
          label));
    }
    int rank(TerminalProfileLaunch row) => switch (row.shell.origin) {
          ShellOrigin.configured || ShellOrigin.wsl => 0,
          _ => 1,
        };
    final name = selected?.name;
    entries.sort((a, b) {
      if (rank(a) != rank(b)) return rank(a).compareTo(rank(b));
      if (a.name != b.name) {
        if (a.name == name) return -1;
        if (b.name == name) return 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return TerminalProfileMenu._(
        List.unmodifiable(entries),
        List.unmodifiable(problems),
        entries.any((e) => e.name == name) ? name : null,
        key);
  }

  /// Persist only a detected profile and the selected name. Never promote
  /// workspace settings, other merged entries or disabled profiles to User.
  List<JsoncPropertyEdit> defaultEdits(TerminalProfileLaunch item) {
    if (!entries.contains(item)) {
      throw ArgumentError('Unknown terminal profile');
    }
    return [
      if (item.shell.origin != ShellOrigin.configured)
        JsoncPropertyEdit.set([
          profilesKey,
          item.name
        ], {
          'path': item.path,
          for (final field in ['args', 'env', 'icon', 'color'])
            if (item.shell.settings.containsKey(field))
              field: item.shell.settings[field],
        }),
      JsoncPropertyEdit.set([defaultKey], item.name),
    ];
  }
}

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../configuration/configuration_defaults.dart';
import '../configuration/configuration_layers.dart';
import 'terminal_profile_probe.dart';

part 'windows_shell_sources.dart';

enum ShellOrigin { configured, windows, unix, wsl, system }

class DetectedShell {
  const DetectedShell(this.name, this.path, this.origin, this.settings,
      {this.fromPath = false, this.unsafePath});
  final String name;
  final String path;
  final ShellOrigin origin;

  /// Immutable effective fields, including source defaults for the picker.
  final Map<String, Object?> settings;
  final bool fromPath;

  /// Executable or required startup script that needs explicit consent.
  final String? unsafePath;

  String? get warning => unsafePath == null
      ? null
      : 'This terminal profile uses a potentially unsafe path that can be modified by another user: "$unsafePath". Are you sure you want to use it?';
}

enum DetectionState { ready, cancelled, timedOut }

class ShellDiscovery {
  const ShellDiscovery(this.state,
      {this.profiles = const [],
      this.requested,
      this.selected,
      this.unavailable = const {},
      this.limited = false});
  final DetectionState state;
  final List<DetectedShell> profiles;
  final String? requested;
  final DetectedShell? selected;
  final Set<String> unavailable;
  final bool limited;
  bool get fellBack => requested != null && requested != selected?.name;
}

/// One instance per consumer. A refresh supersedes the previous snapshot.
/// No settings are written, even if the requested profile is unavailable.
class TerminalProfileDetector {
  TerminalProfileDetector({this.probe = const DesktopProfileProbe()});
  final TerminalProfileProbe probe;
  Completer<DetectionState>? _active;

  void cancel() {
    final run = _active;
    if (run != null && !run.isCompleted) run.complete(DetectionState.cancelled);
  }

  Future<ShellDiscovery> detect(ConfigurationLayers layers,
      {Duration timeout = const Duration(seconds: 4)}) async {
    cancel();
    final run = _active = Completer<DetectionState>();
    final timer = Timer(timeout, () {
      if (!run.isCompleted) run.complete(DetectionState.timedOut);
    });
    try {
      final scan = _Scan(layers, probe, run);
      return await Future.any([
        scan.resolve(),
        run.future.then((state) => ShellDiscovery(state)),
      ]);
    } finally {
      timer.cancel();
      if (identical(run, _active)) _active = null;
      if (!run.isCompleted) run.complete(DetectionState.ready);
    }
  }
}

typedef _Fields = Map<String, Object?>;
typedef _Candidate = ({ShellOrigin origin, _Fields fields, String? unsafe});

class _Scan {
  _Scan(this.layers, this.probe, this.run)
      : platform = (layers.defaults ?? ConfigurationDefaults.current).platform;
  final ConfigurationLayers layers;
  final TerminalProfileProbe probe;
  final Completer<DetectionState> run;
  final ConfigurationPlatform platform;
  bool get windows => platform == ConfigurationPlatform.windows;
  late final paths =
      p.Context(style: windows ? p.Style.windows : p.Style.posix);
  late final env = <String, String>{
    for (final e in probe.environment.entries)
      (windows ? e.key.toUpperCase() : e.key): e.value,
  };
  late final searchPath = (env['PATH'] ?? '')
      .split(windows ? ';' : ':')
      .where(paths.isAbsolute)
      .take(128)
      .toList();
  final candidates = <String, _Candidate>{};
  final sources = <String, List<String>>{};
  final unavailable = <String>{};
  final checked = <String, bool>{};
  bool limited = false;

  Future<T> read<T>(Future<T> Function() operation, T fallback) async {
    if (run.isCompleted) throw const _Stopped();
    try {
      final result = await operation();
      if (run.isCompleted) throw const _Stopped();
      return result;
    } on IOException {
      return fallback;
    } on ArgumentError {
      return fallback;
    } on TimeoutException {
      return fallback;
    }
  }

  Future<bool> exists(String path) async {
    if (path.isEmpty || path.contains('\x00') || !paths.isAbsolute(path)) {
      return false;
    }
    if (checked.containsKey(path)) return checked[path]!;
    if (checked.length >= 2048) {
      limited = true;
      return false;
    }
    return checked[path] = await read(() => probe.executable(path), false);
  }

  Future<String?> find(String name) async {
    for (final root in searchPath) {
      final path = paths.join(root, name);
      if (await exists(path)) return path;
      if (windows && paths.extension(name).isEmpty) {
        for (final ext in const ['.exe', '.com', '.cmd', '.bat']) {
          if (await exists('$path$ext')) return '$path$ext';
        }
      }
    }
    return null;
  }

  void add(String name, ShellOrigin origin, _Fields fields, {String? unsafe}) {
    if (candidates.length >= 256 && !candidates.containsKey(name)) {
      limited = true;
      return;
    }
    candidates[name] =
        (origin: origin, fields: Map.unmodifiable(fields), unsafe: unsafe);
  }

  Future<void> unixCandidates() async {
    final counts = <String, int>{};
    final shells = await read(probe.unixShells, const <String>[]);
    for (final line in shells) {
      final path = line.split('#').first.trim();
      if (!paths.isAbsolute(path)) continue;
      final base = paths.basename(path);
      final count = counts.update(base, (n) => n + 1, ifAbsent: () => 1);
      add(count == 1 ? base : '$base ($count)', ShellOrigin.unix,
          {'path': path});
      if (candidates.length >= 128) {
        limited = true;
        break;
      }
    }
  }

  String? expand(String input) {
    var missing = false;
    final value = input.replaceAllMapped(RegExp(r'\$\{env:([^}]+)\}'), (m) {
      final key = m[1]!;
      final replacement = env[windows ? key.toUpperCase() : key];
      if (replacement == null) missing = true;
      return replacement ?? '';
    });
    return missing ? null : value;
  }

  Future<DetectedShell?> validate(String name, _Candidate candidate) async {
    final fields = candidate.fields;
    final source = fields['source'];
    final path = fields['path'];
    final options = source != null
        ? sources[source]
        : path is List
            ? path
            : [path];
    if (options == null) return null;
    if (options.length > 64) limited = true;
    for (final option in options.take(64)) {
      if (option is! String || option.isEmpty || option.length > 32767) {
        continue;
      }
      final value = expand(option);
      if (value == null || value.isEmpty || value.contains('\x00')) continue;
      final bare =
          paths.basename(value) == value && value != '.' && value != '..';
      final match = bare
          ? await find(value)
          : await exists(value)
              ? value
              : null;
      if (match == null) continue;
      return DetectedShell(name, match, candidate.origin, fields,
          fromPath: bare,
          unsafePath: candidate.unsafe == null
              ? null
              : candidate.unsafe!.isEmpty
                  ? match
                  : candidate.unsafe);
    }
    return null;
  }

  Future<ShellDiscovery> resolve() async {
    try {
      final key =
          platform == ConfigurationPlatform.macOS ? 'osx' : platform.name;
      final raw = layers.getValue('terminal.integrated.profiles.$key');
      final configured = raw is _Fields ? raw : const <String, Object?>{};
      final requested =
          layers.getValue('terminal.integrated.defaultProfile.$key');
      if (windows) {
        await windowsCandidates(
            layers.getValue('terminal.integrated.useWslProfiles') != false);
      } else {
        await unixCandidates();
      }
      if (configured.length > 256) limited = true;
      // Apply exclusions to every discovered name, even beyond the input cap.
      candidates.removeWhere((name, item) =>
          configured.containsKey(name) && configured[name] is! _Fields);
      for (final entry in configured.entries.take(256)) {
        final fields = entry.value;
        if (fields == null) continue;
        if (fields is! _Fields || entry.key.trim().isEmpty) {
          unavailable.add(entry.key);
          continue;
        }
        final icon = candidates[entry.key]?.fields['icon'];
        add(entry.key, ShellOrigin.configured, {
          if (icon != null) 'icon': icon,
          if (fields['source'] == 'Git Bash') 'args': const ['--login', '-i'],
          ...fields,
        });
      }
      final profiles = <DetectedShell>[];
      for (final entry in candidates.entries) {
        final profile = await validate(entry.key, entry.value);
        if (profile != null) {
          profiles.add(profile);
        } else if (entry.value.origin == ShellOrigin.configured) {
          unavailable.add(entry.key);
        }
      }
      final safe = profiles.where((p) => p.unsafePath == null);
      final preferred = safe
          .where((p) =>
              p.name == requested &&
              (p.origin == ShellOrigin.configured ||
                  p.origin == ShellOrigin.wsl))
          .firstOrNull;
      final selected = preferred ?? await fallback(safe, configured);
      return ShellDiscovery(DetectionState.ready,
          profiles: List.unmodifiable(profiles),
          selected: selected,
          requested: requested is String ? requested : null,
          unavailable: Set.unmodifiable(unavailable),
          limited: limited);
    } on _Stopped {
      return ShellDiscovery(await run.future);
    }
  }

  Future<DetectedShell?> fallback(
      Iterable<DetectedShell> safe, _Fields configured) async {
    if (windows) {
      for (final name in const [
        'PowerShell',
        'Windows PowerShell',
        'Command Prompt'
      ]) {
        final match = safe.where((p) => p.name == name).firstOrNull;
        if (match != null) return match;
      }
    } else {
      final shell = env['SHELL'] == '/bin/false' ? '/bin/bash' : env['SHELL'];
      if (shell != null && await exists(shell)) {
        final name = paths.basename(shell);
        final existing =
            safe.where((p) => paths.basename(p.path) == name).firstOrNull;
        if (existing != null) return existing;
        if (!configured.containsKey(name)) {
          return DetectedShell(
              name,
              shell,
              ShellOrigin.system,
              Map.unmodifiable({
                'path': shell,
                if (platform == ConfigurationPlatform.macOS &&
                    const ['bash', 'zsh'].contains(name))
                  'args': const ['--login']
              }));
        }
      }
    }
    // An unrelated custom profile may have arguments that execute commands.
    // Do not silently promote it when the system candidates were disabled.
    if (windows) return safe.where((p) => p.name == 'Git Bash').firstOrNull;
    if (!configured.containsKey('sh')) {
      final sh = await find('sh');
      if (sh != null) {
        return DetectedShell('sh', sh, ShellOrigin.system, const {'path': 'sh'},
            fromPath: true);
      }
    }
    return safe
        .where((p) => const ['sh', 'bash', 'zsh', 'fish'].contains(p.name))
        .firstOrNull;
  }
}

class _Stopped implements Exception {
  const _Stopped();
}

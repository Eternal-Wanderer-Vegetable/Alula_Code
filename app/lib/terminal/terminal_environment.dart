import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../bridge/alula_terminal.dart';
import '../configuration/configuration_layers.dart';
import '../workbench/workspace_configuration.dart';
import '../workspace/local_file_uri.dart';
import 'terminal_profile_detector.dart';
import 'terminal_changes.dart';
import 'terminal_integration.dart';
import 'terminal_shell_scripts.dart';
import 'terminal_profile_menu.dart';
import 'terminal_profile_probe.dart';

/// Only field categories cross the diagnostic boundary. A variable name,
/// argument, path or value can itself contain confidential data.
enum TerminalLaunchIssue {
  missingVariable,
  unresolvedVariable,
  ambiguousRoot,
  invalidEnvironment,
  missingDirectory,
  directoryTimeout,
  unsafeProfile,
  missingProfile,
  staleContext,
  invalidArgument,
  tooLarge
}

class TerminalLaunchException implements Exception {
  const TerminalLaunchException(this.issue);
  final TerminalLaunchIssue issue;
  @override
  String toString() => 'TerminalLaunchException(${issue.name})';
}

class TerminalLaunchPlan {
  TerminalLaunchPlan._(
      this.window,
      this.profileId,
      this.workspace,
      this.executable,
      this.cwd,
      this.argv,
      this.arguments,
      this.environment,
      this.snapshot,
      this.integration,
      this.issues);
  final int window;
  final String profileId;
  final String workspace;
  final String executable;
  final String cwd;
  final List<String> argv;
  final String arguments;
  final Map<String, String> environment;
  final TerminalEnvironmentSnapshot? snapshot;
  final IntegrationLaunch integration;
  final Set<TerminalLaunchIssue> issues;

  /// Recheck the caller's window/workspace/profile generation on both sides
  /// of native startup. A late process belongs to the old context.
  Future<TerminalBridge> open(
      {required int terminal,
      required int generation,
      required bool Function() isCurrent,
      int cols = 80,
      int rows = 24,
      int scrollback = 1000}) async {
    if (!isCurrent()) {
      throw const TerminalLaunchException(TerminalLaunchIssue.staleContext);
    }
    final session = await TerminalBridge.open(
        window: window,
        terminal: terminal,
        generation: generation,
        workspace: workspace,
        executable: executable,
        cwd: cwd,
        arguments: integration.arguments == null
            ? arguments
            : TerminalProfileLaunch.quoteWindowsArguments(
                integration.arguments!),
        inject: integration.injected,
        environment: environment,
        cols: cols,
        rows: rows,
        scrollback: scrollback);
    if (isCurrent()) return session;
    await session.release();
    throw const TerminalLaunchException(TerminalLaunchIssue.staleContext);
  }

  @override
  String toString() =>
      'TerminalLaunchPlan(${environment.length} entries, $issues)';
}

/// Case-folded updates keep the first spelling of a Windows name. A deletion
/// drops the spelling too. An empty value is a real entry on both platforms.
Map<String, String> mergeTerminalEnvironment(
    Iterable<Map<String, String?>> layers,
    {required bool windows}) {
  final result = windows
      ? LinkedHashMap<String, String>(
          equals: (a, b) => a.toUpperCase() == b.toUpperCase(),
          hashCode: (s) => s.toUpperCase().hashCode)
      : <String, String>{};
  for (final layer in layers) {
    for (final MapEntry(:key, :value) in layer.entries) {
      if (key.isEmpty ||
          key.contains('=') ||
          key.contains('\x00') ||
          value?.contains('\x00') == true) {
        throw const TerminalLaunchException(
            TerminalLaunchIssue.invalidEnvironment);
      }
      if (value == null) {
        result.remove(key);
      } else {
        result[key] = value;
      }
    }
  }
  return result;
}

/// Fresh for each launch. Never retain a merged environment in the workspace
/// model or apply it to the process running the editor.
class TerminalLaunchContext {
  TerminalLaunchContext(
      {required this.window,
      required this.profileId,
      required this.workspace,
      required this.configuration,
      required this.userHome,
      this.resourceUri,
      this.shellEnvironment,
      this.probe = const DesktopProfileProbe(),
      this.locale,
      this.version});
  final int window;
  final String profileId;
  final String workspace;
  final WorkspaceConfiguration configuration;
  final String userHome;
  final String? resourceUri;
  final Map<String, String>? shellEnvironment;
  final TerminalProfileProbe probe;
  final String? locale;
  final String? version;

  Future<TerminalLaunchPlan> resolve(
      {String? profileName,
      String? cwd,
      String? literalDirectory,
      TerminalContributions? contributions,
      Map<String, String?> environment = const {},
      bool strictEnv = false,
      ShellBootstrap? bootstrap,
      TerminalShellScripts scripts = const TerminalShellScripts(),
      bool ignoreConfigurationCwd = false,
      String? confirmedUnsafePath,
      Duration directoryTimeout = const Duration(seconds: 3)}) async {
    final roots = configuration.roots;
    final root = configuration.rootForResource(resourceUri) ?? roots.primary;
    final settings =
        configuration.forResource(root == null ? null : localFileUri(root));
    // Resolve an effective profile again instead of reusing settings from a
    // previous trust state or user profile.
    final result = await TerminalProfileDetector(probe: probe).detect(settings);
    final menu = TerminalProfileMenu.from(settings, result);
    final item = menu.entries
        .where((e) => e.name == (profileName ?? menu.defaultName))
        .firstOrNull;
    if (item == null) {
      throw const TerminalLaunchException(TerminalLaunchIssue.missingProfile);
    }
    if (item.shell.unsafePath != null &&
        item.shell.unsafePath != confirmedUnsafePath) {
      throw const TerminalLaunchException(TerminalLaunchIssue.unsafeProfile);
    }

    final windows = Platform.isWindows;
    final base = mergeTerminalEnvironment([
      if (strictEnv)
        environment
      else if (settings.getValue('terminal.integrated.inheritEnv') == false)
        probe.environment
      else
        shellEnvironment ?? probe.environment
    ], windows: windows);
    final issues = <TerminalLaunchIssue>{};
    final variables = _Variables(this, settings, root, base, issues);
    final configured = settings.getValue('terminal.integrated.cwd');
    final explicit = cwd ?? item.cwd;
    final configuredCwd =
        !ignoreConfigurationCwd && configured is String ? configured : '';
    final candidate = explicit ?? configuredCwd;
    // Explorer provides a filesystem path, never a configuration template.
    if (literalDirectory != null && !p.isAbsolute(literalDirectory)) {
      throw const TerminalLaunchException(TerminalLaunchIssue.missingDirectory);
    }
    var directory = literalDirectory ?? variables.expand(candidate);
    if (literalDirectory == null &&
        directory.length >= 2 &&
        (directory.startsWith('"') && directory.endsWith('"') ||
            directory.startsWith("'") && directory.endsWith("'"))) {
      directory = directory.substring(1, directory.length - 1);
    }
    if (directory.contains('\x00') ||
        (literalDirectory == null && directory.contains(r'${'))) {
      throw const TerminalLaunchException(TerminalLaunchIssue.missingDirectory);
    }
    if (directory.isEmpty) {
      directory = root ?? userHome;
    } else if (!p.isAbsolute(directory)) {
      directory = root != null
          ? p.join(root, directory)
          : explicit == null
              ? userHome
              : p.join(userHome, directory);
    }
    if (!p.isAbsolute(directory)) {
      throw const TerminalLaunchException(TerminalLaunchIssue.missingDirectory);
    }
    if (windows) {
      directory = p.normalize(directory);
      if (directory.length > 1 && directory[1] == ':') {
        directory = directory[0].toUpperCase() + directory.substring(1);
      }
    }
    try {
      if (!await Directory(directory).exists().timeout(directoryTimeout)) {
        throw const TerminalLaunchException(
            TerminalLaunchIssue.missingDirectory);
      }
    } on TimeoutException {
      throw const TerminalLaunchException(TerminalLaunchIssue.directoryTimeout);
    } on FileSystemException {
      throw const TerminalLaunchException(TerminalLaunchIssue.missingDirectory);
    }
    final argv = item.args.map(variables.expand).toList(growable: false);
    final arguments = item.rawArguments == null
        ? TerminalProfileLaunch.quoteWindowsArguments(argv)
        : variables.expand(item.rawArguments!);
    if (arguments.contains('\x00') ||
        arguments.length + item.path.length + 4 > 32767) {
      throw const TerminalLaunchException(TerminalLaunchIssue.invalidArgument);
    }
    final env = strictEnv
        ? mergeTerminalEnvironment([environment], windows: windows)
        : _normalEnvironment(settings, base, item.env, environment, variables);
    final raw = settings.getValue(
        'terminal.integrated.env.${TerminalProfileMenu.keyFor(settings)}');
    final snapshot = strictEnv
        ? null
        : contributions?.apply(
            environment: env,
            configured: raw is Map ? raw.keys.cast<String>() : const <String>[],
            profile: item.env.keys,
            windows: windows,
            resourceUri: resourceUri,
            root: root,
            command: [profileId, item.path, directory, arguments]);
    // Reserve injection controls even if added by a profile or contribution.
    env.removeWhere((key, _) => const {'VSCODE_NONCE', 'VSCODE_INJECTION'}
        .contains(windows ? key.toUpperCase() : key));
    final policy = IntegrationLaunch.resolve(
        windows: windows,
        executable: item.path,
        argv: argv,
        raw: item.rawArguments == null ? null : arguments,
        enabled:
            settings.getValue('terminal.integrated.shellIntegration.enabled') ==
                true,
        strict: strictEnv,
        timeout: switch (
            settings.getValue('terminal.integrated.shellIntegration.timeout')) {
          final int value => value,
          _ => -1,
        },
        bootstrap: bootstrap);
    final integration = await scripts.prepare(policy, env);
    final length = env.entries
        .fold<int>(1, (n, e) => n + e.key.length + e.value.length + 2);
    if (length > 96 * 1024) {
      throw const TerminalLaunchException(TerminalLaunchIssue.tooLarge);
    }
    return TerminalLaunchPlan._(
        window,
        profileId,
        workspace,
        item.path,
        directory,
        List.unmodifiable(argv),
        arguments,
        Map.unmodifiable(env),
        snapshot,
        integration,
        Set.unmodifiable(issues));
  }

  Map<String, String> _normalEnvironment(
      ConfigurationLayers settings,
      Map<String, String> base,
      Map<String, String?> profile,
      Map<String, String?> explicit,
      _Variables variables) {
    final key = TerminalProfileMenu.keyFor(settings);
    final raw = settings.getValue('terminal.integrated.env.$key');
    final config = <String, String?>{};
    if (raw is Map) {
      for (final e in raw.entries) {
        if (e.key is! String || e.value != null && e.value is! String) {
          throw const TerminalLaunchException(
              TerminalLaunchIssue.invalidEnvironment);
        }
        config[e.key as String] = e.value as String?;
      }
    }
    final inherited = Map<String, String>.of(base);
    if (Platform.isMacOS) {
      for (final key in ['NODE_OPTIONS', 'NODE_REPL_EXTERNAL_MODULE']) {
        final value = inherited.remove('VSCODE_$key');
        if (value != null && value.isNotEmpty) inherited[key] = value;
      }
    }
    final excluded = RegExp(
        r'^(ELECTRON_.+|GDK_PIXBUF_.+|SNAP(_.*)?|VSCODE_(?!(PORTABLE|SHELL_LOGIN|ENV_REPLACE|ENV_APPEND|ENV_PREPEND)).+)$');
    inherited.removeWhere((k, v) {
      final name = Platform.isWindows ? k.toUpperCase() : k;
      return name != 'VSCODE_IPC_HOOK_CLI' && excluded.hasMatch(name);
    });
    final env = mergeTerminalEnvironment([
      inherited,
      for (final layer in [config, profile, explicit])
        layer.map((k, v) => MapEntry(k, v == null ? null : variables.expand(v)))
    ], windows: Platform.isWindows);
    env['TERM_PROGRAM'] = 'vscode';
    if (version != null) env['TERM_PROGRAM_VERSION'] = version!;
    env['COLORTERM'] = 'truecolor';
    final mode = settings.getValue('terminal.integrated.detectLocale');
    if (mode == 'on' ||
        mode == 'auto' &&
            !RegExp(r'\.(UTF-8$|utf8$|euc.+)').hasMatch(env['LANG'] ?? '')) {
      final parts = (locale ?? Platform.localeName)
          .split('.')
          .first
          .split(RegExp('[-_]'));
      final lang = parts.first.isEmpty ? 'en' : parts.first;
      final region = parts.length > 1
          ? parts[1].toUpperCase()
          : const {
              'en': 'US',
              'zh': 'CN',
              'ja': 'JP',
              'ko': 'KR',
              'de': 'DE',
              'fr': 'FR',
              'es': 'ES',
              'pt': 'BR'
            }[lang];
      env['LANG'] = '${[lang, if (region != null) region].join('_')}.UTF-8';
    }
    return env;
  }
}

class _Variables {
  _Variables(this.context, this.settings, this.root, this.base, this.issues);
  final TerminalLaunchContext context;
  final ConfigurationLayers settings;
  final String? root;
  final Map<String, String> base;
  final Set<TerminalLaunchIssue> issues;
  static final _variable = RegExp(r'\$\{([^}:]+)(?::([^}]*))?\}');

  // Limit expansion across the whole launch, including repeated variables.
  int _expanded = 0;
  int _references = 0;

  String expand(String input) {
    if (input.length > 96 * 1024) {
      throw const TerminalLaunchException(TerminalLaunchIssue.tooLarge);
    }
    return input.replaceAllMapped(_variable, (m) {
      if (++_references > 4096) {
        throw const TerminalLaunchException(TerminalLaunchIssue.tooLarge);
      }
      final name = m[1]!;
      final arg = m[2];
      String? value;
      switch (name) {
        case 'env' when arg != null && arg.isNotEmpty:
          value = base[arg];
          if (value == null) {
            issues.add(TerminalLaunchIssue.missingVariable);
            value = '';
          }
        case 'userHome':
          value = context.userHome;
        case 'workspaceFolder':
        case 'workspaceRoot':
        case 'workspaceFolderBasename':
          final roots = context.configuration.roots;
          var target = root;
          if (arg != null) {
            final matches = roots.paths
                .where((path) => roots.label(path) == arg)
                .take(2)
                .toList();
            if (matches.length > 1) {
              issues.add(TerminalLaunchIssue.ambiguousRoot);
            }
            target = matches.length == 1 ? matches.single : null;
          }
          if (target != null) {
            value =
                name == 'workspaceFolderBasename' ? p.basename(target) : target;
          }
        case 'pathSeparator':
        case '/':
          value = p.separator;
        case 'config' when arg != null:
          final setting = settings.getValue(arg);
          if (setting is String || setting is bool || setting is num) {
            value = setting.toString();
          }
        case 'file':
        case 'fileBasename':
        case 'fileDirname':
        case 'relativeFile':
          final uri = context.resourceUri;
          if (uri != null) {
            try {
              final file = localPathFromFileUri(uri);
              value = switch (name) {
                'fileBasename' => p.basename(file),
                'fileDirname' => p.dirname(file),
                'relativeFile' when root != null =>
                  p.relative(file, from: root),
                _ => file,
              };
            } on FormatException {
              value = null;
            }
          }
      }
      if (value == null) issues.add(TerminalLaunchIssue.unresolvedVariable);
      _expanded += value?.length ?? 0;
      if (_expanded > 96 * 1024) {
        throw const TerminalLaunchException(TerminalLaunchIssue.tooLarge);
      }
      return value ?? m[0]!;
    });
  }
}

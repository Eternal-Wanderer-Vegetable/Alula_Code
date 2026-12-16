import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'settings_jsonc_tree.dart';

const npmManifestLimit = 64 * 1024;
const npmDependencyGroups = {
  'dependencies',
  'devDependencies',
  'optionalDependencies',
  'peerDependencies',
  'catalog',
};

typedef NpmEntry = ({
  String group,
  String name,
  String value,
  int start,
  int nameEnd,
  int end
});

/// Locations always refer to the input snapshot, including quotes, BOM and CRLF.
class NpmManifest {
  NpmManifest._(this.entries, this.scriptsOffset);

  final List<NpmEntry> entries;
  final int? scriptsOffset;

  static NpmManifest? parse(String text) {
    if (text.length > npmManifestLimit) return null;
    try {
      if (jsonDecode(text.startsWith('\ufeff') ? text.substring(1) : text)
          is! Map) {
        return null;
      }
    } on FormatException {
      return null;
    }
    final entries = <NpmEntry>[];
    final seen = <String>{};
    int? scriptsOffset;
    for (final section in SettingsJsonTree(text).root!.properties) {
      final group = section.key.scalar;
      if (group is! String ||
          (group != 'scripts' && !npmDependencyGroups.contains(group))) {
        continue;
      }
      if (!seen.add(group) || section.value?.kind != '{') return null;
      if (group == 'scripts') scriptsOffset = section.key.start;
      final names = <String>{};
      for (final property in section.value!.properties) {
        final name = property.key.scalar;
        final value = property.value?.scalar;
        if (name is! String ||
            name.isEmpty ||
            value is! String ||
            !names.add(name)) {
          return null;
        }
        entries.add((
          group: group,
          name: name,
          value: value,
          start: property.key.start,
          nameEnd: property.key.end,
          end: property.value!.end
        ));
      }
    }
    return NpmManifest._(entries, scriptsOffset);
  }

  Iterable<NpmEntry> get scripts => entries.where((e) => e.group == 'scripts');
  NpmEntry? at(int caret) =>
      entries.where((e) => e.start <= caret && caret <= e.end).firstOrNull;
}

class NpmOptions {
  NpmOptions(Object? Function(String) read)
      : manager = read('npm.packageManager'),
        runner = read('npm.scriptRunner'),
        silent = read('npm.runSilent') == true,
        detect = read('npm.autoDetect') != 'off',
        fromFolder = read('npm.enableRunFromFolder') == true,
        runOnClick = read('npm.scriptExplorerAction') == 'run',
        exclude = _patterns(read('npm.exclude')),
        hidden = _patterns(read('npm.scriptExplorerExclude'));

  final Object? manager, runner;
  final bool silent, detect, fromFolder, runOnClick;
  final List<String> exclude, hidden;

  static List<String> _patterns(Object? raw) => (raw is List ? raw : [raw])
      .whereType<String>()
      .where((s) => s.isNotEmpty && s.length <= 256)
      .take(64)
      .toList();

  bool excludes(String folder, String root) {
    final relative = p.split(p.relative(folder, from: root)).join('/');
    for (final pattern in exclude) {
      try {
        final glob = Glob(pattern, context: p.posix);
        if (glob.matches(relative) ||
            glob.matches(folder.replaceAll('\\', '/'))) {
          return true;
        }
      } on FormatException {
        continue;
      }
    }
    return false;
  }

  bool hides(String name) {
    for (final pattern in hidden) {
      try {
        if (RegExp(pattern).hasMatch(name)) return true;
      } on FormatException {
        continue;
      }
    }
    return false;
  }
}

class NpmTools {
  NpmTools._(this.manager, this.runner, this.multipleLocks, this.silent);

  final String manager, runner;
  final bool multipleLocks, silent;

  static Future<NpmTools> detect(String folder, NpmOptions options) async {
    const managers = {'npm', 'pnpm', 'yarn', 'bun'};
    const runners = {...managers, 'node', 'vp'};
    Future<bool> has(String name) => File(p.join(folder, name)).exists();
    final locks = [
      if (await has('package-lock.json')) 'npm',
      if (await has('pnpm-lock.yaml') || await has('shrinkwrap.yaml')) 'pnpm',
      if (await has('yarn.lock')) 'yarn',
      if (await has('bun.lockb') || await has('bun.lock')) 'bun',
    ];
    final auto = locks.firstOrNull ?? 'npm';
    return NpmTools._(
        managers.contains(options.manager) ? options.manager as String : auto,
        runners.contains(options.runner) ? options.runner as String : auto,
        locks.length > 1,
        options.silent);
  }

  // P11 consumes a task definition and individual arguments, never shell text.
  NpmPlan plan(String root, String manifest,
      {String? script, bool debug = false}) {
    final cwd = p.dirname(manifest);
    final relative = p.split(p.relative(cwd, from: root)).join('/');
    return NpmPlan(
        root,
        cwd,
        debug,
        {
          'type': 'npm',
          'script': script ?? 'install',
          if (!p.equals(root, cwd)) 'path': relative,
        },
        script == null
            ? [manager, 'install', if (silent) '--silent']
            : runner == 'node'
                ? ['node', '--run', script]
                : [runner, 'run', if (silent) '--silent', script]);
  }
}

class NpmPlan {
  const NpmPlan(this.root, this.cwd, this.debug, this.definition, this.argv);
  final String root, cwd;
  final bool debug;
  final Map<String, String> definition;
  final List<String> argv;
}

/// A bounded, single-use scan. Links and dependency trees are never traversed.
Stream<String> npmManifests(
    String root, NpmOptions options, bool Function() current,
    {String? folder}) async* {
  if (folder == null && !options.detect) return;
  final pending = [folder ?? root];
  var left = 8192;
  var directories = 512;
  while (pending.isNotEmpty && current() && left > 0) {
    final folder = pending.removeLast();
    if (!p.equals(folder, root) && !p.isWithin(root, folder)) continue;
    if (const {'node_modules', '.git', '.vscode-test'}
        .contains(p.basename(folder).toLowerCase())) {
      continue;
    }
    if (options.excludes(folder, root)) continue;
    try {
      await for (final item in Directory(folder).list(followLinks: false)) {
        if (!current() || --left < 0) return;
        if (item is Directory && directories > 0) {
          pending.add(item.path);
          directories--;
        } else if (item is File && p.basename(item.path) == 'package.json') {
          yield item.path;
        }
      }
    } on FileSystemException {
      continue;
    }
  }
}

Future<String?> readNpmText(String path, String root) async {
  try {
    final file = File(path);
    if (!p.isWithin(root, path) ||
        !p.isWithin(await Directory(root).resolveSymbolicLinks(),
            await file.resolveSymbolicLinks())) {
      return null;
    }
    final stream = await file.open();
    try {
      final bytes = await stream.read(npmManifestLimit + 1);
      return bytes.length > npmManifestLimit ? null : utf8.decode(bytes);
    } finally {
      await stream.close();
    }
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

Future<Map<String, dynamic>?> npmLocalInfo(
    String root, String file, String name) async {
  if (!RegExp(r'^(?:@[\w-][\w.-]*/)?[\w-][\w.-]*$').hasMatch(name)) return null;
  final folder = p.dirname(file);
  for (final base in {folder, root}) {
    final text = await readNpmText(
        p.join(base, 'node_modules', name, 'package.json'), root);
    if (text == null) continue;
    try {
      final info = jsonDecode(text);
      if (info is Map<String, dynamic> &&
          info['name'] == name &&
          info['version'] is String) {
        return info;
      }
    } on FormatException {
      continue;
    }
  }
  return null;
}

Future<Set<String>> npmLocalNames(
    String root, String path, String prefix) async {
  final names = <String>{};
  final scope = prefix.startsWith('@') && prefix.contains('/')
      ? prefix.split('/').first
      : null;
  if (scope != null && !RegExp(r'^@[\w-][\w.-]*$').hasMatch(scope)) {
    return names;
  }
  for (final folder in {p.dirname(path), root}) {
    try {
      final modules = Directory(p.join(folder, 'node_modules', scope));
      if (!p.isWithin(await Directory(root).resolveSymbolicLinks(),
          await modules.resolveSymbolicLinks())) {
        continue;
      }
      await for (final entry in modules.list(followLinks: false).take(512)) {
        if (entry is! Directory) continue;
        final name = p.basename(entry.path);
        if (name.startsWith('.')) continue;
        final label = scope != null
            ? '$scope/$name'
            : name.startsWith('@')
                ? '$name/'
                : name;
        if (label.startsWith(prefix)) names.add(label);
        if (names.length >= 40) return names;
      }
    } on FileSystemException {
      continue;
    }
  }
  return names;
}

/// Only invoked by an explicit user action. No npm executable, auth or redirects.
Future<String?> npmRegistryVersion(String name) async {
  if (!RegExp(r'^(?:@[\w-][\w.-]*/)?[\w-][\w.-]*$').hasMatch(name)) return null;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  Future<String?> fetch() async {
    final uri = Uri(
        scheme: 'https',
        host: 'registry.npmjs.org',
        pathSegments: [name, 'latest']);
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != 200) return null;
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > npmManifestLimit) return null;
      bytes.addAll(chunk);
    }
    final info = jsonDecode(utf8.decode(bytes));
    return info is Map && info['name'] == name && info['version'] is String
        ? info['version'] as String
        : null;
  }

  try {
    return await fetch().timeout(const Duration(seconds: 5));
  } on IOException {
    return null;
  } on FormatException {
    return null;
  } on TimeoutException {
    return null;
  } finally {
    client.close(force: true);
  }
}

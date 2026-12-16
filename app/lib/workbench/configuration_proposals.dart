import 'dart:convert';

import 'document_symbols.dart';
import 'settings_jsonc_tree.dart';

part 'configuration_proposals.g.dart';

const configurationProposalLimit = 256 * 1024;
const _jsoncFiles = {
  'settings.json',
  'keybindings.json',
  'launch.json',
  'tasks.json'
};

bool hasConfigurationProvider(String name, String language) =>
    name == 'extensions.json' ||
    name.endsWith('.code-workspace') ||
    (name == 'package.json' && language == 'json') ||
    (_jsoncFiles.contains(name) && language == 'jsonc');

class ConfigurationProposal {
  const ConfigurationProposal(this.label, this.text, this.start, this.end,
      {this.snippet = false, this.insertEnd, this.detail});
  final String label, text;
  final int start, end;
  final int? insertEnd;
  final bool snippet;
  final String? detail;

  // JSON schema providers can display a quoted value for the same label.
  Iterable<String> get matchingLabels => [label, jsonEncode(label)];
}

/// The local tree keeps offsets in the editor's UTF-16 coordinate system.
class _Site {
  final path = <Object>[];
  SettingsJsonNode? token;
  SettingsJsonNode? container;
  bool property = false;

  _Site(SettingsJsonNode root, int caret) {
    void descend(SettingsJsonNode node) {
      if (node.kind != '{' && node.kind != '[') {
        token = node;
        return;
      }
      container = node;
      if (node.kind == '[') {
        for (final (index, item) in node.items.indexed) {
          if (item.start <= caret && caret <= item.end) {
            path.add(index);
            descend(item);
            return;
          }
        }
        path.add(node.items.length);
        return;
      }
      for (final pair in node.properties) {
        if (caret < pair.key.start) break;
        final name = pair.key.scalar ?? '';
        if (caret <= pair.key.end) {
          path.add(name);
          property = true;
          token = pair.key;
          return;
        }
        if (pair.colonEnd == null || caret < pair.colonEnd!) continue;
        if (pair.commaStart != null && caret > pair.commaStart!) continue;
        if (pair.value != null && caret > pair.value!.end) continue;
        path.add(name);
        if (pair.value != null && caret >= pair.value!.start) {
          descend(pair.value!);
        }
        return;
      }
      path.add('');
      property = true;
    }

    descend(root);
  }
}

Iterable<ConfigurationProposal> configurationProposals({
  required String name,
  required String language,
  required String text,
  required int caret,
  required Iterable<String> languages,
  required Map<String, String> keys,
  required Iterable<String> extensions,
}) sync* {
  if (!hasConfigurationProvider(name, language) ||
      text.length > configurationProposalLimit ||
      caret < 0 ||
      caret > text.length) {
    return;
  }
  final tree = SettingsJsonTree(text);
  final root = tree.root;
  if (root == null ||
      caret <= root.start ||
      caret >= root.end && root.closed ||
      tree.comments.any((c) => caret > c.start && caret < c.end)) {
    return;
  }
  final site = _Site(root, caret);
  final path = site.path;
  if (path.isEmpty) return;
  final node = site.token;
  final start = node?.start ?? caret;
  final end = node?.end ?? caret;
  final inside =
      node?.kind == 'string' && !site.property && start < caret && caret < end;
  final workspace = name.endsWith('.code-workspace');
  final settings = name == 'settings.json';
  final key = path.first;
  final when = name == 'keybindings.json'
      ? path.length == 2 && key is int && path.last == 'when'
      : name == 'package.json' &&
          switch (path) {
            ['contributes', 'menus' || 'views', String(), int(), 'when'] ||
            ['contributes', 'viewsWelcome' || 'keybindings', int(), 'when'] ||
            ['contributes', 'keybindings', 'when'] =>
              true,
            _ => false,
          };
  if (when && inside) {
    var a = caret, b = caret;
    final part = RegExp(r'[a-zA-Z.]');
    while (a > start + 1 && part.hasMatch(text[a - 1])) {
      a--;
    }
    while (b < end - 1 && part.hasMatch(text[b])) {
      b++;
    }
    for (final entry in keys.entries) {
      yield ConfigurationProposal(entry.key, entry.key, a, b,
          insertEnd: caret, detail: entry.value);
    }
    return;
  }
  final vars = name == 'launch.json' ||
      name == 'tasks.json' ||
      (workspace && language == 'jsonc' && (key == 'tasks' || key == 'launch'));
  final title = settings && key == 'window.title';
  final labels = settings && key == 'workbench.editor.label.patterns';
  if (vars || title || labels) {
    if (!inside && (vars || site.property || node != null)) return;
    var a = caret, b = caret;
    if (inside) {
      for (final match
          in RegExp(r'\$\{[^"}]*\}?').allMatches(text, start + 1)) {
        if (match.start >= caret) break;
        if (caret < match.end ||
            caret == match.end && !match[0]!.endsWith('}')) {
          a = match.start;
          b = match.end;
          break;
        }
      }
    }
    for (final (label, value, snippet) in _templates[vars
        ? 'variables'
        : title
            ? 'title'
            : 'labels']!) {
      final replacement = snippet ? '\\$value' : value;
      yield ConfigurationProposal(
          label, inside ? replacement : jsonEncode(replacement), a, b,
          snippet: snippet);
    }
    return;
  }
  final recommendations =
      (name == 'extensions.json' && key == 'recommendations') ||
          (workspace &&
              key == 'extensions' &&
              path.length > 1 &&
              path[1] == 'recommendations');
  final remote = settings &&
      key == 'remote.extensionKind' &&
      path.length == 2 &&
      site.property;
  if (recommendations ||
      remote ||
      settings && key == 'settingsSync.ignoredExtensions') {
    if (!remote && site.container?.kind != '[') return;
    final existing = remote
        ? site.container!.properties.map((pair) => pair.key.scalar).toSet()
        : site.container!.items.map((item) => item.scalar).toSet();
    var found = false;
    for (final id in extensions.toSet()) {
      if (existing.contains(id) ||
          recommendations &&
              (id.startsWith('vscode.') || id == 'Microsoft.vscode-markdown')) {
        continue;
      }
      found = true;
      final suffix = remote && node == null ? ': [\n\t"ui"\n]' : '';
      yield ConfigurationProposal(id, jsonEncode(id) + suffix, start, end);
    }
    if (!found) {
      yield ConfigurationProposal('Example', '"vscode.csharp"', start, end);
    }
    return;
  }
  if (!settings) return;
  if (site.property &&
      path.length == 1 &&
      node != null &&
      node.text!.startsWith('"[')) {
    final spans = RegExp(r'\[[^\[\]]*\]?').allMatches(node.text!).toList();
    final used = {
      for (final span in spans)
        if (caret < start + span.start || caret > start + span.end) span[0]
    };
    for (final span in spans.skip(1)) {
      if (caret < start + span.start || caret > start + span.end) continue;
      for (final id in languages) {
        final label = '[$id]';
        if (!used.contains(label)) {
          yield ConfigurationProposal(
              label, label, start + span.start, start + span.end);
        }
      }
      return;
    }
    return;
  }
  final defaultLanguage = key == 'files.defaultLanguage' && path.length == 1;
  if (!site.property &&
      (defaultLanguage || key == 'files.associations' && path.length == 2)) {
    for (final id in [
      if (defaultLanguage) r'${activeEditorLanguage}',
      ...languages
    ]) {
      yield ConfigurationProposal(id, jsonEncode(id), start, end);
    }
    return;
  }
  String? group;
  if (key == 'files.associations' && path.length == 2 && path.last == '') {
    group = 'associate';
  }
  if (key == 'remote.portsAttributes' && path.length == 2 && site.property) {
    group = 'ports';
  }
  if (const {'files.exclude', 'search.exclude', 'explorer.autoRevealExclude'}
      .contains(key)) {
    if (path.length == 1 || path.length == 2 && path.last == '') {
      group = 'exclude';
    } else if (path.length == 2 && !site.property) {
      group = 'excludeValue';
    }
  }
  if (group == null) return;
  for (final (label, body, snippet) in _templates[group]!) {
    final insert = group == 'exclude' && path.length == 1 ? '{ $body }' : body;
    yield ConfigurationProposal(label, insert, start, end, snippet: snippet);
  }
}

List<DocumentSymbolNode> launchTargets(String text) {
  if (text.length > configurationProposalLimit) return const [];
  final root = SettingsJsonTree(text).root;
  if (root == null) return const [];
  final symbols = <DocumentSymbolNode>[];
  var cursor = 0, line = 1;
  int lineAt(int offset) {
    while (cursor < offset) {
      if (text.codeUnitAt(cursor++) == 10) line++;
    }
    return line;
  }

  for (final pair in root.properties) {
    final value = pair.value;
    if (value == null) continue;
    for (final item in value.kind == '[' ? value.items : [value]) {
      final name = item.properties
          .where((p) => p.key.scalar == 'name')
          .firstOrNull
          ?.value
          ?.scalar;
      if (name is! String || name.isEmpty || !item.closed) continue;
      symbols.add(DocumentSymbolNode(
          kind: 'object',
          name: name,
          startUtf16: item.start,
          endUtf16: item.end - 1,
          line: lineAt(item.start),
          endLine: lineAt(item.end - 1)));
      if (symbols.length >= 512) return symbols;
    }
  }
  return symbols;
}

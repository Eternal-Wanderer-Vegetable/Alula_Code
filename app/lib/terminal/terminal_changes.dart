import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

const showTerminalEnvironment =
    'workbench.action.terminal.showEnvironmentContributions';

enum TerminalMutationKind { replace, prepend, append, remove }

typedef TerminalMutation = ({
  String variable,
  TerminalMutationKind kind,
  String value,
});

enum TerminalLayer { configuration, profile, contributor }

typedef _Entry = ({Digest key, TerminalLayer layer});
typedef _Source = ({String id, String? root});

class TerminalEnvironmentSnapshot {
  TerminalEnvironmentSnapshot._(
      this._entries, this._command, this.root, this.resourceUri);
  final Map<_Entry, Digest> _entries;
  final Digest _command;
  final String? root;
  final String? resourceUri;

  int get count => _entries.length;
  String get summary {
    int size(TerminalLayer layer) =>
        _entries.keys.where((e) => e.layer == layer).length;
    return '配置 ${size(TerminalLayer.configuration)} 项，启动配置 ${size(TerminalLayer.profile)} 项，环境贡献 ${size(TerminalLayer.contributor)} 项';
  }

  bool sameCommand(TerminalEnvironmentSnapshot next) =>
      _command == next._command;

  String? changes(TerminalEnvironmentSnapshot next) {
    var added = 0, changed = 0, removed = 0;
    for (final entry in next._entries.entries) {
      final previous = _entries[entry.key];
      if (previous == null) {
        added++;
      } else if (previous != entry.value) {
        changed++;
      }
    }
    for (final key in _entries.keys) {
      if (!next._entries.containsKey(key)) removed++;
    }
    if (added + changed + removed == 0) return null;
    return '新增 $added 项，修改 $changed 项，撤销 $removed 项';
  }
}

/// One owner per window/workspace lifetime. No process environment, arguments or
/// plaintext contributions are copied into the per-session comparison state.
class TerminalContributions {
  TerminalContributions(void Function() changed) : _changed = changed;
  void Function()? _changed;
  final _sources = <_Source, List<TerminalMutation>>{};
  final _random = Random.secure();
  Hmac? _sign;
  int get sourceCount => _sources.length;
  bool get closed => _changed == null;

  /// Replace a source's complete ordered collection, or revoke it with [].
  void replace(String source, List<TerminalMutation> changes, {String? root}) {
    if (closed) throw StateError('Terminal workspace closed');
    if (source.isEmpty ||
        source.length > 256 ||
        (root?.length ?? 0) > 32767 ||
        changes.length > 256) {
      throw ArgumentError('Invalid terminal contribution');
    }
    final owner = (id: source, root: root);
    final next = Map.of(_sources);
    if (changes.isEmpty) {
      if (next.remove(owner) == null) return;
    } else {
      next[owner] = List.unmodifiable(changes);
    }
    var bytes = 0, count = 0;
    for (final source in next.entries) {
      bytes += source.key.id.length + (source.key.root?.length ?? 0);
      for (final item in source.value) {
        bytes += item.variable.length + item.value.length;
        if (item.variable.isEmpty ||
            item.variable.contains('=') ||
            item.variable.contains('\x00') ||
            item.value.contains('\x00') ||
            ++count > 256 ||
            bytes > 96 * 1024) {
          throw ArgumentError('Invalid terminal contribution');
        }
      }
    }
    _sources
      ..clear()
      ..addAll(next);
    _changed!();
  }

  void retainRoots(List<String> roots) {
    _sources.removeWhere((s, _) => s.root != null && !roots.contains(s.root));
  }

  void close() {
    _sources.clear();
    _sign = null;
    _changed = null;
  }

  TerminalEnvironmentSnapshot apply({
    required Map<String, String> environment,
    required Iterable<String> configured,
    required Iterable<String> profile,
    required String? root,
    required String? resourceUri,
    required bool windows,
    required List<String> command,
  }) {
    if (closed) throw StateError('Terminal workspace closed');
    final signer =
        _sign ??= Hmac(sha256, List.generate(32, (_) => _random.nextInt(256)));
    Digest sign(Object? value) =>
        signer.convert(utf8.encode(jsonEncode(value)));
    final entries = <_Entry, Digest>{};
    void record(TerminalLayer layer, String key, String source, int position,
        String? operation) {
      if (entries.length >= 1024) {
        throw StateError('Too many environment changes');
      }
      final id = sign([source, position, windows ? key.toUpperCase() : key]);
      entries[(key: id, layer: layer)] = sign([operation, environment[key]]);
    }

    for (final key in configured) {
      record(TerminalLayer.configuration, key, '', 0, null);
    }
    for (final key in profile) {
      record(TerminalLayer.profile, key, '', 0, null);
    }
    var expanded = 0;
    for (final source in _sources.entries) {
      if (source.key.root != null && root != source.key.root) continue;
      final owner = jsonEncode([source.key.id, source.key.root != null]);
      final ordinals = <String, int>{};
      for (final item in source.value) {
        final key = item.variable;
        final old = environment[key] ?? '';
        final value = switch (item.kind) {
          TerminalMutationKind.replace => item.value,
          TerminalMutationKind.append => old + item.value,
          TerminalMutationKind.prepend => item.value + old,
          TerminalMutationKind.remove => null,
        };
        expanded += value?.length ?? 0;
        if (expanded > 1024 * 1024) {
          throw StateError('Terminal environment is too large');
        }
        if (value == null) {
          environment.remove(key);
        } else {
          environment[key] = value;
        }
        final ordinal = ordinals.update(
            windows ? key.toUpperCase() : key, (i) => i + 1,
            ifAbsent: () => 0);
        record(TerminalLayer.contributor, key, owner, ordinal, item.kind.name);
      }
    }
    return TerminalEnvironmentSnapshot._(
        entries, sign(command), root, resourceUri);
  }
}

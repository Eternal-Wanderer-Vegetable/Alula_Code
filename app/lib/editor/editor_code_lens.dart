import 'dart:async';

import 'package:flutter/foundation.dart';

typedef EditorCodeLensSource = ({
  int documentId,
  int version,
  int generation,
  int revision,
  bool resolve,
});

final class EditorCodeLens {
  EditorCodeLens(this.json);

  final Map<String, Object?> json;

  (int, int, int) get range {
    final range = json['range'] as Map<String, Object?>;
    final start = range['start'] as Map<String, Object?>;
    final end = range['end'] as Map<String, Object?>;
    return (
      start['line'] as int,
      start['character'] as int,
      end['character'] as int
    );
  }

  Map<String, Object?>? get command => json['command'] as Map<String, Object?>?;
  String? get title => command?['title'] as String?;
}

final class EditorCodeLensProvider {
  const EditorCodeLensProvider({
    required this.source,
    required this.read,
    required this.resolve,
    required this.execute,
    required this.isCurrent,
  });

  final EditorCodeLensSource source;
  final Future<List<EditorCodeLens>?> Function(Future<void>) read;
  final Future<EditorCodeLens?> Function(EditorCodeLens, Future<void>) resolve;
  final Future<void> Function(EditorCodeLens, Future<void>) execute;
  final bool Function() isCurrent;
}

final class _LensSlot {
  _LensSlot(this.item);

  EditorCodeLens item;
  bool tried = false;
}

/// Owned by a mounted editor. An editor replacement releases the list and
/// cancels all traffic belonging to the previous source.
final class EditorCodeLensController {
  EditorCodeLensController({required this.onChanged});

  static const _debounce = Duration(milliseconds: 150);
  static const _viewportDebounce = Duration(milliseconds: 75);

  final VoidCallback onChanged;
  EditorCodeLensProvider? _provider;
  final _byLine = <int, List<_LensSlot>>{};
  Set<int> _visible = const {};
  Completer<void> _lifetime = Completer<void>();
  Completer<void>? _resolution;
  Completer<void>? _execution;
  Timer? _readTimer;
  Timer? _resolveTimer;
  Future<void>? _reading;

  Iterable<int> get lines => _byLine.keys;

  List<EditorCodeLens> commandsOnLine(int line) => [
        for (final slot in _byLine[line] ?? const <_LensSlot>[])
          if (slot.item.command != null) slot.item,
      ];

  void configure(EditorCodeLensProvider? provider) {
    if (_provider?.source == provider?.source) {
      _provider = provider;
      return;
    }
    _release();
    _provider = provider;
    _lifetime = Completer<void>();
    if (provider != null) {
      _readTimer = Timer(_debounce, () => unawaited(_read()));
    }
  }

  void setViewport(Set<int> visible) {
    if (setEquals(_visible, visible)) return;
    _visible = visible;
    _scheduleResolution();
  }

  Future<List<EditorCodeLens>> prepareLine(int line) async {
    final lifetime = _lifetime;
    if (_provider == null || lifetime.isCompleted) return const [];
    await _read();
    if (lifetime.isCompleted) return const [];
    await _resolveLines([line]);
    if (lifetime.isCompleted) return const [];
    _scheduleResolution();
    return commandsOnLine(line);
  }

  Future<bool> execute(EditorCodeLens item) async {
    final provider = _provider;
    if (provider == null ||
        _lifetime.isCompleted ||
        _execution != null ||
        !provider.isCurrent() ||
        !commandsOnLine(item.range.$1).contains(item)) {
      return false;
    }
    final execution = Completer<void>();
    _execution = execution;
    try {
      await provider.execute(item, execution.future);
      return !execution.isCompleted && provider.isCurrent();
    } finally {
      if (identical(_execution, execution)) _execution = null;
      if (!execution.isCompleted) execution.complete();
    }
  }

  Future<void> _read() {
    _readTimer?.cancel();
    return _reading ??= _load(_provider!, _lifetime);
  }

  Future<void> _load(
      EditorCodeLensProvider provider, Completer<void> lifetime) async {
    List<EditorCodeLens>? result;
    try {
      result = await provider.read(lifetime.future);
    } on Exception {
      return;
    }
    if (lifetime.isCompleted || result == null || !provider.isCurrent()) return;
    final sorted = result.indexed.toList()
      ..sort((a, b) {
        final line = a.$2.range.$1.compareTo(b.$2.range.$1);
        if (line != 0) return line;
        final column = a.$2.range.$2.compareTo(b.$2.range.$2);
        return column == 0 ? a.$1.compareTo(b.$1) : column;
      });
    for (final (_, item) in sorted) {
      if (item.command == null && !provider.source.resolve) continue;
      final row = _byLine.putIfAbsent(item.range.$1, () => []);
      if (row.length < 24) row.add(_LensSlot(item));
    }
    onChanged();
    _scheduleResolution();
  }

  void _scheduleResolution() {
    _resolveTimer?.cancel();
    _cancelResolution();
    if (_byLine.isEmpty ||
        _visible.isEmpty ||
        _provider?.source.resolve != true) {
      return;
    }
    _resolveTimer =
        Timer(_viewportDebounce, () => unawaited(_resolveLines(_visible)));
  }

  Future<void> _resolveLines(Iterable<int> lines) async {
    _resolveTimer?.cancel();
    _cancelResolution();
    final provider = _provider;
    if (provider?.source.resolve != true) return;
    final resolution = Completer<void>();
    _resolution = resolution;
    final pending = [
      for (final line in lines)
        for (final slot in _byLine[line] ?? const <_LensSlot>[])
          if (slot.item.command == null && !slot.tried) slot,
    ];
    try {
      for (final slot in pending) {
        if (resolution.isCompleted || !provider!.isCurrent()) return;
        EditorCodeLens? item;
        try {
          item = await provider.resolve(slot.item, resolution.future);
        } on Exception {
          // A rejected lens remains inert for this version.
        }
        if (resolution.isCompleted || !provider.isCurrent()) return;
        slot.tried = true;
        if (item != null &&
            item.command != null &&
            item.range == slot.item.range) {
          slot.item = item;
          onChanged();
        }
      }
    } finally {
      if (identical(_resolution, resolution)) _resolution = null;
      if (!resolution.isCompleted) resolution.complete();
    }
  }

  void _cancelResolution() {
    final previous = _resolution;
    if (previous != null && !previous.isCompleted) previous.complete();
    _resolution = null;
  }

  void _release() {
    _readTimer?.cancel();
    _readTimer = null;
    _resolveTimer?.cancel();
    _resolveTimer = null;
    if (!_lifetime.isCompleted) _lifetime.complete();
    _cancelResolution();
    final execution = _execution;
    if (execution != null && !execution.isCompleted) execution.complete();
    _execution = null;
    _reading = null;
    _byLine.clear();
  }

  void dispose() {
    _release();
    _provider = null;
    _visible = const {};
  }
}

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:glob/glob.dart';
import 'package:path/path.dart' as paths;

/// A capability key carries the interface implemented by its providers.
class LanguageCapability<T extends Object> {
  const LanguageCapability(this.id);

  final String id;
}

enum LanguageProviderOrigin { bundled, additional }

class LanguageProviderContext {
  const LanguageProviderContext({
    required this.resource,
    required this.languageId,
    required this.workspaceTrusted,
    this.synchronized = true,
    this.notebookResource,
    this.notebookType,
    this.readSetting,
  });

  final Uri resource;
  final String languageId;
  final bool workspaceTrusted;
  final bool synchronized;
  final Uri? notebookResource;
  final String? notebookType;
  final Object? Function(String key)? readSetting;
}

/// One alternative of a document selector. Fields in an alternative are
/// conjunctive. Multiple alternatives yield their highest score.
class LanguageDocumentSelector {
  LanguageDocumentSelector({
    this.languageId,
    this.scheme,
    String? pattern,
    this.patternBase,
    this.notebookType,
    this.accessesUnsynchronizedDocuments = false,
    this.exclusive = false,
  })  : _pattern = pattern == null ? null : _normalizedPath(pattern),
        _glob = pattern == null
            ? null
            : Glob(_normalizedPath(pattern), context: paths.posix) {
    if (patternBase != null && pattern == null) {
      throw ArgumentError('A relative selector needs a pattern');
    }
  }

  final String? languageId;
  final String? scheme;
  final Uri? patternBase;
  final String? notebookType;
  final bool accessesUnsynchronizedDocuments;
  final bool exclusive;
  final String? _pattern;
  final Glob? _glob;

  int score(LanguageProviderContext context) {
    if (!context.synchronized && !accessesUnsynchronizedDocuments) return 0;
    final resource = notebookType == null
        ? context.resource
        : context.notebookResource ?? context.resource;
    var score = 0;
    for (final (expected, actual) in [
      (languageId, context.languageId),
      (scheme, resource.scheme),
      (notebookType, context.notebookType),
    ]) {
      if (expected == null || expected.isEmpty) continue;
      if (expected == actual) {
        score = 10;
      } else if (expected == '*' && actual != null) {
        if (score == 0) score = 5;
      } else {
        return 0;
      }
    }
    if (_glob != null) return _matchesPath(resource) ? 10 : 0;
    return score;
  }

  bool _matchesPath(Uri resource) {
    var candidate = _normalizedPath(Uri.decodeComponent(resource.path));
    if (patternBase case final base?) {
      if (base.scheme != resource.scheme ||
          base.authority != resource.authority) {
        return false;
      }
      final directory = _normalizedPath(Uri.decodeComponent(base.path));
      final prefix = directory.endsWith('/') ? directory : '$directory/';
      final caseSensitive = Platform.isLinux || resource.scheme != 'file';
      if (caseSensitive
          ? !candidate.startsWith(prefix)
          : !candidate.toLowerCase().startsWith(prefix.toLowerCase())) {
        return false;
      }
      candidate = candidate.substring(prefix.length);
    }
    final globPath =
        candidate.startsWith('/') && !paths.posix.isAbsolute(_pattern!)
            ? candidate.substring(1)
            : candidate;
    return candidate == _pattern || _glob!.matches(globPath);
  }
}

final _leadingDriveSlash = RegExp(r'^/(?=[A-Za-z]:/)');

String _normalizedPath(String path) => paths.posix.normalize(
      path.replaceAll(r'\', '/').replaceFirst(_leadingDriveSlash, ''),
    );

class LanguageProviderMatch<T extends Object> {
  const LanguageProviderMatch._({
    required this.implementation,
    required this.origin,
    required this.score,
  });

  final T implementation;
  final LanguageProviderOrigin origin;
  final int score;
}

class _Registration<C extends LanguageProviderContext> {
  const _Registration({
    required this.capability,
    required this.implementation,
    required this.selector,
    required this.origin,
    required this.sequence,
    required this.requiresTrust,
    required this.isEnabled,
  });

  final LanguageCapability<Object> capability;
  final Object implementation;
  final List<LanguageDocumentSelector> selector;
  final LanguageProviderOrigin origin;
  final int sequence;
  final bool requiresTrust;
  final bool Function(C context)? isEnabled;

  bool get exclusive => selector.every((filter) => filter.exclusive);
}

typedef _RankedProvider<C extends LanguageProviderContext> = ({
  _Registration<C> registration,
  int score,
});

/// Registrations are per implementation and capability. Each returned callback
/// disposes only its own registration, including when an implementation is
/// registered twice.
class LanguageProviderRegistry<C extends LanguageProviderContext>
    extends ChangeNotifier {
  final _registrations = <_Registration<C>>[];
  var _nextSequence = 0;
  C? _activeContext;
  Map<LanguageCapability<Object>, List<_RankedProvider<C>>> _active = {};

  VoidCallback register<T extends Object>({
    required LanguageCapability<T> capability,
    required T implementation,
    required Iterable<LanguageDocumentSelector> selector,
    required LanguageProviderOrigin origin,
    bool requiresTrust = false,
    bool Function(C context)? isEnabled,
  }) {
    final entry = _Registration<C>(
      capability: capability,
      implementation: implementation,
      selector: List.unmodifiable(selector),
      origin: origin,
      sequence: _nextSequence++,
      requiresTrust: requiresTrust,
      isEnabled: isEnabled,
    );
    _registrations.add(entry);
    _refresh();
    return () {
      if (_registrations.remove(entry)) _refresh();
    };
  }

  List<LanguageProviderMatch<T>> ordered<T extends Object>(
    LanguageCapability<T> capability,
    C context, {
    bool recursive = false,
  }) =>
      _project<T>(_rank(capability, context, recursive: recursive));

  List<LanguageProviderMatch<T>> active<T extends Object>(
    LanguageCapability<T> capability,
  ) =>
      _project<T>(_active[capability] ?? []);

  /// Reevaluate after changes in the active document, trust, settings or the
  /// underlying implementation. Listeners run when available matches change.
  void updateContext(C? context) {
    _activeContext = context;
    _refresh();
  }

  List<LanguageProviderMatch<T>> _project<T extends Object>(
    List<_RankedProvider<C>> entries,
  ) =>
      List.unmodifiable(
        entries.map((entry) => LanguageProviderMatch<T>._(
              implementation: entry.registration.implementation as T,
              origin: entry.registration.origin,
              score: entry.score,
            )),
      );

  void _refresh() {
    final context = _activeContext;
    final next = <LanguageCapability<Object>, List<_RankedProvider<C>>>{};
    if (context != null) {
      for (final capability
          in _registrations.map((r) => r.capability).toSet()) {
        final matches = _rank(capability, context, recursive: false);
        if (matches.isNotEmpty) next[capability] = matches;
      }
    }
    if (next.length == _active.length &&
        next.entries
            .every((entry) => listEquals(entry.value, _active[entry.key]))) {
      return;
    }
    _active = next;
    notifyListeners();
  }

  List<_RankedProvider<C>> _rank(
    LanguageCapability<Object> capability,
    C context, {
    required bool recursive,
  }) {
    final result = <_RankedProvider<C>>[];
    for (final entry in _registrations) {
      if (entry.capability != capability ||
          (entry.requiresTrust && !context.workspaceTrusted)) {
        continue;
      }
      var score = 0;
      for (final filter in entry.selector) {
        final value = filter.score(context);
        if (value > score) score = value;
      }
      if (score == 0 || entry.isEnabled?.call(context) == false) continue;
      if (entry.exclusive) {
        if (!recursive) return [(registration: entry, score: 1000)];
        continue;
      }
      result.add((registration: entry, score: score));
    }
    result.sort((a, b) {
      final score = b.score.compareTo(a.score);
      if (score != 0) return score;
      final origin = b.registration.origin.index.compareTo(
        a.registration.origin.index,
      );
      if (origin != 0) return origin;
      return b.registration.sequence.compareTo(a.registration.sequence);
    });
    return result;
  }

  @override
  void dispose() {
    _registrations.clear();
    _activeContext = null;
    _active.clear();
    super.dispose();
  }
}

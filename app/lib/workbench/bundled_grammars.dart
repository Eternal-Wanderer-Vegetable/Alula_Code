import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One built-in manifest declaration. Multiple languages can share a scope.
class BundledGrammar {
  BundledGrammar._(Map<String, dynamic> fields)
      : scopeName = fields['scopeName'] as String,
        language = fields['language'] as String?,
        extension = fields['extension'] as String,
        manifestPath = fields['manifestPath'] as String,
        declarationIndex = fields['declarationIndex'] as int,
        sourcePath = fields['sourcePath'] as String,
        asset = fields['asset'] as String,
        bytes = fields['bytes'] as int,
        includes = List<String>.unmodifiable(fields['includes'] as List),
        injectTo = List<String>.unmodifiable(fields['injectTo'] as List),
        notices = List<String>.unmodifiable(fields['notices'] as List),
        embeddedLanguages = Map<String, String>.unmodifiable(
          fields['embeddedLanguages'] as Map,
        );

  final String scopeName;
  final String? language;
  final String extension;
  final String manifestPath;

  /// Zero-based position in the source manifest's contributes.grammars array.
  final int declarationIndex;
  final String sourcePath;
  final String asset;
  final int bytes;
  final List<String> includes;
  final List<String> injectTo;
  final List<String> notices;
  final Map<String, String> embeddedLanguages;
}

/// Reads the pinned catalog on demand. The caller owns the finite indexes.
/// Grammar buffers are read through the asset bundle only when requested.
class BundledGrammarCatalog {
  BundledGrammarCatalog._(this._bundle, Map<String, dynamic> data)
      : sourceRef = data['sourceRef'] as String,
        unresolved = List.unmodifiable(
          (data['unresolved'] as List).map(
            (entry) => Map<String, String>.unmodifiable(entry as Map),
          ),
        ) {
    final fields = (data['grammars'] as List).cast<Map<String, dynamic>>();
    fields.sort((a, b) => (a['registrationIndex'] as int)
        .compareTo(b['registrationIndex'] as int));
    _declarations = List.unmodifiable(fields.map(BundledGrammar._));
    for (final grammar in _declarations) {
      (_scopes[grammar.scopeName] ??= []).add(grammar);
      (_assets[grammar.asset] ??= []).add(grammar);
      (_manifests[grammar.manifestPath] ??= []).add(grammar);
      if (grammar.language case final language?) {
        (_languages[language] ??= []).add(grammar);
      }
      for (final target in grammar.injectTo) {
        (_injections[target] ??= []).add(grammar);
      }
    }
  }

  static const assetKey = 'assets/bundled_grammars/catalog.json';

  static Future<BundledGrammarCatalog> read({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    final data = jsonDecode(await assets.loadString(assetKey, cache: false));
    return BundledGrammarCatalog._(assets, data as Map<String, dynamic>);
  }

  final AssetBundle _bundle;
  final String sourceRef;
  final List<Map<String, String>> unresolved;
  late final List<BundledGrammar> _declarations;
  final _scopes = <String, List<BundledGrammar>>{};
  final _languages = <String, List<BundledGrammar>>{};
  final _assets = <String, List<BundledGrammar>>{};
  final _manifests = <String, List<BundledGrammar>>{};
  final _injections = <String, List<BundledGrammar>>{};

  List<BundledGrammar> get declarations => _declarations;

  List<BundledGrammar> declarationsForScope(String scopeName) =>
      List.unmodifiable(_scopes[scopeName] ?? const []);

  List<BundledGrammar> declarationsForLanguage(String language) =>
      List.unmodifiable(_languages[language] ?? const []);

  List<BundledGrammar> declarationsForAsset(String asset) =>
      List.unmodifiable(_assets[asset] ?? const []);

  List<BundledGrammar> declarationsForManifest(String manifestPath) =>
      List.unmodifiable(_manifests[manifestPath] ?? const []);

  List<BundledGrammar> declarationsForInjectionTarget(String target) =>
      List.unmodifiable(_injections[target] ?? const []);

  /// The pinned factory assigns the last declaration for each language and scope.
  String? scopeForLanguage(String language) =>
      _languages[language]?.last.scopeName;
  BundledGrammar? grammarForScope(String scopeName) => _scopes[scopeName]?.last;

  /// Injection candidates apply to each dotted prefix, from shortest to longest.
  Iterable<BundledGrammar> injectionsForScope(String scopeName) sync* {
    final parts = scopeName.split('.');
    for (var count = 1; count <= parts.length; count++) {
      final prefix = parts.take(count).join('.');
      yield* _injections[prefix] ?? const <BundledGrammar>[];
    }
  }

  /// Returns null when the scope or its file is unavailable.
  Future<ByteData?> loadScope(String scopeName) async {
    final grammar = grammarForScope(scopeName);
    if (grammar == null) return null;
    final ByteData data;
    try {
      data = await _bundle.load(grammar.asset);
    } on FlutterError {
      // Flutter's bundle reports a missing asset as FlutterError.
      return null;
    }
    if (data.lengthInBytes != grammar.bytes) {
      throw FormatException('Invalid byte length for grammar $scopeName');
    }
    return data;
  }

  /// Loads a scope and its packaged includes, embeddings, and injections. The
  /// report records byte lengths without retaining grammar buffers.
  Future<Map<String, Object>> probe(String scopeName) async {
    if (!_scopes.containsKey(scopeName)) {
      throw ArgumentError.value(scopeName, 'scopeName', 'Unknown grammar');
    }
    final pending = Queue<String>()..add(scopeName);
    final seen = {scopeName};
    final loaded = <String, int>{};
    final unavailable = <String, String>{};
    void enqueue(String scope) {
      if (seen.add(scope)) pending.add(scope);
    }

    while (pending.isNotEmpty) {
      final scope = pending.removeFirst();
      final grammar = grammarForScope(scope);
      if (grammar == null) continue;
      final data = await loadScope(scope);
      if (data == null) {
        if (scope == scopeName) {
          throw StateError('Grammar asset unavailable: ${grammar.asset}');
        }
        unavailable[scope] = grammar.asset;
        continue;
      }
      loaded[scope] = data.lengthInBytes;

      for (final declaration in _scopes[scope]!) {
        for (final ref in declaration.includes) {
          enqueue(ref.split('#').first);
        }
        for (final language in declaration.embeddedLanguages.values) {
          if (scopeForLanguage(language) case final target?) enqueue(target);
        }
      }
      for (final injection in injectionsForScope(scope)) {
        enqueue(injection.scopeName);
      }
    }
    return {
      'sourceRef': sourceRef,
      'scopeName': scopeName,
      'loaded': loaded,
      'unresolved': unresolved
          .where((entry) => loaded.containsKey(entry['scopeName']))
          .toList(),
      if (unavailable.isNotEmpty) 'unavailable': unavailable,
    };
  }
}

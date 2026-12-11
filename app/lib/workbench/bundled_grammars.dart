import 'dart:collection';
import 'dart:convert';

import 'package:flutter/services.dart';

/// One built-in manifest declaration. Multiple languages can share a scope.
class BundledGrammar {
  BundledGrammar._(Map<String, dynamic> fields)
      : scopeName = fields['scopeName'] as String,
        language = fields['language'] as String?,
        asset = fields['asset'] as String,
        bytes = fields['bytes'] as int,
        includes = List<String>.unmodifiable(fields['includes'] as List),
        injectTo = List<String>.unmodifiable(fields['injectTo'] as List),
        embeddedLanguages = Map<String, String>.unmodifiable(
          fields['embeddedLanguages'] as Map,
        );

  final String scopeName;
  final String? language;
  final String asset;
  final int bytes;
  final List<String> includes;
  final List<String> injectTo;
  final Map<String, String> embeddedLanguages;
}

/// Reads the pinned catalog on demand. Grammar assets remain individually
/// addressable and are only loaded when requested by a consumer.
class BundledGrammarCatalog {
  BundledGrammarCatalog._(this._bundle, Map<String, dynamic> data)
      : sourceRef = data['sourceRef'] as String,
        unresolved = List.unmodifiable(
          (data['unresolved'] as List).map(
            (entry) => Map<String, String>.unmodifiable(entry as Map),
          ),
        ) {
    for (final fields in data['grammars'] as List) {
      final grammar = BundledGrammar._(fields as Map<String, dynamic>);
      (_scopes[grammar.scopeName] ??= []).add(grammar);
      if (grammar.language case final language?) {
        _languageScopes[language] = grammar.scopeName;
      }
      for (final target in grammar.injectTo) {
        (_injectionScopes[target] ??= <String>{}).add(grammar.scopeName);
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
  final _scopes = <String, List<BundledGrammar>>{};
  final _languageScopes = <String, String>{};
  final _injectionScopes = <String, Set<String>>{};

  List<BundledGrammar> declarationsForScope(String scopeName) =>
      List.unmodifiable(_scopes[scopeName] ?? const []);

  Future<ByteData?> loadScope(String scopeName) async {
    final declarations = _scopes[scopeName];
    if (declarations == null) return null;
    return _bundle.load(declarations.first.asset);
  }

  /// Loads a scope and its packaged includes, embeddings, and injections. The
  /// report records byte lengths without retaining grammar buffers.
  Future<Map<String, Object>> probe(String scopeName) async {
    if (!_scopes.containsKey(scopeName)) {
      throw ArgumentError.value(scopeName, 'scopeName', 'Unknown grammar');
    }
    final pending = Queue<String>()..add(scopeName);
    final loaded = <String, int>{};
    while (pending.isNotEmpty) {
      final scope = pending.removeFirst();
      if (loaded.containsKey(scope)) continue;
      final declarations = _scopes[scope];
      if (declarations == null) continue;
      final data = await _bundle.load(declarations.first.asset);
      final expectedBytes = declarations.first.bytes;
      if (data.lengthInBytes != expectedBytes) {
        throw FormatException('Invalid byte length for grammar $scope');
      }
      loaded[scope] = data.lengthInBytes;

      for (final declaration in declarations) {
        pending.addAll(declaration.includes.map((ref) => ref.split('#').first));
        pending.addAll(
          declaration.embeddedLanguages.values
              .map((language) => _languageScopes[language])
              .whereType<String>(),
        );
      }
      final parts = scope.split('.');
      for (var count = 1; count <= parts.length; count++) {
        final prefix = parts.take(count).join('.');
        pending.addAll(_injectionScopes[prefix] ?? const []);
      }
    }
    return {
      'sourceRef': sourceRef,
      'scopeName': scopeName,
      'loaded': loaded,
      'unresolved': unresolved
          .where((entry) => loaded.containsKey(entry['scopeName']))
          .toList(),
    };
  }
}

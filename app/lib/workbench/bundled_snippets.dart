import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'user_language_snippets.dart';

const bundledSnippetDirectory = 'assets/bundled_snippets';
const bundledSnippetCatalog = '$bundledSnippetDirectory/catalog.json';
final _assetName = RegExp(r'^[a-z0-9-]+\.code-snippets$');

class BundledSnippet {
  const BundledSnippet({
    required this.language,
    required this.languageName,
    required this.extension,
    required this.snippet,
  });

  final String language;
  final String languageName;
  final String extension;
  final UserLanguageSnippet snippet;
}

typedef BundledSnippetRead = ({
  List<BundledSnippet> candidates,
  String? missingAsset,
});

class BundledSnippets {
  const BundledSnippets(this.assets);

  final AssetBundle assets;
  static const BundledSnippetRead _unavailableCatalog = (
    candidates: [],
    missingAsset: bundledSnippetCatalog,
  );

  /// A null language makes the file-template picker show all matching groups.
  Future<BundledSnippetRead> read({
    required String? language,
    required String resourcePath,
    bool fileTemplatesOnly = false,
    Set<String> disabledExtensions = const {},
  }) async {
    Object? catalog;
    try {
      catalog = jsonDecode(
        await assets.loadString(bundledSnippetCatalog, cache: false),
      );
    } on FlutterError {
      return _unavailableCatalog;
    } on FormatException {
      return _unavailableCatalog;
    }
    if (catalog is! Map || catalog['contributions'] is! List) {
      return _unavailableCatalog;
    }

    final rows = <BundledSnippet>[];
    String? missingAsset;
    final loaded = <String, List<UserLanguageSnippet>>{};
    for (final entry in catalog['contributions'] as List) {
      if (entry
          case {
            'language': final String id,
            'languageName': final String languageName,
            'extension': final String extension,
            'asset': final String file,
          } when _assetName.hasMatch(file)) {
        if (disabledExtensions.contains(extension) ||
            (language != null && language != id)) {
          continue;
        }
        final asset = '$bundledSnippetDirectory/$file';
        var snippets = loaded[asset];
        if (snippets == null) {
          try {
            snippets = parseUserLanguageSnippets(
              await assets.loadString(asset, cache: false),
            );
          } on FlutterError {
            snippets = [];
            missingAsset ??= asset;
          } on FormatException {
            snippets = [];
            missingAsset ??= asset;
          }
          loaded[asset] = snippets;
        }
        for (final snippet in snippets) {
          if ((!fileTemplatesOnly || snippet.isFileTemplate) &&
              snippet.appliesTo(id, resourcePath, languageFile: true)) {
            rows.add(BundledSnippet(
              language: id,
              languageName: languageName,
              extension: extension,
              snippet: snippet,
            ));
          }
        }
      } else {
        missingAsset ??= bundledSnippetCatalog;
      }
    }
    rows.sort((a, b) {
      final byLanguage = a.language.compareTo(b.language);
      if (byLanguage != 0) return byLanguage;
      final byExtension = a.extension.compareTo(b.extension);
      if (byExtension != 0) return byExtension;
      final byName = a.snippet.name.compareTo(b.snippet.name);
      return byName != 0
          ? byName
          : a.snippet.prefix.compareTo(b.snippet.prefix);
    });
    return (candidates: rows, missingAsset: missingAsset);
  }
}

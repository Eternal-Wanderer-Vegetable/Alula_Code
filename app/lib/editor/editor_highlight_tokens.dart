import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../bridge/alula_core.dart';
import 'bundled_language_associations.dart';

/// The pinned catalog has no direct grammar for these registered modes.
/// Embedded scopes and injection-only rules do not create editor modes.
bool supportsLocalEditorSyntax(String language) =>
    !const {'plaintext', 'juliamarkdown', 'jsx-tags'}.contains(language) &&
    BundledLanguageAssociations.instance.ids.contains(language);

/// One completed range per live view and one native read at a time.
class EditorSyntaxRequests {
  static const _maxQueuedViews = 8;

  final _pending = <Object, SyntaxViewRequest>{};
  var _snapshots = Expando<({SyntaxViewRequest request, _Tokens tokens})>();
  SyntaxViewRequest? _running;
  Timer? _timer;

  List<Map<String, Object?>>? tokensFor(
      Object view, SyntaxViewRequest request) {
    if (request.startUtf16 == request.endUtf16) return const [];
    final snapshot = _snapshots[view];
    return snapshot?.request == request ? snapshot!.tokens : null;
  }

  void request(
    Object view,
    SyntaxViewRequest request, {
    required bool Function(Object, SyntaxViewRequest) isCurrent,
    required VoidCallback onChange,
  }) {
    if (tokensFor(view, request) != null || _pending[view] == request) return;
    _pending.remove(view);
    if (_pending.length == _maxQueuedViews) {
      _pending.remove(_pending.keys.first);
    }
    _pending[view] = request;
    if (_running == null) {
      _timer ??= Timer(Duration.zero, () => _drain(isCurrent, onChange));
    }
  }

  void release(Object view) {
    _pending.remove(view);
    _snapshots[view] = null;
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    _pending.clear();
    _snapshots = Expando();
  }

  Future<void> _drain(
    bool Function(Object, SyntaxViewRequest) isCurrent,
    VoidCallback onChange,
  ) async {
    _timer = null;
    while (_pending.isNotEmpty) {
      final request = _pending.values.first;
      final views = _pending.keys.where((view) => _pending[view] == request);
      if (!views.any((view) => isCurrent(view, request))) {
        _pending.removeWhere((_, value) => value == request);
        continue;
      }

      _running = request;
      _Tokens? tokens;
      try {
        tokens = await readSyntaxView(request);
      } catch (error) {
        debugPrint(
            'Could not read syntax for document ${request.docId}: $error');
      } finally {
        _running = null;
      }
      var changed = false;
      for (final view in views.toList()) {
        _pending.remove(view);
        if (isCurrent(view, request)) {
          _snapshots[view] = (request: request, tokens: tokens ?? const []);
          changed = true;
        }
      }
      if (changed) onChange();
    }
  }
}

/// Picks current LSP semantic tokens when their snapshot matches the Rust
/// document and bounded input window, otherwise retaining the local parser's
/// syntax tokens as the fallback.
({List<Map<String, Object?>> tokens, int version}) selectEditorHighlightTokens({
  required List<Map<String, Object?>> semanticTokens,
  required int semanticVersion,
  required int documentVersion,
  required int inputWindowVersion,
  required bool hasPendingInput,
  required List<Map<String, Object?>> fallbackTokens,
  required int fallbackVersion,
}) {
  if (semanticTokens.isEmpty ||
      semanticVersion != documentVersion ||
      semanticVersion != inputWindowVersion ||
      hasPendingInput) {
    return (tokens: fallbackTokens, version: fallbackVersion);
  }
  return (tokens: semanticTokens, version: semanticVersion);
}

/// Present on each semantic fragment, with its lexical token when it overlaps.
const semanticSyntaxFallbackKey = 'semanticSyntaxFallback';

typedef _Tokens = List<Map<String, Object?>>;

/// Reuses the overlay while both versioned input lists are unchanged. The
/// weak key follows the life of the semantic document snapshot.
class EditorHighlightLayers {
  final _overlays = Expando<({_Tokens syntax, _Tokens tokens})>();

  List<Map<String, Object?>> combine(
    List<Map<String, Object?>> semantic,
    List<Map<String, Object?>> syntax,
  ) {
    if (semantic.isEmpty) return syntax;
    if (_overlays[semantic] case final cached?
        when identical(cached.syntax, syntax)) {
      return cached.tokens;
    }
    final tokens = _merge(semantic, syntax);
    _overlays[semantic] = (syntax: syntax, tokens: tokens);
    return tokens;
  }

  _Tokens _merge(_Tokens semantic, _Tokens syntax) {
    final merged = <Map<String, Object?>>[];
    var semanticIndex = 0;
    var syntaxIndex = 0;
    var offset = 0;
    while (true) {
      while (semanticIndex < semantic.length &&
          (semantic[semanticIndex]['end_utf16'] as int) <= offset) {
        semanticIndex++;
      }
      while (syntaxIndex < syntax.length &&
          (syntax[syntaxIndex]['end_utf16'] as int) <= offset) {
        syntaxIndex++;
      }
      final meaning =
          semanticIndex < semantic.length ? semantic[semanticIndex] : null;
      final lexical = syntaxIndex < syntax.length ? syntax[syntaxIndex] : null;
      if (meaning == null && lexical == null) break;

      final meaningStart = meaning?['start_utf16'] as int?;
      final lexicalStart = lexical?['start_utf16'] as int?;
      final start = math.max(offset, _earlier(meaningStart, lexicalStart));
      final hasMeaning = meaningStart != null && meaningStart <= start;
      final hasLexical = lexicalStart != null && lexicalStart <= start;
      final end = _earlier(
        hasMeaning ? meaning!['end_utf16'] as int : meaningStart,
        hasLexical ? lexical!['end_utf16'] as int : lexicalStart,
      );
      offset = end;
      if (end <= start) continue;

      if (hasMeaning) {
        merged.add({
          ...meaning!,
          'start_utf16': start,
          'end_utf16': end,
          semanticSyntaxFallbackKey: hasLexical ? lexical : null,
        });
      } else if (start == lexicalStart && end == lexical!['end_utf16']) {
        merged.add(lexical);
      } else {
        merged.add({...lexical!, 'start_utf16': start, 'end_utf16': end});
      }
    }
    return merged;
  }
}

int _earlier(int? first, int? second) => first == null
    ? second!
    : (second == null ? first : math.min(first, second));

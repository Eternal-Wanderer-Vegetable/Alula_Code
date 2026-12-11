import 'package:alula_app/editor/editor_highlight_tokens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const semantic = <Map<String, Object?>>[
    {'start_utf16': 4, 'end_utf16': 8, 'kind': 'function'},
  ];
  const syntax = <Map<String, Object?>>[
    {'start_utf16': 0, 'end_utf16': 2, 'kind': 'keyword'},
  ];

  test('uses semantic tokens only for the current committed document window',
      () {
    final result = selectEditorHighlightTokens(
      semanticTokens: semantic,
      semanticVersion: 7,
      documentVersion: 7,
      inputWindowVersion: 7,
      hasPendingInput: false,
      fallbackTokens: syntax,
      fallbackVersion: 7,
    );

    expect(result.tokens, same(semantic));
    expect(result.version, 7);
  });

  test('stale or locally pending semantic results use syntax fallback', () {
    final stale = selectEditorHighlightTokens(
      semanticTokens: semantic,
      semanticVersion: 6,
      documentVersion: 7,
      inputWindowVersion: 7,
      hasPendingInput: false,
      fallbackTokens: syntax,
      fallbackVersion: 7,
    );
    final pending = selectEditorHighlightTokens(
      semanticTokens: semantic,
      semanticVersion: 7,
      documentVersion: 7,
      inputWindowVersion: 7,
      hasPendingInput: true,
      fallbackTokens: syntax,
      fallbackVersion: 7,
    );

    expect(stale.tokens, same(syntax));
    expect(stale.version, 7);
    expect(pending.tokens, same(syntax));
    expect(pending.version, 7);
  });

  test('overlays semantic ranges and keeps syntax on both sides and in gaps',
      () {
    const first = {'start_utf16': 0, 'end_utf16': 3, 'kind': 'keyword'};
    const second = {'start_utf16': 4, 'end_utf16': 8, 'kind': 'string'};
    const last = {'start_utf16': 10, 'end_utf16': 11, 'kind': 'comment'};
    const lexical = <Map<String, Object?>>[first, second, last];
    const meaning = <Map<String, Object?>>[
      {'start_utf16': 1, 'end_utf16': 6, 'kind': 'type'},
      {'start_utf16': 7, 'end_utf16': 9, 'kind': 'property'},
    ];
    final layers = EditorHighlightLayers();
    final combined = layers.combine(meaning, lexical);
    expect(
      combined.map((token) => [
            token['start_utf16'],
            token['end_utf16'],
            token['kind'],
            token[semanticSyntaxFallbackKey],
          ]),
      [
        [0, 1, 'keyword', null],
        [1, 3, 'type', first],
        [3, 4, 'type', null],
        [4, 6, 'type', second],
        [6, 7, 'string', null],
        [7, 8, 'property', second],
        [8, 9, 'property', null],
        [10, 11, 'comment', null],
      ],
    );
    expect(combined.last, same(last));
    expect(layers.combine(meaning, lexical), same(combined));
    expect(layers.combine(meaning, const []).length, 2);
  });
}

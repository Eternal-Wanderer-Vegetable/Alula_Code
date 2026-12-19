import 'dart:convert';
import 'dart:io';

import 'package:alula_app/bridge/alula_core.dart';
import 'package:alula_app/editor/bundled_language_editing.dart';
import 'package:alula_app/editor/language_document_rules.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final core = AlulaCore.load();

  // Local resource bounds. These are separate from Code-OSS foldingMaximumRegions.
  test(
      'bracket inspection at the UTF-16 window boundary preserves the document',
      () {
    for (final size in [65535, 65536, 65537]) {
      final text = '(\uFEFF😀\r\n${'x' * (size - 7)})';
      expect(text.length, size);
      final doc = core.openDoc(563000 + size, text);
      addTearDown(doc.close);
      const rules = {
        'brackets': [
          {'open': '(', 'close': ')'}
        ],
      };
      for (final caret in [0, size - 1, size]) {
        final inspection = doc.inspectEditing(
          rules: rules,
          contextOffsets: [0, 3, size],
          bracketOffset: caret,
        );
        expect(inspection?['contexts'], ['code', null, 'code']);
        expect(
            inspection?['matchingBrackets'],
            {
              'open': [0, 1],
              'close': [size - 1, size],
            },
            reason: '$size UTF-16 units from $caret');
      }
      expect(doc.version, 1);
      expect(doc.resync().content, text);
    }
  });

  test('read pages preserve split surrogate pairs and aggregate budget', () {
    const rules = {
      'brackets': [
        {'open': '(', 'close': ')'}
      ],
      'blockComment': {'open': '/*', 'close': '*/'},
    };
    final text = '(${'x' * 65534}🌟/* ) */)';
    final doc = core.openDoc(582001, text);
    addTearDown(doc.close);
    expect(
        doc.inspectEditing(rules: rules, bracketOffset: 0)?['matchingBrackets'],
        {
          'open': [0, 1],
          'close': [text.length - 1, text.length],
        });
    final huge = core.openDoc(582002, '(${'x' * (256 * 1024 - 1)})');
    addTearDown(huge.close);
    expect(
        huge.inspectEditing(
            rules: rules, bracketOffset: 0)?['matchingBrackets'],
        isNull);
  });

  test('bounded bracket rules reject excess delimiters and pairs', () {
    final doc = core.openDoc(563001, '()');
    addTearDown(doc.close);
    for (final length in [63, 64, 65]) {
      final result = doc.inspectEditing(
        rules: {
          'brackets': [
            {'open': '😀${'a' * (length - 2)}', 'close': ')'}
          ],
        },
        contextOffsets: [0],
      );
      expect(result?['contexts'], length <= 64 ? ['code'] : null,
          reason: 'delimiter $length');
      if (length > 64) expect(result, isNull);
    }
    for (final count in [127, 128, 129]) {
      final result = doc.inspectEditing(
        rules: {
          'brackets': [
            {'open': '(', 'close': ')'},
            for (var i = 1; i < count; i++) {'open': 'a$i', 'close': 'b$i'},
          ],
        },
        bracketOffset: 0,
      );
      if (count > 128) {
        expect(result, isNull);
      } else {
        expect(
            result?['matchingBrackets'],
            {
              'open': [0, 1],
              'close': [1, 2]
            },
            reason: 'pairs $count');
      }
    }
  });

  test(
      'fold planning accepts 4096 lines and handles a larger document in windows',
      () {
    final text = ['parent', ...List.filled(4096, '  child')].join('\n');
    final doc = core.openDoc(563002, text);
    addTearDown(doc.close);
    final rules = LanguageEditingRules.forLanguage('javascript').folding;
    for (final count in [4095, 4096, 4097]) {
      final lines = readConfiguredLanguageLines(doc, doc.version, 0, count,
          allowClipped: true);
      if (count > 4096) {
        expect(lines, isNull);
        expect(
            () => core.configuredLinePlan(List.filled(count, (0, 0)),
                indentSize: 2),
            throwsA(isA<AlulaException>()));
      } else {
        expect(lines, hasLength(count));
        expect(
            core.configuredLinePlan([
              for (final line in lines!) classifyFolding(line.text, rules, 2),
            ], offSide: rules.offSide),
            [(0, count - 1)]);
      }
    }
    final tail = readConfiguredLanguageLines(doc, doc.version, 1, 4097,
        allowClipped: true);
    expect(tail?.first.line, 1);
    expect(tail?.last.line, 4096);
    for (final count in [4097, 8192, 8193]) {
      final rows = [(0, 0), ...List.filled(count - 1, (2, 0))];
      if (count <= 8192) {
        expect(core.configuredLinePlan(rows), [(0, count - 1)]);
      } else {
        expect(() => core.configuredLinePlan(rows),
            throwsA(isA<AlulaException>()));
      }
    }
    expect(doc.resync().content, text);
  });

  test('folding clips long lines and stops above the aggregate UTF-16 budget',
      () {
    final doc = core.openDoc(
        563003,
        [
          for (final size in [2047, 2048, 2049]) 'x' * size,
          ...List.filled(256, '😀' * 512),
          'x',
        ].join('\n'));
    addTearDown(doc.close);
    for (var i = 0; i < 3; i++) {
      final clipped = readConfiguredLanguageLines(doc, doc.version, i, i + 1,
          allowClipped: true);
      final strict = readConfiguredLanguageLines(doc, doc.version, i, i + 1,
          allowClipped: false);
      expect(clipped?.single.text.length, i == 0 ? 2047 : 2048);
      expect(strict?.single.text.length, i == 0 ? 2047 : null);
    }
    for (final count in [255, 256, 257]) {
      final lines = readConfiguredLanguageLines(doc, doc.version, 3, 3 + count,
          allowClipped: true);
      expect(lines?.length, count <= 256 ? count : null);
    }
  });

  test(
      'missing language configurations keep word and indent fallback without inventing pairs',
      () {
    const noConfig = {
      'bibtex',
      'juliamarkdown',
      'log',
      'markdown-math',
      'search-result'
    };
    expect(
        bundledLanguageEditingRules.entries
            .where((entry) => entry.value.source == null)
            .map((entry) => entry.key),
        unorderedEquals(noConfig));
    final doc = core.openDoc(563004, '(alpha)');
    addTearDown(doc.close);
    for (final language in {...noConfig, 'alula-no-such-language'}) {
      final rules = LanguageEditingRules.forLanguage(language);
      expect(rules.lineComment, isNull, reason: language);
      expect(rules.blockComment, isNull, reason: language);
      expect(rules.brackets, isEmpty, reason: language);
      expect(rules.autoClosing, isEmpty, reason: language);
      expect(rules.surrounding, isEmpty, reason: language);
      final result = doc.inspectEditing(
          rules: rules.inspectionRules(matchBrackets: true),
          contextOffsets: [2],
          bracketOffset: 0);
      expect(result?['contexts'], ['code'], reason: language);
      expect(result?['matchingBrackets'], isNull, reason: language);
      final word = configuredDocumentWord(doc, rules, 2);
      expect((word?.start, word?.end), (1, 6), reason: language);
      expect(
          core.configuredLinePlan([
            for (final line in ['parent', '  child', 'next'])
              classifyFolding(line, rules.folding, 2),
          ], offSide: rules.folding.offSide),
          [(0, 1)],
          reason: language);
    }
  });

  test(
      'HTML embeddings and Markdown injections match pinned scopes over the native view API',
      () async {
    final fixture = jsonDecode(
        File('../crates/editor-lang/tests/fixtures/parity-lng-02-inject.json')
            .readAsStringSync()) as Map<String, dynamic>;
    expect(fixture['sourceRef'], '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
    var cases = 0;
    var tokens = 0;
    for (final group in fixture['groups'] as List) {
      // Only Rust's bundle builder can deliberately omit a target grammar.
      if (group['missingScope'] != null) continue;
      final language = group['language'] as String;
      for (final row in group['cases'] as List) {
        final text = row['source'] as String;
        final doc = core.openDoc(563100 + cases, text);
        try {
          final view = await readSyntaxView((
            docId: doc.id,
            version: doc.version,
            language: language,
            startUtf16: 0,
            endUtf16: text.length,
          ));
          final name = row['name'] as String;
          expect(view, isNotNull, reason: name);
          final actual = view!;
          expect([
            for (final token in actual)
              [
                token['start_utf16'],
                token['end_utf16'],
                token['scopes'],
                token['language_id'],
                token['token_type'],
              ],
          ], row['tokens'], reason: name);
          cases++;
          tokens += actual.length;
        } finally {
          doc.close();
        }
      }
    }
    expect((cases, tokens), (9, 493));
  });
}

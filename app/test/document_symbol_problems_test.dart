import 'package:alula_app/workbench/document_symbol_problems.dart';
import 'package:alula_app/workbench/document_symbols.dart';
import 'package:flutter_test/flutter_test.dart';

DocumentSymbolNode _symbol(
  String name,
  int start,
  int? end, {
  List<DocumentSymbolNode> children = const [],
}) {
  return DocumentSymbolNode(
    kind: 'function',
    name: name,
    startUtf16: start,
    endUtf16: end,
    line: 1,
    endLine: 1,
    children: children,
  );
}

void main() {
  test(
    'P05.462 keeps direct problem counts and ancestor severity separate',
    () {
      const source = 'mod { fn a(){🦀}fn b(){} fn c(){} }';
      final adjacent = source.indexOf('fn b');
      final left = _symbol('a', source.indexOf('fn a'), adjacent);
      final right = _symbol('b', adjacent, source.indexOf(' fn c'));
      final clean = _symbol('c', source.indexOf('fn c'), source.length - 2);
      final root = _symbol(
        'mod',
        0,
        source.length,
        children: [left, right, clean],
      );
      final problems = buildDocumentSymbolProblems(
        [root],
        [
          (startUtf16: source.indexOf('🦀'), endUtf16: adjacent, severity: 2),
          for (var i = 0; i < 11; i++)
            (startUtf16: adjacent, endUtf16: adjacent + 1, severity: 1),
          (
            startUtf16: clean.startUtf16,
            endUtf16: clean.startUtf16 + 1,
            severity: 4,
          ),
          (startUtf16: -1, endUtf16: 0, severity: 1),
          (startUtf16: source.length, endUtf16: source.length + 1, severity: 1),
        ],
      );

      expect(problems[left]?.countLabel, '1');
      expect(problems[left]?.severity, 2);
      expect(problems[right]?.countLabel, '+9');
      expect(problems[right]?.directCount, 11);
      expect(problems[root]?.countLabel, isNull);
      expect(problems[root]?.directCount, 0);
      expect(problems[root]?.severity, 1);
      expect(problems.containsKey(clean), isFalse);
    },
  );

  test(
    'P05.462 preserves direct and rolled-up problems across source rows',
    () {
      final child = _symbol('child', 10, 20);
      final parent = _symbol('parent', 0, 30, children: [child]);
      final legacy = _symbol('legacy', 32, null);
      final sibling = _symbol('sibling', 40, 55);
      final problems = buildDocumentSymbolProblems(
        [parent, legacy, sibling],
        [
          (startUtf16: 2, endUtf16: 6, severity: 2),
          (startUtf16: 12, endUtf16: 15, severity: 1),
          (startUtf16: 30, endUtf16: 33, severity: 1),
          (startUtf16: 40, endUtf16: 41, severity: 2),
        ],
      );

      expect(problems[parent]?.countLabel, '1');
      expect(problems[parent]?.severity, 1);
      expect(problems[child]?.countLabel, '1');
      expect(problems[sibling]?.severity, 2);
      expect(problems[sibling]?.countLabel, '1');
      expect(problems.containsKey(legacy), isFalse);
    },
  );
}

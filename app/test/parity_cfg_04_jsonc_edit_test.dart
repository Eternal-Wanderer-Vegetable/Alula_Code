import 'dart:convert';

import 'package:alula_app/workbench/jsonc.dart';
import 'package:alula_app/workbench/jsonc_edit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parity-cfg-04-update replaces only the value at the decoded path', () {
    const source = '\uFEFF{\r\n'
        '  // 😀 keep { "editor.tabSize": 2 }\r\n'
        '  "note": "literal \\"//\\" and /* text */",\r\n'
        '  "[dart]": { "editor.tab\\u0053ize" /* key */ : 2, },\r\n'
        '  "editor.tabSize": 4,\r\n'
        '}\r\n';
    const edit = JsoncPropertyEdit.set(['[dart]', 'editor.tabSize'], 6);
    final updated = edit.apply(source)!;
    expect(
        utf8.encode(updated), utf8.encode(source.replaceFirst(': 2,', ': 6,')));
    expect(edit.apply(updated), isNull);
    expect(
      const JsoncPropertyEdit.set(['number'], 42).apply('{"number":1e400}'),
      '{"number":42}',
    );
  });

  test('parity-cfg-04-append inserts separators before end-of-line comments',
      () {
    const source = '\uFEFF{\r\n'
        '\t"folders": [{ "path": "😀" }],\n'
        '\t"tasks": { "settings": "untouched" } // tasks\r\n'
        '\t/* footer */\r\n'
        '}\r\n';
    final updated = const JsoncPropertyEdit.set(['editor.tabSize'], 3)
        .apply(source, prefix: const ['settings'])!;
    expect(
      utf8.encode(updated),
      utf8.encode(source
          .replaceFirst(' } // tasks', ' }, // tasks')
          .replaceFirst(
              '}\r\n', '\t"settings": {"editor.tabSize":3}\r\n}\r\n')),
    );
    expect((decodeJsonc(updated) as Map)['settings'], {'editor.tabSize': 3});
  });

  test('parity-cfg-04-remove preserves trivia at first, middle and last keys',
      () {
    const source = '{\r\n'
        '  "first": 1 /* first */, // separator\r\n'
        '  "middle": {"emoji": ["😀", {"k":true}]},\r\n'
        '  "last": 3 /* last */\r\n'
        '}';
    final cases = {
      'first': source.replaceFirst('"first": 1', '').replaceFirst('*/,', '*/'),
      'middle':
          source.replaceFirst('"middle": {"emoji": ["😀", {"k":true}]},', ''),
      'last': source.replaceFirst('}]},', '}]}').replaceFirst('"last": 3', ''),
    };
    for (final entry in cases.entries) {
      final updated = JsoncPropertyEdit.remove([entry.key]).apply(source)!;
      expect(utf8.encode(updated), utf8.encode(entry.value), reason: entry.key);
      expect((decodeJsonc(updated) as Map).containsKey(entry.key), isFalse);
    }

    const lone = '\uFEFF{\r\n  "x": null /* 😀 */, // tail\r\n}\r\n';
    final empty = const JsoncPropertyEdit.remove(['x']).apply(lone);
    expect(empty, '\uFEFF{\r\n   /* 😀 */ // tail\r\n}\r\n');
    expect(decodeJsonc(empty!), {});
    expect(const JsoncPropertyEdit.remove(['x']).apply(empty), isNull);
  });

  test('parity-cfg-04-initialize empty and comment-only documents', () {
    const edit = JsoncPropertyEdit.set(['[dart]', 'editor.tabSize'], null);
    expect(edit.apply(''), '{\n  "[dart]": {"editor.tabSize":null}\n}\n');
    const comment = '\uFEFF/* 😀 */\r\n// keep';
    expect(edit.apply(comment),
        '$comment\r\n{\r\n  "[dart]": {"editor.tabSize":null}\r\n}\r\n');
    expect(const JsoncPropertyEdit.remove(['x']).apply(comment), isNull);
    expect(edit.apply('\uFEFF'),
        '\uFEFF{\n  "[dart]": {"editor.tabSize":null}\n}\n');
  });

  test(
      'parity-cfg-04-duplicates update the effective key and remove all copies',
      () {
    const source = '{"x":1, /* keep */ "y":2,"\\u0078":3,}';
    expect(const JsoncPropertyEdit.set(['x'], 4).apply(source),
        '{"x":1, /* keep */ "y":2,"\\u0078":4,}');
    final removed = const JsoncPropertyEdit.remove(['x']).apply(source);
    expect(removed, '{ /* keep */ "y":2,}');
    expect(decodeJsonc(removed!), {'y': 2});
  });

  test('parity-cfg-04-invalid locates damaged syntax outside the target', () {
    const source = '\uFEFF{\r\n  "ok": true,\r\n  "😀": [1,,]\r\n}';
    expect(
      () => const JsoncPropertyEdit.set(['ok'], false).apply(source),
      throwsA(isA<FormatException>()
          .having((error) => error.source, 'source', source)
          .having((error) => error.offset, 'UTF-16 offset',
              source.indexOf(',,') + 1)
          .having(
              (error) => error.message, 'message', contains('第 3 行，第 12 列'))),
    );
    expect(
      () => const JsoncPropertyEdit.set(['x'], 1).apply('{/* 😀'),
      throwsA(
          isA<FormatException>().having((error) => error.offset, 'offset', 1)),
    );
    expect(
      () => const JsoncPropertyEdit.set(['settings', 'x'], 1)
          .apply('{"settings": [1]}'),
      throwsA(
          isA<FormatException>().having((error) => error.offset, 'offset', 13)),
    );
  });
}

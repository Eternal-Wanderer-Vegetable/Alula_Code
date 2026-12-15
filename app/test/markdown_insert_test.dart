import 'dart:io';

import 'package:alula_app/editor/markdown_insert.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('Markdown destinations preserve relative paths, media and URI syntax',
      () {
    final root = p.join(Directory.systemTemp.path, 'markdown-fixture');
    final source = p.join(root, 'docs');
    final image = Uri.file(p.join(root, 'pictures', 'Image 图.png'));
    final ref = Uri.file(p.join(root, 'docs', 'Draft (old.md'))
        .replace(fragment: 'heading');
    expect(
        renderMarkdownLinks([image, ref],
            documentDirectory: source, label: '😀 [Label]'),
        r'![😀 \[Label\]](<../pictures/Image 图.png>) '
        r'[😀 \[Label\]](<Draft (old.md#heading>)');
    final encoded = Uri.file(p.join(root, 'docs', 'file#100%.md'));
    expect(renderMarkdownLinks([encoded], documentDirectory: source, label: ''),
        '[text](file%23100%25.md)');
    final audio = Uri.file(p.join(root, 'docs', 'one & two.wav'));
    expect(
        renderMarkdownLinks([audio],
            documentDirectory: source,
            label: '"clip"',
            audioSnippet: r'<audio src="${src}" title="${title}"></audio>'),
        '<audio src="one &amp; two.wav" title="&quot;clip&quot;"></audio>');
    expect(
        renderMarkdownLinks([image],
            documentDirectory: source, label: '', kind: MarkdownLinkKind.link),
        '[text](<../pictures/Image 图.png>)');
  });

  test('smart insertion excludes code blocks, inline links and existing URLs',
      () {
    const text = '😀 [existing](./old.md)\r\n\r\n'
        '~~~md\r\ncode\r\n~~~\r\n\r\n'
        'Inline \x60code\x60 and a heading link.\r\n'
        '[example]: ./old.md\r\n';
    bool at(String value) {
      final offset = text.indexOf(value);
      return canSmartInsertMarkdownLink(text, offset + 1, offset + 2);
    }

    expect(at('existing'), isFalse);
    expect(at('code\r\n'), isFalse);
    expect(at('code\x60'), isFalse);
    expect(at('heading'), isTrue);
    expect(at('example'), isFalse);
    expect(markdownClipboardUrl('  https://example.com/file%20name#part  '),
        'https://example.com/file%20name#part');
    expect(markdownClipboardUrl('javascript:alert(1)'), isNull);
    expect(markdownClipboardUrl('https://one.test https://two.test'), isNull);
  });
}

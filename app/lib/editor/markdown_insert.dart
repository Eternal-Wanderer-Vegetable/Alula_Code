import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

enum MarkdownLinkKind { link, image, audio, video }

const _images = {
  '.avif',
  '.bmp',
  '.gif',
  '.ico',
  '.jpe',
  '.jpeg',
  '.jpg',
  '.png',
  '.psd',
  '.svg',
  '.tga',
  '.tif',
  '.tiff',
  '.webp',
};
const _audio = {'.mp3', '.aac', '.wav'};
const _video = {'.ogg', '.mp4', '.mov'};
const _schemes = {'file', 'http', 'https', 'mailto'};

MarkdownLinkKind markdownLinkKind(Uri resource) {
  final extension = p.posix.extension(resource.path).toLowerCase();
  if (_images.contains(extension)) return MarkdownLinkKind.image;
  if (_audio.contains(extension)) return MarkdownLinkKind.audio;
  if (_video.contains(extension)) return MarkdownLinkKind.video;
  return MarkdownLinkKind.link;
}

bool isMarkdownLinkUri(Uri uri) =>
    _schemes.contains(uri.scheme) &&
    (uri.hasAuthority ||
        uri.path.length >= 2 ||
        uri.hasQuery ||
        uri.hasFragment);

String? markdownClipboardUrl(String text) {
  final candidate = text.trim();
  if (candidate.isEmpty ||
      !candidate.contains(':') ||
      candidate.contains(RegExp(r'\s'))) {
    return null;
  }
  final uri = Uri.tryParse(candidate);
  return uri != null && isMarkdownLinkUri(uri) ? candidate : null;
}

String _fileLink(Uri uri, String? directory) {
  if (uri.scheme != 'file' || directory == null || uri.hasQuery) {
    return uri.toString();
  }
  try {
    final path = uri.removeFragment().toFilePath(windows: Platform.isWindows);
    final relative = p.relative(path, from: directory);
    if (p.isAbsolute(relative)) return uri.toString();
    final resource = p.posix.joinAll(p.split(relative)).replaceAllMapped(
        RegExp(r'[%#?]'), (match) => Uri.encodeComponent(match[0]!));
    return uri.hasFragment ? '$resource#${uri.fragment}' : resource;
  } on Object {
    return uri.toString();
  }
}

String _escapeDestination(String value) {
  var balance = 0;
  var escaped = false;
  var needsAngles =
      RegExp(r'\s|[\x00-\x1f\x7f]').hasMatch(value) || value.startsWith('<');
  for (final unit in value.codeUnits) {
    if (!escaped) {
      if (unit == 40) balance++;
      if (unit == 41 && --balance < 0) needsAngles = true;
    }
    escaped = !escaped && unit == 92;
  }
  if (!needsAngles && balance == 0) return value;
  return '<${value.replaceAll('<', r'\<').replaceAll('>', r'\>')}>';
}

String renderMarkdownLinks(
  List<Uri> resources, {
  required String? documentDirectory,
  required String label,
  MarkdownLinkKind? kind,
  String separator = ' ',
  String? originalUrl,
  String? audioSnippet,
  String? videoSnippet,
}) {
  const attributes = HtmlEscape(HtmlEscapeMode.attribute);
  return resources.map((uri) {
    final destination = originalUrl ?? _fileLink(uri, documentDirectory);
    final format = kind ?? markdownLinkKind(uri);
    if (format == MarkdownLinkKind.audio || format == MarkdownLinkKind.video) {
      final template = format == MarkdownLinkKind.audio
          ? audioSnippet ??
              r'<audio controls src="${src}" title="${title}"></audio>'
          : videoSnippet ??
              r'<video controls src="${src}" title="${title}"></video>';
      return template.replaceAllMapped(RegExp(r'\$\{(src|title)\}'), (match) {
        return attributes.convert(match.group(1) == 'src'
            ? destination
            : label.isEmpty
                ? 'Title'
                : label);
      });
    }
    final image = format == MarkdownLinkKind.image;
    final title = (label.isEmpty ? (image ? 'alt text' : 'text') : label)
        .replaceAllMapped(RegExp(r'[\[\]]'), (match) => '\\${match[0]}');
    return '${image ? '!' : ''}[$title](${_escapeDestination(destination)})';
  }).join(separator);
}

final _fence = RegExp(r'^[ \t]*(\x60{3,}|~{3,}|\$\$)([^\r]*)');
final _reference = RegExp(r'^ {0,3}\[[^\]]+\]:\s');
final _inline = RegExp(
    r'\x60+[^\x60]*\x60+|\$[^$]*\$|<[^<>\s]*>|\[[^\[\]]*\](?:\([^)]*\)|\[[^\[\]]*\])');
final _html =
    RegExp(r'^<(?:!--|/?[a-z][a-z0-9-]*(?:[\s>/]|$))', caseSensitive: false);

/// Checks bounded source text using UTF-16 selection offsets.
bool canSmartInsertMarkdownLink(String source, int start, int end) {
  if (start < 0 || end < start || end > source.length) return false;
  final selection = source.substring(start, end);
  if (selection.contains(RegExp(r'[\r\n]')) ||
      selection.contains(RegExp(r'\[[^\]]*\]\(')) ||
      markdownClipboardUrl(selection) != null) {
    return false;
  }
  var lineStart = 0;
  String? fence;
  var htmlBlock = false;
  for (final line in source.split('\n')) {
    final fenceMatch = _fence.firstMatch(line);
    final delimiter = fenceMatch?.group(1);
    if (delimiter != null) {
      if (fence == null) {
        fence = delimiter;
      } else if (delimiter[0] == fence[0] &&
          delimiter.length >= fence.length &&
          fenceMatch!.group(2)!.trim().isEmpty) {
        if (start <= lineStart + line.length) return false;
        fence = null;
      }
    }
    if (_html.hasMatch(line.trimLeft())) htmlBlock = true;
    if (start <= lineStart + line.length) {
      if (fence != null ||
          htmlBlock ||
          _reference.hasMatch(line) ||
          line.startsWith('    ') ||
          line.startsWith('\t')) {
        return false;
      }
      final column = start - lineStart;
      return !_inline
          .allMatches(line)
          .any((match) => column > match.start && column < match.end);
    }
    if (line.trim().isEmpty) htmlBlock = false;
    lineStart += line.length + 1;
  }
  return false;
}

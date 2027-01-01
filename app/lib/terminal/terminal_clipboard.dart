import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:super_clipboard/super_clipboard.dart';

import 'terminal_colors.dart';

/// PRIMARY is independent of the regular clipboard on Linux. A missing
/// provider must never redirect a selection paste to the other clipboard.
abstract final class TerminalClipboard {
  static const _primary = MethodChannel('alula/terminal_primary');
  static const timeout = Duration(seconds: 3);

  static Future<String?> readPrimary() =>
      _primary.invokeMethod<String>('read').timeout(timeout);

  static Future<void> writePrimary(String text) =>
      _primary.invokeMethod<void>('write', text).timeout(timeout);

  static Future<bool> writeRich(String text, String html) async {
    final clipboard = SystemClipboard.instance;
    if (clipboard == null) return false;
    final item = DataWriterItem()
      ..add(Formats.plainText(text))
      ..add(Formats.htmlText(html));
    await clipboard.write([item]).timeout(timeout);
    return true;
  }

  /// Never serialize control sequences, shell-provided markup or link targets.
  /// The only HTML comes from fixed tags and numeric palette components.
  static String? html(String text, List styles, TerminalPalette palette) {
    if (text.length > 4 * 1024 * 1024 || styles.length > 16384) return null;
    String hex(Color c) =>
        '#${(c.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}';
    const escape = HtmlEscape();
    final out = StringBuffer(
        '<div style="white-space:pre;font-family:monospace;color:');
    out.write(hex(palette.foreground));
    out.write(';background-color:');
    out.write(hex(palette.background));
    out.write('">');
    int from = 0;
    for (final item in styles) {
      if (item is! List || item.length != 4 || item.any((v) => v is! int)) {
        return null;
      }
      final run = item.cast<int>();
      final end = run[0], flags = run[1];
      if (end <= from ||
          end > text.length ||
          end < text.length && (text.codeUnitAt(end) & 0xfc00) == 0xdc00) {
        return null;
      }
      final ink = palette.ink(run, text.codeUnitAt(from), false);
      final decorations = [
        if (flags & 8 != 0) 'underline',
        if (flags & 128 != 0) 'line-through'
      ];
      final css = [
        'color:${hex(ink.fg)}',
        'background-color:${hex(ink.bg)}',
        if (flags & 1 != 0) 'font-weight:bold',
        if (flags & 4 != 0) 'font-style:italic',
        if (flags & 64 != 0) 'visibility:hidden',
        if (decorations.isNotEmpty) 'text-decoration:${decorations.join(' ')}',
      ];
      out.write('<span style="');
      out.write(css.join(';'));
      out.write('">');
      out.write(escape.convert(text.substring(from, end)));
      out.write('</span>');
      if (out.length > 8 * 1024 * 1024) return null;
      from = end;
    }
    // The last selected rows may be completely empty.
    final rest = text.substring(from);
    if (rest.contains(RegExp(r'[^\r\n]'))) return null;
    out.write(rest);
    out.write('</div>');
    return out.length > 8 * 1024 * 1024 ? null : out.toString();
  }
}

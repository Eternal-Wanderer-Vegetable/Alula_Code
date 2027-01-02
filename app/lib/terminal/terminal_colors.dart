import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;

import 'terminal_echo.dart';
import 'terminal_keys.dart';
import 'terminal_paste.dart';
import 'terminal_pointer.dart';
import 'terminal_sticky_settings.dart';

/// Theme tokens are resolved by the owner. The rendering process receives
/// only the effective terminal rendering options, never the full settings.
class TerminalAppearance {
  TerminalAppearance._(
      this.colors,
      this.bright,
      this.minimum,
      this.active,
      this.inactive,
      this.width,
      this.blink,
      this.gpu,
      this.transparency,
      this.echo,
      this.keys,
      this.pointer,
      this.wordSeparators,
      this.clipboard,
      this.sticky,
      this.showCommandGuide,
      this.decorations,
      this.changeDecorations);

  static const ansi = [
    'Black',
    'Red',
    'Green',
    'Yellow',
    'Blue',
    'Magenta',
    'Cyan',
    'White',
    'BrightBlack',
    'BrightRed',
    'BrightGreen',
    'BrightYellow',
    'BrightBlue',
    'BrightMagenta',
    'BrightCyan',
    'BrightWhite'
  ];
  final Map<String, int?> colors;
  final double minimum;
  final bool bright, blink;
  final String active, inactive;
  final int width;
  final String gpu;
  final bool transparency;
  final TerminalEchoSettings echo;
  final TerminalKeySettings keys;
  final TerminalPointerSettings pointer;
  final String wordSeparators;
  final TerminalClipboardOptions clipboard;
  static const decorationModes = {'both', 'gutter', 'overviewRuler', 'never'};
  final TerminalStickySettings sticky;
  final bool showCommandGuide;
  final String decorations;
  final void Function(String)? changeDecorations;
  static String _mode(Object? value) =>
      value is String && decorationModes.contains(value) ? value : 'both';
  static const defaultWordSeparators = " ()[]{}',\"\x60─‘’“”|";

  factory TerminalAppearance.read(
      Map<String, int?> tokens, Object? Function(String) read,
      {bool editor = false,
      VoidCallback? neverWarn,
      VoidCallback? toggleSticky,
      void Function(String)? changeDecorations}) {
    Object? setting(String key) => read('terminal.integrated.$key');
    double number(String key, double fallback) {
      final v = setting(key);
      return v is num && v.isFinite ? v.toDouble() : fallback;
    }

    String shape(String key, bool focused) {
      final v = setting(key);
      if (v == 'block' ||
          v == 'line' ||
          v == 'underline' ||
          !focused && v == 'none') {
        return v as String;
      }
      return focused ? 'block' : 'outline';
    }

    final colors = <String, int?>{
      for (final key in [
        'terminal.foreground',
        'terminalCursor.background',
        'terminalCursor.foreground',
        'focusBorder',
        'terminalCommandGuide.foreground',
        'terminalStickyScroll.background',
        'terminalStickyScrollHover.background',
        'terminalStickyScroll.border',
        'terminalCommandDecoration.defaultBackground',
        'terminalCommandDecoration.successBackground',
        'terminalCommandDecoration.errorBackground',
        'terminal.findMatchBackground',
        'terminal.findMatchBorder',
        'terminal.findMatchHighlightBackground',
        'terminal.findMatchHighlightBorder',
        'terminal.selectionBackground',
        'terminal.inactiveSelectionBackground',
        'terminal.selectionForeground',
        for (final name in ansi) 'terminal.ansi$name'
      ])
        key: tokens[key],
      'terminal.background': tokens['terminal.background'] ??
          tokens[editor ? 'editor.background' : 'panel.background'] ??
          tokens['editor.background']
    };
    final separators = setting('wordSeparators');
    return TerminalAppearance._(
        Map.unmodifiable(colors),
        setting('drawBoldTextInBrightColors') != false,
        (number('minimumContrastRatio', 4.5).clamp(1, 21) * 10).round() / 10,
        shape('cursorStyle', true),
        shape('cursorStyleInactive', false),
        number('cursorWidth', 1).clamp(1, 512).floor(),
        setting('cursorBlinking') == true,
        switch (setting('gpuAcceleration')) {
          'on' => 'on',
          'off' => 'off',
          _ => 'auto'
        },
        setting('enableImages') == true,
        TerminalEchoSettings.read(read),
        TerminalKeySettings.read(setting),
        TerminalPointerSettings(
          altLink: read('editor.multiCursorModifier') == 'ctrlCmd',
          altClick: setting('altClickMovesCursor') != false &&
              read('editor.multiCursorModifier') != 'ctrlCmd',
          forceOption: setting('macOptionClickForcesSelection') == true,
          tabFocus: read('editor.tabFocusMode') == true,
          sensitivity:
              number('mouseWheelScrollSensitivity', 1).clamp(0, 100).toDouble(),
          fast: number('fastScrollSensitivity', 5).clamp(0, 100).toDouble(),
        ),
        separators is String && utf8.encode(separators).length <= 4096
            ? separators
            : defaultWordSeparators,
        TerminalClipboardOptions.read(setting, neverWarn: neverWarn),
        TerminalStickySettings.read(setting, toggle: toggleSticky),
        setting('shellIntegration.showCommandGuide') != false,
        _mode(setting('shellIntegration.decorationsEnabled')),
        changeDecorations);
  }

  late final wire = jsonEncode([
    colors,
    bright,
    minimum,
    active,
    inactive,
    width,
    blink,
    gpu,
    transparency,
    echo.wire,
    keys.wire,
    pointer.wire,
    wordSeparators,
    clipboard.wire,
    decorations,
    showCommandGuide,
    sticky.wire,
  ]);
  factory TerminalAppearance.decode(String source,
      {VoidCallback? neverWarn,
      VoidCallback? toggleSticky,
      void Function(String)? changeDecorations}) {
    final values = jsonDecode(source) as List;
    return TerminalAppearance._(
        Map<String, int?>.unmodifiable(values[0] as Map),
        values[1] as bool,
        values[2] as double,
        values[3] as String,
        values[4] as String,
        values[5] as int,
        values[6] as bool,
        values[7] as String,
        values[8] as bool,
        values.length > 9
            ? TerminalEchoSettings.decode(values[9] as List)
            : TerminalEchoSettings.read((_) => null),
        values.length > 10
            ? TerminalKeySettings.decode(values[10] as List)
            : const TerminalKeySettings(),
        values.length > 11
            ? TerminalPointerSettings.decode(values[11] as List)
            : const TerminalPointerSettings(),
        values.length > 12 ? values[12] as String : defaultWordSeparators,
        values.length > 13
            ? TerminalClipboardOptions.decode(values[13] as List,
                neverWarn: neverWarn)
            : const TerminalClipboardOptions(),
        values.length > 16
            ? TerminalStickySettings.decode(values[16] as List, toggleSticky)
            : TerminalStickySettings.defaults,
        values.length <= 15 || values[15] != false,
        _mode(values.length > 14 ? values[14] : null),
        changeDecorations);
  }
}

class TerminalClipboardOptions {
  const TerminalClipboardOptions(
      {this.auto = false,
      this.middlePaste = false,
      this.warning = 'auto',
      this.neverWarn,
      String? right})
      : _right = right;
  final bool auto, middlePaste;
  final String warning;
  final VoidCallback? neverWarn;
  final String? _right;
  String get right =>
      _right ??
      switch (defaultTargetPlatform) {
        TargetPlatform.windows => 'copyPaste',
        TargetPlatform.macOS => 'selectWord',
        _ => 'default'
      };
  factory TerminalClipboardOptions.read(Object? Function(String) setting,
      {VoidCallback? neverWarn}) {
    final right = setting('rightClickBehavior');
    return TerminalClipboardOptions(
      auto: setting('copyOnSelection') == true,
      warning: TerminalPaste.warning(setting('enableMultiLinePasteWarning')),
      neverWarn: neverWarn,
      middlePaste: setting('middleClickBehavior') == 'paste',
      right: const ['copyPaste', 'selectWord', 'default', 'nothing', 'paste']
              .contains(right)
          ? right as String
          : null,
    );
  }
  List<Object?> get wire => [auto, middlePaste, _right, warning];
  factory TerminalClipboardOptions.decode(List data,
          {VoidCallback? neverWarn}) =>
      TerminalClipboardOptions(
          auto: data[0] == true,
          middlePaste: data[1] == true,
          right: data[2] as String?,
          warning: data.length > 3 ? TerminalPaste.warning(data[3]) : 'auto',
          neverWarn: neverWarn);
}

typedef TerminalInk = ({Color fg, Color bg});

/// One frame uses one theme and one OSC snapshot. OSC 4, 10, 11 and 12
/// override individual slots, even if the RGB equals the pre-theme default.
class TerminalPalette {
  TerminalPalette(this.native, this.theme, this.focused);
  final Map<String, Object?> native;
  final TerminalAppearance? theme;
  final bool focused;
  late final _mask = native['overrides'] as int? ?? 0;
  late final _indexed = native['indexed'] as List;

  Color _slot(int slot, String key, Color fallback) {
    final token = theme?.colors[key];
    if (token == null || (_mask & (1 << slot)) != 0) return fallback;
    return Color(token);
  }

  late final background =
      theme?.transparency == true ? _background : _background.withAlpha(255);
  late final _background =
      _slot(17, 'terminal.background', Color(native['bg'] as int));
  late final foreground =
      _slot(16, 'terminal.foreground', Color(native['fg'] as int));
  late final cursor = _slot(
      18,
      'terminalCursor.foreground',
      theme == null || _mask & (1 << 18) != 0
          ? Color(native['cursor'] as int)
          : foreground);
  late final accent = Color(
      theme?.colors['terminalCursor.background'] ?? background.toARGB32());
  late final shape =
      focused ? (theme?.active ?? 'block') : (theme?.inactive ?? 'outline');
  late final _selection = Color.alphaBlend(
      Color(theme?.colors[focused
              ? 'terminal.selectionBackground'
              : 'terminal.inactiveSelectionBackground'] ??
          theme?.colors['terminal.selectionBackground'] ??
          0xff264f78),
      background);

  Color _resolve(int code, Color fallback) {
    if (code < 0) return fallback;
    if (code >= 256) return Color(0xff000000 | (code & 0xffffff));
    final value = Color(_indexed[code] as int);
    if (code >= 16) return value;
    return _slot(code, 'terminal.ansi${TerminalAppearance.ansi[code]}', value);
  }

  // Frame-local, bounded even under a full screen of unique true colors.
  final _cache = <(int, int, int, bool, bool), TerminalInk>{};

  TerminalInk ink(List<int> style, int code, bool selected) {
    final decorative =
        code >= 0x2500 && code <= 0x259f || code >= 0xe0a4 && code <= 0xe0d6;
    final flags = style[1], inverse = flags & 32 != 0, dim = flags & 2 != 0;
    final key = (flags, style[2], style[3], selected, decorative);
    final cached = _cache[key];
    if (cached != null) return cached;
    var front = inverse ? style[3] : style[2];
    final back = inverse ? style[2] : style[3];
    if (flags & 1 != 0 && theme?.bright == true && front >= 0 && front < 8) {
      front += 8;
    }
    var fg = _resolve(front, inverse ? background : foreground);
    var bg = _resolve(back, inverse ? foreground : background);
    if (selected) {
      bg = theme != null && (back >= 0 || inverse)
          ? Color.alphaBlend(_selection.withAlpha(128), bg)
          : _selection;
      final explicit = theme?.colors['terminal.selectionForeground'];
      if (explicit != null) fg = Color(explicit);
    }
    final minimum = theme?.minimum ?? 1;
    final corrected = decorative || minimum == 1
        ? null
        : _adjust(fg, bg, dim ? minimum / 2 : minimum);
    fg = corrected ?? (dim ? Color.lerp(bg, fg, 0.5)! : fg);
    final result = (fg: fg, bg: bg);
    if (_cache.length < 512) _cache[key] = result;
    return result;
  }

  // As in xterm's common/Color, move each RGB channel 10% toward the
  // preferred endpoint. Check the other endpoint if the target is unreachable.
  static Color? _adjust(Color fg, Color bg, double minimum) {
    if (minimum <= 1) return null;
    final base = bg.computeLuminance();
    double ratio(double l) =>
        (math.max(l, base) + 0.05) / (math.min(l, base) + 0.05);
    final initial = fg.computeLuminance();
    if (ratio(initial) >= minimum) return null;
    (Color, double) toward(int edge) {
      int step(int c) => c + (edge - c).sign * ((edge - c).abs() + 9) ~/ 10;
      final value = fg.toARGB32();
      int r = value >> 16 & 255, g = value >> 8 & 255, b = value & 255;
      while (true) {
        r = step(r);
        g = step(g);
        b = step(b);
        final color = Color.fromARGB(255, r, g, b);
        final cr = ratio(color.computeLuminance());
        if (cr >= minimum || r == edge && g == edge && b == edge) {
          return (color, cr);
        }
      }
    }

    final edge = initial < base ? 0 : 255;
    final a = toward(edge);
    if (a.$2 >= minimum) return a.$1;
    final b = toward(255 - edge);
    return b.$2 > a.$2 ? b.$1 : a.$1;
  }
}

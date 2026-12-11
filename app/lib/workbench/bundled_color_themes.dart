import 'dart:convert';

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'jsonc.dart';

const bundledColorThemeDirectory = 'assets/bundled_color_themes';
const bundledColorThemeCatalog = '$bundledColorThemeDirectory/catalog.json';

enum ColorThemeKind {
  light('vs'),
  dark('vs-dark'),
  highContrastDark('hc-black'),
  highContrastLight('hc-light');

  const ColorThemeKind(this.id);

  final String id;
}

typedef ColorThemeEntry = ({
  String id,
  String runtimeId,
  String label,
  ColorThemeKind kind,
  String path,
});

typedef SemanticTokenColorRule = ({
  String selector,
  String? foreground,
  bool? bold,
  bool? underline,
  bool? strikethrough,
  bool? italic,
});

class BundledColorTheme {
  const BundledColorTheme({
    required this.entry,
    required this.sourcePaths,
    required this.colors,
    required this.tokenColors,
    required this.semanticTokenColors,
    required this.semanticHighlighting,
  });

  final ColorThemeEntry entry;
  final List<String> sourcePaths;
  final Map<String, String> colors;
  final List<Map<String, Object?>> tokenColors;

  /// Rules are ordered from included files to the selected file. Repeated
  /// selectors retain their order so each style property can inherit.
  final List<SemanticTokenColorRule> semanticTokenColors;
  final bool semanticHighlighting;
}

class ColorThemeLoadException implements Exception {
  const ColorThemeLoadException(this.themeId, this.path, this.message);
  final String themeId;
  final String path;
  final String message;

  @override
  String toString() => '无法读取颜色主题「$themeId」的 $path：$message';
}

class ColorThemeCatalog {
  ColorThemeCatalog._(this._bundle, this.sourceRef, this.themes, this.defaults);

  final AssetBundle _bundle;
  final String sourceRef;

  /// User-facing theme settings IDs, as stored by the pinned workbench.
  final Map<String, ColorThemeEntry> themes;

  final Map<ColorThemeKind, String> defaults;

  static Future<ColorThemeCatalog> read({AssetBundle? assets}) async {
    final bundle = assets ?? rootBundle;
    final catalog = jsonDecode(
        await bundle.loadString(bundledColorThemeCatalog, cache: false));
    if (catalog
        case {
          'sourceRef': final String sourceRef,
          'themes': final List<Object?> rows,
          'defaults': final Map<String, Object?> settings,
        }) {
      final themes = <String, ColorThemeEntry>{};
      for (final row in rows) {
        if (row
            case {
              'id': final String id,
              'runtimeId': final String runtimeId,
              'label': final String label,
              'uiTheme': final String uiTheme,
              'path': final String path,
            } when !themes.containsKey(id) && _isThemePath(path)) {
          final kind =
              ColorThemeKind.values.where((kind) => kind.id == uiTheme);
          if (kind.length != 1) {
            throw ColorThemeLoadException(id, path, '主题类别无效。');
          }
          themes[id] = (
            id: id,
            runtimeId: runtimeId,
            label: label,
            kind: kind.single,
            path: path,
          );
        } else {
          throw const FormatException('颜色主题目录包含无效条目。');
        }
      }

      final defaults = <ColorThemeKind, String>{};
      for (final kind in ColorThemeKind.values) {
        final id = settings[kind.id];
        if (id is! String || themes[id]?.kind != kind) {
          throw FormatException('颜色主题目录缺少 ${kind.id} 的有效默认主题。');
        }
        defaults[kind] = id;
      }
      return ColorThemeCatalog._(
        bundle,
        sourceRef,
        Map.unmodifiable(themes),
        Map.unmodifiable(defaults),
      );
    }
    throw const FormatException('颜色主题目录格式无效。');
  }

  Future<BundledColorTheme> loadTheme(String id) async {
    final theme = themes[id];
    if (theme == null) {
      throw ColorThemeLoadException(id, bundledColorThemeCatalog, '未找到该主题 ID。');
    }
    return _ThemeResolver(_bundle, theme).read();
  }
}

bool _isThemePath(String path) =>
    p.posix.normalize(path) == path &&
    !p.posix.isAbsolute(path) &&
    !path.startsWith('../') &&
    !path.contains(r'\') &&
    path.endsWith('.json');

final _hex = RegExp(r'^#(?:[0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$');
final _selector =
    RegExp(r'^(\w+[-_\w+]*|\*)(?:\.\w+[-_\w+]*)*(?::\w+[-_\w+]*)?$');

bool isThemeHexColor(String value) => _hex.hasMatch(value);

String _color(String raw) {
  if (!_hex.hasMatch(raw)) throw FormatException('颜色值无效：$raw');
  var value = raw.toLowerCase();
  if (value.length == 4 || value.length == 5) {
    value =
        '#${value.substring(1).split('').map((digit) => digit + digit).join()}';
  }
  if (value.length == 9 && value.endsWith('ff')) return value.substring(0, 7);
  return value;
}

/// Parses the style fields shared by bundled and user semantic token rules.
SemanticTokenColorRule? parseSemanticTokenColorRule(
  String id,
  Object? raw, {
  bool bundled = true,
}) {
  String color(String value) => bundled ? _color(value) : value;
  if (!_selector.hasMatch(id)) throw FormatException('语义标记选择器无效：$id');
  final parts = id.split(':');
  final qualifiers = parts.first.split('.');
  final modifiers = qualifiers.sublist(1)..sort();
  final name = ([qualifiers.first, ...modifiers].join('.') +
      (parts.length == 2 ? ':${parts.last}' : ''));

  if (raw is String) {
    return (
      selector: name,
      foreground: color(raw),
      bold: null,
      underline: null,
      strikethrough: null,
      italic: null,
    );
  }
  if (raw is! Map<String, Object?>) return null;
  final foreground = raw['foreground'];
  final fontStyle = raw['fontStyle'];
  final words = fontStyle is String
      ? RegExp(r'italic|bold|underline|strikethrough')
          .allMatches(fontStyle)
          .map((match) => match.group(0))
          .toSet()
      : null;
  bool? flag(String key) =>
      words?.contains(key) ??
      switch (raw[key]) { final bool value => value, _ => null };
  final bold = flag('bold');
  final underline = flag('underline');
  final strikethrough = flag('strikethrough');
  final italic = flag('italic');
  if (foreground is! String &&
      bold == null &&
      underline == null &&
      strikethrough == null &&
      italic == null) {
    return null;
  }
  return (
    selector: name,
    foreground: foreground is String ? color(foreground) : null,
    bold: bold,
    underline: underline,
    strikethrough: strikethrough,
    italic: italic,
  );
}

class _ThemeResolver {
  _ThemeResolver(this.bundle, this.theme);

  final AssetBundle bundle;
  final ColorThemeEntry theme;
  final _paths = <String>{};
  final _colors = <String, String>{};
  final _tokenColors = <Map<String, Object?>>[];
  final _semanticColors = <SemanticTokenColorRule>[];
  bool _semanticHighlighting = false;

  Future<BundledColorTheme> read() async {
    await _readResource(theme.path);
    return BundledColorTheme(
      entry: theme,
      sourcePaths: List.unmodifiable(_paths),
      colors: Map.unmodifiable(_colors),
      tokenColors: List.unmodifiable(_tokenColors),
      semanticTokenColors: List.unmodifiable(_semanticColors),
      semanticHighlighting: _semanticHighlighting,
    );
  }

  Future<void> _readResource(String path) async {
    if (!_paths.add(path)) {
      throw ColorThemeLoadException(theme.id, path, '检测到循环 include。');
    }
    final asset = '$bundledColorThemeDirectory/${path.replaceAll('/', '--')}';
    try {
      final contents =
          decodeJsonc(await bundle.loadString(asset, cache: false));
      if (contents is! Map<String, Object?>) {
        throw const FormatException('主题文件应为 JSONC 对象。');
      }
      final include = contents['include'];
      if (include != null) {
        if (include is! String || p.posix.isAbsolute(include)) {
          throw const FormatException('include 必须为相对文件路径。');
        }
        final child =
            p.posix.normalize(p.posix.join(p.posix.dirname(path), include));
        if (!_isThemePath(child) ||
            !child.startsWith('${theme.path.split('/').first}/')) {
          throw FormatException('include 目标超出主题资源目录：$include');
        }
        await _readResource(child);
      }
      _semanticHighlighting |= contents['semanticHighlighting'] == true;
      _applyColors(contents['colors']);
      _applyTokenColors(contents['tokenColors']);
      _applySemanticColors(contents['semanticTokenColors']);
    } on FlutterError {
      throw ColorThemeLoadException(theme.id, path, '未找到或无法读取打包资源。');
    } on FormatException catch (error) {
      throw ColorThemeLoadException(theme.id, path, error.message);
    }
  }

  void _applyColors(Object? raw) {
    if (raw == null) return;
    if (raw is! Map<String, Object?>) {
      throw const FormatException('colors 应为对象。');
    }
    for (final MapEntry(:key, :value) in raw.entries) {
      if (value == 'default') {
        _colors.remove(key);
      } else if (value is String) {
        _colors[key] = _color(value);
      }
    }
  }

  void _applyTokenColors(Object? raw) {
    if (raw == null) return;
    if (raw is! List) throw const FormatException('tokenColors 应为数组。');
    for (final entry in raw) {
      if (entry is! Map<String, Object?>) {
        throw const FormatException('tokenColors 应包含规则对象。');
      }
      _tokenColors.add(Map.unmodifiable(entry));
    }
  }

  void _applySemanticColors(Object? raw) {
    if (raw == null) return;
    if (raw is! Map<String, Object?>) {
      throw const FormatException('semanticTokenColors 应为对象。');
    }
    for (final MapEntry(:key, :value) in raw.entries) {
      if (parseSemanticTokenColorRule(key, value) case final rule?) {
        _semanticColors.add(rule);
      }
    }
  }
}

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import 'jsonc.dart';
import 'product_icon_glyph_coverage.dart';
import 'product_icons.dart';

const productIconThemeSettingKey = 'workbench.productIconTheme';
const defaultProductIconThemeId = 'Default';

typedef ProductIconThemeContribution = ({
  String id,
  String label,
  String? description,
  String root,
  String path,
});

typedef ProductIconGlyph = ({
  String fontFamily,
  int codePoint,
  FontWeight weight,
  FontStyle style,
});

typedef _LocalAsset = ({String path, DateTime modified, Uint8List bytes});

final class ProductIconTheme {
  const ProductIconTheme._(this._glyphs);

  static const defaults = ProductIconTheme._({});

  final Map<String, ProductIconGlyph> _glyphs;

  ProductIconGlyph? glyphFor(String id) =>
      _glyphs.isEmpty ? null : ProductIcons.resolveOverride(id, _glyphs);

  static Future<ProductIconTheme> load(
      ProductIconThemeContribution entry) async {
    if (!p.isWithin(entry.root, entry.path)) return defaults;
    try {
      final root = await Directory(entry.root).resolveSymbolicLinks();
      final path = p.join(root, p.relative(entry.path, from: entry.root));
      final resource = await _readLocalAsset(root, path, 1024 * 1024);
      if (resource == null) return defaults;
      final document = decodeJsonc(utf8.decode(resource.bytes));
      if (document
          case {'fonts': final List fonts, 'iconDefinitions': final Map icons}
          when fonts.isNotEmpty) {
        return await _loadDefinitions(
            root, p.dirname(resource.path), fonts, icons);
      }
    } on FileSystemException {
      return defaults;
    } on FormatException {
      return defaults;
    }
    return defaults;
  }

  static Future<ProductIconTheme> _loadDefinitions(
    String root,
    String directory,
    List<dynamic> fonts,
    Map<dynamic, dynamic> icons,
  ) async {
    final first = fonts.first;
    final primary = first is Map ? first['id'] : null;
    final byFont = <String, Map<String, int>>{};
    for (final id in ProductIcons.registeredIds) {
      final definition = icons[id];
      if (definition is! Map) continue;
      final font = definition['fontId'] ?? primary;
      final point = _fontCharacter(definition['fontCharacter']);
      if (font is String && point != null) {
        (byFont[font] ??= {})[id] = point;
      }
    }
    final declarations = <String, Map<dynamic, dynamic>>{};
    for (final font in fonts) {
      if (font case {'id': final String id, 'src': final List sources}
          when byFont.containsKey(id) &&
              _fontId.hasMatch(id) &&
              sources.any(_isSupportedSource)) {
        declarations[id] = font;
      }
    }
    final glyphs = <String, ProductIconGlyph>{};
    for (final MapEntry(key: id, value: font) in declarations.entries) {
      final points = byFont[id]!;
      for (final source in (font['src'] as List).where(_isSupportedSource)) {
        final relativePath = (source as Map)['path'] as String;
        final asset = await _readLocalAsset(
          root,
          p.normalize(p.join(directory, relativePath)),
          _NativeProductIconFonts.maxFontBytes,
        );
        if (asset == null) continue;
        final coverage = ProductIconGlyphCoverage.read(asset.bytes);
        if (coverage == null) continue;
        final available = points.entries
            .where((icon) => coverage.contains(icon.value))
            .toList();
        if (available.isEmpty) break;
        final family = await _NativeProductIconFonts.load(asset);
        if (family == null) continue;
        final weight = _weight(font['weight']);
        final style = switch (font['style']) {
          'italic' => FontStyle.italic,
          String value when value.startsWith('oblique ') => FontStyle.italic,
          _ => FontStyle.normal,
        };
        for (final icon in available) {
          glyphs[icon.key] = (
            fontFamily: family,
            codePoint: icon.value,
            weight: weight,
            style: style,
          );
        }
        break;
      }
    }
    return glyphs.isEmpty
        ? defaults
        : ProductIconTheme._(Map.unmodifiable(glyphs));
  }
}

final _fontId = RegExp(r'^[\w_-]+$');
final _cssCodePoint = RegExp(r'^\\([0-9a-fA-F]{1,6})\s?$');
const _fontFormats = {
  'truetype',
  'opentype',
  'woff',
  'woff2',
  'embedded-opentype',
  'svg'
};

bool _isSupportedSource(Object? value) => switch (value) {
      {'path': final String path, 'format': final String format} =>
        path.isNotEmpty && !p.isAbsolute(path) && _fontFormats.contains(format),
      _ => false,
    };

int? _fontCharacter(Object? value) {
  if (value is! String || value.isEmpty || value.length > 8) return null;
  final hex = _cssCodePoint.firstMatch(value)?.group(1);
  final runes = value.runes;
  final point = hex != null ? int.parse(hex, radix: 16) : runes.singleOrNull;
  return point != null &&
          point > 0 &&
          point <= 0x10ffff &&
          (point < 0xd800 || point > 0xdfff)
      ? point
      : null;
}

FontWeight _weight(Object? value) {
  if (value == 'bold' || value == 'bolder') return FontWeight.bold;
  if (value == 'lighter') return FontWeight.w300;
  final numeric = value is String ? int.tryParse(value) : null;
  if (numeric == null || numeric < 1 || numeric > 1000) {
    return FontWeight.normal;
  }
  return FontWeight.values[((numeric + 50) ~/ 100 - 1).clamp(0, 8)];
}

Future<_LocalAsset?> _readLocalAsset(
    String root, String path, int limit) async {
  try {
    if (!p.isWithin(root, path)) return null;
    final resolved = await File(path).resolveSymbolicLinks();
    if (!p.isWithin(root, resolved)) return null;
    final file = File(resolved);
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file || stat.size > limit) {
      return null;
    }
    final handle = await file.open();
    try {
      final bytes = await handle.read(limit + 1);
      if (bytes.isEmpty || bytes.length > limit) return null;
      return (path: resolved, modified: stat.modified, bytes: bytes);
    } finally {
      await handle.close();
    }
  } on FileSystemException {
    return null;
  }
}

/// FontLoader retains fonts for the life of the engine.
abstract final class _NativeProductIconFonts {
  static const maxFontBytes = 4 * 1024 * 1024;
  static const _maxRegisteredBytes = 32 * 1024 * 1024;
  static const _maxRegisteredFonts = 64;
  static final _loaded =
      <({String path, DateTime modified, int size}), Future<String?>>{};
  static int _registeredBytes = 0;
  static int _sequence = 0;
  static bool _reportedLimit = false;

  static Future<String?> load(_LocalAsset asset) {
    final key =
        (path: asset.path, modified: asset.modified, size: asset.bytes.length);
    final existing = _loaded[key];
    if (existing != null) return existing;
    if (_loaded.length >= _maxRegisteredFonts ||
        _registeredBytes + key.size > _maxRegisteredBytes) {
      if (!_reportedLimit) {
        debugPrint('已达到本地产品图标字体的工作台缓存上限。');
        _reportedLimit = true;
      }
      return Future.value();
    }
    _registeredBytes += key.size;
    final future = _register(asset.bytes, 'AlulaProductIcon${++_sequence}');
    _loaded[key] = future;
    return future.then((family) {
      if (family == null) {
        _loaded.remove(key);
        _registeredBytes -= key.size;
      }
      return family;
    });
  }

  static Future<String?> _register(Uint8List bytes, String family) async {
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    try {
      await loader.load();
      return family;
    } on Exception {
      return null;
    }
  }
}

class ProductIconThemeScope extends InheritedTheme {
  const ProductIconThemeScope(
      {required this.theme, required super.child, super.key});

  final ProductIconTheme theme;

  static ProductIconTheme of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ProductIconThemeScope>()
          ?.theme ??
      ProductIconTheme.defaults;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      ProductIconThemeScope(theme: theme, child: child);

  @override
  bool updateShouldNotify(ProductIconThemeScope oldWidget) =>
      !identical(theme, oldWidget.theme);
}

class ProductIcon extends StatelessWidget {
  const ProductIcon(this.id, {this.size, this.color, super.key});

  final String id;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final glyph = ProductIconThemeScope.of(context).glyphFor(id);
    if (glyph == null) {
      return Icon(ProductIcons.resolve(id), size: size, color: color);
    }

    final style = IconTheme.of(context);
    final extent = size ?? style.size ?? 24.0;
    final tint = color ?? style.color ?? const Color(0xff000000);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: extent,
        child: Center(
          child: RichText(
            textScaler: TextScaler.noScaling,
            text: TextSpan(
              text: String.fromCharCode(glyph.codePoint),
              style: TextStyle(
                fontFamily: glyph.fontFamily,
                fontWeight: glyph.weight,
                fontStyle: glyph.style,
                fontSize: extent,
                height: 1,
                color: tint.withValues(alpha: tint.a * (style.opacity ?? 1)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

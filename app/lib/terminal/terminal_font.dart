import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../theme/workbench_typography.dart';

/// Resolved once per configuration snapshot. Only these font values cross
/// the auxiliary window boundary. Each host measures its own physical grid.
class TerminalFontSettings {
  TerminalFontSettings._(
      this.families,
      this.size,
      this.spacing,
      this.lineHeight,
      this.normal,
      this.bold,
      this.ligatures,
      this.features,
      this.fallbacks,
      this.wheelZoom);

  final List<String> families;
  final int size, spacing;
  final double lineHeight;
  final FontWeight normal, bold;
  final bool ligatures, wheelZoom;
  final List<FontFeature> features;
  final List<String> fallbacks;

  // Code-OSS TerminalSettingId.FontLigaturesFallbackLigatures. Flutter
  // shapes text via the engine but does not expose a font's GSUB table.
  static const _operators = [
    '<--',
    '<---',
    '<<-',
    '<-',
    '->',
    '->>',
    '-->',
    '--->',
    '<==',
    '<===',
    '<<=',
    '<=',
    '=>',
    '=>>',
    '==>',
    '===>',
    '>=',
    '>>=',
    '<->',
    '<-->',
    '<--->',
    '<---->',
    '<=>',
    '<==>',
    '<===>',
    '<====>',
    '::',
    ':::',
    '<~~',
    '</',
    '</>',
    '/>',
    '~~>',
    '==',
    '!=',
    '/=',
    '~=',
    '<>',
    '===',
    '!==',
    '!===',
    '<:',
    ':=',
    '*=',
    '*+',
    '<*',
    '<*>',
    '*>',
    '<|',
    '<|>',
    '|>',
    '+*',
    '=*',
    '=:',
    ':>',
    '/*',
    '*/',
    '+++',
    '<!--',
    '<!---'
  ];

  // Only shape candidate sequences. Grouping ordinary words would lose
  // integer cell advances whenever spacing or DPR changes.
  late final Map<int, List<String>> _sequences = _indexSequences();

  Map<int, List<String>> _indexSequences() {
    final result = <int, List<String>>{};
    for (final s in {...fallbacks, 'ffi', 'ffl', 'fi', 'fl', 'ff'}) {
      (result[s.codeUnitAt(0)] ??= []).add(s);
    }
    for (final group in result.values) {
      group.sort((a, b) => b.length.compareTo(a.length));
    }
    return result;
  }

  Iterable<String> sequences(int first) => _sequences[first] ?? const [];

  static const _prefix = 'terminal.integrated.';
  static final _feature =
      RegExp(r'''^['"]([a-zA-Z0-9 ]{4})['"](?:\s+(on|off|[0-9]{1,5}))?$''');

  factory TerminalFontSettings.read(Object? Function(String key) read,
      {TargetPlatform? platform}) {
    final target = platform ?? defaultTargetPlatform;
    Object? value(String name) => read('$_prefix$name');
    String text(Object? input) => input is String ? input : '';
    double number(String key, double fallback) {
      final raw = value(key);
      return raw is num && raw.isFinite ? raw.toDouble() : fallback;
    }

    FontWeight weight(String key, FontWeight fallback) {
      final raw = value(key);
      if (raw == 'normal') return FontWeight.normal;
      if (raw == 'bold') return FontWeight.bold;
      final n = raw is num ? raw : int.tryParse(text(raw));
      if (n == null || !n.isFinite || n < 1 || n > 1000) return fallback;
      return FontWeight(n.round());
    }

    final enabled = value('fontLigatures.enabled') == true;
    final features = <FontFeature>[];
    final css = text(value('fontLigatures.featureSettings'));
    if (enabled && css.length <= 1024) {
      for (final entry in css.split(',').take(32)) {
        final match = _feature.firstMatch(entry.trim());
        if (match == null) continue;
        final param = match[2];
        features.add(FontFeature(
            match[1]!, param == 'off' ? 0 : int.tryParse(param ?? '') ?? 1));
      }
    }
    if (features.isEmpty) features.add(FontFeature('calt', enabled ? 1 : 0));
    if (!enabled) features.add(const FontFeature.disable('liga'));
    final raw = value('fontLigatures.fallbackLigatures');
    final fallbacks = <String>{
      if (enabled && raw is! List) ..._operators,
      if (enabled && raw is List)
        for (final str in raw.take(256))
          if (str is String && str.length >= 2 && str.length <= 32) str,
    }.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final height = target == TargetPlatform.linux ? 1.1 : 1.0;
    final lines = number('lineHeight', height);
    return TerminalFontSettings._(
      WorkbenchFonts.terminalFamilies(
          text(value('fontFamily')), text(read('editor.fontFamily')), target),
      number('fontSize', WorkbenchFonts.terminalFontSize(target))
          .clamp(6, 100)
          .floor(),
      number('letterSpacing', 0).clamp(-5, 512).floor(),
      lines <= 0 ? height : lines.clamp(1.0, 32.0).toDouble(),
      weight('fontWeight', FontWeight.normal),
      weight('fontWeightBold', FontWeight.bold),
      enabled,
      List.unmodifiable(features),
      List.unmodifiable(fallbacks),
      value('mouseWheelZoom') == true,
    );
  }

  late final String wire = jsonEncode({
    'families': families,
    'size': size,
    'spacing': spacing,
    'lineHeight': lineHeight,
    'normal': normal.value,
    'bold': bold.value,
    'ligatures': ligatures,
    'wheelZoom': wheelZoom,
    'fallbacks': fallbacks,
    'features': [
      for (final feature in features) [feature.feature, feature.value]
    ],
  });

  factory TerminalFontSettings.decode(String source) {
    final data = jsonDecode(source) as Map<String, dynamic>;
    return TerminalFontSettings._(
        List<String>.unmodifiable(data['families'] as List),
        data['size'] as int,
        data['spacing'] as int,
        data['lineHeight'] as double,
        FontWeight(data['normal'] as int),
        FontWeight(data['bold'] as int),
        data['ligatures'] as bool,
        List.unmodifiable([
          for (final entry in data['features'] as List)
            FontFeature(entry[0] as String, entry[1] as int)
        ]),
        List<String>.unmodifiable(data['fallbacks'] as List),
        data['wheelZoom'] as bool);
  }

  late final style = TextStyle(
      fontFamily: families.first,
      fontFamilyFallback: families.skip(1).toList(),
      fontSize: size.toDouble(),
      fontWeight: normal,
      fontFeatures: features);
}

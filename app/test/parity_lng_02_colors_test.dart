import 'dart:convert';
import 'dart:io';

import 'package:alula_app/workbench/bundled_color_themes.dart';
import 'package:alula_app/workbench/textmate_theme.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Json = Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('resolve bundled colorize themes', () async {
    final referencePath = Platform.environment['ALULA_COLORIZE_REFERENCE'] ??
        'test/fixtures/parity_lng_02_colors.json';
    final input = Platform.environment['ALULA_COLORIZE_RUST_OUTPUT'];
    final output = Platform.environment['ALULA_COLORIZE_ALULA_OUTPUT'];
    expect(input == null, output == null,
        reason: 'Set both collector paths or neither');

    _Json read(String path) =>
        jsonDecode(File(path).readAsStringSync()) as _Json;
    final reference = read(referencePath);
    final data = input == null ? reference : read(input);
    final catalog = await ColorThemeCatalog.read();
    expect(catalog.sourceRef, reference['sourceRef']);
    expect(data['sourceRef'], reference['sourceRef']);
    final themes = await Future.wait([
      for (final id in reference['themes'] as List)
        catalog.loadTheme(id as String).then((theme) => TextMateTheme(
              theme.tokenColors,
            )),
    ]);
    final cases = data['cases'] as _Json;
    for (final MapEntry(key: id, value: value) in cases.entries) {
      if (value == null) continue;
      final sample = value as _Json;
      if (sample.containsKey('error')) continue;
      for (final (stage, variant) in [
        ('original', sample),
        if (sample['edited'] case final _Json edited) ('edited', edited),
      ]) {
        for (final (index, value) in (variant['tokens'] as List).indexed) {
          final token = value as _Json;
          final scopes = (token['scopes'] as List).cast<String>();
          final colors = [
            for (final theme in themes) _style(theme.resolve(scopes).style),
          ];
          if (output == null) {
            expect(colors, token['themes'],
                reason:
                    '$id $stage, token $index, UTF-16 offset ${token['start']}');
          } else {
            token['themes'] = colors;
          }
        }
      }
    }
    if (output != null) {
      data['platform'] = Platform.operatingSystem;
      File(output).writeAsStringSync(jsonEncode(data));
    }
  });
}

List<Object?> _style(TextStyle style) {
  final color = style.color?.toARGB32();
  final alpha = color == null ? null : color >>> 24;
  String hex(int component, int width) =>
      component.toRadixString(16).padLeft(width, '0');
  return [
    if (color == null)
      null
    else
      '#${hex(color & 0xffffff, 6)}${alpha == 255 ? '' : hex(alpha!, 2)}',
    style.fontWeight == null ? null : style.fontWeight == FontWeight.bold,
    style.fontStyle == null ? null : style.fontStyle == FontStyle.italic,
    style.decoration?.contains(TextDecoration.underline),
    style.decoration?.contains(TextDecoration.lineThrough),
  ];
}

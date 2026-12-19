// Guards the workbench font tokens (docs/12-字体规范.md).
//
// Values mirror the pinned Code-OSS reference in Simplified Chinese; the
// Windows CJK faces were measured with CSS.getPlatformFontsForNode
// (docs/diagnostics/2026-12-12-fonts/).
import 'dart:io';

import 'package:alula_app/theme/workbench_typography.dart';
import 'package:alula_app/workbench/editor_presentation.dart';
import 'package:alula_app/workbench/workbench_colors.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UI font stack follows .monaco-workbench:lang(zh-Hans)', () {
    test('Windows uses Segoe UI with Microsoft YaHei for Han glyphs', () {
      expect(WorkbenchFonts.uiFamily(TargetPlatform.windows), 'Segoe UI');
      expect(WorkbenchFonts.uiFallback(TargetPlatform.windows),
          ['Microsoft YaHei']);
    });

    test('macOS uses the system font with PingFang SC', () {
      expect(WorkbenchFonts.uiFamily(TargetPlatform.macOS),
          '.AppleSystemUIFont');
      expect(WorkbenchFonts.uiFallback(TargetPlatform.macOS),
          ['PingFang SC', 'Hiragino Sans GB']);
    });

    test('Linux uses sans-serif then the CSS CJK faces in order', () {
      expect(WorkbenchFonts.uiFamily(TargetPlatform.linux), 'sans-serif');
      expect(WorkbenchFonts.uiFallback(TargetPlatform.linux), [
        'Ubuntu',
        'Droid Sans',
        'Source Han Sans SC',
        'Source Han Sans CN',
        'Source Han Sans',
      ]);
    });
  });

  group('editor defaults follow EDITOR_FONT_DEFAULTS', () {
    test('Windows: Consolas 14/19 with NSimSun for Han glyphs', () {
      const p = TargetPlatform.windows;
      expect(WorkbenchFonts.editorFamily(p), 'Consolas');
      expect(WorkbenchFonts.editorFallback(p), ['Courier New', 'NSimSun']);
      expect(WorkbenchFonts.editorFontSize(p), 14);
      expect(WorkbenchFonts.editorLineHeight(p), 19);
    });

    test('macOS: Menlo 12/18', () {
      const p = TargetPlatform.macOS;
      expect(WorkbenchFonts.editorFamily(p), 'Menlo');
      expect(WorkbenchFonts.editorFallback(p).take(2), ['Monaco', 'Courier New']);
      expect(WorkbenchFonts.editorFontSize(p), 12);
      expect(WorkbenchFonts.editorLineHeight(p), 18);
    });

    test('Linux: Droid Sans Mono, then monospace, 14/19', () {
      const p = TargetPlatform.linux;
      expect(WorkbenchFonts.editorFamily(p), 'Droid Sans Mono');
      expect(WorkbenchFonts.editorFallback(p), ['monospace']);
      expect(WorkbenchFonts.editorLineHeight(p), 19);
    });

    for (final p in [
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    ]) {
      test('workbenchEditorTextStyle uses the tokens on ${p.name}', () {
        final colors = WorkbenchColors.forTheme(null);
        final style = workbenchEditorTextStyle(p, colors);
        expect(style.fontFamily, WorkbenchFonts.editorFamily(p));
        expect(style.fontFamilyFallback, WorkbenchFonts.editorFallback(p));
        expect(style.fontSize, WorkbenchFonts.editorFontSize(p));
        expect(style.fontSize! * style.height!,
            closeTo(WorkbenchFonts.editorLineHeight(p), 1e-9));
        expect(style.leadingDistribution, TextLeadingDistribution.even);
        expect(style.color, colors['editor.foreground'] ?? colors.foreground);
      });

      test('editor tab labels are 13 px UI text on ${p.name}', () {
        final style = workbenchEditorTabLabelStyle(p);
        expect(style.fontFamily, WorkbenchFonts.uiFamily(p));
        expect(style.fontFamilyFallback, WorkbenchFonts.uiFallback(p));
        expect(style.fontSize, 13);
      });
    }
  });

  test('withWorkbenchTypography sets the family and the 13 px body size', () {
    for (final p in [TargetPlatform.windows, TargetPlatform.linux]) {
      final theme = withWorkbenchTypography(
        ThemeData(brightness: Brightness.dark, useMaterial3: true),
        p,
      );
      final body = theme.textTheme.bodyMedium!;
      expect(body.fontSize, WorkbenchFontSizes.base);
      expect(body.fontFamily, WorkbenchFonts.uiFamily(p));
      expect(body.fontFamilyFallback, WorkbenchFonts.uiFallback(p));
      expect(theme.textTheme.labelLarge!.fontFamily, WorkbenchFonts.uiFamily(p));
    }
  });

  test('measured workbench sizes', () {
    expect(WorkbenchFontSizes.base, 13);
    expect(WorkbenchFontSizes.statusBar, 12);
    expect(WorkbenchFontSizes.viewTitle, 12);
    expect(WorkbenchFontSizes.keybinding, 11);
  });

  test('no widget hard-codes a text font family outside the tokens', () {
    // Bundled icon/metric fonts from pubspec.yaml are the only literals allowed.
    const allowed = {'AlulaSeti', 'AlulaCodicon', 'AlulaEditorLineGap'};
    final family = RegExp(r"fontFamily:\s*'([^']+)'");
    final fallback =
        RegExp(r'fontFamilyFallback:\s*(?:const\s*)?\[([^\]]*)\]');
    final constFont = RegExp(r"const\s+\w*[fF]ont\w*\s*=\s*'([^'/]+)'");
    final generic = RegExp(r"'(monospace|sans-serif|serif|system-ui)'");
    final violations = <String>{};
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .where((f) => !f.path
            .replaceAll(r'\', '/')
            .endsWith('lib/theme/workbench_typography.dart'));
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final where = '${file.path}:${i + 1}: ${line.trim()}';
        for (final m in [
          ...family.allMatches(line),
          ...constFont.allMatches(line),
        ]) {
          if (!allowed.contains(m.group(1))) violations.add(where);
        }
        for (final m in fallback.allMatches(line)) {
          if (m.group(1)!.contains("'")) violations.add(where);
        }
        if (generic.hasMatch(line)) violations.add(where);
      }
    }
    expect(violations, isEmpty,
        reason: 'Use WorkbenchFonts / withWorkbenchTypography '
            '(docs/12-字体规范.md) instead of literal font families.');
  });
}

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Workbench font tokens.
///
/// Every value mirrors the pinned Code-OSS reference
/// (`4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e`, 1.145) running in Simplified
/// Chinese (`<html lang="zh-Hans">`). Sources and the runtime measurements are
/// recorded in `docs/12-字体规范.md`; change them there first.
///
/// Do not hard-code font family names (`'monospace'`, `'Consolas'`, …) in
/// widgets. Flutter does not resolve CSS generic families on Windows or macOS,
/// so a bare `'monospace'` silently falls back to a proportional system font.
abstract final class WorkbenchFonts {
  // ---- Workbench UI: `.monaco-workbench.<os>:lang(zh-Hans)` (style.css) ----

  /// Primary UI family.
  ///
  /// * Windows: the CSS stack starts with `Segoe WPC`, which stock Windows
  ///   does not ship; the measured platform font is `Segoe UI`.
  /// * macOS: `.AppleSystemUIFont` is Flutter's name for `-apple-system`.
  /// * Linux: Flutter has no `system-ui` (GTK font) lookup. Its `system-ui`
  ///   resolves to a different face than Chromium's, while `sans-serif`
  ///   matches the reference glyph advances (Issue 26 font probe).
  static String? uiFamily([TargetPlatform? platform]) =>
      switch (platform ?? defaultTargetPlatform) {
        TargetPlatform.windows => 'Segoe UI',
        TargetPlatform.macOS => '.AppleSystemUIFont',
        TargetPlatform.linux => 'sans-serif',
        _ => null,
      };

  /// UI fallbacks, ending with the zh-Hans CJK faces from the CSS stack.
  static List<String>? uiFallback([TargetPlatform? platform]) =>
      switch (platform ?? defaultTargetPlatform) {
        TargetPlatform.windows => const ['Microsoft YaHei'],
        TargetPlatform.macOS => const ['PingFang SC', 'Hiragino Sans GB'],
        TargetPlatform.linux => const [
            'Ubuntu',
            'Droid Sans',
            'Source Han Sans SC',
            'Source Han Sans CN',
            'Source Han Sans',
          ],
        _ => null,
      };

  // ---- Code text outside editors: `--monaco-monospace-font` (style.css) ----

  /// Monospace family for non-editor code text (error details, hovers).
  static String monospaceFamily([TargetPlatform? platform]) =>
      switch (platform ?? defaultTargetPlatform) {
        TargetPlatform.windows => 'Consolas',
        TargetPlatform.macOS => 'SF Mono',
        _ => 'Ubuntu Mono',
      };

  /// Fallbacks for [monospaceFamily], ending with the CJK fixed-pitch face.
  static List<String> monospaceFallback([TargetPlatform? platform]) =>
      switch (platform ?? defaultTargetPlatform) {
        TargetPlatform.windows => const ['Courier New', _windowsCjkMonospace],
        TargetPlatform.macOS => const [
            'Monaco',
            'Menlo',
            'Courier',
            _macCjkMonospace,
          ],
        _ => const [
            'Liberation Mono',
            'DejaVu Sans Mono',
            'Courier New',
            'monospace',
          ],
      };

  // ---- Editor: `EDITOR_FONT_DEFAULTS` (editor/common/config/fontInfo.ts) ----

  /// Default `editor.fontFamily` primary face.
  static String editorFamily([TargetPlatform? platform]) =>
      switch (platform ?? defaultTargetPlatform) {
        TargetPlatform.windows => 'Consolas',
        TargetPlatform.macOS => 'Menlo',
        _ => 'Droid Sans Mono',
      };

  /// Remaining `editor.fontFamily` faces plus the CJK fixed-pitch face that
  /// Chromium picks for the trailing generic `monospace` under zh-Hans.
  static List<String> editorFallback([TargetPlatform? platform]) =>
      switch (platform ?? defaultTargetPlatform) {
        TargetPlatform.windows => const ['Courier New', _windowsCjkMonospace],
        TargetPlatform.macOS => const [
            'Monaco',
            'Courier New',
            _macCjkMonospace,
          ],
        _ => const ['monospace'],
      };

  /// Default `editor.fontSize`.
  static double editorFontSize([TargetPlatform? platform]) =>
      (platform ?? defaultTargetPlatform) == TargetPlatform.macOS ? 12 : 14;

  /// Terminal defaults follow the editor family, but keep their own size.
  static double terminalFontSize([TargetPlatform? platform]) =>
      editorFontSize(platform);

  static List<String> terminalFamilies(String configured, String editor,
      [TargetPlatform? platform]) {
    final target = platform ?? defaultTargetPlatform;
    final defaults = [editorFamily(target), ...editorFallback(target)];
    final names = <String>{};
    final family = configured.trim().isEmpty ? editor : configured;
    if (family.length <= 2048) {
      for (final part in family.split(',').take(16)) {
        var name = part.trim();
        if (name.length >= 2 &&
            (name.startsWith("'") || name.startsWith('"')) &&
            name.endsWith(name[0])) {
          name = name.substring(1, name.length - 1).trim();
        }
        if (name.isEmpty ||
            name.length > 128 ||
            name.contains(RegExp(r'[\x00-\x1f]'))) {
          continue;
        }
        if (name.toLowerCase() == 'monospace') {
          names.addAll(defaults);
        } else {
          names.add(name);
        }
      }
    }
    names.addAll(defaults);
    if (target == TargetPlatform.macOS) names.add('AppleBraille');
    return List.unmodifiable(names);
  }

  /// Default editor line height in logical pixels:
  /// `Math.round(GOLDEN_LINE_HEIGHT_RATIO * fontSize)`.
  static double editorLineHeight([TargetPlatform? platform]) {
    final resolved = platform ?? defaultTargetPlatform;
    final ratio = resolved == TargetPlatform.macOS ? 1.5 : 1.35;
    return (ratio * editorFontSize(resolved)).roundToDouble();
  }

  /// Family-only style for editor content (diff, merge, peek and preview
  /// editors are editors in VS Code and follow `editor.font*`).
  static TextStyle editorText({
    TargetPlatform? platform,
    Color? color,
    bool withLineHeight = true,
  }) {
    final resolved = platform ?? defaultTargetPlatform;
    final size = editorFontSize(resolved);
    return TextStyle(
      fontFamily: editorFamily(resolved),
      fontFamilyFallback: editorFallback(resolved),
      fontSize: size,
      height: withLineHeight ? editorLineHeight(resolved) / size : null,
      leadingDistribution: withLineHeight ? TextLeadingDistribution.even : null,
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
      color: color,
    );
  }

  /// Style for non-editor code text (`--monaco-monospace-font`).
  static TextStyle monospaceText({
    TargetPlatform? platform,
    double fontSize = WorkbenchFontSizes.base,
    Color? color,
  }) =>
      TextStyle(
        fontFamily: monospaceFamily(platform),
        fontFamilyFallback: monospaceFallback(platform),
        fontSize: fontSize,
        color: color,
      );

  /// Measured on the Windows reference: the Consolas stack renders Han
  /// glyphs with NSimSun under zh-Hans (Noto Sans SC/OS fallback under en).
  static const _windowsCjkMonospace = 'NSimSun';

  /// Not measured on a macOS reference yet; see docs/12 known gaps.
  static const _macCjkMonospace = 'PingFang SC';
}

/// Measured workbench font sizes (logical pixels) on the reference.
abstract final class WorkbenchFontSizes {
  /// `.monaco-workbench`: tree rows, tabs, breadcrumbs, menubar, panel tabs,
  /// quick input rows and input boxes.
  static const double base = 13;

  /// `.part.statusbar`.
  static const double statusBar = 12;

  /// Side bar title and pane headers (weight 600).
  static const double viewTitle = 12;

  /// Keybinding chips (`.monaco-keybinding-key`).
  static const double keybinding = 11;
}

/// Applies the workbench UI fonts to a Material theme.
///
/// The default text style (`bodyMedium`) becomes the 13 px workbench size, so
/// unstyled `Text` matches `.monaco-workbench` instead of Material's 14 px.
ThemeData withWorkbenchTypography(ThemeData theme, [TargetPlatform? platform]) {
  final family = WorkbenchFonts.uiFamily(platform);
  final fallback = WorkbenchFonts.uiFallback(platform);
  TextTheme apply(TextTheme base) {
    final themed = base.apply(fontFamily: family, fontFamilyFallback: fallback);
    return themed.copyWith(
      bodyMedium:
          themed.bodyMedium?.copyWith(fontSize: WorkbenchFontSizes.base),
    );
  }

  return theme.copyWith(
    textTheme: apply(theme.textTheme),
    primaryTextTheme: apply(theme.primaryTextTheme),
  );
}

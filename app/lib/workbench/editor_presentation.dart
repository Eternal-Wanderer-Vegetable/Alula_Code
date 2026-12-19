import 'package:material_ui/material_ui.dart';

import '../editor/rust_text_input_field.dart';
import 'workbench_colors.dart';
import '../theme/workbench_typography.dart';

EditorInputColors workbenchEditorInputColors(WorkbenchColors colors) => (
      cursor: colors['editorCursor.foreground'] ?? colors.foreground,
      secondaryCursor: colors['editorMultiCursor.secondary.foreground'] ??
          colors['editorCursor.foreground'] ??
          colors.foreground,
      selection: colors['editor.selectionBackground'] ?? Colors.transparent,
      inactiveSelection:
          colors['editor.inactiveSelectionBackground'] ?? Colors.transparent,
      gutter: colors['editorGutter.background'] ?? colors['editor.background']!,
      lineNumber: colors['editorLineNumber.foreground'] ?? colors.foreground,
      indentGuide:
          colors['editorIndentGuide.background1'] ?? Colors.transparent,
      whitespace: colors['editorWhitespace.foreground'] ?? Colors.transparent,
    );

({Color background, Color foreground, Color? top, Color? bottom})
    workbenchTabColors(
  WorkbenchColors colors, {
  required bool active,
  required bool selected,
  required bool focusedGroup,
}) {
  final state = active
      ? (focusedGroup ? 'active' : 'unfocusedActive')
      : selected
          ? 'selected'
          : (focusedGroup ? 'inactive' : 'unfocusedInactive');
  return (
    background: colors['tab.${state}Background'] ??
        colors['editorGroupHeader.tabsBackground'] ??
        Colors.transparent,
    foreground: colors['tab.${state}Foreground'] ?? colors.foreground,
    top: active || selected ? colors['tab.${state}BorderTop'] : null,
    bottom: active ? colors['tab.${state}Border'] : null,
  );
}

/// Editor tab label: workbench UI font at 13 px on every desktop platform
/// (`editortabscontrol.css`, measured; see docs/12-字体规范.md).
TextStyle workbenchEditorTabLabelStyle(
  TargetPlatform platform, {
  bool auxiliary = false,
}) =>
    TextStyle(
      fontFamily: WorkbenchFonts.uiFamily(platform),
      fontFamilyFallback: WorkbenchFonts.uiFallback(platform),
      fontSize: WorkbenchFontSizes.base,
      fontStyle: FontStyle.normal,
      letterSpacing: 0,
    );

const workbenchEditorDecoration = InputDecoration(
  border: InputBorder.none,
  isCollapsed: true,
  contentPadding: EdgeInsets.only(right: 8),
);

/// Default editor body style (`EDITOR_FONT_DEFAULTS`, docs/12-字体规范.md).
TextStyle workbenchEditorTextStyle(
        TargetPlatform platform, WorkbenchColors colors) =>
    WorkbenchFonts.editorText(
      platform: platform,
      color: colors['editor.foreground'] ?? colors.foreground,
    );

double workbenchEditorGutterWidth(TargetPlatform platform) =>
    platform == TargetPlatform.windows ? 60 : 62;

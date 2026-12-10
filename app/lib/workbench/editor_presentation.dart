import 'package:flutter/material.dart';

import '../editor/rust_text_input_field.dart';
import 'workbench_colors.dart';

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

TextStyle workbenchEditorTabLabelStyle(
  TargetPlatform platform, {
  bool auxiliary = false,
}) =>
    switch (platform) {
      TargetPlatform.windows => const TextStyle(
          fontSize: 13,
          fontStyle: FontStyle.normal,
          letterSpacing: 0,
        ),
      TargetPlatform.linux => const TextStyle(
          fontFamily: 'sans-serif',
          fontSize: 13,
          fontStyle: FontStyle.normal,
          letterSpacing: 0,
        ),
      _ => TextStyle(fontSize: auxiliary ? 13 : 12),
    };

const workbenchEditorDecoration = InputDecoration(
  border: InputBorder.none,
  isCollapsed: true,
  contentPadding: EdgeInsets.only(right: 8),
);

TextStyle workbenchEditorTextStyle(
        TargetPlatform platform, WorkbenchColors colors) =>
    TextStyle(
      fontFamily: switch (platform) {
        TargetPlatform.windows => 'Consolas',
        TargetPlatform.macOS => 'Menlo',
        _ => 'monospace',
      },
      fontSize: 14,
      height: platform == TargetPlatform.macOS ? 1.5 : 19 / 14,
      // The same editor line box is used under both Material themes.
      leadingDistribution: switch (platform) {
        TargetPlatform.windows ||
        TargetPlatform.linux =>
          TextLeadingDistribution.even,
        _ => null,
      },
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
      color: colors['editor.foreground'] ?? colors.foreground,
    );

double workbenchEditorGutterWidth(TargetPlatform platform) =>
    platform == TargetPlatform.windows ? 60 : 62;

import 'package:flutter/material.dart';

const workbenchEditorBackground = Color(0xFF1F1F1F);
const workbenchEditorForeground = Color(0xFFCCCCCC);
const workbenchEditorTabBackground = Color(0xFF181818);
const workbenchEditorTabBorder = Color(0xFF0078D4);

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

TextStyle workbenchEditorTextStyle(TargetPlatform platform) => TextStyle(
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
      color: workbenchEditorForeground,
    );

double workbenchEditorGutterWidth(TargetPlatform platform) =>
    platform == TargetPlatform.windows ? 60 : 62;

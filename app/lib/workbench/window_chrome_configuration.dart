import 'dart:io';

import 'package:flutter/widgets.dart';

import 'explorer_view_rules.dart';
import 'profile_settings.dart';

/// Whether the workbench draws its own title bar or keeps the OS title bar.
enum WorkbenchTitleBarMode { custom, native }

/// Window chrome resolved for the current app launch and target platform.
///
/// The default is VS Code's custom title bar. The native mode is selected at
/// launch because desktop window decorations cannot be swapped safely after
/// the first frame on every supported platform.
@immutable
class WindowChromeConfiguration {
  const WindowChromeConfiguration({
    required this.mode,
    required this.targetPlatform,
    this.argumentOverride,
  });

  static const String titleBarStyleSetting = 'window.titleBarStyle';
  static const String nativeTitleBarArgument = '--native-titlebar';
  static const String customTitleBarArgument = '--custom-titlebar';
  static const double customTitleBarHeight = 35;

  final WorkbenchTitleBarMode mode;
  final TargetPlatform targetPlatform;
  final String? argumentOverride;

  factory WindowChromeConfiguration.forPlatform(TargetPlatform platform) =>
      WindowChromeConfiguration(
        mode: WorkbenchTitleBarMode.custom,
        targetPlatform: platform,
      );

  factory WindowChromeConfiguration.fromArguments(
    List<String> arguments, {
    required TargetPlatform targetPlatform,
    String? userSettingsPath,
    String? defaultSettingsPath,
  }) {
    final override = arguments.contains(customTitleBarArgument)
        ? customTitleBarArgument
        : arguments.contains(nativeTitleBarArgument)
            ? nativeTitleBarArgument
            : null;
    return WindowChromeConfiguration(
      mode: switch (override) {
        customTitleBarArgument => WorkbenchTitleBarMode.custom,
        nativeTitleBarArgument => WorkbenchTitleBarMode.native,
        _ => (userSettingsPath == null
                ? null
                : readMode(userSettingsPath,
                    defaultSettingsPath: defaultSettingsPath)) ??
            WorkbenchTitleBarMode.custom,
      },
      targetPlatform: targetPlatform,
      argumentOverride: override,
    );
  }

  /// Invalid settings do not request a change to a running window.
  static WorkbenchTitleBarMode? configuredMode(Map<String, Object?> settings) =>
      switch (settings[titleBarStyleSetting]) {
        'native' => WorkbenchTitleBarMode.native,
        'custom' => WorkbenchTitleBarMode.custom,
        null when !settings.containsKey(titleBarStyleSetting) =>
          WorkbenchTitleBarMode.custom,
        _ => null,
      };

  static WorkbenchTitleBarMode? readMode(String path,
      {String? defaultSettingsPath}) {
    if (defaultSettingsPath != null && defaultSettingsPath != path) {
      try {
        final defaults = readExplorerConfiguration(defaultSettingsPath);
        if (sharedProfileSettingKeys(defaults).contains(titleBarStyleSetting)) {
          return configuredMode(defaults);
        }
      } on FileSystemException {
        // The default file can be missing or unavailable at startup.
      } on FormatException {
        // Use the active profile until the default file can be parsed.
      }
    }
    try {
      return configuredMode(readExplorerConfiguration(path));
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  bool get isCustom => mode == WorkbenchTitleBarMode.custom;

  double get titleBarHeight => isCustom ? customTitleBarHeight : 0;

  /// A hidden title bar leaves Windows and Linux without caption controls.
  /// macOS keeps its traffic lights.
  bool get usesCustomWindowControls =>
      isCustom &&
      (targetPlatform == TargetPlatform.windows ||
          targetPlatform == TargetPlatform.linux);

  double get captionButtonWidth =>
      targetPlatform == TargetPlatform.windows ? 46 : 32;
}

/// Makes launch-time window chrome available to the workbench title bar.
class WindowChromeConfigurationScope extends InheritedWidget {
  const WindowChromeConfigurationScope({
    super.key,
    required this.configuration,
    required super.child,
  });

  final WindowChromeConfiguration configuration;

  static WindowChromeConfiguration? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<WindowChromeConfigurationScope>()
      ?.configuration;

  @override
  bool updateShouldNotify(WindowChromeConfigurationScope oldWidget) =>
      configuration != oldWidget.configuration;
}

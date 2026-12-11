import '../configuration/configuration_layers.dart';
import 'editor_tab_mode.dart';

/// Window-scoped Zen settings. A missing tab or centering override allows
/// existing session preferences to be restored.
class ZenModeSettings {
  const ZenModeSettings({
    this.fullScreen = true,
    this.centerLayoutOverride,
    this.showTabs,
    this.hideStatusBar = true,
    this.hideActivityBar = true,
    this.hideLineNumbers = true,
    this.restore = true,
    this.silentNotifications = true,
  });

  factory ZenModeSettings.read(ConfigurationLayers layers) {
    final center = layers.inspect('zenMode.centerLayout');
    final tabs = layers.inspect('zenMode.showTabs');
    return ZenModeSettings(
      fullScreen: layers.getValue('zenMode.fullScreen') != false,
      centerLayoutOverride:
          center.source != ConfigurationLayer.defaults && center.value is bool
              ? center.value as bool
              : null,
      showTabs:
          tabs.source == null || tabs.source == ConfigurationLayer.defaults
              ? null
              : EditorTabMode.fromSessionValue(tabs.value),
      hideStatusBar: layers.getValue('zenMode.hideStatusBar') != false,
      hideActivityBar: layers.getValue('zenMode.hideActivityBar') != false,
      hideLineNumbers: layers.getValue('zenMode.hideLineNumbers') != false,
      restore: layers.getValue('zenMode.restore') != false,
      silentNotifications:
          layers.getValue('zenMode.silentNotifications') != false,
    );
  }

  final bool fullScreen;
  final bool? centerLayoutOverride;
  bool get centerLayout => centerLayoutOverride ?? true;
  final EditorTabMode? showTabs;
  final bool hideStatusBar;
  final bool hideActivityBar;
  final bool hideLineNumbers;
  final bool restore;
  final bool silentNotifications;
}

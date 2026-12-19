import 'dart:io';

import 'package:alula_app/workbench/color_theme_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/parity_thm_03_system_color_theme_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final root = Platform.environment['ALULA_THM03_REGISTRY_ROOT'];
  final initial = Platform.environment['ALULA_THM03_INITIAL_BRIGHTNESS'];

  testWidgets('parity-thm-03 Windows native registry startup and updates',
      (tester) async {
    expect(root,
        matches(RegExp(r'^Software\\AlulaParityThemeProbe-[0-9a-f]{32}$')));
    expect(initial, anyOf('light', 'dark'));
    final initialBrightness =
        initial == 'light' ? Brightness.light : Brightness.dark;
    final alternate = initialBrightness == Brightness.light
        ? Brightness.dark
        : Brightness.light;
    final window = SystemThemeTestWindow(tester);
    window.write({
      ...window.themeSettings,
      detectColorSchemeSettingKey: true,
    });
    final bytes = window.settings.readAsBytesSync();

    String theme(Brightness brightness) =>
        brightness == Brightness.light ? 'Quiet Light' : 'Abyss';

    await window.open();
    await window.waitForTheme(theme(initialBrightness));
    expect(WidgetsBinding.instance.platformDispatcher.platformBrightness,
        initialBrightness);
    debugPrint(
        'native startup ${initialBrightness.name}: ${theme(initialBrightness)}');

    Future<void> sendRegistryUpdate(Brightness brightness) async {
      final path = r'HKCU\' +
          root! +
          r'\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize';
      final result = await tester.runAsync(() => Process.run('reg.exe', [
            'add',
            path,
            '/v',
            'AppsUseLightTheme',
            '/t',
            'REG_DWORD',
            '/d',
            brightness == Brightness.light ? '1' : '0',
            '/f',
          ]));
      expect(result!.exitCode, 0, reason: '${result.stderr}');
    }

    for (final brightness in [alternate, initialBrightness]) {
      await sendRegistryUpdate(brightness);
      await window.waitForTheme(theme(brightness));
      expect(WidgetsBinding.instance.platformDispatcher.platformBrightness,
          brightness);
      expect(window.settings.readAsBytesSync(), bytes);
      debugPrint('native update ${brightness.name}: ${theme(brightness)}');
    }

    await window.close();
    await sendRegistryUpdate(alternate);
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
  }, skip: !Platform.isWindows || root == null || initial == null);
}

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const ref = process.argv[2];
if (!ref) throw new Error('Usage: node parity-thm-03-high-contrast-theme.mjs <built pinned checkout>');
const catalog = JSON.parse(readFileSync('app/assets/bundled_color_themes/catalog.json', 'utf8'));
assert.equal(execFileSync('git', ['rev-parse', 'HEAD'], { cwd: ref, encoding: 'utf8' }).trim(),
  catalog.sourceRef);

const readModule = (path) => import(pathToFileURL(resolve(ref, 'out/vs', path)));
const { ThemeSettings } = await readModule('workbench/services/themes/common/workbenchThemeService.js');
const { ThemeConfiguration } = await readModule('workbench/services/themes/common/themeConfiguration.js');
const { default: ts } = await import(pathToFileURL(resolve(ref, 'node_modules/typescript/lib/typescript.js')));

const sourcePath = resolve(ref, 'out/vs/platform/theme/electron-main/themeMainServiceImpl.js');
const source = ts.createSourceFile(sourcePath, readFileSync(sourcePath, 'utf8'),
  ts.ScriptTarget.Latest, true, ts.ScriptKind.JS);
function findColorScheme(node) {
  if (ts.isMethodDeclaration(node) && node.name.getText(source) === 'getColorScheme') return node;
  return ts.forEachChild(node, findColorScheme);
}
const getColorScheme = findColorScheme(source);
assert.ok(getColorScheme);
const hostScheme = new Function(
  'electron', 'isWindows', 'isMacintosh', 'isLinux',
  'return ({' + getColorScheme.getText(source) + '}).getColorScheme()',
);

for (const platform of ['windows', 'macOS', 'linux']) {
  for (const detect of [false, true]) {
    for (const detectContrast of [false, true]) {
      const config = {
        [ThemeSettings.COLOR_THEME]: 'Dark 2026',
        [ThemeSettings.PREFERRED_DARK_THEME]: 'Abyss',
        [ThemeSettings.PREFERRED_LIGHT_THEME]: 'Quiet Light',
        [ThemeSettings.PREFERRED_HC_DARK_THEME]: 'Default High Contrast',
        [ThemeSettings.PREFERRED_HC_LIGHT_THEME]: 'Default High Contrast Light',
        [ThemeSettings.DETECT_COLOR_SCHEME]: detect,
        [ThemeSettings.DETECT_HC]: detectContrast,
      };
      const cases = [
        [true, false, detect ? 'Abyss' : 'Dark 2026'],
        [false, true, detectContrast
          ? (platform === 'linux' ? 'Default High Contrast' : 'Default High Contrast Light')
          : (detect ? (platform === 'linux' ? 'Abyss' : 'Quiet Light') : 'Dark 2026')],
        [true, true, detectContrast ? 'Default High Contrast' : (detect ? 'Abyss' : 'Dark 2026')],
        [false, false, detect ? 'Quiet Light' : 'Dark 2026'],
        [true, false, detect ? 'Abyss' : 'Dark 2026'],
      ];
      const actual = [];
      for (const [dark, contrasting, expected] of cases) {
        const host = hostScheme({ nativeTheme: {
          shouldUseDarkColors: dark,
          shouldUseHighContrastColors: contrasting,
          shouldUseInvertedColorScheme: contrasting && dark,
        }}, platform === 'windows', platform === 'macOS', platform === 'linux');
        const themes = new ThemeConfiguration({ getValue: (key) => config[key] }, host);
        assert.equal(themes.colorTheme, expected);
        actual.push(themes.colorTheme);
      }
      console.log({ platform, detect, detectContrast, themes: actual });
    }
  }
}

assert.deepEqual(hostScheme({ nativeTheme: {
  shouldUseDarkColors: false,
  shouldUseHighContrastColors: false,
  shouldUseInvertedColorScheme: true,
}}, false, true, false), { dark: false, highContrast: true });

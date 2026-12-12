import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const ref = process.argv[2];
if (!ref) throw new Error('Usage: node parity-thm-03-system-color-theme.mjs <built pinned checkout>');
const catalog = JSON.parse(readFileSync('app/assets/bundled_color_themes/catalog.json', 'utf8'));
assert.equal(execFileSync('git', ['rev-parse', 'HEAD'], { cwd: ref, encoding: 'utf8' }).trim(),
  catalog.sourceRef);

const readModule = (path) => import(pathToFileURL(resolve(ref, 'out/vs', path)));
const { ColorScheme } = await readModule('platform/theme/common/theme.js');
const { ThemeSettings } = await readModule('workbench/services/themes/common/workbenchThemeService.js');
const { ThemeConfiguration } = await readModule('workbench/services/themes/common/themeConfiguration.js');
const config = {
  [ThemeSettings.COLOR_THEME]: 'Dark 2026',
  [ThemeSettings.PREFERRED_DARK_THEME]: 'Abyss',
  [ThemeSettings.PREFERRED_LIGHT_THEME]: 'Quiet Light',
};
const configuration = { getValue: (key) => config[key] };
const host = { dark: false, highContrast: false };
const themes = new ThemeConfiguration(configuration, host);
for (const [enabled, dark, key, id] of [
  [false, false, ThemeSettings.COLOR_THEME, 'Dark 2026'],
  [false, true, ThemeSettings.COLOR_THEME, 'Dark 2026'],
  [true, false, ThemeSettings.PREFERRED_LIGHT_THEME, 'Quiet Light'],
  [true, true, ThemeSettings.PREFERRED_DARK_THEME, 'Abyss'],
]) {
  config[ThemeSettings.DETECT_COLOR_SCHEME] = enabled;
  host.dark = dark;
  assert.equal(themes.getColorThemeSettingId(), key);
  assert.equal(themes.colorTheme, id);
  console.log({ enabled, dark, key, id });
}

const { default: ts } = await import(pathToFileURL(resolve(ref, 'node_modules/typescript/lib/typescript.js')));
const sourcePath = resolve(ref, 'out/vs/workbench/contrib/themes/browser/themes.contribution.js');
const source = ts.createSourceFile(sourcePath, readFileSync(sourcePath, 'utf8'),
  ts.ScriptTarget.Latest, true, ts.ScriptKind.JS);
const command = source.statements
  .filter(ts.isExpressionStatement)
  .find((node) => node.getText(source).includes('id: toggleLightDarkThemesCommandId'))
  ?.expression.arguments[0];
assert.ok(command && ts.isClassExpression(command));
const run = command.members.find((node) => ts.isMethodDeclaration(node) && node.name.getText(source) === 'run');
assert.ok(run);

const services = {
  IWorkbenchThemeService: Symbol('theme'),
  IConfigurationService: Symbol('configuration'),
  INotificationService: Symbol('notification'),
  IPreferencesService: Symbol('preferences'),
};
const bindings = {
  ...services, ColorScheme, ThemeSettings, Severity: { Info: 'info' },
  localize: (_key, text, setting) => text.replace('{0}', setting),
};
const toggle = new Function(...Object.keys(bindings), 'return ({' + run.getText(source) + '}).run')(
  ...Object.values(bindings));
const calls = [];
let activeKind = ColorScheme.DARK;
const serviceValues = {
  [services.IWorkbenchThemeService]: {
    getColorTheme: () => ({ type: activeKind }),
    getColorThemes: async () => Object.values(catalog.themes)
      .map((theme) => ({ settingsId: theme.id, id: theme.id })),
    setColorTheme: (...args) => calls.push(['set', ...args]),
  },
  [services.IConfigurationService]: configuration,
  [services.INotificationService]: {
    prompt: (severity, message, actions) => {
      calls.push(['prompt', severity, message.includes(ThemeSettings.DETECT_COLOR_SCHEME)]);
      actions[0].run();
    },
  },
  [services.IPreferencesService]: {
    openUserSettings: ({ query }) => calls.push(['settings', query]),
  },
};
const accessor = { get: (id) => serviceValues[id] };
config[ThemeSettings.DETECT_COLOR_SCHEME] = false;
await toggle(accessor);
activeKind = ColorScheme.LIGHT;
await toggle(accessor);
config[ThemeSettings.DETECT_COLOR_SCHEME] = true;
await toggle(accessor);
assert.deepEqual(calls, [
  ['set', 'Quiet Light', 'auto'],
  ['set', 'Abyss', 'auto'],
  ['prompt', 'info', true],
  ['settings', ThemeSettings.DETECT_COLOR_SCHEME],
]);
console.log(calls);

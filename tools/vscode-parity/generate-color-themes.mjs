import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, readFile, readdir, writeFile } from 'node:fs/promises';
import { dirname, join, posix, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';

const { values: { check, evidence, customizations }, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    check: { type: 'boolean' },
    evidence: { type: 'string' },
    customizations: { type: 'string' },
  },
});
assert.equal(positionals.length, 1,
  'Usage: node tools/vscode-parity/generate-color-themes.mjs <built Code-OSS checkout> [--check] [--evidence <file>] [--customizations <fixture>]');
const [reference] = positionals;
const fixture = customizations ? JSON.parse(await readFile(customizations, 'utf8')) : [];
const root = resolve(reference);
const repo = fileURLToPath(new URL('../../', import.meta.url));
const inventory = JSON.parse(await readFile(join(repo, 'docs/plans/vscode-builtin-manifests.json'), 'utf8'));
const sourceRef = inventory.sourceRef;
const git = (...args) => execFileSync('git', ['-C', root, ...args]);
assert.equal(git('rev-parse', 'HEAD').toString().trim(), sourceRef, 'Use the pinned Code-OSS checkout.');
const source = path => git('show', `${sourceRef}:${path}`);
const load = path => import(pathToFileURL(join(root, 'out', path)));
const [{ parse }, { ThemeSettingDefaults, ExtensionData }, { ColorThemeData }, { URI }] = await Promise.all([
  load('vs/base/common/json.js'),
  load('vs/workbench/services/themes/common/workbenchThemeService.js'),
  load('vs/workbench/services/themes/common/colorThemeData.js'),
  load('vs/base/common/uri.js'),
]);
const [{ Color }, { getColorRegistry }, { WORKBENCH_BACKGROUND }] = await Promise.all([
  load('vs/base/common/color.js'),
  load('vs/platform/theme/common/colorRegistry.js'),
  load('vs/workbench/common/theme.js'),
  load('vs/editor/common/core/editorColorRegistry.js'),
]);
const colorIds = `
foreground descriptionForeground disabledForeground focusBorder contrastBorder contrastActiveBorder
titleBar.activeBackground titleBar.activeForeground titleBar.inactiveBackground titleBar.inactiveForeground titleBar.border
commandCenter.background commandCenter.foreground commandCenter.border commandCenter.activeBackground commandCenter.activeForeground commandCenter.activeBorder commandCenter.inactiveForeground commandCenter.inactiveBorder
activityBar.background activityBar.foreground activityBar.inactiveForeground activityBar.border activityBar.activeBackground activityBar.activeBorder activityBar.activeFocusBorder activityBarBadge.background activityBarBadge.foreground
activityBarTop.background activityBarTop.foreground activityBarTop.inactiveForeground activityBarTop.activeBackground activityBarTop.activeBorder
sideBar.background sideBar.foreground sideBar.border sideBarTitle.background sideBarTitle.foreground sideBarTitle.border sideBarSectionHeader.background sideBarSectionHeader.foreground sideBarSectionHeader.border
panel.background panel.border panelTitle.activeForeground panelTitle.inactiveForeground panelTitle.activeBorder panelTitle.border
statusBar.background statusBar.foreground statusBar.border statusBar.noFolderBackground statusBar.noFolderForeground statusBar.noFolderBorder statusBar.focusBorder statusBarItem.activeBackground statusBarItem.hoverBackground statusBarItem.hoverForeground statusBarItem.focusBorder statusBarItem.prominentForeground statusBarItem.prominentBackground statusBarItem.prominentHoverForeground statusBarItem.prominentHoverBackground
menubar.selectionForeground menubar.selectionBackground menubar.selectionBorder menu.background menu.foreground menu.border menu.selectionBackground menu.selectionForeground menu.selectionBorder menu.separatorBackground
quickInput.background quickInput.foreground quickInputList.focusBackground quickInputList.focusForeground quickInputList.focusIconForeground quickInputList.focusHighlightForeground pickerGroup.foreground pickerGroup.border widget.border widget.shadow
input.background input.foreground input.border input.placeholderForeground inputValidation.infoForeground inputValidation.warningForeground inputValidation.errorForeground
list.activeSelectionBackground list.activeSelectionForeground list.inactiveSelectionBackground list.inactiveSelectionForeground list.hoverBackground list.hoverForeground list.focusBackground list.focusForeground list.focusOutline list.focusAndSelectionOutline list.inactiveFocusOutline list.highlightForeground
toolbar.hoverBackground toolbar.hoverOutline toolbar.activeBackground
editor.background editor.foreground editor.selectionBackground editor.inactiveSelectionBackground editor.linkedEditingBackground editorCursor.foreground editorMultiCursor.secondary.foreground editorGutter.background editorLineNumber.foreground editorIndentGuide.background1 editorWhitespace.foreground
editorGroup.border editorGroup.emptyBackground editorGroup.focusedEmptyBorder editorGroupHeader.tabsBackground editorGroupHeader.tabsBorder editorGroupHeader.noTabsBackground
tab.activeBackground tab.activeForeground tab.inactiveBackground tab.inactiveForeground tab.unfocusedActiveBackground tab.unfocusedActiveForeground tab.unfocusedInactiveBackground tab.unfocusedInactiveForeground tab.selectedBackground tab.selectedForeground tab.selectedBorderTop tab.activeBorderTop tab.unfocusedActiveBorderTop tab.activeBorder tab.unfocusedActiveBorder tab.border
breadcrumb.background breadcrumb.foreground breadcrumb.focusForeground breadcrumb.activeSelectionForeground
icon.foreground minimap.background minimap.foregroundOpacity minimapSlider.background
`.trim().split(/\s+/);
// The pinned linked-editing contribution depends on the browser. Register its
// palette role for this headless generator before resolving packaged themes.
const linkedEditing = Color.fromHex('#ff0000').transparent(0.3);
getColorRegistry().registerColor('editor.linkedEditingBackground', {
  light: linkedEditing,
  dark: linkedEditing,
  hcDark: linkedEditing,
  hcLight: Color.white,
}, 'Linked editing background');
const registered = new Map(getColorRegistry().getColors().map(({ id, defaults }) => [id, defaults]));
const schemes = ['light', 'dark', 'hcDark', 'hcLight'];
const defaultRecipes = new Map();

function recipe(value) {
  if (value == null) return null;
  if (value instanceof Color) {
    const { r, g, b, a } = value.rgba;
    return [(r << 16) | (g << 8) | b, a];
  }
  if (typeof value === 'string') {
    if (value.startsWith('#')) return recipe(Color.fromHex(value));
    registerRecipe(value);
    return value;
  }
  switch (value.op) {
    case 0: return ['lightness', recipe(value.value), -value.factor];
    case 1: return ['lightness', recipe(value.value), value.factor];
    case 2: return ['alpha', recipe(value.value), value.factor];
    case 4: return ['oneOf', value.values.map(recipe)];
    case 6:
      registerRecipe(value.if);
      return ['defined', value.if, recipe(value.then), recipe(value.else)];
    default: throw new Error(`Unsupported pinned color transform: ${value.op}`);
  }
}

function registerRecipe(id) {
  assert.ok(registered.has(id), `Unknown color ID: ${id}`);
  if (defaultRecipes.has(id)) return;
  defaultRecipes.set(id, null);
  const defaults = registered.get(id);
  const byScheme = defaults && typeof defaults === 'object'
    && 'light' in defaults && 'dark' in defaults;
  defaultRecipes.set(id, schemes.map(scheme => recipe(byScheme ? defaults[scheme] : defaults)));
}

for (const id of colorIds) registerRecipe(id);
const workbenchExplicitColors = new Map();
const workbenchThemeSchemes = new Map();
const workbenchColors = new Map();
const workbenchBackgrounds = new Map();
const argb = color => {
  if (!color) return 'null';
  const rgba = Color.Format.CSS.formatHexA(color).slice(1);
  return '0x' + rgba.slice(6) + rgba.slice(0, 6);
};

const decode = (bytes, path) => {
  const errors = [];
  const document = parse(bytes.toString('utf8'), errors);
  assert.equal(errors.length, 0, `Invalid JSONC in ${path}`);
  assert.ok(document && typeof document === 'object' && !Array.isArray(document), path);
  return document;
};

const entries = [];
const resources = new Map();
const files = new Map();
const snapshots = [];
const ids = new Set();
for (const manifest of inventory.manifests) {
  if (!manifest.contributionPoints.includes('themes')) continue;
  const folder = posix.dirname(manifest.path).slice('extensions/'.length);
  const pkg = decode(source(manifest.path), manifest.path);
  const nlsPath = `extensions/${folder}/package.nls.json`;
  const nls = decode(source(nlsPath), nlsPath);
  const extension = ExtensionData.fromName(pkg.publisher, pkg.name, true);
  assert.equal(extension.extensionId, manifest.id);

  for (const item of pkg.contributes.themes) {
    const key = /^%(.+)%$/.exec(item.label)?.[1];
    const label = key ? nls[key] : item.label;
    assert.ok(typeof label === 'string' && label.length > 0, item.path);
    const path = posix.normalize(posix.join(folder, item.path));
    assert.ok(path.startsWith(folder + '/') && posix.extname(path) === '.json', path);
    const theme = ColorThemeData.fromExtensionTheme(
      { ...item, label },
      URI.file(join(root, 'extensions', path)),
      extension,
    );
    assert.ok(!ids.has(theme.settingsId), `Duplicate theme ID: ${theme.settingsId}`);
    ids.add(theme.settingsId);
    entries.push({ id: theme.settingsId, runtimeId: theme.id, label: theme.label, uiTheme: theme.themeTypeSelector, path });

    const paths = [];
    await theme.ensureLoaded({
      readExtensionResource: async (location) => {
        const resource = posix.relative(
          URI.file(join(root, 'extensions')).path,
          location.path,
        );
        assert.ok(resource.startsWith(folder + '/') && posix.extname(resource) === '.json', resource);
        if (!resources.has(resource)) resources.set(resource, source(`extensions/${resource}`));
        paths.push(resource);
        return resources.get(resource).toString('utf8');
      },
    });
    workbenchColors.set(theme.settingsId, colorIds.map(id => argb(theme.getColor(id))));
    workbenchThemeSchemes.set(theme.settingsId, schemes.indexOf(theme.type));
    workbenchExplicitColors.set(theme.settingsId, [...defaultRecipes.keys()].flatMap(id => {
      const color = theme.getColor(id, false);
      return color ? [[id, recipe(color)]] : [];
    }));
    workbenchBackgrounds.set(theme.settingsId, argb(WORKBENCH_BACKGROUND(theme)));
    if (evidence) {
      let snapshot;
      theme.toStorage({ store: (_, value) => snapshot = JSON.parse(value) });
      snapshots.push({
        id: theme.settingsId,
        paths,
        colors: snapshot.colorMap,
        tokenColors: theme.themeTokenColors,
        semanticTokenColors: snapshot.semanticTokenRules.map(({ _selector, _style }) => ({
          selector: _selector,
          foreground: _style._foreground,
          bold: _style._bold,
          underline: _style._underline,
          strikethrough: _style._strikethrough,
          italic: _style._italic,
        })),
        semanticHighlighting: theme.semanticHighlighting,
      });
    }
    for (const scenario of fixture) {
      if (!Object.hasOwn(scenario.themes, theme.settingsId)) continue;
      theme.setCustomColors(scenario.rules);
      const values = scenario.ids.map(id => {
        assert.ok(defaultRecipes.has(id), id);
        const color = argb(theme.getColor(id));
        return color === 'null' ? null : Number(color);
      });
      if (check) {
        assert.deepEqual(values, scenario.themes[theme.settingsId],
          `${scenario.name} / ${theme.settingsId}`);
      } else {
        scenario.themes[theme.settingsId] = values;
      }
      theme.setCustomColors({});
    }
  }
}

const defaults = {
  vs: ThemeSettingDefaults.COLOR_THEME_LIGHT,
  'vs-dark': ThemeSettingDefaults.COLOR_THEME_DARK,
  'hc-black': ThemeSettingDefaults.COLOR_THEME_HC_DARK,
  'hc-light': ThemeSettingDefaults.COLOR_THEME_HC_LIGHT,
};
for (const [kind, id] of Object.entries(defaults)) {
  assert.ok(entries.some(entry => entry.uiTheme === kind && entry.id === id), id);
}
const catalog = { sourceRef, defaults, themes: entries };
const json = value => Buffer.from(JSON.stringify(value, null, 2) + '\n');
files.set('catalog.json', json(catalog));
files.set('LICENSE.txt', source('LICENSE.txt'));
for (const [path, bytes] of resources) {
  const asset = path.replaceAll('/', '--');
  assert.ok(!files.has(asset), `Duplicate asset path: ${asset}`);
  files.set(asset, bytes);
}

const target = join(repo, 'app/assets/bundled_color_themes');
// Positional rows share a single key list. Missing optional borders and
// backgrounds remain null, including the high contrast selection fills.
const palette = Buffer.from([
  '// Generated by tools/vscode-parity/generate-color-themes.mjs.',
  '// Source: ' + sourceRef,
  '',
  'const defaultWorkbenchColorTheme = ' + JSON.stringify(defaults['vs-dark']) + ';',
  '',
  'const workbenchColorIds = <String>[',
  ...colorIds.map(id => '  ' + JSON.stringify(id) + ','),
  '];',
  '',
  'const workbenchBackgroundValues = <String, int>{',
  ...[...workbenchBackgrounds].map(([id, value]) => '  ' + JSON.stringify(id) + ': ' + value + ','),
  '};',
  '',
  'const workbenchColorValues = <String, List<int?>>{',
  ...[...workbenchColors].flatMap(([id, values]) => [
    '  ' + JSON.stringify(id) + ': [',
    ...values.map(value => '    ' + value + ','),
    '  ],',
  ]),
  '};',
  '',
].join('\n').replaceAll('"', "'"));
const palettePath = join(repo, 'app/lib/workbench/workbench_color_values.g.dart');
const dartLiteral = value => JSON.stringify(value).replaceAll('"', "'");
const recipes = Buffer.from([
  '// Generated by tools/vscode-parity/generate-color-themes.mjs.',
  '// Source: ' + sourceRef,
  '',
  'const workbenchThemeSchemes = <String, int>{',
  ...[...workbenchThemeSchemes].map(([id, scheme]) => {
    assert.ok(scheme >= 0, id);
    return `  ${dartLiteral(id)}: ${scheme},`;
  }),
  '};',
  '',
  'const workbenchColorRecipes = <String, List<Object?>>{',
  ...[...defaultRecipes].map(([id, values]) => `  ${dartLiteral(id)}: ${dartLiteral(values)},`),
  '};',
  '',
  'const workbenchExplicitColors = <String, Map<String, List<num>>>{',
  ...[...workbenchExplicitColors].flatMap(([id, values]) => [
    `  ${dartLiteral(id)}: {`,
    ...values.map(([colorId, color]) => `    ${dartLiteral(colorId)}: ${dartLiteral(color)},`),
    '  },',
  ]),
  '};',
  '',
].join('\n'));
const recipesPath = join(repo, 'app/lib/workbench/workbench_color_recipes.g.dart');
if (check) {
  assert.equal((await readFile(palettePath, 'utf8')).replaceAll('\r\n', '\n'), palette.toString('utf8'));
  assert.equal((await readFile(recipesPath, 'utf8')).replaceAll('\r\n', '\n'), recipes.toString('utf8'));
  assert.deepEqual((await readdir(target)).sort(), [...files.keys()].sort());
  for (const [path, bytes] of files) {
    assert.ok((await readFile(join(target, path))).equals(bytes), `Asset differs: ${path}`);
  }
} else {
  await writeFile(palettePath, palette);
  await writeFile(recipesPath, recipes);
  await mkdir(target, { recursive: true });
  for (const [path, bytes] of files) await writeFile(join(target, path), bytes);
}
if (evidence) {
  const path = resolve(evidence);
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, json({ ...catalog, snapshots }));
}
for (const scenario of fixture) {
  for (const theme of Object.keys(scenario.themes)) assert.ok(ids.has(theme), theme);
}
if (customizations && !check) await writeFile(customizations, json(fixture));
if (customizations) console.log(`${fixture.length} customization scenarios matched the pinned loader`);
console.log(`${entries.length} pinned themes, ${resources.size} theme assets, ${check ? 'verified' : 'generated'}`);

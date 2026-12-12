import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { join, posix, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const [reference, option] = process.argv.slice(2);
assert.ok(reference && (option === undefined || option === '--check'),
  'Usage: node tools/vscode-parity/generate-file-icon-themes.mjs <built Code-OSS checkout> [--check]');
const root = resolve(reference);
const repo = new URL('../../', import.meta.url);
const inventory = JSON.parse(await readFile(
  new URL('docs/plans/vscode-builtin-manifests.json', repo), 'utf8'));
const { sourceRef } = inventory;
const git = (...args) => execFileSync('git', ['-C', root, ...args], { encoding: 'utf8' });
assert.equal(git('rev-parse', 'HEAD').trim(), sourceRef);
const source = path => git('show', `${sourceRef}:${path}`);
const load = path => import(pathToFileURL(join(root, 'out', path)));
const [{ FileIconThemeLoader }, { URI }, { getIconClasses }, { parse }, { FileKind }] =
  await Promise.all([
    load('vs/workbench/services/themes/browser/fileIconThemeData.js'),
    load('vs/base/common/uri.js'),
    load('vs/editor/common/services/getIconClasses.js'),
    load('vs/base/common/json.js'),
    load('vs/platform/files/common/files.js'),
  ]);

// CSS identifiers remain valid in Node without a browser global. Use an
// escape spelling that can be read unambiguously by the fixture evaluator.
globalThis.CSS = {
  escape: value => Array.from(value, character =>
    /[A-Za-z_-]/.test(character)
      ? character
      : '\\' + character.codePointAt(0).toString(16) + ' ').join(''),
};
const directory = 'app/assets/bundled_file_icons/';
const released = new Map();
const entries = [];
const cases = [];
const folderCases = [];
const folderPaths = ['outer/Shared', 'outer/another', 'other/Shared'];
const manifests = inventory.manifests.filter(entry =>
  entry.contributionPoints.includes('iconThemes'));
const fileCases = [
  ['file.unknown', 'plaintext'],
  ['src/MAIN.rs', 'rust'],
  ['docs/Readme.MD', 'dart'],
  ['.gitignore', 'json'],
  ['app.spec.tsx', 'dart'],
  ['theme.d.ts', 'javascript'],
  ['custom.unknown', 'jsonc'],
  ['no-suffix', 'dart'],
  ['dart', 'plaintext'],
  ['docker/Dockerfile', 'shellscript'],
  ['tsconfig.json', 'jsonc'],
];
const appearances = ['', 'vs', 'hc-black', 'hc-light'];

function decodeCss(value) {
  return value.replace(/\\([0-9a-f]{1,6}) ?/gi,
    (_, code) => String.fromCodePoint(parseInt(code, 16)));
}

function result(css, fileName, language, appearance, { kind = FileKind.FILE, expanded = false } = {}) {
  const classes = getIconClasses(
    { getModel: () => ({ getLanguageId: () => language }) },
    { guessLanguageIdByFilepathOrFirstLine: () => language },
    URI.file('/workspace/' + fileName),
    kind,
  );
  const baseClass = classes[0];
  classes.push('show-file-icons', appearance);
  if (expanded) classes.push('monaco-tl-twistie', 'collapsible', 'monaco-tl-contents');
  const escaped = new Set(classes.map(value => CSS.escape(value)));
  let style = null;
  let specificity = -1;
  for (const rule of css.split('\n')) {
    const brace = rule.indexOf(' { ');
    if (brace < 0) continue;
    const declarations = rule.slice(brace + 3);
    if (!declarations.includes('content:')) continue;
    for (const selector of rule.slice(0, brace).split(', ')) {
      if (!selector.endsWith('.' + baseClass + '::before')) continue;
      const expansionRule = selector.includes(':not(.collapsed)');
      if (expansionRule && !expanded) continue;
      const qualified = selector.replace(':not(.collapsed)', '');
      const required = [...qualified.matchAll(/\.((?:\\[0-9a-f]+ |[A-Za-z_-])+)/g)]
        .map(match => match[1]);
      const ruleScore = required.length + Number(expansionRule);
      if (ruleScore >= specificity && required.every(name => escaped.has(name))) {
        specificity = ruleScore;
        style = declarations;
      }
    }
  }
  if (style === null) return null;
  const image = /url\('([^']+)'\)/.exec(style);
  if (image) {
    const path = new URL(decodeCss(image[1])).pathname;
    return ['image', posix.basename(path), style.includes('mask:')];
  }
  const glyph = /content: '([^']+)'/.exec(style);
  assert.ok(glyph, style);
  const color = /color: (#[\da-f]+);/i.exec(style)?.[1] ?? null;
  return ['glyph', decodeCss(glyph[1]).codePointAt(0), color];
}

async function pinnedCss(id, path, get = source) {
  const loader = new FileIconThemeLoader(
    { readExtensionResource: async () => get(path) },
    { getRegisteredLanguageIds: () => [] },
  );
  return loader.load({ id, location: URI.file(join(root, path)) });
}

function recordFolders(id, css) {
  for (const appearance of appearances) {
    for (const path of folderPaths) {
      for (const kind of [FileKind.FOLDER, FileKind.ROOT_FOLDER]) {
        for (const expanded of [false, true]) {
          folderCases.push([id, appearance, path, kind === FileKind.ROOT_FOLDER, expanded,
            result(css, path, 'plaintext', appearance, { kind, expanded })]);
        }
      }
    }
  }
}

for (const manifest of manifests) {
  const parent = posix.dirname(manifest.path);
  const packageJson = parse(source(manifest.path));
  assert.equal(packageJson.license, 'MIT', manifest.path);
  const labels = parse(source(parent + '/package.nls.json'));
  for (const iconTheme of packageJson.contributes.iconThemes) {
    const path = posix.join(parent, iconTheme.path);
    const id = iconTheme.id;
    const label = labels[/^%(.+)%$/.exec(iconTheme.label)?.[1]] ?? iconTheme.label;
    const raw = source(path);
    const document = parse(raw);
    const stem = directory + id + '/';
    const asset = id === 'vs-seti'
      ? 'assets/seti/vs-seti-icon-theme.json'
      : stem.slice(4) + posix.basename(path);
    entries.push({ id, label, asset, source: path });

    if (id === 'vs-seti') {
      const vendored = JSON.parse(await readFile(new URL('app/' + asset, repo), 'utf8'));
      const { fonts, ...upstream } = document;
      const { fonts: converted, ...local } = vendored;
      assert.equal(fonts[0].src[0].format, 'woff');
      assert.equal(converted[0].src[0].path, './seti.ttf');
      assert.deepEqual(local, upstream, 'Retain the pinned Seti associations and glyphs');
    } else {
      released.set('app/' + asset, raw);
      for (const definition of Object.values(document.iconDefinitions)) {
        if (!definition.iconPath) continue;
        const relative = posix.normalize(definition.iconPath);
        assert.ok(relative.startsWith('images/') && relative.endsWith('.svg'), relative);
        released.set(stem + relative, source(posix.join(posix.dirname(path), relative)));
      }
    }

    const css = await pinnedCss(id, path);
    recordFolders(id, css);
    for (const appearance of appearances) {
      for (const [file, language] of fileCases) {
        cases.push([id, appearance, file, language, result(css, file, language, appearance)]);
      }
    }
  }
}

const synthetic = {
  iconDefinitions: {
    regular: { fontCharacter: '\\e001', fontColor: '#112233' },
    compound: { fontCharacter: '\\e002', fontColor: '#445566' },
    qualified: { fontCharacter: '\\e003', fontColor: '#778899' },
    language: { fontCharacter: '\\e004', fontColor: '#aabbcc' },
  },
  file: 'missing',
  fileNames: { 'name.test.txt': 'missing', 'src/qualified.txt': 'qualified' },
  fileExtensions: { txt: 'regular', 'test.txt': 'compound', 'src/txt': 'qualified' },
  languageIds: { json: 'language' },
  light: { languageIds: { dart: 'language' }, fileExtensions: { txt: 'missing' } },
};
const syntheticCss = await pinnedCss('prototype', 'icons/test.json', () => JSON.stringify(synthetic));
for (const appearance of appearances) {
  for (const [file, language] of [
    ['name.test.txt', 'json'], ['src/qualified.txt', 'dart'], ['src/a.txt', 'jsonc'],
    ['doc.txt', 'dart'], ['doc', 'jsonc'], ['none.unknown', 'plaintext'],
  ]) {
    cases.push(['prototype', appearance, file, language, result(syntheticCss, file, language, appearance)]);
  }
}

const folderPrototype = {
  iconDefinitions: synthetic.iconDefinitions,
  folder: 'regular',
  folderExpanded: 'compound',
  rootFolder: 'qualified',
  rootFolderExpanded: 'language',
  folderNames: { shared: 'compound', 'outer/shared': 'qualified' },
  folderNamesExpanded: { 'outer/shared': 'regular' },
  rootFolderNames: { shared: 'regular' },
  rootFolderNamesExpanded: { shared: 'qualified' },
  light: {
    folder: 'language',
    rootFolder: '',
    folderNames: { shared: 'regular' },
    rootFolderNamesExpanded: { shared: 'regular' },
  },
  highContrast: { rootFolder: 'missing', folderNames: { shared: 'missing' } },
};
recordFolders('prototype', await pinnedCss(
  'folder-prototype', 'icons/folder.json', () => JSON.stringify(folderPrototype)));

entries.sort((a, b) => a.id.localeCompare(b.id, 'en'));
assert.deepEqual(entries.map(entry => entry.id), ['vs-minimal', 'vs-seti', 'vscode-modern-icons']);
released.set(directory + 'LICENSE-CODE-OSS.txt', source('LICENSE.txt'));
released.set(directory + 'catalog.json', JSON.stringify({
  sourceRef, defaultId: 'vs-seti', themes: entries,
}, null, 2) + '\n');
released.set('app/test/fixtures/file_icon_themes.json',
  JSON.stringify({ sourceRef, synthetic }, null, 2).slice(0, -2)
  + ',\n  "cases": [\n' + cases.map(row => '    ' + JSON.stringify(row)).join(',\n')
  + '\n  ]\n}\n');

released.set('app/test/fixtures/folder_icon_themes.json',
  JSON.stringify({ sourceRef, synthetic: folderPrototype }, null, 2).slice(0, -2)
  + ',\n  "cases": [\n' + folderCases.map(row => '    ' + JSON.stringify(row)).join(',\n')
  + '\n  ]\n}\n');

for (const [name, contents] of released) {
  const dest = new URL(name, repo);
  if (option === '--check') {
    const text = await readFile(dest, 'utf8');
    assert.ok(text.replaceAll('\r\n', '\n') === contents.replaceAll('\r\n', '\n'), name);
  } else {
    await mkdir(fileURLToPath(new URL('.', dest)), { recursive: true });
    await writeFile(dest, contents);
  }
}
console.log(`${entries.length} icon themes, ${released.size - 4} theme resources, ${cases.length} file and ${folderCases.length} folder CSS cases.`);

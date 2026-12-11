import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const sourceRef = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const fontSource = 'src/vs/base/browser/ui/codicons/codicon/codicon.ttf';
const root = fileURLToPath(new URL('../..', import.meta.url));
const fixturePath = path.join(root, 'app/test/fixtures/product_icons.json');
const dartPath = path.join(root, 'app/lib/workbench/product_icons.g.dart');
const fontPath = path.join(root, 'app/assets/outline_symbols/codicon.ttf');
const [referencePath, ...options] = process.argv.slice(2);
const check = options.includes('--check');
const captureIndex = options.indexOf('--capture');
const capturePath = captureIndex < 0 ? null : options[captureIndex + 1];
if (!referencePath || (captureIndex >= 0 && (!capturePath || check))) {
  throw new Error('Usage: node tools/vscode-parity/generate-product-icons.mjs <built-reference> [--check | --capture <renderer-json>]');
}
const reference = path.resolve(referencePath);

function codePoint(definition) {
  if (definition.font || !/^\\[0-9a-f]+$/i.test(definition.fontCharacter)) {
    throw new Error(`Unexpected default font definition: ${JSON.stringify(definition)}`);
  }
  return Number.parseInt(definition.fontCharacter.slice(1), 16);
}

function readDefinition(definition) {
  return typeof definition.id === 'string' ? definition.id : codePoint(definition);
}

// The pinned TrueType font includes a Windows UCS-4 cmap. Its sorted format 12
// groups contain the full Unicode-to-glyph mapping, including the PUA range.
function glyphCoverage(font) {
  const tableCount = font.readUInt16BE(4);
  for (let table = 0; table < tableCount; table++) {
    const entry = 12 + table * 16;
    if (font.toString('ascii', entry, entry + 4) !== 'cmap') continue;
    const cmap = font.readUInt32BE(entry + 8);
    const subtableCount = font.readUInt16BE(cmap + 2);
    for (let subtable = 0; subtable < subtableCount; subtable++) {
      const encoding = cmap + 4 + subtable * 8;
      if (font.readUInt16BE(encoding) !== 3 || font.readUInt16BE(encoding + 2) !== 10) continue;
      const offset = cmap + font.readUInt32BE(encoding + 4);
      if (font.readUInt16BE(offset) !== 12) throw new Error('Expected a format 12 cmap');
      const groupCount = font.readUInt32BE(offset + 12);
      const ranges = Array.from({ length: groupCount }, (_, index) => {
        const group = offset + 16 + index * 12;
        return {
          start: font.readUInt32BE(group),
          end: font.readUInt32BE(group + 4),
          firstGlyph: font.readUInt32BE(group + 8),
        };
      });
      return (point) => ranges.some(({ start, end, firstGlyph }) =>
        start <= point && point <= end && firstGlyph + point - start !== 0);
    }
  }
  throw new Error('Pinned font does not have a Windows UCS-4 cmap');
}

function resolve(registry, id) {
  const visited = new Set();
  let current = id;
  while (true) {
    if (visited.has(current)) throw new Error(`Cyclic icon alias: ${id}`);
    visited.add(current);
    const entry = registry.get(current);
    if (typeof entry !== 'string') return entry;
    current = entry;
  }
}

function dartString(value) {
  return JSON.stringify(value).replaceAll('$', '\\$');
}

async function output(filename, expected) {
  if (check) {
    const current = await readFile(filename);
    const matches = Buffer.isBuffer(expected)
      ? current.equals(expected)
      : current.toString('utf8').replaceAll('\r\n', '\n') === expected;
    if (!matches) throw new Error(`Generated product icon file differs: ${filename}`);
  } else {
    await writeFile(filename, expected);
  }
}

const font = await readFile(path.join(reference, fontSource));
const fontSha256 = createHash('sha256').update(font).digest('hex');
const hasGlyph = glyphCoverage(font);
const fixture = capturePath
  ? {
      sourceRef,
      fontSha256,
      registrations: JSON.parse(await readFile(capturePath, 'utf8')).icons
        .map(([id, definition]) => [id, readDefinition(definition)])
        .sort(([left], [right]) => left < right ? -1 : left > right ? 1 : 0),
    }
  : JSON.parse(await readFile(fixturePath, 'utf8'));

if (fixture.sourceRef !== sourceRef || fixture.fontSha256 !== fontSha256) {
  throw new Error('Registry fixture and pinned font version do not match');
}

const registry = new Map(fixture.registrations);
if (registry.size !== fixture.registrations.length) throw new Error('Duplicate icon ID');
const { getIconRegistry } = await import(pathToFileURL(
  path.join(reference, 'out/vs/platform/theme/common/iconRegistry.js'),
).href);
for (const { id, defaults } of getIconRegistry().getIcons()) {
  if (registry.get(id) !== readDefinition(defaults)) {
    throw new Error(`Workbench capture differs from pinned base registry: ${id}`);
  }
}

// The base implementation flattens aliases while registering Codicons.
// Preserve the explicitly named aliases in those two source modules too.
for (const file of ['codiconsLibrary.ts', 'codicons.ts']) {
  const source = await readFile(path.join(reference, 'src/vs/base/common', file), 'utf8');
  for (const [, id, target] of source.matchAll(/register\('([\w-]+)',\s*'([\w-]+)'\)/g)) {
    if (!registry.has(id) || resolve(registry, id) !== resolve(registry, target)) {
      throw new Error(`Pinned Codicon alias differs from the live registry: ${id} -> ${target}`);
    }
    registry.set(id, target);
  }
}

const hex = (value) => `0x${value.toString(16)}`;
const fallbackPoint = resolve(registry, 'error');
if (!hasGlyph(fallbackPoint)) throw new Error('Missing default fallback glyph');
const missing = [];
for (const id of registry.keys()) {
  const point = resolve(registry, id);
  if (point === undefined || !hasGlyph(point)) missing.push(id);
}

const lines = [
  '// Generated by tools/vscode-parity/generate-product-icons.mjs.',
  `// Code OSS ${sourceRef}`,
  "part of 'product_icons.dart';",
  '',
  `const _fallbackProductIcon = IconData(${hex(fallbackPoint)}, fontFamily: ProductIcons.fontFamily);`,
  'const _productIconDefaults = <String, Object?>{',
];
for (const [id, definition] of registry) {
  let value;
  if (id === 'error') {
    value = '_fallbackProductIcon';
  } else if (typeof definition === 'string') {
    value = dartString(definition);
  } else if (hasGlyph(definition)) {
    value = `IconData(${hex(definition)}, fontFamily: ProductIcons.fontFamily)`;
  } else {
    value = 'null';
  }
  lines.push(`  ${dartString(id)}: ${value},`);
}
lines.push('};', '');

if (capturePath) {
  const { sourceRef: ref, fontSha256: hash, registrations } = fixture;
  const rows = registrations.map((row) => `    ${JSON.stringify(row)}`).join(',\n');
  await writeFile(fixturePath, `{\n  "sourceRef": "${ref}",\n  "fontSha256": "${hash}",\n  "registrations": [\n${rows}\n  ]\n}\n`);
}
await output(dartPath, lines.join('\n'));
await output(fontPath, font);
console.log(JSON.stringify({
  registrations: registry.size,
  aliases: [...registry.values()].filter((entry) => typeof entry === 'string').length,
  distinctAvailableGlyphs: new Set([...registry.keys()].map((id) => resolve(registry, id)).filter(hasGlyph)).size,
  missing,
  fallback: hex(fallbackPoint),
  fontSha256,
}, null, 2));

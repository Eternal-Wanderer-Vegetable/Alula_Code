import assert from 'node:assert/strict';
import { mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { executeEmmet } from './emmet_engine.mjs';

async function at(sourceWithCaret, language, mode = 'expand', settings = {}) {
  const offset = sourceWithCaret.indexOf('|');
  assert.notEqual(offset, -1);
  const source = sourceWithCaret.slice(0, offset) + sourceWithCaret.slice(offset + 1);
  return executeEmmet({
    mode, source, language, settings,
    selections: [{ start: offset, end: offset }],
  });
}

test('expands markup, React, stylesheets and mapped language identifiers', async () => {
  const html = await at('\ufeff<!-- 😀 -->\r\nul>li*2|', 'html');
  assert.deepEqual(html, [{
    start: 14, end: 21, template: '<ul>\n\t<li>${1}</li>\n\t<li>${0}</li>\n</ul>',
  }]);
  const jsx = await at('img|', 'typescriptreact');
  assert.match(jsx[0].template, /^<img [^>]+ \/>/);
  const css = await at('.box { m10|\n}', 'css');
  assert.equal(css[0].template, 'margin: 10px;');
  const mapped = await at('nav>ul|', 'plaintext', 'expand', {
    includeLanguages: { plaintext: 'html' },
  });
  assert.match(mapped[0].template, /^<nav>/);
  assert.deepEqual(await at('nav>ul|', 'plaintext'), []);
  assert.deepEqual(await at('div>p|', 'html', 'expand', { excludeLanguages: ['html'] }), []);
});

test('lists native snippet candidates and suppresses unsupported locations', async () => {
  const candidates = await at('ul>li|', 'html', 'complete');
  assert(candidates.some(item => item.label === 'ul>li' &&
    item.textEdit.newText.includes('${')));
  assert.deepEqual(await at('ul>li|', 'html', 'complete', {
    showExpandedAbbreviation: 'never',
  }), []);
  assert.deepEqual(await at('div|', 'plaintext', 'complete', {
    includeLanguages: { plaintext: 'html' },
    showExpandedAbbreviation: 'inMarkupAndStylesheetFilesOnly',
  }), []);
  assert.deepEqual(await at('<div class="ul>li|"></div>', 'html', 'complete'), []);
  assert.deepEqual(await at('/* m10| */', 'css', 'complete'), []);
  assert.deepEqual(await at('ul>>|', 'html'), []);
});

test('expands independent UTF-16 ranges and preserves profile and snippet variables', async () => {
  const result = await executeEmmet({
    mode: 'expand', source: 'div\r\nimg', language: 'html', settings: {
      syntaxProfiles: { html: { selfClosingStyle: 'xml' } },
    },
    selections: [{ start: 3, end: 3 }, { start: 8, end: 8 }],
  });
  assert.deepEqual(result.map(({ start, end }) => [start, end]), [[0, 3], [5, 8]]);
  assert.match(result[1].template, /\/>$/);
  const folder = await mkdtemp(join(tmpdir(), 'alula-emmet-'));
  try {
    await writeFile(join(folder, 'snippets.json'), JSON.stringify({
      html: { snippets: { greeting: '<p>Hello</p>' } },
    }));
    const custom = await at('greeting|', 'html', 'expand', { extensionsPath: [folder] });
    assert.equal(custom[0].template, '<p>Hello</p>');
    const expanded = await at('!|', 'html', 'expand', { variables: { lang: 'zh-CN' } });
    assert.match(expanded[0].template, /lang="zh-CN"/);
    const reset = await at('greeting|', 'html');
    assert.doesNotMatch(reset[0].template, /Hello/);
  } finally {
    await rm(folder, { recursive: true });
  }
});


test('preserves the same CSS range in partial and full parsing', async () => {
  const input = '.before { color: red; }\n'.repeat(1001) + '.active { m10|\n}\n';
  const full = await at(input, 'css', 'expand', { optimizeStylesheetParsing: false });
  const partial = await at(input, 'css', 'expand', { optimizeStylesheetParsing: true });
  assert.equal(full[0].template, 'margin: 10px;');
  assert.deepEqual(partial, full);
});

test('filters JavaScript member lookalikes from suggestions', async () => {
  const settings = { includeLanguages: { javascript: 'javascriptreact' }, showExpandedAbbreviation: 'always' };
  assert.deepEqual(await at('const value = 1;\nvalue.length|', 'javascript', 'complete', settings), []);
  const expanded = await at('const value = 1;\nul>li|', 'javascript', 'complete', settings);
  assert(expanded.some(item => item.label === 'ul>li'));
});

import assert from 'node:assert/strict';
import { readFile, writeFile } from 'node:fs/promises';
import { posix } from 'node:path';

import { caseId, readColorizeCatalog } from './compare-textmate-colorize.mjs';

export async function generateColorize({
  samplesPath, outputPath, sourceRef, source, Registry, parseRawGrammar, onigLib,
  themes, themeResult,
}) {
  const [catalog, samples, inventory] = await Promise.all([
    readColorizeCatalog(),
    readFile(samplesPath, 'utf8').then(JSON.parse),
    readFile(new URL('../../docs/plans/vscode-builtin-manifests.json', import.meta.url), 'utf8')
      .then(JSON.parse),
  ]);
  assert.equal(catalog.sourceRef, sourceRef);
  const declarations = [...catalog.grammars].sort((a, b) => a.registrationIndex - b.registrationIndex);
  const byId = new Map(declarations.map(entry => [caseId(entry), entry]));
  const upstream = new Map(inventory.manifests.flatMap(({ path, grammars }) =>
    (grammars ?? []).map((grammar, declarationIndex) => [
      caseId({ manifestPath: path, declarationIndex }),
      { grammar, sourcePath: posix.join(posix.dirname(path), grammar.path) },
    ])));
  assert.equal(byId.size, declarations.length);
  assert.deepEqual([...byId.keys()].sort(), [...upstream.keys()].sort(), 'Pinned grammar declarations');
  for (const [id, entry] of byId) {
    const { grammar, sourcePath } = upstream.get(id);
    assert.equal(entry.sourcePath, sourcePath, id);
    assert.equal(entry.scopeName, grammar.scopeName, id);
    assert.equal(entry.language, grammar.language ?? null, id);
    assert.deepEqual(entry.injectTo, grammar.injectTo ?? [], id);
    assert.deepEqual(entry.embeddedLanguages, grammar.embeddedLanguages ?? {}, id);
  }
  const knownLanguages = new Set(inventory.manifests.flatMap(({ languages }) =>
    (languages ?? []).map(({ id }) => id)));
  const rawGrammars = new Map();
  const cases = Object.fromEntries([...byId.keys()].map(id => [id, null]));
  assert.ok(Object.keys(samples.cases).length, 'Select at least one declaration to sample');
  for (const [id, { file, host, requiredLanguage, requiredScopes = [], editedFile }]
      of Object.entries(samples.cases)) {
    const declaration = byId.get(id);
    const root = byId.get(host ?? id);
    assert.ok(declaration && root, `Unknown declaration or host: ${id}`);
    if (host) {
      const injects = declaration.injectTo.some(scope =>
        root.scopeName === scope || root.scopeName.startsWith(scope + '.'));
      const includes = root.includes.some(include => include.split('#')[0] === declaration.scopeName);
      assert.ok(root !== declaration && (injects || includes),
        `${host} does not include or receive an injection from ${id}`);

    } else {
      assert.deepEqual(declaration.injectTo, [], `Select an injection host for ${id}`);
    }
    assert.ok(Object.hasOwn(samples.sources, file), `Missing source ${file} for ${id}`);
    const text = samples.sources[file];
    assert.equal(typeof text, 'string', file);
    const tokens = await tokenize(root, text);
    assert.ok(tokens.length, `Empty token stream for ${id}`);
    if (host) {
      const withoutContribution = await tokenize(root, text, declaration);
      assert.notDeepEqual(tokens, withoutContribution, `The sample did not exercise ${id}`);
    }
    if (requiredLanguage) {
      assert.ok(tokens.some(token => token.language === requiredLanguage),
        `No ${requiredLanguage} token for ${id}`);
    }
    for (const scope of requiredScopes) {
      assert.ok(tokens.some(token => token.scopes.includes(scope)), `No ${scope} token for ${id}`);
    }
    const sample = { root: caseId(root), source: text, tokens };
    if (editedFile !== undefined) {
      const edited = samples.sources[editedFile];
      assert.equal(typeof edited, 'string', editedFile);
      assert.notEqual(edited, text, id);
      sample.edited = { source: edited, tokens: await tokenize(root, edited) };
    }
    cases[id] = sample;
  }
  const header = JSON.stringify({ sourceRef, themes: themes.map(theme => theme.settingsId) }, null, 2);
  const rows = Object.entries(cases).map(([id, sample]) => {
    const key = JSON.stringify(id);
    if (!sample) return `    ${key}: null`;
    const edited = sample.edited ? [
      '      ],',
      '      "edited": {',
      `        "source": ${JSON.stringify(sample.edited.source)},`,
      '        "tokens": [',
      sample.edited.tokens.map(token => `          ${JSON.stringify(token)}`).join(',\n'),
      '        ]',
      '      }',
    ] : ['      ]'];
    return [
      `    ${key}: {`,
      `      "root": ${JSON.stringify(sample.root)},`,
      `      "source": ${JSON.stringify(sample.source)},`,
      '      "tokens": [',
      sample.tokens.map(token => `        ${JSON.stringify(token)}`).join(',\n'),
      ...edited,
      '    }',
    ].join('\n');
  });
  await writeFile(outputPath, `${header.slice(0, -2)},\n  "cases": {\n${rows.join(',\n')}\n  }\n}\n`);

  async function tokenize(root, text, excluded = null) {
    const scope = root.scopeName;
    const language = root.language ?? scope;
    const languages = [null, language, ...[...knownLanguages].filter(id => id !== language)];
    const embedded = { ...root.embeddedLanguages };
    for (const entry of declarations.filter(entry => entry !== excluded && entry.injectTo.includes(scope))) {
      Object.assign(embedded, entry.embeddedLanguages);
    }
    const byScope = new Map(declarations.filter(entry => entry !== excluded)
      .map(entry => [entry.scopeName, entry]));
    byScope.set(scope, root);
    const registry = new Registry({
      onigLib,
      loadGrammar: async name => {
        const entry = byScope.get(name);
        if (!entry) return null;
        const path = entry.sourcePath;
        if (!rawGrammars.has(path)) rawGrammars.set(path, source(path));
        return parseRawGrammar(rawGrammars.get(path), path);
      },
      getInjections: name => name.split('.').flatMap((_, index, segments) => {
        const prefix = segments.slice(0, index + 1).join('.');
        return declarations.filter(entry => entry !== excluded && entry.injectTo.includes(prefix))
          .map(entry => entry.scopeName);
      }),
    });
    try {
      const grammar = await registry.loadGrammarWithConfiguration(scope, 1, {
        embeddedLanguages: Object.fromEntries(Object.entries(embedded)
          .filter(([, id]) => knownLanguages.has(id))
          .map(([selector, id]) => [selector, languages.indexOf(id)])),
      });
      assert.ok(grammar, scope);
      const tokens = [];
      let offset = 0;
      let state;
      let encodedState;
      for (const raw of text.match(/[^\n]*\n|[^\n]+$/g) ?? []) {
        const line = raw.replace(/\r?\n$/, '');
        const scoped = grammar.tokenizeLine(line, state);
        const encoded = grammar.tokenizeLine2(line, encodedState);
        assert.equal(scoped.stoppedEarly || encoded.stoppedEarly, false, scope);
        state = scoped.ruleStack;
        encodedState = encoded.ruleStack;
        let binary = 0;
        for (const { startIndex, endIndex, scopes } of scoped.tokens) {
          const end = Math.min(endIndex, line.length);
          if (startIndex >= end) continue;
          while (encoded.tokens[binary + 2] <= startIndex) binary += 2;
          const languageId = encoded.tokens[binary + 1] & 255;
          const tokenLanguage = languages[languageId];
          assert.ok(tokenLanguage, `Unknown encoded language ${languageId} in ${scope}`);
          tokens.push({ start: offset + startIndex, end: offset + end, scopes,
            language: tokenLanguage, themes: themes.map(theme => themeResult(theme, scopes)) });
        }
        offset += raw.length;
      }
      return tokens;
    } finally {
      registry.dispose();
    }
  }
}

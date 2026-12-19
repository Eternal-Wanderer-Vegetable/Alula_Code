// Keep #470 and #562 as the historical denominator. Each repair promotes only the
// specified fields to the pinned upstream expectation. All other checks stay exact.
import assert from 'node:assert/strict';

const repairs = {
  html: {
    // #568
    definitionProvider: ['definition', 'definitionTargets'],
    referencesProvider: ['references', 'referencesTargets'],
    signatureHelpProvider: ['signatureHelp', 'signatures'],
    // #569
    documentHighlightProvider: ['documentHighlight'],
    // #570
    renameProvider: ['rename'],
    // #571
    documentSymbolProvider: ['documentSymbol'],
    // #572
    foldingRangeProvider: ['foldingRange'],
    // #573
    selectionRangeProvider: ['selectionRange'],
  },
  css: {
    // #574
    codeActionProvider: ['codeAction', 'fixes', 'withoutMarker', 'test.scss:codeAction', 'test.less:codeAction'],
    documentHighlightProvider: ['documentHighlight'],
    documentSymbolProvider: ['documentSymbol'],
    foldingRangeProvider: ['foldingRange'],
    selectionRangeProvider: ['selectionRange'],
  },
  json: {
    // #575
    colorProvider: ['documentColor', 'jsoncColor'],
    documentLinkProvider: ['documentLink', 'jsoncLink'],
    // A forced snippets didOpen exercises the server independently of host routing.
    // #576 additionally enables the existing JSON formatter for snippets.
    documentSymbolProvider: ['documentSymbol', 'snippets', 'snippetsFormat'],
    foldingRangeProvider: ['foldingRange'],
    selectionRangeProvider: ['selectionRange'],
  },
  markdown: {
    // #579
    workspaceSymbolProvider: ['workspaceSymbol', 'symbols'],
    // #578
    hoverProvider: ['hover', 'textHover'],
    // #577
    codeActionProvider: ['codeAction', 'kinds', 'organizeEdits'],
    foldingRangeProvider: ['foldingRange'],
    selectionRangeProvider: ['selectionRange'],
  },
};

export function repairedCapabilities(baseline) {
  const snapshot = structuredClone(baseline);
  for (const [kind, providers] of Object.entries(repairs)) {
    const keys = snapshot.results[kind];
    for (const provider of Object.keys(providers)) {
      assert.ok(keys.upstreamOnly.includes(provider), 'Not an upstream-only provider: ' + provider);
      keys.upstreamOnly = keys.upstreamOnly.filter(key => key !== provider);
      keys.shared.push(provider);
    }
    keys.shared.sort();
  }
  return snapshot;
}

export function repairedBehavior(baseline) {
  const snapshot = structuredClone(baseline);
  for (const [kind, providers] of Object.entries(repairs)) {
    const { upstream, alula } = snapshot.results[kind];
    for (const key of Object.values(providers).flat()) {
      assert.ok(Object.hasOwn(upstream, key), 'Missing upstream sample: ' + key);
      alula[key] = upstream[key];
    }
  }
  return snapshot;
}

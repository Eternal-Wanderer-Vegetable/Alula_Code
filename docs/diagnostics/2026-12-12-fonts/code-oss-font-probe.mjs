// CDP font probe for the pinned Code-OSS reference (4bda7217).
// Usage: node probe.mjs <repoRoot> <workDir> <outJson>
// Launches the dev build with default editor font settings, opens a fixture with
// CJK + Latin text, then reads CSS.getPlatformFontsForNode for key workbench
// nodes under html[lang=en] and html[lang=zh-Hans] (what setupNLS sets for zh-cn).
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import net from 'node:net';

const [repo, work, outFile] = process.argv.slice(2);
const exe = join(repo, '.build', 'electron', 'Code - OSS.exe');
rmSync(work, { recursive: true, force: true });
const profile = join(work, 'profile');
const ws = join(work, 'ws');
mkdirSync(join(profile, 'User'), { recursive: true });
mkdirSync(join(work, 'ext'), { recursive: true });
mkdirSync(ws, { recursive: true });
writeFileSync(join(profile, 'User', 'settings.json'), JSON.stringify({
  'workbench.colorTheme': 'Dark Modern',
  'workbench.startupEditor': 'none',
  'window.zoomLevel': 0,
  'window.restoreWindows': 'none',
  'telemetry.telemetryLevel': 'off',
  'chat.disableAIFeatures': true,
  'security.workspace.trust.enabled': false,
  'workbench.secondarySideBar.defaultVisibility': 'hidden',
}));
const fixtureName = '示例文件 sample.txt';
writeFileSync(join(ws, fixtureName),
  '// 中文注释：字体对照 sample\nlet 变量 = "你好，世界";\nASCII only line 0123\n');

const port = await new Promise(r => { const s = net.createServer().listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => r(p)); }); });
const child = spawn(exe, [repo, ws, join(ws, fixtureName),
  `--user-data-dir=${profile}`, `--extensions-dir=${join(work, 'ext')}`,
  `--remote-debugging-port=${port}`, '--force-device-scale-factor=1', '--locale=en',
  '--disable-workspace-trust', '--skip-release-notes', '--disable-updates', '--new-window'],
  { env: { ...process.env, VSCODE_DEV: '1', VSCODE_CLI: '1', NODE_ENV: 'development' }, stdio: 'ignore' });

const sleep = ms => new Promise(r => setTimeout(r, ms));
let target;
for (let i = 0; i < 120 && !target; i++) {
  await sleep(1000);
  try {
    const list = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
    target = list.find(t => t.type === 'page' && /workbench/.test(t.url));
  } catch { }
}
if (!target) { child.kill(); throw new Error('no workbench target'); }

const sock = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((res, rej) => { sock.onopen = res; sock.onerror = rej; });
let seq = 0; const pending = new Map();
sock.onmessage = ({ data }) => { const m = JSON.parse(data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); } };
const send = (method, params = {}) => new Promise((res, rej) => { const id = ++seq; pending.set(id, m => m.error ? rej(new Error(`${method}: ${m.error.message}`)) : res(m.result)); sock.send(JSON.stringify({ id, method, params })); });
const evaluate = async expr => (await send('Runtime.evaluate', { expression: expr, returnByValue: true, awaitPromise: true })).result.value;

await send('DOM.enable'); await send('CSS.enable');
const ready = `!!document.querySelector('.monaco-editor .view-lines .view-line') && !!document.querySelector('.explorer-folders-view .monaco-list-row .label-name')`;
for (let i = 0; i < 90 && !(await evaluate(ready)); i++) await sleep(1000);

const probes = {
  editorLineCjk: `[...document.querySelectorAll('.monaco-editor .view-lines .view-line')].find(e => e.textContent.includes('你好'))`,
  editorLineCommentCjk: `[...document.querySelectorAll('.monaco-editor .view-lines .view-line')].find(e => e.textContent.includes('中文注释'))`,
  editorLineAscii: `[...document.querySelectorAll('.monaco-editor .view-lines .view-line')].find(e => e.textContent.includes('ASCII only'))`,
  explorerRowCjk: `[...document.querySelectorAll('.explorer-folders-view .monaco-list-row .label-name')].find(e => e.textContent.includes('示例'))`,
  tabLabelCjk: `[...document.querySelectorAll('.tabs-container .tab .label-name')].find(e => e.textContent.includes('示例'))`,
  breadcrumbCjk: `[...document.querySelectorAll('.breadcrumbs-control .monaco-icon-label .label-name, .breadcrumbs-control .monaco-icon-name-container')].find(e => e.textContent.includes('示例'))`,
  statusBarItem: `document.querySelector('.part.statusbar .statusbar-item a')`,
  sidebarTitle: `document.querySelector('.part.sidebar .title-label h2')`,
  paneHeader: `document.querySelector('.part.sidebar .pane-header .title')`,
  activityBadgeOrTitle: `document.querySelector('.part.titlebar .window-title, .part.titlebar .command-center .search-label')`,
  menubarItem: `document.querySelector('.part.titlebar .menubar .menubar-menu-title')`,
  statusBarText: `[...document.querySelectorAll('.part.statusbar .statusbar-item a')].find(e => /[A-Za-z0-9]/.test(e.textContent))`,
  lineNumber: `document.querySelector('.monaco-editor .margin .line-numbers')`,
  explorerRow: `document.querySelector('.explorer-folders-view .monaco-list-row')`,
  tabDescriptionOrLabel: `document.querySelector('.tabs-container .tab .label-name')`,
  panelTab: `document.querySelector('.part.panel .composite-bar .action-label, .part.panel .title-label h2')`,
  panelBody: `document.querySelector('.part.panel .pane-body, .part.panel .content')`,
  terminalOrOutput: `document.querySelector('.part.panel .xterm-rows, .part.panel .monaco-editor .view-lines')`,
  quickInputBox: `document.querySelector('.quick-input-widget .quick-input-box input')`,
  quickInputRow: `document.querySelector('.quick-input-widget .monaco-list-row .label-name')`,
  quickInputDescription: `document.querySelector('.quick-input-widget .monaco-list-row .label-description')`,
  quickInputKeybinding: `document.querySelector('.quick-input-widget .monaco-keybinding-key')`,
};
const openUi = async () => {
  const key = async (k, code, mods) => { for (const type of ['rawKeyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type, key: k, code, windowsVirtualKeyCode: k.toUpperCase().charCodeAt(0), modifiers: mods }); };
  await key('j', 'KeyJ', 2); await sleep(1500); // Ctrl+J: panel
  if (process.env.PROBE_MENU) {
    await evaluate(`(() => { const b = document.querySelector('.part.titlebar .menubar .menubar-menu-button'); const r = b.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()`).then(async ([x, y]) => {
      for (const type of ['mousePressed', 'mouseReleased']) await send('Input.dispatchMouseEvent', { type, x, y, button: 'left', clickCount: 1 });
    });
    await sleep(1500);
    return;
  }
  await key('p', 'KeyP', 2 | 8); await sleep(1500); // Ctrl+Shift+P: command palette
};
probes.menuItem = `document.querySelector('.monaco-menu .action-menu-item .action-label')`;
probes.menuKeybinding = `document.querySelector('.monaco-menu .action-menu-item .keybinding')`;

async function nodeIdFor(expr) {
  const { result } = await send('Runtime.evaluate', { expression: `(${expr}) || null` });
  if (!result.objectId) return null;
  await send('DOM.getDocument', { depth: -1 });
  const { nodeId } = await send('DOM.requestNode', { objectId: result.objectId });
  return { nodeId, objectId: result.objectId };
}

await send('Page.bringToFront').catch(() => { });
await evaluate(`document.querySelector('.monaco-editor textarea')?.focus()`);
await openUi();
const out = { referenceCommit: '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e', probedAt: new Date().toISOString(), langs: {} };
for (const lang of ['en', 'zh-Hans']) {
  await evaluate(`document.documentElement.setAttribute('lang', ${JSON.stringify(lang)}); new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)))`);
  await sleep(500);
  const entry = {};
  for (const [key, expr] of Object.entries(probes)) {
    const ids = await nodeIdFor(expr);
    if (!ids) { entry[key] = null; continue; }
    const style = await evaluate(`(() => { const e = (${expr}); const s = getComputedStyle(e); return { text: e.textContent.slice(0, 60), fontFamily: s.fontFamily, fontSize: s.fontSize, fontWeight: s.fontWeight, lineHeight: s.lineHeight }; })()`);
    let fonts = [];
    try { fonts = (await send('CSS.getPlatformFontsForNode', { nodeId: ids.nodeId })).fonts; } catch (e) { fonts = [{ error: String(e) }]; }
    // Text often lives in descendant spans: aggregate platform fonts over the subtree.
    const desc = await send('DOM.describeNode', { nodeId: ids.nodeId, depth: -1 });
    const all = [];
    const walk = async n => { if (n.nodeType === 1 && n.nodeId) { try { all.push(...(await send('CSS.getPlatformFontsForNode', { nodeId: n.nodeId })).fonts); } catch { } } for (const c of n.children ?? []) await walk(c); };
    await send('DOM.requestChildNodes', { nodeId: ids.nodeId, depth: -1 }); await sleep(100);
    const tree = await send('DOM.describeNode', { nodeId: ids.nodeId, depth: -1 });
    void desc;
    // describeNode children carry backendNodeIds; resolve them to nodeIds.
    const backendIds = []; const collect = n => { if (n.nodeType === 1) backendIds.push(n.backendNodeId); for (const c of n.children ?? []) collect(c); }; collect(tree.node);
    const { nodeIds } = await send('DOM.pushNodesByBackendIdsToFrontend', { backendNodeIds: backendIds });
    for (const id of nodeIds) { if (id) { try { all.push(...(await send('CSS.getPlatformFontsForNode', { nodeId: id })).fonts); } catch { } } }
    const merged = {}; for (const f of all) { const k = `${f.familyName}|${f.postScriptName ?? ''}|${f.isCustomFont}`; merged[k] = (merged[k] ?? 0) + f.glyphCount; }
    entry[key] = { ...style, nodeFonts: fonts, subtreeFonts: Object.entries(merged).map(([k, glyphCount]) => { const [familyName, postScriptName, custom] = k.split('|'); return { familyName, postScriptName, isCustomFont: custom === 'true', glyphCount }; }) };
  }
  entry.workbenchRoot = await evaluate(`(() => { const s = getComputedStyle(document.querySelector('.monaco-workbench')); return { fontFamily: s.fontFamily, fontSize: s.fontSize, monospace: s.getPropertyValue('--monaco-monospace-font').trim(), classes: document.querySelector('.monaco-workbench').className }; })()`);
  entry.editorConfig = await evaluate(`(() => { const e = document.querySelector('.monaco-editor .view-lines'); const s = getComputedStyle(e); return { fontFamily: s.fontFamily, fontSize: s.fontSize, lineHeight: s.lineHeight, letterSpacing: s.letterSpacing }; })()`);
  out.langs[lang] = entry;
}
out.userAgent = await evaluate('navigator.userAgent');
writeFileSync(outFile, JSON.stringify(out, null, 2));
sock.close();
child.kill();
spawn('taskkill', ['/PID', String(child.pid), '/T', '/F'], { stdio: 'ignore' });
console.log('wrote', outFile);

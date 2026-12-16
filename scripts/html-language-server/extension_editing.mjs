import { readFileSync } from 'node:fs';
import { open, realpath } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { findNodeAtLocation, getLocation, parseTree, visit } from 'jsonc-parser';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { validateWhenClauses } from './extension_when.generated.mjs';

const maxText = 512 * 1024;
const maxIssues = 256;
let catalog;
function registry() {
  return catalog ??= JSON.parse(readFileSync(new URL('./extension_schema_data.json', import.meta.url)));
}

export function extensionAssociations() {
  return registry().associations;
}

export function extensionSchema(uri) {
  if (uri.startsWith('vscode://schemas/') && Object.hasOwn(registry().schemas, uri)) {
    return JSON.stringify(registry().schemas[uri]);
  }
}

function range(doc, start, end) {
  return { start: doc.positionAt(start), end: doc.positionAt(end) };
}

function nodeRange(doc, node, trim = 0) {
  return range(doc, node.offset + trim, node.offset + node.length - trim);
}

function readJson(doc) {
  if (doc.languageId !== 'json' || doc.getText().length > maxText) return;
  return parseTree(doc.getText());
}

function manifest(doc) {
  if (doc.uri.endsWith('/package.json')) return readJson(doc);
}

export function extensionCompletions(doc, position, result) {
  if (!doc.uri.endsWith('/package.json') || doc.languageId !== 'json' || doc.getText().length > maxText) {
    return result;
  }
  const caret = doc.offsetAt(position);
  const location = getLocation(doc.getText(), caret);
  if (location.path[1] !== 'configurationDefaults') return result;
  const node = location.previousNode;
  const inside = node && node.offset <= caret && caret <= node.offset + node.length;
  const start = inside ? node.offset : caret;
  const end = inside ? node.offset + node.length : caret;
  const extra = [];
  if (location.path.length === 2) {
    const skip = doc.getText()[start] === '"' ? 1 : 0;
    extra.push({
      label: 'Language specific editor settings', kind: 12, insertTextFormat: 2,
      documentation: 'Override editor settings for language',
      textEdit: { range: range(doc, start + skip, end),
        newText: '"[${1:language}]": {\n\t"$0"\n}'.slice(skip) },
    });
  } else if (location.path.length === 3 && inside && node.type === 'property' &&
      typeof node.value === 'string' && node.value.startsWith('[') && caret >= start + 2) {
    for (const label of registry().languages) {
      extra.push({ label, kind: 12, textEdit: { range: range(doc, start + 2, end), newText: label + ']"' } });
    }
  }
  if (!extra.length) return result;
  return { isIncomplete: false, ...result, items: [...extra, ...(result?.items ?? [])] };
}

function children(node, ...keys) {
  const target = findNodeAtLocation(node, keys);
  return target?.type === 'array' ? target.children : [];
}

function implicitEvents(tree) {
  // onTaskType is generated upstream, but isn't on the redundant-warning list.
  const events = new Set();
  const contributes = findNodeAtLocation(tree, ['contributes']);
  if (!contributes) return events;
  function collect(items, prefix, key, predicate = () => true) {
    for (const item of items) {
      const id = findNodeAtLocation(item, [key]);
      if (id?.type === 'string' && predicate(item)) events.add(prefix + ':' + id.value);
    }
  }
  collect(children(contributes, 'commands'), 'onCommand', 'command');
  collect(children(contributes, 'languages'), 'onLanguage', 'id',
    item => findNodeAtLocation(item, ['configuration'])?.type === 'string');
  collect(children(contributes, 'authentication'), 'onAuthenticationRequest', 'id');
  collect(children(contributes, 'customEditors'), 'onCustomEditor', 'viewType');
  collect(children(contributes, 'walkthroughs'), 'onWalkthrough', 'id');
  collect(children(contributes, 'notebookRenderer'), 'onRenderer', 'id');
  collect(children(contributes, 'terminal', 'profiles'), 'onTerminalProfile', 'id');
  collect(children(contributes, 'terminal', 'quickFixes'), 'onTerminalQuickFixRequest', 'id');
  for (const container of findNodeAtLocation(contributes, ['views'])?.children ?? []) {
    if (container.type === 'property' && container.children[1]?.type === 'array') {
      collect(container.children[1].children, 'onView', 'id');
    }
  }
  return events;
}

function extensionInfo(tree) {
  if (!tree) return;
  const engine = findNodeAtLocation(tree, ['engines', 'vscode']);
  if (engine?.type !== 'string') return;
  const version = /^(?:\^|>=)?(\d+|x)\.(\d+|x)\.(?:\d+|x)(?:-.*)?$/.exec(engine.value.trim());
  return {
    automatic: !!version && (+version[1] > 1 || (+version[1] === 1 && +version[2] >= 75)),
    https: /^https:\/\//i.test(findNodeAtLocation(tree, ['repository', 'url'])?.value),
  };
}

function problem(range, message, severity = 2, code) {
  return { range, message, severity, source: 'extension-editing', code };
}

function imageIssues(doc, info, source, span, context) {
  const issues = [];
  const protocol = /^[\w+.-]+:/.exec(source)?.[0].toLowerCase();
  if (protocol === 'data:') issues.push(problem(span, 'Data URLs are not a valid image source.'));
  else if (protocol && protocol !== 'https:') issues.push(problem(span, 'Images must use the HTTPS protocol.'));
  else if (!protocol && !info.https && context !== 'icon') {
    issues.push(problem(span, 'Relative ' + context + ' URLs require an HTTPS repository in package.json.'));
  }
  try {
    const uri = new URL(source, doc.uri);
    if (/\.svg$/i.test(uri.pathname) && !registry().badgeProviders.includes(uri.host.toLowerCase()) &&
        !registry().badgePatterns.some(pattern => new RegExp(pattern).test(uri.href))) {
      issues.push(problem(span, 'SVGs are not a valid image source.'));
    }
  } catch { /* Invalid URLs have no SVG host to check. */ }
  return issues;
}

function lintExpressions(doc, tree, issues) {
  function check(node, key) {
    if (!node || issues.length >= maxIssues) return;
    if (node.type === 'property' && node.children[0].value === key && node.children[1]?.type === 'string') {
      const clause = node.children[1];
      if (clause.value.length > 4096) return;
      const offsets = [];
      const end = clause.offset + clause.length - 1;
      for (let i = clause.offset + 1; i < end; i++) {
        offsets.push(i);
        if (doc.getText()[i] === '\\') i += doc.getText()[i + 1] === 'u' ? 5 : 1;
      }
      for (const error of validateWhenClauses([clause.value])[0]) {
        const span = range(doc, offsets[error.offset] ?? end, offsets[error.offset + error.length] ?? end);
        issues.push(problem(span, 'Error parsing the when-clause:\n\n' + error.errorMessage, 1, 'when'));
      }
    }
    for (const child of node.children ?? []) check(child, key);
  }
  for (const section of ['menus', 'views', 'viewsWelcome', 'keybindings', 'commands']) {
    check(findNodeAtLocation(tree, ['contributes', section]), section === 'commands' ? 'enablement' : 'when');
  }
}

export function extensionDiagnostics(doc) {
  const tree = manifest(doc);
  const info = extensionInfo(tree);
  if (!info) return [];
  const issues = [];
  function image(node, context) {
    if (node?.type === 'string' && issues.length < maxIssues) {
      issues.push(...imageIssues(doc, info, node.value, nodeRange(doc, node, 1), context));
    }
  }
  image(findNodeAtLocation(tree, ['icon']), 'icon');
  for (const badge of children(tree, 'badges')) image(findNodeAtLocation(badge, ['url']), 'badge');
  const id = ['publisher','name'].map(key => findNodeAtLocation(tree, [key])?.value).join('.');
  const allowed = registry().proposals[id];
  for (const item of children(tree, 'enabledApiProposals')) {
    if (item.type !== 'string' || issues.length >= maxIssues) continue;
    const suffix = item.value.indexOf('@');
    if (suffix !== -1) {
      issues.push(problem(range(doc, item.offset + 1 + suffix, item.offset + item.length - 1),
        "API proposal versions are no longer supported. Remove the '@<version>' suffix."));
    }
    if (Array.isArray(allowed) && !allowed.includes(item.value.split('@')[0])) {
      issues.push(problem(nodeRange(doc, item), 'This API proposal is not listed for this extension.', 1));
    }
  }
  const generated = implicitEvents(tree);
  for (const event of children(tree, 'activationEvents')) {
    if (event.type !== 'string' || issues.length >= maxIssues) continue;
    const span = nodeRange(doc, event);
    if (event.value === '*') {
      issues.push(problem(span, "Using '*' activation is usually a bad idea as it impacts performance.", 3, 'star-activation'));
    } else if (info.automatic && event.value.startsWith('onNotebookSerializer:')) {
      issues.push(problem(span, 'This activation event cannot be explicitly listed by your extension.', 1, 'reserved'));
    } else if (info.automatic && generated.has(event.value)) {
      issues.push(problem(span, 'This activation event can be removed as VS Code generates these automatically from your package.json contribution declarations.', 2, 'redundant'));
    }
  }
  lintExpressions(doc, tree, issues);
  return issues.slice(0, maxIssues);
}

export function activationFixes(doc, requested) {
  const text = doc.getText();
  const from = doc.offsetAt(requested.start);
  const to = doc.offsetAt(requested.end);
  const fixes = [];
  for (const item of extensionDiagnostics(doc)) {
    if (item.code !== 'reserved' && item.code !== 'redundant') continue;
    let start = doc.offsetAt(item.range.start);
    let end = doc.offsetAt(item.range.end);
    if (end < from || start > to) continue;
    if (text[end] === ',') end++;
    else {
      // Removing the final entry must keep strict package.json valid.
      const previous = text.slice(0, start).trimEnd();
      if (previous.endsWith(',')) start = previous.length - 1;
    }
    fixes.push({ title:'Remove activation event', kind:'quickfix', diagnostics:[item],
      edit:{ documentChanges:[{ textDocument:{uri:doc.uri,version:doc.version},
        edits:[{ range:range(doc,start,end), newText:'' }] }] } });
  }
  return fixes;
}

async function sibling(doc, filename, roots, documents) {
  const file = path.join(path.dirname(fileURLToPath(doc.uri)), filename);
  if (file === fileURLToPath(doc.uri)) return doc;
  const overlay = documents?.all().find(open => open.uri.startsWith('file:') && fileURLToPath(open.uri) === file);
  if (overlay) return overlay;
  try {
    const physical = await realpath(file);
    if (!roots.some(root => {
      const relative = path.relative(root, physical);
      return relative !== '..' && !relative.startsWith('..' + path.sep) && !path.isAbsolute(relative);
    })) return;
    const handle = await open(physical, 'r');
    try {
      const stat = await handle.stat();
      if (!stat.isFile() || stat.size > maxText) return;
      const bytes = Buffer.alloc(stat.size);
      const { bytesRead } = await handle.read(bytes, 0, stat.size, 0);
      if (bytesRead !== stat.size) return;
      const text = bytes.toString('utf8').replace(/^\ufeff/, '').replace(/\r\n/g, '\n');
      return TextDocument.create(pathToFileURL(file).href, 'json', 0, text);
    } finally {
      await handle.close();
    }
  } catch { return undefined; }
}

export async function localization(doc, position, roots, documents, mode, declaration = false) {
  if (doc.languageId !== 'json' || !doc.uri.startsWith('file:') || doc.getText().length > maxText) return [];
  if (!doc.uri.endsWith('/package.json') && !doc.uri.endsWith('/package.nls.json')) return [];
  const location = getLocation(doc.getText(), doc.offsetAt(position));
  const node = location.previousNode;
  let key;
  if (doc.uri.endsWith('/package.json') && node?.type === 'string') {
    key = /^%(.+)%$/.exec(node.value)?.[1];
  } else if (doc.uri.endsWith('/package.nls.json') && location.path.length === 1 &&
      location.isAtPropertyKey && node?.type === 'property') {
    key = location.path[0];
  }
  if (!key) return [];
  const matches = [];
  if (mode === 'references') {
    const source = await sibling(doc, 'package.json', roots, documents);
    if (source && source.getText().length <= maxText) {
      visit(source.getText(), {
        onLiteralValue(value, offset, length) {
          if (value === '%' + key + '%' && matches.length < 512) {
            matches.push({ uri: source.uri, range: range(source, offset, offset + length) });
          }
        },
      });
    }
  }
  if (mode === 'definition' || declaration) {
    const nls = await sibling(doc, 'package.nls.json', roots, documents);
    const tree = nls && readJson(nls);
    const target = tree && findNodeAtLocation(tree, [key])?.parent?.children?.[0];
    if (target) matches.push({uri:nls.uri,range:nodeRange(nls, target)});
  }
  return matches;
}

export function extensionMarkdown(doc) {
  return doc.languageId === 'markdown' && doc.uri.startsWith('file:') && /\/(?:readme|changelog)\.md$/i.test(doc.uri);
}

export async function markdownIssues(doc, roots, tokenizer) {
  const text = doc.getText();
  if (!extensionMarkdown(doc) || text.length > maxText) return [];
  const source = await sibling(doc, 'package.json', roots);
  const info = source && extensionInfo(manifest(source));
  if (!info) return [];
  const issues = [];
  for (const token of tokenizer.parse(text, {})) {
    if (issues.length >= maxIssues) break;
    if (!token.map || !['inline', 'html_block'].includes(token.type)) continue;
    const begin = doc.offsetAt({ line: token.map[0], character: 0 });
    const end = doc.offsetAt({ line: token.map[1], character: 0 });
    let cursor = begin;
    function check(src, offset) {
      if (src && offset >= begin && offset < end && issues.length < maxIssues) {
        issues.push(...imageIssues(doc, info, src, range(doc, offset, offset + src.length), 'image'));
        cursor = offset + src.length;
      }
    }
    for (const child of token.children ?? [token]) {
      if (child.type === 'image') {
        const src = child.attrGet('src');
        if (src) check(src, text.indexOf(src, cursor));
      } else if (child.type.startsWith('html_')) {
        const start = text.indexOf(child.content, cursor);
        if (start < begin || start >= end) continue;
        for (const match of child.content.matchAll(/<img\b[^>]*?\bsrc\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))|<svg\b[^>]*>/gi)) {
          const src = match[1] ?? match[2] ?? match[3];
          const offset = start + match.index;
          if (src) check(src, offset + match[0].lastIndexOf(src));
          else issues.push(problem(range(doc, offset, offset + match[0].length),
            'Embedded SVGs are not a valid image source.'));
        }
      }
    }
  }
  return issues.slice(0,maxIssues);
}

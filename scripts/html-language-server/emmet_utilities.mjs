// Adapted from Code-OSS extensions/emmet. See THIRD_PARTY_NOTICES.md.
import { open, realpath, stat } from 'node:fs/promises';
import { get } from 'node:http';
import { basename, dirname, isAbsolute, relative, resolve, sep } from 'node:path';
import cssParser from '@emmetio/css-parser';
import htmlMatcher from '@emmetio/html-matcher';
import math from '@emmetio/math-expression';
import imageSize from 'image-size';

const replace = ({ start, end }, text) => ({ start, end, text });

function distinctEdits(rows) {
  const result = [];
  for (const row of rows.sort((a, b) => a.start - b.start || a.end - b.end)) {
    const last = result.at(-1);
    if (last?.start === row.start && last.end === row.end && last.text === row.text) continue;
    if (last?.end > row.start || last?.start === row.start) return [];
    result.push(row);
  }
  return result;
}

export function calculate(source, selections) {
  const rows = [];
  for (let { start, end } of selections) {
    try {
      if (start === end) {
        const line = Math.max(source.lastIndexOf('\n', end - 1), source.lastIndexOf('\r', end - 1)) + 1;
        const range = math.extract(source.slice(line, end));
        if (!range) continue;
        [start, end] = [line + range[0], line + range[1]];
      }
      const text = source.slice(start, end);
      if (!text.trim() || text.length > 4096) continue;
      const value = String(math.default(text));
      if (text !== value) rows.push({ start, end, text: value });
    } catch {
      // An invalid expression does not invalidate other selections.
    }
  }
  return distinctEdits(rows);
}

function sibling(node, name) {
  return node.parent.children.find(child => child.type === 'property' && child.name === name);
}

function reflect(node) {
  const name = node.name.replace(/^-(webkit|moz|ms|o)-/, '');
  const rows = [];
  for (const prefix of ['-webkit-', '-moz-', '-ms-', '-o-', '']) {
    if (prefix + name === node.name) continue;
    const other = sibling(node, prefix + name);
    if (other?.valueToken && other.value !== node.value) {
      rows.push(replace(other.valueToken, node.value));
    }
  }
  return rows;
}

function urlAt(property, offset) {
  const pending = [...property.parsedValue];
  while (pending.length) {
    const token = pending.pop();
    if (offset < token.start || offset > token.end) continue;
    if (token.type === 'url') {
      const value = token.item(0);
      return (value?.type === 'string' ? value.item(0) : value)?.valueOf();
    }
    for (let i = 0; i < token.size; i++) pending.push(token.item(i));
  }
}

const imageBytes = 512 * 1024;
const maxImageUrls = 8;

function scaledSize(buffer, file) {
  const { width, height } = imageSize(buffer);
  const scale = Number(basename(file).match(/@(\d+)x\./)?.[1] ?? 1);
  if (scale && width && height) {
    return { width: Math.floor(width / scale), height: Math.floor(height / scale) };
  }
}

function inside(root, file) {
  const path = relative(root, file);
  return !isAbsolute(path) && path !== '..' && !path.startsWith('..' + sep);
}

async function ownerRoot({ documentPath, workspaceRoots, imageWorkspaceTrusted }) {
  if (imageWorkspaceTrusted !== true || !documentPath || !isAbsolute(documentPath)) return;
  const document = await realpath(documentPath);
  if (!workspaceRoots?.length) return { path: dirname(documentPath), canonical: dirname(document) };
  for (const root of workspaceRoots.slice(0, 8)) {
    if (!inside(root, documentPath)) continue;
    const canonical = await realpath(root);
    if (inside(canonical, document)) return { path: root, canonical };
  }
}

async function readLoopback(url, signal) {
  // Never use the ambient proxy, credentials or automatic redirects for this GET.
  const response = await new Promise((resolve, reject) => {
    get(url, { agent: false, signal }, resolve).once('error', reject);
  });
  try {
    if (response.statusCode !== 200 || Number(response.headers['content-length']) > imageBytes) return;
    const chunks = [];
    let length = 0;
    for await (const chunk of response) {
      length += chunk.length;
      if (length > imageBytes) return;
      chunks.push(chunk);
    }
    return scaledSize(Buffer.concat(chunks, length), url.pathname);
  } finally {
    response.destroy();
  }
}

async function dimensions(context, url) {
  if (!url) return;
  const prefix = /^data:image\/[\w.+-]+;base64,/i.exec(url)?.[0];
  if (prefix) {
    if (url.length > 4 * Math.ceil(imageBytes / 3) + prefix.length) return;
    const buffer = Buffer.from(url.slice(prefix.length), 'base64');
    return buffer.length <= imageBytes ? scaledSize(buffer, '') : undefined;
  }
  if (url.length > 4096) return;
  const { settings, requests, prompts, signal } = context;
  const root = await (context.root ??= ownerRoot(settings));
  if (!root || signal.aborted) return;
  if (/^http:\/\/(?:127\.0\.0\.1|\[::1\])(?::\d{1,5})?(?:[/?#]|$)/i.test(url)) {
    if (!settings.workspaceRoots?.length || /[\s\\]/.test(url)) return;
    const target = new URL(url);
    target.hash = '';
    if (!['127.0.0.1', '[::1]'].includes(target.hostname) || target.href.length > 4096) return;
    if (!settings.approvedImageUrls) {
      if (settings.promptForImageUrls) prompts.add(target.href);
      return;
    }
    if (!Array.isArray(settings.approvedImageUrls) ||
        !settings.approvedImageUrls.slice(0, maxImageUrls).includes(target.href)) return;
    if (!requests.has(target.href)) requests.set(target.href, readLoopback(target, signal));
    return requests.get(target.href);
  }
  const file = decodeURIComponent(url.split(/[?#]/, 1)[0]);
  if (!file || /^[\\/]{2}/.test(file) || /[:\0]/.test(file.replace(/^[A-Za-z]:(?=[\\/])/, ''))) return;
  const absolute = isAbsolute(file);
  if (absolute && (!settings.workspaceRoots?.length ||
      (process.platform === 'win32' && !/^[A-Za-z]:[\\/]/.test(file)))) return;
  const candidate = resolve(dirname(settings.documentPath), file);
  if (!inside(root.path, candidate)) return;
  const target = await realpath(candidate);
  if (!inside(root.canonical, target)) return;
  const expected = await stat(target, { bigint: true });
  if (!expected.isFile() || signal.aborted) return;
  const handle = await open(target, 'r');
  try {
    const opened = await handle.stat({ bigint: true });
    if (expected.dev !== opened.dev || expected.ino !== opened.ino || signal.aborted) return;
    // Only inspect a bounded header. Never hand a path to the image parser.
    const { buffer, bytesRead } = await handle.read(Buffer.alloc(imageBytes), 0, imageBytes, 0);
    return scaledSize(buffer.subarray(0, bytesRead), file);
  } finally {
    await handle.close();
  }
}

async function updateImage(node, offset, source, context) {
  const html = node.type === 'tag';
  const attribute = name => node.attributes.find(attr => String(attr.name).toLowerCase() === name);
  const src = html && attribute('src');
  const url = html ? src?.value?.value : urlAt(node, offset);
  const size = await dimensions(context, url);
  if (!size) return [];
  const rows = [];
  const end = html ? node.attributes.at(-1).end : node.end;
  let append = html || node.terminatorToken ? '' : ';';
  for (const [name, value] of Object.entries(size)) {
    if (html) {
      const attr = attribute(name);
      const quote = source.slice(src.value.end, src.end);
      if (!attr) append += ' ' + name + '=' + quote + value + quote;
      else if (attr.value) rows.push(replace(attr.value, String(value)));
      else return [];
    } else {
      const prop = sibling(node, name);
      if (prop?.valueToken) rows.push(replace(prop.valueToken, value + 'px'));
      else {
        const anchor = node.previousSibling ?? node.parent.contentStartToken;
        const before = source.slice(anchor.end, node.start).match(/\s*$/)[0];
        append += before + name + (node.separator || ': ') + value + 'px;';
      }
    }
  }
  if (append) rows.push({ start: end, end, text: append });
  return rows;
}

export async function styleEdits({ source, settings = {}, selections, mode }, css, childAt, cancellation) {
  const root = css ? cssParser.default(source) : htmlMatcher.default(source);
  const rows = [];
  const reflecting = mode === 'reflectCSSValue';
  // One deadline covers every cursor, within the core's 1500 ms request budget.
  const timeout = AbortSignal.timeout(1000);
  const signal = cancellation ? AbortSignal.any([cancellation, timeout]) : timeout;
  const context = { settings, requests: new Map(), prompts: new Set(), signal };
  for (const range of reflecting ? selections.slice(0, 1) : selections) {
    if (signal.aborted) return [];
    const offset = reflecting && !range.reversed ? range.end : range.start;
    let node = childAt(root, offset);
    if (!css && node?.name?.toLowerCase() === 'style' &&
        node.open.end < offset && offset < node.close?.start) {
      const style = ' '.repeat(node.open.end) + source.slice(node.open.end, node.close.start);
      node = childAt(cssParser.default(style), offset);
    }
    if (node?.type === 'property' && node.valueToken && reflecting) return distinctEdits(reflect(node));
    if (reflecting || !(node?.type === 'property' ||
        node?.type === 'tag' && node.name.toLowerCase() === 'img')) continue;
    try {
      rows.push(...await updateImage(node, offset, source, context));
    } catch {
      // Unreadable or unrecognised resources leave the document intact.
    }
  }
  if (signal.aborted || context.prompts.size > maxImageUrls) return [];
  if (context.prompts.size) return [...context.prompts].map(imageUrl => ({ imageUrl }));
  return distinctEdits(rows);
}

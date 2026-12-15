// Adapted from Code-OSS extensions/emmet. See THIRD_PARTY_NOTICES.md.
import { open, realpath, stat } from 'node:fs/promises';
import { dirname, isAbsolute, relative, resolve, sep } from 'node:path';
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

async function dimensions({ documentPath, workspaceRoots } = {}, url) {
  const prefix = /^data:image\/[\w.+-]+;base64,/i.exec(url)?.[0];
  if (prefix) {
    if (url.length > 4 * Math.ceil(512 * 1024 / 3) + prefix.length) return;
    const buffer = Buffer.from(url.slice(prefix.length), 'base64');
    if (buffer.length > 512 * 1024) return;
    const { width, height } = imageSize(buffer);
    if (width && height) return { width, height };
    return;
  }
  if (!documentPath || !url || url.length > 4096) return;
  const file = decodeURIComponent(url.split(/[?#]/, 1)[0]);
  if (!file || /[:\0]/.test(file) || /^[\\/]/.test(file)) return;
  const folder = dirname(documentPath);
  const target = await realpath(resolve(folder, file));
  const roots = workspaceRoots?.length ? workspaceRoots.slice(0, 8) : [folder];
  let inside = false;
  for (const root of roots) {
    const path = relative(await realpath(root), target);
    if (!isAbsolute(path) && path !== '..' && !path.startsWith('..' + sep)) {
      inside = true;
      break;
    }
  }
  if (!inside || !(await stat(target)).isFile()) return;
  const handle = await open(target, 'r');
  try {
    // Only inspect a bounded header. Never hand a path to the image parser.
    const { buffer, bytesRead } = await handle.read(Buffer.alloc(512 * 1024), 0, 512 * 1024, 0);
    const size = imageSize(buffer.subarray(0, bytesRead));
    const scale = Number(file.match(/@(\d+)x\./)?.[1] ?? 1);
    if (!scale || !size.width || !size.height) return;
    return { width: Math.floor(size.width / scale), height: Math.floor(size.height / scale) };
  } finally {
    await handle.close();
  }
}

async function updateImage(node, offset, source, settings) {
  const html = node.type === 'tag';
  const attribute = name => node.attributes.find(attr => String(attr.name).toLowerCase() === name);
  const src = html && attribute('src');
  const url = html ? src?.value?.value : urlAt(node, offset);
  const size = await dimensions(settings, url);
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

export async function styleEdits({ source, settings, selections, mode }, css, childAt) {
  const root = css ? cssParser.default(source) : htmlMatcher.default(source);
  const rows = [];
  const reflecting = mode === 'reflectCSSValue';
  for (const range of reflecting ? selections.slice(0, 1) : selections) {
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
      rows.push(...await updateImage(node, offset, source, settings));
    } catch {
      // Unreadable or unrecognised resources leave the document intact.
    }
  }
  return distinctEdits(rows);
}

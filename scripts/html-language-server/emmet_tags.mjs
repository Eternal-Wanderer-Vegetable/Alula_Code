// UTF-16 operations on one versioned snapshot. Only the editor commits edits.
import htmlMatcher from '@emmetio/html-matcher';
import cssParser from '@emmetio/css-parser';
import helper from '@vscode/emmet-helper';

const templateTypes = new Set(['text/html', 'text/plain', 'text/x-template', 'text/template', 'text/ng-template']);
const emptyTags = new Set('img meta link br base hr area wbr col embed input param source track'.split(' '));
const edit = (start, end, text = '') => ({ start, end, text });

function lineAt(doc, source, offset) {
  const { line } = doc.positionAt(offset);
  const start = doc.offsetAt({ line, character: 0 });
  const newline = source.indexOf('\n', start);
  const end = newline < 0 ? source.length : newline - Number(source[newline - 1] === '\r');
  const text = source.slice(start, end);
  return { start, end, text, indent: /^[ \t]*/.exec(text)[0] };
}

function insideTag(node, offset) {
  return node?.type === 'tag' && [node.open, node.close].some(t => t && t.start < offset && offset < t.end);
}

function complete(node, source) {
  return node?.type === 'tag' && node.open && (node.close ||
    source.slice(node.open.end - 2, node.open.end) === '/>' || emptyTags.has(node.name.toLowerCase()));
}

// Keep the embedded parser's offsets in host coordinates, and never treat
// JavaScript as HTML just because a string happens to contain angle brackets.
function contextAt(root, source, selection, childAt, css) {
  const { start, end } = selection;
  for (let depth = 0; depth < 8; depth++) {
    const first = childAt(root, start);
    const last = childAt(root, end);
    if (css) return { root, first, last, css };
    const embedded = n => n && (n.type === 'cdata' || ['script', 'style'].includes(n.name));
    if (!embedded(first) && !embedded(last)) return { root, first, last };
    if (first !== last) return;
    const cdata = first.type === 'cdata';
    const from = cdata ? first.start + 9 : first.open.end;
    const to = cdata ? first.end - 3 : first.close?.start;
    if (to == null) return;
    if (end < from || start > to || start === first.start && end === first.end) return { root, first, last };
    if (start < from || end > to) return;
    css = first.name === 'style';
    if (!css && !cdata && !first.attributes.some(attr =>
      attr.name.toString() === 'type' && templateTypes.has(attr.value?.toString()))) return;
    const body = ' '.repeat(from) + source.slice(from, to);
    root = css ? cssParser.default(body) : htmlMatcher.default(body);
    if (!css && !childAt(root, start)) return;
  }
}

function remove(doc, source, node) {
  const { start, end, open, close } = node;
  if (!close || node.name !== 'pre' && !source.slice(open.end, close.start).trim()) return [edit(start, end)];
  const top = lineAt(doc, source, start);
  const bottom = lineAt(doc, source, close.start);
  const middle = [];
  let min = Infinity;
  for (let i = top.end + (source[top.end] === '\r' ? 2 : 1); i < bottom.start;) {
    const row = lineAt(doc, source, i);
    i = row.end + (source[row.end] === '\r' ? 2 : 1);
    if (row.start < open.end || row.start >= bottom.start || !row.text.trim()) continue;
    min = Math.min(min, row.indent.length);
    middle.push(row);
    if (middle.length > 4096) return [];
  }
  const left = edit(start, open.end);
  const right = edit(close.start, end);
  const trim = Math.max(0, min - Math.max(top.indent.length, bottom.indent.length));
  if (middle.length && bottom.text.trim() === source.slice(close.start, end)) right.start = middle.at(-1).end;
  if (middle.length && top.text.trim() === source.slice(start, open.end)) {
    const first = middle.shift();
    left.end = first.start + first.indent.length;
  }
  const dedent = trim ? middle.map(row => edit(row.start, row.start + trim)) : [];
  return [left, ...dedent, right];
}

function wrapRange(doc, source, selection, { first, last }) {
  let { start, end } = selection;
  for (const [node, pos] of [[first, start], [last, end]]) {
    if (!insideTag(node, pos)) continue;
    if (!complete(node, source)) return;
    start = Math.min(start, node.start);
    end = Math.max(end, node.end);
  }
  const line = lineAt(doc, source, start);
  if (start < end && doc.positionAt(end).character === 0) end -= source[end - 2] === '\r' ? 2 : 1;
  if (start === end) ({ start, end } = line);
  if (line.text.trim()) start = Math.max(start, line.start + line.indent.length);
  const fragment = source.slice(start, end);
  if (start > end || fragment.lastIndexOf('<') > fragment.lastIndexOf('>')) return;
  return { start, end };
}

function wrap(doc, source, ranges, syntax, config, input, indentation) {
  if (!input || input.length > 4096 || !helper.isAbbreviationValid(syntax, input)) return [];
  // Bound nested numeric repeaters before asking the snippet engine to allocate.
  let repeats = 1;
  for (const match of input.matchAll(/\*(\d+)/g)) {
    repeats *= Math.max(1, Number(match[1]));
    if (repeats > 1024) return [];
  }
  const extracted = helper.extractAbbreviationFromText(input, syntax);
  if (!extracted) return [];
  const { abbreviation, filter } = extracted;
  const merged = [];
  for (const range of ranges.sort((a, b) => a.start - b.start)) {
    const last = merged.at(-1);
    if (last && range.start <= last.end) last.end = Math.max(last.end, range.end);
    else merged.push(range);
  }
  const output = [];
  for (const { start, end } of merged) {
    const options = helper.getExpandOptions(syntax, config, filter);
    const base = lineAt(doc, source, start).indent;
    const raw = source.slice(start, end).replaceAll('\r\n', '\n');
    const multiline = raw.includes('\n');
    options.text = (multiline ? raw.split('\n' + base).map(s => s.trimEnd()) : [raw])
      .map(s => filter?.includes('t') ? s.replace(/[\u00a0]*[\d#\-*\u2022]+\.?/, '').trim() : s);
    options.text = options.text.map(s => s.replace(/\$(?=\{|\d)/g, '\\$'));
    if (multiline) options.options['output.inlineBreak'] = 1;
    if (/^( {1,32}|\t)$/.test(indentation)) options.options['output.indent'] = indentation;
    options.options['output.baseIndent'] = base;
    const template = helper.expandAbbreviation(abbreviation, options);
    if (!template || template.length > 65536) return [];
    output.push({ start, end, template });
  }
  return output;
}

function cssBoundary(node, offset, left) {
  if (!node) return offset;
  if (node.type === 'property') return left ? node.start : node.end;
  const children = node.children;
  if (!children.length || offset < node.contentStartToken?.end || offset === node.end) {
    return left ? node.start : node.end;
  }
  if (left && offset >= children[0].start) return (children.find(c => offset <= c.end) ?? children.at(-1)).start;
  if (!left && offset <= children.at(-1).end) return (children.findLast(c => offset >= c.start) ?? children[0]).end;
  return offset;
}

function comment(source, selection, { root, first, last, css }, space) {
  const [open, close] = css ? ['/*', '*/'] : ['<!--', '-->'];
  const padding = space ? ' ' : '';
  const uncomment = ({ start, end }) => {
    const from = start + open.length;
    const to = end - close.length;
    if (source.slice(to, end) !== close || to < from) throw new Error('Incomplete comment');
    const left = from + Number(space && source[from] === ' ');
    const right = Math.max(left, to - Number(space && source[to - 1] === ' '));
    return [edit(start, left), edit(right, end)];
  };
  let { start, end } = selection;
  let nested = [];
  if (css) {
    const inside = root.comments.filter(c => start <= c.end && c.start <= end);
    if (inside.length) return inside.flatMap(uncomment);
    if (start === end) {
      if (!first) return [];
      ({ start, end } = first);
    } else {
      start = cssBoundary(first, start, true);
      end = cssBoundary(last, end, false);
    }
    const existing = root.comments.filter(c => start <= c.end && c.start <= end);
    if (existing.length) return existing.flatMap(uncomment);
  } else {
    if (!first || !last) return [];
    while (first.parent?.end < last.start) first = first.parent;
    while (last.parent?.start > first.start) last = last.parent;
    if (first.start <= last.start && first.end >= last.end) last = first;
    if (last.start <= first.start && last.end >= first.end) first = last;
    start = first.start;
    end = last.end;
    const pending = [root];
    while (pending.length) {
      const n = pending.pop();
      if (n.end <= start || n.start >= end) continue;
      if (n.type === 'comment') nested.push(...uncomment(n));
      else for (const child of n.children) pending.push(child);
    }
    if (first.type === 'comment') return nested;
  }
  if (start >= end) return [];
  return [edit(start, start, open + padding), ...nested, edit(end, end, padding + close)];
}

function tagEdits(doc, source, mode, first, last, input, profile) {
  if (!complete(first, source)) return [];
  const { start, end, name, open, close } = first;
  switch (mode) {
    case 'updateTag': {
      if (input == null) return [{ name, start, end }];
      if (!/^[\p{L}_][\p{L}\p{N}_.:-]*$/u.test(input)) return [];
      const changes = [edit(start + 1, start + 1 + name.length, input)];
      if (close) changes.push(edit(close.start + 2, close.start + 2 + name.length, input));
      return changes;
    }
    case 'removeTag':
      return remove(doc, source, first);
    case 'splitJoinTag': {
      const xhtml = (profile?.selfClosingStyle ?? profile?.self_closing_tag) === 'xhtml';
      if (close) return [edit(open.end - 1, end, xhtml ? ' />' : '/>')];
      const tail = /(?:\s*\/)?>$/.exec(source.slice(start, end));
      return tail ? [edit(end - tail[0].length, end, '></' + name + '>')] : [];
    }
    case 'mergeLines': {
      if (!complete(last, source) || start >= last.end) return [];
      const lines = source.slice(start, last.end).split(/\r?\n/);
      if (lines.length < 2) return [];
      return [edit(start, last.end, lines[0] + lines.slice(1).map(line => line.trim()).join(''))];
    }
    default: return [];
  }
}

export function planTagActions(request, doc, syntax, config, childAt) {
  const { source, selections, mode, input, settings = {} } = request;
  const css = helper.isStyleSheet(syntax);
  if (css && mode !== 'toggleComment') return [];
  const root = css ? cssParser.default(source) : htmlMatcher.default(source);
  const groups = [];
  const guarded = [];
  if (!css) {
    const pending = [root];
    while (pending.length) {
      const node = pending.pop();
      if (node.type === 'tag' && ['script', 'style'].includes(node.name.toLowerCase())) {
        guarded.push(node);
      }
      for (const child of node.children) pending.push(child);
    }
  }
  const wrapping = mode === 'wrapWithAbbreviation';
  for (const selection of selections) {
    const crossesBody = ({ start, end }) => guarded.some(node =>
      start < (node.close?.start ?? source.length) && end > node.open.end &&
      (start < node.open.end || end > (node.close?.start ?? source.length)));
    if (crossesBody(selection)) return [];
    const context = contextAt(root, source, selection, childAt, css);
    if (!context || context.css && mode !== 'toggleComment') return [];
    const { first, last } = context;
    if (!context.css && [first, last].some(n => n?.type === 'tag' && !complete(n, source))) return [];
    if (wrapping) {
      const range = wrapRange(doc, source, selection, context);
      if (!range || crossesBody(range)) return [];
      groups.push(range);
      continue;
    }
    const edits = mode === 'toggleComment'
      ? comment(source, selection, context, settings.insertSpace !== false)
      : tagEdits(doc, source, mode, first, last, input, config.syntaxProfiles[syntax]);
    if (['mergeLines', 'splitJoinTag'].includes(mode) && edits.some(crossesBody)) return [];
    if (!edits.length) continue;
    edits.sort((a, b) => a.start - b.start);
    groups.push({ start: edits[0].start, end: edits.at(-1).end, edits });
  }
  if (wrapping) return wrap(doc, source, groups, syntax, config, input, settings.indentation);
  const rows = [];
  let previous;
  for (const group of groups.sort((a, b) => a.start - b.start || b.end - a.end)) {
    if (previous && previous.start === group.start && previous.end === group.end) continue;
    if (mode === 'toggleComment' && previous?.end >= group.end) continue;
    if (mode === 'toggleComment' && previous?.end > group.start) return [];
    rows.push(...group.edits);
    previous = group;
    if (rows.length > 4096) return [];
  }
  rows.sort((a, b) => a.start - b.start);
  if (rows.some((row, i) => i > 0 && rows[i - 1].end > row.start)) return [];
  return rows;
}

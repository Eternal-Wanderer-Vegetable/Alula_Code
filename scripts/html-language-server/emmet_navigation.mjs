import htmlMatcher from '@emmetio/html-matcher';
import cssParser from '@emmetio/css-parser';
import helper from '@vscode/emmet-helper';

const templates = new Set(['text/html', 'text/plain', 'text/x-template', 'text/template', 'text/ng-template']);
const navigation = new Set([
  'matchTag', 'balanceOut', 'balanceIn', 'prevEditPoint', 'nextEditPoint', 'selectPrevItem', 'selectNextItem',
]);
export const isNavigation = mode => navigation.has(mode);
const range = (start, end = start, reversed = false) => ({ start, end, reversed });
const same = (a, b) => a.start === b.start && a.end === b.end;

function nodeAt(root, offset, inclusive) {
  let parent = root;
  for (;;) {
    const child = parent.children.find(n => inclusive
      ? n.start <= offset && offset <= n.end : n.start < offset && offset < n.end);
    if (!child) return parent === root ? undefined : parent;
    parent = child;
  }
}

function markupRoot(source, root, offset) {
  for (let depth = 0; depth < 8; depth++) {
    const n = nodeAt(root, offset, true);
    if (!n) break;
    const cdata = n.type === 'cdata';
    if (!cdata && (n.name !== 'script' || !n.close ||
        !n.attributes.some(a => a.name.toString() === 'type' && templates.has(a.value?.toString())))) break;
    const from = cdata ? n.start + 9 : n.open.end;
    const to = cdata ? n.end - 3 : n.close.start;
    if (offset < from || offset > to) break;
    root = htmlMatcher.default(' '.repeat(from) + source.slice(from, to));
  }
  return root;
}

function balance(node, selection, outward) {
  if (!node) return;
  const { start, end, open, close } = node;
  const pos = selection.start;
  if (outward) {
    if (!open || !close) return range(start, end);
    const reversed = pos >= close.start && pos < close.end;
    for (const candidate of [range(open.end, close.start, reversed), range(start, end, reversed)]) {
      if (candidate.start <= pos && selection.end <= candidate.end && !same(selection, candidate)) return candidate;
    }
  } else {
    if (open && close && (same(node, selection) ||
        open.start < pos && pos < open.end || close.start < pos && pos < close.end)) {
      return range(open.end, close.start);
    }
    const child = node.firstChild;
    if (!child) return;
    if (same(child, selection) && child.open && child.close) return range(child.open.end, child.close.start);
    return range(child.start, child.end);
  }
}

function editPoint(source, doc, selection, forward) {
  const anchor = selection.reversed ? selection.end : selection.start;
  const { line, character } = doc.positionAt(anchor);
  for (let i = line; i >= 0 && i < doc.lineCount; i += forward ? 1 : -1) {
    const start = doc.offsetAt({ line: i, character: 0 });
    const newline = source.indexOf('\n', start);
    let text = source.slice(start, newline < 0 ? source.length : newline).replace(/\r$/, '');
    if (i !== line && text.length && !text.trim()) return range(start + text.length);
    if (!forward && i === line) text = text.slice(0, character);
    const points = ['""', '><'].map(token => forward
      ? text.indexOf(token, i === line ? character : 0) : text.lastIndexOf(token)).filter(p => p >= 0);
    if (points.length) return range(start + (forward ? Math.min(...points) : Math.max(...points)) + 1);
  }
}

function* valueItems(source, value) {
  if (!value || value.start === value.end) return;
  yield range(value.start, value.end);
  const text = source.slice(value.start, value.end);
  if (!text.includes(' ')) return;
  for (const match of text.matchAll(/[^ ]+/g)) {
    const start = value.start + match.index;
    yield range(start, start + match[0].length);
  }
}

// Emit each item once in forward order. The parent item precedes its value,
// which precedes the individual words. Keep only a predecessor during scans.
function* items(source, root, css) {
  const stack = [root.children.values()];
  while (stack.length) {
    const next = stack.at(-1).next();
    if (next.done) {
      stack.pop();
      continue;
    }
    const n = next.value;
    if (css && n.type === 'property') {
      yield range(n.start, n.end);
      yield* valueItems(source, n.valueToken);
    } else if (css && n.selectorToken) {
      yield range(n.selectorToken.start, n.selectorToken.end);
    } else if (!css && n.type === 'tag' && n.open) {
      yield range(n.start + 1, n.start + 1 + n.name.length);
      for (const attr of n.attributes) {
        yield range(attr.start, attr.end);
        yield* valueItems(source, attr.value);
      }
    }
    if (n.children?.length) stack.push(n.children.values());
  }
}

function item(source, root, selection, css, forward) {
  const offset = forward ? selection.end : selection.start;
  if (!css && !nodeAt(root, offset, false)) return;
  let previous, candidate;
  let matched = false;
  for (const current of items(source, root, css)) {
    if (matched) return current;
    if (same(selection, current)) {
      if (!forward) return previous;
      matched = true;
    }
    if (forward && !candidate && current.end > offset) candidate = current;
    if (!forward && current.start < offset) candidate = current;
    previous = current;
  }
  if (!matched) return candidate;
}

export function navigateEmmet(request, doc, syntax) {
  const { source, mode, selections } = request;
  const css = helper.isStyleSheet(syntax);
  const point = mode.endsWith('EditPoint');
  const select = mode.endsWith('Item');
  if (css && !select && !point) return [];
  const tree = point ? undefined : css ? cssParser.default(source) : htmlMatcher.default(source);
  const results = [];
  for (const selection of selections) {
    let target;
    if (point) {
      target = editPoint(source, doc, selection, mode === 'nextEditPoint');
    } else {
      const offset = mode === 'selectNextItem' ? selection.end : selection.start;
      const root = css ? tree : markupRoot(source, tree, offset);
      if (select) {
        target = item(source, root, selection, css, mode === 'selectNextItem');
      } else {
        const node = nodeAt(root, offset, mode !== 'balanceOut');
        if (mode === 'matchTag') {
          if (!node?.open || !node.close || offset > node.open.end && offset < node.close.start) continue;
          target = range(offset <= node.open.end ? node.close.start + 2 : node.start + 1);
        } else {
          target = balance(node, selection, mode === 'balanceOut');
        }
      }
    }
    results.push(target ?? range(selection.start, selection.end, !!selection.reversed));
  }
  return results;
}

import { DocumentHighlightKind } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';

function offsets(doc, range) {
  return [doc.offsetAt(range.start), doc.offsetAt(range.end)];
}

function targetAt(doc, position, service, stylesheet) {
  const caret = doc.offsetAt(position);
  const highlights = service.findDocumentHighlights(doc, position, stylesheet);
  const selected = highlights.find(highlight => {
    const [start, end] = offsets(doc, highlight.range);
    return start <= caret && caret <= end;
  });
  if (!selected || !highlights.some(item => item.kind === DocumentHighlightKind.Write)) {
    return null;
  }
  return { caret, selected, highlights };
}

export function stylesheetReferences(doc, position, service, stylesheet, includeDeclaration) {
  const target = targetAt(doc, position, service, stylesheet);
  if (!target) return [];
  if (includeDeclaration) return service.findReferences(doc, position, stylesheet);
  return target.highlights
    .filter(item => item.kind !== DocumentHighlightKind.Write)
    .map(item => ({ uri: doc.uri, range: item.range }));
}

export function prepareStylesheetRename(doc, position, service, stylesheet) {
  return targetAt(doc, position, service, stylesheet)?.selected.range ?? null;
}

function symbolPrefix(name) {
  return /^(--|[.$@#])/.exec(name)?.[0] ?? '';
}

function projectedOffset(offset, replacements) {
  let shift = 0;
  for (const edit of replacements) {
    if (offset <= edit.start) break;
    if (offset < edit.end) return edit.movedStart;
    shift = edit.movedEnd - edit.end;
  }
  return offset + shift;
}

export function renameStylesheetTarget(doc, position, name, service, stylesheet) {
  const target = targetAt(doc, position, service, stylesheet);
  if (!target || !name) return null;
  const previous = doc.getText(target.selected.range);
  if (previous === name || symbolPrefix(previous) !== symbolPrefix(name)) return null;

  const changes = service.doRename(doc, position, name, stylesheet)?.changes;
  const edits = changes?.[doc.uri];
  if (!edits?.length || Object.keys(changes).length !== 1) return null;

  const replacements = edits.map(edit => {
    const [start, end] = offsets(doc, edit.range);
    return { start, end, text: edit.newText };
  }).sort((left, right) => left.start - right.start);
  let lastEnd = 0;
  let shift = 0;
  for (const edit of replacements) {
    if (edit.start < lastEnd || edit.start >= edit.end) return null;
    edit.movedStart = edit.start + shift;
    edit.movedEnd = edit.movedStart + edit.text.length;
    shift = edit.movedEnd - edit.end;
    lastEnd = edit.end;
  }
  const [selectedStart, selectedEnd] = offsets(doc, target.selected.range);
  const selected = replacements.find(edit => edit.start === selectedStart && edit.end === selectedEnd);
  if (!selected) return null;

  // Reparse the provider's edits in memory. A name collision may add another
  // declaration to the group or move a use to an enclosing or nested scope.
  const projected = TextDocument.create(
    doc.uri, doc.languageId, doc.version, TextDocument.applyEdits(doc, edits),
  );
  const projectedSheet = service.parseStylesheet(projected);
  const caret = selected.movedStart +
    Math.min(target.caret - selected.start, selected.text.length - 1);
  const projectedPosition = projected.positionAt(caret);
  const after = service.findDocumentHighlights(projected, projectedPosition, projectedSheet)
    .map(item => offsets(projected, item.range))
    .sort((left, right) => left[0] - right[0] || left[1] - right[1]);
  if (after.length !== replacements.length || after.some(([start, end], index) =>
    start !== replacements[index].movedStart || end !== replacements[index].movedEnd)) return null;

  const beforeDefinition = service.findDefinition(doc, position, stylesheet);
  const afterDefinition = service.findDefinition(projected, projectedPosition, projectedSheet);
  const expectedDefinition = beforeDefinition &&
    projectedOffset(doc.offsetAt(beforeDefinition.range.start), replacements);
  const observedDefinition = afterDefinition && projected.offsetAt(afterDefinition.range.start);
  if (observedDefinition !== expectedDefinition) return null;

  return {
    documentChanges: [{ textDocument: { uri: doc.uri, version: doc.version }, edits }],
  };
}

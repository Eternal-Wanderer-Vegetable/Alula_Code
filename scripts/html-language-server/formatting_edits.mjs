function insideCharacter(text, offset) {
  const unit = text.charCodeAt(offset);
  return (unit >= 0xdc00 && unit <= 0xdfff) ||
    (text[offset] === '\n' && text[offset - 1] === '\r');
}

export function trimFormattingEdit(doc, edit) {
  const original = doc.getText(edit.range);
  const replacement = edit.newText;
  if (original === replacement) return null;
  const limit = Math.min(original.length, replacement.length);
  let prefix = 0;
  while (prefix < limit && original[prefix] === replacement[prefix]) prefix++;
  if (insideCharacter(original, prefix) || insideCharacter(replacement, prefix)) prefix--;
  let suffix = 0;
  while (suffix < limit - prefix &&
    original[original.length - 1 - suffix] === replacement[replacement.length - 1 - suffix]) {
    suffix++;
  }
  if (insideCharacter(original, original.length - suffix) ||
    insideCharacter(replacement, replacement.length - suffix)) suffix--;

  const offset = doc.offsetAt(edit.range.start);
  return {
    range: {
      start: doc.positionAt(offset + prefix),
      end: doc.positionAt(offset + original.length - suffix),
    },
    newText: replacement.slice(prefix, replacement.length - suffix),
  };
}

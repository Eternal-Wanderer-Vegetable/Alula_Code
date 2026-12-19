// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License. See LICENSE-Code-OSS.txt.
// Adapted from the pinned Code-OSS HTML embedded region scanner and projection.

import { Position } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { TokenType } from 'vscode-html-languageservice';
const CSS_STYLE_RULE = "__";
function getDocumentRegions(languageService, document) {
  const regions = [];
  const scanner = languageService.createScanner(document.getText());
  let lastTagName = "";
  let lastAttributeName = null;
  let languageIdFromType = void 0;
  let isModuleScript = false;
  let token = scanner.scan();
  while (token !== TokenType.EOS) {
    switch (token) {
      case TokenType.StartTag:
        lastTagName = scanner.getTokenText();
        lastAttributeName = null;
        languageIdFromType = "javascript";
        isModuleScript = false;
        break;
      case TokenType.Styles:
        regions.push({ languageId: "css", start: scanner.getTokenOffset(), end: scanner.getTokenEnd() });
        break;
      case TokenType.Script:
        regions.push({ languageId: languageIdFromType, start: scanner.getTokenOffset(), end: scanner.getTokenEnd(), isModule: isModuleScript });
        break;
      case TokenType.AttributeName:
        lastAttributeName = scanner.getTokenText();
        break;
      case TokenType.AttributeValue:
        if (lastAttributeName === "type" && lastTagName.toLowerCase() === "script") {
          const token2 = scanner.getTokenText();
          const scriptType = token2.toLowerCase();
          if (/["']module["']/.test(scriptType) || scriptType === "module") {
            languageIdFromType = "javascript";
            isModuleScript = true;
          } else if (/["'](text|application)\/(java|ecma)script["']/.test(token2) || /["']text\/babel["']/.test(token2)) {
            languageIdFromType = "javascript";
          } else if (/["']text\/typescript["']/.test(token2)) {
            languageIdFromType = "typescript";
          } else {
            languageIdFromType = void 0;
          }
        } else {
          const attributeLanguageId = getAttributeLanguage(lastAttributeName);
          if (attributeLanguageId) {
            let start = scanner.getTokenOffset();
            let end = scanner.getTokenEnd();
            const firstChar = document.getText()[start];
            if (firstChar === "'" || firstChar === '"') {
              start++;
              end--;
            }
            regions.push({ languageId: attributeLanguageId, start, end, attributeValue: true });
          }
        }
        lastAttributeName = null;
        break;
    }
    token = scanner.scan();
  }
  return {
    getLanguageRanges: (range) => getLanguageRanges(document, regions, range),
    getEmbeddedDocument: (languageId, ignoreAttributeValues) => getEmbeddedDocument(document, regions, languageId, ignoreAttributeValues),
    getEmbeddedDocuments: (languageId, ignoreAttributeValues) => getEmbeddedDocuments(document, regions, languageId, ignoreAttributeValues),
    getLanguageAtPosition: (position) => getLanguageAtPosition(document, regions, position),
    getLanguagesInDocument: () => getLanguagesInDocument(document, regions)
  };
}
function getEmbeddedDocuments(document, contents, languageId, ignoreAttributeValues) {
  const moduleRegions = contents.filter((region) => region.languageId === languageId && region.isModule);
  if (moduleRegions.length === 0) {
    return [getEmbeddedDocument(document, contents, languageId, ignoreAttributeValues)];
  }
  const result = [getEmbeddedDocument(document, contents.filter((region) => !region.isModule), languageId, ignoreAttributeValues)];
  moduleRegions.forEach((region, index) => {
    result.push(getEmbeddedDocument(document, [region], languageId, ignoreAttributeValues, `${document.uri}.module-${index}`, true));
  });
  return result;
}
function getLanguageRanges(document, regions, range) {
  const result = [];
  let currentPos = range ? range.start : Position.create(0, 0);
  let currentOffset = range ? document.offsetAt(range.start) : 0;
  const endOffset = range ? document.offsetAt(range.end) : document.getText().length;
  for (const region of regions) {
    if (region.end > currentOffset && region.start < endOffset) {
      const start = Math.max(region.start, currentOffset);
      const startPos = document.positionAt(start);
      if (currentOffset < region.start) {
        result.push({
          start: currentPos,
          end: startPos,
          languageId: "html"
        });
      }
      const end = Math.min(region.end, endOffset);
      const endPos = document.positionAt(end);
      if (end > region.start) {
        result.push({
          start: startPos,
          end: endPos,
          languageId: region.languageId,
          attributeValue: region.attributeValue
        });
      }
      currentOffset = end;
      currentPos = endPos;
    }
  }
  if (currentOffset < endOffset) {
    const endPos = range ? range.end : document.positionAt(endOffset);
    result.push({
      start: currentPos,
      end: endPos,
      languageId: "html"
    });
  }
  return result;
}
function getLanguagesInDocument(_document, regions) {
  const result = [];
  for (const region of regions) {
    if (region.languageId && result.indexOf(region.languageId) === -1) {
      result.push(region.languageId);
      if (result.length === 3) {
        return result;
      }
    }
  }
  result.push("html");
  return result;
}
function getLanguageAtPosition(document, regions, position) {
  const offset = document.offsetAt(position);
  for (const region of regions) {
    if (region.start <= offset) {
      if (offset <= region.end) {
        return region.languageId;
      }
    } else {
      break;
    }
  }
  return "html";
}
function getEmbeddedDocument(document, contents, languageId, ignoreAttributeValues, uri = document.uri, isModule = false) {
  let currentPos = 0;
  const oldContent = document.getText();
  let result = "";
  let lastSuffix = "";
  for (const c of contents) {
    if (c.languageId === languageId && (!ignoreAttributeValues || !c.attributeValue)) {
      result = substituteWithWhitespace(result, currentPos, c.start, oldContent, lastSuffix, getPrefix(c));
      result += updateContent(c, oldContent.substring(c.start, c.end));
      currentPos = c.end;
      lastSuffix = getSuffix(c);
    }
  }
  result = substituteWithWhitespace(result, currentPos, oldContent.length, oldContent, lastSuffix, "");
  if (isModule) {
    result += "\nexport {};";
  }
  return TextDocument.create(uri, languageId, document.version, result);
}
function getPrefix(c) {
  if (c.attributeValue) {
    switch (c.languageId) {
      case "css":
        return CSS_STYLE_RULE + "{";
    }
  }
  return "";
}
function getSuffix(c) {
  if (c.attributeValue) {
    switch (c.languageId) {
      case "css":
        return "}";
      case "javascript":
        return ";";
    }
  }
  return "";
}
function updateContent(c, content) {
  if (!c.attributeValue && c.languageId === "javascript") {
    const SingleLineHTMLComment = /<!--([^\r\n\u2028\u2029]*?)-->/g;
    return content.replace(SingleLineHTMLComment, (_, p1) => {
      return `/* ${p1} */`;
    });
  }
  if (c.languageId === "css") {
    const quoteEscape = /(&quot;|&#34;)/g;
    return content.replace(quoteEscape, (match, _, offset) => {
      const spaces = " ".repeat(match.length - 1);
      const afterChar = content[offset + match.length];
      if (!afterChar || afterChar.includes(" ")) {
        return `${spaces}"`;
      }
      return `"${spaces}`;
    });
  }
  return content;
}
function substituteWithWhitespace(result, start, end, oldContent, before, after) {
  result += before;
  let accumulatedWS = -before.length;
  for (let i = start; i < end; i++) {
    const ch = oldContent[i];
    if (ch === "\n" || ch === "\r") {
      accumulatedWS = 0;
      result += ch;
    } else {
      accumulatedWS++;
    }
  }
  result = append(result, " ", accumulatedWS - after.length);
  result += after;
  return result;
}
function append(result, str, n) {
  while (n > 0) {
    if (n & 1) {
      result += str;
    }
    n >>= 1;
    str += str;
  }
  return result;
}
function getAttributeLanguage(attributeName) {
  const match = (attributeName ?? '').match(/^(style)$|^(on\w+)$/i);
  if (!match) {
    return null;
  }
  return match[1] ? "css" : "javascript";
}
// Code-OSS htmlFolding.ts gives outer levels priority and preserves source
// order among peers. Keep the original provider order unless the cap is hit.
function limitFolds(ranges, limit) {
  if (!limit || ranges.length <= limit) return ranges;
  ranges.sort((a, b) => a.startLine - b.startLine || a.endLine - b.endLine);
  const stack = [];
  const levels = new Map();
  const counts = [];
  for (const entry of ranges) {
    while (stack.length && entry.startLine > stack.at(-1).endLine) stack.pop();
    const parent = stack.at(-1);
    if (parent && (entry.startLine === parent.startLine || entry.endLine > parent.endLine)) continue;
    const level = stack.length;
    levels.set(entry, level);
    counts[level] = (counts[level] ?? 0) + 1;
    stack.push(entry);
  }
  let depth = 0;
  let remaining = limit;
  while (depth < counts.length && counts[depth] <= remaining) remaining -= counts[depth++];
  return ranges.filter(entry => {
    const level = levels.get(entry);
    return level < depth || (level === depth && remaining-- > 0);
  });
}

export { getDocumentRegions, limitFolds };

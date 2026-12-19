import { open, stat } from 'node:fs/promises';
import { homedir } from 'node:os';
import cssParser from '@emmetio/css-parser';
import htmlMatcher from '@emmetio/html-matcher';
import helper from '@vscode/emmet-helper';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { URI } from 'vscode-uri';
import { isNavigation, navigateEmmet } from './emmet_navigation.mjs';
import { calculate, styleEdits } from './emmet_utilities.mjs';
import { planTagActions } from './emmet_tags.mjs';

const builtInMappings = { handlebars: 'html', php: 'html' };
const mappedTargets = new Set('html jade slim haml xml xsl css scss sass less stylus javascriptreact typescriptreact'.split(' '));
const supportedScriptTypes = new Set([
  'text/html', 'text/plain', 'text/x-template', 'text/ng-template', 'text/x-handlebars-template',
]);
const hexColor = /^#[\da-f]*$/i;
const parseHtml = htmlMatcher.default;
const parseCss = cssParser.default;
const maximumSnippetBytes = 128 * 1024;
let customizationsActive = false;

const fileSystem = {
  async stat(uri) {
    if (uri.scheme !== 'file') throw new Error('Expected a local Emmet extension directory');
    const info = await stat(uri.fsPath);
    return { type: info.isDirectory() ? helper.FileType.Directory : helper.FileType.File };
  },
  async readFile(uri) {
    if (uri.scheme !== 'file') throw new Error('Expected a local Emmet snippet file');
    const metadata = await stat(uri.fsPath);
    if (!metadata.isFile() || metadata.size > maximumSnippetBytes) {
      throw new Error('Emmet snippet file exceeds its size limit');
    }
    const file = await open(uri.fsPath, 'r');
    try {
      const contents = Buffer.alloc(maximumSnippetBytes + 1);
      const { bytesRead } = await file.read(contents);
      if (bytesRead > maximumSnippetBytes) throw new Error('Emmet snippet file exceeds its size limit');
      return contents.subarray(0, bytesRead);
    } finally {
      await file.close();
    }
  },
};

function syntaxFor(language, settings) {
  if (settings.excludeLanguages?.includes(language)) return undefined;
  const overrides = { ...builtInMappings, ...settings.includeLanguages };
  const target = Object.hasOwn(overrides, language) ? overrides[language] : undefined;
  const mapped = mappedTargets.has(target);
  const mode = mapped ? target : language;
  const syntax = helper.getEmmetMode(mode, settings.excludeLanguages);
  return syntax ? { syntax, mapped } : undefined;
}

function configuration(syntax, settings) {
  const syntaxProfiles = { ...settings.syntaxProfiles };
  if (['jsx', 'xml', 'xsl'].includes(syntax)) {
    const current = syntaxProfiles[syntax] ?? {};
    if (typeof current === 'object' && !Object.hasOwn(current, 'self_closing_tag') &&
        !Object.hasOwn(current, 'selfClosingStyle')) {
      syntaxProfiles[syntax] = { ...current, selfClosingStyle: syntax === 'jsx' ? 'xhtml' : 'xml' };
    }
  }
  return {
    preferences: settings.preferences,
    variables: settings.variables,
    syntaxProfiles,
    showExpandedAbbreviation: settings.showExpandedAbbreviation,
    showAbbreviationSuggestions: settings.showAbbreviationSuggestions,
    showSuggestionsAsSnippets: settings.showSuggestionsAsSnippets,
  };
}

function childAt(root, offset) {
  let parent = root;
  for (;;) {
    const child = parent?.children?.find(item => item.start <= offset && offset <= item.end);
    if (!child) return parent === root ? undefined : parent;
    parent = child;
  }
}

function stylesheetRoot(doc, source, offset, syntax, enabled) {
  if (enabled !== false && doc.lineCount > 1000 && syntax === 'css') {
    const open = source.lastIndexOf('{', offset - 1);
    const previousClose = source.lastIndexOf('}', offset - 1);
    const close = source.indexOf('}', offset);
    if (open > previousClose && close >= offset) {
      const start = previousClose + 1;
      const region = source.slice(start, close + 1);
      // A single rule with no quoted braces or comments can be parsed in place.
      // Other contexts use the complete bounded snapshot.
      if (region.length <= 5000 && !/['"\\]|\/\*/.test(region) &&
          !region.slice(open - start + 1, -1).includes('{') &&
          source.lastIndexOf('/*', start) <= source.lastIndexOf('*/', start)) {
        return parseCss(' '.repeat(start) + region);
      }
    }
  }
  return parseCss(source);
}

function sourceNode(syntax, language, settings, doc, source, offset, completion) {
  if (helper.isStyleSheet(syntax)) {
    const root = stylesheetRoot(doc, source, offset, syntax, settings.optimizeStylesheetParsing);
    return { syntax, root, node: childAt(root, offset) };
  }
  if (syntax !== 'html' && syntax !== 'xml' && syntax !== 'jsx') return { syntax };
  const root = parseHtml(source);
  const node = childAt(root, offset);
  if (language === 'html' && node?.type === 'tag') {
    const style = node.attributes.find(attribute => attribute.name.toString() === 'style');
    if (style?.value && style.value.start <= offset && offset <= style.value.end) {
      return { syntax: 'css' };
    }
    if (node.name === 'style' && node.open?.end <= offset && offset <= node.close?.start) {
      const embedded = parseCss(' '.repeat(node.open.end) + source.slice(node.open.end, node.close.start));
      return { syntax: 'css', root: embedded, node: childAt(embedded, offset) };
    }
    if (node.name === 'script') {
      const type = node.attributes.find(item => item.name.toString() === 'type')?.value.toString() ?? '';
      if (supportedScriptTypes.has(type)) return { syntax };
      if ((!type && !completion || type === 'application/javascript' || type === 'text/javascript') &&
          syntaxFor('javascript', settings)) return { syntax };
      return undefined;
    }
  }
  return { syntax, root, node, checkMarkup: true };
}

function validLocation(context, doc, source, offset, range) {
  const { syntax, root, node } = context;
  if (helper.isStyleSheet(syntax)) {
    if (root?.comments?.some(comment => comment.start <= offset && offset <= comment.end)) return false;
    const abbreviation = doc.getText(range);
    if (!node || abbreviation.startsWith('@')) return true;
    const colorOrImportant = hexColor.test(abbreviation) || abbreviation === '!';
    if (node.type === 'property' && !['sass', 'stylus'].includes(syntax)) {
      if (node.parent && !['rule', 'at-rule'].includes(node.parent.type)) return false;
      if (node.separatorToken && offset >= node.separatorToken.end &&
          offset <= (node.terminatorToken?.start ?? offset) && !abbreviation.includes(':')) {
        return colorOrImportant;
      }
      if (colorOrImportant) return false;
    }
    if (node.type !== 'rule' && node.type !== 'at-rule') return true;
    if (offset > node.contentStartToken?.end) return true;
    if (!node.selectorToken || !['rule', 'at-rule'].includes(node.parent?.type)) return false;
    const start = doc.positionAt(node.selectorToken.start);
    return doc.positionAt(offset).line !== doc.positionAt(node.selectorToken.end).line &&
      start.line === range.start.line && start.character === range.start.character;
  }
  if (!context.checkMarkup) return true;

  let start = 0;
  if (node) {
    if (node.type !== 'tag' || !node.open || !node.close ||
        offset < node.open.end || offset > node.close.start) return false;
    start = node.open.end;
    for (const child of node.children ?? []) {
      if (child.end > offset) break;
      start = child.end;
    }
  }
  const end = doc.offsetAt(range.start);
  const preceding = source.slice(Math.max(start, end - 500), end);
  if (!preceding.trim()) return true;
  if (preceding.endsWith('<')) return false;
  for (let index = preceding.length - 1; index >= 0; index--) {
    const character = preceding[index];
    if (character !== '<' && character !== '>') continue;
    if (index > 0 && preceding[index - 1] === '\\') continue;
    return character === '>';
  }
  return true;
}

function extract(doc, source, position, selection, syntax, completion) {
  if (!completion && selection.start < selection.end) {
    const selected = helper.extractAbbreviationFromText(source.slice(selection.start, selection.end), syntax);
    if (selected) {
      return { ...selected, abbreviationRange: {
        start: doc.positionAt(selection.start),
        end: doc.positionAt(selection.end),
      } };
    }
    return undefined;
  }
  if (!completion && syntax === 'html') {
    const line = source.slice(doc.offsetAt({ line: position.line, character: 0 }), selection.end);
    const tag = /<(\w+)$/.exec(line);
    if (tag) {
      return { abbreviation: tag[1], abbreviationRange: {
        start: doc.positionAt(selection.end - tag[0].length),
        end: position,
      } };
    }
  }
  return helper.extractAbbreviation(doc, position, completion
    ? { lookAhead: !helper.isStyleSheet(syntax), syntax: helper.isStyleSheet(syntax) ? 'stylesheet' : 'markup' }
    : { lookAhead: false });
}

function validSelection(selection, source) {
  return Number.isInteger(selection?.start) && Number.isInteger(selection?.end) &&
    selection.start >= 0 && selection.start <= selection.end && selection.end <= source.length;
}

function formattedSnippet(template, doc, source, position, indentation) {
  if (typeof indentation !== 'string' || !/^( {1,32}|\t)$/.test(indentation)) return template;
  const lineStart = doc.offsetAt({ line: position.line, character: 0 });
  const base = /^[ \t]*/.exec(source.slice(lineStart, doc.offsetAt(position)))[0];
  return template.replace(/\n(\t*)/g, (_, tabs) => '\n' + base + indentation.repeat(tabs.length));
}

export async function executeEmmet(request, cancellation) {
  const { source, language, settings = {}, selections, mode } = request;
  const completion = mode === 'complete';
  if (typeof source !== 'string' || source.length > 1024 * 1024 ||
      !Array.isArray(selections) || selections.length === 0 || selections.length > 64 ||
      (completion && selections.length !== 1)) return [];

  if (mode === 'evaluateMathExpression') {
    return selections.every(selection => validSelection(selection, source))
      ? calculate(source, selections) : [];
  }
  const languageMode = syntaxFor(language, settings);
  if (!languageMode || completion && (settings.showExpandedAbbreviation === 'never' ||
      (languageMode.mapped || languageMode.syntax === 'jsx') &&
      settings.showExpandedAbbreviation !== 'always')) return [];

  const paths = Array.isArray(settings.extensionsPath)
    ? settings.extensionsPath.filter(item => typeof item === 'string').slice(0, 8)
    : [];
  if (paths.length || customizationsActive) {
    customizationsActive = paths.length > 0;
    try {
      const roots = (settings.workspaceRoots ?? []).slice(0, 8).map(root => URI.file(root));
      await helper.updateExtensionsPath(paths, fileSystem, roots.length ? roots : undefined, URI.file(homedir()));
    } catch {
      // Invalid customization files leave the stock abbreviation set available.
    }
  }

  const doc = TextDocument.create('untitled:emmet', language, 0, source);
  if (!completion && mode !== 'expand') {
    if (!selections.every(selection => validSelection(selection, source))) return [];
    const { syntax } = languageMode;
    try {
      if (mode === 'updateImageSize' || mode === 'reflectCSSValue') {
        return await styleEdits(request, helper.isStyleSheet(syntax), childAt, cancellation);
      }
      if (isNavigation(mode)) return navigateEmmet(request, doc, syntax);
      return planTagActions(request, doc, syntax, configuration(syntax, settings), childAt);
    } catch {
      // Incomplete markup and invalid abbreviations cannot produce partial edits.
      return [];
    }
  }
  const results = [];
  for (const selection of selections) {
    if (!validSelection(selection, source)) continue;
    const position = doc.positionAt(selection.end);
    const preceding = source.slice(doc.offsetAt({ line: position.line, character: 0 }), selection.end);
    if (completion && preceding.trimStart().startsWith('//')) continue;
    const context = sourceNode(languageMode.syntax, language, settings, doc, source, selection.end, completion);
    if (!context) continue;
    const { syntax } = context;
    const extracted = extract(doc, source, position, selection, syntax, completion);
    if (!extracted || !helper.isAbbreviationValid(syntax, extracted.abbreviation) ||
        !completion && helper.isStyleSheet(syntax) && extracted.abbreviation.endsWith(':') ||
        !validLocation(context, doc, source, selection.end, extracted.abbreviationRange)) continue;

    const config = configuration(syntax, settings);
    if (completion) {
      const abbreviation = extracted.abbreviation;
      if (['javascript', 'typescript', 'javascriptreact', 'typescriptreact'].includes(language)) {
        if (abbreviation.startsWith('this.') || /\[[^\]=]*\]/.test(abbreviation)) return [];
        if (!/[>*+]/.test(abbreviation)) {
          const name = abbreviation.split('.')[0];
          const declarations = source.matchAll(
            /\b(?:const|let|var|function|class|interface|type|enum|namespace)\s+([$\w]+)/g,
          );
          if ((request.symbols ?? []).includes(name)) return [];
          for (const declaration of declarations) {
            if (declaration[1] === name) return [];
          }
        }
      }
      const items = helper.doComplete(doc, position, syntax, config)?.items ?? [];
      return items.slice(0, 100).map(item => {
        const edit = item.textEdit;
        return {
          ...item,
          textEdit: {
            ...edit,
            newText: formattedSnippet(edit.newText, doc, source, edit.range.start, settings.indentation),
          },
        };
      });
    }

    const bounds = extracted.abbreviationRange;
    try {
      const template = helper.expandAbbreviation(extracted.abbreviation,
        helper.getExpandOptions(syntax, config, extracted.filter));
      if (template) results.push({
        start: doc.offsetAt(bounds.start),
        end: doc.offsetAt(bounds.end),
        template: formattedSnippet(template, doc, source, bounds.start, settings.indentation),
      });
    } catch {
      // An incomplete abbreviation cannot mutate the document.
    }
  }
  return results;
}

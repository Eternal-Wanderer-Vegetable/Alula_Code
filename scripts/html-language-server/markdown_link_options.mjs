const levels = new Set(['ignore', 'hint', 'warning', 'error']);
const headerModes = new Set(['never', 'onDoubleHash', 'onSingleOrDoubleHash']);
const extensionStyles = new Set(['auto', 'includeExtension', 'removeExtension']);

export function markdownLinkOptions(settings = {}) {
  const severity = (name, fallback) => {
    const value = settings['validate.' + name];
    return levels.has(value) ? value : fallback;
  };
  const headerMode = settings['suggest.paths.includeWorkspaceHeaderCompletions'];
  const extensionStyle = settings.preferredMdPathExtensionStyle;
  const fragmentLevel = severity('fragmentLinks.enabled', 'warning');
  const fragmentInFile = settings['validate.fileLinks.markdownFragmentLinks'];
  const ignore = settings['validate.ignoredLinks'];
  return {
    occurrencesHighlight: settings['occurrencesHighlight.enabled'] === true,
    suggestPaths: settings['suggest.paths.enabled'] !== false,
    includeWorkspaceHeaderCompletions: headerModes.has(headerMode) ? headerMode : 'onDoubleHash',
    preferredMdPathExtensionStyle: extensionStyles.has(extensionStyle) ? extensionStyle : 'auto',
    validateLinks: settings['validate.enabled'] === true,
    diagnostics: {
      validateReferences: severity('referenceLinks.enabled', 'warning'),
      validateFragmentLinks: fragmentLevel,
      validateFileLinks: severity('fileLinks.enabled', 'warning'),
      validateMarkdownFileLinkFragments: levels.has(fragmentInFile) ? fragmentInFile : fragmentLevel,
      validateUnusedLinkDefinitions: severity('unusedLinkDefinitions.enabled', 'hint'),
      validateDuplicateLinkDefinitions: severity('duplicateLinkDefinitions.enabled', 'warning'),
      ignoreLinks: Array.isArray(ignore) ? ignore.filter(glob => typeof glob === 'string') : [],
    },
  };
}

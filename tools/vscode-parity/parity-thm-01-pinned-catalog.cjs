// Run in the fixed Code-OSS configuration-editing extension host.
const assert = require('node:assert/strict');
const { writeFile } = require('node:fs/promises');
const { isAbsolute, relative, resolve, sep } = require('node:path');
const vscode = require('vscode');

suite('parity-thm-01 packaged theme catalog', () => {
  test('reads localized bundled extension manifests and workbench defaults', async () => {
    const checkout = process.env.ALULA_THM01_REFERENCE;
    const output = process.env.ALULA_THM01_PACKAGED;
    assert.ok(checkout && output, 'Provide the reference checkout and evidence path.');
    const extensionsRoot = resolve(checkout, 'extensions');
    const themes = [];
    for (const extension of vscode.extensions.all) {
      const folder = relative(extensionsRoot, extension.extensionUri.fsPath);
      if (!folder || folder.startsWith('..') || isAbsolute(folder)) continue;
      for (const theme of extension.packageJSON.contributes?.themes ?? []) {
        const label = theme.label;
        assert.ok(label && !label.startsWith('%'), extension.id);
        themes.push({
          id: theme.id || label,
          label,
          uiTheme: theme.uiTheme,
          path: relative(extensionsRoot, resolve(extension.extensionUri.fsPath, theme.path))
            .split(sep).join('/'),
        });
      }
    }
    assert.ok(themes.length > 0, 'The packaged extension host exposed no color themes.');
    const config = vscode.workspace.getConfiguration('workbench');
    const defaults = {
      vs: config.inspect('preferredLightColorTheme')?.defaultValue,
      'vs-dark': config.inspect('preferredDarkColorTheme')?.defaultValue,
      'hc-black': config.inspect('preferredHighContrastColorTheme')?.defaultValue,
      'hc-light': config.inspect('preferredHighContrastLightColorTheme')?.defaultValue,
    };
    const selectedDefault = config.inspect('colorTheme')?.defaultValue;
    for (const value of [...Object.values(defaults), selectedDefault]) {
      assert.ok(themes.some(theme => theme.id === value), String(value));
    }
    await writeFile(output, JSON.stringify({ themes, defaults, selectedDefault }, null, 2) + '\n');
  });
});

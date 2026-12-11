import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request

from playwright.sync_api import sync_playwright

output = Path(sys.argv[1]).resolve()
output.mkdir(parents=True, exist_ok=True)
scratch = Path(tempfile.mkdtemp(prefix='code-oss-theme-', dir=output))
reference = Path(sys.argv[2]).resolve()
repo = Path.cwd()
source_ref = json.loads((repo / 'docs/plans/vscode-builtin-manifests.json').read_text(encoding='utf-8'))['sourceRef']
assert subprocess.check_output(['git', '-C', reference, 'rev-parse', 'HEAD'], text=True).strip() == source_ref
profile = scratch / 'profile'
user = profile / 'User'
user.mkdir(parents=True, exist_ok=True)
extensions = scratch / 'extensions'
extensions.mkdir(exist_ok=True)
workspace = scratch / 'theme-samples'
workspace.mkdir(exist_ok=True)
(workspace / 'seed.txt').write_text('Reference workspace.\n', encoding='utf-8')
settings_path = user / 'settings.json'
fixtures = repo / 'app/test/fixtures'
settings_path.write_bytes((fixtures / 'generated_color_theme.settings.json').read_bytes())

with socket.socket() as probe:
    probe.bind(('127.0.0.1', 0))
    port = probe.getsockname()[1]
base = f'http://127.0.0.1:{port}'
env = os.environ | {'USERPROFILE': str(scratch), 'APPDATA': str(scratch / 'AppData/Roaming'),
                    'LOCALAPPDATA': str(scratch / 'AppData/Local'), 'NODE_ENV': 'development',
                    'VSCODE_DEV': '1', 'VSCODE_CLI': '1'}
args = [
    str(reference / '.build/electron/Code - OSS.exe'), str(reference), str(workspace),
    '--new-window', '--locale=en', '--disable-workspace-trust', '--disable-updates',
    '--skip-welcome', '--skip-release-notes', f'--user-data-dir={profile}', f'--extensions-dir={extensions}',
    f'--remote-debugging-port={port}', '--remote-debugging-address=127.0.0.1',
]
with (scratch / 'reference.log').open('wb') as log, sync_playwright() as playwright:
    process = subprocess.Popen(args, cwd=reference, env=env, stdout=log, stderr=log)
    try:
        for _ in range(240):
            try:
                with urllib.request.urlopen(base + '/json/list', timeout=1) as response:
                    targets = json.load(response)
                if any(target['type'] == 'page' and 'workbench' in target['url'] for target in targets):
                    break
            except OSError:
                pass
            time.sleep(.25)
        else:
            raise RuntimeError('Code OSS window did not become ready')
        browser = playwright.chromium.connect_over_cdp(base, no_defaults=True)
        page = next(page for context in browser.contexts for page in context.pages
                    if 'workbench' in page.url)
        page.locator('.part.statusbar').wait_for(timeout=90000)
        page.bring_to_front()
        page.context.new_cdp_session(page).send('Emulation.setFocusEmulationEnabled', {'enabled': True})
        page.add_locator_handler(page.locator('.onboarding-a-overlay'),
                                 lambda overlay: overlay.get_by_role('button', name='Close').click())
        quick = page.locator('.quick-input-widget input').first
        rows = page.locator('.quick-input-list .monaco-list-row')
        def command(title):
            close = page.locator('.onboarding-a-close-btn')
            for _ in range(25):
                if close.is_visible():
                    close.click()
                    close.wait_for(state='hidden')
                if quick.is_visible():
                    break
                page.keyboard.press('F1')
                page.wait_for_timeout(500)
            quick.wait_for(timeout=5000)
            quick.fill('>' + title)
            entry = rows.filter(has_text=title.split(': ')[-1]).first
            entry.wait_for()
            entry.click()
            quick.wait_for(state='hidden')

        page.locator('.explorer-folders-view').get_by_text('seed.txt', exact=True).dblclick()
        page.locator('.tabs-container .tab.active', has_text='seed.txt').wait_for()
        command('Developer: Generate Color Theme From Current Settings')
        page.locator('.tabs-container .tab.active', has_text='Untitled').wait_for()
        print('Generated developer theme tab.', flush=True)
        registry = page.evaluate("""async () => {
            const root = location.href.split('/out/vs/')[0] + '/out/vs/';
            const { getColorRegistry } = await import(root + 'platform/theme/common/colorRegistry.js');
            const { Color } = await import(root + 'base/common/color.js');
            const schemes = ['light', 'dark', 'hcDark', 'hcLight'];
            function recipe(value) {
                if (value == null || typeof value === 'string') return value ?? null;
                if (value instanceof Color) {
                    const {r,g,b,a} = value.rgba;
                    return [(r << 16) | (g << 8) | b, a];
                }
                switch (value.op) {
                    case 0: return ['lightness', recipe(value.value), -value.factor];
                    case 1: return ['lightness', recipe(value.value), value.factor];
                    case 2: return ['alpha', recipe(value.value), value.factor];
                    case 3: return ['opaque', recipe(value.value), recipe(value.background)];
                    case 4: return ['oneOf', value.values.map(recipe)];
                    case 5: return ['lessProminent', recipe(value.value), recipe(value.background), value.factor, value.transparency];
                    case 6: return ['defined', value.if, recipe(value.then), recipe(value.else)];
                    case 7: return ['mix', recipe(value.color), recipe(value.with), value.ratio ?? .5];
                    default: throw new Error('Unsupported color value ' + JSON.stringify(value));
                }
            }
            const colors = getColorRegistry().getColors().sort((a,b) => a.id < b.id ? -1 : a.id === b.id ? 0 : 1);
            return {
               colors: Object.fromEntries(colors.map(({id, defaults}) =>
                 [id, schemes.map(scheme => recipe(defaults && typeof defaults === 'object' && 'light' in defaults ? defaults[scheme] : defaults))])),
               deprecated: colors.filter(c => !!c.deprecationMessage).map(c => c.id),
               transparent: colors.filter(c => c.needsTransparency).map(c => c.id),
            };
        }""")
        schemas = page.evaluate("""async () => {
            const root = location.href.split('/out/vs/')[0] + '/out/vs/';
            const { Registry } = await import(root + 'platform/registry/common/platform.js');
            const { Extensions } = await import(root + 'platform/jsonschemas/common/jsonContributionRegistry.js');
            const schemas = Registry.as(Extensions.JSONContribution).getSchemaContributions().schemas;
            const config = await import(root + 'platform/configuration/common/configurationRegistry.js');
            const settings = Registry.as(config.Extensions.Configuration).getConfigurationProperties();
            const keys = ['workbench.colorCustomizations', 'editor.tokenColorCustomizations',
                          'editor.semanticTokenColorCustomizations'];
            const definitions = ['workbench-colors', 'textmate-colors', 'token-styling']
                .map(name => 'vscode://schemas/' + name);
            return {
                ...Object.fromEntries(definitions.map(id => [id, schemas[id]])),
                'vscode://schemas/settings/theme-fixture': {
                    type: 'object', properties: Object.fromEntries(keys.map(key => [key, settings[key]]))
                }
            };
        }""")
        (scratch / 'settings-schema.json').write_text(json.dumps(schemas), encoding='utf-8')
        assert len(registry['colors']) == 997, len(registry['colors'])
        (scratch / 'color-registrations.json').write_text(
            json.dumps({'sourceRef': source_ref, **registry}, ensure_ascii=False, separators=(',', ':')) + '\n',
            encoding='utf-8'
        )
        print('Registry entries', len(registry['colors']), flush=True)
        page.keyboard.press('Control+s')
        quick.wait_for(timeout=15000)
        saved = workspace / 'generated-color-theme.json'
        quick.fill(str(saved))
        page.keyboard.press('Enter')
        for _ in range(40):
            if saved.is_file():
                break
            page.wait_for_timeout(250)
        else:
            print(quick.input_value(), rows.all_text_contents(), flush=True)
            raise RuntimeError('Generated document was not written')
        reference_text = saved.read_text(encoding='utf-8-sig')
        assert 'vscode://schemas/color-theme' in reference_text
        assert 'semanticTokenColors' not in reference_text
        (scratch / 'generated-color-theme.jsonc').write_text(reference_text, encoding='utf-8', newline='\n')
        print('Saved reference theme', len(reference_text), 'characters.', flush=True)
    finally:
        process.terminate()
        process.wait(timeout=15)

registry_data = {'sourceRef': source_ref, **registry}
quote = lambda value: json.dumps(value, ensure_ascii=False, separators=(', ', ': '))
lines = [
    '// dart format off',
    '// Generated from the native Code OSS color registry. Do not edit.',
    '// Source: ' + source_ref,
    '',
    'const themeColorRecipes = <String, List<Object?>>{',
    *(f'  {quote(key)}: {quote(recipes)},' for key, recipes in registry_data['colors'].items()),
    '};',
    '',
    'const themeDeprecatedColors = <String>{',
    *(f'  {quote(key)},' for key in registry_data['deprecated']),
    '};',
    '',
    'const themeTransparentColors = <String>{',
    *(f'  {quote(key)},' for key in registry_data['transparent']),
    '};',
    '',
]
registry_source = '\n'.join(lines)
registry_path = output / 'generated_theme_color_registry.g.dart'
registry_path.write_text(registry_source, encoding='utf-8', newline='\n')
(output / 'generated-color-theme.jsonc').write_text(reference_text, encoding='utf-8', newline='\n')
(output / 'settings-schema.json').write_text(json.dumps(schemas), encoding='utf-8')
(output / 'native-settings.json').write_bytes(settings_path.read_bytes())
if '--check' in sys.argv[3:]:
    committed = repo / 'app/lib/workbench/generated_theme_color_registry.g.dart'
    assert registry_source == committed.read_text(encoding='utf-8'), registry_path
    assert reference_text == (fixtures / 'generated_color_theme.reference.jsonc').read_text(encoding='utf-8')
print('Generated native theme and registry in', output)

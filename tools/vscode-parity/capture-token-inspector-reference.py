import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import time
import urllib.request

from playwright.sync_api import sync_playwright

scratch = Path(sys.argv[1]).resolve()
reference = Path(sys.argv[2]).resolve()
repo = Path.cwd()
source_ref = json.loads((repo / 'docs/plans/vscode-builtin-manifests.json').read_text(encoding='utf-8'))['sourceRef']
assert subprocess.check_output(['git', '-C', reference, 'rev-parse', 'HEAD'], text=True).strip() == source_ref
profile = scratch / 'reference-profile'
user = profile / 'User'
user.mkdir(parents=True, exist_ok=True)
extensions = scratch / 'reference-extensions'
extensions.mkdir(exist_ok=True)
fixture = scratch / 'semantic-provider'
fixture.mkdir(exist_ok=True)
workspace = scratch / 'reference-project'
workspace.mkdir(exist_ok=True)
jsonc = json.loads((repo / 'app/test/fixtures/editor_textmate_customizations.json').read_text(encoding='utf-8'))['text']
(workspace / 'nested.jsonc').write_text(jsonc, encoding='utf-8')
(workspace / 'scope-semantic.rs').write_text('// 🍎\nfn demo() {}\n', encoding='utf-8')
(fixture / 'package.json').write_text(json.dumps({
    'name': 'inspector-fixture', 'version': '0.0.1', 'publisher': 'alula-parity',
    'engines': {'vscode': '^1.96.0'}, 'activationEvents': ['onLanguage:rust'],
    'main': './extension.js',
}), encoding='utf-8')
(fixture / 'extension.js').write_text("""
const vscode = require('vscode');
exports.activate = ctx => ctx.subscriptions.push(
  vscode.languages.registerDocumentSemanticTokensProvider(
    {language: 'rust', scheme: 'file'}, {
      provideDocumentSemanticTokens(document) {
        if (!document.fileName.endsWith('scope-semantic.rs')) return;
        return new vscode.SemanticTokens(new Uint32Array([1, 3, 4, 0, 3]));
      }
    },
    new vscode.SemanticTokensLegend(['function'], ['static', 'readonly'])
  )
);
""", encoding='utf-8')
(user / 'settings.json').write_text(json.dumps({
    'workbench.startupEditor': 'none', 'telemetry.telemetryLevel': 'off',
    'security.workspace.trust.enabled': False, 'workbench.colorTheme': 'Dark+',
    'editor.semanticHighlighting.enabled': True,
    'editor.semanticTokenColorCustomizations': {
        'rules': {'function.readonly.static:rust': {'foreground': '#fd6040', 'fontStyle': 'bold italic'}},
    },
}), encoding='utf-8')
(user / 'keybindings.json').write_text(json.dumps([
    {'key': 'f9', 'command': 'editor.action.inspectTMScopes'},
    {'key': 'f8', 'command': 'workbench.action.closeWindow'},
]), encoding='utf-8')

def wait(probe):
    for _ in range(200):
        try:
            if result := probe():
                return result
        except OSError:
            pass
        time.sleep(.25)
    raise RuntimeError('Reference did not become ready')

with socket.socket() as listen:
    listen.bind(('127.0.0.1', 0))
    port = listen.getsockname()[1]
base = f'http://127.0.0.1:{port}'
env = os.environ | {'USERPROFILE': str(scratch), 'APPDATA': str(scratch / 'AppData/Roaming'),
                    'LOCALAPPDATA': str(scratch / 'AppData/Local'), 'NODE_ENV': 'development',
                    'VSCODE_DEV': '1', 'VSCODE_CLI': '1'}
args = [
    str(reference / '.build/electron/Code - OSS.exe'), str(reference), str(workspace),
    '--new-window', '--locale=en', '--disable-workspace-trust', '--disable-updates',
    '--skip-release-notes', f'--user-data-dir={profile}', f'--extensions-dir={extensions}',
    f'--extensionDevelopmentPath={fixture}', f'--remote-debugging-port={port}',
    '--remote-debugging-address=127.0.0.1',
]
result = {}
with (scratch / 'reference.log').open('wb') as log, sync_playwright() as playwright:
    process = subprocess.Popen(args, cwd=reference, env=env, stdout=log, stderr=log)
    try:
        def workbench_ready():
            with urllib.request.urlopen(base + '/json/list', timeout=1) as response:
                targets = json.load(response)
            return any(target['type'] == 'page' and 'workbench' in target['url']
                       for target in targets)

        wait(workbench_ready)
        browser = playwright.chromium.connect_over_cdp(base, no_defaults=True)
        page = next(page for context in browser.contexts for page in context.pages
                    if 'workbench' in page.url)
        page.locator('.part.statusbar').wait_for(timeout=90000)
        page.bring_to_front()
        page.context.new_cdp_session(page).send(
            'Emulation.setFocusEmulationEnabled', {'enabled': True}
        )
        page.add_locator_handler(
            page.locator('.onboarding-a-overlay'),
            lambda overlay: overlay.get_by_role('button', name='Close').click(),
        )
        inspector = page.locator('.token-inspect-widget')
        quick = page.locator('.quick-input-widget input').first

        def open_file(name):
            explorer = page.locator('.explorer-folders-view')
            explorer.get_by_text(name, exact=True).dblclick(timeout=30000)
            page.locator('.tabs-container .tab.active', has_text=name).wait_for(timeout=20000)

        def cursor(position):
            page.keyboard.press('Control+g')
            quick.wait_for()
            quick.fill(position)
            page.keyboard.press('Enter')
            quick.wait_for(state='hidden')
            page.wait_for_timeout(200)

        def snapshot():
            return inspector.evaluate(
                """widget => ({
                  token: widget.querySelector('.tiw-token')?.childNodes[0]?.textContent,
                  length: widget.querySelector('.tiw-token-length')?.textContent,
                  rows: [...widget.querySelectorAll('tr')].map(row => Array.from(row.querySelectorAll('td'), c => c.innerText))
                })"""
            )

        def inspect(key, position, expected):
            cursor(position)
            page.keyboard.press('F1')
            quick.wait_for()
            quick.fill('>Developer: Inspect Editor Tokens and Scopes')
            page.locator('.quick-input-list .monaco-list-row', has_text='Inspect Editor Tokens and Scopes').first.wait_for()
            page.keyboard.press('Enter')
            inspector.locator('.tiw-token').wait_for(timeout=12000)
            assert expected in inspector.locator('.tiw-token').inner_text()
            result[key] = snapshot()

        open_file('nested.jsonc')
        inspect('nested', ':4:8', 'label')
        settings_path = user / 'settings.json'
        settings_content = settings_path.read_text(encoding='utf-8')
        monokai = json.loads(settings_content)
        monokai['workbench.colorTheme'] = 'Monokai'
        settings_path.write_text(json.dumps(monokai), encoding='utf-8')
        inspector.get_by_text('#272822', exact=True).wait_for(timeout=12000)
        result['nestedMonokai'] = snapshot()
        settings_path.write_text(settings_content, encoding='utf-8')
        inspector.get_by_text('#1E1E1E', exact=True).wait_for(timeout=12000)
        page.keyboard.press('Escape')
        inspector.wait_for(state='detached')
        inspect('whitespace', ':4:2', '····')
        open_file('scope-semantic.rs')
        inspector.wait_for(state='detached')
        page.wait_for_timeout(1500)
        inspect('semantic', ':2:5', 'demo')
        assert any(row == ['modifiers', 'static readonly'] for row in result['semantic']['rows']), result['semantic']
        page.keyboard.press('Escape')
        inspector.wait_for(state='detached')
        page.keyboard.press('F8')
    finally:
        try:
            process.wait(timeout=4)
        except subprocess.TimeoutExpired:
            process.terminate()
            process.wait(timeout=15)
snapshot = {'sourceRef': source_ref, 'cases': result}
output = json.dumps(snapshot, indent=2, ensure_ascii=False) + '\n'
(scratch / 'reference-inspector.json').write_text(output, encoding='utf-8')
if '--check' in sys.argv[3:]:
    expected = json.loads((repo / 'app/test/fixtures/token_scope_inspector.json').read_text(encoding='utf-8'))
    assert snapshot == expected, 'Native Code OSS token inspector fixture differs'
print(f'Captured {len(result)} native Code OSS inspector states.')

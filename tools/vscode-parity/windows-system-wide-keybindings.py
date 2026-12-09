"""Verify Windows system-wide shortcuts against a built Alula Release runner."""

import argparse
import ctypes
from ctypes import wintypes
import json
import os
from pathlib import Path
from runpy import run_path
import subprocess
import tempfile
import time

import win32api as api
import win32con as con
import win32gui as gui
import win32process as window_process

helpers = run_path(str(Path(__file__).with_name('windows-fs-04-native-import.py')))
activate = helpers['activate']
press = helpers['press']
wait_for = helpers['wait_for']
window_for = helpers['window_for']

user32 = ctypes.WinDLL('user32', use_last_error=True)
user32.RegisterHotKey.argtypes = [wintypes.HWND, ctypes.c_int, wintypes.UINT, wintypes.UINT]
user32.RegisterHotKey.restype = wintypes.BOOL
user32.UnregisterHotKey.argtypes = [wintypes.HWND, ctypes.c_int]
user32.UnregisterHotKey.restype = wintypes.BOOL
MODIFIERS = con.MOD_CONTROL | con.MOD_SHIFT | con.MOD_ALT
HOTKEY_CONFLICT = 1409


def taken(key):
    probe_id = 0x201
    if user32.RegisterHotKey(None, probe_id, MODIFIERS, key):
        assert user32.UnregisterHotKey(None, probe_id)
        return False
    error = ctypes.get_last_error()
    assert error == HOTKEY_CONFLICT, f'Unexpected RegisterHotKey error {error}'
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('exe', type=Path)
    parser.add_argument('evidence_dir', type=Path)
    args = parser.parse_args()
    args.evidence_dir.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix='system-wide-', dir=args.evidence_dir.resolve()))
    run_probe(args.exe.resolve(strict=True), work)


def run_probe(exe, work):
    settings = work / '.alula'
    settings.mkdir()
    (settings / 'settings.json').write_text(json.dumps({
        'window.openFilesInNewWindow': 'off',
        'security.workspace.trust.untrustedFiles': 'open',
    }), encoding='utf-8')
    keys = settings / 'keybindings.json'
    history = settings / 'session.json.recent-history'
    session = settings / 'session.json'
    first, duplicate, conflicted, fallback = [
        work / f'{name}.txt'
        for name in ['first', 'duplicate', 'conflicted', 'fallback']
    ]
    for path in (first, duplicate, conflicted, fallback):
        path.write_text(f'{path.stem}\n', encoding='utf-8')

    def open_binding(key, path):
        return {
            'key': key, 'command': 'file.openRecent',
            'when': 'editorTextFocus && fixtureNever',
            'args': {'path': str(path), 'kind': 'file'}, 'systemWide': True,
        }

    rules = [
        open_binding('ctrl+alt+shift+f8', first),
        open_binding('ctrl+shift+alt+f8', duplicate),
        open_binding('ctrl+alt+shift+f10', conflicted),
        {
            'key': 'ctrl+alt+shift+f9', 'command': 'workbench.action.moveEditorToNewWindow',
            'systemWide': True,
        },
        {
            'key': 'ctrl+alt+shift+f6',
            'command': 'workbench.action.toggleCompactAuxiliaryWindow',
            'systemWide': True,
        },
        {
            'key': 'ctrl+alt+shift+f7',
            'command': 'workbench.action.toggleLockedScrolling',
            'systemWide': True,
        },
    ]

    def write_rules(current, comment=''):
        updated = keys.with_suffix('.tmp')
        updated.write_text(comment + json.dumps(current), encoding='utf-8')
        updated.replace(keys)

    def files():
        if not history.is_file():
            return []
        record = json.loads(history.read_text(encoding='utf-8'))
        return [Path(path) for path in record['payload']['files']]

    def locked_scrolling():
        if not session.is_file():
            return None
        record = json.loads(session.read_text(encoding='utf-8'))
        return record['payload'].get('lockedScrolling')

    original_foreground = gui.GetForegroundWindow()
    external = gui.CreateWindow(
        'STATIC', 'Alula native hotkey fixture',
        con.WS_OVERLAPPEDWINDOW | con.WS_VISIBLE, 100, 100, 460, 220,
        0, 0, api.GetModuleHandle(None), None,
    )

    def send(key, foreground=external):
        activate(foreground)
        assert gui.GetForegroundWindow() == foreground
        time.sleep(0.15)
        press(con.VK_CONTROL, con.VK_MENU, con.VK_SHIFT, key)
        gui.PumpWaitingMessages()

    process = None
    blocker_id = 0x202
    blocker = False
    try:
        assert not taken(con.VK_F8), 'The fixture accelerator is already in use'
        blocker = bool(user32.RegisterHotKey(external, blocker_id, MODIFIERS, con.VK_F10))
        assert blocker, 'The fixture could not occupy Ctrl+Alt+Shift+F10'
        write_rules(rules)
        env = dict(os.environ, USERPROFILE=str(work))
        env.pop('HOME', None)
        env.pop('ALULA_WORKBENCH_WINDOW_OPEN', None)
        with (work / 'runner.log').open('w', encoding='utf-8') as log:
            process = subprocess.Popen([str(exe)], env=env, cwd=exe.parent,
                                       stdout=log, stderr=subprocess.STDOUT)
        main_window = wait_for(lambda: window_for(process.pid), 'Alula workbench')
        wait_for(lambda: taken(con.VK_F8), 'Alula registered F8')
        assert not taken(con.VK_F6), 'An auxiliary-only command was owned by the main window'

        send(con.VK_F8)
        opened = wait_for(lambda: files() if first in files() else None, 'first rule args')
        assert duplicate not in opened
        assert gui.GetForegroundWindow() == external
        print('Native F8 ran file.openRecent with first rule args and preserved foreground.')

        send(con.VK_F10)
        time.sleep(0.5)
        assert conflicted not in files()
        assert user32.UnregisterHotKey(external, blocker_id)
        blocker = False
        write_rules(rules, '// Retry after the other owner releases the accelerator.\n')
        wait_for(lambda: taken(con.VK_F10), 'the released F10 was retried')
        send(con.VK_F10)
        wait_for(lambda: conflicted in files(), 'unblocked F10 args')
        assert gui.GetForegroundWindow() == external
        print('Another process held F10, then the app retried after a configuration change.')

        wait_for(lambda: taken(con.VK_F9), 'Alula registered the auxiliary window shortcut')
        send(con.VK_F9)

        def foreground_editor_window():
            hwnd = gui.GetForegroundWindow()
            if (hwnd and hwnd != main_window and conflicted.name in gui.GetWindowText(hwnd)
                    and window_process.GetWindowThreadProcessId(hwnd)[1] == process.pid):
                return hwnd
            return None

        auxiliary = wait_for(foreground_editor_window, 'the command focused an auxiliary window')
        wait_for(lambda: taken(con.VK_F6), 'The auxiliary-only accelerator joined the union')
        wait_for(lambda: locked_scrolling() is False, 'The initial scroll state was written')
        send(con.VK_F7, auxiliary)
        wait_for(lambda: locked_scrolling() is True, 'Focused shared shortcut toggled once')
        assert gui.GetForegroundWindow() == auxiliary
        send(con.VK_F7)
        wait_for(lambda: locked_scrolling() is False, 'Background shared shortcut toggled once')
        assert gui.GetForegroundWindow() == external

        updated_rules = [open_binding('ctrl+alt+shift+f8', fallback), *rules[1:]]
        write_rules(updated_rules)
        time.sleep(1)
        send(con.VK_F8, auxiliary)
        wait_for(lambda: fallback in files(), 'Focused non-owner fell back to the main window')
        print('The shared key toggled once with an auxiliary in front and once in the background.')
        print('The main-only file command received its reloaded args with the auxiliary initially focused.')

        gui.PostMessage(auxiliary, con.WM_CLOSE, 0, 0)
        wait_for(lambda: not gui.IsWindow(auxiliary), 'the auxiliary window closed')
        wait_for(lambda: not taken(con.VK_F6), 'Closing the last auxiliary owner released F6')
        assert taken(con.VK_F7), 'Closing the auxiliary released the surviving main owner'
        send(con.VK_F7)
        wait_for(lambda: locked_scrolling() is True, 'The surviving owner handled the shared key')
        print('Closing the auxiliary released its unique key and preserved the shared key.')

        write_rules([])
        wait_for(lambda: not any(taken(key) for key in range(con.VK_F6, con.VK_F10 + 1)),
                 'deleted keys released')
        write_rules([rules[0]])
        wait_for(lambda: taken(con.VK_F8), 'F8 was registered again')
        gui.PostMessage(main_window, con.WM_CLOSE, 0, 0)
        assert process.wait(timeout=20) == 0
        assert not taken(con.VK_F8)
        print('Deleting rules and gracefully closing the workbench released the keys.')
    finally:
        if blocker:
            user32.UnregisterHotKey(external, blocker_id)
        if process is not None and process.poll() is None:
            process.terminate()
            process.wait(timeout=10)
        gui.DestroyWindow(external)
        if original_foreground and gui.IsWindow(original_foreground):
            try:
                gui.SetForegroundWindow(original_foreground)
            except Exception:
                pass


if __name__ == '__main__':
    main()

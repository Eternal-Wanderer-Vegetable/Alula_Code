#!/usr/bin/env python3
"""Exercise the release runner with a second X11 client and physical shortcuts."""

import argparse
import ctypes as c
import json
import os
from pathlib import Path
from runpy import run_path
import subprocess
import tempfile
import time

run_xdotool = run_path(str(Path(__file__).with_name('linux-native-dnd-input.py')))['run_xdotool']


class XError(c.Structure):
    _fields_ = [
        ('type', c.c_int), ('display', c.c_void_p), ('resource', c.c_ulong),
        ('serial', c.c_ulong), ('error', c.c_ubyte),
    ]


class ExternalWindow:
    def __init__(self):
        self.x11 = c.CDLL('libX11.so.6')
        pointer, window, integer = c.c_void_p, c.c_ulong, c.c_int
        self.open = self.bind('XOpenDisplay', pointer, c.c_char_p)
        self.close = self.bind('XCloseDisplay', integer, pointer)
        self.sync = self.bind('XSync', integer, pointer, integer)
        root = self.bind('XDefaultRootWindow', window, pointer)
        create = self.bind('XCreateSimpleWindow', window, pointer, window,
                           integer, integer, c.c_uint, c.c_uint, c.c_uint, window, window)
        show = self.bind('XMapWindow', integer, pointer, window)
        self.grab = self.bind('XGrabKey', integer, pointer, integer, c.c_uint,
                              window, integer, integer, integer)
        self.ungrab = self.bind('XUngrabKey', integer, pointer, integer, c.c_uint, window)
        self.code_for = self.bind('XKeysymToKeycode', c.c_ubyte, pointer, window)
        self.keysym = self.bind('XStringToKeysym', window, c.c_char_p)
        self.modifiers = (1 << 0) | (1 << 2) | (1 << 3)  # Shift, Control, Mod1.
        callback = c.CFUNCTYPE(integer, pointer, c.POINTER(XError))
        self.errors = []

        @callback
        def error_handler(_display, event):
            self.errors.append(event.contents.error)
            return 0

        self.error_handler = error_handler
        self.bind('XSetErrorHandler', pointer, callback)(self.error_handler)
        self.display = self.open(None)
        assert self.display, 'No X11 session for the fixture'
        self.root = root(self.display)
        self.window = create(self.display, self.root, 40, 80, 240, 160, 0, 0, 0xffffff)
        show(self.display, self.window)
        self.sync(self.display, 0)

    def bind(self, name, result, *arguments):
        function = getattr(self.x11, name)
        function.restype = result
        function.argtypes = arguments
        return function

    def acquire(self, key):
        self.errors.clear()
        code = self.code_for(self.display, self.keysym(key.encode('ascii')))
        self.grab(self.display, code, self.modifiers, self.root, 0, 1, 1)
        self.sync(self.display, 0)
        if self.errors:
            assert self.errors == [10], self.errors  # BadAccess: reserved.
            return False
        return True

    def release(self, key):
        code = self.code_for(self.display, self.keysym(key.encode('ascii')))
        self.ungrab(self.display, code, self.modifiers, self.root)
        self.sync(self.display, 0)

    def taken(self, key):
        if not self.acquire(key):
            return True
        self.release(key)
        return False

    def send(self, key):
        run_xdotool('windowfocus', '--sync', str(self.window))
        assert run_xdotool('getwindowfocus') == str(self.window)
        run_xdotool('key', 'ctrl+alt+shift+' + key)


def wait_for(label, condition, seconds=12):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if condition():
            return
        time.sleep(0.05)
    raise AssertionError('Timed out: ' + label)


def write_rules(path, rules, note=''):
    next_file = path.with_suffix('.tmp')
    next_file.write_text(note + json.dumps(rules), encoding='utf-8')
    next_file.replace(path)


def history_files(path):
    try:
        return json.loads(path.read_text(encoding='utf-8'))['payload']['files']
    except (FileNotFoundError, json.JSONDecodeError):
        return []


def open_rule(key, path):
    return {
        'key': 'ctrl+alt+shift+' + key, 'command': 'file.openRecent',
        'when': 'editorTextFocus && fixtureNever',
        'args': {'path': str(path), 'kind': 'file'}, 'systemWide': True,
    }


def sample_memory(probe, process, path):
    if probe is None:
        return
    result = subprocess.run([str(probe), 'tree', '--pid', str(process.pid)],
                            check=True, capture_output=True, text=True)
    path.write_text(result.stdout, encoding='utf-8')
    sample = json.loads(result.stdout)
    print(f"{path.stem}: {sample['total_private_mib']} MiB private, "
          f"{sample['n_processes']} process(es).", flush=True)


def run(executable, work, mem_probe):
    config = work / '.alula'
    config.mkdir()
    history = config / 'session.json.recent-history'
    keybindings = config / 'keybindings.json'
    (config / 'settings.json').write_text(json.dumps({
        'window.openFilesInNewWindow': 'off',
        'security.workspace.trust.untrustedFiles': 'open',
    }), encoding='utf-8')
    first, second, duplicate = [work / name for name in ['first.txt', 'second.txt', 'duplicate.txt']]
    for path in [first, second, duplicate]:
        path.write_text('base\n', encoding='utf-8')
    marker = 'system-wide-once'
    rules = [
        open_rule('f8', first), open_rule('f8', duplicate), open_rule('f10', second),
        {
            'key': 'ctrl+alt+shift+f9', 'command': 'runCommands', 'systemWide': True,
            'args': {'commands': [
                {'command': 'editor.action.insertSnippet', 'args': {'snippet': marker}},
                'workbench.action.files.save',
            ]},
        },
        {'key': 'ctrl+alt+shift+f7', 'command': 'workbench.action.quit', 'systemWide': True},
    ]
    write_rules(keybindings, rules)
    external = ExternalWindow()
    process = None
    try:
        assert external.acquire('F10'), 'Fixture could not reserve F10'
        environment = dict(os.environ, HOME=str(work), XDG_SESSION_TYPE='x11', GDK_BACKEND='x11')
        environment.pop('ALULA_WORKBENCH_WINDOW_OPEN', None)
        with (work / 'runner.log').open('w', encoding='utf-8') as log:
            process = subprocess.Popen([str(executable)], env=environment,
                                       stdout=log, stderr=subprocess.STDOUT)
        wait_for('visible workbench window', lambda: subprocess.run(
            ['xdotool', 'search', '--onlyvisible', '--pid', str(process.pid)],
            capture_output=True,
        ).returncode == 0)
        wait_for('registered F8', lambda: external.taken('F8'))
        sample_memory(mem_probe, process, work / 'registered-memory.json')
        external.send('F8')
        wait_for('background file command', lambda: str(first) in history_files(history))
        assert str(duplicate) not in history_files(history)
        assert run_xdotool('getwindowfocus') == str(external.window)
        print('X11 used first rule args and left the other client focused.', flush=True)

        external.send('F10')
        time.sleep(0.3)
        assert str(second) not in history_files(history)
        external.release('F10')
        write_rules(keybindings, rules, '// Retry the key released by the other client.\n')
        wait_for('F10 registered after release', lambda: external.taken('F10'))
        external.send('F10')
        wait_for('previously reserved F10 dispatched', lambda: str(second) in history_files(history))
        print('X11 honored a competing passive grab, then retried successfully.', flush=True)

        for reload in range(3):
            write_rules(keybindings, rules, f'// Reload {reload}\n')
            time.sleep(0.35)
        external.send('F9')
        wait_for('the actual command chain saved the active file',
                 lambda: marker in second.read_text(encoding='utf-8'))
        time.sleep(0.35)
        assert second.read_text(encoding='utf-8').count(marker) == 1
        assert run_xdotool('getwindowfocus') == str(external.window)
        print('Repeated configuration reloads dispatched one command chain per press.', flush=True)

        write_rules(keybindings, [])
        wait_for('removed rules released', lambda: not any(
            external.taken(key) for key in ['F7', 'F8', 'F9', 'F10']))
        sample_memory(mem_probe, process, work / 'released-memory.json')
        write_rules(keybindings, rules)
        wait_for('reinstalled rules', lambda: external.taken('F7') and external.taken('F8'))
        external.send('F7')
        assert process.wait(timeout=20) == 0
        assert not any(external.taken(key) for key in ['F7', 'F8', 'F9', 'F10'])
        print('Deleting rules and closing the application released all X11 grabs.', flush=True)
    finally:
        if process is not None and process.poll() is None:
            process.terminate()
            process.wait(timeout=10)
        external.close(external.display)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable', type=Path)
    parser.add_argument('evidence_dir', type=Path)
    parser.add_argument('--mem-probe', type=Path)
    args = parser.parse_args()
    args.evidence_dir.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix='x11-shortcuts-', dir=args.evidence_dir))
    run(args.executable.resolve(strict=True), work, args.mem_probe)


if __name__ == '__main__':
    main()

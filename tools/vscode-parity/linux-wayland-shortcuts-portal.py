#!/usr/bin/env python3
"""Exercise the production Wayland runner against a deterministic D-Bus portal."""

import argparse
import json
import os
from pathlib import Path
from runpy import run_path
import subprocess
import tempfile
import time

from gi.repository import Gio, GLib

fixtures = run_path(str(Path(__file__).with_name('linux-system-wide-keybindings.py')))
history_files, open_rule, write_rules = [
    fixtures[name] for name in ('history_files', 'open_rule', 'write_rules')
]
PORTAL = 'org.freedesktop.portal.Desktop'
DESKTOP = '/org/freedesktop/portal/desktop'
SHORTCUTS = 'org.freedesktop.portal.GlobalShortcuts'
REGISTRY = 'org.freedesktop.host.portal.Registry'
REQUEST = 'org.freedesktop.portal.Request'
SESSION = 'org.freedesktop.portal.Session'


class Portal:
    def __init__(self):
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION)
        reply = self.bus.call_sync(
            'org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus',
            'RequestName', GLib.Variant('(su)', (PORTAL, 4)),
            GLib.VariantType.new('(u)'), Gio.DBusCallFlags.NONE, 3000,
        )
        assert reply.unpack() == (1,), 'The isolated bus already has a portal'
        self.sessions = {}
        self.app_ids = {}
        self.closed = []
        self.denied = set()
        self.bus.signal_subscribe(
            'org.freedesktop.DBus', 'org.freedesktop.DBus', 'NameOwnerChanged',
            '/org/freedesktop/DBus', None, Gio.DBusSignalFlags.NONE, self.peer_changed,
        )
        self.register(DESKTOP, f"""
          <interface name="{REGISTRY}">
            <method name="Register"><arg type="s"/><arg type="a{{sv}}"/></method>
          </interface>
          <interface name="{SHORTCUTS}">
            <method name="CreateSession"><arg type="a{{sv}}"/><arg type="o" direction="out"/></method>
            <method name="BindShortcuts">
              <arg type="o"/><arg type="a(sa{{sv}})"/><arg type="s"/>
              <arg type="a{{sv}}"/><arg type="o" direction="out"/>
            </method>
          </interface>""")

    def peer_changed(self, _bus, _sender, _path, _interface, _signal, parameters):
        name, _old, owner = parameters.unpack()
        if name.startswith(':') and not owner:
            self.app_ids.pop(name, None)
            gone = [path for path, (sender, _) in self.sessions.items() if sender == name]
            for path in gone:
                self.closed.append(path)
                del self.sessions[path]

    def register(self, path, xml):
        node = Gio.DBusNodeInfo.new_for_xml('<node>' + xml + '</node>')
        for interface in node.interfaces:
            self.bus.register_object(path, interface, self.call, None, None)

    def respond(self, sender, token, result, invocation):
        path = DESKTOP + '/request/' + sender[1:].replace('.', '_') + '/' + token
        invocation.return_value(GLib.Variant('(o)', (path,)))
        self.bus.emit_signal(sender, path, REQUEST, 'Response',
                             GLib.Variant('(ua{sv})', (0, result)))

    def call(self, _bus, sender, path, interface, method, parameters, invocation):
        values = parameters.unpack()
        if interface == REGISTRY and method == 'Register':
            self.app_ids[sender] = values[0]
            invocation.return_value(GLib.Variant('()', ()))
            return
        assert self.app_ids.get(sender) == 'com.alula.alula_app', 'Invalid portal identity'
        if interface == SHORTCUTS and method == 'CreateSession':
            options, = values
            session = (DESKTOP + '/session/' + sender[1:].replace('.', '_') +
                       '/' + options['session_handle_token'])
            self.sessions[session] = (sender, {})
            self.register(session, f'<interface name="{SESSION}"><method name="Close"/></interface>')
            self.respond(sender, options['handle_token'],
                         {'session_handle': GLib.Variant('s', session)}, invocation)
        elif interface == SHORTCUTS and method == 'BindShortcuts':
            session, shortcuts, _parent, options = values
            assert self.sessions[session] == (sender, {}), 'A session was bound twice'
            bound = {}
            for identifier, props in shortcuts:
                trigger = props['preferred_trigger']
                if trigger.endswith('+F10'):
                    self.denied.add(trigger)
                else:
                    bound[trigger] = identifier
            self.sessions[session] = (sender, bound)
            print(f'Portal fixture accepted {list(bound)} for {session}.', flush=True)
            result = [(identifier, {'trigger_description': GLib.Variant('s', trigger)})
                      for trigger, identifier in bound.items()]
            self.respond(sender, options['handle_token'],
                         {'shortcuts': GLib.Variant('a(sa{sv})', result)}, invocation)
        elif interface == SESSION and method == 'Close':
            self.closed.append(path)
            del self.sessions[path]
            invocation.return_value(GLib.Variant('()', ()))
        else:
            invocation.return_dbus_error('org.freedesktop.DBus.Error.UnknownMethod', method)

    def present(self, key):
        return any(key in bound for _, bound in self.sessions.values())

    def trigger(self, key):
        for path, (sender, bound) in self.sessions.items():
            if key in bound:
                print(f'Portal fixture activating {key} for {path}.', flush=True)
                payload = GLib.Variant('(osta{sv})', (path, bound[key], 123, {}))
                for signal in ['Activated', 'Activated', 'Deactivated']:
                    self.bus.emit_signal(sender, DESKTOP, SHORTCUTS, signal, payload)
                return
        raise AssertionError('Portal had no binding for ' + key)


def wait_for(label, predicate, seconds=15):
    context = GLib.MainContext.default()
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        while context.pending():
            context.iteration(False)
        if predicate():
            return
        time.sleep(0.02)
    raise AssertionError('Timed out: ' + label)


def run(executable, work):
    portal = Portal()
    preferences = work / '.alula'
    preferences.mkdir()
    (preferences / 'settings.json').write_text(json.dumps({
        'window.openFilesInNewWindow': 'off',
        'security.workspace.trust.untrustedFiles': 'open',
    }), encoding='utf-8')
    keys = preferences / 'keybindings.json'
    history = preferences / 'session.json.recent-history'
    first, replacement, denied = [work / name for name in ['first.txt', 'replacement.txt', 'denied.txt']]
    for path in (first, replacement, denied):
        path.write_text('Wayland fixture\n', encoding='utf-8')
    write_rules(keys, [open_rule('f8', first)])
    environment = dict(os.environ, HOME=str(work), GDK_BACKEND='wayland',
                       XDG_SESSION_TYPE='wayland', G_MESSAGES_DEBUG='all')
    environment.pop('ALULA_WORKBENCH_WINDOW_OPEN', None)
    runner_log = work / 'runner.log'
    with runner_log.open('w', encoding='utf-8') as output:
        process = subprocess.Popen([str(executable)], env=environment,
                                   stdout=output, stderr=subprocess.STDOUT)

    def acknowledged(text):
        return text in runner_log.read_text(encoding='utf-8', errors='replace')

    try:
        wait_for('initial accepted request', lambda:
                 portal.present('CTRL+ALT+SHIFT+F8') and
                 acknowledged('Wayland shortcuts portal bound 1 of 1 rules'))
        portal.trigger('CTRL+ALT+SHIFT+F8')
        wait_for('portal shortcut dispatched configured args', lambda: str(first) in history_files(history))
        assert str(denied) not in history_files(history)
        initial = next(iter(portal.sessions))
        write_rules(keys, [open_rule('f9', replacement), open_rule('f10', denied), {
            'key': 'ctrl+alt+shift+f7', 'command': 'workbench.action.quit', 'systemWide': True,
        }])
        wait_for('old session closed and new keys bound', lambda:
                 initial in portal.closed and portal.present('CTRL+ALT+SHIFT+F9') and
                 'CTRL+ALT+SHIFT+F10' in portal.denied and
                 acknowledged('Wayland shortcuts portal bound 2 of 3 rules'))
        assert len(portal.sessions) == 1 and not portal.present('CTRL+ALT+SHIFT+F8')
        portal.trigger('CTRL+ALT+SHIFT+F9')
        wait_for('new portal shortcut dispatched', lambda: str(replacement) in history_files(history))
        portal.trigger('CTRL+ALT+SHIFT+F7')
        wait_for('application exited and closed portal session', lambda:
                 process.poll() == 0 and not portal.sessions)
        print('Wayland runner passed portal identity, bind, partial rejection, activation, reload and close.')
    finally:
        if process.poll() is None:
            process.terminate()
            process.wait(timeout=10)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable', type=Path)
    parser.add_argument('evidence_dir', type=Path)
    args = parser.parse_args()
    args.evidence_dir.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix='wayland-shortcuts-', dir=args.evidence_dir))
    run(args.executable.resolve(strict=True), work)

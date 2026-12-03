"""Capture Alula's Linux Release RenderBoxes with the existing X11 fixture."""

import argparse
from hashlib import sha256
import importlib.util
import json
import os
from pathlib import Path
import platform
import subprocess


ISSUE = Path(__file__).resolve().parents[2]
STATES = ('project', 'narrow', 'layout')


def load_capture():
    path = ISSUE / 'linux' / 'capture-workbench-x11.py'
    spec = importlib.util.spec_from_file_location('capture_workbench', path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def display_inventory():
    drm = Path('/sys/class/drm')
    cards = sorted(
        (path for path in drm.glob('card*') if '-' not in path.name),
        key=lambda path: path.name,
    )
    original_display = os.environ.get('DISPLAY')
    wayland_display = os.environ.get('WAYLAND_DISPLAY')
    runtime = os.environ.get('XDG_RUNTIME_DIR')
    wslg_versions = Path('/mnt/wslg/versions.txt')
    return {
        'os': platform.freedesktop_os_release()['PRETTY_NAME'],
        'kernel': platform.release(),
        'architecture': platform.machine(),
        'drmDrivers': {card.name: (card / 'device' / 'driver').resolve().name
                       for card in cards if (card / 'device' / 'driver').exists()},
        'drmConnectors': {path.parent.name: path.read_text().strip()
                          for path in sorted(drm.glob('card*-*/status'))},
        'driNodes': sorted(path.name for path in Path('/dev/dri').glob('*')),
        'dxgPresent': Path('/dev/dxg').exists(),
        'wslg': {
            'version': wslg_versions.read_text().splitlines()[0].removeprefix('WSLg: ')
            if wslg_versions.is_file() else None,
            'x11Display': original_display,
            'x11Reachable': bool(original_display)
            and subprocess.run(['xdpyinfo'], capture_output=True, check=False).returncode == 0,
            'waylandDisplay': wayland_display,
            'waylandSocket': bool(runtime and wayland_display)
            and (Path(runtime) / wayland_display).is_socket(),
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('executable', type=Path, help='Release alternate Dart target')
    parser.add_argument('output', type=Path, help='A new capture directory')
    parser.add_argument('--display-number', type=int, required=True)
    parser.add_argument('--alula-commit', required=True)
    args = parser.parse_args()
    args.output = args.output.resolve()
    args.output.mkdir()

    inventory = display_inventory()
    (args.output / 'display-inventory.json').write_text(json.dumps(inventory, indent=2) + '\n')
    reference_path = ISSUE / 'linux' / 'code-oss-capture.json'
    reference = json.loads(reference_path.read_text(encoding='utf-8'))
    capture = load_capture()
    capture_client = capture.capture
    report = {}
    request = args.output / 'request'

    def sample(env, out, side, state, window, dimensions, results, renderer=None):
        capture_client(env, out, side, state, window, dimensions, results, renderer)
        if state not in STATES:
            return
        temporary = request.with_suffix('.tmp')
        temporary.write_text(state, encoding='utf-8')
        temporary.replace(request)
        result = args.output / f'{state}.renderbox.json'
        try:
            capture.wait_for(result.is_file, f'{state} Flutter tab RenderBox', timeout=10)
            measured = json.loads(result.read_text())
        finally:
            request.unlink()
        assert measured['physicalClientSize'] == list(dimensions)
        assert measured['devicePixelRatio'] == reference['dpr'] == 1
        expected = reference['captures'][state]['renderer']['boxes']['tabs']['box']
        actual = measured['boxes']['tabs']
        report[state] = {
            'alulaRenderBox': measured,
            'codeOssDomTabRect': expected,
            'topDeltaLogicalPixels': actual[1] - expected[1],
            'bottomDeltaLogicalPixels': actual[3] - expected[3],
        }

    capture.capture = sample
    os.environ['ALULA_VISUAL_GEOMETRY_DIRECTORY'] = str(args.output)
    for key in ('GDK_GL', 'FLUTTER_LINUX_RENDERER', 'FLUTTER_ENGINE_SWITCHES'):
        os.environ.pop(key, None)
    args.side = 'alula'
    args.reference_commit = reference['referenceCommit']
    capture.run(args)
    fixture = json.loads((args.output / 'alula-capture.json').read_text())
    assert fixture['fixtureSha256'] == fixture['fixtureAfterCaptureSha256'] == reference['fixtureSha256']
    args.executable = args.executable.resolve()
    artifacts = ['alula_app', 'lib/libapp.so', 'lib/libflutter_linux_gtk.so', 'libalula_core.so']
    evidence = {
        'alulaCommit': args.alula_commit,
        'referenceCommit': args.reference_commit,
        'referenceCaptureSha256': sha256(reference_path.read_bytes()).hexdigest(),
        'probeSha256': sha256(Path(__file__).with_name('tab-strip-renderbox-probe.dart').read_bytes()).hexdigest(),
        'instrumentedReleaseBundleSha256': {
            name: sha256((args.executable.parent / name).read_bytes()).hexdigest()
            for name in artifacts
        },
        'coordinateBasis': 'client-relative [left, top, right, bottom], logical pixels',
        'capture': fixture['capture'],
        'desktopPixels': fixture['desktopPixels'],
        'dpi': fixture['dpi'],
        'dpr': fixture['dpr'],
        'x11Environment': fixture['x11Environment'],
        'fixtureSha256': fixture['fixtureSha256'],
        'fixtureAfterCaptureSha256': fixture['fixtureAfterCaptureSha256'],
        'states': report,
    }
    (args.output / 'tab-strip-renderbox-comparison.json').write_text(
        json.dumps(evidence, indent=2) + '\n', encoding='utf-8')


if __name__ == '__main__':
    main()

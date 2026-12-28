"""Run from the repo root. Serve only disposable dumb HTTP Git files over TLS."""
import functools
import http.server
import os
from pathlib import Path
import shutil
import ssl
import subprocess
import tempfile
import threading


def run_clone_fixture(folder):
    work = folder / 'source'
    work.mkdir()
    public = folder / 'www'
    public.mkdir()
    store = public / 'network.git'
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith('GIT_')}
    env.update(GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL=str(folder / 'config'),
               GIT_ATTR_NOSYSTEM='1', GIT_TERMINAL_PROMPT='0', NO_PROXY='127.0.0.1',
               no_proxy='127.0.0.1', GIT_TEMPLATE_DIR='')
    cert = folder / 'test.pem'
    key = folder / 'test.key'
    (folder / 'test.cnf').write_text("""[req]
prompt = no
distinguished_name = name
x509_extensions = local
[name]
CN = localhost
[local]
subjectAltName = IP:127.0.0.1
basicConstraints = critical,CA:TRUE
extendedKeyUsage = serverAuth
""", encoding='ascii')
    openssl = shutil.which('openssl') or Path(shutil.which('git')).resolve().parents[1] / 'usr/bin/openssl.exe'
    subprocess.run([openssl, 'req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
                    '-config', 'test.cnf', '-keyout', key.name, '-out', cert.name],
                   cwd=folder, check=True, capture_output=True, timeout=30)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(cert, key)
    key.unlink()
    env['GIT_SSL_CAINFO'] = str(cert)

    def git(*args):
        return subprocess.check_output(['git', *args], cwd=work, env=env, timeout=20).strip()

    if os.name == 'nt':
        git('config', '--global', 'http.sslBackend', 'openssl')
    git('init', '-b', 'primary')
    (work / 'data.bin').write_bytes(b'\0\xffnetwork\r\n')
    git('add', 'data.bin')
    git('-c', 'user.email=test@example.invalid', '-c', 'user.name=Fixture', 'commit', '-m', 'network')
    env['ALULA_TEST_CLONE_OID'] = git('rev-parse', 'HEAD').decode('ascii')
    git('clone', '--bare', '--no-hardlinks', '.', store)
    git('-C', store, 'update-server-info')
    handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=public)
    with http.server.ThreadingHTTPServer(('127.0.0.1', 0), handler) as server:
        server.socket = context.wrap_socket(server.socket, server_side=True)
        env['ALULA_TEST_CLONE_PORT'] = str(server.server_port)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            subprocess.run(['cargo', 'test', '-p', 'editor-git', '--test', 'clone',
                            'real_clone_preserves_origin_head_and_bytes', '--', '--exact', '--nocapture'],
                           check=True, env=env, timeout=180)
        finally:
            server.shutdown()
            thread.join()


if __name__ == '__main__':
    with tempfile.TemporaryDirectory(prefix='alula-clone-') as directory:
        run_clone_fixture(Path(directory))

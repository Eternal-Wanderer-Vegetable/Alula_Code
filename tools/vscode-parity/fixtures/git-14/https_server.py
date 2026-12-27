"""Loopback-only Git HTTPS fixture for parity-git-14-https.

Run with one new, empty directory. The first stdout line describes clients
a/b, the isolated home/global Git config and the JSONL event log. Subsequent
lines on stdin can change one client, for example
{"repo":"a","helper":"username","reject":false,"badCA":false}.
Helper modes are valid, empty, expired and username. Each change returns
{"ok":true} or {"ok":false}. Send stop or close stdin to shut down.
The final {"stopped":true} confirms cleanup before stdout closes.

Run clients with HOME and USERPROFILE set to home, GIT_CONFIG_NOSYSTEM=1
and GIT_CONFIG_GLOBAL set to global. Never inherit proxies or TLS overrides.
Use --smoke [empty-directory] to run local checks with interaction disabled.
"""

import sys

sys.dont_write_bytecode = True

import base64
import http.server
import json
import os
from pathlib import Path
import secrets
import shlex
import shutil
import socketserver
import ssl
import subprocess
import tempfile
import threading
import time


HOSTS = {"a": "localhost", "b": "127.0.0.1"}
MODES = ("valid", "empty", "expired", "username")
TLS_CONFIG = """[req]
prompt = no
distinguished_name = name
x509_extensions = localhost
[name]
CN = localhost
[localhost]
subjectAltName = DNS:localhost, IP:127.0.0.1
basicConstraints = critical,CA:TRUE
keyUsage = critical,digitalSignature,keyEncipherment,keyCertSign
extendedKeyUsage = serverAuth
"""


def record(folder, repo, event):
    # The in-process server and independent helper processes share one log.
    # Only fixed labels are logged. A lock is released even on process exit.
    with (folder / "events.lock").open("r+b") as lock:
        if os.name == "nt":
            import msvcrt
            # LK_LOCK sleeps for a whole second on contention.
            for _ in range(250):
                try:
                    msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
                    break
                except PermissionError:
                    time.sleep(0.004)
            else:
                raise TimeoutError
        else:
            import fcntl
            fcntl.flock(lock, fcntl.LOCK_EX)
        line = json.dumps({"repo": repo, "event": event}) + "\n"
        with (folder / "events.jsonl").open("ab") as log:
            log.write(line.encode("ascii"))


def credential_helper(folder, repo, port, operation):
    # Git redirects store and erase output to NUL, a tty on Windows.
    if (repo not in HOSTS or operation not in ("get", "store", "erase")
            or sys.stdin.isatty() or (operation == "get" and sys.stdout.isatty())):
        return
    # Ignore any supplied credential values, including on store and erase.
    scope = {}
    for line in sys.stdin.buffer.read(65536).splitlines():
        name, _, value = line.partition(b"=")
        if name in (b"protocol", b"host", b"path"):
            scope[name] = value
    if scope != {
        b"protocol": b"https",
        b"host": f"{HOSTS[repo]}:{port}".encode(),
        b"path": f"{repo}.git".encode(),
    }:
        return
    mode = (folder / f"{repo}.mode").read_text(encoding="ascii")
    record(folder, repo, operation)
    if operation != "get" or mode not in MODES or mode == "empty":
        return
    # The helper's private Git protocol pipe is separate from test stdout.
    reply = f"username=fixture-user-{repo}\n"
    if mode != "username":
        password = "expired" if mode == "expired" else "pass"
        reply += f"password=fixture-{password}-{repo}\n"
    sys.stdout.buffer.write((reply + "\n").encode("ascii"))


class FixtureHandler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def setup(self):
        self.request.settimeout(5)
        self.request = self.server.tls.wrap_socket(self.request, server_side=True)
        super().setup()

    def log_message(self, *args):
        pass

    def respond(self, code, body=b""):
        self.send_response(code)
        if code == 401:
            self.send_header("WWW-Authenticate", 'Basic realm="test"')
        self.send_header("Content-Type", "text/plain")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        if body:
            self.wfile.write(body)

    def do_GET(self):
        # Exact endpoints only. Never map a request URI to a filesystem path.
        for repo, host in HOSTS.items():
            if self.headers.get("Host") != f"{host}:{self.server.port}":
                continue
            path = self.path.partition("?")[0]
            if path not in self.server.resources[repo]:
                break
            header = self.headers.get("Authorization", "")
            expected = base64.b64encode(
                f"fixture-user-{repo}:fixture-pass-{repo}".encode()
            )
            if not header:
                event = "challenge"
            elif (self.server.reject[repo] or
                  not secrets.compare_digest(header.encode("latin-1"), b"Basic " + expected)):
                event = "rejected"
            else:
                event = "accepted"
            record(self.server.folder, repo, event)
            if event != "accepted":
                return self.respond(401)
            return self.respond(200, self.server.resources[repo][path])
        self.respond(404)


class GitHttpsFixture(socketserver.ThreadingTCPServer):
    daemon_threads = True

    def __init__(self, folder):
        self.folder = folder
        self.resources = {}
        self.reject = {repo: False for repo in HOSTS}
        self.clients = {}
        self.tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        super().__init__(("127.0.0.1", 0), FixtureHandler)
        self.port = self.server_address[1]

    def handle_error(self, request, client_address):
        # A client refusing the intentionally wrong CA is an expected case.
        pass

    def run(self, cwd, *args):
        result = subprocess.run(args, cwd=cwd, env=self.env, input=b"",
                                capture_output=True, check=True, timeout=20)
        return result.stdout.strip().decode("ascii")

    def prepare(self):
        folder = self.folder
        home = folder / "home"
        home.mkdir()
        global_config = folder / "global"
        global_config.touch()
        (folder / "events.jsonl").touch()
        (folder / "events.lock").write_bytes(b"0")
        config = folder / "openssl.cnf"
        config.write_text(TLS_CONFIG, encoding="ascii")
        self.env = {
            k: v for k, v in os.environ.items()
            if k.upper() in ("PATH", "SYSTEMROOT", "WINDIR", "COMSPEC", "PATHEXT")
        }
        self.env.update({
            "LC_ALL": "C",
            "HOME": str(home), "USERPROFILE": str(home), "XDG_CONFIG_HOME": str(home),
            "TMP": str(home), "TEMP": str(home), "TMPDIR": str(home),
            "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": str(global_config),
            "GIT_ATTR_NOSYSTEM": "1", "GIT_TERMINAL_PROMPT": "0",
            "GIT_CEILING_DIRECTORIES": str(folder), "GIT_TEMPLATE_DIR": str(home),
            "GIT_AUTHOR_NAME": "Fixture", "GIT_AUTHOR_EMAIL": "fixture@example.invalid",
            "GIT_COMMITTER_NAME": "Fixture", "GIT_COMMITTER_EMAIL": "fixture@example.invalid",
            "OPENSSL_CONF": str(config), "RANDFILE": str(home / ".rnd"),
        })
        self.git = shutil.which("git")
        openssl = shutil.which("openssl")
        if not openssl and os.name == "nt":
            openssl = Path(self.git).resolve().parents[1] / "usr/bin/openssl.exe"
        for name in ("local", "wrong"):
            cert = folder / f"{name}.pem"
            key = folder / "private.key"
            try:
                # Windows OpenSSL builds may decode argv using an ANSI code page.
                self.run(folder, openssl, "req", "-new", "-x509", "-newkey", "rsa:2048",
                         "-nodes", "-days", "1", "-config", config.name,
                         "-keyout", key.name, "-out", cert.name)
                if name == "local":
                    self.tls.load_cert_chain(cert, key)
            finally:
                key.unlink(missing_ok=True)
        for repo, host in HOSTS.items():
            self.add_client(repo, host)
        return {**self.clients, "home": str(home), "global": str(global_config),
                "events": str(folder / "events.jsonl")}

    def add_client(self, repo, host):
        # Use real Git objects to produce a different main ref per repository.
        remote = self.folder / f"{repo}.git"
        remote.mkdir()
        self.run(remote, self.git, "init", "-q", "--bare", "-b", "main")
        tree = self.run(remote, self.git, "mktree")
        sha = self.run(remote, self.git, "commit-tree", tree, "-m", f"Fixture {repo}")
        self.run(remote, self.git, "update-ref", "refs/heads/main", sha)
        self.run(remote, self.git, "update-server-info")
        self.resources[repo] = {
            f"/{repo}.git/{path}": (remote / path).read_bytes()
            for path in ("HEAD", "info/refs")
        }
        client = self.folder / repo
        client.mkdir()
        url = f"https://{host}:{self.port}/{repo}.git"
        self.clients[repo] = {"root": str(client), "url": url, "sha": sha}
        helper = shlex.join([
            Path(sys.executable).as_posix(), "-I", "-S", "-B", Path(__file__).resolve().as_posix(),
            "--helper", self.folder.as_posix(), repo, str(self.port),
        ])
        self.run(client, self.git, "init", "-q", "-b", "main")
        self.run(client, self.git, "remote", "add", "origin", url)
        for key, value in (
            ("credential.helper", ""), ("credential.helper", "!" + helper),
            ("credential.useHttpPath", "true"),
            ("http.proxy", ""), ("http.extraHeader", ""),
            ("http.followRedirects", "false"), ("http.sslVerify", "true"),
        ):
            self.run(client, self.git, "config", "--add", key, value)
        if os.name == "nt":
            self.run(client, self.git, "config", "http.sslBackend", "openssl")
        self.configure({"repo": repo, "helper": "valid", "badCA": False})

    def configure(self, instruction):
        repo = instruction["repo"]
        if (repo not in HOSTS or not set(instruction) <= {"repo", "helper", "reject", "badCA"}
                or instruction.get("helper", "valid") not in MODES
                or any(type(instruction.get(key, False)) is not bool for key in ("badCA", "reject"))):
            raise ValueError
        if "badCA" in instruction:
            cert = self.folder / ("wrong.pem" if instruction["badCA"] else "local.pem")
            url = self.clients[repo]["url"]
            self.run(self.folder / repo, self.git, "config", f"http.{url}.sslCAInfo", cert.as_posix())
        if "helper" in instruction:
            pending = self.folder / f"{repo}.mode.tmp"
            pending.write_text(instruction["helper"], encoding="ascii")
            pending.replace(self.folder / f"{repo}.mode")
        if "reject" in instruction:
            self.reject[repo] = instruction["reject"]


def smoke_test(server):
    """Check the real read path using only the isolated, noninteractive clients."""
    log = server.folder / "events.jsonl"
    if server.clients["a"]["sha"] == server.clients["b"]["sha"]:
        raise RuntimeError

    def check(repo, expected, **settings):
        server.configure({"repo": repo, **settings})
        client = server.clients[repo]
        offset = log.stat().st_size
        result = subprocess.run(
            [server.git, "ls-remote", "--heads", "--", client["url"], "refs/heads/main"],
            cwd=client["root"], env=server.env, input=b"", capture_output=True, timeout=15,
        )
        rows = [json.loads(line) for line in log.read_bytes()[offset:].splitlines()]
        events = [row["event"] for row in rows]
        if any(row["repo"] != repo for row in rows):
            raise RuntimeError
        if expected == "success":
            target = f"{client['sha']}\trefs/heads/main".encode()
            if result.returncode or result.stdout.strip() != target or not {
                "get", "store", "accepted"
            }.issubset(events):
                raise RuntimeError
        elif not result.returncode or result.stdout or "accepted" in events:
            raise RuntimeError
        elif expected == "certificate":
            if events or b"certificate" not in result.stderr.lower():
                raise RuntimeError
        elif expected == "rejected":
            if not {"get", "erase", "rejected"}.issubset(events):
                raise RuntimeError
        elif "get" not in events or "rejected" in events:
            raise RuntimeError

    check("a", "success")
    check("b", "success")
    check("a", "noninteractive", helper="empty")
    check("a", "rejected", helper="expired")
    check("a", "success", helper="valid")
    check("b", "certificate", badCA=True)
    check("b", "success", badCA=False)


def fixture_main(folder, smoke=False):
    if (not folder.is_dir() or folder.is_symlink()
            or getattr(folder, "is_junction", lambda: False)() or any(folder.iterdir())):
        raise ValueError
    folder = folder.resolve(strict=True)
    with GitHttpsFixture(folder) as server:
        try:
            ready = server.prepare()
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                if smoke:
                    smoke_test(server)
                    return
                print(json.dumps(ready), flush=True)
                for line in sys.stdin:
                    if line.strip() == "stop":
                        break
                    try:
                        server.configure(json.loads(line))
                        ok = True
                    except (KeyError, TypeError, ValueError, OSError, subprocess.SubprocessError):
                        ok = False
                    print(json.dumps({"ok": ok}), flush=True)
            finally:
                server.shutdown()
                thread.join()
        finally:
            for path in ("private.key", "local.pem", "wrong.pem", "openssl.cnf",
                         "home/.rnd", "a.mode", "b.mode"):
                (folder / path).unlink(missing_ok=True)


if __name__ == "__main__":
    try:
        if len(sys.argv) == 6 and sys.argv[1] == "--helper":
            credential_helper(Path(sys.argv[2]), *sys.argv[3:])
        elif len(sys.argv) in (2, 3) and sys.argv[1] == "--smoke":
            if len(sys.argv) == 3:
                fixture_main(Path(sys.argv[2]), smoke=True)
            else:
                with tempfile.TemporaryDirectory(prefix="alula-https-") as temp:
                    fixture_main(Path(temp), smoke=True)
            print("PASS", flush=True)
        elif len(sys.argv) == 2:
            fixture_main(Path(sys.argv[1]))
            print(json.dumps({"stopped": True}), flush=True)
        else:
            raise ValueError
    except Exception:
        # Never print command arguments, request data or child stderr.
        sys.exit(1)

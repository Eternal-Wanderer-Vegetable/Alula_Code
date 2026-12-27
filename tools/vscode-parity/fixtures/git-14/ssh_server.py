"""Manual Windows fixture for parity-git-14-ssh. Requires Git for Windows
and a dedicated Python 3.12+ venv with paramiko==5.1.0. No system SSH service.

Run python -I -B ssh_server.py --smoke for the isolated OpenSSH checks.
For an app test, pass a new empty directory instead. Send the first line
{"passphrase":"<fresh random 64 lowercase hex chars>"} on a private stdin
pipe. Never pass a real credential, log this line or put it on argv.

The ready JSON contains the client root, URL, expected SHA and fingerprint.
In an isolated environment use home as HOME/USERPROFILE, GIT_CONFIG_NOSYSTEM=1,
global as GIT_CONFIG_GLOBAL, sshCommand as GIT_SSH_COMMAND, GIT_SSH_VARIANT=ssh
and agentSocket as SSH_AUTH_SOCK. Preserve the app's own askpass policy.
Next lines may set any of {"mode":"normal|changed|reject|disconnect",
"known":"keep|clear|trust","agent":true|false}. Each gets an ok boolean.
The initial host is unknown, with an empty agent. "trust" always installs
the original host key. The JSONL events carry fixed labels only.
Finish with stop or EOF. Use a disposable directory and remove it afterwards.
"""

import base64
import io
import json
import logging
import os
from pathlib import Path
import queue
import re
import secrets
import shlex
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time

from cryptography.hazmat.primitives import serialization as ser
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
import paramiko


# Never expose transport tracebacks, peer data or Git's raw stderr.
logging.getLogger("paramiko").addHandler(logging.NullHandler())
logging.getLogger("paramiko").propagate = False


def private_bytes(key, encryption):
    return key.private_bytes(ser.Encoding.PEM, ser.PrivateFormat.OpenSSH, encryption)


def host_key():
    data = private_bytes(Ed25519PrivateKey.generate(), ser.NoEncryption())
    return paramiko.Ed25519Key.from_private_key(io.StringIO(data.decode("ascii")))


class UploadPackServer(paramiko.ServerInterface):
    """One session, one key and one exact read command. No shell or forwarding."""

    def __init__(self, fixture, mode):
        self.fixture = fixture
        self.mode = mode
        self.requested = threading.Event()

    def get_allowed_auths(self, username):
        return "publickey"

    def check_auth_publickey(self, username, key):
        if username != "git" or key.asbytes() != self.fixture.public:
            return paramiko.AUTH_FAILED
        if self.mode == "reject":
            self.fixture.record("reject")
            return paramiko.AUTH_FAILED
        return paramiko.AUTH_SUCCESSFUL

    def check_channel_request(self, kind, chanid):
        if kind == "session" and chanid == 0:
            return paramiko.OPEN_SUCCEEDED
        return paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED

    def check_channel_exec_request(self, channel, command):
        if command != b"git-upload-pack '/repo.git'" or self.requested.is_set():
            return False
        self.requested.set()
        return True


class SshFixture:
    def __init__(self, folder):
        if (not folder.is_dir() or folder.is_symlink()
                or folder.is_junction() or any(folder.iterdir())):
            raise ValueError
        self.folder = folder.resolve(strict=True)
        self.home = self.folder / "home"
        self.client = self.folder / "client"
        self.identity = self.folder / "identity"
        self.agent_socket = self.folder / "agent.sock"
        self.known = self.folder / "known_hosts"
        self.events = self.folder / "events.jsonl"
        self.git = Path(shutil.which("git")).resolve()
        self.bin = self.git.parents[1] / "usr/bin"
        self.env = {k: v for k, v in os.environ.items()
                    if k.upper() in ("PATH", "SYSTEMROOT", "WINDIR", "COMSPEC", "PATHEXT")}
        self.env.update(dict.fromkeys(
            ("HOME", "USERPROFILE", "XDG_CONFIG_HOME", "TMP", "TEMP", "TMPDIR"),
            str(self.home)))
        self.env.update(
            LC_ALL="C", GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=str(self.folder / "global"),
            GIT_ATTR_NOSYSTEM="1", GIT_TEMPLATE_DIR=str(self.home), GIT_TERMINAL_PROMPT="0",
            GIT_CEILING_DIRECTORIES=str(self.folder), GIT_ALLOW_PROTOCOL="ssh",
            GIT_AUTHOR_NAME="Fixture", GIT_AUTHOR_EMAIL="fixture@example.invalid",
            GIT_COMMITTER_NAME="Fixture", GIT_COMMITTER_EMAIL="fixture@example.invalid",
            SSH_AUTH_SOCK=self.agent_socket.as_posix(), GIT_SSH_VARIANT="ssh")
        self.mode = "normal"
        self.agent = self.thread = self.transport = None
        self.closing = threading.Event()
        self.listener = socket.socket()

    def run(self, *args, cwd=None, data=b"", check=True):
        return subprocess.run(args, cwd=cwd or self.folder, env=self.env, input=data,
                              capture_output=True, timeout=15, check=check)

    def prepare(self, passphrase):
        if not re.fullmatch("[0-9a-f]{64}", passphrase):
            raise ValueError
        self.home.mkdir()
        self.client.mkdir()
        Path(self.env["GIT_CONFIG_GLOBAL"]).touch()
        self.events.touch()
        self.known.touch()
        self.listener.bind(("127.0.0.1", 0))
        self.port = self.listener.getsockname()[1]
        self.url = f"ssh://git@127.0.0.1:{self.port}/repo.git"
        self.primary, self.replacement = host_key(), host_key()
        self.key = Ed25519PrivateKey.generate()
        self.identity.write_bytes(private_bytes(
            self.key, ser.BestAvailableEncryption(passphrase.encode("ascii"))))
        public = self.key.public_key().public_bytes(ser.Encoding.OpenSSH, ser.PublicFormat.OpenSSH)
        self.identity.with_suffix(".pub").write_bytes(public + b"\n")
        self.public = base64.b64decode(public.split()[1])

        remote = self.folder / "repo.git"
        self.run(self.git, "init", "--bare", "-q", "-b", "main", remote)
        tree = self.run(self.git, "mktree", cwd=remote).stdout.strip().decode("ascii")
        self.sha = self.run(self.git, "commit-tree", tree, "-m", "SSH fixture",
                            cwd=remote).stdout.strip().decode("ascii")
        self.run(self.git, "update-ref", "refs/heads/main", self.sha, cwd=remote)
        # Serve only Git's real v0 advertisement. No client bytes reach a process.
        self.advertisement = self.run(
            self.git, "upload-pack", "--strict", "--advertise-refs", remote).stdout
        self.run(self.git, "init", "-q", "-b", "main", cwd=self.client)
        self.run(self.git, "remote", "add", "origin", self.url, cwd=self.client)
        self.start_agent()
        config = self.folder / "ssh_config"
        config.write_text(f"""Host *
    HostName 127.0.0.1
    User git
    Port {self.port}
    IdentityFile "{self.identity.as_posix()}"
    IdentitiesOnly yes
    IdentityAgent SSH_AUTH_SOCK
    AddKeysToAgent no
    StrictHostKeyChecking ask
    UserKnownHostsFile "{self.known.as_posix()}"
    GlobalKnownHostsFile none
    UpdateHostKeys no
    PreferredAuthentications publickey
    NumberOfPasswordPrompts 1
    ForwardAgent no
    ClearAllForwardings yes
    RequestTTY no
    ConnectTimeout 5
""", encoding="utf-8")
        command = shlex.join([(self.bin / "ssh.exe").as_posix(), "-F", config.as_posix()])
        self.env["GIT_SSH_COMMAND"] = command
        self.listener.listen(4)
        self.listener.settimeout(0.25)
        self.thread = threading.Thread(target=self.serve, daemon=True)
        self.thread.start()
        return {
            "root": str(self.client), "url": self.url, "sha": self.sha,
            "fingerprint": self.primary.fingerprint, "sshCommand": command,
            "agentSocket": self.env["SSH_AUTH_SOCK"], "home": str(self.home),
            "global": self.env["GIT_CONFIG_GLOBAL"], "events": str(self.events),
            "knownHosts": str(self.known),
        }

    def start_agent(self):
        self.agent = subprocess.Popen(
            [self.bin / "ssh-agent.exe", "-D", "-a", self.env["SSH_AUTH_SOCK"]],
            cwd=self.folder, env=self.env, stdin=subprocess.DEVNULL,
            creationflags=subprocess.CREATE_NEW_PROCESS_GROUP,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        until = time.monotonic() + 5
        while self.agent.poll() is None and time.monotonic() < until:
            if self.agent_socket.is_file():
                self.load_agent(False)
                return
            time.sleep(0.05)
        raise RuntimeError

    def load_agent(self, enabled):
        if self.agent.poll() is not None:
            raise RuntimeError
        add = self.bin / "ssh-add.exe"
        self.run(add, "-D")
        if enabled:
            # Only a pipe to our isolated agent ever receives this clear key.
            self.run(add, "-", data=private_bytes(self.key, ser.NoEncryption()))
        result = self.run(add, "-l", check=False)
        if result.returncode != (0 if enabled else 1):
            raise RuntimeError

    def configure(self, settings):
        mode = settings.get("mode", self.mode)
        known = settings.get("known", "keep")
        if (set(settings) - {"mode", "known", "agent"}
                or mode not in ("normal", "changed", "reject", "disconnect")
                or known not in ("keep", "clear", "trust")
                or not isinstance(settings.get("agent", False), bool)):
            raise ValueError
        if "agent" in settings:
            self.load_agent(settings["agent"])
        if known != "keep":
            line = f"[127.0.0.1]:{self.port} ssh-ed25519 {self.primary.get_base64()}\n"
            self.known.write_bytes(line.encode("ascii") if known == "trust" else b"")
        self.mode = mode

    def record(self, event):
        with self.events.open("ab") as stream:
            stream.write((json.dumps({"event": event}) + "\n").encode("ascii"))

    def serve(self):
        while not self.closing.is_set():
            try:
                peer, _ = self.listener.accept()
            except TimeoutError:
                continue
            except OSError:
                return
            with peer:
                try:
                    self.session(peer, self.mode)
                except (EOFError, OSError, paramiko.SSHException):
                    pass  # Cancellation and host-key rejection close the transport.
                finally:
                    self.transport = None

    def session(self, peer, mode):
        self.record("connect")
        if mode == "disconnect":
            self.record("disconnect")
            return
        server = UploadPackServer(self, mode)
        with paramiko.Transport(peer) as transport:
            self.transport = transport
            if self.closing.is_set():
                return
            transport.add_server_key(self.replacement if mode == "changed" else self.primary)
            transport.start_server(server=server)
            channel = transport.accept(90)
            if not channel or not server.requested.wait(3):
                return
            self.record("refs")
            channel.settimeout(5)
            channel.sendall(self.advertisement)
            channel.recv(4)
            channel.send_exit_status(0)
            channel.close()
            # Give OpenSSH a bounded chance to send its final disconnect
            # before closing the underlying TCP socket.
            transport.join(timeout=2)

    def close(self):
        self.closing.set()
        self.listener.close()
        try:
            transport = self.transport
            if transport:
                transport.close()
            if self.thread:
                self.thread.join(timeout=6)
        finally:
            try:
                if self.agent and self.agent.poll() is None:
                    self.agent.terminate()
                    self.agent.wait(timeout=5)
            finally:
                self.identity.unlink(missing_ok=True)
                self.identity.with_suffix(".pub").unlink(missing_ok=True)
            self.agent_socket.unlink(missing_ok=True)
        if self.thread and self.thread.is_alive():
            raise RuntimeError


def smoke_test(fixture, passphrase):
    # This static helper only runs in the isolated test client. Its ephemeral
    # answer is passed via the child environment, never via argv or a file.
    askpass = fixture.folder / "smoke-askpass.sh"
    askpass.write_bytes(b"""#!/bin/sh
case "$1" in
    *yes/no*) echo confirm >> "$SMOKE_EVENTS"; echo "$SMOKE_CONFIRM" ;;
    *passphrase*) echo passphrase >> "$SMOKE_EVENTS"
        test -n "$SMOKE_REPLY" || exit 1
        echo "$SMOKE_REPLY" ;;
    *) exit 1 ;;
esac
""")
    prompts = fixture.folder / "prompts"
    target = f"{fixture.sha}\trefs/heads/main".encode("ascii")

    def check(label, expected, success=False, confirm="yes", cancel=False, silent=False, **settings):
        fixture.configure(settings)
        before = fixture.known.read_bytes()
        prompts.write_bytes(b"")
        env = dict(fixture.env, SSH_ASKPASS=askpass.as_posix(), SSH_ASKPASS_REQUIRE="force",
                   SMOKE_EVENTS=prompts.as_posix(), SMOKE_CONFIRM=confirm,
                   SMOKE_REPLY="" if cancel else passphrase)
        if silent:
            env["GIT_SSH_COMMAND"] += " -o BatchMode=yes"
            env["SSH_ASKPASS_REQUIRE"] = "never"
        result = subprocess.run(
            [fixture.git, "ls-remote", "--heads", "--", fixture.url, "refs/heads/main"],
            cwd=fixture.client, env=env, input=b"", timeout=15, capture_output=True)
        if (prompts.read_text("ascii").splitlines() != expected
                or (result.returncode == 0) != success
                or result.stdout.strip() != (target if success else b"")
                or (before and fixture.known.read_bytes() != before)
                or (not success and fixture.known.read_bytes() != before)):
            print("FAIL " + label, flush=True)
            raise RuntimeError

    check("decline", ["confirm"], confirm="no")
    check("first", ["confirm", "passphrase"], True)
    check("known", ["passphrase"], True)
    check("cancel", ["passphrase"], cancel=True)
    check("prompt-disabled", [], silent=True)
    check("agent", [], True, agent=True, silent=True)
    check("changed", [], mode="changed")
    check("reject", [], mode="reject")
    check("disconnect", [], mode="disconnect")
    check("reconnect", [], True, mode="normal")
    check("empty-agent", ["passphrase"], True, agent=False)


def reply(message):
    print(json.dumps(message), flush=True)


def controls(closing):
    # A Windows pipe read on the main thread can defer Ctrl+Break until EOF.
    # Keep the signal handler free to request shutdown even during idle reads.
    lines = queue.Queue(maxsize=2)

    def read():
        try:
            with os.fdopen(os.dup(sys.stdin.fileno()), "rb", buffering=0) as stream:
                while line := stream.readline(512):
                    if len(line) == 512:
                        return
                    lines.put(line)
        except OSError:
            pass
        finally:
            lines.put(None)

    threading.Thread(target=read, daemon=True).start()
    while not closing.is_set():
        try:
            line = lines.get(timeout=0.2)
        except queue.Empty:
            continue
        if line is None:
            return
        yield line


def main(folder, smoke=False):
    fixture = SshFixture(folder)
    try:
        if smoke:
            phrase = secrets.token_hex(32)
        else:
            for interrupt in (signal.SIGINT, signal.SIGBREAK):
                signal.signal(interrupt, lambda *_: fixture.closing.set())
            commands = controls(fixture.closing)
            phrase = json.loads(next(commands))["passphrase"]
        ready = fixture.prepare(phrase)
        if smoke:
            smoke_test(fixture, phrase)
        else:
            del phrase
            reply(ready)
            for line in commands:
                if line.strip() == b"stop":
                    break
                try:
                    fixture.configure(json.loads(line))
                except (AttributeError, TypeError, ValueError, OSError, subprocess.SubprocessError):
                    reply({"ok": False})
                else:
                    reply({"ok": True})
    finally:
        fixture.close()
    if smoke:
        print("PASS", flush=True)
    else:
        reply({"stopped": True})


if __name__ == "__main__":
    try:
        if os.name != "nt" or len(sys.argv) != 2:
            raise ValueError
        if sys.argv[1] == "--smoke":
            with tempfile.TemporaryDirectory(prefix="alula-ssh-") as scratch:
                main(Path(scratch), smoke=True)
        else:
            main(Path(sys.argv[1]))
    except (Exception, KeyboardInterrupt):
        # Do not copy command lines, credentials, or transport diagnostics.
        sys.exit(1)

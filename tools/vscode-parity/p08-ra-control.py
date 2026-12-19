"""Standalone rust-analyzer protocol control for LNG-09. Run once per mode.

Compare default with extended, which advertises client command IDs for discovery
only. Never execute a returned command. This does not test the Alula client.
"""
import argparse
import json
import os
from pathlib import Path
import queue
import shutil
import subprocess
import tempfile
import threading
import time

SOURCE = """pub mod branch;
pub trait Shape { fn area(&self)->u32; }
pub struct Circle;
impl Shape for Circle { fn area(&self)->u32 { branch::answer() } }
#[test]
fn works() { assert_eq!(Circle.area(),42); }
"""
MODULE = b"pub fn answer() -> u32 { 42 }\n"


COMMANDS = ["rust-analyzer." + name for name in
            ("runSingle", "debugSingle", "showReferences", "peekTests")]


def receive(stream, incoming):
    try:
        while True:
            headers = {}
            while (line := stream.readline()).strip():
                key, value = line.decode().split(":", 1)
                headers[key.lower()] = value.strip()
            if not line:
                return
            packet = json.loads(stream.read(int(headers["content-length"])))
            if "id" in packet:
                incoming.put(packet)
    finally:
        incoming.put(None)


def run(ra, root, mode):
    extended = mode != "default"
    incoming = queue.Queue()
    reader = threading.Thread(target=receive, args=(ra.stdout, incoming), daemon=True)
    reader.start()
    seq = 0

    def send(**packet):
        body = json.dumps(dict(jsonrpc="2.0", **packet)).encode()
        ra.stdin.write(f"Content-Length: {len(body)}\r\n\r\n".encode() + body)
        ra.stdin.flush()

    def request(method, params):
        nonlocal seq
        seq += 1
        send(id=seq, method=method, params=params)
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            reply = incoming.get(timeout=max(.001, deadline - time.monotonic()))
            if reply is None:
                raise RuntimeError("Server closed stdout")
            if "method" in reply:
                # No client commands, edits or other side effects.
                if reply["method"].endswith("/refresh"):
                    send(id=reply["id"], result=None)
                else:
                    send(id=reply["id"], error=dict(code=-32601, message="Unsupported"))
            elif reply["id"] == seq:
                if "error" in reply:
                    if reply["error"]["code"] in (-32801, -32800):
                        return None
                    # During initial indexing the open file may not yet
                    # be associated with its crate. Retry only this rename
                    # condition under the outer semantic readiness deadline.
                    if (method == "textDocument/rename"
                            and reply["error"]["code"] == -32602
                            and reply["error"]["message"] == "No references found at position"):
                        return None
                    raise RuntimeError(reply["error"])
                return reply["result"]
        raise TimeoutError(method)

    caps = {
        "general": {"positionEncodings": ["utf-16"]},
        "textDocument": {"codeLens": {"dynamicRegistration": False},
                         "rename": {"prepareSupport": True, "prepareSupportDefaultBehavior": 1,
                                    "honorsChangeAnnotations": True}},
        "workspace": {"codeLens": {"refreshSupport": True}, "workspaceEdit": {
            "documentChanges": True, "resourceOperations": ["create", "rename", "delete"],
            "changeAnnotationSupport": {},
        }},
    }
    if extended:
        commands = ["rust-analyzer.showReferences"] if mode == "references" else COMMANDS
        caps["experimental"] = {"commands": {"commands": commands}}
    try:
        init = request("initialize", dict(
            processId=os.getpid(), rootUri=root.as_uri(), capabilities=caps,
            workspaceFolders=[dict(uri=root.as_uri(), name="p08_563")],
        ))
        server = init["capabilities"]
        print(json.dumps(dict(server=init.get("serverInfo"), extended=extended,
                              provider=server.get("codeLensProvider"),
                              execute=server.get("executeCommandProvider"))))
        send(method="initialized", params={})
        doc = {"uri": (root / "src/lib.rs").as_uri()}
        send(method="textDocument/didOpen", params={"textDocument": dict(
            **doc, languageId="rust", version=1, text=SOURCE,
        )})
        # Wait for a semantic result rather than guessing how long indexing takes.
        deadline = time.monotonic() + 35
        while time.monotonic() < deadline:
            edit = request("textDocument/rename", dict(
                textDocument=doc, position=dict(line=0, character=9), newName="renamed",
            ))
            if any(row.get("kind") == "rename" for row in (edit or {}).get("documentChanges", [])):
                break
            time.sleep(.3)
        else:
            raise TimeoutError("Module rename never became available")

        for _ in range(8):
            items = request("textDocument/codeLens", {"textDocument": doc})
            if items is not None:
                if not extended:
                    if items:
                        raise ValueError("Unexpected default client CodeLens")
                    print(json.dumps({"defaultCount": len(items)}))
                    return
                shape = next((item for item in items if item["range"]["start"] ==
                              dict(line=1, character=10)), None)
                if shape:
                    resolved = request("codeLens/resolve", shape)
                    command = (resolved or {}).get("command", {})
                    if command.get("command") == "rust-analyzer.showReferences":
                        targets = command["arguments"][2]
                        if len(items) != (2 if mode == "references" else 6):
                            raise ValueError("Unexpected negotiated CodeLens count")
                        if (len(targets) != 1 or targets[0]["range"] != {
                                "start": {"line": 3, "character": 0},
                                "end": {"line": 3, "character": 66},
                        }):
                            raise ValueError(targets)
                        print(json.dumps(dict(extendedCount=len(items), title=command["title"],
                                              command=command["command"], implementationLine=3)))
                        return
            time.sleep(.3)
        raise RuntimeError("No completed list or valid Shape implementation")
    finally:
        try:
            if ra.poll() is None:
                # On Windows the initial cargo_metadata worker may briefly
                # outlive the first semantic result and race shutdown.
                if os.name == "nt":
                    time.sleep(1)
                request("shutdown", None)
                send(method="exit", params=None)
                if ra.wait(timeout=5):
                    raise RuntimeError(f"Server exited with status {ra.returncode}")
        finally:
            if ra.poll() is None:
                ra.kill()
                ra.wait(timeout=5)
            reader.join(timeout=1)
            if os.name == "nt":
                time.sleep(1)  # allow Windows to release Cargo file handles


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["default", "extended", "references"])
    args = parser.parse_args()
    server = shutil.which("rust-analyzer")
    if not server:
        raise FileNotFoundError("rust-analyzer must be on PATH")
    with tempfile.TemporaryDirectory(prefix="p08-ra-") as folder:
        root = Path(folder).resolve()
        (root / "Cargo.toml").write_text(
            '[package]\nname="p08_563"\nversion="0.1.0"\nedition="2021"\n'
        )
        (root / "src").mkdir()
        (root / "src/lib.rs").write_bytes(SOURCE.encode())
        (root / "src/branch.rs").write_bytes(MODULE)
        env = dict(os.environ, CARGO_NET_OFFLINE="true", RUSTUP_NO_UPDATE_CHECK="1",
                   CARGO_TARGET_DIR=str(root / "target"))
        with subprocess.Popen([server], cwd=root, env=env, stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE) as ra:
            run(ra, root, args.mode)


if __name__ == "__main__":
    main()

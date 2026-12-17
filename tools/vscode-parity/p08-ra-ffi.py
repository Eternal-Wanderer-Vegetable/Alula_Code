"""Run after scripts/build_core from the repository root. No Flutter or network.

Real rust-analyzer module rename. The probe coordinates resource and buffer
transactions itself, so this checks the FFI and not Flutter's rollback handler.
"""
from contextlib import ExitStack
import ctypes as c
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit
from urllib.request import url2pathname

SOURCE = """pub mod branch;
pub trait Shape { fn area(&self)->u32; }
pub struct Circle;
impl Shape for Circle { fn area(&self)->u32 { branch::answer() } }
#[test]
fn works() { assert_eq!(Circle.area(),42); }
"""
MODULE = b"pub fn answer() -> u32 { 42 }\n"


def checked(reply):
    if not reply.get("ok"):
        raise RuntimeError(reply)
    return reply


def bindings():
    name = {"win32": "alula_core.dll", "darwin": "libalula_core.dylib"}.get(
        sys.platform, "libalula_core.so"
    )
    api = c.CDLL(str(Path("app/native", name).resolve(strict=True)))
    api.alula_abi_version.argtypes = []
    api.alula_abi_version.restype = c.c_uint32
    version = api.alula_abi_version()
    source = Path("crates/editor-core/src/ffi.rs").read_text(encoding="utf-8")
    expected = int(re.search(r"const ALULA_ABI_VERSION: u32 = (\d+);", source)[1])
    if version != expected:
        raise RuntimeError(f"Loaded ABI {version}, expected {expected}. Rebuild editor-core.")
    api.alula_string_free.argtypes = [c.c_void_p]
    api.alula_string_free.restype = None

    def call(name, signature, *args, failure=False):
        fn = getattr(api, "alula_" + name)
        types = {"d": c.c_uint64, "b": c.c_uint8, "s": c.c_char_p}
        fn.argtypes = [types[k] for k in signature]
        fn.restype = c.c_void_p
        ptr = fn(*(arg.encode() if isinstance(arg, str) else arg for arg in args))
        if not ptr:
            raise RuntimeError(f"Null result from {name}")
        try:
            reply = json.loads(c.string_at(ptr))
        finally:
            api.alula_string_free(ptr)
        return reply if failure else checked(reply)

    return version, call


def wait_until(seconds, operation, done):
    deadline = time.monotonic() + seconds
    while True:
        result = operation()
        if done(result):
            return result
        if time.monotonic() >= deadline:
            raise TimeoutError(result)
        time.sleep(0.15)


def fetch(call, version):
    def request(kind, signature, *args, operation=0):
        begin = "rename_apply_start" if kind == "rename" else "code_lens_start"
        reply = call(begin, signature, *args)
        if "requestId" not in reply:
            return reply
        result = wait_until(
            4, lambda: call(kind + "_poll", "db", reply["requestId"], operation, failure=True),
            lambda item: item.get("status") != "pending",
        )
        # This module has no semantic references until the crate is indexed.
        # Only this transient error can re-enter the bounded readiness loop.
        if kind == "rename" and result.get("error") == {
            "code": "RenameFailed", "detail": "No references found at position",
        }:
            return result
        return checked(result)

    result = wait_until(
        35, lambda: request("rename", "ddsd", 1, 9, "renamed", 3000),
        lambda item: any(
            row.get("kind") == "rename"
            for row in (item.get("edit") or {}).get("documentChanges", [])
        ),
    )

    def lenses():
        cap = call("code_lens_status", "d", 1)["source"]
        query = dict(operation="list", version=version, generation=cap["generation"],
                     revision=cap["revision"])
        return request("code_lens", "ds", 1, json.dumps(query))

    listed = wait_until(8, lenses, lambda item: item.get("status") == "completed")
    items = listed["lenses"]
    assert len(items) == 2, items
    shape = next(item for item in items if item["range"]["start"] == dict(line=1, character=10))
    cap = call("code_lens_status", "d", 1)["source"]
    query = dict(operation="resolve", version=version, generation=cap["generation"],
                 revision=cap["revision"], item=shape)
    resolved = request("code_lens", "ds", 1, json.dumps(query), operation=1)
    command = resolved["lens"]["command"]
    assert command["command"] == "rust-analyzer.showReferences", command
    source, anchor, targets = command["arguments"]
    assert anchor == dict(line=1, character=10)
    assert targets == [dict(uri=source,
                            range=dict(start=dict(line=3, character=0),
                                       end=dict(line=3, character=66)))]
    assert Path(url2pathname(urlsplit(source).path)).resolve() == Path(
        url2pathname(urlsplit(result["edit"]["documentChanges"][0]["textDocument"]["uri"]).path)
    ).resolve()
    print(json.dumps({"ffiCodeLensCount": len(items), "resolved": command}))
    return result["edit"]["documentChanges"]


def exercise(call, root, version, changes):
    def local(uri):
        parsed = urlsplit(uri)
        if parsed.scheme != "file" or parsed.netloc:
            raise ValueError(uri)
        return Path(url2pathname(parsed.path)).resolve()

    text, move = changes
    lib, src, dest = (root / "src" / name for name in ("lib.rs", "branch.rs", "renamed.rs"))
    assert local(text["textDocument"]["uri"]) == lib
    assert text["textDocument"]["version"] == version
    assert move["kind"] == "rename" and not move.get("options")
    assert local(move["oldUri"]) == src and local(move["newUri"]) == dest
    assert len(text["edits"]) == 2

    def offset(point):
        # This fixed fixture is ASCII. The racing edit below is not.
        lines = SOURCE.splitlines(keepends=True)
        return sum(map(len, lines[:point["line"]])) + point["character"]

    ops = []
    for edit in sorted(text["edits"], key=lambda e: offset(e["range"]["start"]), reverse=True):
        start, end = (offset(edit["range"][key]) for key in ("start", "end"))
        assert SOURCE[start:end] == "branch" and edit["newText"] == "renamed"
        ops.extend([dict(type="delete", offset_utf16=start, len_utf16=end - start),
                    dict(type="insert", offset_utf16=start, text=edit["newText"])])

    print(json.dumps({"file": lib.name, "edits": text["edits"], "rename": [src.name, dest.name]}))
    # Same provider edit, first with concurrent input, then a clean control.
    for doc in (1, 2):
        batch = call("ws_resource_edit_begin", "s", json.dumps([str(root)]))["transactionId"]
        action = 1  # rollback until committed
        try:
            resource = dict(kind=move["kind"], source=str(src), destination=str(dest))
            step = call("ws_resource_edit_step", "ds", batch, json.dumps(resource))
            assert step["changed"]
            assert not src.exists() and dest.read_bytes() == MODULE
            if doc == 1:
                typed = "// \U0001f4a1\r\n"
                insert = dict(type="insert", offset_utf16=0, text=typed)
                current = call("doc_apply", "dds", doc, version, json.dumps([insert]))["version"]
            data = json.dumps([dict(id=doc, base_version=version, ops=ops)])
            reply = call("workspace_edit_transaction", "s", data, failure=doc == 1)
            draft = call("doc_resync", "d", doc)
            if doc == 1:
                assert reply["error"]["code"] == "VersionMismatch"
                assert draft["version"] == current and draft["content"] == typed + SOURCE
            else:
                assert draft["content"] == SOURCE.replace("branch", "renamed")
                call("ws_resource_edit_action", "db", batch, 0)  # commit
                action = 4  # release
                call("ws_resource_edit_action", "db", batch, 2)  # undo resource only
        finally:
            call("ws_resource_edit_action", "db", batch, action)
        # Neither a resource rollback nor a resource-only undo may change
        # the version or text of the concurrent draft or clean control.
        assert call("doc_resync", "d", doc) == draft
        assert src.read_bytes() == MODULE and not dest.exists() and lib.read_bytes() == SOURCE.encode()
        print(json.dumps({"doc": doc, "textTransaction": reply, "bufferAfterResourceAction": True,
                          "resource": "manual rollback" if doc == 1 else "commit + resource undo"}))


def main():
    if not __debug__:
        raise RuntimeError("Run without -O so every check is active.")
    server = shutil.which("rust-analyzer")
    if not server:
        raise FileNotFoundError("rust-analyzer must be on PATH")
    abi, call = bindings()
    os.environ.update(CARGO_NET_OFFLINE="true", RUSTUP_NO_UPDATE_CHECK="1")
    with tempfile.TemporaryDirectory(prefix="p08-ffi-") as folder:
        root = Path(folder).resolve()
        os.environ["CARGO_TARGET_DIR"] = str(root / "target")
        info = subprocess.check_output([server, "--version"], cwd=root, timeout=5, text=True)
        print(json.dumps({"abi": abi, "server": info.strip()}))
        (root / "Cargo.toml").write_text(
            '[package]\nname="p08_563"\nversion="0.1.0"\nedition="2021"\n'
        )
        (root / "src").mkdir()
        path = root / "src/lib.rs"
        path.write_bytes(SOURCE.encode())
        (root / "src/branch.rs").write_bytes(MODULE)
        with ExitStack() as docs:
            version = call("doc_open", "ds", 1, SOURCE)["version"]
            docs.callback(call, "doc_close", "d", 1)
            call("lsp_start", "dss", 1, str(root), json.dumps([server]))
            try:
                wait_until(12, lambda: call("lsp_workspace_status", "s", str(root)),
                           lambda item: item["service"]["state"] == "ready")
                attached = call("lsp_attach_running", "ds", 1, str(root))
                assert attached["attached"]
                call("doc_set_uri", "ds", 1, path.as_uri())
                call("lsp_did_open", "ds", 1, "rust")
                changes = fetch(call, version)
            finally:
                print(json.dumps({"shutdown": call("lsp_shutdown_workspace", "s", str(root))}))
                if os.name == "nt":
                    time.sleep(1)  # allow Windows to release Cargo file handles
            clean = call("doc_open", "ds", 2, SOURCE)
            docs.callback(call, "doc_close", "d", 2)
            assert clean["version"] == version
            exercise(call, root, version, changes)


if __name__ == "__main__":
    main()

"""Drive identical local highlighting inputs through the baseline and view FFI."""
import argparse
import ctypes
import json
from pathlib import Path
import statistics
import time


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("core", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    core = ctypes.CDLL(str(args.core.resolve()))
    core.alula_abi_version.restype = ctypes.c_uint32
    abi = core.alula_abi_version()
    u64, u32, string = ctypes.c_uint64, ctypes.c_uint32, ctypes.c_char_p

    def binding(name, *argtypes):
        function = getattr(core, name)
        function.argtypes = argtypes
        function.restype = ctypes.c_void_p

        def read(*arguments):
            result = function(*arguments)
            try:
                payload = json.loads(ctypes.string_at(result))
                assert payload["ok"], payload
                return payload
            finally:
                core.alula_string_free(result)

        return read

    core.alula_string_free.argtypes = (ctypes.c_void_p,)
    core.alula_string_free.restype = None
    open_doc = binding("alula_doc_open", u64, string)
    close_doc = binding("alula_doc_close", u64)
    set_uri = binding("alula_doc_set_uri", u64, string)
    read_whole = binding("alula_syntax", u64)
    read_view = binding("alula_syntax_for_view", u64, u64, string, u32, u32) if abi >= 65 else None

    heading = "\uFEFF/* 🦀👩‍💻 e\u0301\r\n"
    padding = "long comment continuation line\r\n" * 2500
    body = 'comment body\r\n*/\r\n{"answer": true}\r\n'
    text = heading + padding + body + padding
    def units(value):
        return len(value.encode("utf-16-le")) // 2

    end = units(heading + padding + body)
    start = end - 8192
    open_doc(386, text.encode())
    set_uri(386, b"file:///large.jsonc")
    times = []
    counts = []
    try:
        for i in range(36):
            # Simulate neighboring bounded editor windows near the same token.
            shift = i % 9
            began = time.perf_counter()
            result = (
                read_view(386, 1, b"jsonc", start - shift, end - shift)
                if read_view
                else read_whole(386)
            )
            times.append(round((time.perf_counter() - began) * 1000, 3))
            counts.append(len(result["tokens"]))
            time.sleep(0.1)
        time.sleep(1.1)
    finally:
        close_doc(386)
    time.sleep(1.1)
    args.output.write_text(
        json.dumps(
            {
                "abi": abi,
                "document_utf16": units(text),
                "view_utf16": end - start,
                "requests": len(times),
                "tokens_min_max": [min(counts), max(counts)],
                "first_ms": times[0],
                "warm_median_ms": round(statistics.median(times[1:]), 3),
                "warm_max_ms": max(times[1:]),
            },
            indent=2,
        )
        + "\n",
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()

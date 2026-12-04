"""Save an exact X11 client-area PNG from the composed desktop.

Requires xwd and xwininfo. Run with DISPLAY set to the dedicated Xvfb
display, after sizing and activating the window and moving the pointer out.
"""

import argparse
import binascii
from pathlib import Path
import re
import struct
import subprocess
import zlib


def png_chunk(kind, contents):
    return (struct.pack(">I", len(contents)) + kind + contents
            + struct.pack(">I", binascii.crc32(kind + contents)))


def capture(window, width, height, target):
    info = subprocess.check_output(["xwininfo", "-id", window], text=True)
    bounds = re.search(r"Width: (\d+)\s+Height: (\d+)", info)
    if not bounds or tuple(map(int, bounds.groups())) != (width, height):
        raise ValueError(f"Window {window} does not have client size {width}×{height}: {info}")

    xwd = subprocess.check_output(["xwd", "-silent", "-screen", "-id", window])
    header = struct.unpack_from(">25I", xwd)
    header_size, version, format_id, depth, xwidth, xheight, _, byte_order = header[:8]
    bits_per_pixel, stride, _, red, green, blue = header[11:17]
    color_count = header[19]
    if ((version, format_id, xwidth, xheight, byte_order, bits_per_pixel, red, green, blue)
            != (7, 2, width, height, 0, 32, 0xff0000, 0xff00, 0xff) or depth not in (24, 32)):
        raise ValueError(f"Unexpected XWD framebuffer header: {header}")
    start = header_size + color_count * 12
    if len(xwd) != start + stride * height:
        raise ValueError("XWD framebuffer has an unexpected byte length")
    scanlines = bytearray((3 * width + 1) * height)
    for row in range(height):
        bgra = xwd[start + row * stride:start + row * stride + width * 4]
        rgb = 1 + row * (3 * width + 1)
        scanlines[rgb:rgb + 3 * width:3] = bgra[2::4]
        scanlines[rgb + 1:rgb + 3 * width:3] = bgra[1::4]
        scanlines[rgb + 2:rgb + 3 * width:3] = bgra[::4]
    ihdr = struct.pack(">2I5B", width, height, 8, 2, 0, 0, 0)
    target.write_bytes(b"\x89PNG\r\n\x1a\n" + png_chunk(b"IHDR", ihdr)
                       + png_chunk(b"IDAT", zlib.compress(scanlines, 9)) + png_chunk(b"IEND", b""))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("window")
    parser.add_argument("width", type=int)
    parser.add_argument("height", type=int)
    parser.add_argument("target", type=Path)
    args = parser.parse_args()
    capture(args.window, args.width, args.height, args.target)

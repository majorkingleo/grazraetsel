#!/usr/bin/env python3
"""
Print what a Windows .lnk actually contains, without Windows.

    python3 lnk-info.py path/to/shortcut.lnk

Used to verify shortcut creation on Linux (the tests run under Wine). It parses
the shell link header and the StringData section per MS-SHLLINK; the target of
a shortcut that uses an IDList is not resolved here, so pass a link whose target
was set with IShellLink::SetPath (what create-shortcut.cc does).
"""
import struct
import sys

# LinkFlags bits (MS-SHLLINK 2.1)
HAS_ID_LIST = 0x00000001
HAS_LINK_INFO = 0x00000002
HAS_NAME = 0x00000004
HAS_RELATIVE_PATH = 0x00000008
HAS_WORKING_DIR = 0x00000010
HAS_ARGUMENTS = 0x00000020
HAS_ICON_LOCATION = 0x00000040
IS_UNICODE = 0x00000080

STRINGS = [
    (HAS_NAME, "description"),
    (HAS_RELATIVE_PATH, "relative_path"),
    (HAS_WORKING_DIR, "working_dir"),
    (HAS_ARGUMENTS, "arguments"),
    (HAS_ICON_LOCATION, "icon_path"),
]


def main(path):
    data = open(path, "rb").read()
    if len(data) < 0x4C or struct.unpack_from("<I", data, 0)[0] != 0x4C:
        sys.exit(f"{path}: not a shell link")

    flags = struct.unpack_from("<I", data, 0x14)[0]
    # Header: 0x38 IconIndex, 0x3C ShowCommand, 0x40 HotKey.
    icon_index = struct.unpack_from("<i", data, 0x38)[0]
    show_cmd = struct.unpack_from("<I", data, 0x3C)[0]
    hotkey = struct.unpack_from("<H", data, 0x40)[0]

    pos = 0x4C
    if flags & HAS_ID_LIST:
        pos += 2 + struct.unpack_from("<H", data, pos)[0]
    if flags & HAS_LINK_INFO:
        pos += struct.unpack_from("<I", data, pos)[0]

    info = {}
    encoding = "utf-16le" if flags & IS_UNICODE else "latin-1"
    width = 2 if flags & IS_UNICODE else 1
    for bit, name in STRINGS:
        if flags & bit:
            count = struct.unpack_from("<H", data, pos)[0]
            pos += 2
            size = count * width
            info[name] = data[pos:pos + size].decode(encoding).rstrip("\0")
            pos += size

    print(f"link          {path}")
    print(f"flags         0x{flags:08X}")
    print(f"icon_index    {icon_index}")
    print(f"show_command  {show_cmd}")
    print(f"hotkey        0x{hotkey:04X}")
    for _, name in STRINGS:
        if name in info:
            print(f"{name:<13} {info[name]}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: lnk-info.py FILE.lnk")
    main(sys.argv[1])

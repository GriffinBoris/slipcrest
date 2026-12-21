"""Read the one Steam shortcut matching both launcher paths. Never write the VDF."""

import struct
import sys
from io import BytesIO
from pathlib import Path


def string(stream):
    value = bytearray()
    while byte := stream.read(1):
        if byte == b"\0":
            return bytes(value)
        value.extend(byte)
    raise ValueError("Truncated shortcut string")


def record(stream):
    fields = {}
    while (kind := stream.read(1)) != b"\x08":
        key = string(stream).lower()
        if kind == b"\x00":
            fields[key] = record(stream)
        elif kind == b"\x01":
            fields[key] = string(stream)
        elif kind == b"\x02":
            fields[key] = struct.unpack("<I", stream.read(4))[0]
        else:
            raise ValueError(f"Unexpected shortcut field type {kind!r}")
    return fields


def shortcut_id(data, entry, launcher):
    shortcuts = record(BytesIO(data))[b"shortcuts"]
    matches = []
    for shortcut in shortcuts.values():
        if shortcut.get(b"shortcutpath") != entry:
            continue
        command = shortcut.get(b"exe", b"") + b" " + shortcut.get(b"launchoptions", b"")
        if launcher in command and isinstance(shortcut.get(b"appid"), int):
            matches.append(shortcut[b"appid"])
    if len(matches) != 1:
        raise ValueError(f"Expected one managed shortcut, found {len(matches)}")
    return matches[0]


if __name__ == "__main__":
    path, desktop_path, launcher_path = sys.argv[1:]
    print(shortcut_id(Path(path).read_bytes(), desktop_path.encode(), launcher_path.encode()))

#!/usr/bin/env python3
"""The banner's boss tiles (tools/banner.py), copied from Palished's banner draft (2026-12-12). Pull Palworld's own icon textures out of Pal-Windows.pak and decode them to PNG (2026-12-11, PK: "Native from the
game file"). Reads the pak with repak (read only), decodes the largest mip (DXT1/DXT5/BC7/BGRA8) through Pillow's DDS
reader. Writes only into assets/showcase/banner-bosses/.

  python3 -I tools/boss_icons.py
"""
import math
import struct
import subprocess
import sys
from io import BytesIO
from pathlib import Path

from PIL import Image

PAK = "/mnt/games/SteamLibrary/steamapps/common/Palworld/Pal/Content/Paks/Pal-Windows.pak"
OUT = Path(__file__).resolve().parent.parent / "assets" / "showcase" / "banner-bosses"
ICONS = {   # the seven tower bosses' Pals (Reprisal's bosses, the order of config.lua.s gate table), and the alpha skull
    "boss-skull": "Pal/Content/Pal/Texture/UI/InGame/T_icon_compass_boss",
}
for _pal in ("ElecPanda", "LilyQueen", "ThunderDragonMan", "Horus", "BlackGriffon", "MoonQueen", "SnowTigerBeastman"):
    ICONS["pal-" + _pal] = f"Pal/Content/Pal/Texture/PalIcon/Normal/T_{_pal}_icon_normal"
FOURCC = {"PF_DXT1": (b"DXT1", 0.5), "PF_DXT5": (b"DXT5", 1.0)}


def get(path):
    r = subprocess.run(["repak", "get", PAK, path], capture_output=True)
    return r.stdout if r.returncode == 0 else b""


def dds(data, w, h, fmt):
    """A DDS file around one mip, so Pillow can decode it."""
    if fmt in FOURCC:
        cc, _ = FOURCC[fmt]
        pf = struct.pack("<II4s5I", 32, 0x4, cc, 0, 0, 0, 0, 0)
    elif fmt == "PF_BC7":
        pf = struct.pack("<II4s5I", 32, 0x4, b"DX10", 0, 0, 0, 0, 0)
    elif fmt == "PF_B8G8R8A8":
        pf = struct.pack("<II4s5I", 32, 0x41, b"\0\0\0\0", 32, 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000)
    else:
        raise ValueError(f"format {fmt} not handled")
    head = struct.pack("<4sIIIIIII44s", b"DDS ", 124, 0x1007, h, w, len(data), 0, 1, b"\0" * 44) + pf + struct.pack("<5I", 0x1000, 0, 0, 0, 0)
    if fmt == "PF_BC7":
        head += struct.pack("<5I", 98, 3, 0, 1, 0)
    return head + data


def decode(name, path):
    ua, ue, ub = get(path + ".uasset"), get(path + ".uexp"), get(path + ".ubulk")
    i = ue.find(b"PF_")
    fmt = ue[i:ue.index(b"\0", i)].decode()
    bpp = {"PF_DXT1": 0.5, "PF_DXT5": 1, "PF_BC7": 1, "PF_B8G8R8A8": 4, "PF_G8": 1}[fmt]
    # the first mip's bulk header: flags, element count, size on disk, offset (int64); the mip's width and height
    # follow its data when the data is inline, else they follow the header
    j = i + len(fmt) + 1
    found = None
    while j < len(ue) - 24 and not found:
        flags, n, size, off = struct.unpack_from("<IIIq", ue, j)
        if n == size and n > 0 and off >= 0:
            inline = bool(flags & 0x40) or not ub
            k = j + 20 + (size if inline else 0)
            if k + 8 <= len(ue):
                w, h = struct.unpack_from("<ii", ue, k)
                if 0 < w <= 8192 and 0 < h <= 8192 and abs(w * h * bpp - n) < 1:
                    found = (inline, off, size, w, h)
        j += 4
    if not found:
        raise ValueError("no mip header found")
    inline, off, size, w, h = found
    data = ue[off - len(ua): off - len(ua) + size] if inline else ub[off: off + size]
    img = Image.open(BytesIO(dds(data, w, h, fmt)))
    img.load()
    OUT.mkdir(exist_ok=True)
    img.convert("RGBA").save(OUT / f"{name}.png")
    return fmt, f"{w}x{h}"


def main():
    for name, path in ICONS.items():
        try:
            fmt, side = decode(name, path)
            print(f"{name:16s} {fmt:12s} {side}")
        except Exception as e:                    # report and go on: one bad icon must not stop the others
            print(f"{name:16s} FAILED {e}", file=sys.stderr)


if __name__ == "__main__":
    main()

"""Draw Reprisal's two page images, with the same colours, frame and emblem as the settings board (tools/settings_board.py):
- reprisal-banner (1920 x 1080): the first image of the mod page and its gallery thumbnail; emblem, name and one line.
- reprisal-header (1300 x 372): the Nexus "Header". No text (the page writes its own title over the left and bottom, and a phone
  shows only x 208-1092), so the emblem sits between x 700 and 1090.
Usage: python3 tools/banner.py [output folder]   (default: assets/showcase/). Needs Fira Sans and rsvg-convert."""
import subprocess, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from settings_board import BG_IN, BG_MID, BG_OUT, INK, BOARD, text, width   # one palette for every image of the mod

ACCENT_SOFT = BOARD["accent_soft"]


def width_of(label):
    return width(label, 26)


def background(w, h):
    return ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (w, h, w, h),
            '<defs><radialGradient id="bg" cx="0.3" cy="0.2" r="1.05"><stop offset="0" stop-color="%s"/><stop offset="0.5" stop-color="%s"/>'
            '<stop offset="1" stop-color="%s"/></radialGradient></defs>' % (BG_IN, BG_MID, BG_OUT),
            '<rect width="%d" height="%d" fill="url(#bg)"/>' % (w, h)]


def embers(w, h, n, seed, top, keep_clear=()):
    """Small glowing sparks rising from the bottom: a fixed pseudo-random field, so the picture is the same at every run."""
    out, x = [], seed
    for k in range(n):
        x = (x * 1103515245 + 12345) % 2147483648
        px = x % w
        x = (x * 1103515245 + 12345) % 2147483648
        py = top + (x % (h - top))
        x = (x * 1103515245 + 12345) % 2147483648
        r = 1.2 + (x % 30) / 10.0
        op = 0.15 + 0.6 * (py - top) / (h - top)
        if any(x0 <= px <= x1 and y0 <= py <= y1 for x0, y0, x1, y1 in keep_clear):
            continue   # never over a line of text
        out.append('<circle cx="%d" cy="%d" r="%.1f" fill="#ff8f84" fill-opacity="%.2f"/>' % (px, py, r, op))
    return out


def skyline(w, base, color, opacity):
    """A row of base walls and towers along the bottom, the raided base, as flat shapes (own drawing, no game art)."""
    pts, x, k = ["0,%d" % base], 0, 7
    while x < w:
        k = (k * 37 + 11) % 97
        width = 60 + k % 90
        height = 20 + (k * 3) % 70
        if k % 5 == 0:   # a watch tower with its crenels
            pts += ["%d,%d" % (x, base - height), "%d,%d" % (x, base - height - 20), "%d,%d" % (x + 14, base - height - 20),
                    "%d,%d" % (x + 14, base - height - 8), "%d,%d" % (x + 28, base - height - 8), "%d,%d" % (x + 28, base - height - 20),
                    "%d,%d" % (x + 42, base - height - 20), "%d,%d" % (x + 42, base - height)]
            x += 42
        pts += ["%d,%d" % (x, base - height), "%d,%d" % (x + width, base - height)]
        x += width
    pts += ["%d,%d" % (w, base), "%d,1080" % w, "0,1080"]
    return '<polygon points="%s" fill="%s" fill-opacity="%s"/>' % (" ".join(pts), color, opacity)


def chip(x, y, label):
    tw = width_of(label)
    return ['<rect x="%d" y="%d" width="%d" height="52" rx="26" fill="#13040b" fill-opacity="0.55" stroke="%s" stroke-opacity="0.55" stroke-width="2"/>'
            % (x - tw / 2 - 30, y, tw + 60, BOARD["accent"]),
            text(x, y + 35, label, 26, INK, 500, "middle")]


def banner():
    W, H = 1920, 1080
    o = background(W, H)
    o.append('<defs><radialGradient id="fire" cx="0.5" cy="1" r="0.75"><stop offset="0" stop-color="#ff5a3c" stop-opacity="0.55"/>'
             '<stop offset="0.45" stop-color="#b8262a" stop-opacity="0.22"/><stop offset="1" stop-color="#b8262a" stop-opacity="0"/></radialGradient>'
             '<radialGradient id="halo" cx="0.5" cy="0.5" r="0.5"><stop offset="0" stop-color="#ff6b5e" stop-opacity="0.45"/>'
             '<stop offset="1" stop-color="#ff6b5e" stop-opacity="0"/></radialGradient></defs>')
    o.append('<rect width="%d" height="%d" fill="url(#fire)"/>' % (W, H))           # the raid's fire glowing from below
    o.append(skyline(W, 1080, "#0c0307", 0.9))
    o += embers(W, H, 110, 4242, 420, keep_clear=((400, 440, 1520, 770), (270, 785, 1660, 870), (520, 880, 1400, 950)))
    o.append('<image href="board-corners.svg" x="0" y="0" width="%d" height="%d"/>' % (W, H))
    o.append('<circle cx="%d" cy="300" r="260" fill="url(#halo)"/>' % (W // 2))      # the crown's glow
    o.append('<image href="board-emblem.svg" x="%d" y="160" width="280" height="280"/>' % ((W - 280) // 2))
    o.append(text(W // 2, 590, "Reprisal", 150, INK, 700, "middle", italic=True))
    o.append(text(W // 2, 670, "TOWER BOSS RAID", 46, ACCENT_SOFT, 600, "middle", spacing=8))
    o.append(text(W // 2, 745, "Your base was raided a hundred times. This time, the boss comes too.", 34, INK, 400, "middle"))
    for x, label in ((W // 2 - 520, "Scaled to your base"), (W // 2, "Only bosses you have beaten"), (W // 2 + 520, "Loot to your inventory")):
        o += chip(x, 800, label)
    o.append(text(W // 2, 935, "ZOE  ·  LILY  ·  AXEL  ·  MARCUS  ·  VICTOR  ·  SAYA  ·  BJORN", 28, ACCENT_SOFT, 600, "middle", spacing=4))
    o.append('</svg>')
    return "\n".join(o) + "\n"


def header():
    W, H = 1300, 372
    o = background(W, H)
    # a big white crown behind the red one, offset up and right, faint (PK, 2026-12-06: "the crown, in white, on the back, offset")
    o.append('<image href="board-emblem-white.svg" x="850" y="-10" width="340" height="340" opacity="0.10"/>')
    o.append('<image href="board-emblem.svg" x="800" y="76" width="220" height="220"/>')
    o.append('</svg>')
    return "\n".join(o) + "\n"


def main():
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "assets" / "showcase"
    for name, svg in (("reprisal-banner", banner()), ("reprisal-header", header())):
        f = out / (name + ".svg")
        f.write_text(svg, encoding="utf-8")
        subprocess.run(["rsvg-convert", "-o", str(f.with_suffix(".png")), str(f)], check=True)
        print(f.with_suffix(".png"))


if __name__ == "__main__":
    main()

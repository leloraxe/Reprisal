"""Draw Reprisal's two page images, with the same colours, frame and emblem as the settings board (tools/settings_board.py):
- reprisal-banner (1920 x 1080): the first image of the mod page and its gallery thumbnail; emblem, name and one line.
- reprisal-header (1300 x 372): the Nexus "Header". No text (the page writes its own title over the left and bottom, and a phone
  shows only x 208-1092), so the emblem sits between x 700 and 1090.
Usage: python3 tools/banner.py [output folder]   (default: assets/showcase/). Needs Fira Sans and rsvg-convert."""
import subprocess, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
from settings_board import BG_IN, BG_MID, BG_OUT, INK, BOARD, text   # one palette for every image of the mod

ACCENT_SOFT = BOARD["accent_soft"]


def background(w, h):
    return ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (w, h, w, h),
            '<defs><radialGradient id="bg" cx="0.3" cy="0.2" r="1.05"><stop offset="0" stop-color="%s"/><stop offset="0.5" stop-color="%s"/>'
            '<stop offset="1" stop-color="%s"/></radialGradient></defs>' % (BG_IN, BG_MID, BG_OUT),
            '<rect width="%d" height="%d" fill="url(#bg)"/>' % (w, h)]


def banner():
    W, H = 1920, 1080
    o = background(W, H)
    o.append('<image href="board-corners.svg" x="0" y="0" width="%d" height="%d"/>' % (W, H))
    # the faint white crown behind the red one, offset up and right, as on the header (PK, 2026-12-06)
    o.append('<image href="board-emblem-white.svg" x="%d" y="200" width="368" height="368" opacity="0.10"/>' % ((W - 300) // 2 + 45))
    o.append('<image href="board-emblem.svg" x="%d" y="250" width="300" height="300"/>' % ((W - 300) // 2))
    o.append(text(W // 2, 690, "Reprisal", 150, INK, 700, "middle", italic=True))
    o.append(text(W // 2, 780, "TOWER BOSS RAID", 46, ACCENT_SOFT, 600, "middle", spacing=8))
    o.append(text(W // 2, 880, "Your base was raided a hundred times. This time, the boss comes too.", 36, INK, 400, "middle"))
    o.append('</svg>')
    return "\n".join(o) + "\n"


def header():
    W, H = 1300, 372
    o = background(W, H)
    # a big white crown behind the red one, offset up and right, faint (PK, 2026-12-06: "the crown, in white, on the back, offset")
    o.append('<image href="board-emblem-white.svg" x="840" y="40" width="270" height="270" opacity="0.10"/>')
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

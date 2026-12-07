"""Draw Reprisal's two page images, with the same colours, frame and emblem as the settings board (tools/settings_board.py):
- reprisal-banner (1920 x 1080): the first image of the mod page and its gallery thumbnail; emblem, name, promise, game image.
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
    """The family layout of the mod cards (Growing Grounds, Beryl, Palished): the emblem, the name in heavy italic capitals and
    a two-line promise on the left; a real game image on the right, framed (PK, 2026-12-06: "Put an actual screen shot").
    The image is banner-shot.png: the frame at 1:05 of PK's recording of Bjorn's raid (2026-12-06 21:58), cropped 520 px off each side and
    45 / 303 px off the top / bottom (the window bar out, the boss bar and the hit in), never retouched."""
    W, H = 1920, 1080
    o = background(W, H)
    o.append('<image href="board-corners.svg" x="0" y="0" width="%d" height="%d"/>' % (W, H))
    o.append('<image href="board-emblem.svg" x="60" y="170" width="280" height="280"/>')
    o.append(text(104, 590, "REPRISAL", 168, INK, 800, italic=True))
    o.append(text(110, 680, "Your base was raided.", 56, ACCENT_SOFT, 500, italic=True))
    o.append(text(110, 750, "Now the boss comes too.", 56, ACCENT_SOFT, 500, italic=True))
    x, y, w, h = 935, 202, 840, 630   # 4:3, as the shot; centred between the lettering and the right edge
    o.append('<rect x="%d" y="%d" width="%d" height="%d" fill="#13040b"/>' % (x, y, w, h))
    o.append('<image href="banner-shot.png" x="%d" y="%d" width="%d" height="%d" preserveAspectRatio="xMidYMid slice"/>' % (x, y, w, h))
    o.append('<rect x="%.2f" y="%.2f" width="%.1f" height="%.1f" fill="none" stroke="%s" stroke-opacity="0.5" stroke-width="2"/>'
             % (x + 1, y + 1, w - 2, h - 2, ACCENT_SOFT))
    o.append('</svg>')
    return "\n".join(o) + "\n"


def header():
    W, H = 1300, 372
    o = background(W, H)
    # a big white crown behind the red one, offset up and right, faint (PK, 2026-12-06: "the crown, in white, on the back, offset")
    o.append('<image href="board-emblem-white.svg" x="826" y="45" width="300" height="300" opacity="0.10"/>')
    o.append('<image href="board-emblem.svg" x="770" y="40" width="280" height="280"/>')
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

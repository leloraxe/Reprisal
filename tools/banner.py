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


# ---------------------------------------------------------------- the lettering
# The family's angular italic capitals (Palished, Growing Grounds, Beryl): a white face, one fused dark backing slid down
# the stems (the 3D), a dark outline, an accent stripe under the feet on the baseline; counters filled with the backing.
# Glyphs on a 100-unit grid, y down, stems 26 wide, chamfers 12 (the grammar of Palished's d-gem lettering, redrawn here).
GLYPHS = {
    "R": (76, [(0, 0), (64, 0), (76, 12), (76, 48), (64, 58), (76, 100), (50, 100), (40, 64), (26, 64), (26, 100), (0, 100)],
          [[(26, 20), (50, 20), (50, 44), (26, 44)]]),
    "E": (68, [(0, 0), (68, 0), (68, 20), (26, 20), (26, 40), (60, 40), (60, 60), (26, 60), (26, 80), (68, 80), (68, 100), (0, 100)], []),
    "P": (74, [(0, 0), (62, 0), (74, 12), (74, 52), (62, 64), (26, 64), (26, 100), (0, 100)], [[(26, 20), (48, 20), (48, 44), (26, 44)]]),
    "I": (26, [(0, 0), (26, 0), (26, 100), (0, 100)], []),
    "S": (76, [(12, 0), (76, 0), (76, 20), (26, 20), (26, 40), (64, 40), (76, 52), (76, 88), (64, 100), (0, 100), (0, 80), (50, 80),
               (50, 60), (12, 60), (0, 48), (0, 12)], []),
    "A": (76, [(12, 0), (64, 0), (76, 12), (76, 100), (50, 100), (50, 68), (26, 68), (26, 100), (0, 100), (0, 12)],
          [[(26, 20), (50, 20), (50, 48), (26, 48)]]),
    "L": (62, [(0, 0), (26, 0), (26, 80), (55, 80), (55, 100), (0, 100)], []),
}
SKEW, GAP, DEPTH, THICK, OUTLINE, STRIPE_H = 0.21, 12, 10.5, 3.0, 9.0, 7.5
DEEP = "#13040b"


def _ring(pts):
    return "M" + " ".join("%.2f %.2f" % p for p in pts) + "Z"


def wordmark(word, scale, ox, oy):
    """SVG parts of the word, its top-left at (ox, oy) for an unskewed glyph, its cap height 100 * scale."""
    place = lambda pen, x, y: ((pen + x + (100 - y) * SKEW) * scale + ox, y * scale + oy)
    vx, vy = -DEPTH * SKEW * scale, DEPTH * scale
    faces, backs, inks, stripes, pen = [], [], [], [], 0.0
    for i, ch in enumerate(word):
        if i:
            pen += GAP
        width, outer, holes = GLYPHS[ch]
        ring = [place(pen, x, y) for x, y in outer]
        faces.append(_ring(ring) + "".join(_ring([place(pen, x, y) for x, y in h]) for h in holes))
        moved = [(x + vx, y + vy) for x, y in ring]
        backs.append(_ring(ring) + _ring(moved) + "".join(
            _ring([ring[k], ring[(k + 1) % len(ring)], moved[(k + 1) % len(ring)], moved[k]]) for k in range(len(ring))))
        inks.extend(_ring([place(pen, x, y) for x, y in h]) for h in holes)
        for k in range(len(outer)):
            (xa, ya), (xb, yb) = outer[k], outer[(k + 1) % len(outer)]
            if ya == 100 and yb == 100:
                lo, hi = min(xa, xb) - THICK / 2, max(xa, xb) + THICK / 2
                a, b = place(pen, lo, 100), place(pen, hi, 100)
                sv = (-STRIPE_H * SKEW * scale, STRIPE_H * scale)
                stripes.append(_ring([a, b, (b[0] + sv[0], b[1] + sv[1]), (a[0] + sv[0], a[1] + sv[1])]))
        pen += width
    return [
        '<path d="%s" fill="%s" fill-rule="nonzero" stroke="%s" stroke-width="%.2f" stroke-linejoin="round"/>'
        % ("".join(backs) + "".join(inks), DEEP, DEEP, OUTLINE * scale),
        '<path d="%s" fill="%s"/>' % ("".join(stripes), BOARD["accent"]),
        '<path d="%s" fill="%s" fill-rule="evenodd" stroke="%s" stroke-width="%.2f" stroke-linejoin="miter"/>'
        % ("".join(faces), INK, INK, THICK * scale),
    ]


def word_width(word):
    return sum(GLYPHS[c][0] for c in word) + GAP * (len(word) - 1) + 100 * SKEW


def background(w, h):
    return ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (w, h, w, h),
            '<defs><radialGradient id="bg" cx="0.3" cy="0.2" r="1.05"><stop offset="0" stop-color="%s"/><stop offset="0.5" stop-color="%s"/>'
            '<stop offset="1" stop-color="%s"/></radialGradient></defs>' % (BG_IN, BG_MID, BG_OUT),
            '<rect width="%d" height="%d" fill="url(#bg)"/>' % (w, h)]


# The banner is the Nexus card, so its corners are its own, not board-corners.svg (PK, 2026-12-11: "when hovered, the do touch the
# 4 corners"). On hover Nexus zooms the card's picture 1.046 about its centre and crops it to the card's 235 x 131 frame (object-fit
# cover), measured on PK's profile page; the stroke's outer edge sits on that cut: 42.2 px left and right, 28.4 px top and bottom.
# Same shape and tint as the boards' corners (PUBLICATION.md "Coins en L"), which stay at 51 px. Recipe shared with Palished:
# Palished/.local/card-corners-20261211/build.py.
CARD_W, CARD_H, CARD_HOVER = 235, 131, 1.046
ARM, STROKE, BOARD_CORNER = 45, 4.5, 51


def card_corner(w, h):
    """The corner point (the stroke's middle) from the left/right and top/bottom edges of a w x h card picture."""
    shown = max(CARD_W / w, CARD_H / h) * CARD_HOVER
    return (w - CARD_W / shown) / 2 + STROKE / 2, (h - CARD_H / shown) / 2 + STROKE / 2


def corners(w, h, cx, cy):
    lines = []
    for sx, sy in ((1, 1), (-1, 1), (1, -1), (-1, -1)):
        x, y = (cx if sx > 0 else w - cx), (cy if sy > 0 else h - cy)
        lines.append('<polyline points="%.2f,%.2f %.2f,%.2f %.2f,%.2f"/>' % (x + sx * ARM, y, x, y, x, y + sy * ARM))
    return ('<g fill="none" stroke="%s" stroke-width="%s" stroke-opacity="0.85">%s</g>' % (BOARD["accent"], STROKE, "".join(lines)))


def banner():
    """The family layout of the mod cards (Growing Grounds, Beryl, Palished): the emblem, the name in heavy italic capitals and
    a two-line promise on the left; a real game image on the right, framed (PK, 2026-12-06: "Put an actual screen shot").
    The image is banner-shot.png: the frame at 1:05 of PK's recording of Bjorn's raid (2026-12-06 21:58), cropped 520 px off each side and
    45 / 303 px off the top / bottom (the window bar out, the boss bar and the hit in), never retouched."""
    W, H = 1920, 1080
    o = background(W, H)
    # The content is laid out as it was inside the boards' 51 px corners, then grows with the card's corners (PK, 2026-12-11: "will
    # increase slightly the size of the content inside the main banner and also make it cleaner"): by the frame's height (x 1.042),
    # centred between the left and right corners (38 px on each side), its vertical middle kept. The game image becomes 875 x 656,
    # still below the shot's own 920 x 690.
    word_x, word_scale = 100, 1.22
    x, y, w, h = 935, 202, 840, 630   # 4:3, as the shot
    left = word_x - (DEPTH * SKEW + OUTLINE / 2) * word_scale   # the lettering's left ink
    cx, cy = card_corner(W, H)
    s = (H - 2 * cy) / (H - 2 * BOARD_CORNER)
    o.append('<g transform="matrix(%.5f 0 0 %.5f %.2f %.2f)">'
             % (s, s, (W - s * (x + w - left)) / 2 - s * left, (y + h / 2) * (1 - s)))
    o.append('<image href="board-emblem.svg" x="60" y="170" width="280" height="280"/>')
    o += wordmark("REPRISAL", word_scale, word_x, 468)   # the family's 3D lettering (PK, 2026-12-07: "Reprisal doesnt have the 3d text")
    o.append(text(110, 680, "Your base was raided.", 56, ACCENT_SOFT, 500, italic=True))
    o.append(text(110, 750, "Now the boss comes too.", 56, ACCENT_SOFT, 500, italic=True))
    o.append('<rect x="%d" y="%d" width="%d" height="%d" fill="#13040b"/>' % (x, y, w, h))
    o.append('<image href="banner-shot.png" x="%d" y="%d" width="%d" height="%d" preserveAspectRatio="xMidYMid slice"/>' % (x, y, w, h))
    o.append('<rect x="%.2f" y="%.2f" width="%.1f" height="%.1f" fill="none" stroke="%s" stroke-opacity="0.5" stroke-width="2"/>'
             % (x + 1, y + 1, w - 2, h - 2, ACCENT_SOFT))
    o.append('</g>')
    o.append(corners(W, H, cx, cy))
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

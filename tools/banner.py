"""Draw Reprisal's two page images, with the same colours, frame and emblem as the settings board (tools/settings_board.py):
- reprisal-banner (1920 x 1080): the first image of the mod page and its gallery thumbnail; the family layout: crown and name,
  promise, the bosses' tiles, over a softened frame of a raid.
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


# The family's banner layout (Growing Grounds' tools/banner, Palished's banner draft of 2026-12-11; PK, 2026-12-12: "from the design of
# Palished and GG's, their new design, we redo the banner of Reprisal", then "IRock this"): the crown beside the 3D name, centred; the
# promise on one line, one accent word; a row of tiles; the card corners. Draft: .local/banner-family-20261212/.
TAGLINE = [("Your base was raided. Now the ", INK), ("boss", BOARD["accent"]), (" comes too.", INK)]
# The seven tower bosses' Pals in tower order (Zoe, Lily, Axel, Marcus, Victor, Saya, Bjorn), then the game's alpha skull for the
# alphas of raids of Pals. Game icons from Pal-Windows.pak: tools/boss_icons.py writes them into banner-bosses/.
TILES = ["pal-ElecPanda", "pal-LilyQueen", "pal-ThunderDragonMan", "pal-Horus", "pal-BlackGriffon", "pal-MoonQueen",
         "pal-SnowTigerBeastman", "alpha"]
LAYOUT = dict(word_w=1060, mark_gap=50, tag_size=76, tag_gap=50, icon=152, icon_gap=34, icon_gap_above=60)   # PK, 12 Dec.: tagline and tiles too small on the Nexus card
EMBLEM_BOX = (96, 104, 416, 408)    # the crown, its shadow included, in board-emblem.svg's 512 units
TILE, TILE_OP = "#1c0610", 0.88


def _tile(k, x, y, sz):
    if k == "alpha":                # the game's boss marker badge: red disc, white rim, the skull
        r, cx, cy = sz * 0.30, x + sz / 2, y + sz / 2
        return ('<circle cx="%.1f" cy="%.1f" r="%.1f" fill="#9c1f2c" stroke="#ffffff" stroke-width="3"/>'
                '<image href="banner-bosses/boss-skull.png" x="%.1f" y="%.1f" width="%.1f" height="%.1f"/>'
                % (cx, cy, r, cx - r * 0.78, cy - r * 0.78, r * 1.56, r * 1.56))
    p = 6
    return ('<clipPath id="c-%s"><rect x="%.1f" y="%.1f" width="%.1f" height="%.1f"/></clipPath>'
            '<image href="banner-bosses/%s.png" x="%.1f" y="%.1f" width="%.1f" height="%.1f" clip-path="url(#c-%s)" '
            'preserveAspectRatio="xMidYMid slice"/>' % (k, x + p, y + p, sz - 2 * p, sz - 2 * p, k, x + p, y + p, sz - 2 * p, sz - 2 * p, k))


def banner():
    """The backdrop is banner-backdrop.jpg: the frame at 1:05 of PK's recording of Bjorn's raid (2026-12-06 21:58), cut to
    1400 x 788 at (280, 190) (inside the HUD's side lists, under the boss bar), scaled to 1920 x 1080, blurred (sigma 5), then
    shaded here in the mod's wine red."""
    W, H, L = 1920, 1080, LAYOUT
    ws = L["word_w"] / word_width("REPRISAL")
    wh = 100 * ws
    mh = wh * 1.42                  # the crown a little taller than the letters
    ms = mh / (EMBLEM_BOX[3] - EMBLEM_BOX[1])
    mw = (EMBLEM_BOX[2] - EMBLEM_BOX[0]) * ms
    group = mw + L["mark_gap"] + L["word_w"]
    row = len(TILES) * L["icon"] + (len(TILES) - 1) * L["icon_gap"]
    top = (H - (mh + L["tag_gap"] + L["tag_size"] + L["icon_gap_above"] + L["icon"])) / 2
    x0 = (W - group) / 2
    o = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (W, H, W, H),
         '<defs><radialGradient id="shade" cx="50%%" cy="47%%" r="72%%"><stop offset="0" stop-color="%s" stop-opacity="0.48"/>'
         '<stop offset="1" stop-color="%s" stop-opacity="0.88"/></radialGradient>' % (BG_MID, BG_OUT),
         '<filter id="lift" x="-30%" y="-30%" width="160%" height="170%"><feGaussianBlur in="SourceAlpha" stdDeviation="9"/>'
         '<feOffset dy="8"/><feComponentTransfer><feFuncA type="linear" slope="0.55"/></feComponentTransfer>'
         '<feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter>',
         '<filter id="soft" x="-10%" y="-30%" width="120%" height="160%"><feGaussianBlur in="SourceAlpha" stdDeviation="12"/>'
         '<feOffset dy="10"/><feComponentTransfer><feFuncA type="linear" slope="0.6"/></feComponentTransfer>'
         '<feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter></defs>',
         '<image href="banner-backdrop.jpg" x="0" y="0" width="%d" height="%d" preserveAspectRatio="xMidYMid slice"/>' % (W, H),
         '<rect width="%d" height="%d" fill="%s" fill-opacity="0.12"/>' % (W, H, BG_IN),
         '<rect width="%d" height="%d" fill="url(#shade)"/>' % (W, H),
         '<g filter="url(#soft)">',
         '<image href="board-emblem.svg" x="%.2f" y="%.2f" width="%.2f" height="%.2f"/>' % (x0 - EMBLEM_BOX[0] * ms, top - EMBLEM_BOX[1] * ms, 512 * ms, 512 * ms)]
    o += wordmark("REPRISAL", ws, x0 + mw + L["mark_gap"] + (DEPTH * SKEW + OUTLINE / 2) * ws, top + (mh - wh) / 2 + wh * 0.04)
    o.append('</g>')
    spans = "".join('<tspan fill="%s">%s</tspan>' % (c, t) for t, c in TAGLINE)
    o.append('<text x="%d" y="%.1f" text-anchor="middle" font-family="Fira Sans" font-size="%d" font-weight="500" font-style="italic" '
             'filter="url(#soft)" xml:space="preserve">%s</text>' % (W / 2, top + mh + L["tag_gap"] + L["tag_size"] * 0.78, L["tag_size"], spans))
    iy = top + mh + L["tag_gap"] + L["tag_size"] + L["icon_gap_above"]
    sz = L["icon"]
    for j, k in enumerate(TILES):
        x = (W - row) / 2 + j * (sz + L["icon_gap"])
        o.append('<g filter="url(#lift)"><rect x="%.1f" y="%.1f" width="%d" height="%d" fill="%s" fill-opacity="%s"/>%s'
                 '<rect x="%.1f" y="%.1f" width="%d" height="%d" fill="none" stroke="%s" stroke-opacity="0.6" stroke-width="3"/></g>'
                 % (x, iy, sz, sz, TILE, TILE_OP, _tile(k, x, iy, sz), x + 1.5, iy + 1.5, sz - 3, sz - 3, ACCENT_SOFT))
    o.append(corners(W, H, *card_corner(W, H)))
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

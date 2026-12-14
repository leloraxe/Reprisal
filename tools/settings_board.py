"""Draw a mod's settings board (1280 x 720) from a small description: one SVG, one PNG beside it.
Usage: python3 tools/settings_board.py [output folder]   (default: assets/showcase/). Needs Fira Sans and rsvg-convert.

The board is the same for every mod; a mod changes only BOARD below: its accent colours, its texts and its rows.
The cells follow the game's own World Settings rows: a dark band, a thin slider line with a diamond knob, and for an
On/Off row the game's two buttons, OFF and ON, the chosen one filled (seen in the game on 2026-12-03). A row is a slider (default, lowest, highest, how the value reads) or a switch.
Rows fill a two-column grid, left to right; `example`, when given, takes the cell after the last row (use it when the
rows leave one cell empty). Up to six cells get the roomy rhythm, seven or eight the tight one; more than eight do not
fit this board. Every row name is drawn at ONE size: the largest, up to 27, at which the longest row still fits.

No name strip above the title (PK, 2026-12-03: "i dont like this in your design"). `emblem`, when given, is the mod's
emblem file beside the board: it is placed before the title.

The corner frame is NOT drawn here: it is the asset board-corners.svg, which sits beside the boards (assets/showcase/) and
is placed as it is on every board of the mod, this one and any other page. Its one colour is the mod's accent."""
import subprocess, sys
from pathlib import Path

W, H = 1280, 720
INK, MUTED, REST, BAND = "#ffffff", "#d8aab8", "#a8808e", "#13040b"
BG_IN, BG_MID, BG_OUT = "#571a35", "#341021", "#190611"   # dark wine red (PK, 2026-12-06: dark red, "a bit more blueish, but not blue"), was dark blue

# The seventeen World Settings rows of 0.4.0 do not fit one board (eight cells at most): the boss rows on the first board,
# the alphas, the raiders and the loot on the second, the enhanced raid on the third. Names and defaults as the game's page shows them (src/menu.lua).
BOARD = {
    "file": "reprisal-settings",
    "corners": "board-corners.svg",   # the shared corner frame, beside the board; never redrawn
    "emblem": "board-emblem.svg",     # the mod's emblem (its logo without the ground), beside the board; never redrawn
    "accent": "#ff6b5e", "accent_soft": "#ffb9b0",
    "title": "Your raids. Your odds.",
    "subtitle": "Seventeen controls in World Settings. First, the boss.",
    "note": ["World Settings for local worlds", "config.lua for dedicated servers"],
    "rows": [
        {"icon": "dice", "name": "Boss chance after a boss raid", "value": "0%", "at": 0, "low": 0, "high": 100, "ends": ("0%", "100%")},
        {"icon": "trend", "name": "Chance gained per raid", "value": "10%", "at": 10, "low": 0, "high": 40, "ends": ("Off", "40%")},
        {"icon": "crown", "name": "Highest boss level", "value": "100", "at": 100, "low": 20, "high": 120, "ends": ("20", "120")},
        {"icon": "chart", "name": "Boss level bonus", "value": "+0%", "at": 0, "low": 0, "high": 100, "ends": ("+0%", "+100%")},
        {"icon": "trophy", "name": "Only bosses you have beaten", "value": "On", "switch": True, "ends": ("Off", "On")},
        {"icon": "megaphone", "name": "Boss raid message", "value": "On", "switch": True, "ends": ("Off", "On")},
        {"icon": "coin", "name": "Boss raid cancel price", "value": "300%", "at": 300, "low": 100, "high": 1000, "ends": ("100%", "1000%")},
        {"icon": "shuffle", "name": "Random boss", "value": "Off", "switch": True, "ends": ("Off", "On")},
    ],
}

BOARD2 = dict(BOARD, file="reprisal-settings-raids", title="Your alphas. Your loot.",
              subtitle="Then the alphas, the raiders and the loot.", rows=[
    {"icon": "star", "name": "Alpha chance per raid of Pals", "value": "20%", "at": 20, "low": 0, "high": 100, "ends": ("0%", "100%")},
    {"icon": "radius", "name": "Alphas from any region", "value": "On", "switch": True, "ends": ("Off", "On")},
    {"icon": "shield", "name": "Escort at your level", "value": "On", "switch": True, "ends": ("Off", "On")},
    {"icon": "swords", "name": "Raiders fight back", "value": "On", "switch": True, "ends": ("Off", "On")},
    {"icon": "chest", "name": "Loot bonus", "value": "+0%", "at": 0, "low": 0, "high": 200, "ends": ("+0%", "+200%")},
])

BOARD3 = dict(BOARD, file="reprisal-settings-enhanced", title="Your raids. Bigger.",
              subtitle="And the enhanced raid: more raiders in every wave.", rows=[
    {"icon": "dice", "name": "Enhanced raid chance", "value": "50%", "at": 50, "low": 0, "high": 100, "ends": ("0%", "100%")},
    {"icon": "grid", "name": "Enhanced raid size, up to", "value": "+100%", "at": 100, "low": 50, "high": 300, "ends": ("+50%", "+300%")},
    {"icon": "trend", "name": "Enhanced raid grows with your base", "value": "Off", "switch": True, "ends": ("Off", "On")},
    {"icon": "crown", "name": "Enhanced boss raids", "value": "On", "switch": True, "ends": ("Off", "On")},
])

# Drawn in a 30 x 30 box as an outline in the mod's accent colour; {c} is that colour, for the few filled dots.
ICONS = {
    "shuffle": '<path d="M4 9 H9 C16 9 14 21 21 21 H26"/><polyline points="22.5,17.5 26,21 22.5,24.5"/><path d="M4 21 H9 C16 21 14 9 21 9 H26"/><polyline points="22.5,5.5 26,9 22.5,12.5"/>',
    "dice": '<rect x="3" y="3" width="24" height="24" rx="6"/><circle cx="9.5" cy="8.5" r="1.7" fill="{c}"/><circle cx="9.5" cy="15" r="1.7" fill="{c}"/><circle cx="9.5" cy="21.5" r="1.7" fill="{c}"/><circle cx="20.5" cy="8.5" r="1.7" fill="{c}"/><circle cx="20.5" cy="15" r="1.7" fill="{c}"/><circle cx="20.5" cy="21.5" r="1.7" fill="{c}"/>',   # the six (PK, 2026-12-13: "use a 6")
    "trend": '<polyline points="3,22 11,14 16,19 26,8"/><polyline points="19,8 26,8 26,15"/>',
    "crown": '<path d="M5 21 L4 9 L10.5 15 L15 6 L19.5 15 L26 9 L25 21 Z"/><line x1="6" y1="26" x2="24" y2="26"/>',
    "trophy": '<path d="M9 4.5 H21 V12 a6 6 0 0 1 -12 0 Z"/><path d="M9 7 H5 V8.5 a4 4 0 0 0 4 4"/><path d="M21 7 H25 V8.5 a4 4 0 0 1 -4 4"/><line x1="15" y1="18" x2="15" y2="25"/><line x1="10" y1="26" x2="20" y2="26"/>',
    "megaphone": '<path d="M4 12.5 V17.5 H8.5 L18.5 24 V6 L8.5 12.5 Z"/><path d="M22 11 a5.5 5.5 0 0 1 0 8"/><path d="M25 7.5 a10 10 0 0 1 0 15"/>',
    "chart": '<rect x="4" y="18" width="5" height="8" rx="1"/><rect x="12.5" y="12" width="5" height="14" rx="1"/><rect x="21" y="5" width="5" height="21" rx="1"/>',
    "range": '<circle cx="15" cy="15" r="3.5"/><circle cx="15" cy="15" r="11" stroke-dasharray="4.2 3.5"/>',
    "radius": '<circle cx="15" cy="15" r="11.5"/><circle cx="15" cy="15" r="5.5" stroke-dasharray="3 2.8"/><circle cx="15" cy="15" r="1.4" fill="{c}"/>',
    "chest": '<path d="M4 14 V10 a4 4 0 0 1 4 -4 H22 a4 4 0 0 1 4 4 V14"/><rect x="4" y="14" width="22" height="11" rx="2"/><line x1="15" y1="12" x2="15" y2="18"/>',
    "coin": '<circle cx="15" cy="15" r="11"/><circle cx="15" cy="15" r="7" stroke-dasharray="2.6 2.4"/><line x1="15" y1="11" x2="15" y2="19"/>',
    "grid": '<rect x="4" y="4" width="22" height="22" rx="3"/><line x1="11.3" y1="4" x2="11.3" y2="26"/><line x1="18.7" y1="4" x2="18.7" y2="26"/><line x1="4" y1="11.3" x2="26" y2="11.3"/><line x1="4" y1="18.7" x2="26" y2="18.7"/>',
    "torch": '<path d="M15 2.5 C18.5 6.5 20 8.5 20 11.5 a5 5 0 0 1 -10 0 C10 8.5 12 7 15 2.5 Z"/><line x1="9.5" y1="18" x2="20.5" y2="18"/><path d="M11.5 18 L13.5 28 H16.5 L18.5 18"/>',
    "star": '<polygon points="15,3.5 17.9,11.5 26.4,11.8 19.8,17.1 22.1,25.2 15,20.5 7.9,25.2 10.2,17.1 3.6,11.8 12.1,11.5"/>',
    "shield": '<path d="M15 3.5 L25 7 V14 C25 20 20.5 24.5 15 26.5 C9.5 24.5 5 20 5 14 V7 Z"/><polyline points="10.5,15 14,18.5 20,11.5"/>',
    "swords": '<line x1="5" y1="5" x2="21" y2="21"/><line x1="25" y1="5" x2="9" y2="21"/><line x1="18" y1="24" x2="24" y2="18"/><line x1="6" y1="18" x2="12" y2="24"/>',
    "heart": '<path d="M15 26 C7 20 4 16 4 11.5 a5.5 5.5 0 0 1 11 -1.5 a5.5 5.5 0 0 1 11 1.5 C26 16 23 20 15 26 Z"/>',
}

ROOMY = {"band": 118, "pitch": 132, "top": 254, "icon": 16, "name": 40, "line": 70, "ends": 103}   # up to three grid rows
TIGHT = {"band": 94, "pitch": 102, "top": 250, "icon": 8, "name": 32, "line": 55, "ends": 83}      # four grid rows
PAD = 18   # from the edge of a band to its content


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def width(s, size, weight="medium", spacing=0):
    """The drawn width of a line, measured with the real font when Pillow and fc-match are there."""
    try:
        from PIL import ImageFont
        path = subprocess.run(["fc-match", "-f", "%{file}", "Fira Sans:" + weight], capture_output=True, text=True, check=True).stdout
        return ImageFont.truetype(path, size).getlength(s) + spacing * len(s)
    except Exception:
        return len(s) * (0.6 * size + spacing)


def text(x, y, s, size, fill, weight=400, anchor="start", italic=False, spacing=0):
    return ('<text x="%s" y="%s" font-family="Fira Sans" font-size="%s" font-weight="%s"%s%s text-anchor="%s" fill="%s">%s</text>'
            % (x, y, size, weight, ' font-style="italic"' if italic else '', ' letter-spacing="%s"' % spacing if spacing else '',
               anchor, fill, esc(s)))


def icon(b, name, x, y):
    return ('<g transform="translate(%s %s)" fill="none" stroke="%s" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">%s</g>'
            % (x, y, b["accent"], ICONS[name].replace("{c}", b["accent"])))


def band(x, y, w, m):
    return ['<rect x="%s" y="%s" width="%s" height="%s" fill="%s" fill-opacity="0.5"/>' % (x, y, w, m["band"], BAND),
            '<rect x="%s" y="%s" width="%s" height="1" fill="%s" fill-opacity="0.07"/>' % (x, y, w, INK)]


def diamond(cx, cy, r, fill, stroke=None):
    return ('<polygon points="%.1f,%.1f %.1f,%.1f %.1f,%.1f %.1f,%.1f" fill="%s"%s/>'
            % (cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy, fill, ' stroke="%s" stroke-width="2"' % stroke if stroke else ''))


def cell(b, row, bx, y, bw, m, size):
    x, w = bx + PAD, bw - 2 * PAD
    out = band(bx, y, bw, m) + [icon(b, row["icon"], x, y + m["icon"]), text(x + 44, y + m["name"], row["name"], size, INK, 500)]
    ly = y + m["line"]
    if row.get("switch"):   # the game's On/Off row: two buttons side by side, the chosen one filled
        top, high, gap = y + (m["name"] + m["band"]) // 2 - 13, 34, 8
        half = (w - gap) / 2.0
        for i, label in enumerate(row["ends"]):
            chosen = row["value"] == label
            bx2 = x + i * (half + gap)
            if chosen:
                out.append('<rect x="%.1f" y="%s" width="%.1f" height="%s" fill="%s"/>' % (bx2, top, half, high, b["accent"]))
            out.append('<rect x="%.1f" y="%s" width="%.1f" height="2" fill="%s"%s/>'
                       % (bx2, top + high, half, INK if chosen else REST, '' if chosen else ' fill-opacity="0.6"'))
            out.append(text(bx2 + half / 2, top + 24, label.upper(), 20, INK if chosen else MUTED, 600, "middle", spacing=1))
        return out
    out.append(text(x + w, y + m["name"] + 2, row["value"], 32, b["accent"], 700, "end"))
    share = (row["at"] - row["low"]) / float(row["high"] - row["low"])
    kx = x + 11 + share * (w - 22)
    out.append('<line x1="%s" y1="%s" x2="%s" y2="%s" stroke="%s" stroke-opacity="0.6" stroke-width="3"/>' % (x, ly, x + w, ly, REST))
    out.append('<line x1="%s" y1="%s" x2="%.1f" y2="%s" stroke="%s" stroke-width="3"/>' % (x, ly, kx, ly, INK))
    out.append(diamond(kx, ly, 11, INK, BG_OUT))
    out.append(diamond(kx, ly, 4, b["accent"]))
    out.append(text(x, y + m["ends"], row["ends"][0], 20, MUTED))
    out.append(text(x + w, y + m["ends"], row["ends"][1], 20, MUTED, anchor="end"))
    return out


def example(b, ex, bx, y, bw, m, size):
    x, w = bx + PAD, bw - 2 * PAD
    out = band(bx, y, bw, m) + [icon(b, ex["icon"], x, y + m["icon"]), text(x + 44, y + m["name"], ex["name"], size, INK, 500)]
    base, wide, gap = y + m["ends"] + 3, 30, 9
    room = base - (y + m["name"]) - 26          # what is left under the name for the tallest bar and its crown
    top, low = max(ex["bars"]), 7
    for i, v in enumerate(ex["bars"]):
        h = low + (room - 6 - low) * v / float(top)
        out.append('<rect x="%s" y="%.1f" width="%s" height="%.1f" rx="3" fill="%s" fill-opacity="%.2f"/>'
                   % (x + i * (wide + gap), base - h, wide, h, b["accent"], 0.45 + 0.55 * (i + 1) / len(ex["bars"])))
    kx = x + len(ex["bars"]) * (wide + gap)
    out.append('<rect x="%s" y="%s" width="%s" height="%s" rx="3" fill="%s"/>' % (kx, base - room, wide, room, INK))
    out.append('<polygon points="%s,%s %s,%s %s,%s %s,%s %s,%s %s,%s %s,%s" fill="%s"/>'
               % (kx + 3, base - room - 4, kx + 3, base - room - 13, kx + 10, base - room - 8, kx + 15, base - room - 16,
                  kx + 20, base - room - 8, kx + 27, base - room - 13, kx + 27, base - room - 4, INK))
    h = low + (room - 6 - low) * ex["then"] / float(top)
    out.append('<rect x="%s" y="%.1f" width="%s" height="%.1f" rx="3" fill="%s" fill-opacity="0.55"/>'
               % (kx + wide + gap, base - h, wide, h, b["accent"]))
    out.append(text(x + w, base - 28, ex["lines"][0], 20, MUTED, anchor="end"))
    out.append(text(x + w, base - 1, ex["lines"][1], 20, MUTED, anchor="end"))
    return out


def name_size(cells, w):
    """One size for every row name: the largest, from 27 down, at which the longest name clears its value."""
    for size in (27, 26, 25, 24, 23, 22):
        if all(44 + width(c["name"], size) + 18 + (0 if c.get("switch") or "bars" in c else width(c["value"], 32, "bold")) <= w
               for c in cells):
            return size
    raise SystemExit("a row name is too long for this board, even at size 22")


def board(b):
    left, right, gap = 56, W - 56, 32
    bw = (right - left - gap) // 2
    o = ['<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">' % (W, H, W, H),
         '<defs><radialGradient id="bg" cx="0.3" cy="0.2" r="1.05"><stop offset="0" stop-color="%s"/><stop offset="0.5" stop-color="%s"/>'
         '<stop offset="1" stop-color="%s"/></radialGradient></defs>' % (BG_IN, BG_MID, BG_OUT),
         '<rect width="%d" height="%d" fill="url(#bg)"/>' % (W, H)]
    o.append('<image href="%s" x="0" y="0" width="%d" height="%d"/>' % (esc(b["corners"]), W, H))
    tx = left + PAD
    if b.get("emblem"):   # the mod's emblem (its logo without the ground), a file beside the board, before the title
        o.append('<image href="%s" x="%s" y="94" width="104" height="104"/>' % (esc(b["emblem"]), tx))
        tx += 124
    o.append(text(tx, 150, b["title"], 58, INK, 700, italic=True))
    o.append(text(tx, 196, b["subtitle"], 26, b["accent_soft"], 500))
    for i, line in enumerate(b["note"]):
        o.append(text(right - PAD, 168 + i * 28, line, 21, MUTED, anchor="end", italic=True))
    cells = list(b["rows"]) + ([b["example"]] if b.get("example") else [])
    rows = (len(cells) + 1) // 2
    if rows > 4:
        raise SystemExit("this board holds eight cells at most, %d were given" % len(cells))
    m = ROOMY if rows <= 3 else TIGHT
    size = name_size(cells, bw - 2 * PAD)
    for i, c in enumerate(cells):
        x = left + (i % 2) * (bw + gap)
        y = m["top"] + (i // 2) * m["pitch"]
        o += example(b, c, x, y, bw, m, size) if "bars" in c else cell(b, c, x, y, bw, m, size)
    o.append('</svg>')
    return "\n".join(o) + "\n"


def draw(b, out):
    out.mkdir(parents=True, exist_ok=True)
    corners = out / b["corners"]
    if not corners.is_file():
        raise SystemExit("the corner frame %s is not beside the board: copy the mod's board-corners.svg there" % corners)
    if ('color="%s"' % b["accent"]) not in corners.read_text(encoding="utf-8"):
        raise SystemExit("the corner frame %s is not in this board's accent colour %s" % (corners, b["accent"]))
    if b.get("emblem") and not (out / b["emblem"]).is_file():
        raise SystemExit("the emblem %s is not beside the board: copy the mod's board-emblem.svg there" % (out / b["emblem"]))
    svg = out / (b["file"] + ".svg")
    svg.write_text(board(b), encoding="utf-8")
    subprocess.run(["rsvg-convert", "-o", str(svg.with_suffix(".png")), str(svg)], check=True)
    return svg.with_suffix(".png")


if __name__ == "__main__":
    for b in (BOARD, BOARD2, BOARD3):
        print(draw(b, Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parent.parent / "assets" / "showcase"))

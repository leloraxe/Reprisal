"""Reprisal's World Settings picture for the pages: the game's own list, a few rows, then a fade, so it reads as a long list,
over a blurred frame of a raid (PK, 2026-12-13: "follow the style of how GG's handle the showcase of settings", "have the image
of the gif on the background"). Growing Grounds' picture is the model; this one is drawn on its own, from Reprisal's code.
The rows, their order, ranges and kinds come from R.WORLD_FIELDS (src/rules.lua) and their titles from src/menu.lua; only the
defaults and the icons are written here, and every key of R.WORLD_FIELDS must have one.
Usage: python3 tools/settings_list.py   -> assets/showcase/reprisal-settings-list.svg and .png. Needs Fira Sans and rsvg-convert."""
import re, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from settings_board import text, diamond, esc, ICONS, BOARD   # the boards' font, diamond, icons and accent

OUT = ROOT / "assets/showcase"
W, H = 1280, 720
ACCENT, SOFT = BOARD["accent"], BOARD["accent_soft"]
INK, MUTED, REST, BAND = "#ffffff", "#e3bcc6", "#b08a98", "#16050c"
SHADE = "#1c0610"
BACKDROP = "reprisal-settings-backdrop.jpg"   # a frame of raid-bjorn-fight.webp, the fight on the page
TITLE = "Your raids. Your odds."
NOTE = ["World Settings for local worlds", "config.lua for dedicated servers"]
LIST = {"x": 76, "top": 204, "width": 1110, "row": 74, "gap": 10, "nameSize": 27, "valueSize": 30,
        "slider": (610, 930), "fadeFrom": 470, "fadeTo": 700}
SHOWN = 6   # rows fully or partly seen, for the scrollbar's thumb

# The defaults as a new world shows them (config.lua), and an icon per row.
DEFAULTS = {
    "chanceStartPercent": (0, "dice"), "chanceStepPercent": (10, "trend"), "maxBossLevel": (100, "crown"),
    "bossLevelBonus": (0, "chart"), "requireBeaten": (True, "trophy"), "announce": (True, "megaphone"),
    "bossCancelPercent": (300, "coin"), "randomBoss": (False, "shuffle"), "alphaChancePercent": (20, "star"),
    "alphasAnyRegion": (True, "radius"), "raiseEscort": (True, "shield"), "enhancedChancePercent": (50, "dice"),
    "raidSizeMaxPercent": (100, "grid"), "raidGrowth": (False, "trend"), "enhancedBoss": (True, "crown"),
    "fightBack": (True, "swords"), "lootBonusPercent": (0, "chest"),
}


def fields():
    src = (ROOT / "src/rules.lua").read_text(encoding="utf-8")
    block = src[src.index("R.WORLD_FIELDS = {"):]
    block = block[:block.index("\n}\n")]
    rows = []
    for line in block.splitlines():
        m = re.search(r'\{ key = "(\w+)", kind = "(\w+)"(.*?)\}', line)
        if not m:
            continue
        f = {"key": m.group(1), "kind": m.group(2)}
        for k, v in re.findall(r'(\w+) = ("[^"]*"|[\w.]+)', m.group(3)):
            f[k] = v.strip('"')
        rows.append(f)
    menu = (ROOT / "src/menu.lua").read_text(encoding="utf-8")
    for f in rows:
        t = re.search(r'\b%s = \{ "Reprisal: ([^"]+)"' % f["key"], menu)
        if not t:
            raise SystemExit("no title in src/menu.lua for " + f["key"])
        f["name"] = t.group(1)
        if f["key"] not in DEFAULTS:
            raise SystemExit("no default written here for " + f["key"])
        f["value"], f["icon"] = DEFAULTS[f["key"]]
    if set(DEFAULTS) != {f["key"] for f in rows}:
        raise SystemExit("DEFAULTS names a row R.WORLD_FIELDS does not have")
    return rows


def shown(f):
    if f["kind"] == "switch":
        return "On" if f["value"] else "Off"
    v = f["value"]
    if f.get("off") == "true" and v == 0:
        return "Off"
    return ("+" if f.get("plus") == "true" else "") + str(v) + f.get("unit", "")


def icon(name, x, y):
    return ('<g transform="translate(%s %s)" fill="none" stroke="%s" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">%s</g>'
            % (x, y, ACCENT, ICONS[name].replace("{c}", ACCENT)))


def picture(rows):
    L = LIST
    o = ['<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="%d" height="%d" viewBox="0 0 %d %d">' % (W, H, W, H),
         '<defs><filter id="soft" x="-5%" y="-5%" width="110%" height="110%"><feGaussianBlur stdDeviation="7"/></filter>' +
         '<linearGradient id="fade" x1="0" y1="%d" x2="0" y2="%d" gradientUnits="userSpaceOnUse">' % (L["fadeFrom"], L["fadeTo"]) +
         '<stop offset="0" stop-color="#fff"/><stop offset="1" stop-color="#fff" stop-opacity="0"/></linearGradient>'
         '<mask id="listfade" maskUnits="userSpaceOnUse" x="0" y="0" width="%d" height="%d"><rect width="%d" height="%d" fill="url(#fade)"/></mask></defs>' % (W, H, W, H),
         '<image href="%s" x="-40" y="-24" width="%d" height="%d" preserveAspectRatio="xMidYMid slice" filter="url(#soft)"/>' % (esc(BACKDROP), W + 80, H + 48),
         '<rect width="%d" height="%d" fill="%s" fill-opacity="0.72"/>' % (W, H, SHADE)]
    o.append(text(L["x"], 136, TITLE, 58, INK, 700, italic=True))
    for i, line in enumerate(NOTE):
        o.append(text(L["x"] + L["width"], 104 + i * 28, line, 21, MUTED, anchor="end", italic=True))
    out = []
    for i, f in enumerate(rows):
        y = L["top"] + i * (L["row"] + L["gap"])
        if y > H:
            break
        x, w = L["x"], L["width"]
        mid = y + L["row"] / 2
        out.append('<rect x="%d" y="%d" width="%d" height="%d" fill="%s" fill-opacity="0.62"/>' % (x, y, w, L["row"], BAND))
        out.append('<rect x="%d" y="%d" width="%d" height="1" fill="%s" fill-opacity="0.08"/>' % (x, y, w, INK))
        out.append(icon(f["icon"], x + 20, mid - 15))
        out.append(text(x + 70, mid + 10, f["name"], L["nameSize"], INK, 500))
        s0, s1 = x + L["slider"][0], x + L["slider"][1]
        if f["kind"] == "switch":   # the game's On/Off row: two buttons, the chosen one filled, no value beside them
            gap, high = 8, 34
            half = (x + w - 22 - s0 - gap) / 2.0   # the buttons reach the value column, as the game's row does
            top = mid - high / 2 - 1
            for k, label in enumerate(("Off", "On")):
                chosen = shown(f) == label
                bx = s0 + k * (half + gap)
                if chosen:
                    out.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%d" fill="%s"/>' % (bx, top, half, high, ACCENT))
                out.append('<rect x="%.1f" y="%.1f" width="%.1f" height="2" fill="%s"%s/>'
                           % (bx, top + high, half, INK if chosen else REST, '' if chosen else ' fill-opacity="0.6"'))
                out.append(text("%.1f" % (bx + half / 2), "%.1f" % (top + 24), label.upper(), 20, INK if chosen else MUTED, 600, "middle", spacing=1))
        else:
            lo, hi = float(f["min"]), float(f["max"])
            kx = s0 + 11 + (f["value"] - lo) / (hi - lo) * (s1 - s0 - 22)
            out.append('<line x1="%d" y1="%.1f" x2="%d" y2="%.1f" stroke="%s" stroke-opacity="0.6" stroke-width="3"/>' % (s0, mid, s1, mid, REST))
            out.append('<line x1="%d" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s" stroke-width="3"/>' % (s0, mid, kx, mid, INK))
            out.append(diamond(kx, mid, 11, INK, SHADE) + diamond(kx, mid, 4, ACCENT))
            out.append(text(x + w - 22, "%.1f" % (mid + 11), shown(f), L["valueSize"], ACCENT, 700, "end"))
    o.append('<g mask="url(#listfade)">%s</g>' % "".join(out))
    top, bottom = L["top"], L["fadeTo"]
    thumb = (bottom - top) * SHOWN / len(rows)
    o.append('<rect x="1206" y="%d" width="4" height="%d" fill="%s" fill-opacity="0.35"/>' % (top, bottom - top, REST))
    o.append('<rect x="1206" y="%d" width="4" height="%.1f" fill="%s" fill-opacity="0.85"/>' % (top, thumb, INK))
    o.append('<image href="%s" x="0" y="0" width="%d" height="%d"/>' % (BOARD["corners"], W, H))
    o.append("</svg>")
    return "\n".join(o) + "\n"


def main():
    rows = fields()
    if len(rows) != 17:
        raise SystemExit("R.WORLD_FIELDS holds %d rows, this picture was drawn for 17" % len(rows))
    svg = OUT / "reprisal-settings-list.svg"
    svg.write_text(picture(rows), encoding="utf-8")
    subprocess.run(["rsvg-convert", "-o", str(svg.with_suffix(".png")), str(svg)], check=True, cwd=OUT)
    print(svg.with_suffix(".png").relative_to(ROOT))


if __name__ == "__main__":
    main()

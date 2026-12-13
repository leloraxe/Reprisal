#!/usr/bin/env python3
"""Reprisal's animated banner (2026-12-12, PK: "merge your first gif into the background of the banner and have it
animated", then "yes"): the first image of the page descriptions; the still reprisal-banner.png stays the gallery image
and the Nexus card. The first gallery clip (raid-bjorn-arrives.webp: PK's recording of Bjorn's raid, 0:20-0:40, 12 fps) plays
under the banner, cut and softened as the still's backdrop (tools/banner.py), under the same shade; everything else is the
still's own drawing, as a transparent layer laid over each frame. Over the clip's length the tiles are selected one by one as in
Growing Grounds' banner, each boss tile turning to its trainer with the fight's name under the row (PK, 2026-12-12; tools/banner.py
draws each moment), so the layer is drawn for every frame.

  python3 -I tools/banner_anim.py   -> assets/showcase/reprisal-banner.webp; .local/banner-anim/ (master, frame sheet)
Needs PK's recording (not in the repo), ffmpeg and rsvg-convert. Draft: .local/banner-family-20261212/.
"""
import subprocess
from concurrent.futures import ThreadPoolExecutor
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
MOD = HERE.parent
SHOW = MOD / "assets/showcase"
sys.path.insert(0, str(HERE))
import banner  # noqa: E402

CLIP = Path.home() / "Videos/Screencasts/Screencast_20261206_215857.webm"
SPAN = (21.8, 18.2)            # start, length: the end of the first gallery clip, to 0:40 (PK: cut the length, not the quality; just under 10 MB)
FPS, WIDTH, QUALITY = 12, 1280, 78
CPU = ["nice", "-n", "19", "taskset", "-c", "1-3"]   # PK at the machine: three cores at most
OUT = MOD / ".local/banner-anim"            # private: the transparent layer, the master, the sheet


def _layer(n):
    """Frame n's drawing without the backdrop, as a transparent PNG."""
    svg = banner.banner(n / FPS, SPAN[1] / len(banner.TILES))
    line = next(l for l in svg.splitlines() if 'href="banner-backdrop.jpg"' in l)
    tmp = SHOW / (".banner-fg-%04d.svg" % n)    # beside its assets: librsvg reads no file above the SVG
    tmp.write_text(svg.replace(line + "\n", ""))
    try:
        subprocess.run(["nice", "-n", "19", "rsvg-convert", "-o", str(OUT / "fg" / ("%04d.png" % n)), str(tmp)], check=True)
    finally:
        tmp.unlink()


def foreground():
    (OUT / "fg").mkdir(parents=True, exist_ok=True)
    for old in (OUT / "fg").glob("*.png"):
        old.unlink()
    n = round(SPAN[1] * FPS)
    with ThreadPoolExecutor(3) as pool:          # PK at the machine: three cores at most
        list(pool.map(_layer, range(n)))
    return OUT / "fg" / "%04d.png"


def main():
    OUT.mkdir(exist_ok=True)
    fg = foreground()
    bg = "fps=%d,crop=1240:698:360:200,scale=1920:1080:flags=lanczos,gblur=sigma=5" % FPS
    graph = "[0:v]%s[bg];[bg][1:v]overlay=0:0:format=auto,format=yuv420p" % bg
    full = OUT / "anim-1920.mkv"                 # lossless-ish master for the sheet and later encodes
    subprocess.run(CPU + ["ffmpeg", "-v", "error", "-y", "-threads", "3", "-ss", str(SPAN[0]), "-t", str(SPAN[1]),
                          "-i", str(CLIP), "-framerate", str(FPS), "-i", str(fg), "-filter_complex", graph + "[v]", "-map", "[v]",
                          "-t", str(SPAN[1]), "-c:v", "libx264", "-crf", "12", "-preset", "veryfast", str(full)], check=True)
    webp = SHOW / "reprisal-banner.webp"
    subprocess.run(CPU + ["ffmpeg", "-v", "error", "-y", "-threads", "3", "-i", str(full), "-vf",
                          "scale=%d:-1:flags=lanczos" % WIDTH, "-c:v", "libwebp", "-quality", str(QUALITY), "-loop", "0",
                          str(webp)], check=True)
    subprocess.run(CPU + ["ffmpeg", "-v", "error", "-y", "-threads", "3", "-i", str(full), "-vf",
                          "select='not(mod(n\\,40))',scale=640:-1,tile=3x2", "-frames:v", "1", str(OUT / "anim-frames.png")],
                   check=True)
    print(webp, "%.1f MB" % (webp.stat().st_size / 1e6))


if __name__ == "__main__":
    main()

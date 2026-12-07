"""Build Reprisal's release archive: build/Reprisal-<version>.zip and its .sha256, from an allowlist, byte for byte.
Usage: python3 tools/release.py   (from anywhere; writes into build/, which git ignores).

The archive holds one folder, Reprisal/, ready to drop into a UE4SS Mods folder. It refuses to build when the shipped files
would not be the public ones: dev mode on, a version that disagrees, a src file main.lua loads that is missing from the
list (or one listed that it does not load), or a local file (counters, world settings, dev command files) in the list."""
from pathlib import Path
import hashlib
import json
import re
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
RUNTIME = ["enabled.txt", "config.lua", "loot.lua", "alphas.lua", "Scripts/main.lua", "assets/reprisal-mark.png"]
DOCS = ["README.md", "LICENSE.txt"]
LOCAL_ONLY = ("reprisal-state.txt", "world-settings.ini", "Scripts/cmd.txt", "Scripts/reply.txt", "reprisal.log", "STATUS.txt")


def require(ok, message):
    if not ok:
        raise SystemExit("release refused: " + message)


def version(root):
    m = re.search(r'^R\.VERSION = "([^"]+)"', (root / "src/rules.lua").read_text(encoding="utf-8"), re.M)
    require(m, "no R.VERSION in src/rules.lua")
    return m.group(1)


def src_files(root):
    main = (root / "Scripts/main.lua").read_text(encoding="utf-8")
    loaded = set(re.findall(r'load\("([a-z_]+)"\)', main))
    present = {p.stem for p in (root / "src").glob("*.lua")}
    require(loaded == present, "main.lua loads %s but src/ holds %s" % (sorted(loaded), sorted(present)))
    return ["src/%s.lua" % n for n in sorted(loaded)]


def validate(root, ver, files):
    require(not ver.endswith("-dev"), "the version %s is a development one" % ver)
    for name in ("config.lua", "loot.lua", "alphas.lua"):
        require(("Reprisal %s:" % ver) in (root / name).read_text(encoding="utf-8").splitlines()[0], "%s does not say %s on its first line" % (name, ver))
    cfg = (root / "config.lua").read_text(encoding="utf-8")
    require(re.search(r"^\s*dev = false,", cfg, re.M), "config.lua does not ship dev = false")
    require(not any(f.endswith(LOCAL_ONLY) for f in files), "a local-only file is in the list")
    require(len(set(files)) == len(files), "a file is listed twice")


def build(root=ROOT, out=BUILD):
    ver = version(root)
    files = RUNTIME[:5] + src_files(root) + RUNTIME[5:] + DOCS
    validate(root, ver, files)
    data = {"Reprisal/" + f: (root / f).read_bytes() for f in files}
    out.mkdir(parents=True, exist_ok=True)
    zpath = out / ("Reprisal-%s.zip" % ver)
    with zipfile.ZipFile(zpath, "w") as z:
        for name in sorted(data):
            info = zipfile.ZipInfo(name, (2026, 12, 6, 0, 0, 0))   # a fixed date: the same files give the same archive
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            z.writestr(info, data[name])
    with zipfile.ZipFile(zpath) as z:
        require(z.testzip() is None, "the archive fails its CRC check")
        require(sorted(z.namelist()) == sorted(data), "the archive's entries differ from the list")
        require(all(z.read(n) == b for n, b in data.items()), "an archived file differs from its source")
    digest = hashlib.sha256(zpath.read_bytes()).hexdigest()
    zpath.with_suffix(".zip.sha256").write_text("%s  %s\n" % (digest, zpath.name))
    (out / "release-manifest.json").write_text(json.dumps({
        "version": ver, "archive": zpath.name, "sha256": digest, "files": len(data),
        "file_sha256": {n: hashlib.sha256(b).hexdigest() for n, b in sorted(data.items())},
    }, indent=2) + "\n")
    print(zpath.name, len(data), "files", digest)
    return zpath


if __name__ == "__main__":
    build()

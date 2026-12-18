"""List files in a Godot 4 PCK (format v2/v3) with sizes; group by source directory.
Imported payloads (.godot/imported/<name>-<hash>.<ext>) are mapped to their source through the
project's .import sidecars. Usage: python3 pck_list.py <pck> <project> <out.json>"""
import json, re, struct, sys
from pathlib import Path
from collections import defaultdict

def read_pck(path):
    f = open(path, "rb")
    data = f.read(4)
    if data != b"GDPC":
        # embedded pck: find trailer
        f.seek(-4, 2)
        raise SystemExit("not a standalone pck")
    version, major, minor, patch = struct.unpack("<IIII", f.read(16))
    flags = 0; file_base = 0; dir_offset = 0
    if version >= 2:
        flags, file_base = struct.unpack("<IQ", f.read(12))
    if version >= 3:
        dir_offset, = struct.unpack("<Q", f.read(8))
        f.seek(dir_offset)
    else:
        f.read(16 * 4)
    count, = struct.unpack("<I", f.read(4))
    entries = []
    for _ in range(count):
        n, = struct.unpack("<I", f.read(4))
        name = f.read(n).rstrip(b"\0").decode("utf-8")
        off, size = struct.unpack("<QQ", f.read(16))
        f.read(16)
        fl, = struct.unpack("<I", f.read(4))
        entries.append((name.replace("res://", ""), size))
    return {"version": version, "godot": (major, minor, patch), "flags": flags, "entries": entries}

def import_map(project):
    m = {}
    for sidecar in Path(project).rglob("*.import"):
        if "/.godot/" in str(sidecar) or "/tmp/" in str(sidecar):
            continue
        try:
            text = sidecar.read_text(errors="ignore")
        except Exception:
            continue
        src = str(sidecar.relative_to(project))[:-len(".import")]
        for imp in re.findall(r'"res://(\.godot/imported/[^"\n]+)"', text):
            m[imp] = src
    return m

pck, project, out = sys.argv[1], Path(sys.argv[2]), sys.argv[3]
info = read_pck(pck)
imap = import_map(project)
rows = []
for name, size in info["entries"]:
    src = imap.get(name, name)
    if name.startswith(".godot/exported/"):
        src = ".godot/exported"
    rows.append((src, name, size))
total = sum(r[2] for r in rows)
def group(src, depth):
    parts = src.split("/")
    return "/".join(parts[:depth]) if len(parts) > depth else src
by2 = defaultdict(int); by3 = defaultdict(int)
for src, _n, size in rows:
    by2[group(src, 2)] += size; by3[group(src, 3)] += size
res = {"pck": pck, "version": info["version"], "count": len(rows), "total": total,
       "top_dirs2": sorted(by2.items(), key=lambda x: -x[1])[:40],
       "top_dirs3": sorted(by3.items(), key=lambda x: -x[1])[:60],
       "top_files": sorted(((s, src) for src, _n, s in rows), reverse=True)[:40],
       "files": [[src, n, s] for src, n, s in rows]}
Path(out).write_text(json.dumps(res, ensure_ascii=False, indent=1))
print("entries", len(rows), "total MB %.1f" % (total / 1e6))
for k, v in res["top_dirs2"][:28]:
    print("%8.1f MB  %s" % (v / 1e6, k))

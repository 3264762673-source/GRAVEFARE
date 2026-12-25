"""Generate per-chapter WebGL work lists from two five-chapter trace runs.

Use mobile_template.py --trace and benchmark_web.py once per tier. Supply
their output directories to --medium and --low. Use a cold medium run for
costs. A separate --timings directory may replace those estimates. Trace
files contain feature keys, never driver binaries or captured user data.
"""

from __future__ import annotations

import argparse
from collections import defaultdict
import json
from pathlib import Path
import re
from statistics import median


OUTPUT = Path(__file__).with_name("webgl") / "compile_catalog.gd.in"
# Godot 4.8 BaseMaterial3D fields in the order logged by the trace template.
PROPS = (
    "texture_filter detail_uv_layer transparency alpha_antialiasing_mode shading_mode blend_mode "
    "depth_draw_mode depth_test cull_mode diffuse_mode specular_mode billboard_mode detail_blend_mode "
    "roughness_texture_channel emission_operator distance_fade_mode stencil_mode stencil_flags stencil_compare "
    "stencil_reference heightmap_deep_parallax grow_enabled proximity_fade_enabled orm feature_mask flags"
).split()
DEFAULTS = (3, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 65536)
RECORD = re.compile(r'\[\d+/(\d{2})(\d{2})(\d+\.\d+):.*?"FIELD_SHADER  (.*?)", source:')


def read(directory, chapter):
    log = directory / f"run-{chapter - 1}.log"
    text = log.read_text()
    entries = re.findall(r'"BENCH_ENTRY (\{.*?\})", source:', text)
    if ('"BENCH_RESULT ok"' not in text or len(entries) != 1
            or json.loads(entries[0])["chapter"] != chapter or '"BENCH_MENU ' not in text
            or '"BENCH_PLAY ' not in text or "SHADER ERROR" in text or "SCRIPT ERROR" in text):
        raise ValueError(f"Expected one successful visit to chapter {chapter} in {log}")
    return text


def programs(text):
    segment = text.split('"BENCH_MENU ', 1)[1].split('"BENCH_PLAY ', 1)[0]
    for match in RECORD.finditer(segment):
        h, m, s, detail = match.groups()
        yield float(s) + int(m) * 60 + int(h) * 3600, detail.split("   ")


def estimates(directory):
    costs = defaultdict(list)
    for chapter in range(1, 6):
        rows = list(programs(read(directory, chapter)))
        for (start, fields), (end, _) in zip(rows, rows[1:]):
            # The gap between requests includes some CPU work. Discard
            # long non-compiler pauses. Never use this to advance the UI.
            ms = round(1000 * (end - start))
            if len(fields) == 4 and 10 <= ms <= 470:
                costs[tuple(fields[1:])].append(ms)
    return costs


def chapter_jobs(text, materials, costs):
    for key, record in re.findall(r'FIELD_KEY  (generated://field/\w+) (.*?)", source:', text):
        values = list(map(int, record.split()))
        if len(values) != len(DEFAULTS) or values != materials.setdefault(key, values):
            raise ValueError(f"Inconsistent material key {key}")
    jobs = {}
    for _, fields in programs(text):
        if len(fields) != 4 or not fields[0].startswith(("res://", "generated://field/")):
            continue
        path, mode, mask, _ = fields
        mode, mask = int(mode), int(mask)
        if mode not in range(4) or mask < 0 or mask >= 2 ** 32:
            raise ValueError(f"Unsupported scene specialization {fields}")
        times = costs.get(tuple(fields[1:]), ())
        estimate = round(median(times)) if times else (90 if mode >= 2 else 180)
        jobs[path.removeprefix("res://"), mode, mask] = max(20, min(estimate, 430))
    if not jobs:
        raise ValueError("No scene programs. Export with the trace template.")
    return jobs


def material_row(key, materials):
    if not key.startswith("generated:"):
        return ["res://" + key]
    values = materials[key]
    if values[PROPS.index("orm")]:
        raise ValueError(f"Add an ORM material recipe for {key}")
    flags = {name: value for name, value, default in zip(PROPS[:-2], values, DEFAULTS) if value != default}
    return [key, flags, values[-2], values[-1]]


def render(medium, low, timings=None):
    costs = estimates(timings or medium)
    materials = {}
    plans = [chapter_jobs(read(folder, i), materials, costs) for folder in (medium, low) for i in range(1, 6)]
    jobs = sorted({k for plan in plans for k in plan})
    sources = sorted({job[0] for job in jobs})

    def array(rows):
        return "[\n" + "".join("\t" + json.dumps(r) + ",\n" for r in rows) + "]\n"

    text = """extends RefCounted
## WebGL scene program requests observed in the single-thread export.
## Each entry references a real shader resource or a standard material key.
## The last column is measured cost in ms, used only to interleave work.

const SOURCES := """ + array(material_row(key, materials) for key in sources)
    text += "\nconst JOBS := " + array(
        [sources.index(k[0]), k[1], k[2], int(median(plan[k] for plan in plans if k in plan))] for k in jobs
    )
    for name, tier in (("MEDIUM", plans[:5]), ("LOW", plans[5:])):
        text += "\nconst " + name + " := " + array([jobs.index(k) for k in plan] for plan in tier)
    return text


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--medium", type=Path, required=True)
    cli.add_argument("--low", type=Path, required=True)
    cli.add_argument("--timings", type=Path)
    cli.add_argument("--check", action="store_true")
    args = cli.parse_args()
    text = render(args.medium, args.low, args.timings)
    if args.check:
        if OUTPUT.read_text() != text:
            raise SystemExit("Schedule mismatch")
    else:
        OUTPUT.write_text(text)
    print("WEBGL_SCHEDULE_OK", OUTPUT)


if __name__ == "__main__":
    main()

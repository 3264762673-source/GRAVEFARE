"""Run the same external gameplay gate against both actual exported client packs."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def inspect(pack: Path, engine: str, out: Path, visual: bool) -> dict:
    out.mkdir(exist_ok=True, parents=True)
    fixture = Path(__file__).with_name("field_exported.gd").resolve()
    mode = ["--resolution", "844x390"] if visual else ["--headless"]
    with tempfile.TemporaryDirectory(dir=out) as private:
        run = subprocess.run(
            [
                engine,
                *mode,
                "--audio-driver",
                "Dummy",
                "--fixed-fps",
                "60",
                "--quit-after",
                "3200",
                "--main-pack",
                str(pack.resolve()),
                "--script",
                str(fixture),
            ],
            cwd=private,
            env=dict(os.environ, CHECK_OUT=str(out.resolve())),
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=160,
        )
    (out / "engine.log").write_text(run.stdout)
    result = re.findall(
        r"^FIELD_EXPORT_RESULT checks=(\d+) failures=0$", run.stdout, re.M
    )
    diagnostics = re.findall(
        r"^.*(?:ERROR:|WARNING:|FIELD_EXPORT_FAILURE |leaked).*$", run.stdout, re.M
    )
    if len(result) != 1 or run.returncode or diagnostics:
        raise RuntimeError(
            f"{pack.name} failed. See {out / 'engine.log'}\n"
            + "\n".join(diagnostics[:5])
        )
    if visual:
        for name in ["ready", "trigger", "rail", "chainsword", "bolter"]:
            if not (out / f"{name}.png").is_file():
                raise ValueError(f"Missing capture {name}")
    return {
        "checks": int(result[0]),
        "rendered": visual,
        "sha256": hashlib.sha256(pack.read_bytes()).hexdigest(),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("release", type=Path)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--out", type=Path, default=ROOT / "tmp/dusk/packs")
    parser.add_argument("--rendered", action="store_true")
    args = parser.parse_args()
    engine = shutil.which(args.godot)
    if not engine:
        parser.error("missing Godot editor")
    results = {}
    for name, relative in (
        ("web", "index.pck"),
        ("macos", "native/macos-arm64/game.pck"),
    ):
        results[name] = inspect(
            args.release / "client" / relative, engine, args.out / name, args.rendered
        )
        print("FIELD_PACK", name, results[name], flush=True)
    (args.out / "report.json").write_text(json.dumps(results, indent=2) + "\n")
    print("FIELD_PACKS_RESULT clients=2 failures=0")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Rebuild Grey Line's permanent floor occlusion from the five live scenes.

After the project's normal import, run from the project root:

    python3 tools/field/station_sky.py --godot "$GODOT_BIN"
    python3 tools/field/station_sky.py --godot "$GODOT_BIN" --write

The default compares the red bytes of every active GPU level with a fresh bake.
--write publishes only after all five new textures survive a GPU round-trip.
Uses the regular rendered Compatibility backend. The headless dummy backend
does not preserve instance transforms. Recheck with tests/seven/stone_contact.gd
after moving structural geometry. All build products stay outside game packs.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


TOOLS = Path(__file__).resolve().parent
ROOT = TOOLS.parents[1]
DEST = ROOT / "assets/client/greyline/lighting"
STATIONS = ("Belfry", "Furnace", "Mail", "Register", "FirstLight")


def render(binary: str, output: Path, marker: str, *args: str) -> None:
    home = output / "home"
    home.mkdir(exist_ok=True)
    # No access to live campaign saves, and no session/travel commands.
    env = dict(os.environ, CHECK_OUT=str(output), HOME=str(home),
               GREYLINE_EDITION="seven", XDG_DATA_HOME=str(home / "data"),
               XDG_CONFIG_HOME=str(home / "config"), XDG_CACHE_HOME=str(home / "cache"))
    command = [
        binary, "--path", str(ROOT), "--windowed", "--resolution", "640x360",
        "--disable-vsync", "--audio-driver", "Dummy", "--fixed-fps", "30",
        "--script", "res://tools/field/station_sky.gd", "--", "--language=en",
        "--v2-seed=54", *args,
    ]
    result = subprocess.run(command, cwd=ROOT, env=env, text=True, timeout=240,
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    lines = result.stdout.splitlines()
    bad = any(s in result.stdout for s in ("ERROR:", "WARNING:", "leaked"))
    if result.returncode or bad or f"{marker} checks=5 failures=0" not in lines:
        print(result.stdout)
        raise SystemExit("Station lighting check failed in " + marker)
    for line in lines:
        if line.startswith(("FLOOR_", "COVER_")):
            print(line, flush=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.getenv("GODOT_BIN", "godot"))
    parser.add_argument("--cxx", default=os.getenv("CXX", "c++"))
    parser.add_argument("--write", action="store_true")
    args = parser.parse_args()
    binary = shutil.which(args.godot)
    if not binary or not shutil.which(args.cxx):
        parser.error("Specify a Godot executable and a C++17 compiler")
    subprocess.run(["bash", "tools/install_webrtc_native.sh"], cwd=ROOT, check=True)
    temp = ROOT / "tmp"
    temp.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="station_sky_", dir=temp) as folder:
        scratch = Path(folder)
        baker = scratch / "visibility"
        subprocess.run([args.cxx, "-std=c++17", "-O3", "-ffp-contract=off",
                        "-Wall", "-Wextra", "-Werror", str(TOOLS / "station_sky.cpp"),
                        "-o", str(baker)], check=True, cwd=ROOT)
        render(binary, scratch, "FLOOR_CAPTURE_RESULT")
        for name in STATIONS:
            subprocess.run([str(baker), str(scratch / (name + ".tri")),
                            str(scratch / (name + ".r8"))], check=True, timeout=180)
        if args.write:
            render(binary, scratch, "COVER_MAP_RESULT", "pack")
            DEST.mkdir(parents=True, exist_ok=True)
            for name in STATIONS:
                source = scratch / (name + ".res")
                source.replace(DEST / source.name)
        render(binary, scratch, "COVER_MAP_RESULT", "pack", "compare")
    print("STATION_SKY_RESULT checks=5 failures=0")


if __name__ == "__main__":
    main()

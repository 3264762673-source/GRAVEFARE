"""Reject client startup that loads server implementations, from source or a PCK."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


MARKER = "CLIENT_DEPENDENCY_RESULT "


def run_checked(command, cwd):
    result = subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=90)
    output = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", result.stdout + result.stderr)
    receipts = [line.removeprefix(MARKER) for line in output.splitlines() if line.startswith(MARKER)]
    if result.returncode or re.search(r"(?m)^\s*(?:SCRIPT |SHADER )?ERROR:", output) or len(receipts) != 1:
        raise RuntimeError("Client dependency validation failed:\n" + output)
    try:
        receipt = json.loads(receipts[0])
        scripts = receipt["server_scripts"]
        valid = (type(receipt["checks"]) is int and receipt["checks"] >= 8
                 and type(receipt["failures"]) is int and receipt["failures"] == 0
                 and isinstance(receipt["entry"], str) and bool(receipt["entry"])
                 and isinstance(scripts, list) and len(scripts) >= 5
                 and all(isinstance(path, str) and path.startswith("res://") for path in scripts)
                 and len(scripts) == len(set(scripts)) and receipt["checks"] == len(scripts) + 3
                 and receipt["loaded_server_scripts"] == [])
    except (ValueError, TypeError, KeyError):
        valid = False
    if not valid:
        raise RuntimeError("Invalid client dependency receipt:\n" + output)
    print(output, end="" if output.endswith("\n") else "\n")
    return receipt


def check_client_dependencies(project, godot, pack=None):
    project = Path(project).resolve()
    script = project / "tools/check_client_dependencies.gd"
    if not script.is_file():
        raise ValueError("Missing tools/check_client_dependencies.gd")
    if pack is None:
        return run_checked([godot, "--headless", "--path", str(project), "--script", str(script)], project)
    pack = Path(pack).resolve()
    if not pack.is_file():
        raise ValueError("Missing client PCK: " + str(pack))
    with tempfile.TemporaryDirectory(prefix="world-client-check-") as temporary:
        runtime = Path(temporary)
        # Native players supply this extension outside the PCK as well. Never
        # copy game source or its import cache: every game resource comes from PCK.
        native = project / "addons/webrtc_native"
        if native.is_dir():
            shutil.copytree(native, runtime / "addons/webrtc_native")
        return run_checked([godot, "--headless", "--path", str(runtime), "--main-pack", str(pack),
                            "--script", str(script)], runtime)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--pack", type=Path, help="Inspect this exported client in isolation instead of source")
    args = parser.parse_args()
    try:
        check_client_dependencies(Path(__file__).resolve().parents[1], args.godot, args.pack)
    except (OSError, ValueError, TypeError, KeyError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Client dependencies rejected: {error}\n")


if __name__ == "__main__":
    main()

"""Compare the rendered subtitles with the final English recording script."""

import argparse
import json
from pathlib import Path


def normalize(line: str) -> str:
    """Allow typographical apostrophes and subtitle line wrapping."""
    return " ".join(line.replace("’", "'").split())


def compare(script: dict, run: Path) -> list[str]:
    result = json.loads((run / "result.json").read_text(encoding="utf-8"))
    data = result["data"]
    errors = []
    if result["ok"] is not True or data["failures"] or data["passes"] < 1:
        errors.append("Rendered checks failed")
    subtitles = data["lines"]
    for key in sorted(subtitles.keys() | script.keys()):
        if key not in script:
            errors.append(f"{key} has no recording script")
        elif key not in subtitles:
            errors.append(f"{key} has no rendered caption")
        else:
            spoken, displayed = script[key][0], subtitles[key]
            if not spoken.strip() or normalize(spoken) != normalize(displayed):
                errors.append(f"{key} recorded {spoken!r}, displayed {displayed!r}")
    return errors


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording_script", type=Path)
    parser.add_argument("runs", nargs="+", type=Path, help="CHECK_OUT directories")
    args = parser.parse_args()
    script = json.loads(args.recording_script.read_text(encoding="utf-8"))
    if not isinstance(script, dict) or len(script) != 32:
        parser.error("Expected the 32 original dialogue IDs")
    failures = 0
    for run in args.runs:
        errors = compare(script, run)
        for error in errors:
            print(f"{run.name} {error}")
        failures += len(errors)
    print(f"SEVEN_ENGLISH_LINES runs={len(args.runs)} lines={len(script)} failures={failures}")
    return int(failures != 0)


if __name__ == "__main__":
    raise SystemExit(main())

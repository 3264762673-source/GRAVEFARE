"""Run Last Train Out language checks in an imported private project copy.

python3 tests/localization_regression.py --tier all --out /absolute/evidence/path
"""
import argparse
import json
from pathlib import Path
import subprocess

PROJECT = Path(__file__).resolve().parents[1]
FAST = (
    ("paid_source", "seven/paid_source_test.py", []),
    ("world_languages", "game_language.gd", []),
    ("legacy_language", "game_language.gd", ["--", "legacy-preference"]),
    ("session_language", "localization_test.gd", []),
)
HEAVY = (
    ("p0_languages", "seven/p0_languages.gd", []),
    ("settings_locales", "seven/settings_locales.gd", []),
    ("radio_matrix", "seven/radio_matrix.gd", []),
)


def run(tier, name, path, args, out):
    label = f"l10n_{tier}_{name}"
    script = PROJECT / "tests" / path
    if script.suffix == ".py":
        cmd = ["python3", str(script)]
    else:
        cmd = ["engine-cli", "check", "run", "--project", str(PROJECT),
               "--script", str(script), "--label", label, "--timeout", "300"]
        if tier == "fast":
            cmd.append("--headless")
        cmd.extend(args)
    process = subprocess.run(cmd, cwd=PROJECT, text=True, capture_output=True)
    ok = process.returncode == 0
    receipt = dict(command=cmd, exit_code=process.returncode, stderr=process.stderr)
    if script.suffix == ".gd":
        try:
            engine = json.loads(process.stdout)
            receipt["engine"] = engine
            ok = ok and engine["status"] == "passed" and not engine.get("errors")
        except (ValueError, KeyError, TypeError):
            receipt["stdout"] = process.stdout
            ok = False
    else:
        receipt["stdout"] = process.stdout
    receipt["ok"] = ok
    (out / f"{label}.json").write_text(json.dumps(receipt, indent=2, ensure_ascii=False))
    print(label, "PASS" if ok else "FAIL", flush=True)
    return ok


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tier", choices=["fast", "heavy", "all"], default="fast")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    results = {}
    for tier, cases in [("fast", FAST), ("heavy", HEAVY)]:
        if args.tier in [tier, "all"]:
            for name, path, extra in cases:
                results[name] = run(tier, name, path, extra, args.out)
    (args.out / f"{args.tier}.json").write_text(json.dumps(results, indent=2))
    return 0 if all(results.values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())

"""Exercise GameStudio-style locale arguments in separate Godot processes."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
CASES = [
    ((), "en"),
    (("--language=",), "en"),
    (("--language=en",), "en"),
    (("--language=id",), "id"),
    (("--language=ja",), "ja"),
    (("--language=ko",), "ko"),
    (("--language=zh",), "en"),
    (("--language=zh-TW",), "en"),
    (("--language=zh_CN",), "en"),
    (("--language=zh-Hant",), "en"),
    (("--language= ZH_hant_TW ",), "en"),
    (("--language=fil",), "en"),
    (("--language=und",), "en"),
    (("--language=id--ID",), "en"),
    (("--language=de-DE",), "de"),
    (("--language=fr_CA",), "fr"),
    (("--language=es-419",), "es"),
    (("--language= PT_br ",), "pt"),
    (("--language=ru",), "ru"),
    (("--language=it_IT",), "it"),
    (("--language=pl-PL",), "pl"),
    (("--language", "ID_id"), "id"),
    (("--preview-language=zh",), "zh"),
    (("--preview-language=zh-TW",), "zh-TW"),
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    args = parser.parse_args()
    rows = json.loads((ROOT / "localization/messages.json").read_text(encoding="utf-8"))["messages"]
    scratch = ROOT / "tmp"
    scratch.mkdir(exist_ok=True)
    failures = 0
    with tempfile.TemporaryDirectory(prefix="locale-start-", dir=scratch) as home:
        env = dict(os.environ, HOME=home, XDG_DATA_HOME=home)
        for flags, expected in CASES:
            cmd = [args.godot, "--headless", "--path", str(ROOT), "--script",
                   "res://tests/seven/locale_matrix.gd", "--", "--probe", *flags]
            run = subprocess.run(cmd, cwd=ROOT, env=env, text=True, stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, timeout=90)
            marker = "GRAVEFARE_PROBE " + expected + " " + " ".join(
                rows[key]["translations"][expected] for key in ("menu.start", "train.menu.one")
            )
            lines = run.stdout.splitlines()
            actual = [line for line in lines if line.startswith("GRAVEFARE_PROBE ")]
            failed = (run.returncode != 0 or actual != [marker]
                      or any("ERROR:" in line for line in lines))
            if failed:
                failures += 1
                print(f"FAIL {flags!r} expected {marker!r}, got {actual!r}")
                print(run.stdout[-900:])
            else:
                print(f"OK {flags!r} -> {expected}", flush=True)
    print(f"LOCALE_LAUNCH_RESULT checks={len(CASES)} failures={failures}")
    return int(failures != 0)


if __name__ == "__main__":
    raise SystemExit(main())

"""Run isolated external Grey Line tests against the actual exported clients."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from time import monotonic

import zipfile
import zlib

if __package__:
    from .greyline_contents import EDITION, REQUIRED, WEB_REQUIRED
else:
    from greyline_contents import EDITION, REQUIRED, WEB_REQUIRED

ROOT = Path(__file__).resolve().parents[2]
BASE = ROOT / "tmp/answer/packQA"
CASES = ("play", "quay", "checkpoints", "actions", "gestures", "buttons", "recovery")
CLIENTS = {"web": "index.pck", "macos": "native/macos-arm64/game.pck"}
INVENTORIES = {"source": REQUIRED, "macos": REQUIRED, "web": WEB_REQUIRED}
DRIVER = "field_greyline_pack"
SEVEN_DRIVERS = {
    "english_gate", "steady", "day_lamp", "day_strike", "day_audio", "contacts", "day_quality",
    "grade_check", "day_cab", "pack_ticket", "through_ticket", "field_transfer",
    "yard_pilot", "archive_pilot", "dawn_pilot", "through_cameras",
}
LATE_RUNS = {
    "yard_pilot": (3, "YARD_PILOT_RESULT", ("follow", "shed")),
    "archive_pilot": (4, "ARCHIVE_PILOT_RESULT", ("reserve", "express")),
    "dawn_pilot": (5, "DAWN_PILOT_RESULT", ("yard", "wing")),
}
CLOSEUPS = {
    "grade_check": ("low", "day_exposure.py", "STAGE_EXPOSURE_RESULT takes=6 failures=0"),
    "day_cab": ("medium", "day_cab.py", "CAB_FRAMING_RESULT sizes=4 poses=40 failures=0"),
}
IMPORT = re.compile(r'"res://(tests/[a-z0-9_/]+\.gd)"')
ERROR = re.compile(
    r"^.*(?:ERROR:|WARNING:|CHECK FAILED:|leaked at exit|RID allocations of type|FATAL:).*$",
    re.M,
)


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def write(path: Path, data: dict | list) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, default=str, indent=2) + "\n")


def fixture_path(name: str) -> str:
    suite = "seven" if name in SEVEN_DRIVERS else "induction"
    return f"tests/{suite}/{name}.gd"


def stage_fixtures(private: Path, selected: list[str]) -> dict:
    """The client is never patched. Copy only the test scripts it does not export.

    Each res://tests dependency points at a sibling fixture file. All other
    references remain in the real client namespace, including Main, the models,
    the autoloads and the game script referenced by the M2 input pilot.
    """
    scripts = private / "drivers"
    entries = {}

    def copy(relative: str) -> str:
        dest = scripts / relative
        if relative in entries:
            return str(dest)
        source = ROOT / relative
        if not source.resolve().is_relative_to((ROOT / "tests").resolve()):
            raise ValueError("tests only")
        text = source.read_text()
        entries[relative] = {"original": digest(source)}
        if relative == "tests/induction/field_through.gd":
            old = 'const ROOT_PATH := "res://tmp/answer/through/"'
            if text.count(old) != 1:
                raise ValueError("check throughline's profile guard")
            text = text.replace(
                old,
                "const ROOT_PATH := "
                + json.dumps(str(private) + "/", ensure_ascii=False),
            )
        text = IMPORT.sub(lambda m: json.dumps(copy(m[1]), ensure_ascii=False), text)
        dest.parent.mkdir(exist_ok=True, parents=True)
        dest.write_text(text)
        entries[relative]["external"] = digest(dest)
        return str(dest)

    for name in selected:
        copy(fixture_path(name))
    return entries


def render_insignia(directory: Path) -> Path:
    """Render both approved masters privately and require the size/format receipt."""
    renderer = ROOT / "tools/field/insignia/render.sh"
    result = subprocess.run(
        ["bash", str(renderer), str(directory)], capture_output=True, text=True, timeout=120,
    )
    if (
        result.returncode
        or result.stdout.splitlines().count("SEVEN_ICON_RESULT web=2 native=10 failures=0") != 1
    ):
        raise RuntimeError("Station stamp render failed " + (result.stdout + result.stderr)[-1200:])
    return directory


def audit_offline(pack: Path, client: str, godot: Path) -> dict:
    """Ask the mounted pack which policy it uses before making any local archive.

    The policy is compiled into the private preview. The published release
    has no switch or URL parameter to turn it into an offline build.
    """
    work = ROOT / "tmp/answer"
    work.mkdir(parents=True, exist_ok=True)
    pack = pack.resolve(strict=True)
    before = digest(pack)
    args = argparse.Namespace(
        godot=godot, lang="en", headless=True, no_shots=True,
        channel="offline", realtime=False, size="844x390",
    )
    with tempfile.TemporaryDirectory(prefix="ticket-", dir=work) as folder:
        private = Path(folder)
        stage_fixtures(private, ["pack_ticket"])
        report = run(args, client, pack, private, (
            "audit", "pack_ticket", "PACK_TICKET_RESULT", ["channel=offline", "inventory", "inventory_only"],
        ))
    if digest(pack) != before:
        raise ValueError("PCK changed during preview inspection")
    return {**report, "pck_sha256": before}


def run(args, client: str, pack: Path | None, private: Path, command: tuple) -> dict:
    label, fixture, marker, options = command
    out = private / label
    out.mkdir()
    written = out / "inventory.txt"
    inventory = INVENTORIES[client]
    written.write_text("\n".join(inventory) + "\n")
    # Play and restart deliberately share a synthetic profile. All isolated
    # controls and checkpoint tests get fresh private profiles.
    home = private / ("play-home" if fixture == DRIVER else label + "-home")
    if fixture == "day_quality":
        home = out / "home"
    home.mkdir(exist_ok=True)
    script = private / "drivers" / fixture_path(fixture)
    cwd = out / "empty"
    cwd.mkdir()
    seed = 5400 + LATE_RUNS[fixture][0] if fixture in LATE_RUNS else 5402
    invocation = [str(args.godot), "--audio-driver", "Dummy"]
    if pack:
        invocation.extend(["--main-pack", str(pack)])
    else:
        invocation.extend(["--path", str(ROOT)])
    if label == "seed" or args.headless:
        invocation.extend(["--headless", "--fixed-fps", "60"])
    else:
        invocation.extend(
            ["--resolution", args.size, "--position", "94,108", "--disable-vsync"]
        )
        if fixture == "day_quality":
            invocation.extend(["--max-fps", "60"])
        elif args.realtime and label == "play":
            invocation.extend(["--max-fps", "30"])
        elif fixture in ("through_cameras", "field_transfer") or (
            fixture == "day_lamp" and "tier=low" in options
        ):
            invocation.extend(["--fixed-fps", "30"])
        else:
            # The action probe counts physics ticks after launch. Keep the
            # 16 title draws aligned to this 60 Hz input fixture.
            invocation.extend(["--fixed-fps", "30" if fixture == DRIVER else "60"])
    invocation.extend(
        [
            "--quit-after",
            "28500",
            "--script",
            str(script),
            "--",
            "--language=" + args.lang,
            "--v2-seed=54",
            "pack=" + client,
            "film_audio=on",
            f"seed={seed}",
            "station_seed=5401",
            "shots=off" if args.no_shots else "shots=on",
            *options,
        ]
    )
    write(out / "args.json", invocation)
    started = monotonic()
    log = out / "engine.log"
    with log.open("wb") as stream:
        task = subprocess.run(
            invocation,
            env=dict(os.environ, HOME=str(home), CHECK_OUT=str(out)),
            stdout=stream,
            stderr=subprocess.STDOUT,
            cwd=cwd,
            timeout=720 if label == "play" or fixture in LATE_RUNS else 200,
        )
    text = log.read_text(errors="replace")
    matches = re.findall(
        "^" + marker + r" checks=([1-9][0-9]*) failures=0$", text, re.M
    )
    diagnostic = ERROR.findall(text)
    elapsed = round(monotonic() - started, 3)
    if len(matches) != 1 or diagnostic or task.returncode:
        clues = "\n".join(line[:160] for line in diagnostic[:5])
        raise RuntimeError(f"{label} failed, see {log}\n{clues}")
    result = out / "result.json"
    record = json.loads(result.read_bytes())
    data = record["data"]
    if data["failures"] or data["passes"] != int(matches[0]) or not record["ok"]:
        raise ValueError("result and marker disagree")
    report = dict(
        checks=data["passes"],
        elapsed_s=elapsed,
        log_sha256=digest(log),
        result_sha256=digest(result),
    )
    if fixture == "pack_ticket":
        lines = {
            path.removeprefix("audio/rail_english/").removesuffix(".wav")
            for path in inventory if path.startswith("audio/rail_english/")
        }
        if data["channel"] != args.channel or data["resources"] != len(inventory):
            raise ValueError("Wrong ticket policy or incomplete client inventory")
        if set(data["voices"]) != lines or any(t <= 0 for t in data["voices"].values()):
            raise ValueError("Missing or silent English takes")
        report.update(channel=data["channel"], resources=data["resources"], voices=len(lines))
        if "inventory_only" not in options:
            expected = "en" if args.lang in {"zh", "zh-TW", "fil"} else args.lang
            if data.get("language") != expected:
                raise ValueError("Packaged client started in an unexpected language")
            report.update(requested_language=args.lang, language=expected)
        if "inventory_only" not in options and data["channel"] == "offline":
            if data["entered"] != [3, 4, 5]:
                raise ValueError("Missing late chapter entry")
            report["entered"] = data["entered"]
    if fixture in LATE_RUNS:
        chapter, _, _ = LATE_RUNS[fixture]
        if data["orders"] != list(range(chapter * 10, chapter * 10 + 4)):
            raise ValueError("Incomplete story in " + label)
        if "route=" + data["route"] not in options:
            raise ValueError("Wrong route for " + label)
        report.update(chapter=chapter, orders=data["orders"], route=data["route"])
    if fixture == "field_transfer":
        if set(row["chapter"] for row in data["screens"]) != {1, 2, 3, 4, 5}:
            raise ValueError("Chapter missing from touch sequence")
        report.update(screens=len(data["screens"]), shots=data["shots"])
    if fixture == "through_cameras":
        if len(data["screens"]) != 96:
            raise ValueError("Missing look at a late chapter voice cue")
        report["frames"] = len(data["screens"])
    if fixture == "day_quality":
        report["switches"] = data["switches"]
        report["first_draw_ms"] = data["first_draw_ms"]
        report["sheet_passes"] = data["sheet_passes"]
    if fixture in CLOSEUPS:
        tier, observer, expected = CLOSEUPS[fixture]
        if data["tier"] != tier:
            raise ValueError(f"{label} ran at the wrong quality")
        reader = ROOT / "tests/seven" / observer
        observed = subprocess.run(
            [sys.executable, "-B", str(reader), str(out)], cwd=cwd,
            capture_output=True, text=True, timeout=90,
        )
        (out / "pixels.log").write_text(observed.stdout + observed.stderr)
        if observed.returncode or observed.stdout.splitlines().count(expected) != 1:
            raise RuntimeError(f"{label} pixel check failed, see {out / 'pixels.log'}")
        images = {p.name: digest(p) for p in sorted(out.glob("*.png"))}
        write(out / "frames.json", images)
        report.update(tier=tier, images=len(images), pixels=expected, reader_sha256=digest(reader))
    if label == "play" and not args.no_shots and not args.headless:
        expected = {
            "play_menu",
            "station_00",
            "report1",
            "report2",
            "returned",
            "leg_2_core",
        }
        if args.cuts == "watch":
            expected.update(("voice_here", "voice_flood", "voice_home"))
        images = {
            p.stem: digest(p) for p in out.glob("*.png") if p.stat().st_size > 1024
        }
        if absent := expected - images.keys():
            raise RuntimeError("Missing captures " + str(absent))
        write(out / "frames.json", images)
        report["images"] = len(images)
    if fixture == "day_lamp" and not args.headless:
        pair = [out / "pool.png", out / "quiet.png"]
        if not all(p.is_file() and p.stat().st_size > 1024 for p in pair):
            raise RuntimeError(f"Missing lit or muted frame in {label}")
        if digest(pair[0]) == digest(pair[1]):
            raise RuntimeError(f"No visual change between the two settings in {label}")
        report["frames"] = {p.name: digest(p) for p in pair}
    print(
        f"GREYLINE_PASS client={client} case={label} checks={matches[0]} elapsed_s={elapsed}",
        flush=True,
    )
    return report


def commands(args):
    if "ticket" in args.cases:
        yield "ticket", "pack_ticket", "PACK_TICKET_RESULT", ["channel=" + args.channel, "inventory"]
    if "policy" in args.cases:
        yield "policy", "through_ticket", "THROUGH_TICKET_RESULT", ["order=" + args.order]
    if "late" in args.cases:
        for pilot, (chapter, marker, routes) in LATE_RUNS.items():
            for route in routes:
                yield f"stop{chapter}_{route}", pilot, marker, [f"route={route}"]
    if "transfer" in args.cases:
        size = "yes" if args.size == "640x360" else "no"
        yield "transfer", "field_transfer", "FIELD_TRANSFER_RESULT", ["small=" + size]
    if "cinema" in args.cases:
        opts = ["sweep", "tier=medium"]
        if not args.no_shots:
            opts.append("record")
        yield "cinema", "through_cameras", "THROUGH_CAMERAS_RESULT", opts
    if "english" in args.cases:
        yield "english", "english_gate", "SEVEN_ENGLISH_RESULT", []
    if "closeups" in args.cases:
        for fixture, (tier, _, _) in CLOSEUPS.items():
            yield fixture, fixture, "SEVEN_GRADE_RESULT", [tier]
    if "play" in args.cases:
        settings = [
            "cuts=" + args.cuts,
            "profile=" + args.profile,
            "order=" + args.order,
            "repeat=" + ("on" if args.profile == "legacy" else "off"),
        ]
        phases = (
            ["seed", "play", "restart"]
            if args.profile == "legacy"
            else ["play", "restart"]
        )
        for phase in phases:
            yield phase, DRIVER, "FIELD_THROUGH_RESULT", ["phase=" + phase, *settings]
    if "quay" in args.cases:
        yield "quay", "field_quay", "FIELD_QUAY_RESULT", []
    if "checkpoints" in args.cases:
        for order in ("high_low", "low_high"):
            yield (
                order,
                "field_foundry_checkpoint",
                "FIELD_FOUNDRY_CHECKPOINT_RESULT",
                ["order=" + order],
            )
    if "actions" in args.cases:
        yield "actions", "field_actions", "FIELD_ACTIONS_RESULT", []
    if "recovery" in args.cases:
        yield "recovery", "field_economy_recovery", "FIELD_ECONOMY_RECOVERY_RESULT", []
    if "feedback" in args.cases:
        yield "contacts", "contacts", "FIELD_HANDS_DUSK_RESULT", ["quiet"]
    for chapter in (1, 2):
        opt = ["chapter=" + str(chapter)]
        if "quality" in args.cases:
            width, height = args.size.split("x")
            yield (
                f"quality{chapter}",
                "day_quality",
                "DAY_QUALITY_RESULT",
                [*opt, "seed_quality", "initial=low", "target=medium", f"width={width}", f"height={height}"],
            )
        if "feedback" in args.cases:
            tier = "low" if chapter == 1 else "medium"
            yield f"lamp{chapter}", "day_lamp", "DAY_LAMP_RESULT", [*opt, f"tier={tier}"]
            yield f"strike{chapter}", "day_strike", "DAY_STRIKE_RESULT", opt
            yield f"audio{chapter}", "day_audio", "DAY_AUDIO_RESULT", opt
        if "gestures" in args.cases:
            yield f"gestures{chapter}", "field_phone", "FIELD_PHONE_RESULT", opt
        if "buttons" in args.cases:
            yield (
                f"buttons{chapter}",
                "field_phone_actions",
                "FIELD_PHONE_ACTIONS_RESULT",
                opt,
            )


def compare(args, path: Path, client: str) -> dict:
    live = json.loads((path / "play/result.json").read_bytes())["data"]
    restart = json.loads((path / "restart/result.json").read_bytes())["data"]
    states = [*live["profiles"].values(), restart["profiles"]["launch"]]
    if any(state != states[0] for state in states):
        raise ValueError("profile changed across restart")
    if (
        live["levels"][:2] != ["field_belfry", "field_foundry"]
        or live["pack"] != client
    ):
        raise ValueError("wrong client or chapter")
    if live["viewport"] != list(map(int, args.size.split("x"))) and not args.headless:
        raise ValueError("wrong viewport")
    if live["preview_actions"] != int(args.channel == "offline"):
        raise ValueError("Wrong number of local preview actions at the second wheel")
    if args.cuts == "watch":
        branch = "vent down" if args.order == "high_low" else "steel above"
        expect = (
            "call flood promise route asking rising winch arrival passenger window "
            "listen escape rear count correction terminus dark heat two asks "
            f"{branch} cool stairs welcome returning late here ticket home"
        ).split()
        if live["voices"] != expect:
            raise ValueError("wrong voice sequence")
    return dict(
        comparisons=len(states),
        observation=live["observations"],
        engine=live["engine"],
        resources=live["resource_count"],
        voices=live["voices"],
        preview_actions=live["preview_actions"],
        levels=live["levels"],
        frames=live["timeline"][-1]["render"],
        deaths=live["deaths"],
        stats=[live["station"]["stats"], live["stats"]],
    )


def delivery(folder: Path, name: str, client: str, expected: str, size: int) -> dict:
    """Hash the actual bytes users receive without unpacking an entire build."""
    suffix = "-Web.zip" if client == "web" else "-macOS-arm64.zip"
    archive = folder / (name + suffix)
    report = dict(path=archive, archive_sha256=digest(archive))
    with zipfile.ZipFile(archive) as bundle:
        paths = bundle.namelist()
        if len(paths) != len(set(paths)):
            raise ValueError("duplicate archive entries")
        if client == "macos":
            files = [
                path
                for path in paths
                if path.endswith(".app/Contents/Resources/game.pck")
            ]
            if len(files) != 1 or bundle.getinfo(files[0]).file_size != size:
                raise ValueError("expected one native game.pck of the right size")
            with bundle.open(files[0]) as stream:
                actual = hashlib.file_digest(stream, "sha256").hexdigest()
            app = folder / name / files[0]
            if not app.resolve().is_relative_to((folder / name).resolve()):
                raise ValueError("untrusted application path")
            report["application_pack"] = digest(app)
            if report["application_pack"] != expected:
                raise ValueError("local application differs from tested PCK")
        else:
            prefix = name + "-Web/client/gamewave-web-pack/"
            config = json.loads(bundle.read(prefix + "manifest.json"))
            if (
                config["pack"] != "index.pck"
                or config["codec"] != "gzip"
                or config["pack_sha256"] != expected
                or config["pack_bytes"] != size
            ):
                raise ValueError("wrong Web manifest")
            sha = hashlib.sha256()
            inflater = zlib.decompressobj(16 + zlib.MAX_WBITS)
            raw = compressed = 0
            for part in config["chunks"]:
                child = part["file"]
                if not re.fullmatch("[0-9a-f]{64}[.]bin", child):
                    raise ValueError("unexpected chunk name")
                payload = bundle.read(prefix + child)
                key = hashlib.sha256(payload).hexdigest()
                if (
                    child != key + ".bin"
                    or key != part["sha256"]
                    or len(payload) != part["bytes"]
                ):
                    raise ValueError("chunk integrity failure")
                compressed += len(payload)
                block = inflater.decompress(payload, max_length=size - raw + 1)
                raw += len(block)
                if raw > size or inflater.unconsumed_tail or inflater.unused_data:
                    raise ValueError("unexpected gzip extent")
                sha.update(block)
            block = inflater.flush()
            sha.update(block)
            raw += len(block)
            if (
                not inflater.eof
                or raw != size
                or compressed != config["compressed_bytes"]
            ):
                raise ValueError("truncated Web package")
            actual = sha.hexdigest()
            report["chunks"] = len(config["chunks"])
    report["archived_pack"] = actual
    if actual != expected:
        raise ValueError("archived client differs from tested PCK")
    return report


def inspect_client(
    args, client: str, pack: Path | None, target: Path, summary: dict
) -> None:
    private = target / client
    private.mkdir()
    report = summary["clients"][client] = {"pack": pack, "checks": {}}
    if pack:
        report["sha256"] = digest(pack)
        report["bytes"] = pack.stat().st_size
        if args.artifacts:
            report["distribution"] = delivery(
                args.artifacts, args.name, client, report["sha256"], report["bytes"]
            )
    sequence = list(commands(args))
    report["fixtures"] = stage_fixtures(private, [c[1] for c in sequence])
    for command in sequence:
        report["checks"][command[0]] = run(args, client, pack, private, command)
        write(target / "report.json", summary)
    if "play" in args.cases:
        report["game"] = compare(args, private, client)
    if pack and digest(pack) != report["sha256"]:
        raise ValueError("pack changed during validation")
    report["ok"] = True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--release", type=Path)
    group.add_argument("--source", action="store_true")
    parser.add_argument("--client", choices=[*CLIENTS, "both"], default="both")
    parser.add_argument(
        "--cases", nargs="+", choices=(
            *CASES, "english", "feedback", "quality", "closeups",
            "ticket", "policy", "transfer", "late", "cinema",
        ),
        default=list(CASES)
    )
    parser.add_argument(
        "--channel", choices=["host", "offline"], default="host",
        help="Expected packaged ticket policy. This assertion cannot change a client's behaviour.",
    )
    parser.add_argument("--profile", choices=["fresh", "legacy"], default="fresh")
    parser.add_argument(
        "--lang", choices=["en", "ja", "ko", "id", "de", "fr", "es", "pt", "ru", "zh", "zh-TW", "fil"],
        default="en", help="SDK launch code. Chinese and Filipino exercise the English fallback. "
                           "Use locale_launch.py for regional tags, Italian and Polish.",
    )
    parser.add_argument("--order", choices=["high_low", "low_high"], default="high_low")
    parser.add_argument("--cuts", choices=["watch", "skip"], default="watch")
    parser.add_argument("--size", default="844x390")
    parser.add_argument("--realtime", action="store_true")
    parser.add_argument("--headless", action="store_true")
    parser.add_argument("--no-shots", action="store_true")
    parser.add_argument(
        "--artifacts", type=Path, help="Directory with ZIP files and unpacked app"
    )
    parser.add_argument(
        "--name", default=EDITION, help="Edition prefix for both archives"
    )
    parser.add_argument(
        "--hashes-only",
        action="store_true",
        help="Only compare archives and app to release PCKs",
    )
    args = parser.parse_args()
    engine = shutil.which(args.godot)
    if args.artifacts and not args.release:
        parser.error("provide --release with --artifacts")
    if not re.fullmatch(r"[\w -]+", args.name):
        parser.error("single name required")
    if args.hashes_only:
        if not args.artifacts:
            parser.error("--hashes-only requires --artifacts")
        args.cases = []
    else:
        if not engine:
            parser.error("Godot executable required")
        args.godot = Path(engine).resolve(strict=True)
    if not re.fullmatch("[a-zA-Z0-9_-]+", args.tag):
        parser.error("use a fresh output name")
    if not re.fullmatch(r"[1-9][0-9]*x[1-9][0-9]*", args.size):
        parser.error("expected widthxheight")
    if args.realtime and args.headless:
        parser.error("real-time evidence needs a rendered viewport")
    if args.headless and "quay" in args.cases:
        parser.error("quay requires a rendered viewport")
    if args.headless and {"transfer", "cinema"}.intersection(args.cases):
        parser.error("transfer and cinema require a rendered viewport")
    if "transfer" in args.cases and args.size not in {"844x390", "640x360"}:
        parser.error("transfer supports 844x390 or 640x360")
    if args.headless and "quality" in args.cases:
        parser.error("quality requires the real clock and a rendered viewport")
    if "english" in args.cases and (args.headless or args.lang != "en"):
        parser.error("english requires --lang en and a rendered viewport")
    if "closeups" in args.cases and (args.headless or args.no_shots or args.size != "844x390"):
        parser.error("closeups requires a rendered 844x390 viewport and frame capture")
    clients = {"source": None}
    if args.release:
        args.release = args.release.resolve(strict=True)
        clients = {
            name: args.release / "client" / path
            for name, path in CLIENTS.items()
            if args.client in (name, "both")
        }
    target = BASE / args.tag
    target.mkdir(parents=True, exist_ok=False)
    start = monotonic()
    summary = dict(
        ok=False,
        options=vars(args),
        clients={},
        revision=subprocess.check_output(
            ["git", "rev-parse", "HEAD"], cwd=ROOT, text=True
        ).strip(),
    )
    try:
        if args.release:
            manifest = args.release / "manifest.json"
            summary["version"] = json.loads(manifest.read_bytes())["game"]["version"]
            summary["manifest_sha256"] = digest(manifest)
        for name, pack in clients.items():
            inspect_client(args, name, pack, target, summary)
        summary["ok"] = True
    except (
        RuntimeError,
        ValueError,
        KeyError,
        OSError,
        subprocess.TimeoutExpired,
        zipfile.BadZipFile,
        zlib.error,
    ) as exc:
        summary["error"] = str(exc)
        print(str(exc), file=sys.stderr)
    finally:
        summary["elapsed_s"] = round(monotonic() - start, 2)
        write(target / "report.json", summary)
    print(
        f"GREYLINE_PACK_RESULT tag={args.tag} clients={len(clients)} "
        f"mode={'archives' if args.hashes_only else 'headless' if args.headless else 'rendered'} "
        f"failures={int(not summary['ok'])}"
    )
    return 0 if summary["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())

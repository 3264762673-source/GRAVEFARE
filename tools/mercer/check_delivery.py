"""Check GameWave local delivery manifests and open each paid client pack in isolation."""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import subprocess
import sys

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
try:
    from check_client_dependencies import check_client_dependencies
    from check_test_isolation import check_test_isolation
finally:
    sys.path.pop(0)

MOBILE = ("mobile-low", "mobile-mid", "mobile-high")
PROFILE_FILES = {
    "entry": "game.pck", "resources": "resource-packs/manifest.json",
    "report": "build-report.json", "textures": "texture-audit.json",
    "transport": "gamewave-native-pack/manifest.json",
}


def _read(path):
    value = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        raise ValueError(f"Expected a JSON object in {path.name}")
    return value


def _member(root, name):
    if not isinstance(name, str) or not name or "\\" in name:
        raise ValueError("Missing or malformed artifact path")
    path = PurePosixPath(name)
    if path.is_absolute() or path.as_posix() != name or ".." in path.parts:
        raise ValueError(f"Invalid artifact path {name}")
    member = root / path
    if not member.is_file() or member.resolve() != member:
        raise ValueError(f"Expected regular artifact {name}")
    return member


def _sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def _mobile_profiles(root, by_path, project):
    if not {"build-plan.json", "profile-delivery.json"}.issubset(by_path):
        raise ValueError("Missing mobile build metadata")
    build = _read(root / "build-plan.json")
    plan = _read(root / "profile-delivery.json")
    if build["schema"] != "gw.profile-build-plan/1" or plan["schema"] != "gw.profile-build-delivery/1":
        raise ValueError("Unsupported mobile build schema")
    canonical = json.dumps(build, sort_keys=True, separators=(",", ":"), ensure_ascii=False)
    if hashlib.sha256(canonical.encode()).hexdigest() != plan["plan_sha256"]:
        raise ValueError("Delivery belongs to another build plan")
    if project is not None:
        sdk = _read(project / "addons/gamewave_sdk/package.json")
        manifest = _read(project / "manifest.json")
        if build["game_id"] != manifest["game"]["id"] or build["sdk"]["sdk_version"] != sdk["version"]:
            raise ValueError("Wrong game or SDK version for this mobile delivery")
    default = plan["default_profile"]
    if (plan["target"] != "mobile-arm64" or build["target"] != plan["target"]
            or default not in MOBILE or build["default_profile"] != default
            or sorted(build["profiles"]) != sorted(MOBILE)):
        raise ValueError("Inconsistent mobile profile selection")
    profiles = {}
    for profile in plan["profiles"]:
        key = profile["profile"]
        if key not in MOBILE or key in profiles:
            raise ValueError(f"Unknown or duplicate mobile profile {key}")
        base = PurePosixPath("client/native/mobile-arm64")
        expected = base if key == default else base / "profiles" / key
        for role, relative in PROFILE_FILES.items():
            item = profile[role]
            name = item["path"]
            if name != (expected / relative).as_posix():
                raise ValueError(f"Wrong pack or metadata for mobile profile {key}")
            if (name not in by_path or item["sha256"] != by_path[name]["sha256"]
                    or item["size_bytes"] != by_path[name]["size_bytes"]):
                raise ValueError(f"Profile does not match the delivery inventory for {key}")
        profiles[key] = profile["entry"]["path"]
    if set(profiles) != set(MOBILE):
        raise ValueError("Incomplete mobile profile delivery")
    return profiles


def inspect_delivery(folder, target, project=None):
    """Validate file contents before opening a pack and require every selected profile."""
    root = folder.resolve(strict=True)
    inventory = _read(_member(root, "artifacts.json"))
    if inventory["schema_version"] != 1:
        raise ValueError("Unknown delivery inventory schema")
    files = inventory["files"]
    if not isinstance(files, list) or not files:
        raise ValueError("Empty delivery inventory")
    by_path = {}
    for row in files:
        name = row["path"]
        path = _member(root, name)
        if name in by_path:
            raise ValueError(f"Duplicate artifact {name}")
        size = row["size_bytes"]
        if type(size) is not int or path.stat().st_size != size or _sha256(path) != row["sha256"]:
            raise ValueError(f"Artifact size or digest mismatch for {name}")
        by_path[name] = row

    profiles = {}
    if target == "mobile":
        profiles = _mobile_profiles(root, by_path, project)
    elif target in ("web", "macos-arm64"):
        profiles[target] = "web/index.pck" if target == "web" else "native/macos-arm64/game.pck"
    else:
        raise ValueError("Unsupported delivery target")
    declared = {key for key in by_path if key.endswith(".pck")}
    if declared != set(profiles.values()):
        raise ValueError("Unexpected set of exported client packs")
    return len(files), {key: by_path[name] for key, name in profiles.items()}


def validate(project, folder, target, godot):
    project, folder = project.resolve(strict=True), folder.resolve(strict=True)
    if _read(project / "manifest.json").get("runtime_kind") != "client_only":
        raise ValueError("Use a generated paid project with its matching build")
    count, profiles = inspect_delivery(folder, target, project)
    verified = []
    for key, row in sorted(profiles.items()):
        pack = folder / row["path"]
        check_test_isolation(project, pack, godot)
        result = check_client_dependencies(project, godot, pack)
        receipt = result["client_only"]
        if _sha256(pack) != row["sha256"]:
            raise ValueError(f"Pack changed during inspection of {key}")
        verified.append({
            "target": key, "sha256": row["sha256"], "size_bytes": row["size_bytes"],
            "checks": receipt["checks"], "chapters": len(receipt["chapters"]),
            "watched": len(receipt["server_scripts"]), "cached": len(receipt["loaded_server_scripts"]),
        })
    print("PAID_DELIVERY_RESULT " + json.dumps({"artifacts": count, "packs": verified, "failures": 0}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, required=True)
    parser.add_argument("--delivery", type=Path, required=True)
    parser.add_argument("--target", choices=("mobile", "web", "macos-arm64"), required=True)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    args = parser.parse_args()
    try:
        validate(args.project, args.delivery, args.target, args.godot)
    except (KeyError, TypeError, ValueError, OSError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Paid delivery rejected: {error}\n")

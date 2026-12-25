"""Build a World release (Web, Linux server and macOS ARM64); never upload it."""

import argparse
import configparser
import hashlib
import json
import ipaddress
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

from check_server_pack import check_server_pack
from check_client_dependencies import check_client_dependencies, check_static_dependencies
from check_test_isolation import check_test_isolation, strip_test_material
from godot_import import copy_export_project, import_project, reject_symlink_path, run_godot


def executable(value):
    found = shutil.which(value)
    if not found:
        raise ValueError(f"Executable not found: {value}")
    return str(Path(found).resolve())


def endpoint(value, origin=False):
    url = urlsplit(value)
    local = url.scheme == "http" and url.hostname in ("localhost", "127.0.0.1", "::1")
    if (url.scheme != "https" and not local) or not url.hostname or url.username or url.password or url.query or url.fragment or "?" in value or any(char.isspace() or char == "\\" for char in value):
        raise ValueError("Use an HTTPS URL without credentials/query/fragment (HTTP is allowed for loopback).")
    if origin and url.path not in ("", "/"):
        raise ValueError("--web-origin must contain only scheme and host.")
    return value.rstrip("/")


def telemetry_destination(cli, override):
    environment = os.environ.get("GAMEWAVE_ENV", "test").strip() or "test"
    if environment not in {"local", "test", "prod"}:
        raise ValueError("GAMEWAVE_ENV must be local, test or prod")
    if override is not None:
        value = override
    elif "GAMEWAVE_TELEMETRY_BASE_URL" in os.environ:
        value = os.environ["GAMEWAVE_TELEMETRY_BASE_URL"]
    else:
        executable_cli = shutil.which(cli) if cli else None
        try:
            help_result = subprocess.run([executable_cli, "build", "--help"], text=True,
                capture_output=True, timeout=10) if executable_cli else None
        except (OSError, subprocess.TimeoutExpired):
            help_result = None
        if help_result is None or help_result.returncode or "gamewave build config" not in help_result.stdout:
            print("Telemetry build defaults are unavailable in this CLI; using MPS.", file=sys.stderr)
            return ""
        result = subprocess.run([executable_cli, "build", "config"], text=True, capture_output=True, timeout=10)
        if result.returncode:
            raise ValueError(result.stderr.strip() or "Unable to resolve telemetry build configuration.")
        config = json.loads(result.stdout)
        value = config.get("telemetry_base_url") if isinstance(config, dict) else None
        if not isinstance(value, str):
            raise ValueError("Invalid CLI telemetry build configuration.")
    return endpoint(value) if value else ""


def platform_destination(cli, override):
    """Resolve only from explicit input or the CLI, never local project defaults."""
    environment = os.environ.get("GAMEWAVE_ENV", "test").strip() or "test"
    if environment not in {"local", "test", "prod"}:
        raise ValueError("GAMEWAVE_ENV must be local, test or prod")
    value = override
    if value is None:
        executable_cli = shutil.which(cli) if cli else None
        if not executable_cli:
            raise ValueError("Platform URL is unavailable; install the current CLI or pass --base-url.")
        try:
            help_result = subprocess.run([executable_cli, "build", "--help"], text=True, capture_output=True, timeout=10)
            if help_result.returncode or "gamewave build config" not in help_result.stdout:
                raise ValueError("Platform URL is unavailable in this CLI; pass --base-url.")
            result = subprocess.run([executable_cli, "build", "config"], text=True, capture_output=True, timeout=10)
        except (OSError, subprocess.TimeoutExpired) as error:
            raise ValueError("Unable to resolve platform URL; pass --base-url with an older CLI.") from error
        if result.returncode:
            raise ValueError("Unable to resolve platform URL; check GAMEWAVE_ENV/GAMEWAVE_SERVER or pass --base-url.")
        config = json.loads(result.stdout)
        value = config.get("base_url") if isinstance(config, dict) else None
    if not isinstance(value, str) or not value.strip():
        raise ValueError("Platform URL is missing; update the CLI or pass --base-url.")
    value = endpoint(value)
    host = urlsplit(value).hostname.lower().rstrip(".")
    try:
        address = ipaddress.ip_address(host)
        loopback = address.is_loopback or bool(getattr(address, "ipv4_mapped", None) and address.ipv4_mapped.is_loopback)
    except ValueError:
        loopback = host == "localhost"
    if loopback and environment != "local":
        raise ValueError("Local platform URLs require GAMEWAVE_ENV=local.")
    return value


def set_settings(path, values):
    """Update only selected settings, retaining all other game-owned settings."""
    text = path.read_text()
    # Keep fresh exports independent of the editor's local UID cache.
    for sidecar in path.parent.rglob("*.gd.uid"):
        uid = sidecar.read_text().strip()
        resource = "res://" + sidecar.with_suffix("").relative_to(path.parent).as_posix()
        text = text.replace('"*' + uid + '"', '"*' + resource + '"')
    for section, settings in values.items():
        pattern = re.compile(r"(?ms)^\[" + re.escape(section) + r"\]\s*\n(.*?)(?=^\[|\Z)")
        match = pattern.search(text)
        body = match.group(1) if match else ""
        for key, value in settings.items():
            line = key + "=" + json.dumps(value)
            key_pattern = re.compile(r"(?m)^" + re.escape(key) + r"\s*=.*$")
            body = key_pattern.sub(lambda _: line, body) if key_pattern.search(body) else body.rstrip() + "\n" + line + "\n"
        text = text[:match.start(1)] + body + text[match.end(1):] if match else text.rstrip() + "\n\n[" + section + "]\n" + body
    path.write_text(text)


def check_pack(path):
    with path.open("rb") as stream:
        if stream.read(4) != b"GDPC":
            raise ValueError(f"Not a Godot PCK: {path}")


def configure_internal_console(project, internal_test, client_presets=("Web", "macOS Native")):
    """Set the channel only in the private export copy, never from backend URLs."""
    path = project / "export_presets.cfg"
    if not path.is_file() and not internal_test:
        return
    presets = configparser.ConfigParser(interpolation=None)
    presets.optionxform = str
    presets.read(path)
    marked = set()
    for name in presets.sections():
        if not re.fullmatch(r"preset\.\d+", name):
            continue
        preset = presets[name]
        features = json.loads(preset.get("custom_features", '""'))
        if not isinstance(features, str):
            raise ValueError("Preset custom_features must be a quoted string.")
        tags = [tag.strip() for tag in features.split(",") if tag.strip()]
        if "gamewave_internal_test" in tags:
            raise ValueError("Remove gamewave_internal_test from source presets; use --internal-test.")
        target = json.loads(preset.get("name", '""'))
        if internal_test and target in client_presets:
            if preset.get("dedicated_server", "false") == "true" or "dedicated_server" in tags:
                raise ValueError("Internal console cannot be enabled for a server preset.")
            tags.append("gamewave_internal_test")
            preset["custom_features"] = json.dumps(",".join(tags))
            marked.add(target)
    if internal_test and marked != set(client_presets):
        raise ValueError("Internal builds require the declared client export presets.")
    if internal_test:
        with path.open("w") as stream:
            presets.write(stream, space_around_delimiters=False)


def check_console_build(project, pack, godot, internal_test):
    """Check the effective custom feature in the actual exported pack."""
    arguments = ["--main-pack", str(pack), "--script", str(project / "tools/check_console_build.gd")]
    if internal_test:
        arguments.extend(["--", "--internal-test"])
    output = run_godot(godot, project, *arguments)
    if "CONSOLE_BUILD_CHECK passed" not in output:
        raise ValueError("Console build check did not complete.")


def check_platform_config(project, pack, godot, base_url):
    """Read the effective endpoint from each final pack before replacing output."""
    output = run_godot(godot, project, "--main-pack", str(pack), "--script",
                       str(project / "tools/check_platform_config.gd"), "--", base_url)
    if "PLATFORM_CONFIG_CHECK passed" not in output:
        raise ValueError("Exported platform configuration check did not complete.")


def validate_release(release, prepared):
    for name in ("manifest.json", "client/index.html", "client/index.js", "client/index.wasm",
                 "client/index.pck", "server/server.pck", "client/native/macos-arm64/game.pck"):
        path = release / name
        if not path.is_file() or not path.stat().st_size:
            raise ValueError(f"Missing or empty release artifact: {name}")
        if path.suffix == ".pck":
            check_pack(path)
    manifest = json.loads((release / "manifest.json").read_text())
    native = manifest["client"]["native"]["macos-arm64"]
    path = release / "client/native/macos-arm64/game.pck"
    if native["entry"] != "client/native/macos-arm64/game.pck" or native["size_bytes"] != path.stat().st_size or native["sha256"] != hashlib.sha256(path.read_bytes()).hexdigest():
        raise ValueError("Native descriptor does not match the exported pack.")
    if prepared:
        for name in ("loader.js", "manifest.json"):
            if not (release / "client/gamewave-web-pack" / name).is_file():
                raise ValueError("web prepare did not produce its download manifest/loader.")


def replace_release(stage, output):
    """Only a completely built directory replaces the previous release."""
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".world-release-", dir=output.parent) as temporary:
        incoming, previous = Path(temporary) / "incoming", Path(temporary) / "previous"
        shutil.copytree(stage, incoming)
        if output.exists():
            output.rename(previous)
        try:
            incoming.rename(output)
        except BaseException:
            if previous.exists():
                previous.rename(output)
            raise


def prepare_scene_export(project):
    """Apply only to a disposable project, before its two import passes."""
    # Godot 4.7.2 can retain the humanoid dependency graph when converting
    # text scenes during cold exports. Keep the source scenes as text on
    # all targets. Scripts still use each preset's bytecode mode.
    set_settings(project / "project.godot", {"editor": {"export/convert_text_resources_to_binary": False}})


def export_server_pack(godot, project, target):
    """Export a dedicated pack in the builder's private project."""
    path = project / "project.godot"
    previous = path.read_bytes()
    try:
        prepare_scene_export(project)
        import_project(godot, project)
        run_godot(godot, project, "--export-pack", "Server Pack", str(target))
    finally:
        path.write_bytes(previous)


def build(root, args):
    root = root.resolve()
    check_static_dependencies(root)
    output_arg = reject_symlink_path(args.out or root / "release", "release output")
    output = output_arg.resolve()
    if output_arg.is_symlink() or root.is_relative_to(output):
        raise ValueError("Release output must not replace or contain the source project.")
    if output.is_relative_to(root) and output.relative_to(root).parts[0] not in ("release", "export"):
        raise ValueError("Use release/ or export/ for project-local output, or a separate external directory.")
    sdk = (root / "addons/gamewave_sdk").resolve()
    if output.is_relative_to(sdk) or sdk.is_relative_to(output):
        raise ValueError("Release output must not overlap the installed SDK.")
    if output.exists() and not (output.is_dir() and (output / "manifest.json").is_file() and (output / "client").is_dir() and (output / "server").is_dir()):
        raise ValueError("Existing output is not a release directory; choose a new path.")
    manifest = json.loads((root / "manifest.json").read_text())
    game = manifest["game"]
    if not re.fullmatch(r"g_[A-Za-z0-9_]+", game.get("id", "")):
        raise ValueError("Bind the source game first with gamewave games bind.")
    version = args.version or game["version"]
    if not re.fullmatch(r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)", version):
        raise ValueError("Use an ordinary MAJOR.MINOR.PATCH version; query gamewave games next-version before building.")
    world = manifest.get("world", {})
    if manifest.get("runtime_kind") != "world" or not world.get("definition_id") or not world.get("initial_map_id") or world["initial_map_id"] not in [item["id"] for item in world.get("maps", [])]:
        raise ValueError("Expected a World manifest with a valid definition, initial map and maps list.")
    if manifest["client"].get("entry") != "client/index.html" or manifest["server"].get("pck") != "server/server.pck" or manifest["server"].get("port") != 7654:
        raise ValueError("Expected client/index.html, server/server.pck and runtime port 7654.")
    base_url = platform_destination(args.cli, args.base_url)
    origin = endpoint(args.web_origin, origin=True) if args.web_origin else None
    telemetry_url = telemetry_destination(args.cli, getattr(args, "telemetry_url", None))
    godot = executable(args.godot)
    cli = executable(args.cli) if not args.skip_web_prepare else None
    if not subprocess.check_output([godot, "--version"], text=True).startswith("4.7.2."):
        raise ValueError("gamewave-player-1 requires Godot 4.7.2.")
    if cli:
        subprocess.run([cli, "web", "prepare", "--help"], check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    # No source edits, SDK upgrades, credential lookup or publishing commands.
    with tempfile.TemporaryDirectory(prefix="world-build-") as temporary:
        project, release = Path(temporary) / "project", Path(temporary) / "release"
        copy_export_project(root, project, exclude_paths=(output,))
        strip_test_material(project)
        internal_test = bool(getattr(args, "internal_test", False))
        configure_internal_console(project, internal_test)
        game["version"] = version
        settings = {"platform_sdk": {"game_id": game["id"], "base_url": base_url, "telemetry_base_url": telemetry_url}, "application": {"config/version": version}}
        if origin:
            settings["platform_sdk"].update(web_allowed_origins=[origin], web_trusted_host_origin=origin)
        set_settings(project / "project.godot", settings)
        (release / "server").mkdir(parents=True)
        (release / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        print("Exporting Web...", flush=True)
        subprocess.run([sys.executable, str(project / "tools/export_web.py"), "--godot", godot, "--out", str(release / "client")], check=True)
        if cli:
            print("Preparing Web downloads...", flush=True)
            subprocess.run([cli, "web", "prepare", str(release / "client")], check=True)
        print("Exporting Server Pack...", flush=True)
        subprocess.run(["bash", str(project / "tools/install_webrtc_native.sh"), str(project)], check=True)
        export_server_pack(godot, project, release / "server/server.pck")
        print("Checking server resources and isolated startup...", flush=True)
        check_server_pack(project, release / "server/server.pck", godot)
        print("Exporting macOS ARM64...", flush=True)
        subprocess.run([sys.executable, str(project / "tools/export_native.py"), "--godot", godot, "--release-dir", str(release)], check=True)
        print("Checking client startup dependencies from source and exported packs...", flush=True)
        check_client_dependencies(project, godot)
        check_client_dependencies(project, godot, release / "client/index.pck")
        check_client_dependencies(project, godot, release / "client/native/macos-arm64/game.pck")
        validate_release(release, prepared=bool(cli))
        check_console_build(project, release / "client/index.pck", godot, internal_test)
        check_console_build(project, release / "client/native/macos-arm64/game.pck", godot, internal_test)
        check_console_build(project, release / "server/server.pck", godot, False)
        for pack in [release / "client/index.pck", release / "client/native/macos-arm64/game.pck", release / "server/server.pck"]:
            check_test_isolation(root, pack, godot)
            check_platform_config(project, pack, godot, base_url)
        (release / ".gdignore").touch()
        replace_release(release, output)
    print(f"Built World {game['id']} {version}: {output}\nBuild only; use gamewave publish after validation.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--cli", default=os.environ.get("GAMEWAVE_CLI", "gamewave"))
    parser.add_argument("--base-url", help="Override the CLI-resolved platform URL in the build copy; local URLs require GAMEWAVE_ENV=local")
    parser.add_argument("--web-origin", help="Optional trusted host origin; otherwise preserve the project's policy")
    parser.add_argument("--telemetry-url", help="Override the environment collector URL in the build copy; empty keeps monitoring on MPS")
    parser.add_argument("--version", help="Override the manifest version only in the build copy")
    parser.add_argument("--out", type=Path, help="Release directory (default: PROJECT/release)")
    parser.add_argument("--skip-web-prepare", action="store_true", help="Explicit opt-out for a custom Web loader")
    parser.add_argument("--internal-test", action="store_true", help="Enable the local console in internal-test client exports only (default: off)")
    args = parser.parse_args()
    try:
        build(Path(__file__).resolve().parents[1], args)
    except (OSError, ValueError, KeyError, TypeError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Build failed; previous release was not replaced: {error}\n")


if __name__ == "__main__":
    main()

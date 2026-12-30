"""Reject server-only dependencies in shared code and in live client startup."""

import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import threading
import json
import os
from pathlib import Path
import posixpath
import re
import shutil
import subprocess
import tempfile


MARKER = "CLIENT_DEPENDENCY_RESULT "
SDK = "addons/gamewave_sdk/"
AUTHORITY = {
    SDK + rel for rel in (
        "platform/server/server_runtime.gd", "platform/server/game_config_reader.gd",
        "session/session_server.gd", "session/game_player.gd", "chat/chat_service.gd",
        "interactions/interaction_service.gd", "preferences/preferences_service.gd",
        "transport/multi_transport_server.gd",
    )
} | {"game/progress_adapter.gd", "game/player_progress.gd"}
SKIP = {"addons", "docs", "examples", "export", "release", "tests", "tmp", "tools"}
SERVER_TYPES = {"SessionServer", "GamePlayer", "GameConfigReader", "BizLog", "ServerLog", "ServerLogger"}
# Mask strings and comments without moving any offsets. Match resource
# arguments in the original source only at executable call sites.
QUOTED = re.compile(r"""#[^\n]*|(?P<quote>'''|\"\"\"|'|")(?:\\.|(?!\1).)*?\1""", re.S)
LITERAL = re.compile(r"""\b(?:var|const)\s+(\w+)\s*(?::\s*(?:String(?:Name)?\s*)?)?=\s*&?["']([^"'\n]+)["']""")
LOAD = re.compile(r"""\b(extends|preload|load|load_threaded_request)\b\s*(?:\(\s*)?(?:["']([^"'\n]+)["']|(\w+))""")
RESOURCE = re.compile(r"""(?:path|uid)\s*=\s*["']([^"']+)["']""")
CLASS = re.compile(r"(?m)^\s*class_name\s+(\w+)")


def _authority(name):
    return name in AUTHORITY or "server" in name.split("/")[:-1] or name.endswith("_server.gd")


def _files(project):
    for folder, dirs, files in os.walk(project):
        parent = Path(folder)
        dirs[:] = [d for d in dirs if not d.startswith(".") and
                   (parent != project or d not in SKIP) and not (parent / d / ".gdignore").exists()]
        for file in files:
            if file.endswith((".gd", ".tscn", ".tres")):
                yield (parent / file).relative_to(project).as_posix()


def _classes_and_uids(project, files):
    types = set(SERVER_TYPES)
    uids = set()
    # Register declarations even outside the game-owned roots. A type annotation
    # alone parses the script, without a preload or any instance of the type.
    server = (project / SDK / "platform/server").rglob("*.gd")
    names = AUTHORITY | {f.relative_to(project).as_posix() for f in server}
    names.update(name for name in files if _authority(name))
    for name in names:
        file = project / name
        if not file.is_file():
            continue
        if name.endswith(".gd"):
            types.update(CLASS.findall(file.read_text(encoding="utf-8")))
        sidecar = Path(str(file) + ".uid")
        if sidecar.exists():
            uids.add(sidecar.read_text().strip())
    return re.compile(r"\b(?:" + "|".join(map(re.escape, sorted(types))) + r")\b"), uids


def _references_server(name, path, uids):
    path = path.removeprefix("*")
    if path in uids:
        return True
    base = "" if path.startswith("res://") else posixpath.dirname(name)
    return _authority(posixpath.normpath(posixpath.join(base, path.removeprefix("res://"))))


def _inside_server_branch(code, line, offset):
    lines = code.splitlines()
    current = lines[line - 1]
    end = code.find("\n", offset)
    if re.search(r"\bif\s+server_mode\s+else\b", code[offset:end if end != -1 else None]):
        return True
    indent = len(current) - len(current.lstrip())
    for previous in reversed(lines[:line - 1]):
        depth = len(previous) - len(previous.lstrip())
        if not previous.strip() or depth >= indent:
            continue
        if previous.strip() == "if server_mode:":
            return True
        indent = depth
        if not indent:
            break
    return False


def _script_issues(name, source, types, uids):
    def mask(match):
        return re.sub(r"[^\n]", " ", match.group())

    code = QUOTED.sub(mask, source)
    if _authority(name):
        for rpc in re.finditer(r"@rpc\b", code):
            yield code.count("\n", 0, rpc.start()) + 1, "keep RPCs in a shared script"
        return

    for match in types.finditer(code):
        yield code.count("\n", 0, match.start()) + 1, "server-only symbol " + match.group()

    # The SDK's known startup edge above is a concrete type reference. Its own
    # guarded authority validation is separate from the game's loading policy.
    if name.startswith(SDK):
        return
    aliases = {m[1]: m[2] for m in LITERAL.finditer(source) if code[m.start()].strip()}
    for match in LOAD.finditer(source):
        if not code[match.start()].strip():  # quoted sample or comment
            continue
        verb, value, alias = match.groups()
        path = value or aliases.get(alias)
        if not path or not _references_server(name, path, uids):
            continue
        line = source.count("\n", 0, match.start()) + 1
        # Only the shared entry may load authority implementations at runtime.
        # A server-mode guard never makes a preload or inheritance safe.
        if name == "client/session_root.gd" and verb == "load" and _inside_server_branch(code, line, match.start()):
            continue
        yield line, verb + " of server-only " + path


def check_static_dependencies(project):
    """Source-only gate, safe before import. Runtime probes still check the actual graph."""
    project = Path(project).resolve()
    files = sorted(_files(project))
    types, uids = _classes_and_uids(project, files)
    findings = []
    project_file = (project / "project.godot").read_text(encoding="utf-8")
    for number, line in enumerate(project_file.splitlines(), 1):
        if line.lstrip().startswith((";", "#")):
            continue
        ref = re.match(r'^\s*[\w/.]+\s*=\s*"\*?((?:res|uid)://[^"]+)"', line)
        if ref and _references_server("project.godot", ref[1], uids):
            findings.append(f"project.godot:{number}: startup reference {ref[1]}")
    sync = SDK + "platform/core/runtime/game_config_sync.gd"
    if (project / sync).exists():
        files.append(sync)
    for name in files:
        source = (project / name).read_text(encoding="utf-8")
        if name.endswith(".gd"):
            for line, detail in _script_issues(name, source, types, uids):
                findings.append(f"{name}:{line}: {detail}")
        elif not _authority(name):
            for match in re.finditer(r"(?m)^[ \t]*\[ext_resource\b[^\]]+\]", source):
                for path in RESOURCE.findall(match.group()):
                    if _references_server(name, path, uids):
                        line = source.count("\n", 0, match.start()) + 1
                        findings.append(f"{name}:{line}: attached server resource {path}")
    receipt = {"files": len(files) + 1, "failures": len(findings)}
    print("CLIENT_DEPENDENCY_STATIC_RESULT " + json.dumps(receipt))
    if findings:
        raise RuntimeError("Static server dependencies:\n" + "\n".join(findings))
    return receipt


def _valid_receipt(receipt, route):
    scripts = receipt["server_scripts"]
    chapters = receipt["chapters"]
    chapter_count = 0 if route == "session" else 5
    required = {"res://" + name for name in AUTHORITY}
    if route != "client_only":
        required.add("res://server/session_storage.gd")
    return (
        type(receipt["checks"]) is int and receipt["checks"] == len(scripts) + 10 + chapter_count
        and isinstance(chapters, list) and len(chapters) == chapter_count
        and all(isinstance(path, str) and path.startswith("res://game/") and path.endswith(".tscn")
                for path in chapters)
        and len(set(chapters)) == chapter_count
        and type(receipt["failures"]) is int and receipt["failures"] == 0
        and isinstance(receipt["entry"], str) and receipt["entry"].startswith(("res://", "uid://"))
        and receipt["route"] == route and receipt["frames"] == 8
        and receipt["game_root"] is (route != "session")
        and receipt["session_hud"] is (route == "session")
        and receipt["session_player"] is (route == "session")
        and receipt["world_entry"] is (route == "session")
        and receipt["rpc_loaded"] is (route != "client_only")
        and receipt["progress_bound"] is (route != "client_only")
        and isinstance(scripts, list)
        and all(isinstance(path, str) and path.startswith("res://") for path in scripts)
        and required.issubset(scripts) and len(scripts) == len(set(scripts))
        and receipt["loaded_server_scripts"] == [] and receipt["first_seen"] == {}
    )


def run_checked(command, cwd, route):
    with tempfile.TemporaryDirectory(prefix="client-profile-") as home:
        env = os.environ.copy()
        for key in ("HOME", "G2_GODOT_HOME", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
            env[key] = home
        result = subprocess.run(command, cwd=cwd, env=env, capture_output=True, text=True, timeout=90)
    output = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", result.stdout + result.stderr)
    receipts = [line.removeprefix(MARKER) for line in output.splitlines() if line.startswith(MARKER)]
    if result.returncode or re.search(r"(?m)^\s*(?:SCRIPT |SHADER )?ERROR:", output) or len(receipts) != 1:
        raise RuntimeError(f"Client dependency validation failed ({route}):\n" + output)
    try:
        receipt = json.loads(receipts[0])
        valid = _valid_receipt(receipt, route)
    except (ValueError, TypeError, KeyError):
        valid = False
    if not valid:
        raise RuntimeError(f"Invalid client dependency receipt ({route}):\n" + output)
    print(output, end="" if output.endswith("\n") else "\n")
    return receipt


def check_client_dependencies(project, godot, pack=None):
    project = Path(project).resolve()
    script = Path(__file__).resolve().with_suffix(".gd")
    if not script.is_file():
        raise ValueError("Missing tools/check_client_dependencies.gd")
    kind = json.loads((project / "manifest.json").read_text(encoding="utf-8"))["runtime_kind"]
    if kind not in ("world", "client_only"):
        raise ValueError(f"Unknown runtime kind: {kind}")
    routes = {"client_only": ["--dependency-client-only"]} if kind == "client_only" else {
        "campaign": [], "session": ["--session"]
    }

    def observe(runtime, extra, base_url=None):
        command = [godot, "--headless", "--path", str(runtime), *extra, "--script", str(script), "--"]
        pack_args = ["--resource-packs-url=" + base_url] if base_url else []
        return {name: run_checked(command + args + pack_args, runtime, name) for name, args in routes.items()}

    if pack is None:
        check_static_dependencies(project)
        return observe(project, [])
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
        extra = ["--main-pack", str(pack)]
        packs = pack.parent / "resource-packs"
        # Fixed exports can put the PCK under <export>/pcks while leaving
        # the manifest in <export>/[platform/]project. Only use the copy
        # running this check, never a different project or another profile.
        local = project / "resource-packs"
        if (not (packs / "manifest.json").is_file() and pack.parent.name == "pcks"
                and project == script.parents[1] and project.name == "project"
                and pack.parent.parent in (project.parent, project.parent.parent)
                and local.resolve() == local and (local / "manifest.json").is_file()):
            packs = local
        if not (packs / "manifest.json").is_file():
            return observe(runtime, extra)
        # Serve just this profile's packs for the lifetime of the check.
        # Exercise real SDK verification, caching and mounting, including failures.
        handler = partial(SimpleHTTPRequestHandler, directory=str(packs))
        with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                return observe(runtime, extra, f"http://127.0.0.1:{server.server_port}")
            finally:
                server.shutdown()
                thread.join()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN", "godot"))
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1],
                        help="World project or isolated client_only project")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--pack", type=Path, help="Inspect this exported client in isolation instead of source")
    mode.add_argument("--static-only", action="store_true", help="Scan source without starting Godot")
    args = parser.parse_args()
    try:
        if args.static_only:
            check_static_dependencies(args.project)
        else:
            check_client_dependencies(args.project, args.godot, args.pack)
    except (OSError, ValueError, TypeError, KeyError, RuntimeError, subprocess.SubprocessError) as error:
        parser.exit(1, f"Client dependencies rejected: {error}\n")


if __name__ == "__main__":
    main()

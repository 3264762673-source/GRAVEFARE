"""Cold-import a private export copy before loading its custom theme."""

from contextlib import contextmanager
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import tempfile
import threading


EXPORT_IGNORED = (
    ".tools",
    "override.cfg",
    ".gamewave",
    "tmp",
    ".git",
    ".godot",
    ".venv",
    ".pytest_cache",
    "__pycache__",
    ".DS_Store",
    "export",
    "release",
)


def _has_regular_gdignore(directory):
    marker = directory / ".gdignore"
    return not marker.is_symlink() and marker.is_file()


def _is_macos_root_alias(path):
    if path.parent != Path("/"):
        return False
    try:
        target = os.readlink(path)
    except OSError:
        return False
    return target in (f"private/{path.name}", f"/private/{path.name}")


def reject_symlink_path(path, label):
    """Reject symlinks on the target path and every traversed ancestor."""
    candidate = Path(path).expanduser()
    steps = []
    if not candidate.is_absolute():
        cwd = Path(os.environ.get("PWD") or os.getcwd())
        if not cwd.is_absolute() or not cwd.exists() or cwd.resolve() != Path.cwd().resolve():
            cwd = Path.cwd()
        steps.extend(cwd.parts[1:])
        steps.extend(candidate.parts)
        current = Path(cwd.anchor)
    else:
        steps.extend(candidate.parts[1:])
        current = Path(candidate.anchor)
    for part in steps:
        if part in ("", "."):
            continue
        if part == "..":
            current = current.parent
            continue
        current = current / part
        if current.is_symlink():
            if _is_macos_root_alias(current):
                current = current.resolve()
                continue
            raise ValueError(f"{label} must not traverse a symbolic link: {path}")
    return current.resolve()


def copy_export_project(root, destination, extra_ignore=(), exclude_paths=()):
    """Copy project inputs while pruning private/scratch trees and rejecting source symlinks."""
    raw_root = Path(root)
    if raw_root.is_symlink():
        raise ValueError(f"Symbolic link is not allowed as project root: {raw_root}")
    source = raw_root.resolve()
    excluded_rel = set()
    for excluded in exclude_paths:
        resolved = Path(excluded).resolve()
        if resolved != source and resolved.is_relative_to(source):
            excluded_rel.add(resolved.relative_to(source).as_posix())
    patterns = shutil.ignore_patterns(*EXPORT_IGNORED, *extra_ignore)

    def ignore(dirpath, names):
        current = Path(dirpath)
        skipped = set(patterns(dirpath, names))
        for name in names:
            if name in skipped:
                continue
            entry = current / name
            relative = entry.relative_to(source).as_posix()
            if relative in excluded_rel:
                skipped.add(name)
                continue
            if entry.is_symlink():
                if relative == "addons/gamewave_sdk" and entry.resolve().is_dir():
                    if _has_regular_gdignore(entry):
                        skipped.add(name)
                    continue
                raise ValueError(f"Symbolic link is not allowed in exported project source: {relative}")
            if entry.is_dir() and _has_regular_gdignore(entry):
                skipped.add(name)
        return skipped

    shutil.copytree(source, destination, ignore=ignore)


@contextmanager
def _handle_sigterm():
    if threading.current_thread() is not threading.main_thread():
        yield
        return

    def terminate(signum, _frame):
        raise SystemExit(128 + signum)

    previous = signal.signal(signal.SIGTERM, terminate)
    try:
        yield
    finally:
        signal.signal(signal.SIGTERM, previous)


def run_godot(godot, project, *arguments):
    """Keep diagnostics visible and reject errors even when Godot exits zero."""
    # A file retains even partial output when wait() is interrupted by a signal.
    with _handle_sigterm(), tempfile.TemporaryFile(mode="w+t", encoding="utf-8", errors="replace") as log:
        with subprocess.Popen(
            [godot, "--headless", "--path", str(project), *arguments],
            stdout=log, stderr=subprocess.STDOUT,
        ) as process:
            try:
                process.wait()
            except BaseException:
                # Stop import before restoring settings or deleting the private copy.
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()
                raise
            finally:
                log.seek(0)
                output = log.read()
                print(output, end="", flush=True)
    diagnostics = re.sub(r"\x1b\[[0-?]*[ -/]*[@-~]", "", output)
    invalid = any(re.search(r"(?m)^valid\s*=\s*false\s*$", path.read_text())
                  for path in Path(project).rglob("*.import"))
    if (process.returncode or invalid or "Error importing" in diagnostics
            or re.search(r"(?m)^\s*(?:SCRIPT |SHADER )?ERROR:", diagnostics)):
        raise RuntimeError("Godot import/export failed; see diagnostics above. "
                           "The last successful export was preserved.")
    return output


@contextmanager
def without_custom_theme(project):
    """Only use on a disposable copy; restore exact bytes on exit or cancellation."""
    settings = Path(project) / "project.godot"
    original = settings.read_bytes()
    in_gui = False
    lines = []
    for line in original.splitlines(keepends=True):
        stripped = line.strip()
        if stripped.startswith(b"["):
            in_gui = stripped == b"[gui]"
        if in_gui and re.match(rb"theme/custom(?:_font)?\s*=", stripped):
            line = re.sub(rb'(theme/custom(?:_font)?\s*=)[^\r\n]*', rb'\1""', line)
        lines.append(line)

    with _handle_sigterm():
        try:
            settings.write_bytes(b"".join(lines))
            yield
        finally:
            settings.write_bytes(original)


def import_project(godot, project):
    # Fonts must exist in .godot/imported before Theme loads FontVariation.
    with without_custom_theme(project):
        run_godot(godot, project, "--editor", "--import", "--quit")
    run_godot(godot, project, "--editor", "--import", "--quit")

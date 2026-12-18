"""Cold-import a private export copy before loading its custom theme."""

from contextlib import contextmanager
from pathlib import Path
import re
import signal
import subprocess
import tempfile


def run_godot(godot, project, *arguments):
    """Keep diagnostics visible and reject errors even when Godot exits zero."""
    # A file retains even partial output when wait() is interrupted by a signal.
    with tempfile.TemporaryFile(mode="w+t", encoding="utf-8", errors="replace") as log:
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

    def terminate(signum, frame):
        raise SystemExit(128 + signum)

    previous = signal.signal(signal.SIGTERM, terminate)
    try:
        settings.write_bytes(b"".join(lines))
        yield
    finally:
        try:
            settings.write_bytes(original)
        finally:
            signal.signal(signal.SIGTERM, previous)


def import_project(godot, project):
    # Fonts must exist in .godot/imported before Theme loads FontVariation.
    with without_custom_theme(project):
        run_godot(godot, project, "--editor", "--import", "--quit")
    run_godot(godot, project, "--editor", "--import", "--quit")

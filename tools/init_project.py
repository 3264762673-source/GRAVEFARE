"""Create a standalone game project or template archive without overwriting files."""

import argparse
from pathlib import Path
import shutil
import tempfile
import zipfile

SOURCE = Path(__file__).resolve().parents[1]
ADDONS = ("gamewave_sdk",)


def materialize(destination):
    ignored = shutil.ignore_patterns(".git", ".godot", ".venv", ".pytest_cache", "__pycache__", ".DS_Store", "tmp", "*.uid", "*.import", "release", "export")
    shutil.copytree(SOURCE, destination, ignore=lambda path, names: (
        set(ignored(path, names)) | ({"addons"} if Path(path) == SOURCE else set())
    ))
    for name in ADDONS:
        shutil.copytree((SOURCE / "addons" / name).resolve(), destination / "addons" / name, ignore=ignored)
    if any(p.is_symlink() for p in destination.rglob("*")):
        raise ValueError("The initialized template must contain no symbolic links")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="New project directory, or new .zip archive")
    args = parser.parse_args()
    output = args.destination.expanduser().resolve()
    input_roots = [SOURCE, *((SOURCE / "addons" / name).resolve() for name in ADDONS)]
    if any(output.is_relative_to(root) for root in input_roots):
        parser.error("Choose a destination outside the template and its SDK dependencies.")
    if output.exists():
        parser.error("Destination already exists; choose a new path. No files were changed.")
    if not output.parent.is_dir():
        parser.error("Destination parent directory must exist.")
    # Materialize next to the target; publish only the completed result.
    with tempfile.TemporaryDirectory(prefix=".godot-session-init-", dir=output.parent) as temp:
        stage = Path(temp) / "godot-session"
        materialize(stage)
        if output.suffix == ".zip":
            archive = Path(temp) / "template.zip"
            with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as target:
                for path in sorted(stage.rglob("*")):
                    if path.is_file():
                        target.write(path, path.relative_to(stage.parent))
            # Exclusive creation also rejects a destination created during staging.
            with output.open("xb") as target, archive.open("rb") as source:
                shutil.copyfileobj(source, target)
        else:
            # Reserve exclusively so another initializer cannot win between
            # an existence check and POSIX rename of an empty target directory.
            output.mkdir()
            try:
                stage.rename(output)
            except BaseException:
                try:
                    output.rmdir()
                except OSError:
                    pass
                raise
    print(f"Created standalone template: {output}")


if __name__ == "__main__":
    main()

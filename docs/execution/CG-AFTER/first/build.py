"""Assemble a private, file-based first viewing of the frozen main film."""
from hashlib import sha256
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
MOVIE = "AfterTwoTaps.mp4"
LOCKED = {
    MOVIE: "e587dd6e23aeb639e6968c2fabcb39a49a4f394f94be0e6f2c5da79ca7136bfe",
    "en": "2bfc833550a22938a02b773e0da203f65bfd4e9a17f23482db619548afeb586a",
    "zh": "f4cf290985af696daf6ad262043c808bc6a48e53324c5c51654170c39f7bd49f",
}
QUESTIONS = ["车上原来有几个人？", "女孩做了什么？", "最后谁改变了主意？"]


def verify(path, expected):
    digest = sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1 << 20), b""):
            digest.update(block)
    if digest.hexdigest() != expected:
        raise ValueError(f"{path.name} does not match the frozen screening material")


def build():
    verify(ROOT / MOVIE, LOCKED[MOVIE])
    tracks = {}
    for lang in ("en", "zh"):
        path = ROOT / "conform" / f"AfterTwoTaps.{lang}.srt"
        verify(path, LOCKED[lang])
        tracks[lang] = path.read_bytes().decode("utf-8")
    notes = (ROOT / "first-view.md").read_text(encoding="utf-8")
    if not all(question in notes for question in QUESTIONS):
        raise ValueError("Check the first-viewing questions against the host notes")
    # JSON string escaping preserves every line break in the two original sidecars.
    payload = json.dumps({"movie": MOVIE, "tracks": tracks, "questions": QUESTIONS},
                         ensure_ascii=False).replace("<", r"\u003c")
    page = (HERE / "template.html").read_text(encoding="utf-8")
    for key, value in [("CSS", (HERE / "first.css").read_text(encoding="utf-8")),
                       ("JS", (HERE / "first.js").read_text(encoding="utf-8")),
                       ("DATA", payload)]:
        marker = f"@@{key}@@"
        if page.count(marker) != 1:
            raise ValueError(f"Invalid template slot {marker}")
        page = page.replace(marker, value)
    output = ROOT / "FirstView.html"
    output.write_text(page, encoding="utf-8")
    print(output.name, sha256(output.read_bytes()).hexdigest())


if __name__ == "__main__":
    build()

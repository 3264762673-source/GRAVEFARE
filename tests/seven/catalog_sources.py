"""Check live effect bindings independently of historical library manifests."""
import hashlib
import json
import re
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TAKES = ROOT / "audio/field_takes"
sources = json.loads((TAKES / "sources.json").read_text())
assert set(sources) == {p.stem for p in TAKES.glob("*.wav")}
for name, info in sources.items():
    path = TAKES / (name + ".wav")
    assert path.with_suffix(".wav.import").exists(), name
    with wave.open(str(path)) as sample:
        assert sample.getnchannels() == 1 and sample.getsampwidth() == 2, name
        assert sample.getnframes() > 0, name
    if name == "reply":
        assert info["source"] == "wood.wav" and info["contacts"] == [2.58, 3.59]
        continue
    source = ROOT / info["source"]
    assert info["license_reported"] == "CC0-1.0", name
    assert hashlib.sha256(source.read_bytes()).hexdigest() == info["sha256"], name

# Music and speech are out of scope. The three shore stems are assembled
# separately by tools/seven/south_bank_mix.py from the same catalog.
exceptions = {
    "audio/last_train/" + key + ".ogg"
    for key in ["shore_air", "shore_score", "shore_pack", "shore_comms"]
}
exceptions.update({"audio/last_train/seven_wake.wav", "audio/field_score/relay.wav"})
bindings = 0
for directory in ("audio", "game", "client", "ui"):
    for path in (ROOT / directory).rglob("*"):
        if path.suffix not in {".gd", ".tscn", ".tres"}:
            continue
        text = path.read_text()
        assert "AudioStreamGenerator.new(" not in text, path
        for asset in re.findall(r'res://([^"\n]+\.(?:wav|ogg|mp3))"', text):
            if asset in exceptions or asset.startswith(("audio/music/", "audio/v2/music/",
                    "audio/squad/music/", "audio/voice/", "audio/rail_", "audio/cutscene/",
                    "audio/seven_morning/")):
                continue
            if asset.startswith("audio/field_score/") and asset.endswith(".ogg"):
                continue
            assert asset.startswith("audio/field_takes/") and Path(asset).stem in sources, (path, asset)
            bindings += 1
assert bindings > 150
print(f"Catalog check passed. {len(sources)} edits, {bindings} static references")

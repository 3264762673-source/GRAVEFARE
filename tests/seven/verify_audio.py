"""Identify every spoken line in a field_score_mix recording by waveform.

Run on the active game's Voice bus. Report the best normalized match for
each take, approximate onset and offset, and distance from the end of each
performed exchange. Use a fresh output directory per language.
"""

import argparse
import hashlib
import json
from pathlib import Path

import numpy as np
from scipy import signal
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[2]
TRACKS = {"en": "rail_english", "zh": "rail_english"}


def verify(path: Path, language: str) -> int:
    capture = json.loads((path / "result.json").read_text())
    data = capture["data"]
    if not capture["ok"] or data["failures"] or len(data["sections"]) != 10:
        raise RuntimeError("Use a complete, passing ten-exchange recording")
    buf = np.memmap(path / "Voice.f32", dtype="<f4", mode="r").reshape(-1, 2)
    rate = data["rate"]
    if len(buf) != data["frames"]["Voice"]:
        raise RuntimeError("Voice bus length mismatch")
    catalog = json.loads((ROOT / "localization/messages.json").read_text())["messages"]
    expected = {
        k.removeprefix("train.line.") for k in catalog if k.startswith("train.line.")
    }
    rows = {}
    previous_out = 0
    last_end = 0
    for scene in data["sections"]:
        # The fixture records the first graphics marker *after* draining
        # the audio thread. Include its leading block, bounded by the last
        # exchange. Check every gap against the continuous device timeline.
        marker = scene["offset"]["Voice"]
        start = max(previous_out, marker - rate // 5)
        previous_out = scene["end"]["Voice"]
        audio = buf[start:previous_out].mean(axis=1)
        mono = signal.resample_poly(audio.astype(float), 24000, rate)
        for resource in scene["voices"]:
            name = Path(resource).stem
            if name not in expected or name in rows:
                raise ValueError(f"Duplicate or unexpected line {resource}")
            local = f"audio/{TRACKS[language]}/{name}.wav"
            if resource != "res://" + local:
                raise ValueError(f"Wrong language on {resource}")
            src = ROOT / local
            hz, pcm = wavfile.read(src)
            if hz != 24000 or pcm.ndim != 1 or pcm.dtype != np.int16:
                raise ValueError(f"Expected 24 kHz mono PCM-16 in {local}")
            take = pcm.astype(float) / 32768
            active = np.flatnonzero(abs(take) > 0.003)
            first, end = int(active[0]), int(active[-1]) + 1
            take = take[first:end]
            lag = int(
                np.argmax(signal.correlate(mono, take, mode="valid", method="fft"))
            )
            segment = mono[lag : lag + len(take)]
            score = float(np.corrcoef(take, segment)[0, 1])
            at = round(start * 24000 / rate) + lag
            gap = (at - last_end) / 24
            last_end = at + len(take)
            remaining = len(mono) - lag - len(take)
            rows[name] = {
                "order": scene["order"],
                "correlation": round(score, 4),
                "line": catalog["train.line." + name]["translations"]["en"],
                "subtitle": catalog["train.line." + name]["translations"][language],
                "gap_ms": round(gap, 2),
                "at_ms": round(at / 24 - marker * 1000 / rate, 2),
                "remaining_ms": round(remaining / 24, 2),
                "src_sha256": hashlib.sha256(src.read_bytes()).hexdigest(),
                "ok": score > 0.80 and gap >= 0 and remaining > 0,
            }
    if rows.keys() != expected or len(rows) != 32:
        raise ValueError("Expected all 32 unique lines")
    (path / "matches.json").write_text(
        json.dumps(rows, indent=2, ensure_ascii=False) + "\n"
    )
    errors = [key for key, row in rows.items() if not row["ok"]]
    for key in errors:
        print(key, rows[key])
    print("Weakest match", min((r["correlation"], k) for k, r in rows.items()))
    print(
        f"SPANWATCH_BUS_RESULT language={language} lines={len(rows)} failures={len(errors)}"
    )
    return int(bool(errors))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording", type=Path)
    parser.add_argument("language", choices=tuple(TRACKS))
    args = parser.parse_args()
    raise SystemExit(verify(args.recording, args.language))

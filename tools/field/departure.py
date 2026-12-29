"""Build the offline Last Train Out departure board beside the two clients and films."""

import argparse
import base64
import json
from io import BytesIO
from math import gcd, isfinite
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import resample_poly

ROOT = Path(__file__).resolve().parents[2]
RATE = 32000


def sample(name):
    rate, pcm = wavfile.read(ROOT / "audio" / f"{name}.wav")
    if pcm.ndim != 1 or pcm.dtype != np.int16:
        raise ValueError(f"{name} requires a mono 16-bit source")
    common = gcd(RATE, rate)
    return resample_poly(pcm / 32768.0, RATE // common, rate // common)


def transmission():
    """An original radio edit of the English opening dialogue and field cues."""
    mix = np.zeros(round(RATE * 9.92))

    def put(at, source, gain):
        start = round(at * RATE)
        mix[start : start + len(source)] += source * gain

    # Open directly on the carriage window. Leave both knocks undisturbed.
    put(0.00, sample("last_train/knock")[int(2.45 * RATE) :], 0.89)
    put(1.58, sample("last_train/radio"), 0.48)
    put(1.80, sample("rail_english/flood"), 0.86)
    put(4.91, sample("last_train/reply"), 0.45)
    put(5.23, sample("rail_english/promise"), 0.91)
    put(9.22, sample("field_sfx/unclamp"), 0.81)
    peak = np.max(np.abs(resample_poly(mix, 4, 1)))
    if not 0.4 < peak < 0.87:
        raise ValueError(f"Check the radio mix before release ({peak:.3f})")
    buffer = BytesIO()
    wavfile.write(buffer, RATE, np.rint(mix * 32767).astype(np.int16))
    return base64.b64encode(buffer.getvalue()).decode("ascii")


def service_length(path: Path) -> int:
    data = json.loads(path.read_text(encoding="utf-8"))
    frames, fps = data["frames"], data["fps"]
    if type(frames) is not int or frames <= 0:
        raise ValueError(f"Invalid frame count in {path}")
    if type(fps) not in (float, int) or not isfinite(fps) or fps <= 0:
        raise ValueError(f"Invalid frame rate in {path}")
    # Match the positive half-second rounding used by the player.
    return int(frames / fps + 0.5)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export", type=Path, default=ROOT / "export")
    args = parser.parse_args()
    stills = (
        "Gravefare-Service/Seven.jpg",
        "Gravefare-Service/South-Bank.jpg",
        "Gravefare-Service/Belfry.jpg",
        "Gravefare-Service/Foundry.jpg",
        "Gravefare-Service/Valve.jpg",
        "Gravefare-Service/Seat.jpg",
    )
    required = (
        "Last Train Out-macOS-arm64.zip",
        "Last Train Out-Web.zip",
        "Gravefare-Window/Seven.jpg",
        "Gravefare-Tickets/Seven.jpg",
        "Gravefare-Tickets/Belfry-Full.png",
        "Gravefare-Tickets/Foundry-Full.png",
        "Gravefare-Tickets/index.html",
        "Gravefare-Window/index.html",
        "Gravefare-Turnstile/Seven.jpg",
        "Gravefare-Turnstile/index.html",
        "Gravefare-Turnstile/Belfry.mp4",
        "Gravefare-Turnstile/Foundry.mp4",
        "Gravefare-Turnstile/Foundry-Reduced.mp4",
        "Gravefare-Film/index.html",
        "Gravefare-Service/index.html",
        "Gravefare-Service/service.json",
        "Gravefare-Service/Platform.jpg",
        "Gravefare-Service/Night-Service.mp4",
    ) + stills
    for item in required:
        path = args.export / item
        if not path.is_file() or not path.stat().st_size:
            raise FileNotFoundError(path)
    template = Path(__file__).with_suffix(".html").read_text(encoding="utf-8")
    duration = service_length(args.export / "Gravefare-Service/service.json")
    minutes, seconds = divmod(duration, 60)
    # Keep the original JPEG bytes for offline downloads. Thumbnails and
    # enlarged previews still open the adjacent files directly.
    jpeg = {
        Path(name).name: base64.b64encode((args.export / name).read_bytes()).decode("ascii")
        for name in stills
    }
    slots = {
        "@@JPEG_DATA@@": json.dumps(jpeg, separators=(",", ":")),
        "@@SERVICE_SECONDS@@": str(duration),
        "@@SERVICE_TIME@@": f"{minutes:02}:{seconds:02}",
        "@@RADIO@@": transmission(),
    }
    result = template
    for key, value in slots.items():
        if template.count(key) != 1:
            raise ValueError(f"Expected one {key} slot")
        result = result.replace(key, value)
    target = args.export / "Last Train Out.html"
    target.write_text(result, encoding="utf-8")
    print(f"DEPARTURE_RESULT assets={len(required)} bytes={target.stat().st_size} failures=0")


if __name__ == "__main__":
    main()

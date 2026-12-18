"""Print a single original melee scrape for the existing spatial contact slot."""
import argparse
from pathlib import Path
import sys

from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.field.greyline_sfx import RATE, Resonator  # noqa: E402


def contact():
    # The existing renderer plays the plate at 1.22–1.34x. Give it a solid
    # low shoulder, three unequal catches and a final short, unpitched drag.
    p = Resonator(0.278, 47023)
    p.tone(0, 181, 1.24, 0.026, slide=163, curve=0.006)
    p.bronze(0.002, 282, 0.78, 0.052)
    p.air(0.001, 850, 4550, 0.28, 0.006)
    p.tone(0.009, 166, 0.51, 0.056, slide=55)
    for at, hz, pressure in ((0.031, 821, 0.44), (0.064, 942, 0.62), (0.107, 689, 0.68)):
        p.air(at, 460, 2780, pressure * 0.29, 0.019)
        p.tone(at, hz, pressure, 0.015, slide=112, curve=0.005)
        p.tone(at, hz * 1.481, pressure * 0.63, 0.029, slide=84, curve=0.003)
    p.tone(0.137, 304, 0.48, 0.027, slide=62, curve=0.008)
    p.air(0.152, 345, 1280, 0.13, 0.019)
    return p.render(-6.5)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--install", action="store_true")
    args = parser.parse_args()
    output = ROOT / ("audio/field_sfx" if args.install else "tmp/seven/strike")
    output.mkdir(parents=True, exist_ok=True)
    wavfile.write(output / "cut_plate.wav", RATE, contact())

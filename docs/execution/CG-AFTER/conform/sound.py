#!/usr/bin/env python3
"""Rebuild the private After Two Taps print from the local dialogue and separated stems."""
from __future__ import annotations

import argparse
import csv
import io
import json
import math
from pathlib import Path
import runpy
import sys
from types import SimpleNamespace
import wave

import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path.insert(0, str(ROOT / "tools/cinematics"))
from continuous import caption_check
from reel import require, sha

ORIGINAL = ROOT / "docs/execution/CG-1223"
MANUAL = ROOT / "docs/handoff/cg-1223"
QC = runpy.run_path(str(MANUAL / "qc/cg_qc.py"))
NAME = "AfterTwoTaps"
RATE = 48000
FRAME = RATE // 30
SCALE = 1 << 23
SIZE = 849 * FRAME
PRINT_TRIM_DB = -1.25
BELL = "game/d54/m1_belfry/audio/bell_toll.wav"
BELL_SHA = "8e6b00e12be6bfc22bc2554199f68d602483e1cbaf36d0723ea4e941ebe49689"
CLIPS = {
    "P": ("SC00/Prologue", 1914, 1419, 1680),
    "F": ("SC02/F09", 123, 0, 123),
    "E": ("SC05/E11", 57, 0, 57),
}
# Offsets are measured against the appropriate event. Voice starts come from the binding sheet.
CUES = {
    "flood": (-47300, 0, 3800), "knockback": (-47300, 3800, 8700),
    "rear": (8700, 8700, 12500), "count": (12500, 12500, 18000),
    "correction": (12500, 18000, 22300), "here": (18600, 22300, 26400),
}
INPUTS = {}


def source(path: Path) -> Path:
    INPUTS[path.relative_to(ROOT).as_posix()] = sha(path)
    return path


def sheet(path: Path, key: str) -> dict:
    with source(path).open(encoding="utf-8-sig", newline="") as handle:
        return {row[key]: row for row in csv.DictReader(handle)}


def voices() -> dict:
    rows = sheet(MANUAL / "shots/cues.csv", "cue_id")
    cast = sheet(ORIGINAL / "v001/02-casting.csv", "声音ID")
    for key in [*CUES, "field.taps"]:
        row, actor = rows[key], cast[key]
        path = source(ROOT / row["bound_path"])
        require(row["game_audio_status"] == ("fx" if key == "field.taps" else "bound")
                and not row["candidate_for_audition"] and actor["材料定位"] == row["bound_path"]
                and actor["英文"] == row["en"] and actor["中文释义"] == row["zh"]
                and actor["文件起播毫秒"] == row["play_in_ms"]
                and actor["素材偏移毫秒"] == row["file_seek_ms"]
                and actor["是否可用"].startswith(("Keep existing use.", "Use existing effect only."))
                and sha(path) == row["sha256"], f"Changed or unavailable performance {key}")
        if key in CUES:
            offset, start, end = CUES[key]
            require(int(row["in_ms"]) + offset == start and int(row["out_ms"]) + offset == end
                    and row["file_seek_ms"] == "0", f"Changed clock {key}")
            row["play"] = offset + int(row["play_in_ms"])
            if key in {"rear", "count", "correction"}:
                require(row["play"] == start + 290, f"Changed receiver lead {key}")
    return rows


def master(key: str) -> Path:
    return ORIGINAL / "GRAVEFARE" / CLIPS[key][0] / "v001/master"


def read24(path: Path, frames: int, first: int, end: int) -> np.ndarray:
    with wave.open(str(path), "rb") as file:
        require(file.getparams()[:4] == (2, 3, RATE, frames*FRAME), f"Wrong format {path}")
        file.setpos(first*FRAME)
        raw = np.frombuffer(file.readframes((end-first)*FRAME), "u1").reshape(-1, 3).astype("i4")
        x = raw[:, 0] + 256*raw[:, 1] + 65536*raw[:, 2]
        return (((x ^ SCALE) - SCALE) / SCALE).reshape((end-first)*FRAME, 2)


def stem(key: str, track: str) -> np.ndarray:
    return read24(source(master(key) / "stems" / f"{track}.wav"), *CLIPS[key][1:])


def wave_bytes(x: np.ndarray) -> bytes:
    require(x.shape == (SIZE, 2) and np.isfinite(x).all() and np.max(abs(x)) < .999, "Bad PCM")
    packed = np.rint(x*SCALE).astype("<i4").view("u1").reshape(-1, 4)[:, :3]
    out = io.BytesIO()
    with wave.open(out, "wb") as file:
        file.setparams((2, 3, RATE, SIZE, "NONE", "not compressed"))
        file.writeframes(packed.tobytes())
    return out.getvalue()


def mono48(path: Path, hz: int, count: int) -> np.ndarray:
    """Zero-delay polyphase resampling. Same 10-lobe Kaiser convention as tools/cg_sound/ride.py."""
    with wave.open(str(path), "rb") as f:
        require(f.getparams()[:4] == (1, 2, hz, count), f"Unexpected source {path}")
        x = np.frombuffer(f.readframes(count), "<i2") / 32768.
    factor = math.gcd(RATE, hz)
    up, down = RATE//factor, hz//factor
    width = 10*up
    h = np.sinc(np.arange(-width, width+1)/up)*np.kaiser(2*width+1, 9.)
    h *= up/h.sum()
    size = count*up//down
    require(size*down == count*up, "Fractional sample duration")
    result = np.empty(size)
    for phase in range(up):
        start, frac = divmod(phase*down + width, up)
        result[phase::up] = np.convolve(x, h[frac::up])[start::down][:len(result[phase::up])]
    return result


def gain(db):
    return np.power(10., db/20.)


def db(v) -> float:
    return round(float(20*np.log10(max(1.e-10, v))), 5)


def rms(x) -> float:
    return float(np.mean(x*x)**.5)


def receiver(x: np.ndarray) -> np.ndarray:
    """Evaluate the existing causal helmet response in a zero-padded FFT without SciPy."""
    n = 1 << (len(x)+RATE//5).bit_length()
    z = np.exp(-2j*np.pi*np.arange(n//2+1)/n)

    def lowpass(f, high=False):
        k = np.tan(np.pi*f/RATE)
        a, b = 1-z, k*(1+z)
        return (a if high else b)**2/(a*a + 2**.5*a*b + b*b)

    peak = np.tan(np.pi*630/(1.1*RATE))*(1-z*z)
    body = peak/(1-2*np.cos(2*np.pi*630/RATE)*z+z*z+peak)
    direct = np.fft.rfft(x, n)*lowpass(95, True)*lowpass(8100)*(1+(gain(1.2)-1)*body)
    reflections = np.fft.irfft(direct*lowpass(4000))[:len(x)]
    y = np.repeat(np.fft.irfft(direct)[:len(x), None], 2, axis=1)
    for side, delay in enumerate((324, 384)):
        for samples, trim in ((delay, -27), (delay+372, -32)):
            y[samples:, side] += gain(trim)*reflections[:-samples]
    return y


def curve(length, points):
    ms, levels = zip(*points)
    return gain(np.interp(np.arange(length), np.array(ms)*48, levels))[:, None]


def distant_train(room: np.ndarray, iron: np.ndarray) -> np.ndarray:
    """One 750 ms period from the horn-free part of each F09 wheel print, at the same speed."""
    n = (669-261)*FRAME
    def rail(x, points):
        # F09 already contains a steady-level cyclic section from 8 to 2540 ms.
        cell = x[600*48:1350*48]
        require(np.array_equal(cell, x[1350*48:2100*48]), "Recheck wheel period")
        return cell[np.arange(n) % len(cell)]*curve(n, points)
    bed = rail(room, [(0, -10), (480, 4), (1390, 6), (4010, 1), (7650, -7),
                      (9260, -11), (13600, -12)])
    bed += rail(iron, [(0, -17), (550, 0), (1590, 2), (3700, -3), (7360, -14),
                       (9040, -26), (13600, -36)])
    bed[:4800] *= np.sin(np.linspace(0, np.pi/2, 4800))[:, None]**2
    bed[-4800:] *= np.cos(np.linspace(0, np.pi/2, 4800))[:, None]**2
    return bed


def linked_level(wet, dry, fx):
    """A/B voice trim only. Preserve both tap attacks and every sample of the bell tail."""
    ceiling = gain(-2.45)
    require(np.max(abs(fx)) < ceiling, "Effects alone exceed the safety ceiling")
    limits = np.ones(len(wet))
    for voice in (wet, dry):
        headroom = (ceiling-np.sign(voice)*fx) / np.maximum(abs(voice), 1.e-10)
        limits = np.minimum(limits, headroom.min(axis=1))
    # Each 1 ms bin anticipates 6 ms and holds 9 ms, then a 5 ms smoothed release.
    blocks = limits.reshape(-1, 48).min(axis=1)
    low = np.lib.stride_tricks.sliding_window_view(np.pad(blocks, (9, 6), mode="edge"), 16).min(axis=1)
    samples = np.repeat(low, 48)
    fader = np.convolve(np.pad(samples, 119, mode="edge"), np.ones(239)/239, mode="valid")
    return fader[:, None]


def render(rows):
    dry, wet, knocks, air, bell = [np.zeros((SIZE, 2)) for _ in range(5)]
    p = slice(0, 261*FRAME)
    b = slice(p.stop, 669*FRAME)
    f = slice(b.stop, 792*FRAME)
    e = slice(f.stop, SIZE)
    for dest, key in ((p, "P"), (f, "F")):
        dry[dest], wet[dest] = stem(key, "dialogue_dry"), stem(key, "dialogue_wet")
    # Keep the late fabric in the shore bed. Do not bring in the composite or its score.
    air[p] = stem("P", "environment")
    air[p.stop-96:p.stop] *= np.cos(np.linspace(0, np.pi/2, 96))[:, None]**2
    knocks[p], knocks[e] = stem("P", "knocks"), stem("E", "mix")
    require(np.array_equal(knocks[6300*48:8200*48], knocks[e]), "E11/P15 mismatched reply")
    require(np.max(abs(knocks[e] - gain(2.75)*stem("E", "knocks")))*SCALE < 1.3, "Tap gain")
    room, wheels = stem("F", "room"), stem("F", "wheels")
    air[f] = room + wheels + stem("F", "cloth") + stem("F", "strap")
    require(np.array_equal(wet[f]+air[f], stem("F", "mix")), "Changed interior mix")
    air[b] = distant_train(room, wheels)
    bell_file = source(ROOT/BELL)
    require(sha(bell_file) == BELL_SHA, "Changed bell")
    toll = mono48(bell_file, 44100, 211680)
    toll[:96] *= np.sin(np.linspace(0, np.pi/2, 96))**2
    bell[269*FRAME:269*FRAME+len(toll)] = toll[:, None]*gain(-11.0)
    for key in ("rear", "count", "correction"):
        row = rows[key]
        voice = mono48(ROOT/row["bound_path"], 24000, int(row["source_duration_ms"])*24)
        first = row["play"]*48
        region = slice(first, first+len(voice))
        require(region.stop <= CUES[key][2]*48 and not wet[region].any(), "Clipped or overlapping voice")
        voice *= gain(-18.0 - db(rms(voice)))
        dry[region], wet[region] = voice[:, None], receiver(voice)
    fader = linked_level(wet, dry, air+knocks+bell)
    return {k: v*gain(PRINT_TRIM_DB) for k, v in {"dry": dry*fader, "wet": wet*fader, "air": air,
            "knocks": knocks, "bell": bell}.items()}, fader


def stamp(ms):
    return f"00:00:{ms//1000:02},{ms%1000:03}"


def captions(rows):
    """Keep original caption windows on the held plates. Split B at the two audible clauses."""
    items = []
    for key, shot, offset, choices in (
        ("P", "Prologue", -47300, [(10, "flood"), (11, "knockback"), (12, "taps")]),
        ("F", "F09", 22300, [(1, "here")]), ("E", "E11", 26400, [(1, "taps")])):
        src = source(master(key) / "subtitles" / f"{shot}.en.srt").read_text(encoding="utf-8-sig")
        blocks = src.strip().split("\n\n")
        if key == "F":
            for cue, split, left_end, right_start, end in (
                ("rear", "Don't wait", 10790, 10900, 12200),
                ("count", "All forty", 15580, 15750, 17580),
                ("correction", "You forgot", 19760, 19890, 21920)):
                row = rows[cue]
                a, b = row["en"].split(split, 1)
                zh = row["zh"]
                cut = next(n+1 for n, c in enumerate(zh) if c in "。！")
                items += [(cue, row["play"], left_end, a.strip(), zh[:cut]),
                          (cue, right_start, end, split+b, zh[cut:])]
        for index, cue in choices:
            number, clock, *words = blocks[index-1].splitlines()
            require(int(number) == index, "Changed source cue")
            start, end = [int(t[-6:-4])*1000 + int(t[-3:]) + offset for t in clock.split(" --> ")]
            if cue == "taps":
                require(words == ["[Two taps]"], "Changed taps caption")
                zh = "[敲击两下]"
            else:
                require(" ".join(words) == rows[cue]["en"], f"Changed line {cue}")
                zh = rows[cue]["zh"]
                if cue == "flood":
                    zh = zh.replace("列车。", "列车。\n", 1)
            items.append((cue, start, end, "\n".join(words), zh))
    result, metrics = {}, []
    for locale, slot in (("en", 3), ("zh", 4)):
        parts, previous = [], 0
        for n, item in enumerate(items, 1):
            cue, start, end = item[:3]
            text = item[slot]
            lines = text.splitlines()
            cps = len((" " if locale == "en" else "").join(lines))*1000/(end-start)
            longest = max(map(len, lines))
            require(previous <= start < end <= 28300 and end-start >= 500 and len(lines) <= 2
                    and longest <= 42 and cps <= 17, f"SRT {locale} {cue} {n} {cps}")
            previous = end
            parts.append(f"{n}\n{stamp(start)} --> {stamp(end)}\n{text}\n")
            metrics.append([locale, n, cue, start, end, len(lines), longest, round(cps, 3)])
        result[f"{NAME}.{locale}.srt"] = "\n".join(parts).encode("utf-8")
    return result, metrics


def tap_check(x):
    """Use the shot book's 2% peak rule on non-overlapping 10 ms windows."""
    peak = abs(x).max(axis=1)
    active = np.flatnonzero(peak.reshape(-1, 480).max(axis=1) >= .02*peak.max())
    regions = np.split(active, np.flatnonzero(np.diff(active) > 1)+1)
    anchors = [int(a[0]*480) for a in regions]
    require(anchors == [t*48 for t in (6380, 7390, 26480, 27490)], "Missing or extra strike")
    out = []
    for sample, picture in zip(anchors, (191, 222, 794, 825)):
        take = peak[sample:sample+4800]
        onset = sample + int(np.flatnonzero(take >= .02*peak.max())[0])
        top = sample + int(take.argmax())
        require(abs(onset-picture*FRAME) <= FRAME and abs(top-picture*FRAME) <= FRAME, "Tap offset")
        out.append([sample, onset, top, picture, round((onset-picture*FRAME)/48, 3)])
    require(all(out[i+1][2]-out[i][2] == 48480 for i in (0, 2)), "Tap intervals")
    return out


def band_rms(x):
    mono = x.mean(axis=1)
    lo, hi = [int(len(mono)*hz/RATE) for hz in (300, 4000)]
    return float(np.sqrt(2*np.sum(abs(np.fft.rfft(mono)[lo:hi])**2))/len(mono))


def measurements(rows, planes, fader, printed):
    dry, wet, air, bell, knocks = [planes[k] for k in ("dry", "wet", "air", "bell", "knocks")]
    background = air + bell + knocks
    cues = []
    previous = 0
    for cue, (_, start_ms, end_ms) in CUES.items():
        a, b = start_ms*48, end_ms*48
        reference = np.max(abs(wet[a:b]), axis=1)
        i = np.flatnonzero(reference >= gain(-50))
        first, end = a+int(i[0]), a+int(i[-1])+1
        require(first >= previous and first >= rows[cue]["play"]*48 and end < b, f"Dialogue {cue}")
        v = wet[first:end]
        ratio = db(band_rms(v)/max(1.e-10, band_rms(background[first:end])))
        require(ratio >= 6., f"Check voice-to-bed ratio {cue}")
        cues.append([cue, rows[cue]["play"], first, end, round((first-previous)/48, 3),
                     db(rms(dry[first:end])), db(rms(v)), db(rms(background[first:end])), ratio])
        previous = end
    strikes = tap_check(knocks)
    visor = slice(7440*48, 7460*48)
    require(np.max(abs(printed[visor]-knocks[visor]))*SCALE <= .5, "Sound added to visor return")
    require(abs(printed[:1]).max() == abs(printed[-1:]).max() == 0 and
            np.max(abs(printed.mean(axis=0))) < .001 and not np.any(printed[-24000:]), "DC, edge or tail")
    # The preceding question has a quiet receiver decay at 6.300–6.308 s.
    # Compare the actual replies from first contact and retain that natural pre-roll.
    require(np.array_equal(printed[6380*48:8200*48], printed[26480*48:]), "Answer differs from P15")
    pre_roll = np.max(abs(printed[6300*48:6380*48]))
    require(db(pre_roll) < -90, "A transient precedes the first tap")
    edges = [round(np.max(abs(printed[n]-printed[n-1])).item(), 9)
             for n in (261*FRAME, 669*FRAME, 792*FRAME)]
    require(max(edges) < 1.e-5, "Click at an edit")
    opening = slice(9070*48, 9200*48)
    first_line = slice(8990*48, 12060*48)
    bell_sample = 269*FRAME

    def attack(track, first, threshold):
        # Match the separately exported 24-bit stems. Read the first crossing, not the local maximum.
        window = np.max(abs(np.rint(track[first:first+RATE]*SCALE)), axis=1) / SCALE
        return first + int(np.flatnonzero(window >= gain(threshold))[0])

    correction = rows["correction"]["play"]*48
    dry_attack = [attack(dry, correction, dbfs) for dbfs in (-42, -20)]
    wet_attack = [attack(wet, correction, dbfs) for dbfs in (-42, -20)]
    # The wrist responds between the soft initial consonant and the stressed syllable.
    hand = (261+292)*FRAME
    require(wet_attack[0] < hand < wet_attack[1], "Recheck the arrested hand")

    def margin(sl):
        return db(rms(wet[sl])/rms(bell[sl]))
    require(margin(opening) > 8 and margin(first_line) > 6, "Seven masked by bell")
    return {
        "frames": 849, "rate_hz": RATE, "samples_per_channel": SIZE,
        "format": "PCM 24-bit stereo", "end_silence_samples": SIZE-int(np.flatnonzero(printed.any(axis=1))[-1])-1,
        "dialogue_columns": ["cue", "file_start_ms", "wet_first_sample_ge_-50dBFS",
                             "wet_end_exclusive_ge_-50dBFS", "gap_ms", "dry_rms_dBFS", "wet_rms_dBFS",
                             "bed_rms_dBFS", "wet_over_bed_mono_300_to_4000Hz_dB_floor_-200"],
        "dialogue": cues,
        "tap_columns": ["10ms_window_start", "2pct_peak_onset", "strongest_sample", "picture_frame",
                        "onset_minus_frame_start_ms"],
        "taps": strikes, "peak_spacing_samples": [48480, 48480],
        "visor_7440ms": "P15 decay only. E11 matches the entire 1.82 s from first contact bit for bit.",
        "pre_contact_80ms_peak_dbfs": db(pre_roll),
        "correction": {"play_sample": correction, "thresholds_dbfs": [-42, -20],
                       "first_dry_samples": dry_attack, "first_wet_samples": wet_attack,
                       "hand_frame": hand//FRAME, "hand_local_frame": 292,
                       "hand_minus_wet_ms": [round((hand-i)/48, 3) for i in wet_attack]},
        "bell": {"sample": bell_sample, "end_exclusive": bell_sample+230400,
                 "first_sample_ge_-42dBFS": attack(bell, bell_sample, -42),
                 "taper_samples": 96, "trim_db": -11,
                 "rear_over_bell_rms_db_9070_9200ms": margin(opening),
                 "rear_over_bell_rms_db_full_cue": margin(first_line)},
        "trim_db": PRINT_TRIM_DB, "max_voice_reduction_db": -db(fader.min()),
        "voice_trimmed_fraction": round(float(np.mean(fader<.999)), 5),
        "edge_steps": edges, "mean_dc_lr": np.round(printed.mean(axis=0), 9).tolist(),
        "peak_dbfs": db(abs(printed).max()), "stereo_rms_dbfs": db(rms(printed)),
        "mono_fold_rms_dbfs": db(rms(printed.mean(axis=1))),
    }


def save_or_verify(path, raw, write):
    if write and not path.exists():
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("xb") as f:
            f.write(raw)
    require(path.is_file() and path.read_bytes() == raw, f"Expected identical file {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=HERE, help="Output or verification directory")
    parser.add_argument("--ffmpeg", default="ffmpeg", help="Project FFmpeg build with loudnorm")
    parser.add_argument("--write", action="store_true", help="Create missing files. Never replace originals.")
    parser.add_argument("--stems", type=Path, help="Optional isolated listening copies")
    args = parser.parse_args()
    rows = voices()
    planes, fader = render(rows)
    subs, letters = captions(rows)
    sample = planes["wet"] + planes["knocks"] + planes["bell"] + planes["air"]
    output = args.out / f"{NAME}.wav"
    save_or_verify(output, wave_bytes(sample), args.write)
    if args.stems:
        for k, v in {**planes, "bypass": planes["dry"]+planes["knocks"]+planes["bell"]+planes["air"]}.items():
            save_or_verify(args.stems / f"{k}.wav", wave_bytes(v), args.write)
    printed = read24(output, 849, 0, 849)
    report = measurements(rows, planes, fader, printed)
    checks = {"failures": [], "review": [], "subtitles": [], "timeline": {"start_s": 0}}
    cfg = SimpleNamespace(ffmpeg=args.ffmpeg, kind="film", media=output)
    log = QC["decode"](cfg, {"codec_type": "audio", "index": 0}, checks)
    QC["inspect_audio"](log, cfg, SIZE/RATE, checks)
    for name, raw in subs.items():
        path = args.out / name
        save_or_verify(path, raw, args.write)
        require(caption_check(path, 849)["cues"] == 11, "Caption count")
        QC["subtitles"](path, SIZE/RATE, checks)
    require(not checks["review"] and not checks["failures"], str(checks))
    require(checks["mix"]["true_peak_dbtp"] <= -2, "Reserve AAC headroom")
    report.update(checks, soundtrack_sha256=sha(output), inputs=INPUTS,
                  caption_columns=["locale", "id", "cue", "start_ms", "end_ms", "lines", "max_chars", "cps"],
                  captions=letters)
    raw = json.dumps(report, ensure_ascii=False, indent=2, allow_nan=False)+"\n"
    save_or_verify(args.out / "levels.json", raw.encode("utf-8"), args.write)
    print("SOUND_OK", json.dumps({k: report[k] for k in ("mix", "sync", "taps", "dialogue", "bell",
                                                          "soundtrack_sha256", "end_silence_samples")}))


if __name__ == "__main__":
    main()

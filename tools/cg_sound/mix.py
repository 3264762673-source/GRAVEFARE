#!/usr/bin/env python3
"""Print the pre-existing P15 cues as an isolated, sample-aligned review mix."""
from __future__ import annotations

import argparse
import json
import math
import os
import subprocess
import wave
from pathlib import Path

import numpy as np
from scipy import ndimage, signal

from audit import (AIR, END_MS, LEAD_MS, RATE, REVIEW, ROOT, SAMPLES, SCORE, SOURCE, START_MS,
                   STEMS, SUB, TAPS, VERSION, VOICE, require, sha, write_json)

SCALE = 1 << 23
FFMPEG = os.environ.get("FFMPEG", "ffmpeg")
MIX_STEMS = ("dialogue_wet", "knocks", "music", "environment")
TRIMS = {"knocks": -1.5, "music": -9.5, "environment": 0.0}
REFLECTIONS = (((6.75, -27), (14.5, -32)), ((8.0, -27), (16.25, -32)))
RAMP = 384
PRINT_DB = 4.25
VOICE_HEADROOM_DB = -2.35


def ffmpeg(args: list[str], stdin: bytes | None = None) -> subprocess.CompletedProcess:
    command = [FFMPEG, "-nostdin", "-hide_banner", "-nostats", "-xerror", *args]
    result = subprocess.run(command, input=stdin, capture_output=True, timeout=45)
    if result.returncode:
        raise RuntimeError(result.stderr.decode(errors="replace")[-1800:])
    return result


def gain(db: float) -> float:
    return 10.0 ** (db / 20.0)


def db(value: float) -> float:
    # A consistent numerical floor for lossless integer silence.
    return round(20.0 * math.log10(max(abs(value), 1e-10)), 4)


def meter(stereo: np.ndarray) -> dict:
    # Read only the input fields from the full oversampled meter, discard its output.
    ff = ffmpeg(["-f", "f64le", "-ar", str(RATE), "-ac", "2", "-i", "pipe:0",
                 "-af", "loudnorm=I=-16:TP=-1:LRA=11:print_format=json", "-f", "null", "-"],
                stereo.astype("<f8", copy=False).tobytes())
    raw = ff.stderr.decode()
    require("input_tp" in raw, "Set FFMPEG to a full build with loudnorm")
    data = json.loads(raw[raw.rindex("{"):raw.rindex("}")+1])
    return {name: float(data[key]) for name, key in
            (("lufs", "input_i"), ("dbtp", "input_tp"), ("lra_lu", "input_lra"),
             ("threshold_lufs", "input_thresh"))}


def recorded(name: str, offset_ms: int) -> np.ndarray:
    """Read the entire supplied mono file and convert its sample rate once."""
    with wave.open(str(ROOT/name), "rb") as source:
        require((source.getnchannels(), source.getsampwidth(), source.getframerate()) ==
                (1, 2, 44100), f"Changed recording format in {name}")
        samples = np.frombuffer(source.readframes(source.getnframes()), dtype="<i2") / 32768.0
    mono = signal.resample_poly(samples, 160, 147, window=("kaiser", 9.0))
    first = offset_ms * RATE // 1000
    require(first + len(mono) <= SAMPLES, f"Truncation of {name}")
    stereo = np.zeros((SAMPLES, 2))
    stereo[first:first+len(mono), :] = mono[:, None]
    return stereo


def bed(name: str) -> np.ndarray:
    # Decode from the opening, so seeking or Vorbis preroll cannot shift the excerpt.
    first = START_MS * RATE // 1000
    pcm = ffmpeg(["-v", "error", "-i", str(ROOT / name), "-map", "0:a:0",
                  "-af", f"atrim=start_sample={first}:end_sample={first+SAMPLES}",
                  "-ar", str(RATE), "-ac", "2", "-f", "f64le", "-"]).stdout
    audio = np.frombuffer(pcm, dtype="<f8").reshape(-1, 2).copy()
    require(len(audio) == SAMPLES, f"Bed shorter than the review interval in {name}")
    # Equal, very short tapers only at the boundaries of the isolated clip.
    ramp = np.sin(np.linspace(0, np.pi / 2, RAMP))**2
    audio[:RAMP] *= ramp[:, None]
    audio[-RAMP:] *= ramp[::-1, None]
    return audio


def receiver(voice: np.ndarray) -> np.ndarray:
    """Light enclosed perspective, retaining a centered undelayed direct component."""
    hp = signal.butter(2, 95, btype="highpass", fs=RATE, output="sos")
    lp = signal.butter(2, 8100, btype="lowpass", fs=RATE, output="sos")
    direct = signal.sosfilt(np.vstack((hp, lp)), voice[:, 0])
    b, a = signal.iirpeak(630, 1.1, fs=RATE)
    direct += (gain(1.2)-1) * signal.lfilter(b, a, direct)
    space = signal.sosfilt(signal.butter(2, 4000, fs=RATE, output="sos"), direct)
    result = np.repeat(direct[:, None], 2, axis=1)
    for ch, reflections in enumerate(REFLECTIONS):
        for delay_ms, db_gain in reflections:
            delay = round(delay_ms * RATE / 1000)
            result[delay:, ch] += space[:-delay] * gain(db_gain)
    return result


def voice_automation(dry: np.ndarray, wet: np.ndarray, bed_audio: np.ndarray) -> np.ndarray:
    """A common offline gain curve for both A/B paths. Never duck the score or strikes."""
    ceiling = gain(VOICE_HEADROOM_DB)
    require(float(np.max(np.abs(bed_audio))) < ceiling, "Review the independent supporting stems")
    # Ease in the sibilant of the short initial question, without lifting the piano.
    fader = gain(4.0) * np.ones(SAMPLES)
    fader[340*48:500*48] = 1 + (gain(4.0)-1) * np.cos(np.linspace(0, np.pi/2, 160*48))**2
    fader[500*48:] = 1
    for voice in (dry, wet):
        limit = (ceiling - np.sign(voice) * bed_audio) / np.maximum(np.abs(voice), 1e-10)
        fader = np.minimum(fader, limit.min(axis=1))
    # Offline look-ahead protects both channels and preserves zero latency.
    fader = ndimage.minimum_filter1d(fader, size=481, mode="nearest", origin=72)
    return ndimage.uniform_filter1d(fader, size=239, mode="nearest")[:, None]


def quantize(audio: np.ndarray) -> np.ndarray:
    require(audio.shape == (SAMPLES, 2) and np.isfinite(audio).all(), "Bad audio block")
    pcm = np.rint(audio * SCALE).astype(np.int32)
    require(np.max(np.abs(pcm)) < SCALE, "PCM24 overload")
    return pcm


def save(path: Path, pcm: np.ndarray) -> None:
    require(np.max(np.abs(pcm)) < SCALE, f"PCM24 overload {path.name}")
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = pcm.astype("<i4", copy=False).view(np.uint8).reshape(-1, 4)[:, :3]
    with wave.open(str(path), "wb") as out:
        out.setparams((2, 3, RATE, SAMPLES, "NONE", "not compressed"))
        out.writeframes(raw.tobytes())


def decode(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as source:
        require(source.getparams()[:4] == (2, 3, RATE, SAMPLES), f"Invalid WAV {path.name}")
    # Decode independently from the writer to catch packing or endianness mistakes.
    pcm = ffmpeg(["-v", "error", "-i", str(path), "-map", "0:a:0", "-f", "s32le", "-"]).stdout
    data = np.frombuffer(pcm, dtype="<i4").reshape(-1, 2)
    require(len(data) == SAMPLES and not np.any(data & 255), f"Decode length or depth {path.name}")
    return (data >> 8) / SCALE


def measure(path: Path, audio: np.ndarray) -> dict:
    channels = []
    for side in audio.T:
        stats = {
            "peak_dbfs": db(float(np.max(np.abs(side)))),
            "peak_frame": int(np.argmax(np.abs(side))),
            "rms_dbfs": db(float(np.sqrt(np.mean(side**2)))),
            "dc": round(float(np.mean(side)), 10),
            "edge_samples": [int(side[0]*SCALE), int(side[-1]*SCALE)],
            "full_scale_samples": int(np.count_nonzero(np.abs(side) >= 1 - 1/SCALE)),
            "last_10ms_rms_dbfs": db(float(np.sqrt(np.mean(side[-480:]**2)))),
        }
        require(abs(stats["dc"]) < .01 and stats["edge_samples"] == [0, 0]
                and stats["full_scale_samples"] == 0, f"Bad edge, offset or overload {path.name}")
        channels.append(stats)
    return {"path": path.relative_to(VERSION).as_posix(), "sha256": sha(path),
            "format": "stereo PCM24", "rate_hz": RATE, "frames_per_channel": len(audio),
            "channels_L_R": channels, "meter": meter(audio)}


def mono_margin(foreground: np.ndarray, background: np.ndarray, start: int, end: int) -> float:
    # Objective mono masking proxy only, not a listening verdict.
    band = signal.butter(3, [300, 4000], btype="bandpass", fs=RATE, output="sos")
    def rms(source: np.ndarray) -> float:
        speech_band = signal.sosfilt(band, source.mean(axis=1))
        return float(np.sqrt(np.mean(speech_band[start:end]**2)))
    return db(rms(foreground) / rms(background))


def verify(files: dict[str, Path], recipe: dict) -> dict:
    tracks = {name: decode(path) for name, path in files.items()}
    stats = {name: measure(files[name], audio) for name, audio in tracks.items()}
    for name in ("mix", "mix_bypass"):
        levels = stats[name]["meter"]
        require(-17.0 <= levels["lufs"] <= -15.0 and levels["dbtp"] <= -1.0, f"{name} {levels}")
    background = tracks["music"] + tracks["environment"]
    common = background + tracks["knocks"]
    for version, vocal in (("mix", "dialogue_wet"), ("mix_bypass", "dialogue_dry")):
        require(np.array_equal(common + tracks[vocal], tracks[version]), f"{version} stem sum differs")
    dry = tracks["dialogue_dry"]
    wet = tracks["dialogue_wet"]
    require(not np.any(wet[:48*LEAD_MS]) and not np.any(dry[:48*LEAD_MS]), "Voice lead changed")
    require(not np.any(wet[2580*48:]) and not np.any(dry[2580*48:]), "Voice overlaps tap")
    require(abs(stats["dialogue_dry"]["meter"]["lufs"] - stats["dialogue_wet"]["meter"]["lufs"])
            <= .1, "A/B levels diverge")
    knocks = tracks["knocks"][:, 0]
    peaks = np.max(np.abs(knocks.reshape(-1, 480)), axis=1)
    active = np.flatnonzero(peaks >= .02 * np.max(peaks))
    # A single closed attack per impact, without combining separate 10 ms regions.
    windows = np.split(active, np.flatnonzero(np.diff(active) > 1) + 1)
    onsets = [int(w[0]) * 480 for w in windows]
    require(onsets == [123840, 172320], f"Attacks changed {onsets}")
    strike_peaks = [int(i + np.argmax(np.abs(knocks[i:i+4800]))) for i in onsets]
    require(strike_peaks[1] - strike_peaks[0] == 48480, f"Spacing changed {strike_peaks}")
    expected = quantize(recorded(TAPS, 0) * gain(TRIMS["knocks"] + recipe["master_gain_db"]))
    require(np.array_equal(expected / SCALE, tracks["knocks"]), "Knock source or decay changed")
    require(np.array_equal(quantize(recorded(VOICE, LEAD_MS)) / SCALE, tracks["as_supplied"]),
            "Rate-converted source has additional processing")
    margin = {"speech": mono_margin(wet, background, 140*48, 2440*48),
              "first_question": mono_margin(wet, background, 140*48, 790*48),
              "earliest_220ms": mono_margin(wet, background, 140*48, 360*48),
              "final_450ms": mono_margin(wet, background, 1990*48, 2440*48),
              "knocks": [mono_margin(tracks["knocks"], background, i, i+2880) for i in onsets]}
    return {
        "measurements": stats, "ffmpeg_input_measurements_only": True,
        "peak_unit": "dBFS per channel, dBTP aggregate from loudnorm", "floor_dbfs": -200,
        "mix_and_bypass_max_reconstruction_error_lsb": 0, "knock_onsets_48000": onsets,
        "knock_peak_samples_48000": strike_peaks, "spacing_samples": strike_peaks[1] - strike_peaks[0],
        "mono_300_4000hz_signal_over_bed_db": margin, "voice_on_knocks": False,
        "listening": "not_run", "game_runtime": "not_run", "output_license": "unknown",
    }


def main(check_only: bool) -> None:
    files = {name: STEMS/f"{name}.wav" for name in ("dialogue_dry", *MIX_STEMS, "mix")}
    files["mix_bypass"] = REVIEW / "mix_bypass.wav"
    files["as_supplied"] = SOURCE / "dialogue_as_supplied_48k.wav"
    source_hashes = json.loads((SOURCE/"inputs.json").read_text())["inputs"]
    for name in (VOICE, TAPS, AIR, SCORE):
        require(sha(ROOT/name) == source_hashes[name], f"Changed input {name}")
    recipe_path = SOURCE / "mix.json"
    if check_only:
        recipe = json.loads(recipe_path.read_text())
    else:
        dry = recorded(VOICE, LEAD_MS)
        wet = receiver(dry)
        match_db = round(meter(dry)["lufs"] - meter(wet)["lufs"], 3)
        wet *= gain(match_db)
        parts = {"knocks": recorded(TAPS, 0), "music": bed(SCORE), "environment": bed(AIR)}
        for name, trim in TRIMS.items():
            parts[name] *= gain(PRINT_DB + trim)
        support = parts["music"] + parts["environment"] + parts["knocks"]
        automation = voice_automation(dry * gain(PRINT_DB), wet * gain(PRINT_DB), support)
        parts["dialogue_wet"] = wet * gain(PRINT_DB) * automation
        bypass = dry * gain(PRINT_DB) * automation
        bypass_match = round(meter(parts["dialogue_wet"])["lufs"] - meter(bypass)["lufs"], 3)
        parts["dialogue_dry"] = bypass * gain(bypass_match)
        parts["as_supplied"] = dry
        recipe = {
            "attempt": 2, "parent_mix_sha256": json.loads((REVIEW/"level_check_01.json").read_text())["sha256"]["mix.wav"],
            "version": "GRAVEFARE/SC00/P15/v001", "scope": "offline review, event 0",
            "window_ms": [START_MS, END_MS], "sample_rate": RATE, "sample_count": SAMPLES,
            "voice": {"file": VOICE, "play_at_local_ms": LEAD_MS, "dual_mono": True,
                      "source": "dialogue_as_supplied_48k.wav contains only SRC, placement and channel duplication",
                      "dry": "receiver bypass, common fader, level matched",
                      "wet": "HP 95 Hz, LP 8100 Hz (2-pole), +1.2 dB at 630 Hz Q1.1",
                      "reflections_low_pass_hz": 4000, "reflections_ms_db_L_R": REFLECTIONS,
                      "wet_match_db": match_db, "bypass_match_db": bypass_match,
                      "gain_envelope": {"initial_db": 4.0, "taper_local_ms": [340, 500],
                                        "peak_guard_dbfs": VOICE_HEADROOM_DB,
                                        "minimum_filter_samples": 481, "filter_origin": 72,
                                        "moving_average_samples": 239,
                                        "min_db": db(float(automation.min()))}},
            "impacts": {"file": TAPS, "play_at_local_ms": 0, "dual_mono": True,
                        "extra_visor_cue": False},
            "resampling": "mono 44100 to 48000 via Kaiser beta 9 polyphase 160/147, unaltered speed",
            "beds": {"music": SCORE, "environment": AIR, "first_sample": START_MS*48,
                     "isolated_clip_edge_taper_samples": RAMP},
            "trim_db": TRIMS, "master_gain_db": PRINT_DB, "master_limiter": False,
            "sum": MIX_STEMS, "bypass": "substitute dialogue_dry for dialogue_wet, leave mix muted",
            "subtitle_sha256": sha(SUB),
        }
        pcm = {name: quantize(audio) for name, audio in parts.items()}
        pcm["mix"] = sum(pcm[name] for name in MIX_STEMS)
        pcm["mix_bypass"] = pcm["mix"] - pcm["dialogue_wet"] + pcm["dialogue_dry"]
        for name, path in files.items():
            save(path, pcm[name])
        write_json(recipe_path, recipe)
    require(sha(SUB) == recipe["subtitle_sha256"], "Subtitle changed")
    report = verify(files, recipe)
    path = REVIEW/"signals.json"
    if check_only:
        require(json.loads(path.read_text()) == report, "Printed bytes or measurements changed")
    else:
        write_json(path, report)
    mix = report["measurements"]["mix"]
    print(f"P15_MIX tracks={len(files)} frames={SAMPLES} LUFS={mix['meter']['lufs']} "
          f"dBTP={mix['meter']['dbtp']} SHA256={mix['sha256']} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check-only", action="store_true", help="verify existing documents and WAVs")
    main(parser.parse_args().check_only)

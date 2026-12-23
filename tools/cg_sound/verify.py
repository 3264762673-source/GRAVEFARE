#!/usr/bin/env python3
"""Read-only checks of the existing audio package. Use --record to save a local receipt."""
from __future__ import annotations

import argparse
import json
import os
import runpy
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import numpy as np
from scipy import signal

import audit
import mix
from audit import (RATE, REVIEW, ROOT, SAMPLES, SOURCE, STEMS, SUB, TAPS, VERSION,
                   VOICE, require, sha, table, write_json)


def inspect(manual: Path, audio_cli: Path, record: bool) -> None:
    mix.main(check_only=True)
    report = json.loads((REVIEW/"signals.json").read_text())
    evidence = json.loads((SOURCE/"inputs.json").read_text())
    for name, digest in evidence["tables"].items():
        require(sha(manual/"shots"/name) == digest, f"Table changed {name}")
    cues = table(manual/"shots/cues.csv")
    expected = [audit.check_cue(row) for row in cues]
    next(r for r in expected if r["cue_id"] == "field.taps")["check"] = "silent_tail_outside_window"
    actual = table(REVIEW/"cues.csv")
    require(len(actual) == len(expected) == 64 and
            all({k: str(v) for k, v in item.items()} == row for item, row in zip(expected, actual)),
            "Cue report is stale")
    require([r for r in actual if float(r["overrun_ms"] or 0)
             or float(r["hypothetical_plus_110_overrun_ms"] or 0)] == table(REVIEW/"duration_exceptions.csv"),
            "Duration exception report is stale")
    lookup = {row["cue_id"]: row for row in cues}
    timing = audit.analyse(lookup, table(manual/"shots/markers.csv"))
    require(timing == json.loads((REVIEW/"timing.json").read_text()), "Stale impact report")
    words = SUB.read_text(encoding="utf-8").splitlines()[2:]
    require(" ".join(words) == lookup["knockback"]["en"], "Subtitle does not match approved text")
    qc_file = manual/"qc/cg_qc.py"
    qc = runpy.run_path(str(qc_file))
    results = {}
    for name in ("mix", "mix_bypass"):
        path = VERSION / report["measurements"][name]["path"]
        stream_info = json.loads(subprocess.check_output([
            os.environ.get("FFPROBE", "ffprobe"), "-v", "error", "-show_entries",
            "stream=index,codec_type,codec_name,sample_rate,channels,bits_per_sample,time_base,duration_ts",
            "-of", "json", str(path)]))
        stream, = stream_info["streams"]
        require((stream["codec_name"], int(stream["sample_rate"]), stream["channels"],
                 stream["bits_per_sample"], stream["time_base"], stream["duration_ts"]) ==
                ("pcm_s24le", RATE, 2, 24, f"1/{RATE}", SAMPLES), f"Stream mismatch {name}")
        # The manual's audio and subtitle functions are used unchanged. This comparison
        # has an editorial frame budget only, there is no video stream under test.
        args = SimpleNamespace(media=path, kind="film", ffmpeg=mix.FFMPEG)
        checks = {"failures": [], "review": [], "subtitles": [], "audio": stream,
                  "timeline": {"start_s": 0, "reference_frames": 147, "fps": 30}}
        log = qc["decode"](args, stream, checks)
        qc["inspect_audio"](log, args, 147/30, checks)
        qc["subtitles"](SUB, 147/30, checks)
        require(not checks["failures"] and not checks["review"], f"Manual checks failed {checks}")
        checks["subtitle_cps"] = round(1000*len(" ".join(words))/checks["subtitles"][0]["end_ms"], 4)
        require(checks["subtitle_cps"] <= 17, "Subtitle is too fast")
        results[name] = checks
    # The installed analyser folds PCM24 to mono. Inspect native stereo above.
    path = STEMS/"mix.wav"
    plugin_check = json.loads(subprocess.check_output(
        [sys.executable, "-B", str(audio_cli), "analyze", str(path)]))
    require(plugin_check["sha256"] == sha(path) and plugin_check["ok"], "Mono analysis incomplete")
    band = signal.butter(3, [1000, 7600], btype="bandpass", fs=RATE, output="sos")
    def mono_band_rms(track: str) -> float:
        pcm = mix.decode(STEMS / f"{track}.wav")
        data = signal.sosfilt(band, pcm.mean(axis=1))[140*48:360*48]
        return float(np.sqrt(np.mean(data**2)))
    onset_margin = mix.db(mono_band_rms("dialogue_wet") / mono_band_rms("music"))
    samples, rate = audit.read_pcm(VOICE)
    vocal = np.array(samples, dtype=np.float64) / 32768.0
    width = rate//100
    rms = np.mean(vocal[:len(vocal)//width*width].reshape(-1, width)**2, axis=1)**.5
    strongest = int(np.argmax(rms))
    source_registry = json.loads((ROOT/"audio/field_takes/sources.json").read_text())
    ancestor = source_registry["wood"]
    require(sha(ROOT/ancestor["source"]) == ancestor["sha256"], "Ancestral recording changed")
    require(source_registry["reply"]["contacts"] == [2.58, 3.59], "Tap edit changed")
    # The delivery is an internal, existing-project edit. No acquisition record,
    # provider receipt, listening pass or runtime approval is being asserted.
    receipt = {
        "scope": "GRAVEFARE P15 v001 local WAV and SRT review only. No captured video or runtime.",
        "assets": {"CG-SOUND": {
            "status": "delivered", "final_path": path.relative_to(ROOT).as_posix(),
            "sha256": sha(path), "objective_check": {
                "ok": True, "manual_audio_and_srt": results,
                "manual_qc_sha256": sha(qc_file), "audio_cli_mono_check": plugin_check["analysis"],
                "first_220ms_mono_1000_7600hz_db_over_music": onset_margin,
                "loudest_voice_10ms_window_start_ms": timing["dialogue"]["play_in_ms"] + 10*strongest,
                "loudest_voice_10ms_rms_dbfs": mix.db(float(rms[strongest])),
            },
            "source": "existing project files, local print only", "recipe": "source/audio/mix.json",
            "input_sha256": {name: evidence["inputs"][name] for name in (TAPS, VOICE, audit.AIR, audit.SCORE)},
            "tap_ancestry": ancestor, "output_license": {"status": "unknown"},
            "listening_review": "not_run", "runtime_check": "not_run",
        }},
        "delivery_sha256": {file.relative_to(VERSION).as_posix(): sha(file) for file in sorted([
            *STEMS.glob("*.wav"), *SOURCE.glob("*.*"), SUB, REVIEW/"mix_bypass.wav",
            REVIEW.parent/"waveform.png", REVIEW/"cues.csv", REVIEW/"duration_exceptions.csv",
            REVIEW/"timing.json", REVIEW/"signals.json", REVIEW/"level_check_01.json",
        ])},
    }
    receipt_file = REVIEW / "local_print.json"
    if record:
        write_json(receipt_file, receipt)
    else:
        require(json.loads(receipt_file.read_text()) == receipt, "Local delivery evidence changed")
    print(f"P15_PRINT files={len(receipt['delivery_sha256'])} audio_checks={len(results)} "
          f"subtitle_cps={results['mix']['subtitle_cps']} mono_ok={plugin_check['ok']} failures=0")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manual", type=Path, default=ROOT / "docs/handoff/cg-1223")
    parser.add_argument("--audio-cli", type=Path, required=True)
    parser.add_argument("--record", action="store_true", help="write review/audio/local_print.json")
    options = parser.parse_args()
    inspect(options.manual, options.audio_cli, options.record)

#!/usr/bin/env python3
"""Print the uninterrupted 63.8 s prologue from the current event 0 bindings."""
from __future__ import annotations

from functools import lru_cache

import numpy as np
from scipy import ndimage, signal

from audit import RATE, ROOT, SAMPLES, STEMS, read_pcm, require
from event_zero import (AIR, COMMS, FRAMES, LENGTH, P15, PACK, SCORE, Event, captions,
                        dialogue, event_list, sources, vocal)
from mix import REFLECTIONS, SCALE, db, ffmpeg, gain, meter, receiver
from turnover import Package, SMP, convert, decode24, pcm24, read_args

# Absolute editorial faders in dB relative to each original file, before PCM quantisation.
# The P15 plateau is the existing print's post-gain level. There is no internal splice.
CURVES = {
    "music": [(0, -9.5), (9000, -10), (10960, -6), (11910, -10.5), (13400, -12),
              (16500, -11.5), (20220, -12.5), (25320, -16), (28200, -14),
              (29800, -12), (33400, -12), (34500, -14), (36600, -14),
              (38200, -11.5), (40000, -11.5), (41500, -14), (43710, -14),
              (44750, -10), (50100, -9), (51000, -5.25), (56000, -5.25),
              (56800, -9.5), (58600, -9.5), (61200, -8), (63800, -7)],
    "environment": [(0, 5), (3100, 7), (5560, 7), (11100, 6), (12500, 15),
                    (13400, 15), (14600, 6), (24200, 6), (51000, 4.25), (56000, 4.25),
                    (57000, 6), (60400, 6)],
    "radio": [(0, 9), (28400, 9), (30000, 9), (34200, 10), (36370, 12.5),
              (40200, 10), (42600, 10), (43600, 14), (44600, 14)],
    "pack": [(0, 2), (5100, 3), (8700, 4), (10960, 6), (12100, 6)],
    "weapon_release": [(11910, 0), (12020, -8), (12240, -22), (12600, -30)],
}
BEDS = {"music": (SCORE, 63800), "environment": (AIR, 60400),
        "radio": (COMMS, 44600), "pack": (PACK, 12100)}
VOICES = {"contact": 1.2, "command": 1.2, "hit": 1.2, "vitals": 3.5, "link": -1,
          "lost": -1.15, "call": .9, "flood": 1.8, "route": 1.2, "promise": -.5}
EFFECTS = ("weapons", "squad", "impacts", "breath", "armor", "boots", "mechanics", "knocks")
SUPPORT = (*BEDS, *EFFECTS)
SUM = (*SUPPORT, "dialogue_wet")
GUARD_DB = -2.35


def band_rms(block: np.ndarray, band: tuple[int, int] = (300, 4000)) -> float:
    mono = block.mean(axis=1)
    filtered = signal.sosfilt(signal.butter(3, band, btype="bandpass", fs=RATE, output="sos"), mono)
    return float(np.sqrt(np.mean(filtered**2)))


def margin(front: np.ndarray, back: np.ndarray, band: tuple[int, int] = (300, 4000)) -> float:
    return db(band_rms(front, band) / max(1.e-9, band_rms(back, band)))


def region(start: float, end: float) -> slice:
    return slice(round(start*SMP), round(end*SMP))


def decoded_bed(name: str) -> np.ndarray:
    path, duration = BEDS[name]
    raw = ffmpeg(["-v", "error", "-i", str(ROOT/path), "-map", "0:a:0",
                  "-ar", str(RATE), "-ac", "2", "-f", "f64le", "-"]).stdout
    data = np.frombuffer(raw, dtype="<f8").reshape(-1, 2)
    require(len(data) == duration*SMP, f"Changed length {path}")
    return data


def bed_activity() -> list[dict]:
    """Inspect the actual four continuous recordings before gain or any additional players."""
    report = []
    for name, (path, _) in BEDS.items():
        data = decoded_bed(name)
        levels = np.mean(data.reshape(-1, 480, 2)**2, axis=(1, 2))**.5
        active = np.flatnonzero(levels >= gain(-60))
        runs = np.split(active, np.flatnonzero(np.diff(active) > 10)+1)
        if name == "radio":
            require([10*r[0] for r in runs] == [28750, 34460, 36380, 40520, 43720],
                    "Recheck the baked receiver")
        for run in runs:
            start, end = int(run[0])*480, (int(run[-1])+1)*480
            peak = np.max(np.abs(data[start:end]), axis=1)
            report.append({"player_source": path, "stem": name, "start_ms": start//SMP,
                           "end_ms_exclusive": end//SMP,
                           "peak_ms": round((start+int(np.argmax(peak)))/SMP, 4),
                           "source_peak_dbfs": db(np.max(peak))})
    return report


def audio_bed(name: str) -> np.ndarray:
    data = decoded_bed(name)
    timing, levels = zip(*CURVES[name])
    fader = np.interp(np.arange(len(data))/SMP, timing, levels)
    layer = np.zeros((LENGTH, 2))
    layer[:len(data)] = data * np.power(10.0, fader[:, None]/20)
    return layer


@lru_cache(maxsize=32)
def fragment(path: str, speed: float) -> np.ndarray:
    samples, _ = read_pcm(path)
    data = convert(np.asarray(samples) / 32768.)
    if speed != 1:
        data = signal.resample_poly(data, 1000, round(speed*1000), axis=0, window=("kaiser", 9.0))
    return data


def add_events(layer: np.ndarray, events: list[Event], report: list[dict]) -> None:
    """Follow player capacity. Release a stolen weapon tail before the next shot."""
    for i, event in enumerate(events):
        start = event.index
        take = fragment(event.path, event.pitch)
        x = take * (gain(event.trim_db) * np.sqrt([1-event.pan, 1+event.pan]))
        capacity = {"Shots": 3, "Volley": 4}.get(event.player)
        next_ones = [e for e in events[i+1:] if e.player == event.player]
        cut = 0
        if capacity and len(next_ones) >= capacity:
            available = next_ones[capacity-1].index - start
            if available < len(x):
                cut = len(x) - available
                x = x[:available]
                x[-144:] *= np.cos(np.linspace(0, np.pi/2, 144))[:, None]**2
        end = start+len(x)
        require(0 <= start < end <= LENGTH, f"Clip overrun {event}")
        layer[start:end] += x
        peak = np.max(np.abs(x), axis=1)
        report.append({
            "player": event.player, "stem": event.stem, "path": event.path,
            "trigger_ms": event.at_ms, "sample_in": start, "sample_out_exclusive": end,
            "onset_2pct_ms": round((start+int(np.flatnonzero(peak >= .02*peak.max())[0]))/SMP, 4),
            "strongest_sample_ms": round((start+int(np.argmax(peak)))/SMP, 4),
            "trim_db": event.trim_db, "pitch": event.pitch, "pan": event.pan,
            "lane": "" if event.lane < 0 else event.lane, "stolen_tail_samples": cut,
        })


def support(events: list[Event], report: list[dict]) -> dict[str, np.ndarray]:
    parts = {}
    for name in SUPPORT:
        layer = audio_bed(name) if name in BEDS else np.zeros((LENGTH, 2))
        add_events(layer, [e for e in events if e.stem == name], report)
        if name in ("weapons", "squad"):
            start, end = 11910*SMP, 14000*SMP
            times, levels = zip(*CURVES["weapon_release"])
            decay = np.interp(np.arange(start, end)/SMP, times, levels)
            layer[start:end] *= np.power(10.0, decay[:, None]/20)
        # Keep the entire film clock. Taper only the two external edit boundaries.
        layer[:96] *= np.sin(np.linspace(0, np.pi/2, 96))[:, None]**2
        layer[-96:] *= np.cos(np.linspace(0, np.pi/2, 96))[:, None]**2
        parts[name] = pcm24(layer)
    require(np.array_equal(parts["knocks"][P15], decode24(STEMS/"knocks.wav", SAMPLES)),
            "Reply source mismatch")
    require(not np.any(parts["knocks"][:P15.start]) and not np.any(parts["knocks"][P15.stop:]),
            "Replay outside P15")
    return parts


def matched_pair(dry: np.ndarray, bed: np.ndarray, name: str) -> tuple[np.ndarray, np.ndarray, dict]:
    # Causal receiver. Allow 42 ms for filter decay, preserving the following air.
    dry = np.pad(dry, ((0, 42*SMP), (0, 0)))
    if name in ("link", "lost"):
        # Retain the direct report, with no second radio path or reflection.
        wet = dry.copy()
    else:
        wet = receiver(dry)
    match_db = db(np.std(dry)/np.std(wet))
    dry *= gain(VOICES[name])
    wet *= gain(VOICES[name]+match_db)
    ceiling = gain(GUARD_DB)
    require(np.max(np.abs(bed)) < ceiling, f"Supporting track overload under {name}")
    fader = np.ones(len(dry))
    for path in (dry, wet):
        limit = (ceiling-np.sign(path)*bed) / np.maximum(np.abs(path), 1e-10)
        fader = np.minimum(fader, limit.min(axis=1))
    fader = ndimage.minimum_filter1d(fader, 481, mode="nearest", origin=72)
    fader = ndimage.uniform_filter1d(fader, 239, mode="nearest")[:, None]
    return pcm24(dry*fader), pcm24(wet*fader), {
        "gain_db": VOICES[name], "wet_match_db": match_db,
        "common_guard_min_db": db(float(np.min(fader))),
        "receiver": "direct" if name in ("link", "lost") else "helmet",
    }


def build(lines: list[dict[str, str]]) -> tuple[dict[str, np.ndarray], list[dict], list[dict], dict]:
    reports, timings, settings = [], [], {}
    parts = support(event_list(lines), reports)
    common = sum(parts.values())
    dry = np.zeros_like(common)
    wet = np.zeros_like(common)
    supplied = np.zeros_like(common)
    for row in lines:
        key = row["cue_id"]
        original, timing = vocal(row)
        start = timing["sample_in_48000"]
        end = timing["sample_out_48000_exclusive"]
        supplied[start:end] = pcm24(original)
        if key == "knockback":
            dry[P15] = decode24(STEMS/"dialogue_dry.wav", SAMPLES)
            wet[P15] = decode24(STEMS/"dialogue_wet.wav", SAMPLES)
            settings[key] = {"direct_reference": "SC00/P15/v001/source/audio/mix.json"}
        else:
            block = slice(start, end+42*SMP)
            require(block.stop <= int(row["out_ms"])*SMP, f"Tail overrun {key}")
            dry[block], wet[block], settings[key] = matched_pair(original, common[block]/SCALE, key)
        voice_start = 17870*SMP if key == "vitals" else start
        span = slice(voice_start, end)
        timing["mono_voice_over_others_db"] = margin(wet[span], common[span])
        timing["output_tail_ms"] = round((start+1+int(np.flatnonzero(
            np.any(wet[start:int(row["out_ms"])*SMP], axis=1))[-1]))/SMP, 4)
        timings.append(timing)
    parts.update(dialogue_dry=dry, dialogue_wet=wet, as_supplied=supplied,
                 mix=common+wet, mix_bypass=common+dry)
    return parts, reports, timings, settings


def signal_proof(parts: dict[str, np.ndarray], events: list[dict], timings: list[dict]) -> dict:
    require(np.array_equal(sum(parts[k] for k in SUM), parts["mix"]), "Wet sum")
    require(np.array_equal(parts["mix"] - parts["dialogue_wet"] + parts["dialogue_dry"],
                           parts["mix_bypass"]), "Bypass sum")
    for name in ("mix", "music", "environment", "dialogue_dry", "dialogue_wet", "knocks"):
        old = decode24(STEMS/f"{name}.wav", SAMPLES)
        trim = 384 if name in ("music", "environment", "mix") else 0
        require(np.array_equal(parts[name][P15][trim:SAMPLES-trim], old[trim:SAMPLES-trim]),
                f"P15 continuity error in {name}")
    taps = parts["knocks"][:, 0]
    peaks = np.max(np.abs(taps.reshape(-1, 480)), axis=1)
    hits = np.flatnonzero(peaks >= .02*np.max(peaks))
    anchors = [int(g[0])*10 for g in np.split(hits, np.flatnonzero(np.diff(hits) > 1)+1)]
    strongest = [t*SMP+int(np.argmax(np.abs(taps[region(t, t+100)]))) for t in anchors]
    require(anchors == [53680, 54690] and strongest[1]-strongest[0] == 48480,
            "Incorrect response")
    require(not np.any(parts["dialogue_wet"][region(53680, 56000)]), "Speech under taps")
    for track in ("dialogue_wet", "dialogue_dry", "as_supplied"):
        require(not np.any(parts[track][:110*SMP]) and not np.any(parts[track][region(20240, 29510)]),
                f"Incorrect start or wait in {track}")
    require(len([e for e in events if e["player"] == "Shots"]) == 33
            and len([e for e in events if e["player"] == "Volley"]) == 58
            and len([e for e in events if e["player"] == "Boots"]) == 11,
            "Recheck weapon or running cadence")
    zones = [("Blade", "impacts", 11910, 12250), ("Fall", "environment", 12780, 13250),
             ("Wake", "breath", 13800, 14500), ("Press A", "radio", 28740, 28880),
             ("Release A", "radio", 34460, 34520), ("Press B", "radio", 36370, 36510),
             ("Release B", "radio", 40520, 40580), ("Incoming", "radio", 43710, 43850),
             ("Civilian channel", "radio", 44100, 44210),
             ("Tap 1", "knocks", 53680, 53740), ("Tap 2", "knocks", 54690, 54750)]
    margins = {}
    for label, name, a, b in zones:
        span = region(a, b)
        target = parts[name][span]
        other = parts["mix"][span]-target
        margins[label] = {"window_ms": [a, b], "stem": name, "db_over_other": margin(target, other)}
    require(min(m["db_over_other"] for m in margins.values()) > 0, "Check action balance")
    mix = parts["mix"]/SCALE
    mono = np.repeat(mix.mean(axis=1)[:, None], 2, axis=1)
    score = parts["music"]/SCALE
    energy = [db(float(np.std(score[i:i+12000]))) for i in range(0, LENGTH-12000+1, 12000)]
    require(min(energy) > -75, "Internal music drop")
    early = region(51240, 51460)
    return {
        "timing": {"taps_ms": anchors, "absolute_peaks_samples": strongest, "spacing_samples": 48480,
                   "new_visor_transient": False,
                   "vitals_file_end_to_finn_failure_ms": 25320-timings[3]["file_end_ms"],
                   "voice_file_to_first_tap_ms": round(53680-timings[8]["file_end_ms"], 6),
                   "last_wet_sample_to_cut_ms": round(63800-timings[-1]["output_tail_ms"], 6)},
        "p15": {"dialogue_and_knocks_max_error_lsb": 0,
                "music_environment_mix_max_error_lsb_excluding_isolated_8ms_tapers": 0},
        "minimum_full_250ms_score_rms_dbfs": min(energy),
        "mono": {"meter_equal_L_R_average_copied_to_both": meter(mono),
                 "correlation_lr": round(float(np.corrcoef(mix.T)[0, 1]), 7),
                 "300_4000_hz_rms_ratios_db": margins,
                 "minimum_voice_over_others_300_4000_hz_db": min(t["mono_voice_over_others_db"] for t in timings),
                 "still_over_music_1000_7600_hz_db": margin(parts["dialogue_wet"][early],
                                                               parts["music"][early], (1000, 7600)),
                 "scope": "File-domain (L+R)/2 analysis. No audibility or device conclusion."},
    }



def main() -> None:
    from audit import sha
    from score_map import FONT, graphic
    package = Package(read_args(__doc__), "SC00", "Prologue", FRAMES)
    archive = sources(package)
    package.inputs[FONT.relative_to(ROOT).as_posix()] = sha(FONT)
    lines = dialogue(package)
    subtitles, reading = captions(lines)
    parts, events, timings, settings = build(lines)
    proof = signal_proof(parts, events, timings)
    package.put(package.sub, subtitles)
    package.csv("source/audio/events.csv", sorted(events, key=lambda row: row["sample_in"]))
    package.csv("review/audio/bed_activity.csv", bed_activity())
    package.csv("review/audio/line_timing.csv", timings)
    package.csv("review/audio/caption_timing.csv", reading)
    package.document("source/audio/archive.json", archive)
    package.document("source/audio/mix.json", {
        "sequence": 0, "scope": "Continuous unpaused editorial reconstruction from project bindings",
        "absolute_clock": "Milliseconds from event 0, 48 samples per millisecond, out exclusive",
        "format": "48 kHz stereo PCM24, signed integer nearest rounding, no master limiter",
        "timeline_frames": FRAMES, "samples_per_channel": LENGTH,
        "sum_once": list(SUM), "bypass": "Replace dialogue_wet with dialogue_dry. Mute both mixes.",
        "raw_backup": "source/audio/dialogue_as_supplied_48k.wav contains only SRC, clock placement and duplication.",
        "source_speed": "Unchanged mono 44100 via Kaiser beta 9 polyphase 160/147. No pitch change on voices.",
        "one_shots": "events.csv lists physical trigger crossings, original source, trim, pitch and pan.",
        "pan_law": "Per-channel square root of 1 minus pan on L and 1 plus pan on R.",
        "pitch": "Project SFX pitch via Kaiser beta 9 polyphase 1000 over rounded pitch times 1000.",
        "capacity": "Shots 3, Volley 4. Stolen tails close over 144 samples using a squared cosine.",
        "volley": "First cycle pulse only. Silent preparation consumes clock zero. No duplicate tracer sounds.",
        "layers": {name: {"path": path, "play_ms": 0, "source_in_ms": 0, "end_ms": end,
                           "fader_ms_db": CURVES[name]} for name, (path, end) in BEDS.items()},
        "faders": "Interpolate linearly in dB between knots and hold end values.",
        "weapons_and_squad_release_ms_db": CURVES["weapon_release"],
        "external_edge_tapers_samples": 96,
        "p15": "Reuse existing printed dry and wet at 51.100. Full beds continue through both isolated shot tapers.",
        "receiver": {"band_hz_2pole": [95, 8100], "resonance_hz_q_db": [630, 1.1, 1.2],
                     "reflection_lowpass_hz": 4000, "reflection_ms_db_L_R": REFLECTIONS,
                     "filter_tail_ms": 42, "common_voice_guard_dbfs": GUARD_DB,
                     "minimum_filter_samples_origin": [481, 72], "smoothing_samples": 239,
                     "match": "RMS before the common gain guard. P15 retains its original A/B matching."},
        "dialogue": settings,
        "activity": "Source RMS at least -50 dBFS in full 10 ms windows. Join gaps up to 50 ms.",
        "bed_activity": "Decoded, untrimmed layer RMS at least -60 dBFS, 10 ms windows joined across gaps up to 90 ms.",
        "radio": "ShoreComms contains both PTT pairs and the incoming key. Rail/Radio and Rail/Reply are separate players.",
        "radio_visual_cue_ms": 43660, "radio_baked_edit_ms": 43710, "radio_first_active_window_ms": 43720,
        "caption_name": "The visual identity changes at 45.700. The second English sentence starts at 45.833 for reading time.",
        "timing_limits": "Acoustic windows and peaks are not phonetic or inhalation labels.",
        "review": [
            "Controller triggers, screen prompts, transients and source maxima are different clocks.",
            "The score is the complete game edit. Retain the original onset of every bed.",
            "ShoreAir includes a second impact at 12.780. No new impact or extra radio timeout.",
            "No continuous surf or radio hiss is bound to this edit. Check the quiet waits by ear.",
            "No unbound pickup, generated sound, gameplay bus capture, frame handles or UI.",
            "Review Still and the wood-to-metal impression on a phone and headphones.",
        ],
    })
    extras = {"as_supplied": "source/audio/dialogue_as_supplied_48k.wav",
              "mix_bypass": "review/audio/mix_bypass.wav"}
    for name, block in parts.items():
        package.wav(extras.get(name, f"master/stems/{name}.wav"), block)
        print(f"Decoded {name}", flush=True)
    result = package.measurements
    first = result["master/stems/mix.wav"]["meter"]
    other = result["review/audio/mix_bypass.wav"]["meter"]
    require(abs(first["lufs"]-other["lufs"]) <= .1, "Check level match")
    package.put("review/audio/waveform.png", graphic(parts, timings, first))
    package.finish(proof, ["master/stems/mix.wav", "review/audio/mix_bypass.wav"])


if __name__ == "__main__":
    main()

"""Check the shipped mail-run score, then match the live game's mixer to the files.

--sources checks the source and import contracts, dynamics and phone fold.
--repeat also prints all samples again in an empty scratch directory.
Pass a mail_mix.gd mix=on directory for the four independent engine taps.
"""

import argparse
import json
from pathlib import Path
import re
import sys
import tempfile

import numpy as np
import pyloudnorm as pyln
from scipy import signal
from scipy.io import wavfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.seven.mail_score import (  # noqa: E402
    INSTALL, TITLES, RATE, contact_samples, pit, render, story,
)

PRIOR = [0, 5, 7, 21, 20, 7, 23, 9, 12, 22, 9, 24]
BUSES = ("Master", "Voice", "Music", "SFX")
SFX = 10 ** (-10.5 / 20)
PHRASES = ("shell", "glass")
TAPS = {family + str(n): family + "_code" for family in PHRASES for n in (1, 2, 3)}


def check(condition, message):
    if not condition:
        raise ValueError(message)


def contacts():
    """Read the scene's actual animation markers and resources."""
    text = (INSTALL.parent / "FieldScore.tscn").read_text()
    resources = dict(re.findall(
        r'path="res://audio/field_score/mail/(\w+\.\w+)" id="(\w+)"', text
    ))
    check(len(resources) == 29, "mail resources")
    for index, title in TITLES.items():
        token = resources[title + ".ogg"]
        check(f'{index}: ExtResource("{token}")' in text, title)
    check('volume_db = -10.5\nplayback_type = 1\nbus = &"SFX"' in text, "dry player")
    result = {}
    for key, cells in re.findall(r'^&"(\w+)": \[(.*)\]', text, re.M):
        result[key] = []
        pending = []
        for when, name in re.findall(r'\[([\d.]+), (?:ExtResource\("fx_(\w+)"\)|null)\]', cells):
            if name:
                check(not pending, "interrupted phrase " + key)
                check(resources.get(name + ".wav") == "fx_" + name, "contact " + name)
                if name.endswith("_code"):
                    family = name.removesuffix("_code")
                    pending = [family + "2", family + "3"]
                    name = family + "1"
            else:
                check(pending, "orphan marker " + key)
                name = pending.pop(0)
            result[key].append((float(when), name))
        check(not pending, "missing phrase markers " + key)
    check(sum(map(len, result.values())) == 23, "contact count")
    check(result["code"][-3:] == [(2.66, "shell1"), (2.90, "shell2"), (3.2, "shell3")],
          "Registry code")
    check(result["answerme"] == [(2.62, "glass1"), (2.86, "glass2"), (3.16, "glass3")],
          "Dawn answer")
    return result


def events(lines, score):
    for row in lines:
        for local, name in score.get(row.key, []):
            check(0.12 < local < row.length - 0.22, f"{name} outside manual window")
            yield row.start + local, name, row.key


def band(x):
    """Conservative mono monitoring band, not a model of any particular phone."""
    mono = x.mean(axis=1) if x.ndim == 2 else x
    return pit.highpass(pit.lowpass(mono, 4500), 220)


def gain(x):
    return float(pit.db(np.std(x)))


def fit(x, length):
    check(abs(len(x) - length) <= 256, "wrong score length")
    return np.pad(x[:length], ((0, max(0, length - len(x))), (0, 0)))


def samples():
    clips = {}
    for path in sorted(INSTALL.glob("*.wav")):
        rate, data = wavfile.read(path)
        check(rate == RATE and data.ndim == 1 and data.dtype == np.int16, path)
        sample = data.astype(float) / 32768
        check(-14 < pit.true_peak(sample) < -2.8, path.name + " true peak")
        check(np.max(abs(sample[:300])) > 0.035 and abs(sample[-1]) < 0.0001,
              path.name + " envelope")
        check("edit/loop_mode=0" in Path(str(path) + ".import").read_text(), path.name)
        clips[path.stem] = sample
    check(len(clips) == 17, "17 mono streams")
    originals = dict(contact_samples())
    for family in PHRASES:
        # Use the original individual waveforms to check both the contents
        # and timing of the baked phrase, including the gaps between taps.
        phrase = clips.pop(family + "_code")
        end = 0
        for n, at in enumerate((0, 0.24, 0.54), 1):
            name = family + str(n)
            sample = originals[name].astype(float) / 32768
            pos = round(at * RATE)
            check(end <= pos and not phrase[end:pos].any(), name + " silence")
            end = pos + len(sample)
            clips[name] = phrase[pos:end]
            check(np.array_equal(sample, clips[name]), name + " unchanged PCM")
        check(end == len(phrase), family + " tail")

        def decay(name):
            x = band(clips[family + str(name)])
            return np.searchsorted(np.cumsum(x*x), np.sum(x*x) * 0.95) / RATE
        short = max(decay(1), decay(2))
        long = decay(3)
        print(f"{family} mono T95 short {1000*short:.1f} long {1000*long:.1f} ms")
        check(long > short * 2.0, family + " choked / ringing contrast")
    return clips


def sources():
    dry = samples()
    timings = contacts()
    files = [p for p in INSTALL.iterdir() if p.suffix in (".ogg", ".wav")]
    size = sum(p.stat().st_size for p in files)
    check(size < 4_000_000 and len(files) == 29, "mail budget")
    elapsed = 0
    loss = 0
    seen = set()
    for (index, lines), previous in zip(story().items(), PRIOR, strict=True):
        p = pit.Pit(index, lines)
        path = INSTALL / (TITLES[index] + ".ogg")
        check("loop=false" in Path(str(path) + ".import").read_text(), path.name)
        music = fit(pit.decode(path).astype(float), len(p.mix))
        level = pit.METER.integrated_loudness(music)
        peak = pit.true_peak(music)
        retention = np.std(music.mean(axis=1)) / np.std(music)
        check(-19.15 < level < -17.9 and peak < -1.5 and retention > 0.88, path.name)
        check(np.max(abs(music[-64:])) < 0.00025, path.name + " tail")
        device = signal.resample_poly(music, 441, 320, axis=0) * 10 ** (-8.0 / 20)
        check(np.max(abs(np.diff(device, axis=0))) < 0.05, path.name + " abrupt step")
        old = pit.decode(INSTALL.parent / (pit.TITLE[previous] + ".ogg"))
        loss += max(0, p.length - len(old) / RATE)
        elapsed += p.length
        # Leave the actual pitch and faders alone. The current Dialogue node
        # runs at -1 dB. Pit stores the older -0.5 dB vocal trim.
        voices = p.voices * 10 ** (-0.5 / 20)
        fx = np.zeros_like(p.rail)
        end = 0
        for seconds, name, key in events(lines, timings):
            check(seconds > end, "same voice overlaps " + key)
            end = seconds + len(dry[name]) / RATE
            seen.add(name)
            pit.place(fx, seconds, dry[name][:, None] * SFX)
        bed = music * pit.MUSIC_GAIN
        guide = voices + bed + p.rail + fx
        peak_sum = pit.true_peak(guide)
        lead = []
        for row in lines:
            a = round(row.voice_at() * RATE)
            b = round((row.start + row.length) * RATE)
            voice = band(voices[a:b])
            covered = np.flatnonzero(abs(voice) > 0.001)[-1] + 1
            lead.append(gain(voice[:covered]) - gain(band((bed + fx)[a:b])[:covered]))
        print(f"{index} {p.length:4.1f}s {level:.2f} LUFS {peak:.2f} dBTP "
              f"fold {retention:.3f} guide {peak_sum:.2f} dBTP "
              f"mono voice {min(lead):+.2f} dB", flush=True)
        check(peak_sum < -0.1 and min(lead) > 8, path.name + " guide")
        if index in (42, 53):
            # Test the actual gap between phrases where the code should read.
            start = round((2.66 if index == 42 else 7.22) * RATE)
            span = slice(start, start + round(0.84 * RATE))
            check(np.max(abs(voices[span])) < 0.005, "knocks overlap speech")
            check(gain(band(fx[span])) > gain(band(bed[span])) + 10, "knocks masked")
    check(seen == set(dry), "unused or missing samples")
    print(f"MAIL_SOURCE_RESULT cues=12 lines=32 taps=23 seconds={elapsed:.1f} "
          f"bytes={size} formerly_unscored={loss:.2f}s failures=0")


def repeat():
    work = ROOT / "tmp/seven/shift48/radio/composer"
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=work) as tmp:
        render(Path(tmp))
        files = sorted(Path(tmp).iterdir())
        check(len(files) == 29, "printed file count")
        for file in files:
            check(file.read_bytes() == (INSTALL / file.name).read_bytes(), file.name)
    print(f"MAIL_REPRINT_RESULT identical={len(files)} failures=0")


def match(audio, ref, at, radius=0.35):
    """Signed gain and shape at the strongest local match, all at 32 kHz."""
    samples_in_use = np.flatnonzero(abs(ref) > 0.002)
    check(len(samples_in_use), "empty reference")
    a, b = int(samples_in_use[0]), int(samples_in_use[-1]) + 1
    take = ref[a:b]
    start = max(0, round((at - radius) * RATE) + a)
    end = min(len(audio), round((at + radius) * RATE) + b)
    check(end - start >= len(take), "missing or truncated take")
    search = audio[start:end].astype(float)
    energy = np.r_[0, np.cumsum(search ** 2)]
    norms = np.sqrt(np.maximum(1e-20, energy[len(take):] - energy[:-len(take)]))
    dots = signal.correlate(search, take, mode="valid", method="fft")
    lag = int(np.argmax(dots / norms))
    excerpt = audio[start+lag:start+lag+len(take)]
    numerator = np.dot(excerpt, take)
    slope = numerator / np.dot(take, take)
    shape = numerator / max(1e-12, np.linalg.norm(take) * np.linalg.norm(excerpt))
    return dict(distance_ms=round(1000 * ((start + lag - a) / RATE - at), 2),
                gain=round(float(slope), 4), shape=round(float(shape), 4))


def voice_ref(key):
    return pit.load_sample(ROOT / "audio/rail_english" / (key + ".wav"))[:, 0]


def voice_edges(audio, ref, at):
    """A high whole-line score can hide a clipped consonant or missing tail."""
    active = np.flatnonzero(abs(ref) > 0.003)
    start, end = int(active[0]), int(active[-1]) + 1
    result = {}
    for name, a, b in (("head", start, start + RATE // 5), ("tail", end - RATE // 10, end)):
        result[name] = match(audio, ref[a:b], at + a / RATE, 0.002)
    return result


def gaps(positions, family):
    return 1000 * np.diff([positions[family + str(i)] for i in range(1, 4)])


def on_time(measured):
    return np.max(np.abs(measured - [240, 300])) <= 1


def controls():
    dry = samples()
    for ref in (voice_ref("answerme"), dry["glass3"]):
        audio = np.zeros(len(ref) + RATE)
        pit.place(audio, 0.546, ref * 0.71)
        good = match(audio, ref, 0.5)
        check(good["shape"] > 0.99 and abs(good["distance_ms"] - 46) < 0.1, "alignment")
        check(match(np.zeros_like(audio), ref, 0.5)["gain"] == 0.0, "missed mute")
        flip = np.column_stack((audio, -audio)).mean(axis=1)
        check(match(flip, ref, 0.5)["shape"] == 0.0, "missed cancellation")
        check(match(audio * 0.01, ref, 0.5)["gain"] < 0.01, "missed low gain")
    voice = voice_ref("answerme")
    active = np.flatnonzero(abs(voice) > 0.003)
    for side, a, b in (("head", active[0], active[0] + RATE // 5),
                       ("tail", active[-1] - RATE // 10, active[-1] + 1)):
        cut = voice.copy()
        cut[max(0, a-120):b+120] = 0.0
        check(voice_edges(cut, voice, 0)[side]["gain"] < 0.1, side)
    for family in PHRASES:
        # A perfect match to each separate strike can still play the code
        # out of time. Detect a one-frame slip even under resampling.
        for slip in (0.0, 1 / 60):
            nominal = [0.2, 0.44, 0.74]
            audio = np.zeros(2 * RATE)
            for i, at in enumerate(nominal, 1):
                pit.place(audio, at + (slip if i == 2 else 0), dry[family + str(i)])
            audio = signal.resample_poly(signal.resample_poly(audio, 441, 320), 320, 441)
            found = {}
            for i, at in enumerate(nominal, 1):
                name = family + str(i)
                hit = match(audio, dry[name], at, radius=0.17)
                found[name] = at + hit["distance_ms"] / 1000
            check(on_time(gaps(found, family)) == (slip == 0), family + " rhythm detector")
    print("MAIL_CONTROLS_RESULT checks=14 failures=0")


def live(folder):
    result = json.loads((folder / "result.json").read_text())
    data = result["data"]
    check(result["ok"] and not data["failures"], "mail_mix.gd did not pass")
    check([s["order"] for s in data["sections"]] == list(TITLES), "section order")
    check(data["sources"] == ["res://audio/field_score/mail/" + name + ".ogg"
                              for name in TITLES.values()], "playing score files")
    taps = contacts()
    dry = samples()
    book = story()
    rate = data["rate"]
    meter = pyln.Meter(rate)
    captured = {}
    for bus in BUSES:
        src = np.memmap(folder / (bus + ".f32"), dtype="<f4", mode="r").reshape(-1, 2)
        check(len(src) == data["frames"][bus], f"truncated {bus} tap")
        captured[bus] = src
    matched = {"Master": {}, "Voice": {}, "SFX": {}, "Music": {}}
    rows, errors = [], []
    previous_end = dict.fromkeys(BUSES, 0)
    for part in data["sections"]:
        index = part["order"]
        lines = book[index]
        actions = [t for t in data["contacts"] if t["order"] == index]
        # Dummy and the picture can advance at slightly different rates.
        # Compare to the audio frame at each recorded camera marker. Never
        # stretch a recording or infer onset anchors from the matched waves.
        film_times = [0.] + [t["clock"] for t in actions] + [part["clock"]]
        sample_indices = [part["offset"]["SFX"]] + [
            t["frame"] for t in actions
        ] + [part["end"]["SFX"]]
        check(np.all(np.diff(sample_indices) > 0), "non-monotone contact markers")
        recording_times = (np.array(sample_indices) - sample_indices[0]) / rate

        def expected(clock):
            return float(np.interp(clock, film_times, recording_times))

        check(part["voices"] == ["res://audio/rail_english/" + line.key + ".wav"
                                 for line in lines], "voice order")
        mono = {}
        preroll = {}
        levels = {}
        for bus in BUSES:
            span = slice(part["offset"][bus], part["end"][bus])
            source = captured[bus][span]
            check(np.isfinite(source).all(), bus + " nonfinite capture")
            clip = source * 10 ** (data["gain"][bus] / 20)
            levels[bus] = float(meter.integrated_loudness(clip))
            # _record() drains one block before setting the first picture
            # marker. Include unassigned samples, never the preceding scene.
            head = max(previous_end[bus], span.start - rate // 5)
            previous_end[bus] = span.stop
            preroll[bus] = (span.start - head) / rate
            search = captured[bus][head:span.stop].mean(axis=1) * 10 ** (data["gain"][bus] / 20)
            mono[bus] = signal.resample_poly(search.astype(float), RATE, rate)
            if bus == "Master":
                peak = float(pit.true_peak(clip))
            if bus == "Music":
                step = float(np.max(abs(np.diff(source, axis=0))))
                retained = float(np.std(clip.mean(axis=1)) / np.std(clip))
        lead = levels["Voice"] - levels["Music"]
        if peak >= -1.0 or lead < 8 or retained < 0.85 or step > 0.05:
            errors.append((index, "mixer", peak, lead, retained, step))
        for row in lines:
            ref = voice_ref(row.key)
            for bus, threshold in (("Voice", 0.8), ("Master", 0.65)):
                hit = match(mono[bus], ref, preroll[bus] + expected(row.voice_at()))
                matched[bus][row.key] = hit
                if hit["shape"] < threshold or hit["gain"] < 0.2 or abs(hit["distance_ms"]) > 250:
                    errors.append((index, row.key, bus, hit))
                if bus == "Voice":
                    stamp = preroll[bus] + expected(row.voice_at()) + hit["distance_ms"] / 1000
                    for edge, piece in voice_edges(mono[bus], ref, stamp).items():
                        hit[edge] = piece
                        if piece["shape"] < 0.65 or piece["gain"] < 0.2:
                            errors.append((index, row.key, edge, piece))
        # Check the played music twice rather than relying on which file the
        # player points at. A long mobile frame can legitimately cause a seek.
        score = pit.decode(INSTALL / (TITLES[index] + ".ogg")).mean(axis=1)
        for fraction in (0.12, 0.77):
            a = round(fraction * len(score))
            ref = score[a:a + RATE // 2]
            hit = match(mono["Music"], ref, preroll["Music"] + expected(a / RATE))
            matched["Music"][f"{index}@{fraction}"] = hit
            if hit["shape"] < 0.55 or hit["gain"] < 0.09:
                errors.append((index, "score", hit))
        times = {"SFX": {}, "Master": {}}
        for take, (at, name, line) in zip(actions, events(lines, taps), strict=True):
            clip = TAPS.get(name, name) + ".wav"
            check(take["clip"] == clip and take["key"] == line, "wrong event " + name)
            check(-0.001 < take["clock"] - at < 0.078, "late request " + name)
            stamp = (take["frame"] - part["offset"]["SFX"]) / rate
            hit = match(mono["SFX"], dry[name], preroll["SFX"] + stamp, radius=0.17)
            matched["SFX"][str(index) + "_" + name] = hit
            times["SFX"][name] = stamp + hit["distance_ms"] / 1000
            if hit["shape"] < 0.40 or hit["gain"] < 0.10 or abs(hit["distance_ms"]) > 145:
                errors.append((index, name, "dry", hit))
            if name in TAPS:
                master = match(mono["Master"], dry[name], preroll["Master"] + stamp, radius=0.17)
                matched["Master"][name] = master
                times["Master"][name] = stamp + master["distance_ms"] / 1000
                if master["shape"] < 0.45 or master["gain"] < 0.10:
                    errors.append((index, name, "master", master))
        rows.append(dict(order=index, peak=round(peak, 3), lead=round(lead, 3),
                         fold=round(retained, 4), step=round(step, 5),
                         drift_ms=round(1000 * part["max_delta"], 2)))
        if index in (42, 53):
            family = "shell" if index == 42 else "glass"
            rows[-1]["knock_ms"] = {}
            for bus, positions in times.items():
                measured = gaps(positions, family)
                if not on_time(measured):
                    errors.append((index, bus, "rhythm", measured.tolist()))
                rows[-1]["knock_ms"][bus] = measured.round(2).tolist()
                print(f"{family} {bus} recorded intervals {measured.round(2)} ms")
        print(f"{index} {peak:.2f} dBTP lead {lead:+.2f} LU fold {retained:.3f} "
              f"step {step:.4f} cursor {part['max_delta'] * 1000:.1f} ms", flush=True)
    check([len(matched[k]) for k in BUSES] == [38, 32, 24, 23], "incomplete matching")
    for bus, matches in matched.items():
        print(bus, "lowest shape / gain", min(x["shape"] for x in matches.values()),
              min(x["gain"] for x in matches.values()), "max |ms|",
              max(abs(x["distance_ms"]) for x in matches.values()))
    for msg in errors:
        print("FAIL", msg)
    print(f"MAIL_CAPTURE_RESULT cues=12 lines=32 contacts=23 matches=117 failures={len(errors)}")
    return dict(meters=rows, matches=matched, failures=errors)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", action="store_true")
    parser.add_argument("--repeat", action="store_true")
    parser.add_argument("--controls", action="store_true")
    parser.add_argument("recording", type=Path, nargs="?")
    parser.add_argument("--report", type=Path, help="new JSON path for live evidence")
    args = parser.parse_args()
    if not any((args.sources, args.repeat, args.controls, args.recording)):
        parser.error("choose --sources, --controls, --repeat or a recording")
    if args.sources:
        sources()
    if args.repeat:
        repeat()
    if args.controls:
        controls()
    if args.recording:
        report = live(args.recording)
        if args.report:
            with args.report.open("x") as out:
                json.dump(report, out, indent=2)
                out.write("\n")
        raise SystemExit(bool(report["failures"]))

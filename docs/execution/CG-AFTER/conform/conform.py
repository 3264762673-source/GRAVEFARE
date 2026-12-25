#!/usr/bin/env python3
"""After Two Taps. Conform four native picture sources and one verified local mix for private review."""
from __future__ import annotations

import argparse
from array import array
from fractions import Fraction
import json
import math
from pathlib import Path
import struct
import subprocess
import sys
import wave

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
sys.path[:0] = [str(ROOT / "tools/cinematics"), str(ROOT / "docs/handoff/cg-1223/qc")]
import cg_qc
from reel import FONT, binary, require, run, save, sha
from continuous import Continuous, caption_check

NAME = "AfterTwoTaps"
OLD = ROOT / "docs/execution/CG-1223/GRAVEFARE"
CUTS = (
    ("prologue", 1914, 1419, 1680, "72eac0c1aa2bb98312e4bc123a97932342e11d74181af81898c429e91eec8377"),
    ("lowbank", 408, 0, 408, None),
    ("f09", 123, 0, 123, "d6ddbf011e53527beb98b47a530795866064d5d5ba8849cac4c3a929c61f0d8e"),
    ("e11", 57, 0, 57, "d819131f72ea198f7193cec1792faf95a534eb14782e8aecbb83dd899da5a5fb"),
)
FRAMES = 849
NATIVE = (2560, 1440)
REVIEW = (1920, 1080)


def original(scene, shot):
    return OLD / scene / shot / "v001/master" / f"{shot}_v001_mix.mov"


def options():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--prologue", type=Path, default=original("SC00", "Prologue"))
    p.add_argument("--lowbank", type=Path, required=True, help="408-frame 1440p30 performance without audio")
    p.add_argument("--f09", type=Path, default=original("SC02", "F09"))
    p.add_argument("--e11", type=Path, default=original("SC05", "E11"))
    p.add_argument("--wav", type=Path, default=HERE / f"{NAME}.wav")
    p.add_argument("--en", type=Path, default=HERE / f"{NAME}.en.srt")
    p.add_argument("--zh", type=Path, default=HERE / f"{NAME}.zh.srt")
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--ffmpeg", default="ffmpeg", help="Project CG build with x264, drawtext and loudnorm")
    p.add_argument("--ffprobe", default="ffprobe")
    p.add_argument("--master", action="store_true", help="Also encode a 1440p 10-bit PCM24 MOV")
    p.add_argument("--timecode", action="store_true", help="Also make a review with running frame and TC")
    p.add_argument("--preset", choices=("veryfast", "fast", "medium", "slow"), default="medium")
    p.add_argument("--crf", type=int, choices=range(14, 20), default=16)
    p.add_argument("--dry-run", action="store_true", help="Check the inputs and describe the exact edit")
    p.add_argument("--fixture", action="store_true", help="Scratch-only pipe test. Separate filenames and labels.")
    return p.parse_args()


def faststart(path):
    """Read the MOV atom headers. The movie index must precede the first media payload."""
    with path.open("rb") as f:
        while f.tell() < path.stat().st_size:
            pos = f.tell()
            length, atom = struct.unpack(">I4s", f.read(8))
            if length == 1:
                length, = struct.unpack(">Q", f.read(8))
            if atom == b"moov":
                return True
            if atom == b"mdat" or length < 8:
                return False
            f.seek(pos+length)
    return False


class Study(Continuous):
    """Reuse the game's local CG encoding and verification tools, with no engine dependencies."""
    def __init__(self, args):
        self.args = args
        self.ff = binary(args.ffmpeg)
        self.prober = binary(args.ffprobe)
        self.out = args.out.resolve()
        self.name = "FIXTURE_" + NAME if args.fixture else NAME
        self.clean = self.out / f"{self.name}_clean.mp4"
        self.film = self.out / f"{self.name}.mp4"
        self.master = self.out / f"{self.name}_master.mov"
        self.timecode = self.out / f"{self.name}_timecode.mp4"
        self.qc = self.out / "qc"
        self.receipt = self.qc / f"{self.name}_conform.json"
        self.sources = []
        self.srt = [args.en.resolve(), args.zh.resolve()]
        self.wav = args.wav.resolve()
        self.assets = [self.clean, self.film]
        if args.master:
            self.assets.append(self.master)
        if args.timecode:
            self.assets.append(self.timecode)
        if args.fixture:
            tmp = ROOT / "tmp/checks"
            require(self.out.is_relative_to(tmp) and args.lowbank.resolve().is_relative_to(tmp),
                    "A stand-in is allowed only within the task scratch area")
        else:
            require("fixture" not in args.lowbank.name.lower(), "Supply the real performance")
        self.data = {"scope": "PIPE TEST ONLY" if args.fixture else "PRIVATE STUDY",
                     "frames": FRAMES, "fps": 30, "duration": 28.3, "preset": args.preset,
                     "review_crf": args.crf, "audio": "Separate WAV only. Ignore every camera track.",
                     "inputs": [], "outputs": [], "art_approval": "human_review_required"}

    def inspect(self, path, size, frames):
        require(path.is_file(), f"Missing source {path}")
        doc = json.loads(run([self.prober, "-v", "error", *cg_qc.LOCAL, "-show_entries",
                              cg_qc.PROBE, "-of", "json", path]))
        video, = [s for s in doc["streams"] if s["codec_type"] == "video"]
        require((video["width"], video["height"]) == size and int(video["nb_frames"]) == frames
                and video["codec_name"] == "h264" and video["sample_aspect_ratio"] == "1:1"
                and video["field_order"] == "progressive" and video["color_range"] == "tv"
                and all(video[k] == "bt709" for k in ("color_primaries", "color_transfer", "color_space"))
                and all(video[k] == "30/1" for k in ("r_frame_rate", "avg_frame_rate"))
                and not any(float(s.get("rotation", 0)) for s in video.get("side_data_list", []))
                and Fraction(video["start_time"]) == 0 and Fraction(video["duration"]) == Fraction(frames, 30),
                f"Wrong raster, tags, clock or scan in {path.name}")
        # Intermediate encoders can preserve the frame count yet lose the final packet's duration.
        # Check every presentation timestamp before the CFR writer can compensate for a bad source.
        timing = json.loads(run([self.prober, "-v", "error", *cg_qc.LOCAL, "-select_streams", "v:0",
                                 "-show_packets", "-show_entries", "packet=pts:stream=time_base",
                                 "-of", "json", path]))
        tick = Fraction(timing["streams"][0]["time_base"])
        pts = sorted(int(packet["pts"]) for packet in timing["packets"])
        require(len(pts) == frames and all(t*tick == Fraction(i, 30) for i, t in enumerate(pts)),
                f"Off-grid input in {path.name}")
        return video, [s for s in doc["streams"] if s["codec_type"] == "audio"]

    def preflight(self):
        features = run([self.ff, "-v", "error", "-filters"])
        expected = {"scale", "trim", "concat", "settb", "loudnorm", "showinfo", "ashowinfo",
                    "freezedetect", "blackframe", "setsar", "setpts", "split"}
        if self.args.timecode:
            expected.add("drawtext")
            require((ROOT/FONT).is_file(), f"Missing project font {FONT}")
        supported = {r.split()[1] for r in features.splitlines() if len(r.split()) > 1}
        require(expected <= supported, f"Missing filters {sorted(expected-supported)}. Pass --ffmpeg.")
        levels = json.loads((HERE / "levels.json").read_text())
        require(sha(self.wav) == levels["soundtrack_sha256"], "Unexpected WAV. Recheck sound.py")
        with wave.open(str(self.wav), "rb") as stream:
            require(stream.getparams()[:4] == (2, 3, 48000, FRAMES*1600), "Sound format or clock")
        self.data["soundtrack_sha256"] = sha(self.wav)
        for path, caption in zip(self.srt, levels["subtitles"]):
            require(caption_check(path, FRAMES)["sha256"] == caption["sha256"], f"Stale SRT {path}")
        first = 0
        for name, count, a, b, digest in CUTS:
            path = getattr(self.args, name).resolve()
            video, audio = self.inspect(path, NATIVE, count)
            if name == "lowbank":
                require(not audio, "Supply the silent Lowbank clean")
            current = sha(path)
            require(not digest or current == digest, f"Unexpected bytes {path.name}")
            self.sources.append(path)
            self.data["inputs"].append({"file": path.name, "sha256": current, "format": video["pix_fmt"],
                                        "source": [a, b], "output": [first, first+b-a]})
            first += b-a
        require(first == FRAMES, "EDL duration changed")
        destinations = [self.receipt, *self.assets, *(self.qc / f"{p.stem}.json" for p in self.assets)]
        for path in destinations:
            require(not path.exists(), f"Choose a fresh output directory. Already present {path}")
        print(json.dumps(self.data, indent=2), flush=True)

    def graph(self):
        # The old MOVs already carry the project's Rec.709 transfer. No second display transform.
        # Use a single 4:4:4 10-bit processing branch to preserve the native angles until final scaling.
        parts = []
        for i, (_, _, a, b, _) in enumerate(CUTS):
            parts.append(f"[{i}:v:0]trim=start_frame={a}:end_frame={b},setpts=PTS-STARTPTS,"
                         f"format=yuv444p10le,setsar=1[c{i}]")
        joined = "[c0][c1][c2][c3]concat=n=4:v=1:a=0,settb=expr=1/30"
        if self.args.master:
            parts.append(joined+",split=2[m][r]")
            joined = "[r]"
        else:
            joined += ","
        review = joined + ("scale=1920:1080:flags=lanczos+accurate_rnd+full_chroma_int:"
                           "in_range=tv:out_range=tv:in_color_matrix=bt709:out_color_matrix=bt709,"
                           "format=yuv420p,setsar=1")
        if self.args.timecode:
            parts.append(review+",split=2[v][ref]")
            title = "PIPE TEST" if self.args.fixture else "AFTER TWO TAPS     /     STUDY"
            text = (f"drawtext=fontfile={FONT}:fontsize=33:fontcolor=white:borderw=1:"
                    "bordercolor=white@0.4:box=1:boxcolor=black@0.66:boxborderw=9")
            parts.append(f"[ref]{text}:text='{title}    F" + r"%{eif\:n\:d\:3}':x=w*.035:y=h*.05,"
                         + text + r":timecode='00\:00\:00\:00':timecode_rate=30:x=w-tw-w*.035:y=h*.05[tc]")
        else:
            parts.append(review+"[v]")
        return ";".join(parts)

    def output(self, label, path, audio=None):
        master = path == self.master
        opts = self.encode(label, path, master)
        opts[opts.index("-fps_mode")+1] = "cfr"
        opts[-1:-1] = ["-r:v", 30, "-enc_time_base:v", "1:30"]
        opts[opts.index("-threads")+1] = 2 if self.args.master or self.args.timecode else 4
        opts[opts.index("-crf")+1] = 9 if master else self.args.crf
        if audio:
            n = opts.index("-an")
            opts[n:n+1] = ["-map", "4:a:0", "-c:a", audio]
            if audio == "aac":
                opts[-1:-1] = ["-b:a", "256k"]
        if not master:
            opts[-1:-1] = ["-maxrate", "12800k", "-bufsize", "18000k"]
        opts[-1:-1] = ["-map_metadata", -1, "-map_chapters", -1]
        return opts

    def movies(self):
        self.out.mkdir(parents=True, exist_ok=True)
        inputs = []
        for path in [*self.sources, self.wav]:
            inputs += [*cg_qc.LOCAL, "-threads", 2, "-i", path]
        opts = ["-filter_complex_threads", 3, "-filter_complex", self.graph()]
        opts += self.output("[v]", self.clean)
        if self.args.master:
            opts += self.output("[m]", self.master, "pcm_s24le")
        if self.args.timecode:
            opts += self.output("[tc]", self.timecode, "aac")
        self.ffmpeg(*inputs, *opts)
        # Stream-copy the approved clean H.264, as in the original reel. No second colour or image pass.
        self.ffmpeg("-i", self.clean, "-i", self.wav, "-map", "0:v:0", "-map", "1:a:0",
                    "-c:v", "copy", "-c:a", "aac", "-b:a", "256k", "-movflags", "+faststart", self.film)

    def decoded_taps(self, path):
        """Measure the delivered audio again after AAC encoder delay and MP4 edit lists."""
        command = [self.ff, "-v", "error", "-nostdin", "-xerror", *cg_qc.LOCAL,
                   "-i", str(path), "-map", "0:a:0", "-f", "f64le", "-"]
        decoded = subprocess.run(command, check=True, capture_output=True)
        require(not decoded.stderr.strip(), f"Audio decoder error for {path.name}")
        track = array("d")
        track.frombytes(decoded.stdout)
        if sys.byteorder != "little":
            track.byteswap()
        require(abs(len(track)//2-FRAMES*1600) <= 1600, "Decoded track length")
        found = []
        for ms, frame in ((6380, 191), (7390, 222), (26480, 794), (27490, 825)):
            first = (ms-30)*48
            window = [abs(v) for v in track[first*2:(first+4800)*2:2]]
            sample = first + window.index(max(window))
            require(max(window) > .1 and abs(sample-frame*1600) <= 1600,
                    f"Check encoded contact at {ms} ms")
            found.append(sample)
        spacing = [found[i+1]-found[i] for i in (0, 2)]
        require(all(abs(n-48480) <= 48 for n in spacing), "Encoded pair spacing")
        tail = max(map(abs, track[-48000:]))
        require(tail < .001, "Noise in the last half second")
        return {"decoded_samples": len(track)//2, "peaks": found, "spacing_samples": spacing,
                "last_half_second_peak_dbfs": round(20*math.log10(max(tail, 1.e-10)), 2)}

    def audit(self, path):
        master, silent = path == self.master, path == self.clean
        video, audio = self.inspect(path, NATIVE if master else REVIEW, FRAMES)
        require(faststart(path), f"Missing faststart in {path.name}")
        require(video["pix_fmt"] == ("yuv444p10le" if master else "yuv420p"), "Unexpected pixel format")
        require(len(audio) == int(not silent), f"Track count in {path.name}")
        if audio:
            require(audio[0]["codec_name"] == ("pcm_s24le" if master else "aac"), "Audio encoding")
            require(float(audio[0]["start_time"]) == 0 and abs(float(audio[0]["duration"])-28.3) <= .001,
                    f"Audio length in {path.name}")
        target = self.qc / f"{path.stem}.json"
        cmd = [sys.executable, "-B", cg_qc.__file__, path, "--ffmpeg", self.ff, "--ffprobe", self.prober,
               "--profile", "master" if master else "review", "--kind", "shot" if silent else "film",
               "--frames", FRAMES, "--json", target, "--strict-review"]
        if not silent:
            cmd.extend(["--require-srt", "--srt", self.srt[0], "--srt", self.srt[1]])
        # Read the structured result even on a strict-review failure.
        rc = subprocess.run(list(map(str, cmd)), cwd=ROOT).returncode
        require(target.is_file(), f"Missing QC for {path.name}")
        qc = json.loads(target.read_text())
        # Keep collecting the remaining outputs after a flagged low-motion interval.
        # A strict REVIEW remains an explicit nonzero status once all evidence is saved.
        require((rc, qc["status"]) in ((0, "TECHNICAL_PASS"), (3, "REVIEW")) and not qc["failures"],
                f"{qc['status']} in {target}")
        self.data["outputs"].append({"file": path.name, "sha256": qc["source"]["sha256"],
                                     "status": qc["status"], "review": qc["review"],
                                     "bytes": path.stat().st_size, "faststart": True,
                                     "qc": target.relative_to(self.out).as_posix(),
                                     "taps": self.decoded_taps(path) if not silent else None,
                                     "mix": qc.get("mix"), "sync": qc.get("sync")})

    def audit_outputs(self):
        # Prioritise the assembled review, then the clean, archival and timecode prints.
        for path in [self.film, self.clean, *self.assets[2:]]:
            self.audit(path)
        review = any(o["status"] == "REVIEW" for o in self.data["outputs"])
        self.data["status"] = "REVIEW" if review else "TECHNICAL_PASS"
        save(self.receipt, self.data)
        if review:
            print("CONFORM_REVIEW", self.data["scope"], self.receipt)
            raise SystemExit(3)
        print("CONFORM_OK", self.data["scope"], self.receipt)

    def assemble(self):
        self.preflight()
        if self.args.dry_run:
            print(json.dumps({"graph": self.graph(), "planned": [p.name for p in self.assets]}))
            return
        self.movies()
        self.audit_outputs()


if __name__ == "__main__":
    Study(options()).assemble()

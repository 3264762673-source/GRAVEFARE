#!/usr/bin/env python3
"""Offline regression controls for cg_qc.py. All generated clips stay in a new scratch directory."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

QC = Path(__file__).with_name("cg_qc.py").resolve()


def execute():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--work", type=Path, default=Path("tmp/cg-gate-1223/qc-lab"))
    parser.add_argument("--ffmpeg", default=os.environ.get("FFMPEG") or "ffmpeg")
    parser.add_argument("--ffprobe", default=os.environ.get("FFPROBE") or "ffprobe")
    args = parser.parse_args()
    args.work.mkdir(parents=True, exist_ok=True)
    runs = []
    with tempfile.TemporaryDirectory(dir=args.work.resolve(), prefix="controls-") as temp:
        folder = Path(temp)

        def media(name, source, *extra):
            path = folder / (name + ".mp4")
            subprocess.run([args.ffmpeg, "-nostdin", "-loglevel", "error", "-f", "lavfi",
                            "-i", source, *extra, "-pix_fmt", "yuv420p", "-c:v", "libx264",
                            "-preset", "ultrafast", "-c:a", "aac", "-b:a", "256k", str(path)],
                           stdin=subprocess.DEVNULL, check=True)
            return str(path)

        def check(name, rc, path, profile, kind, *options, failures=(), review=()):
            cmd = [sys.executable, str(QC), path, "--ffmpeg", args.ffmpeg, "--ffprobe", args.ffprobe,
                   "--profile", profile, "--kind", kind, *options]
            result = subprocess.run(cmd, capture_output=True, text=True)
            if result.returncode != rc:
                raise ValueError(f"{name} expected {rc}, got {result.returncode}\n"
                                 f"{result.stderr}\n{result.stdout[:1300]}")
            data = json.loads(result.stdout)
            for group, expected in [("failures", failures), ("review", review)]:
                missing = set(expected) - {row["code"] for row in data[group]}
                if missing:
                    raise ValueError(f"{name} missing {missing} in {group}")
            if data["exit_code"] != rc or data["art_approval"] != "human_review_required":
                raise ValueError(f"{name} invalid status")
            if rc == 0 and data["status"] != "TECHNICAL_PASS":
                raise ValueError(f"{name} unexpected flags {data['review']}")
            runs.append({"case": name, "exit": rc, "status": data["status"]})
            return data

        source = "testsrc2=size=1920x1080:duration=1.5:rate=30"
        tone = ["-f", "lavfi", "-i", "sine=f=440:r=48000:d=1.5",
                "-af", "pan=stereo|c0=c0|c1=c0,volume=2.7dB"]
        clean = media("review", source, *tone)
        full = media("master", source.replace("1920x1080", "2560x1440"), *tone)
        silent = media("shot", source.replace("1920x1080", "2560x1440"))
        bad = media("wrong", "testsrc2=s=960x720:d=1.5:r=24", "-f", "lavfi", "-i",
                    "sine=f=1200:r=44100:d=1.0", "-af", "volume=21dB")
        shifted = media("shifted", source, "-vf", r"settb=1/600,setpts=PTS+if(eq(N\,12)\,7\,0)",
                        "-fps_mode", "vfr", "-enc_time_base", "1:600")
        quiet = media("silence", source, "-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo:d=1.5")
        still = media("flags", source, "-vf", "drawbox=color=black:t=fill:enable='lt(n,2)+gte(n,22)'")
        valid = folder / "ZH.srt"
        valid.write_text("1\n00:00:00,000 --> 00:00:00,800\n第七小队\n\n"
                         "2\n00:00:00,800 --> 00:00:01,500\n收到。\n", encoding="utf-8-sig")
        invalid = folder / "draft.srt"
        invalid.write_text("1\n00:00:00,070 --> 00:00:00,800\nOne\n\n"
                           "2\n00:00:00,300 --> 00:00:01,750\nTwo\n\n"
                           "9\n00:00:02,450 --> 00:00:02,000\n\n"
                           "4\n00:60:00,000 --> 00:60:10,000\nBad\n", encoding="utf-8")
        check("review_mix", 0, clean, "review", "film", "--duration", "1.5",
              "--srt", str(valid), "--require-srt")
        check("master_mix", 0, full, "master", "film", "--frames", "45")
        check("master_mute_shot", 0, silent, "master", "shot", "--frames", "45")
        check("undersized_master", 1, clean, "master", "film", failures=["resolution"])
        check("mute_film", 1, silent, "master", "film", failures=["audio_count"])
        check("bad_srt", 1, clean, "review", "film", "--srt", str(valid), "--srt", str(invalid),
              failures=["srt_order_or_overlap", "srt_overrun", "srt_empty_text",
                        "srt_sequence", "srt_syntax"])
        check("missing_srt", 1, clean, "review", "film", "--require-srt", failures=["srt_required"])
        check("wrong_budget", 1, clean, "review", "film", "--frames", "46", failures=["frame_budget"])
        check("broken_mix_and_rate", 1, bad, "review", "film",
              failures=["resolution", "aspect_or_rotation", "non_cfr", "fps", "audio_format",
                        "av_mismatch", "loudness", "true_peak"])
        check("silent_pcm", 1, quiet, "review", "film", failures=["loudness", "true_peak"])
        jitter = check("shifted_timestamp", 1, shifted, "review", "shot",
                       "--frames", "45", failures=["non_cfr"])
        if not any(12 in r.get("first_off_grid_frames", []) for r in jitter["failures"]):
            raise ValueError("Control must identify the one shifted frame")
        scan = check("manual_flags", 3, still, "review", "shot", "--strict-review",
                     review=["black_frames", "freeze"])
        black = [r for r in scan["review"] if r["code"] == "black_frames"]
        if len(black) != 2 or not black[0]["head"] or not black[-1]["tail"]:
            raise ValueError(f"Black-frame boundaries missing: {black}")
        corrupt = folder / "truncated.mp4"
        corrupt.write_bytes(Path(clean).read_bytes()[:256])
        check("broken_stream", 1, str(corrupt), "review", "film", failures=["probe"])
        check("missing_tool", 2, clean, "review", "film", "--ffmpeg", str(folder / "not-installed"))
    print(json.dumps({"control_count": len(runs), "cases": runs}, indent=2))


if __name__ == "__main__":
    execute()

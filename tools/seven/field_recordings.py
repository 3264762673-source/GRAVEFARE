"""Prepare campaign Foley from catalog clips. No synthesized layers or fallback tones."""
import hashlib
import json
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy import signal

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "audio/field_takes"
RATE = 44100
OUT.mkdir(exist_ok=True)
sfx = json.loads((ROOT/"audio/sfx/sfx_manifest.json").read_text())["sources"]
amb = json.loads((ROOT/"audio/ambience/amb_manifest.json").read_text())["sources"]["recalled"]
ledger = {}


def take(name, source, db, start=0., length=None, low=45, high=15000):
    folder, catalog = ("sfx", sfx) if source in sfx else ("ambience", amb)
    meta = catalog[source]
    path = ROOT/"audio"/folder/"_source"/(source+".mp3")
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    assert digest == meta["sha256"] and meta["license_code"] == "CC0-1.0", source
    x, rate = sf.read(path, always_2d=True)
    x = signal.resample_poly(x.mean(axis=1), RATE, rate)
    x = x[round(start*RATE):][:None if length is None else round(length*RATE)]
    x = signal.sosfilt(signal.butter(2,[low,high],btype='bandpass',fs=RATE,output='sos'),x)
    x[:32] *= np.linspace(0,1,32)
    end = min(round(RATE*.04),len(x)//4)
    x[-end:] *= np.linspace(1,0,end)
    x *= 10**(db/20)/np.max(abs(x))
    sf.write(OUT/(name+".wav"),x,RATE,subtype='PCM_16')
    ledger[name] = dict(source=str(path.relative_to(ROOT)),title=meta["name"],author=meta["author"],
                        sha256=digest,license_reported=meta["license_code"],start=start,seconds=len(x)/RATE)
    return x


for i,variant in enumerate([1,2,"shotgun"]):
    take('rifle%d'%i,'shotgun_shot__5' if i==2 else 'rifle_shot__%d'%variant,-2.4,[.01,.008,0.][i],.64)
    take('step%d'%i,'footstep_floor__%d'%(i+6),-4)
    take('steel%d'%i,'footstep_metal__%d'%[0,2,3][i],-6)
take('pistol','pistol_shot__0',-3,.025,.65)
take('heavy','shotgun_shot__0',-4,0,.84)
take('bolt','rifle_reload__0',-5,.0,.60)
take('seat','gun_mech__3',-7,0,.42)
take('mag','gun_reload__0',-6)
take('dry','dry_fire__0',-8)
take('swing','swing__8',-6)
take('debris','debris__3',-8)
take('stone','stone_grind__0',-9)
take('latch','door_slide__3',-8)
take('fabric','mag_eject__5',-10)
take('body0','flesh_hit__0',-4)
take('body1','flesh_hit__1',-4)
take('ground','land__0',-4)
take('clank','slam_metal',-10,0,.52)
take('key','key_a',-6)
tap = take('wood','blade_chop__3',-5)
knock = np.zeros(round(4.5*RATE))
for t,gain in [(2.58,.85),(3.59,1)]:
    off=round(t*RATE)
    knock[off:off+len(tap)] = tap*gain
sf.write(OUT/"reply.wav",knock,RATE,subtype='PCM_16')
ledger["reply"] = dict(source="wood.wav",contacts=[2.58,3.59])
(OUT/"sources.json").write_text(json.dumps(ledger,indent=2,ensure_ascii=False)+"\n")

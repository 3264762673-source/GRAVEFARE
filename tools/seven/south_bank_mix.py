"""Rebuild the 63.8 s South Bank marketing soundtrack from local campaign sources.

Run from the project root with Python, NumPy, SciPy, soundfile and ffmpeg.
Use --picture path/to/the/silent/render.mp4. The input supplies picture only. Stem files include the same master gain.
"""
import argparse
import ast
from functools import lru_cache
from pathlib import Path
import hashlib
import json
import re
import subprocess

import numpy as np
import soundfile as sf
from scipy import signal, ndimage

R = 48000
D = 63.8
N = round(D*R)
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--picture", type=Path)
parser.add_argument("--bake-score", action="store_true", help="Update only the uninterrupted in-game opening cue")
parser.add_argument("--name", default="SouthBank-v14")
parser.add_argument("--bake-game", action="store_true", help="Write the offline film layers before Godot import")
parser.add_argument("--bake-comms", action="store_true")
args = parser.parse_args()
if not args.bake_score and not args.picture:
    parser.error("--picture is required unless using --bake-score")
out = Path("export") / (args.name+"-audio")
out.mkdir(parents=True, exist_ok=True)
front = Path("game/induction/front_line.gd").read_text()
story = Path("game/induction/last_train_story.gd").read_text()
# The live camera holds cover and blackout in slow motion. The music stays
# at source speed. Match Front.advance() without changing the 63.8 s PV.
GAME_DURATION = D + (3.12 - 1.30) + (5.50 - (13.95 - (11.91 + 0.86)))
MUSIC = Path("tools/seven/score_sources/234849.mp3")
OFFSET, FADE_IN, FADE_OUT = 90, .005, .30


def music_clip(duration):
    x, rate = sf.read(MUSIC, start=round(OFFSET*R), frames=round(duration*R), always_2d=True)
    assert rate == R and x.shape == (round(duration*R), 2)
    # Keep the original gain reference when extending the tail for gameplay.
    gain = min(-25.5-20*np.log10(x[:N].std()), 20*np.log10(.342/abs(x).max()))
    t = np.arange(len(x))/R
    ramp = np.minimum(np.minimum(t/FADE_IN, (duration-t)/FADE_OUT), 1.)
    return (x*(np.sin(ramp*np.pi/2)**2*10**(gain/20))[:,None]).astype(np.float32), gain


def write_layer(name, clip):
    clip = clip.copy()
    clip[:960] *= np.linspace(0,1,960)[:,None]
    clip[-960:] *= np.linspace(1,0,960)[:,None]
    assert abs(clip).max()<.9, (name,abs(clip).max())
    temp = out/(name+".ogg")
    subprocess.run(["ffmpeg","-v","error","-y","-f","f32le","-ar",str(R),"-ac","2",
                    "-i","pipe:0","-c:a","libvorbis","-q:a","6",str(temp)],
                   input=clip.astype("<f4").tobytes(),check=True)
    assert sf.info(temp).frames == len(clip)
    temp.replace(Path("audio/last_train")/temp.name)


if args.bake_game or args.bake_score:
    # FieldScore applies the matching -8 dB on playback.
    write_layer("shore_score", music_clip(GAME_DURATION)[0]*10**(.4))
    if args.bake_score:
        raise SystemExit(0)


tracks = {k: np.zeros((N, 2), dtype=np.float32) for k in
          "Dialogue Wake Rifle Mechanism Reflections Squad Impacts Foley Radio Knocks Music Creatures Strides Harbour Comms".split()}
sources = {}
events = []
clock = np.arange(N)/R


def times(name):
    return ast.literal_eval(re.search(r"const "+name+r"[^=]*=\s*(\[[^\]]+\])", front)[1])


@lru_cache(None)
def read(name):
    path = Path("audio") / name
    sources[name] = hashlib.sha256(path.read_bytes()).hexdigest()
    x, rate = sf.read(path, always_2d=True)
    return signal.resample_poly(x, R, rate, axis=0)


def filt(x, freq, kind):
    return signal.sosfilt(signal.butter(2, freq, kind, fs=R, output="sos"), x, axis=0)


@lru_cache(256)
def take(name, pitch, low, high, duration):
    x = read(name)
    if pitch != 1:
        x = signal.resample_poly(x, 1000, round(pitch*1000), axis=0)
    if duration:
        x = x[:round(duration*R)].copy()
        x *= np.clip((len(x)-1-np.arange(len(x)))/(R*min(.065,duration*.42)),0,1)[:,None]
    if low:
        x = filt(x, low, "highpass")
    if high:
        x = filt(x, high, "lowpass")
    return x/max(.001,abs(x).max())


def cue(bus,t,name,db,pan=0,pitch=1,low=0,high=0,duration=0):
    x = take(name,pitch,low,high,duration)
    a = round(t*R)
    n = min(len(x),N-a)
    tracks[bus][a:a+n] += x[:n]*10**(db/20)*np.sqrt([1-pan,1+pan])
    events.append([round(t,5),bus,name,db,pan,pitch])


def envelope(points):
    t, db = zip(*points)
    return 10**(np.interp(clock,t,db)/20)


# Anchor all eleven original performances to the same beat sheet as Orders.
lines = re.findall(r'Beat.new\("(\w+)", ([\d.]+), .*?prologue/([a-z]+).wav',story)
assert len(lines)==11
finn_delay = float(re.search(r"const FINN_DELAY := ([0-9.]+)",story)[1])
cursor = 0
duck = np.ones(N)
for key, seconds, file in lines:
    assert key==file
    t = cursor+(finn_delay if key=="vitals" else .11)
    path = "rail_english/prologue/"+key+".wav"
    end = t+len(read(path))/R
    assert end < cursor+float(seconds)
    cue("Dialogue",t,path,dict(contact=-4,command=-4,hit=-4.5,knockback=-5,link=-9.5,lost=-10.5).get(key,-5.5),
        -.08 if key=="contact" else 0)
    duck = np.minimum(duck,envelope([(t-.08,0),(t,-2.7),(end,-2.7),(end+.22,0)]))
    cursor += float(seconds)
assert abs(cursor-D)<.001
cue("Wake",13.8,"last_train/seven_wake.wav",-8)
# Only cuts of the archived sample bank. Leave unsupported effects empty.
def field(bus, t, take_id, db, *args):
    cue(bus,t,"field_takes/"+take_id+".wav",db,*args)


for t in (3,44.1,56,59.6):
    field("Radio",t,"key",-26,.22)
field("Knocks",51.1,"reply",-10)
for i,t in enumerate(times("BOOTS")):
    field("Foley",t,f"step{i%3}",-17,(-1)**i*.08,.92+.068*(i%3))


def constant(name):
    return float(re.search(r"const "+name+r" := ([0-9.]+)",front)[1])


# The front-line actor plants on precisely this clock. Anticipate the peak
# of each sole and soften the decelerating lateral steps before impact.
for i,t in enumerate(np.arange(constant("FIRST_STEP"),constant("HIT")-.22,constant("CADENCE"))):
    gain = -30 if t<3.12 else -21 if t<5.53 else -18.5
    if t>10.8:
        gain -= 5
    field("Strides",t-(.032,.03,.072)[i%3],f"step{i%3}",gain,(-1)**i*.14,.91+.038*(i%4))
    if i%2==0:
        field("Strides",t+.025,"fabric",gain-9,.05,.94+.013*(i%3))
shots = times("BURSTS")
for i,t in enumerate(shots):
    far = t<3.12
    lead = i==0 or t-shots[i-1]>.3
    j=(0,1,2,1,0,2)[i%6]
    gain = -8 if far else -2 if t<5.53 else 0
    pan = -.13 if far else .045
    field("Rifle",t,"rifle"+str(j),gain+(-5 if lead else -7),pan,.94+.021*j,46,3100 if far else 9800)
    field("Reflections",t+.08+.006*j,"rifle"+str(j),gain-21,(-1)**i*.66,.86,220,2100,.38)
    if not far and lead:
        field("Mechanism",t+.067,"dry",gain-19,.14,1.05)
    if not far and (i+1==len(shots) or shots[i+1]-t>.3):
        field("Mechanism",t+.102,"seat",gain-21,.12,1.25)

for lane,down in enumerate(times("DOWN")):
    period=.69+.031*lane
    for base in np.arange(-lane*.19,down,period):
        for k in range(3):
            t=base+.145*k
            if not 0<t<min(down-.26,12.24):
                continue
            pan=(.24,-.6,.6,-.35,.38,-.67)[lane]*(-1 if t<3.12 else 1)
            db=(-21 if t<3.12 else -24 if t<5.53 else -28)-k*1.4
            field("Squad",t,f"rifle{(lane+k)%3}",db,pan,.78+.063*lane,125,3200,.42)
for i,t in enumerate([.57,2.39,4.03,6.44,9.13]):
    field("Impacts",t,"debris",-17,(-1)**i*.48,.78+.03*i)
for i,t in enumerate(times("IMPACTS")):
    field("Impacts",t,f"body{i%2}",-16,(-1)**i*.21,.93+.045*(i%3))
field("Impacts",10.96,"swing",-14,-.4,.72)
field("Impacts",11.91,"clank",-6,.1,.78)
field("Impacts",11.92,"body0",-9,.04,.75)
field("Impacts",12.63,"ground",-9,.09,.78)
field("Foley",12.67,"stone",-19,.17,.81)
for bus in ("Rifle","Squad","Impacts","Reflections","Mechanism"):
    tracks[bus] *= duck[:,None]*envelope([(12.04,0),(12.29,-65)])[:,None] if bus!="Impacts" else duck[:,None]

# The original short marketing edit retains its original timing.
edits = [dict(file=str(MUSIC),start=0,source_offset=OFFSET,duration=D,
              fade_in=FADE_IN,fade_out=FADE_OUT)]
sources[str(MUSIC)] = hashlib.sha256(MUSIC.read_bytes()).hexdigest()
tracks["Music"], gain = music_clip(D)
events.append([0,"Music",str(MUSIC),round(gain,3),0,1])
for second in range(1,int(D)-1):
    assert np.std(tracks["Music"][second*R:(second+1)*R]) > .001, second
# The only creature accents here are physical footfalls and landings.
for i,t in enumerate([1.65,3.49,4.35,6.82,8.54,9.56,10.65]):
    field("Creatures",t+.12,"ground",-21,(-1)**i*.51,.71+.04*(i%4))
for i,t in enumerate([6.27,6.91,7.54,8.09,8.61,9.11,9.63,10.05,10.48,10.84]):
    field("Creatures",t,"steel"+str(i%3),-26+i*.7,-.35+.025*i,.68+.025*(i%3))
for t,take_id in [(2.44,"debris"),(5.65,"fabric"),(8.3,"stone"),(12.78,"clank"),
                  (14.57,"fabric"),(24.14,"fabric"),(55.71,"fabric"),(57.48,"stone")]:
    field("Harbour",t,take_id,-25,.12,.89)
for bus in ("Creatures","Harbour","Strides"):
    tracks[bus] *= duck[:,None]

# No synthesized warning, ringing, squelch or carrier. Keep the physical key.
for press,release,timeout in json.loads(re.search(r"const PTT := (.+)",front)[1]):
    field("Comms",press,"key",-18,.15,.86)
    field("Comms",release,"dry",-20,.15,1.22)
field("Comms",43.71,"key",-23,.24,1.07)
if args.bake_game or args.bake_comms:
    layers = [("shore_comms",tracks["Comms"],44.6)]
    if args.bake_game:
        layers += [("shore_pack",tracks["Creatures"],12.1),
                   ("shore_air",tracks["Strides"]+tracks["Harbour"],60.4)]
    for name,clip,seconds in layers:
        write_layer(name, clip[:round(seconds*R)])
for x in tracks.values():
    x[:240]*=np.linspace(0,1,240)[:,None]
    x[-9600:]*=np.linspace(1,0,9600)[:,None]
mix=sum(tracks.values())
peak=ndimage.maximum_filter1d(abs(mix).max(axis=1),size=2401)
control=ndimage.uniform_filter1d(np.minimum(1.22,.747/np.maximum(peak,.001)),size=1401)
for name,x in tracks.items():
    x*=control[:,None]
    sf.write(out/(name+".wav"),x,R,subtype="PCM_24")
mix=sum(tracks.values())
assert np.isfinite(mix).all() and abs(mix).max()<.95
sf.write(out/"Master.wav",mix,R,subtype="PCM_24")
(out/"cue-sheet.json").write_text(json.dumps(dict(sources=sources,music_edits=edits,fields=["time","stem","file","gain_db","pan","speed"],events=sorted(events)),indent=2))
subprocess.run(["ffmpeg","-v","error","-y","-i",str(args.picture),"-i",str(out/"Master.wav"),
                "-map","0:v:0","-map","1:a:0","-c:v","copy","-c:a","aac","-b:a","256k",
                "-movflags","+faststart",str(out.parent/(args.name+".mp4"))],check=True)
print(len(shots),"shots",len(events),"cues",len(sources),"sources")

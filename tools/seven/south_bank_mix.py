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
parser.add_argument("--picture", type=Path, required=True)
parser.add_argument("--name", default="SouthBank-v13")
parser.add_argument("--bake-game", action="store_true", help="Write the offline film layers before Godot import")
parser.add_argument("--bake-comms", action="store_true")
args = parser.parse_args()
out = Path("export") / (args.name+"-audio")
out.mkdir(parents=True, exist_ok=True)
front = Path("game/induction/front_line.gd").read_text()
story = Path("game/induction/last_train_story.gd").read_text()
tracks = {k: np.zeros((N, 2), dtype=np.float32) for k in
          "Dialogue Wake Rifle Mechanism Reflections Squad Impacts Foley Radio Knocks Atmosphere Music Creatures Breakers Harbour Comms".split()}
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
for t,key in [(3,"radio"),(44.1,"radio"),(56,"radio"),(59.6,"reply")]:
    cue("Radio",t,"last_train/"+key+".wav",-23)
cue("Knocks",51.1,"last_train/knock.wav",-9)
tracks["Knocks"] *= envelope([(51.1,-10),(53.51,-10),(53.65,0)])[:,None]
cue("Foley",47.3,"last_train/train.wav",-23,.25)
for i,t in enumerate(times("BOOTS")):
    cue("Foley",t,"seven_impact/footstep_floor_01.wav",-17,(-1)**i*.08,.92+.068*(i%3))
shots = times("BURSTS")
for i,t in enumerate(shots):
    lead = i==0 or t-shots[i-1]>.3
    last = i+1==len(shots) or shots[i+1]-t>.3
    far = t<3.12
    inside = t>=5.53
    gain = -8 if far else (-2 if not inside else 0)
    j = (0,1,2,1,0,2)[i%6]
    pitch = (1.25 if lead else 1.32)*(1,.991,1.008)[j]
    pan = -.13 if far else .045
    cue("Rifle",t,f"seven_impact/hammer_0{j+1}.wav",gain+(-9 if lead else -11),pan,pitch,46,2900 if far else 7600)
    cue("Rifle",t,f"sfx/ak74n/shot_0{i%5+1}.wav",gain+(-9 if lead else -10),pan,.94+.025*j,240,2700 if far else 9800,.145)
    cue("Rifle",t,"sfx/_source/rifle_shot__0.mp3",gain-13,pan,1.14+.025*j,140,3300 if far else 8600,.29)
    if lead:
        tail = ("tail_01","tail_burst_02","tail_02","tail_burst_01")[i%4]
        cue("Reflections",t,f"sfx/ak74n/{tail}.wav",gain-21,(-1)**i*.32,.8,160,4100)
        if not far:
            cue("Mechanism",t,"field_sfx/detent.wav",gain-16,.12,1.26)
    if last and not far:
        cue("Mechanism",t+.102,"field_sfx/cab_return.wav",gain-16,.12,1.46)
    cue("Reflections",t+.068+.006*j,f"sfx/ak74n/shot_0{i%5+1}.wav",gain-26,(-1)**i*.66,.84,220,2100,.19)
for lane,down in enumerate(times("DOWN")):
    period=.69+.031*lane
    for base in np.arange(-lane*.19,down,period):
        for k in range(3):
            t=base+.145*k
            if not 0<t<min(down-.26,12.24):
                continue
            pan=(.24,-.6,.6,-.35,.38,-.67)[lane]*(-1 if t<3.12 else 1)
            db=(-22 if t<3.12 else -25 if t<5.53 else -29)-k*1.4
            pitch=.78+.063*lane
            cue("Squad",t,f"seven_impact/hammer_0{(lane+k)%3+1}.wav",db,pan,pitch,125,2200)
            cue("Squad",t,f"sfx/_source/rifle_shot__{1+lane%2}.mp3",db-1,pan,pitch,180,3600,.31)
for i,t in enumerate([.57,2.39,4.03,6.44,9.13]):
    side=(-1)**(i+1)*(.43 if t>3.12 else -.43)
    cue("Impacts",t,"sfx/arsenal/blast_big_01.wav",-16,side,.78,70,3500)
    cue("Impacts",t,f"seven_impact/vault_0{1+i%2}.wav",-12,side,.87+.04*i,38,2200)
for i,t in enumerate(times("IMPACTS")):
    cue("Impacts",t,"seven_impact/body.wav",-14,.16*(-1)**i,.95+.035*(i%3))
cue("Impacts",10.96,"field_sfx/sweep.wav",-15,-.4,.77)
cue("Impacts",11.91,"sfx/arsenal/blast_big_01.wav",-8,0,1,48,4800)
cue("Impacts",11.91,"seven_impact/shell.wav",-12,0,.85,90,3800)
cue("Impacts",11.91,"seven_impact/vault_01.wav",-10,0,1.12,35,900,.58)
cue("Impacts",12.63,"seven_impact/body.wav",-11,.09,.78)
cue("Foley",12.67,"field_sfx/scuff.wav",-19,.17,.81)
for bus in ("Rifle","Squad","Impacts","Reflections","Mechanism"):
    tracks[bus]*=duck[:,None]

# The two supplied stereo recordings stay outside the shipped Godot assets.
edits = []
def music_edit(number, start, offset, duration, rms_db, fade_in, fade_out):
    path = Path("tools/seven/score_sources") / f"{number}.mp3"
    sources[str(path)] = hashlib.sha256(path.read_bytes()).hexdigest()
    x, rate = sf.read(path, start=round(offset*R), frames=round(duration*R), always_2d=True)
    assert rate == R and x.shape == (round(duration*R),2)
    gain = min(rms_db-20*np.log10(x.std()),20*np.log10(.342/abs(x).max()))
    t = np.arange(len(x))/R
    ramp = np.minimum(np.minimum(t/fade_in,(duration-t)/fade_out),1.)
    pos = round(start*R)
    tracks["Music"][pos:pos+len(x)] += x*(np.sin(ramp*np.pi/2)**2*10**(gain/20))[:,None]
    events.append([start,"Music",str(path),round(gain,3),0,1])
    edits.append(dict(file=str(path),start=start,source_offset=offset,duration=duration,
                      fade_in=fade_in,fade_out=fade_out))


# Use one continuous music edit for both the PV and the in-game opening.
music_edit(234849,0,0,D,-25.5,.005,.30)
# Let the quiet first piano notes carry through the rifle bursts.
lift = [(0,6),(10.9,6),(12.4,0)]
tracks["Music"] *= envelope(lift)[:,None]
edits[-1]["intro_gain_db"] = lift
for second in range(1,int(D)-1):
    assert np.std(tracks["Music"][second*R:(second+1)*R]) > .001, second
# Left and right are listener-relative after each camera cut.
for t,name,db,pan,pitch,length in [
    (.26,"xeno/alert_02",-16,-.47,.83,.94),
    (1.55,"xeno/hurt_02",-14,.36,.82,.49),
    (1.87,"brute/roar_01",-13,.23,1.07,1.5),
    (2.79,"spitter/windup_01",-19,-.59,.89,.95),
    (3.73,"xeno/windup_02",-15,-.33,1.23,.84),
    (4.34,"xeno/hurt_02",-17,-.32,1.08,.4),
    (5.29,"bloater/swell_01",-20,.48,.89,1.12),
    (5.95,"brute/heavy_step_01",-15,-.2,1.08,.45),
    (6.18,"brute/windup_01",-9.5,.42,1.17,.82),
    (6.79,"xeno/hurt_02",-15,.35,.78,.48),
    (7.42,"brute/heavy_step_01",-17,-.2,.96,.5),
    (8.41,"brute/roar_01",-10.5,-.31,1.08,1.55),
    (8.79,"xeno/windup_01",-16,.54,1.21,.79),
    (9.54,"xeno/hurt_02",-13,.19,.89,.44),
    (9.87,"brute/heavy_step_01",-13,-.17,1.05,.51),
    (10.12,"brute/roar_02",-6.8,-.11,1.12,1.68),
    (10.72,"brute/heavy_step_01",-12,-.06,.9,.52),
    (11.16,"brute/windup_02",-11,.02,1.18,.79),
]:
    cue("Creatures",t,"v2/enemies/"+name+".wav",db,pan,pitch,62,6600,length)
tracks["Creatures"] *= duck[:,None]

# Staggered swash, receding foam and wind under the gameplay flood samples.
rng = np.random.default_rng(713)
def air(seconds,low,high):
    x = filt(rng.standard_normal((round(seconds*R),2)),[low,high],"bandpass")
    return x / np.std(x)

def wash(t,seconds,pan,db,attack,range_hz):
    wave = air(seconds,*range_hz)
    z = np.arange(len(wave))/R
    env = np.sin(np.minimum(1,z/attack)*np.pi*.5)**2 * np.exp(-3*z/seconds)
    env *= np.minimum(1,(seconds-z)/.09)
    off = round(t*R)
    frames = min(len(z),N-off)
    tracks["Breakers"][off:off+frames] += wave[:frames]*env[:frames,None]*10**(db/20)*np.sqrt([1-pan,1+pan])

for i,t in enumerate([0,2.65,5.53,8.32,10.98,14.37,17.68,21.17,25.26,28.48,31.18,34.44,37.4,40.59,43.66,46.81,49.5,52.73,55.69,58.61]):
    pan = (-1)**i*.42
    wash(t,3.7,pan,-31.8,.6,(63,480))
    wash(t+.28,3.28,-pan,-37,.45,(640,4600))
    cue("Atmosphere",t,"last_train/flood.wav",-26,pan,.63+.09*(i%4),66,2800)
for t,pan in [(.67,-.48),(1.4,.39),(2.34,-.31),(3.92,-.59),(5.32,.15),(6.14,.49),
              (6.59,.42),(7.48,-.49),(8.99,-.31),(9.34,.43),(10.27,-.24),(11.05,.16)]:
    wash(t,.47,pan,-28,.013,(120,1750))
    wash(t+.028,.37,pan,-33,.025,(2200,7300))
wind = air(D,145,840)*(.007+.004*np.sin(clock[:,None]*1.71))
tracks["Breakers"] += wind
for t,path,gain,pan,pitch in [
    (2.44,"field_sfx/copper",-21,-.58,.77),(4.11,"field_sfx/scuff",-20,.11,1.09),
    (5.65,"field_sfx/ratchet",-22,.52,.79),(6.56,"field_sfx/fracture",-20,.58,.81),
    (8.3,"seven_foley/webbing",-19,-.13,.86),(9.62,"field_sfx/scuff",-18,-.22,.87),
    (12.78,"field_sfx/copper",-21,.32,.63),(14.57,"seven_foley/webbing",-23,.1,.82),
    (17.42,"last_train/distant",-20,-.54,.76),(19.03,"seven_foley/touch",-24,.13,.8),
    (24.14,"seven_foley/curl",-32,.18,.78),
    (25.26,"field_cuts/bearing",-26,.46,.69),(29.55,"field_cuts/clasp",-22,.3,.74),
    (35.71,"seven_foley/webbing",-19,.08,.9),(36.38,"field_sfx/scuff",-20,-.16,.91),
    (37.48,"last_train/distant",-19,-.21,.95),(39.48,"field_cuts/arc",-22,-.14,.79),
]:
    t += 20 if t>=25 else 0
    cue("Harbour",t,path+".wav",gain,pan,pitch,80,5400)
shore = envelope([(0,0),(3,-1),(5.5,-3),(11.90,-2),(12.2,-26),(13.73,-27),(15.1,0),(18,1),(22,-4),(24.3,-10),(26,-11),(29,-9),(37,-10),(40,-14),(43.7,-14),(45,-1),(51,-4),(53.42,-12),(55.1,-12),(55.65,0),(58,-1),(59.72,-80),(60,-110)])
for bus in ("Breakers","Atmosphere"):
    tracks[bus] *= (duck*shore)[:,None]
tracks["Harbour"] *= duck[:,None]
for bus in ["Squad","Mechanism","Reflections","Rifle"]:
    tracks[bus] *= envelope([(12.04,0),(12.29,-65)])[:,None]


def pulse(t, hz, end, seconds, level):
    u = np.arange(round(seconds*R))/R
    phase = 2*np.pi*(hz*u+(end-hz)*u*u/(2*seconds))
    sig = (np.sin(phase)+.14*np.sin(phase*2.02))*np.sin(np.pi*u/seconds)**1.4
    a = round(t*R)
    tracks["Comms"][a:a+len(u)] += sig[:,None]*10**(level/20)*np.array([.71,1.06])
    events.append([t,"Comms",f"tone {hz}-{end}Hz {seconds}s",level,.36,1])


pulse(12.02,1230,178,.21,-23)
pulse(16.88,358,358,.066,-34)
def warning(at, level, length):
    # A short guarded receiver alarm. Two fixed carriers avoid a cartoon pitch slide.
    u = np.arange(round(length*R))/R
    gate = np.minimum(1,u/.007)*np.minimum(1,(length-u)/.028)
    sig = (.72*np.sin(2*np.pi*716*u)+.28*np.sin(2*np.pi*735*u)
           +.21*np.sin(2*np.pi*1432*u)+.36*np.sin(2*np.pi*358*u)+.09*np.sin(2*np.pi*2148*u))
    a = round(at*R)
    tracks["Comms"][a:a+len(u)] += (gate*sig)[:,None]*10**(level/20)*np.array([.82,1.04])
    events.append([at,"Comms",f"receiver alarm {length}s",level,.23,1])


for i,t in enumerate(times("FAILURES")):
    level = -24 if i==5 else -28 if t<20.2 else -26.5
    warning(t,level,.102)
    warning(t+.15,level-1,.215 if i==5 else .105)
# Momentary switch, open carrier, spring return and squelch close.
for press,release,timeout in json.loads(re.search(r"const PTT := (.+)",front)[1]):
    cue("Comms",press,"field_sfx/detent.wav",-19,.15,.83,140,5200,.115)
    cue("Comms",press+.038,"last_train/radio.wav",-27,.24,.93,350,3300,.18)
    carrier = air(release-press,480,3600)
    ramp = np.minimum(1,np.minimum(np.arange(len(carrier)),np.arange(len(carrier))[::-1])/960)
    a = round(press*R)
    tracks["Comms"][a:a+len(carrier)] += carrier*ramp[:,None]*.006
    cue("Comms",release,"field_sfx/detent.wav",-22,.15,1.28,160,5900,.099)
    cue("Comms",release+.026,"last_train/radio.wav",-25,.26,.78,360,4200,.18)
for t,hz in [(43.71,540),(43.88,810),(44.09,1080)]:
    pulse(t,hz-32,hz,.13,-25)
    pulse(t+.07,hz,hz,.18,-35)
if args.bake_game or args.bake_comms:
    layers = [("shore_comms",tracks["Comms"],44.6)]
    if args.bake_game:
        # FieldScore trims by 8 dB. Let the last chord fall away before control returns.
        score = tracks["Music"]*10**(.4)
        layers += [("shore_score",score,D),
                   ("shore_pack",tracks["Creatures"],12.1),
                              ("shore_air",tracks["Breakers"]+tracks["Atmosphere"]+tracks["Harbour"],60.4)]
    for name,clip,seconds in layers:
        clip = clip[:round(seconds*R)].copy()
        clip[:960] *= np.linspace(0,1,960)[:,None]
        clip[-960:] *= np.linspace(1,0,960)[:,None]
        assert abs(clip).max()<.9, (name,abs(clip).max())
        # Encode outside the project before replacing an existing film layer.
        temp = out/(name+".ogg")
        subprocess.run(["ffmpeg","-v","error","-y","-f","f32le","-ar",str(R),"-ac","2",
                        "-i","pipe:0","-c:a","libvorbis","-q:a","6",str(temp)],
                       input=clip.astype("<f4").tobytes(),check=True)
        assert sf.info(temp).frames == len(clip)
        temp.replace(Path("audio/last_train")/temp.name)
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

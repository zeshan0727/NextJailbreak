"""Generate original, short, PCM notification sounds. No external sound assets."""
from pathlib import Path
import math
import wave
import struct

RATE=44100
OUT=Path(__file__).resolve().parent/"Sounds"
OUT.mkdir(exist_ok=True)
# (start seconds, duration seconds, frequency Hz, gain, timbre)
patterns={
 "pulse":[(0,.14,660,.62,"soft"),(.18,.20,880,.65,"soft")],
 "crystal":[(0,.33,1175,.6,"bell"),(.15,.42,1568,.5,"bell")],
 "beacon":[(0,.16,784,.6,"soft"),(.22,.16,784,.6,"soft"),(.44,.24,1047,.6,"soft")],
 "orbit":[(0,.23,440,.60,"round"),(.16,.23,659,.52,"round"),(.32,.32,880,.55,"round")],
 "ripple":[(0,.20,1047,.55,"bell"),(.10,.20,784,.48,"bell"),(.22,.30,523,.45,"bell")],
 "nova":[(0,.32,523,.48,"bell"),(.09,.45,784,.46,"bell"),(.18,.50,1047,.42,"bell")],
 "spark":[(0,.10,1319,.58,"soft"),(.12,.10,1760,.52,"soft"),(.24,.18,2093,.46,"soft")],
 "ascension":[(i*.12,.23,f,.52,"soft") for i,f in enumerate([523,659,784,1047])],
 "triumph":[(0,.20,659,.55,"round"),(.16,.20,784,.55,"round"),(.32,.48,1047,.48,"bell"),(.32,.48,1319,.26,"bell")],
 "aurora":[(0,.65,440,.32,"bell"),(.09,.60,659,.32,"bell"),(.18,.56,880,.27,"bell"),(.27,.62,1175,.24,"bell")],
 "sonar":[(0,.30,1000,.60,"bell"),(.40,.35,1000,.28,"bell")],
 "alert":[(0,.18,440,.65,"round"),(.22,.18,587,.65,"round"),(.44,.24,440,.65,"round")],
 "descending":[(0,.19,784,.55,"soft"),(.17,.19,587,.56,"soft"),(.34,.32,392,.58,"round")],
 "radar":[(i*.17,.10,880,.58-i*.08,"round") for i in range(4)],
 "digital":[(0,.09,988,.60,"round"),(.10,.09,698,.56,"round"),(.20,.09,1175,.52,"round"),(.30,.25,988,.48,"round")],
}
def voice(t,d,f,kind):
    attack=min(1,t/.012)
    release=min(1,max(0,(d-t)/.065))
    if kind=="bell":
        decay=math.exp(-4.8*t/d)
        signal=math.sin(math.tau*f*t)+.24*math.sin(math.tau*2.01*f*t)+.10*math.sin(math.tau*3.01*f*t)
    elif kind=="round":
        decay=math.exp(-1.9*t/d)
        signal=math.sin(math.tau*f*t)+.18*math.sin(math.tau*2*f*t)+.07*math.sin(math.tau*3*f*t)
    else:
        decay=math.exp(-2.5*t/d)
        signal=math.sin(math.tau*f*t)+.07*math.sin(math.tau*2*f*t)
    return attack*release*decay*signal

for name,events in patterns.items():
    duration=max(start+d for start,d,*_ in events)+.08
    samples=[0.0]*int(duration*RATE)
    for start,d,f,gain,kind in events:
        offset=int(start*RATE)
        for n in range(int(d*RATE)):
            samples[offset+n]+=gain*voice(n/RATE,d,f,kind)
    peak=max(abs(x) for x in samples)
    scale=.78/max(peak,.001)
    path=OUT/("nexa_"+name+".wav")
    with wave.open(str(path),"wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(RATE)
        wav.writeframes(b"".join(struct.pack("<h",round(x*scale*32767)) for x in samples))
    with wave.open(str(path),"rb") as wav:
        assert wav.getnframes()/wav.getframerate()<30
assert len(list(OUT.glob("nexa_*.wav")))==15
print("Generated 15 original notification tones.")

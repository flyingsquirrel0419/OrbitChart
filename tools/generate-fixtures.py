import json, math, struct, wave, zipfile
from pathlib import Path
from tempfile import TemporaryDirectory
from io import BytesIO
import subprocess, sys

root=Path(__file__).resolve().parent.parent
angles=[0,0,45,45,0,0,315,315,0,0,45,45,0,0,315,315]
chart={
    "angleData": angles,
    "settings":{"bpm":112,"song":"Orbit Pulse","author":"OrbitChart","offset":650,"songFilename":"pulse.wav"},
    "actions":[{"floor":8,"eventType":"SetSpeed","speedType":"Multiplier","bpmMultiplier":1.15},
               {"floor":12,"eventType":"Twirl"}]}
hits=[.65]; bpm=112; direction=1
for i in range(len(angles)-1):
    if i==8:bpm*=1.15
    if i==12:direction=-1
    sweep=(180+(angles[i]-angles[i+1])*direction)%360 or 360
    hits.append(hits[-1]+60/bpm*sweep/180)
rate=22050
samples=[0.0]*int((hits[-1]+.6)*rate)
for i,t in enumerate(hits):
    for n in range(2200):
        j=int(t*rate)+n
        f=(620 if i%4 else 808)
        samples[j]+= (math.sin(2*math.pi*f*n/rate)+.25*math.sin(2*math.pi*f*2*n/rate))*math.exp(-n/380)*.34
audio=BytesIO()
with wave.open(audio,'wb') as w:
    w.setparams((1,2,rate,0,'NONE','not compressed'))
    w.writeframes(b''.join(struct.pack('<h',int(x*32767)) for x in samples))
def pack(dst, chart, items, mode=zipfile.ZIP_DEFLATED):
    with zipfile.ZipFile(dst,'w',mode) as z:
        for name,data in dict({"Orbit Pulse/main.adofai":json.dumps(chart).encode()},**items).items():
            zipinfo=zipfile.ZipInfo(name)
            zipinfo.compress_type=mode
            z.writestr(zipinfo,data)

pack(root/'iOS/OrbitPulse.zip', chart, {"Orbit Pulse/pulse.wav":audio.getvalue()})
fixtures=root/'Tests/OrbitCoreTests/Fixtures'
fixtures.mkdir(exist_ok=True)
pack(fixtures/'unsafe-path.zip',chart,{"../outside.wav":b'invalid',"Orbit Pulse/pulse.wav":audio.getvalue()})
pack(fixtures/'symlink.zip',chart,{})
with zipfile.ZipFile(fixtures/'symlink.zip','a') as z:
    i=zipfile.ZipInfo('Orbit Pulse/pulse.wav');i.create_system=3;i.external_attr=(0o120777<<16)
    z.writestr(i,b'dangling')
broken=bytearray((root/'iOS/OrbitPulse.zip').read_bytes())
loc=broken.find(b'PK\x01\x02'); broken[loc+16]^=0x20
(fixtures/'bad-crc.zip').write_bytes(broken)
with TemporaryDirectory() as name:
    wav=Path(name)/'pulse.wav';o=Path(name)/'pulse.ogg'
    wav.write_bytes(audio.getvalue())
    subprocess.run(['ffmpeg','-y','-v','error','-i',str(wav),'-c:a','libvorbis',str(o)],check=True)
    chart['settings']['songFilename']='pulse.ogg'
    pack(fixtures/'vorbis.zip',chart,{"Orbit Pulse/pulse.ogg":o.read_bytes()},zipfile.ZIP_STORED)
    pack(fixtures/'not-vorbis.zip',chart,{"Orbit Pulse/pulse.ogg":b'not valid ogg'},zipfile.ZIP_STORED)

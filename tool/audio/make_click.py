# Generates the reference click track for the golden-trace chain (spec
# osnovni-efekt.md §14.1a). 48 kHz mono 16-bit, which is the plugin's own
# default rate, so a file run changes nothing about the DSP configuration.
#
#   python tool/audio/make_click.py
#   adb push click120_48k.wav #       /sdcard/Android/data/com.crowd.lightshow/files/golden_in.wav
#
# 120 BPM: a 58 Hz kick with a 6 ms noise transient on every beat, and a hat
# on the offbeat so the onset detector has mid-band content. Deliberately
# sterile — it is a timing reference, not music, and its own report says so.
import wave, struct, math, random
SR=48000; BPM=120; BEAT=60.0/BPM; DUR=120.0
n=int(SR*DUR); buf=[0.0]*n
for i in range(int(DUR/BEAT)):
    t0=int(i*BEAT*SR)
    # kick: 60 Hz sine with fast exp decay + noise transient
    for k in range(int(0.18*SR)):
        if t0+k>=n: break
        env=math.exp(-k/(0.045*SR))
        s=0.85*math.sin(2*math.pi*58*k/SR)*env
        if k < int(0.006*SR):
            s += 0.5*(random.random()*2-1)*math.exp(-k/(0.002*SR))
        buf[t0+k]+=s
    # hat on offbeat so the onset detector has mid content
    t1=t0+int(BEAT*SR/2)
    for k in range(int(0.04*SR)):
        if t1+k>=n: break
        buf[t1+k]+=0.25*(random.random()*2-1)*math.exp(-k/(0.006*SR))
w=wave.open('click120_48k.wav','w'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
w.writeframes(b''.join(struct.pack('<h', max(-32767,min(32767,int(v*22000)))) for v in buf))
w.close()
print('written', n, 'frames')

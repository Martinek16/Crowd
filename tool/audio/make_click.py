# Generates the reference click tracks for the golden-trace chain (spec
# osnovni-efekt.md §14.1a). 48 kHz mono 16-bit, which is the plugin's own
# default rate, so a file run changes nothing about the DSP configuration.
#
#   python tool/audio/make_click.py hat_offbeat   -> click120_48k.wav     120 s
#   python tool/audio/make_click.py kick          -> click120_kick.wav     60 s
#   python tool/audio/make_click.py kick_hat8     -> click120_kick_hat8.wav 60 s
#   python tool/audio/make_click.py phase         -> click120_ph0..7.wav   30 s each
#   python tool/audio/make_click.py ramp          -> click120to124_ramp.wav 60 s
#
#   adb push <wav> /sdcard/Android/data/com.crowd.lightshow/files/golden_in.wav
#   (run the show as usual, then pull golden_out.jsonl)
#
# 120 BPM: a 58 Hz kick with a 6 ms noise transient on every beat. Deliberately
# sterile — it is a timing reference, not music, and its own report says so.
#
# `phase` writes the same kick track eight times, each shifted by N/8 of a
# FEATURE FRAME (10.667 ms at 46.875 Hz). That is the acceptance test for the
# attack-height rule: the same click, eight sub-frame offsets, and the attack
# count and the OSF peak have to come out the same across all eight. They did
# not — see docs/lighting/OPEN.md.
#
# The RNG is seeded, so a regenerated file is bit-identical to the next one
# generated the same way. It is NOT identical to the traces committed under
# test/audio/goldens/: those were captured from an unseeded predecessor of this
# script, so their noise transients differ sample by sample. Same construction,
# different noise. A trace is the output of a DEVICE and is stored, never
# regenerated (§14.1).
import math
import random
import struct
import sys
import wave

SR = 48000
BPM = 120.0
BEAT = 60.0 / BPM
FRAME_S = 512.0 / 48000.0  # one feature frame, 10.667 ms at the plugin's rate


def kick(buf, t0):
    for k in range(int(0.18 * SR)):
        if t0 + k >= len(buf):
            break
        env = math.exp(-k / (0.045 * SR))
        s = 0.85 * math.sin(2 * math.pi * 58 * k / SR) * env
        if k < int(0.006 * SR):
            s += 0.5 * (random.random() * 2 - 1) * math.exp(-k / (0.002 * SR))
        buf[t0 + k] += s


def hat(buf, t0, gain=0.25):
    for k in range(int(0.04 * SR)):
        if t0 + k >= len(buf):
            break
        buf[t0 + k] += gain * (random.random() * 2 - 1) * math.exp(-k / (0.006 * SR))


def write(path, buf):
    w = wave.open(path, 'w')
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes(b''.join(
        struct.pack('<h', max(-32767, min(32767, int(v * 22000)))) for v in buf))
    w.close()
    print('written', path, len(buf), 'frames')


def build_ramp(dur_s, bpm0, bpm1):
    # A tempo that MOVES. A perfectly periodic click cannot tell a grid that
    # follows the music from one that free-wheels: on it the phase corrector
    # never runs, and a mechanism that never runs is not tested.
    #
    # Linear in BPM, so the beat times come from integrating the rate:
    # phase(t) = integral of bpm(t)/60, and a beat falls at every whole phase.
    n = int(SR * dur_s)
    buf = [0.0] * n
    phase = 0.0
    next_beat = 0.0
    step = 1.0 / SR
    for i in range(n):
        t = i * step
        bpm = bpm0 + (bpm1 - bpm0) * t / dur_s
        phase += bpm / 60.0 * step
        if phase >= next_beat:
            kick(buf, i)
            next_beat += 1.0
    return buf


def build(dur_s, hats, offset_s=0.0):
    n = int(SR * dur_s)
    buf = [0.0] * n
    i = 0
    while True:
        t0 = int((i * BEAT + offset_s) * SR)
        if t0 >= n:
            break
        kick(buf, t0)
        if hats == 'offbeat':
            hat(buf, t0 + int(BEAT * SR / 2))
        elif hats == 'eighths':
            hat(buf, t0)
            hat(buf, t0 + int(BEAT * SR / 2))
        i += 1
    return buf


def main():
    variant = sys.argv[1] if len(sys.argv) > 1 else 'hat_offbeat'
    random.seed(120)
    if variant == 'hat_offbeat':
        write('click120_48k.wav', build(120.0, 'offbeat'))
    elif variant == 'kick':
        write('click120_kick.wav', build(60.0, None))
    elif variant == 'kick_hat8':
        write('click120_kick_hat8.wav', build(60.0, 'eighths'))
    elif variant == 'ramp':
        write('click120to124_ramp.wav', build_ramp(60.0, 120.0, 124.0))
    elif variant == 'phase':
        for i in range(8):
            random.seed(120)
            write('click120_ph%d.wav' % i,
                  build(30.0, None, offset_s=i * FRAME_S / 8.0))
    else:
        print('unknown variant: %s' % variant)
        sys.exit(2)


main()

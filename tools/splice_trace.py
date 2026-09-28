"""Builds the step-2 test traces from REAL golden traces (device-captured
features), so every field the analyzer reads is a real one — the native
front end simulator (tools/native_sim.dart) only reproduces the tempo /
onset fields, not bands, rms or flux.

    python tools/splice_trace.py          # writes tools/results/s*.golden.jsonl

Signals (each with a <name>.truth.json in tools/results):
  s1_chords_room    b3_124_house kept for 400 ms every 2 bars; the rest is
                    ROOM TONE (rms 0.02, flat low bands, OSF 0.08, no isBeat) —
                    the Highway to Hell intro: a chord, then a room that is not
                    digitally silent. Native tempo fields keep running, as the
                    PLL does on the phone.
  s1_chords_silent  the same with digital silence (rms 0.0005) between chords.
  s2_drums_enter    n3_speech for 30 s (an intro with onsets but no beat),
                    then b3_124_house from 30 s.
  s3_vocal_only     n3_speech as is.
  s4_steady_kick    a3_128_plain as is.
  s5_field_drums    field_2def 968–1086 s: the longest stretch with beat
                    presence >= 0.5 in the owner's own set (real drums through
                    the phone microphone).
Needs the source goldens in tools/results (b3_124_house, n3_speech,
a3_128_plain, field_2def) and the WAVs b3_124_house / n3_speech in
tools/signals. It also writes s1_* / s2_* WAVs there; then

    EMIT=1 TAG=.sim SIGNALS=s1,s2 flutter test tools/native_sim.dart

replaces the native fields of those traces with what the native front end
computes on the spliced AUDIO (tools/results/<name>.sim.golden.jsonl).
"""
import array
import json
import os
import random
import wave

R = os.path.join(os.path.dirname(__file__), 'results')
SIG = os.path.join(os.path.dirname(__file__), 'signals')
RATE = 48000
T0_MS = 21  # first feature frame of a file run


def read_wav(name):
    w = wave.open(os.path.join(SIG, name + '.wav'))
    assert w.getnchannels() == 1 and w.getsampwidth() == 2 and w.getframerate() == RATE
    a = array.array('h')
    a.frombytes(w.readframes(w.getnframes()))
    return a


def write_wav(name, samples):
    w = wave.open(os.path.join(SIG, name + '.wav'), 'wb')
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(RATE)
    w.writeframes(samples.tobytes())
    w.close()


def gate_wav(room):
    """The same gating as [chords], in the audio: the native front end has to
    see the silence to react to a chord after it the way a phone does (its
    running maximum decays, so the chord comes back as a strong onset)."""
    src = read_wav('b3_124_house')
    rnd = random.Random(20260928)
    every = 8 * 60000 / 124
    out = array.array('h', [0] * len(src))
    for i, v in enumerate(src):
        rel = i * 1000 / RATE - T0_MS
        k = int(rel // every) if rel >= 0 else -1
        if k >= 1 and rel - k * every < 400:
            out[i] = v
        elif room:
            out[i] = int(max(-32767, min(32767, rnd.gauss(0, 0.02) * 32767)))
    return out


def enter_wav():
    speech = read_wav('n3_speech')
    house = read_wav('b3_124_house')
    cut = int((30000 + T0_MS) * RATE / 1000)
    return array.array('h', list(speech[:cut]) + list(house[cut:]))


def load(name):
    return [json.loads(l) for l in open(os.path.join(R, name + '.golden.jsonl'))
            if l.strip()]


def feats(rows):
    return [r for r in rows if r.get('type') == 'features']


def write(name, rows, truth):
    with open(os.path.join(R, name + '.golden.jsonl'), 'w') as f:
        for r in rows:
            f.write(json.dumps(r) + '\n')
    with open(os.path.join(R, name + '.truth.json'), 'w') as f:
        json.dump(truth, f)
    print(name, len(rows), 'frames', truth)


def quiet(fr, room):
    q = dict(fr)
    lvl = 0.02 if room else 0.0005
    q['rms'] = lvl
    q['peak'] = lvl * 1.4
    q['env'] = lvl * 2.5
    q['onset'] = 0.0
    q['spectralFlux'] = 0.0
    q['bands'] = [0.04, 0.04, 0.03, 0.02, 0.01, 0.01] if room else [0.0] * 6
    q['nativeOsf'] = 0.08 if room else 0.0
    q['nativeIsBeat'] = False
    q['bassRaw'] = 0.0
    return q


def chords(room):
    src = feats(load('b3_124_house'))
    t0 = src[0]['t']
    beat = 60000 / 124
    every = 8 * beat
    hits = []
    out = []
    for fr in src:
        rel = fr['t'] - t0
        k = int(rel // every)
        start = k * every
        if rel - start < 400 and k >= 1:
            if not hits or hits[-1] != start:
                hits.append(start)
            out.append(fr)
        else:
            out.append(quiet(fr, room))
    return out, {'bpm': 124, 'hits_ms': hits, 'hit_len_ms': 400}


def drums_enter():
    speech = feats(load('n3_speech'))
    house = feats(load('b3_124_house'))
    h0 = house[0]['t']
    s0 = speech[0]['t']
    out = [dict(fr, t=fr['t'] - s0 + h0) for fr in speech if fr['t'] - s0 < 30000]
    out += [fr for fr in house if fr['t'] - h0 >= 30000]
    return out, {'bpm': 124, 'drums_at_ms': 30000}


def field_drums():
    src = feats(load('field_2def'))
    t0 = src[0]['t']
    out = [fr for fr in src if 968000 <= fr['t'] - t0 < 1086000]
    return out, {'from_s': 968, 'to_s': 1086, 'source': 'field_2def'}


if __name__ == '__main__':
    write_wav('s1_chords_room', gate_wav(room=True))
    write_wav('s1_chords_silent', gate_wav(room=False))
    write_wav('s2_drums_enter', enter_wav())
    rows, truth = chords(room=True)
    write('s1_chords_room', rows, truth)
    rows, truth = chords(room=False)
    write('s1_chords_silent', rows, truth)
    rows, truth = drums_enter()
    write('s2_drums_enter', rows, truth)
    write('s3_vocal_only', feats(load('n3_speech')), {'type': 'speech'})
    write('s4_steady_kick', feats(load('a3_128_plain')), {'bpm': 128})
    rows, truth = field_drums()
    write('s5_field_drums', rows, truth)

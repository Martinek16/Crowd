"""Synthetic MUSIC with exact truth: the cases where the show is weak.

    tools/corpus/.venv/Scripts/python tools/corpus/gen_music.py               # all 14
    tools/corpus/.venv/Scripts/python tools/corpus/gen_music.py --only waltz_90,jump_100_140

Owner, 2026-10-02: "with a clear beat it works well. Weak: parts with no clear beat — just
music, guitar, piano — and when the tempo rises or falls: where is the limit for changing.
First rule: the effect must not change if nothing happened. Make musical sequences that are
actually possible in music, exaggerate a bit so it surely works, but not too much."

Instruments are plausible, not samples: Karplus-Strong strings (fingerpicked, strummed,
muted "chuck", bass), a piano from inharmonic decaying partials with a two-stage decay,
detuned unison and a hammer thump, a formant voice ("ah"/"oo") with delayed vibrato, a
detuned pad, and the gen_transitions kick/hat/snare. Every track goes through one room
(noise-convolution reverb, 0.6-1.4 s) and gets a room-tone floor ~55 dB under the peak.
Players are humanised (piano/guitar sd 5 ms, drums sd 2 ms); `events` records the times
actually played.

Truth, written to corpus/synth_mus_<name>/:
  overrides.json  beats, downbeats, segments, sections, events (make reference keeps them)
  reference.json  the same, built here directly (no tracker run needed; `make reference`
                  only adds reference.png and gives an identical truth)
  `beats`   EVERY beat of the meter, integrated from the per-beat tempo (also in no_pulse;
            metrics.py only reads beats inside pulse segments)
  `segments` pulse only where a drum (or the strummed guitar's muted backbeat "chuck")
            marks the main beat; piano, picked guitar, arpeggios, pads, voice = no_pulse
  `events`  every note / chord / strum / drum onset, merged within 30 ms (a chord or a
            kick+hat+bass on one beat is ONE event) — for "no change without an event".

Deterministic per track seed, 48 kHz mono 16-bit. Audio stays local (corpus/README.md).
"""
import argparse
import hashlib
import json
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import fftconvolve, lfilter

sys.path.insert(0, str(Path(__file__).parent))
from gen_transitions import ROOT, SR, hat, kick, mix, snare, write  # noqa: E402
from make_reference import (LAG_SLACK, MIN_SEG_S, PULSE_ACF, PULSE_ENERGY,  # noqa: E402
                            STEP_S, VERSION, WIN_S)

SRC = "tools/corpus/gen_music.py"


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


# ── instruments ─────────────────────────────────────────────────────────────
_piano_cache = {}


def piano_note(m, dur, vel):
    """One piano key: inharmonic partials, prompt + after-sound decay, two detuned strings,
    damper at `dur`. Cached on (key, dur, vel) quantised."""
    key = (m, round(dur, 1), round(vel, 2))
    if key in _piano_cache:
        return _piano_cache[key]
    _, dur, vel = key
    f = hz(m)
    n = int((dur + 0.4) * SR)
    t = np.arange(n) / SR
    y = np.zeros(n)
    bright = 0.45 + 0.4 * vel
    for k in range(1, min(16, int(SR / 2.2 / f)) + 1):
        fk = k * f * np.sqrt(1 + 0.0004 * k * k)
        a = bright ** (k - 1) / k ** 0.7
        tf = 0.35 * (262 / f) ** 0.5 / (1 + 0.2 * k)
        ts = 2.5 * (262 / f) ** 0.6 / (1 + 0.15 * k)
        env = 0.6 * np.exp(-t / tf) + 0.4 * np.exp(-t / ts)
        y += a * env * (np.sin(2 * np.pi * fk * t) + 0.8 * np.sin(2 * np.pi * fk * 1.0007 * t + k))
    y *= np.minimum(1, t / 0.002)
    off = t > dur
    y[off] *= np.exp(-(t[off] - dur) / 0.09)
    y *= vel / 6.0
    _piano_cache[key] = y
    return y


def pluck(f, dur, vel, rng, t60=2.5, bright=0.6):
    """Karplus-Strong string, vectorised one period at a time. The two-tap average adds half a
    sample, so the loop is p + 0.5 samples: pitch within half a sample (<= 0.5 % below 500 Hz,
    <= 0.9 % at 880 Hz)."""
    p = max(2, int(round(SR / f - 0.5)))
    n = int(dur * SR)
    exc = rng.standard_normal(p)
    a = 0.85 - 0.7 * bright * vel          # softer pluck = darker excitation
    exc = lfilter([1 - a], [1, -a], exc)
    exc -= np.roll(exc, max(1, int(p * 0.14)))  # pick position comb
    exc -= exc.mean()
    y = np.zeros(n + p + 1)
    y[1:p + 1] = exc
    rho = 10 ** (-3 * (p / SR) / t60)
    for s in range(p + 1, n + p + 1, p):
        e = min(s + p, n + p + 1)
        y[s:e] = rho * 0.5 * (y[s - p:e - p] + y[s - p - 1:e - p - 1])
    out = y[1:n + 1]
    tail = int(0.06 * SR)
    out[-tail:] *= np.linspace(1, 0, tail)
    return out * vel / (np.max(np.abs(out[:p * 4])) + 1e-9) * 0.5


FORMANTS = {"ah": ((730, 90, 1.0), (1090, 110, 0.5), (2440, 160, 0.25)),
            "oo": ((300, 60, 1.0), (870, 90, 0.3), (2240, 160, 0.08))}


def voice(f0, dur, vel, rng, vowel="ah"):
    """Sung note: harmonic source shaped by three formants, scoop into pitch, vibrato that
    starts after 0.3 s, soft 90 ms attack, breath noise."""
    n = int((dur + 0.25) * SR)
    t = np.arange(n) / SR
    vib = 1 + 0.013 * np.sin(2 * np.pi * 5.2 * t + rng.uniform(0, 6)) * np.clip((t - 0.3) / 0.4, 0, 1)
    scoop = 1 - 0.03 * np.exp(-t / 0.05)
    ph = 2 * np.pi * np.cumsum(f0 * vib * scoop) / SR
    y = np.zeros(n)
    for k in range(1, int(4000 / f0) + 1):
        fk = k * f0
        g = sum(a / (1 + ((fk - fc) / bw) ** 2) for fc, bw, a in FORMANTS[vowel])
        y += g / k ** 0.6 * np.sin(k * ph)
    env = np.clip(t / 0.09, 0, 1) ** 2 * np.where(t > dur, np.exp(-(t - dur) / 0.08), 1.0)
    breath = lfilter([0.3], [1, -0.7], rng.standard_normal(n)) * 0.02
    return (y / 3 + breath) * env * vel


def pad_chord(ms, dur, vel, rng):
    n = int((dur + 1.0) * SR)
    t = np.arange(n) / SR
    y = np.zeros(n)
    for m in ms:
        for det in (0.997, 1.003):
            f = hz(m) * det
            ph0 = rng.uniform(0, 6)
            for k in range(1, 7):
                y += np.exp(-k / 2.5) / k * np.sin(2 * np.pi * f * k * t + ph0 * k)
    env = np.clip(t / 0.9, 0, 1) * np.where(t > dur, np.exp(-(t - dur) / 0.35), 1.0)
    return y * env * vel / (3 * len(ms))


def chuck(rng, vel):
    """Muted strum: the strings choked by the palm + the scrape — the acoustic player's snare."""
    n = int(0.09 * SR)
    t = np.arange(n) / SR
    x = lfilter([1, -1], [1, -0.6], rng.standard_normal(n)) * np.exp(-t / 0.018)
    thud = np.sin(2 * np.pi * 140 * t) * np.exp(-t / 0.02)
    return (0.5 * x + 0.5 * thud) * vel


def brush(rng, vel):
    n = int(0.18 * SR)
    t = np.arange(n) / SR
    x = lfilter([1, -1], [1, -0.3], rng.standard_normal(n))
    return x * np.minimum(1, t / 0.01) * np.exp(-t / 0.05) * 0.35 * vel


def crash(rng):
    n = int(1.6 * SR)
    t = np.arange(n) / SR
    return np.diff(np.concatenate([[0], rng.standard_normal(n)])) * np.exp(-t / 0.45) * 0.25


def ohat(rng):
    n = int(0.2 * SR)
    t = np.arange(n) / SR
    return np.diff(np.concatenate([[0], rng.standard_normal(n)])) * np.exp(-t / 0.07) * 0.3


# ── chords (MIDI) ────────────────────────────────────────────────────────────
PIANO = {"C": (36, (60, 64, 67)), "Am": (45, (60, 64, 69)), "F": (41, (60, 65, 69)),
         "G": (43, (59, 62, 67)), "Em": (40, (59, 64, 67)), "G/B": (47, (59, 62, 67)),
         "Dm": (38, (57, 62, 65)), "E": (40, (59, 64, 68))}
GUITAR = {"G": (43, 47, 50, 55, 59, 67), "D": (50, 57, 62, 66), "Em": (40, 47, 52, 55, 59, 64),
          "C": (48, 52, 55, 60, 64), "Am": (45, 52, 57, 60, 64), "F": (41, 48, 53, 57, 60, 65),
          "E": (40, 47, 52, 56, 59, 64), "Dm": (50, 57, 62, 65)}
SCALE_C = (60, 62, 64, 65, 67, 69, 71, 72, 74, 76)


# ── a track ──────────────────────────────────────────────────────────────────
class Track:
    def __init__(self, name, seed, max_s=110.0):
        self.name = name
        self.rng = np.random.default_rng(seed)
        self.y = np.zeros(int(max_s * SR))
        self.events, self.beats, self.downbeats = [], [], []
        self.segments, self.sections = [], []

    def grid(self, t0, n, bpm):
        """n beats from t0, beat k lasting 60/bpm(k, t_k). Returns n+1 times (the last is the
        end) and appends the first n to the truth."""
        out = [t0]
        for k in range(n):
            out.append(out[-1] + 60.0 / bpm(k, out[-1]))
        self.beats += out[:n]
        return out

    def at(self, g, x):
        """Time at beat position x (float) on grid g."""
        k = min(int(x), len(g) - 2)
        return g[k] + (x - k) * (g[k + 1] - g[k])

    def play(self, sig, t, gain=1.0, jit=0.005):
        t = t + float(np.clip(self.rng.normal(0, jit), -2.5 * jit, 2.5 * jit)) if jit else t
        mix(self.y, sig, max(0.0, t), gain)
        self.events.append(max(0.0, t))
        return t

    # composite players
    def piano_chord(self, t, name, vel, dur, bass=True, rh=True):
        t = t + float(np.clip(self.rng.normal(0, 0.005), -0.012, 0.012))
        b, notes = PIANO[name]
        if bass:
            mix(self.y, piano_note(b, dur, vel * 0.9), t)
            mix(self.y, piano_note(b + 12, dur, vel * 0.5), t)
        if rh:
            for m in notes:
                mix(self.y, piano_note(m, dur, vel * self.rng.uniform(0.85, 1.0)), t + self.rng.uniform(0, 0.006))
        self.events.append(t)
        return t

    def strum(self, t, name, vel, down=True, ring=1.2, mute=False):
        t = t + float(np.clip(self.rng.normal(0, 0.005), -0.012, 0.012))
        strings = GUITAR[name] if down else GUITAR[name][::-1][:4]
        gap = 0.009 if down else 0.007
        for i, m in enumerate(strings):
            v = vel * self.rng.uniform(0.75, 1.0) * (1.0 if down else 0.65)
            mix(self.y, pluck(hz(m), ring if not mute else 0.12, v, self.rng,
                              t60=2.0 if not mute else 0.06, bright=0.75), t + i * gap)
        self.events.append(t)
        return t

    def drums(self, g, k, style, gain=1.0):
        """One beat k of a kit on grid g. style: rock | house | half | light | waltz."""
        r, b = self.rng, k
        t, nxt = g[k], g[k + 1]
        d = nxt - t
        pos = b % 4
        if style == "rock":
            if pos in (0, 2):
                self.play(kick(int(0.4 * SR)), t, 0.9 * gain, 0.002)
            if pos in (1, 3):
                self.play(snare(int(0.25 * SR), r), t, 0.6 * gain, 0.002)
            if pos == 2:
                self.play(kick(int(0.4 * SR)), t + d / 2, 0.6 * gain, 0.002)
            for i in range(2):
                self.play(hat(int(0.05 * SR), r), t + i * d / 2, (0.4 if i == 0 else 0.28) * gain, 0.002)
        elif style == "house":
            self.play(kick(int(0.4 * SR)), t, 1.0 * gain, 0.0)
            if pos in (1, 3):
                self.play(snare(int(0.2 * SR), r), t, 0.45 * gain, 0.0)
            self.play(ohat(r), t + d / 2, 0.5 * gain, 0.0)
        elif style == "half":
            if pos == 0:
                self.play(kick(int(0.4 * SR)), t, 1.0 * gain, 0.002)
            if pos == 2:
                self.play(snare(int(0.3 * SR), r), t, 0.75 * gain, 0.002)
            for i in range(2):
                self.play(hat(int(0.05 * SR), r), t + i * d / 2, (0.35 if i == 0 else 0.25) * gain, 0.002)
        elif style == "light":
            if pos in (0, 2):
                self.play(kick(int(0.4 * SR)), t, 0.55 * gain, 0.003)
            if pos in (1, 3):
                self.play(brush(r, 1.0), t, 0.9 * gain, 0.003)
                self.play(snare(int(0.15 * SR), r), t, 0.2 * gain, 0.003)
            for i in range(2):
                self.play(hat(int(0.04 * SR), r), t + i * d / 2, (0.22 if i == 0 else 0.14) * gain, 0.003)

    def bass(self, t, m, dur, vel=0.8):
        self.play(pluck(hz(m), dur, vel, self.rng, t60=1.2, bright=0.25), t, 0.9, 0.003)

    def fill(self, g, k):
        """Snare fill on beat k: four 16ths, crescendo (what a drummer plays into an entry)."""
        d = g[k + 1] - g[k]
        for i in range(4):
            self.play(snare(int(0.15 * SR), self.rng), g[k] + i * d / 4, 0.3 + 0.12 * i, 0.002)

    def seg(self, t0, t1, label):
        self.segments.append([round(t0, 3), round(t1, 3), label])

    # ── output ──────────────────────────────────────────────────────────────
    def finish(self, notes, rt60=0.9, wet=0.3, tail=2.5):
        r = self.rng
        loud = np.nonzero(np.abs(self.y) > 1e-4 * np.max(np.abs(self.y)))[0][-1] / SR
        dur = max(max(self.events) + tail, loud + 0.3)
        y = self.y[:int(dur * SR)]
        n_ir = int(rt60 * SR)
        ti = np.arange(n_ir) / SR
        ir = lfilter([0.4], [1, -0.6], r.standard_normal(n_ir)) * np.exp(-6.91 * ti / rt60)
        ir[:int(0.012 * SR)] = 0.0
        ir /= np.sqrt(np.sum(ir ** 2))
        y = y + wet * fftconvolve(y, ir)[:len(y)]
        y = y / (np.max(np.abs(y)) + 1e-9) * 0.7
        floor = lfilter([0.06], [1, -0.94], r.standard_normal(len(y))) + 0.15 * r.standard_normal(len(y))
        y = y + floor / np.sqrt(np.mean(floor ** 2)) * 0.7 * 10 ** (-55 / 20)
        dur = round(len(y) / SR, 3)
        ev = []
        for e in sorted(self.events):
            if e < dur and (not ev or e - ev[-1] > 0.030):
                ev.append(e)
        ev = [round(e, 4) for e in ev]
        beats = [round(b, 4) for b in self.beats if b < dur]
        downs = [round(b, 4) for b in self.downbeats if b < dur]
        self.segments[-1][1] = dur
        if self.sections:
            self.sections[-1][1] = dur
        extra = {"downbeats": downs, "events": ev}
        if self.sections:
            extra["sections"] = self.sections
        write(self.name, y, beats, [tuple(s) for s in self.segments], notes, source=SRC, extra=extra)
        d = ROOT / "corpus" / self.name
        wav = d / "audio.wav"
        ref = {
            "version": VERSION,
            "audio_sha256": hashlib.sha256(wav.read_bytes()).hexdigest(),
            "duration_s": dur,
            "tracker": f"exact ({SRC})",
            "rules": {"win_s": WIN_S, "step_s": STEP_S, "pulse_acf": PULSE_ACF,
                      "pulse_energy": PULSE_ENERGY, "min_seg_s": MIN_SEG_S, "lag_slack_frames": LAG_SLACK},
            "beats": beats,
            "downbeats": downs,
            "segments": [{"start": float(a), "end": float(b), "label": lab} for a, b, lab in self.segments],
        }
        if self.sections:
            ref["sections"] = [{"start": float(a), "end": float(b), "kind": k} for a, b, k in self.sections]
        ref["events"] = ev
        ref["overrides_applied"] = ["beats", "downbeats", "segments", "events"] + (["sections"] if self.sections else [])
        (d / "reference.json").write_text(json.dumps(ref, indent=1) + "\n", encoding="utf-8")
        a = sf.read(wav)[0]
        rms = 20 * np.log10(np.sqrt(np.mean(a ** 2)) + 1e-12)
        pk = 20 * np.log10(np.max(np.abs(a)) + 1e-12)
        pulse_s = sum(e - b for b, e, lab in self.segments if lab == "pulse")
        print(f"    rms {rms:6.1f} dBFS  peak {pk:5.1f} dBFS  events {len(ev):4d}  "
              f"pulse {pulse_s:5.1f}/{dur:5.1f} s")


def const(bpm):
    return lambda k, t: bpm


# ── the 14 tracks ────────────────────────────────────────────────────────────
def piano_chords_80():
    s = Track("synth_mus_piano_chords_80", 1001)
    g = s.grid(0.5, 28 * 4, const(80))
    prog = ["C", "Am", "F", "G"]
    for bar in range(28):
        s.downbeats.append(g[bar * 4])
        ch = prog[bar % 4]
        last = bar == 27
        hits = [0] if last else ([0, 2] if 12 <= bar < 24 else [0, 1, 2, 3])
        for b in hits:
            k = bar * 4 + b
            dur = 4.0 if last else (g[k + (2 if len(hits) == 2 else 1)] - g[k]) * 0.95
            s.piano_chord(g[k], ch, (0.8 if b == 0 else 0.62) * s.rng.uniform(0.92, 1.08), dur, bass=b == 0)
    s.seg(0, 0, "no_pulse")
    s.finish("Solo piano, 80 BPM 4/4, I-vi-IV-V. Bars 1-12 a chord on every beat (bass on 1, beat 1 "
             "accented), bars 13-24 a chord every half bar, bars 25-28 every beat again, last chord held. "
             "No percussion: no_pulse throughout (harmonic attacks only, SPEC R1). The show should go calm "
             "on the 80 grid (>= 4 beats apart) or stand; a swap per chord is a violation.", rt60=1.3, wet=0.35)


def guitar_fingerpick_96():
    s = Track("synth_mus_guitar_fingerpick_96", 1002)
    g = s.grid(0.4, 32 * 4, const(96))
    prog = ["Am", "F", "C", "G"]
    for bar in range(32):
        s.downbeats.append(g[bar * 4])
        v = GUITAR[prog[(bar // 2) % 4]]
        pat = [v[0], v[3], v[2], v[4], v[1], v[3], v[2], v[-1]]
        for i, m in enumerate(pat):
            vel = (0.85 if i % 2 == 0 else 0.6) * s.rng.uniform(0.85, 1.05)
            s.play(pluck(hz(m), 1.6, vel, s.rng, t60=2.2 if i % 2 == 0 else 1.6, bright=0.55),
                   s.at(g, bar * 4 + i / 2), 0.8)
    s.seg(0, 0, "no_pulse")
    s.finish("Fingerpicked steel-string guitar, 96 BPM, straight 8ths (thumb on the beats slightly "
             "louder, alternating bass), Am-F-C-G two bars each, notes ring over. No percussion: "
             "no_pulse (an arpeggio is not a pulse, as in gen_songs). Tests the 'just guitar' case: "
             "192 note onsets/min must not become 192 swaps/min.", rt60=1.0, wet=0.3)


def guitar_strum_110():
    s = Track("synth_mus_guitar_strum_110", 1003)
    g = s.grid(0.4, 32 * 4, const(110))
    prog = ["G", "D", "Em", "C"]
    for bar in range(32):
        s.downbeats.append(g[bar * 4])
        ch = prog[bar % 4]
        for i in range(8):
            t = s.at(g, bar * 4 + i / 2)
            beat = i // 2
            if i % 2 == 0 and beat in (1, 3):
                t = s.strum(t, ch, 0.35, down=True, mute=True)
                mix(s.y, chuck(s.rng, 1.0), t, 0.4)
            elif i % 2 == 0:
                s.strum(t, ch, 0.8, down=True)
            else:
                s.strum(t, ch, 0.45, down=False, ring=0.6)
    s.seg(0, 0, "pulse")
    s.finish("Strummed acoustic guitar, 110 BPM, down-up 8ths, G-D-Em-C. Beats 2 and 4 are a palm-muted "
             "percussive 'chuck' (choked strings + scrape), beats 1 and 3 open down-strums. Labelled PULSE: "
             "the chuck is a percussive backbeat at the main-beat rate, the role a snare plays, and it is how "
             "a solo acoustic player carries a song (people clap along). Without the chuck it would be "
             "no_pulse; that variant is fingerpick_96 / band_drums_inout_120.", rt60=0.8, wet=0.25)


def piano_rubato_72():
    s = Track("synth_mus_piano_rubato_72", 1004)
    n = 20 * 4
    ph1, ph2 = s.rng.uniform(0, 6, 2)

    def bpm(k, t):
        drift = np.clip(0.7 * np.sin(2 * np.pi * k / 23 + ph1) + 0.3 * np.sin(2 * np.pi * k / 9 + ph2), -1, 1)
        rit = 1 - 0.3 * np.clip((k - (n - 12)) / 11, 0, 1)
        return 72 * (1 + 0.08 * drift) * rit

    g = s.grid(0.5, n, bpm)
    prog = ["C", "G/B", "Am", "Em", "F", "C", "Dm", "G"]
    rhythms = [[0, 1, 2, 3], [0, 2], [0, 1.5, 2, 3], [0, 2.5, 3], [0, 1, 2]]
    mel = 4
    for bar in range(20):
        s.downbeats.append(g[bar * 4])
        ch = prog[bar % 8]
        k = bar * 4
        s.piano_chord(g[k], ch, 0.6, g[k + 2] - g[k], rh=False)
        for b in (1, 2, 3):
            s.piano_chord(g[k + b], ch, 0.32, g[k + b + 1] - g[k + b], bass=False)
        for x in rhythms[int(s.rng.integers(len(rhythms)))]:
            mel = int(np.clip(mel + s.rng.integers(-2, 3), 0, len(SCALE_C) - 1))
            s.play(piano_note(SCALE_C[mel] + 12, 0.9, s.rng.uniform(0.6, 0.8)), s.at(g, k + x), 1.0)
    end = g[n]
    s.downbeats.append(end)
    s.beats.append(end)
    s.piano_chord(end, "C", 0.7, 5.0)
    s.play(piano_note(72 + 12, 5.0, 0.7), end + 0.03, 1.0)
    s.seg(0, 0, "no_pulse")
    s.finish("Rubato piano ballad around 72 BPM: the tempo drifts +-8 % (two slow sines, per beat), the "
             "last 3 bars ritardando to ~50 BPM, then a held final chord (fermata). LH bass on 1, soft chord "
             "on 2-3-4, RH melody in mixed rhythms. no_pulse throughout (no percussion). Exact beats are the "
             "integrated per-beat tempo.", rt60=1.4, wet=0.38)


def pad_vocal_60():
    s = Track("synth_mus_pad_vocal_60", 1005)
    n = 80
    g = s.grid(0.5, n + 8, const(60))
    for bar in range(0, n // 4):
        s.downbeats.append(g[bar * 4])
    pads = [(57, 60, 64), (53, 57, 60), (48, 55, 64), (55, 59, 62)]
    for i, k in enumerate(range(0, n, 8)):
        s.play(pad_chord(pads[i % 4], 8.0, 0.8, s.rng), g[k], 1.0, 0.0)
    k = 2
    scale = (64, 67, 69, 71, 72, 74, 76)
    while k < n - 4:
        for _ in range(int(s.rng.integers(3, 5))):
            ln = int(s.rng.choice([2, 3, 4]))
            if k + ln > n:
                break
            s.play(voice(hz(int(s.rng.choice(scale))), ln * 0.95, 0.9, s.rng, "ah" if s.rng.random() < 0.6 else "oo"),
                   g[k], 0.55, 0.02)
            k += ln
        k += int(s.rng.choice([2, 4]))
    s.seg(0, 0, "no_pulse")
    s.finish("Sustained pad (chord change every 8 s, 0.9 s swell) + a slow sung line (formant voice, "
             "notes of 2-4 beats at 60 BPM, rests between phrases): an event only every 2-4 s. no_pulse. "
             "Almost nothing happens; the show should stand or change very slowly on the 60 grid.",
             rt60=1.3, wet=0.35, tail=3.0)


def room_isolated_chords():
    s = Track("synth_mus_room_isolated_chords", 1006)
    g = s.grid(10.0, 15 * 4, const(60))
    prog = ["C", "Am", "F", "G", "Em", "Am", "Dm", "G"]
    for i in range(15):
        s.downbeats.append(g[i * 4])
        s.piano_chord(g[i * 4], prog[i % 8], s.rng.uniform(0.55, 0.9), 3.2)
    s.seg(0, 0, "no_pulse")
    s.finish("10 s of room tone only (-55 dB under the peak), then a single piano chord every 4 s "
             "(15 chords, damped after 3.2 s). Nominal meter: whole notes at 60 BPM from 10 s (beats are "
             "that grid). no_pulse. Tests 'no change if nothing happened': AutoGain lifting the room tone "
             "and isolated loud chords must not drive swaps (SPEC R1: never a swap on an isolated "
             "transient).", rt60=1.2, wet=0.35, tail=4.0)


def band_drums_inout_120():
    s = Track("synth_mus_band_drums_inout_120", 1007)
    bars = 48
    g = s.grid(0.5, bars * 4, const(120))
    prog = ["Am", "F", "C", "G"]
    drum_bars = set(range(16, 32)) | set(range(40, 48))
    for bar in range(bars):
        s.downbeats.append(g[bar * 4])
        ch = prog[bar % 4]
        v = GUITAR[ch]
        pat = [v[0], v[3], v[2], v[4], v[1], v[3], v[2], v[-1]]
        for i, m in enumerate(pat):
            s.play(pluck(hz(m), 1.2, (0.75 if i % 2 == 0 else 0.55) * s.rng.uniform(0.9, 1.05), s.rng,
                         t60=1.8, bright=0.55), s.at(g, bar * 4 + i / 2), 0.6)
        for b in (0, 2):
            s.piano_chord(g[bar * 4 + b], ch, 0.55 if b == 0 else 0.45, (g[bar * 4 + b + 2] - g[bar * 4 + b]) * 0.9, bass=False)
        if bar in drum_bars:
            if bar - 1 not in drum_bars:
                s.play(crash(s.rng), g[bar * 4], 0.8, 0.002)
            for b in range(4):
                s.drums(g, bar * 4 + b, "rock", 0.75)
            for b in (0, 2):
                s.bass(g[bar * 4 + b], PIANO[ch][0], (g[1] - g[0]) * 1.9, 0.6)
        elif bar + 1 in drum_bars:
            s.fill(g, bar * 4 + 3)
    for a, b, lab in [(0, 16, "no_pulse"), (16, 32, "pulse"), (32, 40, "no_pulse"), (40, 48, "pulse")]:
        s.seg(g[a * 4], g[b * 4], lab)
        s.sections.append([round(g[a * 4], 3), round(g[b * 4], 3), "breakdown" if lab == "no_pulse" else "verse"])
    s.segments[0][0] = 0.0
    s.sections[0][0] = 0.0
    s.finish("Band, 120 BPM, Am-F-C-G. Fingerpicked guitar + piano (chords on 1 and 3) throughout. Bars "
             "1-16 no drums (no_pulse), a one-beat snare fill, drums (rock beat) + bass + crash enter at bar 17 "
             "(pulse), leave at bar 33 for 8 bars (no_pulse), fill, back at bar 41 (pulse). Sections use "
             "gen_songs kinds: breakdown = no drums, verse = drums.", rt60=0.8, wet=0.25)


def accel_90_120():
    s = Track("synth_mus_accel_90_120", 1008)
    n = (2 + 32 + 4) * 4

    def bpm(k, t):
        return 90 + 30 * np.clip((k - 8) / (32 * 4), 0, 1)

    g = s.grid(0.4, n, bpm)
    prog = ["G", "Em", "C", "D"]
    for bar in range(n // 4):
        s.downbeats.append(g[bar * 4])
        ch = prog[bar % 4]
        for i in range(8):
            t = s.at(g, bar * 4 + i / 2)
            s.strum(t, ch, 0.7 if i % 2 == 0 else 0.4, down=i % 2 == 0, ring=0.7)
        for b in range(4):
            s.drums(g, bar * 4 + b, "light")
    s.seg(0, 0, "pulse")
    s.finish("Live band accelerando: strummed acoustic guitar (down-up 8ths) + light kit (kick 1 and 3, "
             "brush/snare 2 and 4, soft 8th hats). 2 bars at 90, then +30 BPM linearly per beat over 32 bars "
             "(~0.94 BPM per bar), 4 bars at 120. Pulse throughout. Tests how far the grid follows a slow "
             "tempo change.", rt60=0.8, wet=0.25)


def rit_128_100():
    s = Track("synth_mus_rit_128_100", 1009)
    n = (8 + 16 + 12) * 4

    def bpm(k, t):
        return 128 - 28 * np.clip((k - 32) / 64, 0, 1)

    g = s.grid(0.4, n, bpm)
    roots = [45, 41, 36, 43]
    pads = [(57, 60, 64), (53, 57, 60), (48, 55, 64), (55, 59, 62)]
    for bar in range(n // 4):
        s.downbeats.append(g[bar * 4])
        if bar % 2 == 0:
            mix(s.y, pad_chord(pads[(bar // 2) % 4], g[min(n, bar * 4 + 8)] - g[bar * 4], 0.5, s.rng),
                g[bar * 4])
        for b in range(4):
            s.drums(g, bar * 4 + b, "rock")
            s.bass(g[bar * 4 + b], roots[bar % 4], (g[bar * 4 + b + 1] - g[bar * 4 + b]) * 0.9, 0.7)
    s.seg(0, 0, "pulse")
    s.finish("Drums (rock beat) + bass on quarters + pad. 8 bars at 128, ritardando 128 -> 100 BPM linearly "
             "per beat over 16 bars, then 12 bars at 100. Pulse throughout.", rt60=0.7, wet=0.22)


def dj_ride_124_128():
    s = Track("synth_mus_dj_ride_124_128", 1010)

    def bpm(k, t):
        return 124 + 4 * np.clip((t - 0.3 - 20) / 30, 0, 1)

    n = 0
    tt = 0.3
    while tt < 80:
        tt += 60 / bpm(n, tt)
        n += 1
    n -= n % 4
    g = s.grid(0.3, n, bpm)
    for bar in range(n // 4):
        s.downbeats.append(g[bar * 4])
        for b in range(4):
            k = bar * 4 + b
            s.drums(g, k, "house")
            s.play(pluck(hz(33 + (0, 0, 3, 5)[bar % 4]), (g[k + 1] - g[k]) * 0.45, 0.9, s.rng, t60=0.8, bright=0.3),
                   s.at(g, k + 0.5), 0.8, 0.0)
    s.seg(0, 0, "pulse")
    s.finish("House groove (kick every beat, clap 2 and 4, open hat and bass on the off-beats). 20 s at 124, "
             "then a DJ pitch ride 124 -> 128 BPM linear in time over 30 s, then 128 to the end. Pulse.",
             rt60=0.6, wet=0.18)


def jump_100_140():
    s = Track("synth_mus_jump_100_140", 1011)
    g1 = s.grid(0.4, 16 * 4, const(100))
    for bar in range(16):
        s.downbeats.append(g1[bar * 4])
        for b in range(4):
            k = bar * 4 + b
            if bar == 15 and b >= 2:
                continue  # the stop: two silent beats
            s.drums(g1, k, "rock")
            s.bass(g1[k], (45, 45, 41, 43)[bar % 4], (g1[k + 1] - g1[k]) * 0.9, 0.7)
    t_stop = g1[62]
    g2 = s.grid(g1[64], 24 * 4, const(140))
    for bar in range(24):
        s.downbeats.append(g2[bar * 4])
        if bar == 0:
            s.play(crash(s.rng), g2[0], 0.8, 0.0)
        for b in range(4):
            k = bar * 4 + b
            s.drums(g2, k, "rock")
            s.bass(g2[k], (40, 40, 43, 45)[bar % 4], (g2[k + 1] - g2[k]) * 0.9, 0.7)
    s.seg(0, t_stop, "pulse")
    s.seg(t_stop, g2[0], "no_pulse")
    s.seg(g2[0], 0, "pulse")
    s.finish("Tempo jump: rock beat + bass at 100 BPM for 16 bars, a band stop on the last two beats of bar "
             "16 (1.2 s, reverb tail only), then a new groove at 140 BPM from the next downbeat (crash). "
             "The stop is a separate no_pulse segment (under the 2 s grace, so not calm-scored) so that the "
             "140 part gets its own re-lock latency.", rt60=0.7, wet=0.22)


def halftime_140():
    s = Track("synth_mus_halftime_140", 1012)
    n = 40 * 4
    g = s.grid(0.4, n, const(140))
    pads = [(57, 60, 64), (53, 57, 60), (48, 55, 64), (55, 59, 62)]
    for bar in range(40):
        s.downbeats.append(g[bar * 4])
        if bar % 2 == 0:
            mix(s.y, pad_chord(pads[(bar // 2) % 4], g[min(n, bar * 4 + 8)] - g[bar * 4], 0.5, s.rng), g[bar * 4])
        for b in range(4):
            s.drums(g, bar * 4 + b, "half")
        s.bass(g[bar * 4], (33, 29, 36, 31)[(bar // 2) % 4], (g[bar * 4 + 2] - g[bar * 4]), 0.9)
    s.seg(0, 0, "pulse")
    s.finish("Half-time feel at 140 BPM: kick on 1, snare on 3 only, closed hats on 8ths, sub bass on 1, pad. "
             "Truth beats are the 140 grid (as synth_drop_halftime_140); a 70 BPM reading is the octave "
             "(tempo_octave_tolerant accepts it, tempo_strict does not). Pulse.", rt60=0.7, wet=0.2)


def arp16_piano_130():
    s = Track("synth_mus_arp16_piano_130", 1013)
    n = 36 * 4
    g = s.grid(0.4, n, const(130))
    prog = ["Am", "F", "C", "G"]
    for bar in range(36):
        s.downbeats.append(g[bar * 4])
        ch = prog[bar % 4]
        _, rh = PIANO[ch]
        notes = [rh[0] + 12, rh[1] + 12, rh[2] + 12, rh[1] + 12]
        for i in range(16):
            s.play(pluck(hz(notes[i % 4]), 0.35, 0.55 * s.rng.uniform(0.9, 1.05), s.rng, t60=0.5, bright=0.8),
                   s.at(g, bar * 4 + i / 4), 0.45, 0.003)
        s.piano_chord(g[bar * 4], ch, 0.9, (g[bar * 4 + 4] - g[bar * 4]) * 0.95)
    s.seg(0, 0, "no_pulse")
    s.finish("A fast plucked arpeggio in 16ths at 130 BPM (520 notes/min, even level) over one loud piano "
             "chord per bar; no drums. no_pulse. The show must not take the arpeggio as the beat (stride "
             "of a 16th) nor swap on every chord; calm on the 130 grid or stand.", rt60=1.0, wet=0.3)


def waltz_90():
    s = Track("synth_mus_waltz_90", 1014)
    bars = 40
    n = bars * 3
    g = s.grid(0.4, n, const(90))
    prog = ["C", "G", "G", "C", "F", "C", "G", "C"]
    mel = 4
    for bar in range(bars):
        k = bar * 3
        s.downbeats.append(g[k])
        ch = prog[bar % 8]
        s.piano_chord(g[k], ch, 0.65, g[k + 1] - g[k], rh=False)
        for b in (1, 2):
            s.piano_chord(g[k + b], ch, 0.4, (g[k + b + 1] - g[k + b]) * 0.8, bass=False)
        for x in ([0], [0, 2], [0, 1, 2], [0, 1.5, 2])[int(s.rng.integers(4))]:
            mel = int(np.clip(mel + s.rng.integers(-2, 3), 0, len(SCALE_C) - 1))
            s.play(piano_note(SCALE_C[mel] + 12, 0.8, s.rng.uniform(0.6, 0.8)), s.at(g, k + x), 1.0)
        s.play(kick(int(0.4 * SR)), g[k], 0.5, 0.003)
        for b in (1, 2):
            s.play(brush(s.rng, 1.0), g[k + b], 0.45, 0.003)
    s.seg(0, 0, "pulse")
    s.finish("3/4 waltz at 90 BPM: piano oom-pah-pah (bass on 1, chord on 2 and 3) + a melody, light kit "
             "(soft kick on 1, brush on 2 and 3). Pulse. Downbeats every 3 beats. Note: SPEC R1 forbids a "
             "stride of 3, so one swap per bar counts as illegal here; legal is every beat or every 2nd.",
             rt60=1.0, wet=0.3)


TRACKS = [piano_chords_80, guitar_fingerpick_96, guitar_strum_110, piano_rubato_72, pad_vocal_60,
          room_isolated_chords, band_drums_inout_120, accel_90_120, rit_128_100, dj_ride_124_128,
          jump_100_140, halftime_140, arp16_piano_130, waltz_90]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="comma list of track functions, e.g. waltz_90")
    a = ap.parse_args()
    want = {x for x in a.only.split(",") if x}
    for fn in TRACKS:
        if not want or fn.__name__ in want:
            fn()


if __name__ == "__main__":
    main()

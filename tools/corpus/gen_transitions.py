"""Synthetic corpus tracks for the cases the owner sees failing: CHANGE.

    tools/corpus/.venv/Scripts/python tools/corpus/gen_transitions.py

Owner, 2026-09-30: "a steady beat works; the moment things change you see the
errors" — the beat ends and only singing / music remains (the show must calm down
onto the tempo at once), the tempo speeds up or slows down gradually, the drums
fade out. Each track here is one such change, generated with its EXACT truth:
the beat times come from integrating the tempo curve, and `overrides.json` carries
those beats and the pulse / no_pulse segments, so the reference is not a guess.

Deterministic (fixed seeds), 48 kHz 16-bit mono, written to corpus/<track>/audio.wav
(local only, like all corpus audio). Rerun `make reference TRACKS=...` afterwards.
"""
import json
from pathlib import Path

import numpy as np
import soundfile as sf

SR = 48000
ROOT = Path(__file__).resolve().parents[2]


def kick(n):
    t = np.arange(n) / SR
    f = 50 + 90 * np.exp(-t / 0.03)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t / 0.18)


def hat(n, rng):
    x = rng.standard_normal(n)
    x = np.diff(np.concatenate([[0], x]))  # crude high-pass
    return x * np.exp(-np.arange(n) / SR / 0.03) * 0.3


def tone(freq, dur, attack=0.02, decay=0.6, harmonics=(1, 0.5, 0.25)):
    n = int(dur * SR)
    t = np.arange(n) / SR
    y = sum(a * np.sin(2 * np.pi * freq * (i + 1) * t) for i, a in enumerate(harmonics))
    env = np.minimum(1, t / attack) * np.exp(-t / decay)
    return y * env


def beats_from_tempo(bpm_at, t0, t1):
    """Beat times in [t0, t1) for a tempo curve bpm_at(t), by integrating phase."""
    out, t, step = [], t0, 0.001
    phase = 0.0
    while t < t1:
        if phase <= 0:
            out.append(round(t, 4))
            phase += 1.0
        phase -= step * bpm_at(t) / 60.0
        t += step
    return out


def mix(buf, y, at, gain=1.0):
    i = int(at * SR)
    if i >= len(buf):
        return
    j = min(len(buf), i + len(y))
    buf[i:j] += gain * y[: j - i]


def drums(buf, beats, rng, gain=1.0, hats=True):
    for k, b in enumerate(beats):
        mix(buf, kick(int(0.4 * SR)), b, 0.9 * gain)
        if hats and k + 1 < len(beats):
            mix(buf, hat(int(0.08 * SR), rng), (b + beats[k + 1]) / 2, 0.5 * gain)


def pad(buf, t0, t1, chords, bar_s):
    t = t0
    i = 0
    while t < t1:
        for f in chords[i % len(chords)]:
            mix(buf, tone(f, bar_s * 1.1, attack=0.3, decay=bar_s), t, 0.08)
        t += bar_s
        i += 1


def melody(buf, t0, t1, rng, loud=0.5):
    """A sung/played line: notes at irregular times, some of them loud —
    exactly what must NOT drive swaps (SPEC R1)."""
    scale = [262, 294, 330, 392, 440, 523, 587]
    t = t0
    while t < t1:
        dur = rng.choice([0.25, 0.4, 0.6, 0.9, 1.3])
        g = loud if rng.random() < 0.25 else 0.18
        mix(buf, tone(rng.choice(scale), dur * 1.4, attack=0.01, decay=dur, harmonics=(1, 0.6, 0.3, 0.15)), t, g)
        t += dur * rng.uniform(0.8, 1.5)


def write(name, y, beats, segments, notes):
    d = ROOT / "corpus" / name
    d.mkdir(parents=True, exist_ok=True)
    y = y / (np.max(np.abs(y)) + 1e-9) * 0.7
    sf.write(d / "audio.wav", y.astype(np.float32), SR, subtype="PCM_16")
    (d / "overrides.json").write_text(json.dumps({
        "beats": beats,
        "segments": [[s, e, lab] for s, e, lab in segments],
        "notes": "exact truth from tools/corpus/gen_transitions.py",
    }, indent=1) + "\n", encoding="utf-8")
    (d / "NOTES.md").write_text(f"Synthetic, `tools/corpus/gen_transitions.py` (deterministic). {notes}\n",
                                encoding="utf-8")
    print(f"corpus/{name}: {len(y) / SR:.0f} s, {len(beats)} beats")


def main():
    dur = 90.0
    n = int(dur * SR)

    # 1. Beat -> only singing + chords (same tempo) -> beat back.
    rng = np.random.default_rng(301)
    y = np.zeros(n)
    beats_all = beats_from_tempo(lambda t: 120.0, 0, dur)
    drum_beats = [b for b in beats_all if b < 30 or b >= 60]
    drums(y, drum_beats, rng)
    pad(y, 0, dur, [(220, 277, 330), (196, 247, 294), (175, 220, 262), (196, 247, 294)], 2.0)
    melody(y, 30, 60, rng, loud=0.55)
    write("synth_vocal_beat_stops_120", y, [b for b in drum_beats],
          [(0, 30, "pulse"), (30, 60, "no_pulse"), (60, dur, "pulse")],
          "120 BPM house 0-30 s, then drums stop and a melody line (irregular, some loud notes) "
          "over chords plays 30-60 s, drums return 60-90 s. The show must calm down on the tempo "
          "at 30 s and come back at 60 s.")

    # 2. Gradual speed-up 100 -> 140 BPM over 60 s, then hold.
    rng = np.random.default_rng(302)
    y = np.zeros(n)
    up = lambda t: 100 + 40 * min(max((t - 15) / 60, 0), 1)  # noqa: E731
    b = beats_from_tempo(up, 0, dur)
    drums(y, b, rng)
    write("synth_tempo_ramp_up_100_140", y, b, [(0, dur, "pulse")],
          "Kick + hat, 100 BPM for 15 s, then a linear ramp to 140 BPM at 75 s, then 140.")

    # 3. Gradual slow-down 140 -> 95 BPM.
    rng = np.random.default_rng(303)
    y = np.zeros(n)
    down = lambda t: 140 - 45 * min(max((t - 15) / 60, 0), 1)  # noqa: E731
    b = beats_from_tempo(down, 0, dur)
    drums(y, b, rng)
    write("synth_tempo_ramp_down_140_95", y, b, [(0, dur, "pulse")],
          "Kick + hat, 140 BPM for 15 s, then a linear ramp to 95 BPM at 75 s, then 95.")

    # 4. Steady beat whose drums fade out under continuing music (calm-down).
    rng = np.random.default_rng(304)
    y = np.zeros(n)
    b = beats_from_tempo(lambda t: 124.0, 0, dur)
    for k, t in enumerate(b):
        g = 1.0 if t < 30 else max(0.0, 1 - (t - 30) / 25)  # gone at 55 s
        if g > 0:
            drums(y, [t] + ([b[k + 1]] if k + 1 < len(b) else []), rng, gain=g)
    pad(y, 0, dur, [(220, 277, 330), (247, 294, 370)], 60 / 124 * 4)
    melody(y, 40, dur, rng, loud=0.4)
    write("synth_break_drums_fade_124", y, [t for t in b if t < 50],
          [(0, 48, "pulse"), (48, dur, "no_pulse")],
          "124 BPM with chords; drums fade from 30 s and are gone at 55 s; a melody enters at 40 s. "
          "The show should slow its colour down onto the tempo, not keep swapping every beat. "
          "no_pulse from 48 s (drums below audibility near the end of the fade).")


if __name__ == "__main__":
    main()

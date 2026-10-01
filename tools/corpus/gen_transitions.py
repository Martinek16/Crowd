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


def write(name, y, beats, segments, notes, source="tools/corpus/gen_transitions.py", extra=None):
    d = ROOT / "corpus" / name
    d.mkdir(parents=True, exist_ok=True)
    y = y / (np.max(np.abs(y)) + 1e-9) * 0.7
    sf.write(d / "audio.wav", y.astype(np.float32), SR, subtype="PCM_16")
    (d / "overrides.json").write_text(json.dumps({
        "beats": beats,
        "segments": [[s, e, lab] for s, e, lab in segments],
        "notes": f"exact truth from {source}",
        **(extra or {}),
    }, indent=1) + "\n", encoding="utf-8")
    (d / "NOTES.md").write_text(f"Synthetic, `{source}` (deterministic). {notes}\n",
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


def snare(n, rng):
    x = rng.standard_normal(n) * np.exp(-np.arange(n) / SR / 0.08)
    t = np.arange(n) / SR
    return 0.6 * x + 0.4 * np.sin(2 * np.pi * 190 * t) * np.exp(-t / 0.05)


def riser(t0, t1):
    n = int((t1 - t0) * SR)
    t = np.arange(n) / SR
    f = 200 * (8 ** (t / (t1 - t0)))
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * (t / (t1 - t0)) * 0.15


def main_more():
    dur = 90.0
    n = int(dur * SR)

    # 5. EDM form: groove -> breakdown (no drums, melody) -> build-up (snare roll
    #    quarter -> 8th -> 16th -> 32nd, riser, no kick) -> DROP (kick + bass).
    rng = np.random.default_rng(305)
    y = np.zeros(n)
    b = beats_from_tempo(lambda t: 128.0, 0, dur)
    drums(y, [t for t in b if t < 30 or t >= 60], rng)
    pad(y, 30, 60, [(220, 277, 330), (196, 247, 294)], 60 / 128 * 4)
    melody(y, 30, 45, rng, loud=0.45)
    beat_s = 60 / 128
    for k, t in enumerate([t for t in b if 45 <= t < 60]):
        per = [1, 2, 4, 8][min(3, int((t - 45) / 3.75))]
        for j in range(per):
            mix(y, snare(int(0.1 * SR), rng), t + j * beat_s / per, 0.35 + 0.4 * (t - 45) / 15)
    mix(y, riser(45, 60), 45)
    for t in [t for t in b if t >= 60]:
        mix(y, tone(55, beat_s * 0.9, attack=0.005, decay=0.25, harmonics=(1, 0.3)), t, 0.6)
    write("synth_drop_edm_128", y, [t for t in b if t < 30 or t >= 45],
          [(0, 30, "pulse"), (30, 45, "no_pulse"), (45, dur, "pulse")],
          "EDM form at 128: groove 0-30, breakdown with melody 30-45 (no drums), build-up 45-60 "
          "(snare roll doubling every 3.75 s to 32nds + riser, no kick), drop 60-90 (kick, hats, bass). "
          "The roll must not double the tempo; the drop must lock at once.")

    # 6. Accelerate 90 -> 130, break (pad only), return at 130, slow to 110.
    rng = np.random.default_rng(306)
    y = np.zeros(n)
    curve = lambda t: 90 + 40 * min(max(t / 35, 0), 1) if t < 45 else 130 - 20 * min(max((t - 60) / 25, 0), 1)  # noqa: E731
    b = beats_from_tempo(curve, 0, dur)
    drum_b = [t for t in b if t < 45 or t >= 53]
    drums(y, drum_b, rng)
    pad(y, 45, 53, [(196, 247, 294)], 2.0)
    write("synth_tempo_accel_break_decel", y, drum_b,
          [(0, 45, "pulse"), (45, 53, "no_pulse"), (53, dur, "pulse")],
          "90 -> 130 BPM over 35 s, 8 s break with a pad at 45 s, back at 130, then 130 -> 110 over 25 s.")

    # 7. Half-time drop: 140 groove (kick every beat) -> half-time drop (kick on 1,
    #    snare on 3, bass) -> 140 groove again.
    rng = np.random.default_rng(307)
    y = np.zeros(n)
    b = beats_from_tempo(lambda t: 140.0, 0, dur)
    for k, t in enumerate(b):
        if t < 30 or t >= 60:
            drums(y, [t] + ([b[k + 1]] if k + 1 < len(b) else []), rng)
        elif k % 4 == 0:
            mix(y, kick(int(0.4 * SR)), t, 1.0)
            mix(y, tone(45, 0.8, attack=0.005, decay=0.5, harmonics=(1, 0.4)), t, 0.6)
        elif k % 4 == 2:
            mix(y, snare(int(0.15 * SR), rng), t, 0.8)
    write("synth_drop_halftime_140", y, b, [(0, dur, "pulse")],
          "140 BPM four-on-the-floor 0-30 and 60-90; 30-60 a half-time drop (kick on 1, snare on 3, "
          "sub bass). Beats stay the 140 grid; a 70 BPM reading is an octave error.")

    # 8. Ballad at 72: sparse kick on 1 and 3, piano chords on every beat, a vocal-like
    #    melody; the second half drops the kick (piano + voice only).
    rng = np.random.default_rng(308)
    y = np.zeros(n)
    b = beats_from_tempo(lambda t: 72.0, 0, dur)
    for k, t in enumerate(b):
        if t < 45 and k % 2 == 0:
            mix(y, kick(int(0.4 * SR)), t, 0.7)
        for f in [(262, 330, 392), (220, 262, 330), (175, 220, 262), (196, 247, 294)][(k // 4) % 4]:
            mix(y, tone(f, 0.8, attack=0.005, decay=0.35), t, 0.07)
    melody(y, 0, dur, rng, loud=0.35)
    write("synth_ballad_72", y, [t for t in b if t < 45],
          [(0, 45, "pulse"), (45, dur, "no_pulse")],
          "72 BPM ballad: kick on 1 and 3 with piano chords on every beat and a melody 0-45; "
          "45-90 piano chords + melody only. HPSS may still call the piano pulse — check reference.png.")

    # 9. Song at 124 with drums -> vocal-only interlude -> new song at 98.
    rng = np.random.default_rng(309)
    y = np.zeros(n)
    b1 = beats_from_tempo(lambda t: 124.0, 0, 35)
    b2 = [t for t in beats_from_tempo(lambda t: 98.0, 0, dur) if t >= 52]
    drums(y, b1, rng)
    melody(y, 30, 55, rng, loud=0.55)
    drums(y, b2, rng)
    write("synth_vocal_bridge_124_98", y, b1 + b2,
          [(0, 35, "pulse"), (35, 52, "no_pulse"), (52, dur, "pulse")],
          "124 BPM with drums to 35 s, a vocal-like line alone 35-52 s, a new song at 98 BPM from 52 s. "
          "The show must go calm on 124, then pick up 98 at once.")


if __name__ == "__main__":
    main()
    main_more()

"""Random synthetic SONGS: every combination of parts, with exact truth.

    tools/corpus/.venv/Scripts/python tools/corpus/gen_songs.py            # 24 songs, seeds 1..24
    tools/corpus/.venv/Scripts/python tools/corpus/gen_songs.py --n 50 --first 100

Owner, 2026-10-01: "make the files and the playback artificially, so we have every possible
combination ... randomly assembled, and the thing must work". Each song is a random sequence of
sections (intro / verse / build / drop / breakdown / outro) with random parts per section —
four-on-the-floor, half-time or broken kick, clap/snare on 2 and 4, 8th/16th/off-beat hats,
sidechained bass, a FAST 16th arpeggio (the "background beat" the show must not follow), pads,
piano, a sung line — at a random tempo (70–174 BPM), sometimes ramping or jumping between
sections, sometimes with a quiet section. The tempo curve is integrated into exact beat times;
a section is `pulse` when a kick or snare marks the main beat, `no_pulse` otherwise
(an arpeggio or hats alone are NOT a pulse). Beats are listed for the pulse sections only.

Deterministic per seed, 48 kHz mono, corpus/synth_song_<seed>/ (audio local only, like all
corpus audio). Then: `make reference TRACKS=synth_song_1,...` (overrides.json wins).

Known limit: synthetic sound is not a phone mic in a room — the 2026-10-01 calm failure passed
the synthetic corpus. Judge arms here AND on `tools/eval/field_eval.py` (real music), and play
these songs through the phone with `make device-test`.
"""
import argparse
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
from gen_transitions import SR, kick, hat, tone, mix, write  # noqa: E402

TEMPI = [70, 85, 92, 100, 110, 118, 122, 124, 126, 128, 130, 132, 140, 150, 160, 170, 174]
KEYS = [(220, 277, 330), (196, 247, 294), (175, 220, 262), (247, 294, 370), (165, 208, 247)]


def snare(n, rng):
    x = rng.standard_normal(n) * np.exp(-np.arange(n) / SR / 0.08) * 0.5
    t = np.arange(n) / SR
    return x + 0.4 * np.sin(2 * np.pi * 190 * t) * np.exp(-t / 0.05)


def riser(dur, rng):
    n = int(dur * SR)
    x = rng.standard_normal(n)
    x = np.diff(np.concatenate([[0], x]))
    return x * np.linspace(0, 0.35, n)


class Song:
    def __init__(self, seed):
        self.rng = np.random.default_rng(seed)
        self.seed = seed
        self.parts = []          # (t0, t1, label, description)
        self.sections = []       # (t0, t1, kind)
        self.beats = []          # exact beat times of the whole song
        self.pulse_beats = []

    # ── tempo ────────────────────────────────────────────────────────────────
    def section_beats(self, t0, bars, bpm0, bpm1):
        """Beat times for `bars` bars from t0 with a linear tempo bpm0 -> bpm1."""
        n = bars * 4
        out, t = [], t0
        for k in range(n):
            out.append(round(t, 4))
            bpm = bpm0 + (bpm1 - bpm0) * k / max(1, n - 1)
            t += 60.0 / bpm
        return out, t

    # ── parts ────────────────────────────────────────────────────────────────
    def kicks(self, buf, beats, style, gain):
        for k, b in enumerate(beats):
            if style == "four" or (style == "half" and k % 4 == 0) or \
               (style == "broken" and k % 4 in (0,) ) :
                mix(buf, kick(int(0.4 * SR)), b, 0.9 * gain)
            if style == "broken" and k % 4 == 2 and k + 1 < len(beats):
                mix(buf, kick(int(0.4 * SR)), (b + beats[k + 1]) / 2, 0.8 * gain)

    def backbeat(self, buf, beats, gain):
        for k, b in enumerate(beats):
            if k % 2 == 1:
                mix(buf, snare(int(0.25 * SR), self.rng), b, 0.55 * gain)

    def hats(self, buf, beats, style, gain):
        for k, b in enumerate(beats):
            nxt = beats[k + 1] if k + 1 < len(beats) else b + (b - beats[k - 1] if k else 0.5)
            d = nxt - b
            if style == "off":
                mix(buf, hat(int(0.12 * SR), self.rng), b + d / 2, 0.6 * gain)
            else:
                per = 2 if style == "8th" else 4
                for i in range(per):
                    mix(buf, hat(int(0.05 * SR), self.rng), b + i * d / per, (0.45 if i == 0 else 0.3) * gain)

    def bass(self, buf, beats, root, gain):
        for k, b in enumerate(beats):
            nxt = beats[k + 1] if k + 1 < len(beats) else b + 0.5
            d = nxt - b
            for i in range(2):  # 8ths, ducked on the beat (sidechain feel)
                mix(buf, tone(root / 2, d / 2 * 0.9, attack=0.03 if i == 0 else 0.005, decay=d / 2,
                              harmonics=(1, 0.4)), b + i * d / 2, (0.25 if i == 0 else 0.45) * gain)

    def arp(self, buf, beats, chord, gain):
        notes = [chord[0] * 2, chord[1] * 2, chord[2] * 2, chord[1] * 2]
        for k, b in enumerate(beats):
            nxt = beats[k + 1] if k + 1 < len(beats) else b + 0.5
            d = nxt - b
            for i in range(4):  # 16ths: the fast background line
                mix(buf, tone(notes[(k * 4 + i) % 4], d / 4 * 0.8, attack=0.002, decay=d / 6,
                              harmonics=(1, 0.5, 0.3)), b + i * d / 4, 0.16 * gain)

    def pad(self, buf, t0, t1, chord, gain):
        mix(buf, sum(tone(f, t1 - t0, attack=0.4, decay=(t1 - t0) * 2) for f in chord), t0, 0.07 * gain)

    def piano(self, buf, beats, chord, gain):
        for k, b in enumerate(beats):
            if k % 2 == 0:
                for f in chord:
                    mix(buf, tone(f, 0.9, attack=0.004, decay=0.4), b, 0.07 * gain)

    def vocal(self, buf, t0, t1, gain):
        """A sung line: notes at irregular times, vibrato, some loud ones."""
        scale = [262, 294, 330, 392, 440, 523, 587]
        t = t0 + self.rng.uniform(0, 0.4)
        while t < t1 - 0.3:
            dur = float(self.rng.choice([0.3, 0.45, 0.7, 1.0, 1.5]))
            f = float(self.rng.choice(scale))
            n = int(dur * 1.2 * SR)
            tt = np.arange(n) / SR
            ph = 2 * np.pi * np.cumsum(f * (1 + 0.012 * np.sin(2 * np.pi * 5.5 * tt))) / SR
            y = (np.sin(ph) + 0.5 * np.sin(2 * ph) + 0.25 * np.sin(3 * ph)) * \
                np.minimum(1, tt / 0.04) * np.exp(-tt / (dur * 1.5))
            mix(buf, y, t, (0.5 if self.rng.random() < 0.25 else 0.22) * gain)
            t += dur * self.rng.uniform(0.9, 1.6)

    # ── song ─────────────────────────────────────────────────────────────────
    def build(self, max_s=95.0):
        r = self.rng
        bpm = float(r.choice(TEMPI))
        chord_i = int(r.integers(len(KEYS)))
        forms = [["verse", "build", "drop", "breakdown", "drop"],
                 ["verse", "drop", "breakdown", "build", "drop", "outro"],
                 ["drop", "breakdown", "drop"],
                 ["verse", "verse", "breakdown", "verse", "outro"],
                 ["build", "drop", "outro"]]
        plan = ["intro"] + forms[int(r.integers(len(forms)))]
        quiet_at = int(r.integers(len(plan))) if r.random() < 0.3 else -1
        y = np.zeros(int((max_s + 10) * SR))
        t = 0.0
        for si, kind in enumerate(plan):
            if t > max_s - 8:
                break
            bars = int(r.choice([4, 8, 8, 12]))
            bpm1 = bpm
            if r.random() < 0.15:                       # ramp inside the section
                bpm1 = float(np.clip(bpm * r.uniform(0.82, 1.18), 68, 178))
            beats, t_end = self.section_beats(t, bars, bpm, bpm1)
            g = 0.25 if si == quiet_at else 1.0
            chord = KEYS[(chord_i + si) % len(KEYS)]
            desc, pulse = [], False
            if kind != "drop" or r.random() < 0.5:
                self.pad(y, t, t_end, chord, g)
            if kind == "intro":
                if r.random() < 0.5:
                    self.hats(y, beats, "8th", g); desc.append("hats8")
                if r.random() < 0.4:
                    self.kicks(y, beats, "four", 0.6 * g); desc.append("kick"); pulse = True
            elif kind == "verse":
                style = str(r.choice(["four", "half", "broken"]))
                self.kicks(y, beats, style, g); desc.append(f"kick-{style}"); pulse = True
                if r.random() < 0.7:
                    self.backbeat(y, beats, g); desc.append("snare24")
                hs = str(r.choice(["8th", "16th", "off", "none"]))
                if hs != "none":
                    self.hats(y, beats, hs, g); desc.append(f"hats-{hs}")
                if r.random() < 0.7:
                    self.bass(y, beats, chord[0], g); desc.append("bass")
                if r.random() < 0.6:
                    self.vocal(y, t, t_end, g); desc.append("vocal")
                if r.random() < 0.3:
                    self.piano(y, beats, chord, g); desc.append("piano")
            elif kind == "build":
                self.kicks(y, beats, "four", 0.8 * g); pulse = True
                self.hats(y, beats, "16th", g)
                mix(y, riser(t_end - t, r), t, g)
                for k, b in enumerate(beats):           # snare roll: quarters -> 8ths -> 16ths
                    per = 1 if k < len(beats) / 2 else (2 if k < 3 * len(beats) / 4 else 4)
                    d = (beats[k + 1] - b) if k + 1 < len(beats) else 60 / bpm1
                    for i in range(per):
                        mix(y, snare(int(0.15 * SR), r), b + i * d / per, (0.25 + 0.3 * k / len(beats)) * g)
                desc += ["kick", "hats-16th", "riser", "snare-roll"]
            elif kind == "drop":
                self.kicks(y, beats, "four", g); self.backbeat(y, beats, g); pulse = True
                self.hats(y, beats, str(r.choice(["16th", "off"])), g)
                self.bass(y, beats, chord[0], g)
                desc += ["kick", "clap24", "hats", "bass"]
                if r.random() < 0.6:
                    self.arp(y, beats, chord, g); desc.append("arp16")
            elif kind == "breakdown":
                if r.random() < 0.6:
                    self.vocal(y, t, t_end, g); desc.append("vocal")
                if r.random() < 0.5:
                    self.piano(y, beats, chord, g); desc.append("piano")
                if r.random() < 0.4:
                    self.arp(y, beats, chord, g); desc.append("arp16")
            elif kind == "outro":
                half = len(beats) // 2
                fade = [1.0 - k / len(beats) for k in range(len(beats))]
                for k, b in enumerate(beats[:half]):
                    mix(y, kick(int(0.4 * SR)), b, 0.9 * g * fade[k])
                self.pad(y, t, t_end, chord, g)
                desc += ["kick-fading (first half)", "pad"]
                self.parts.append((t, beats[half] if half < len(beats) else t_end, "pulse", "outro kick"))
                self.pulse_beats += beats[:half]
                t0b = beats[half] if half < len(beats) else t_end
                self.parts.append((t0b, t_end, "no_pulse", "outro pad"))
                self.sections.append((round(t, 3), round(t_end, 3), "outro"))
                t, bpm = t_end, bpm1
                continue
            label = "pulse" if pulse else "no_pulse"
            self.sections.append((round(t, 3), round(t_end, 3), kind + ("_quiet" if g < 1 else "")))
            self.parts.append((t, t_end, label, f"{kind} {bpm:.0f}->{bpm1:.0f} " + "+".join(desc) +
                               (" QUIET" if g < 1 else "")))
            if pulse:
                self.pulse_beats += beats
            t = t_end
            bpm = bpm1
            if r.random() < 0.12 and si < len(plan) - 1:  # tempo jump into the next section
                bpm = float(r.choice(TEMPI))
        n = int(t * SR)
        return y[:n], round(t, 3)


def merge(parts):
    out = []
    for t0, t1, lab, _ in parts:
        if out and out[-1][2] == lab and abs(out[-1][1] - t0) < 1e-3:
            out[-1] = (out[-1][0], t1, lab)
        else:
            out.append((t0, t1, lab))
    return [(round(a, 3), round(b, 3), lab) for a, b, lab in out]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--n", type=int, default=24)
    ap.add_argument("--first", type=int, default=1)
    a = ap.parse_args()
    for seed in range(a.first, a.first + a.n):
        s = Song(seed)
        y, dur = s.build()
        segs = merge(s.parts)
        segs[-1] = (segs[-1][0], dur, segs[-1][2])
        notes = "; ".join(f"{t0:.1f}-{t1:.1f} {lab}: {d}" for t0, t1, lab, d in s.parts)
        write(f"synth_song_{seed}", y, s.pulse_beats, segs, notes, source="tools/corpus/gen_songs.py",
              extra={"sections": [list(x) for x in s.sections]})


if __name__ == "__main__":
    main()

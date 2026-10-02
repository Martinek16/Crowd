"""Ground truth for one corpus track: corpus/<track>/reference.json + reference.png.

    tools/corpus/.venv/Scripts/python tools/corpus/make_reference.py corpus/<track> [...]
    make reference            # every track without an up-to-date reference

Input: `corpus/<track>/audio.wav`, 16-bit PCM, 48 kHz (what the phone captures and
what the plugin's WAV reader accepts). If the folder holds only a `source.*`
(mp3/flac/m4a/wav in any format), it is converted to that audio.wav first.

What the reference holds (all times in seconds):

* `beats`, `downbeats` — offline tracker. beat_this (CPJKU, `final0`, CPU) when it
  imports; librosa's beat tracker otherwise (no downbeats then).
* `segments` — `pulse` / `no_pulse` (SPEC R1). A stretch is `pulse` when the
  PERCUSSIVE part of the signal (librosa HPSS) repeats at the tracker's own beat
  period: autocorrelation of the percussive onset envelope at the local inter-beat
  interval (or twice it) above PULSE_ACF, and percussive onset energy above
  PULSE_ENERGY of the track's loud-part level. Vocals, piano and speech are
  mostly harmonic, so a tracker that "finds" beats in them does not make a pulse.
  Runs shorter than MIN_SEG_S are merged into their neighbours.
* `overrides.json` in the track folder WINS over all of the above (see
  corpus/README.md). Edit it after looking at reference.png, rerun this script.

The thresholds are the first cut and are printed into reference.json, so a
reference can always be traced back to the rule that made it.
"""
import json
import sys
from pathlib import Path

import numpy as np
import soundfile as sf

SR_OUT = 48000
SR_ANALYSIS = 22050
HOP = 512
WIN_S = 4.0          # analysis window for the pulse decision
STEP_S = 0.5
PULSE_ACF = 0.30     # normalised percussive-envelope autocorrelation at the beat period
PULSE_ENERGY = 0.12  # percussive onset energy vs the track's 90th percentile
MIN_SEG_S = 2.0
LAG_SLACK = 2       # frames either side of the beat-period lag
VERSION = 1


def ensure_audio(track: Path) -> Path:
    wav = track / "audio.wav"
    if wav.exists():
        info = sf.info(wav)
        if info.subtype != "PCM_16" or info.samplerate != SR_OUT:
            sys.exit(f"{wav}: {info.samplerate} Hz {info.subtype}; the plugin needs 48000 Hz PCM_16. "
                     f"Rename it to source.wav and rerun to convert.")
        return wav
    sources = sorted(p for p in track.glob("source.*"))
    if not sources:
        sys.exit(f"{track}: no audio.wav and no source.*")
    import librosa
    y, _ = librosa.load(sources[0], sr=SR_OUT, mono=True)
    sf.write(wav, y, SR_OUT, subtype="PCM_16")
    print(f"  converted {sources[0].name} -> audio.wav (48 kHz, 16-bit, mono)")
    return wav


def track_beats(wav: Path, y, sr):
    try:
        from beat_this.inference import File2Beats
        f2b = File2Beats(checkpoint_path="final0", device="cpu", dbn=False)
        beats, downbeats = f2b(str(wav))
        return np.asarray(beats, float), np.asarray(downbeats, float), "beat_this final0 (cpu, no dbn)"
    except Exception as e:  # noqa: BLE001 — any import/runtime failure falls back
        print(f"  beat_this unavailable ({type(e).__name__}: {e}); falling back to librosa")
    import librosa
    _, frames = librosa.beat.beat_track(y=y, sr=sr, hop_length=HOP, units="frames")
    return librosa.frames_to_time(frames, sr=sr, hop_length=HOP), np.array([]), "librosa beat_track"


def local_ibi(beats, t):
    """Median inter-beat interval of the beats within ±WIN_S/2 of t (None if < 4 beats)."""
    near = beats[(beats >= t - WIN_S / 2) & (beats <= t + WIN_S / 2)]
    if len(near) < 4:
        return None
    return float(np.median(np.diff(near)))


def pulse_segments(y, sr, beats, duration):
    import librosa
    _, y_perc = librosa.effects.hpss(y)
    env = librosa.onset.onset_strength(y=y_perc, sr=sr, hop_length=HOP)
    fps = sr / HOP
    loud = np.percentile(env, 90) or 1.0
    times, labels, detail = [], [], []
    t = WIN_S / 2
    while t <= duration - WIN_S / 2 + 1e-9:
        a, b = int((t - WIN_S / 2) * fps), int((t + WIN_S / 2) * fps)
        w = env[a:b] - env[a:b].mean()
        ibi = local_ibi(beats, t)
        acf = 0.0
        if ibi and len(w) > 4 and np.dot(w, w) > 0:
            best = 0.0
            # ±LAG_SLACK frames: a 16th-note hat pattern has its ACF peaks one
            # 23 ms frame wide, so an IBI off by one frame lands between them.
            for mult in (1, 2):
                centre = int(round(ibi * mult * fps))
                for lag in range(centre - LAG_SLACK, centre + LAG_SLACK + 1):
                    if 0 < lag < len(w) - 1:
                        best = max(best, float(np.dot(w[:-lag], w[lag:]) / np.dot(w, w)))
            acf = best
        energy = float(env[a:b].mean() / loud)
        is_pulse = acf >= PULSE_ACF and energy >= PULSE_ENERGY
        times.append(t)
        labels.append(is_pulse)
        detail.append((round(t, 2), round(acf, 3), round(energy, 3)))
        t += STEP_S
    segs = []
    for i, (tc, lab) in enumerate(zip(times, labels)):
        start = 0.0 if i == 0 else tc - STEP_S / 2
        end = duration if i == len(times) - 1 else tc + STEP_S / 2
        name = "pulse" if lab else "no_pulse"
        if segs and segs[-1]["label"] == name:
            segs[-1]["end"] = end
        else:
            segs.append({"start": start, "end": end, "label": name})
    changed = True
    while changed and len(segs) > 1:
        changed = False
        for i, s in enumerate(segs):
            if s["end"] - s["start"] < MIN_SEG_S:
                j = i - 1 if i > 0 else i + 1
                segs[j]["start"] = min(segs[j]["start"], s["start"])
                segs[j]["end"] = max(segs[j]["end"], s["end"])
                segs.pop(i)
                merged = []
                for x in segs:
                    if merged and merged[-1]["label"] == x["label"]:
                        merged[-1]["end"] = x["end"]
                    else:
                        merged.append(x)
                segs[:] = merged
                changed = True
                break
    for s in segs:
        s["start"], s["end"] = round(s["start"], 3), round(s["end"], 3)
    return segs, env, fps, detail


def apply_overrides(ref, track: Path):
    path = track / "overrides.json"
    if not path.exists():
        return []
    ov = json.loads(path.read_text(encoding="utf-8"))
    applied = []
    for key in ("beats", "downbeats"):
        if key in ov:
            ref[key] = sorted(float(x) for x in ov[key])
            applied.append(key)
    # Section kinds (intro / verse / build / drop / breakdown / outro) from a generator: the
    # dynamics metrics compare the colour rate between them. Passed through as is.
    if "sections" in ov:
        ref["sections"] = [{"start": float(a), "end": float(b), "kind": k} for a, b, k in ov["sections"]]
        applied.append("sections")
    # Exact onset times of every synthesised note / hit (gen_music.py): "no change without an event".
    if "events" in ov:
        ref["events"] = sorted(float(x) for x in ov["events"])
        applied.append("events")
    for s0, s1, label in ov.get("segments", []):
        if label not in ("pulse", "no_pulse"):
            sys.exit(f"{path}: segment label must be pulse or no_pulse, got {label!r}")
        out = []
        for s in ref["segments"]:
            if s["end"] <= s0 or s["start"] >= s1:
                out.append(s)
                continue
            if s["start"] < s0:
                out.append({**s, "end": s0})
            if s["end"] > s1:
                out.append({**s, "start": s1})
        out.append({"start": float(s0), "end": float(s1), "label": label})
        out.sort(key=lambda s: s["start"])
        merged = []
        for s in out:
            if merged and merged[-1]["label"] == s["label"] and abs(merged[-1]["end"] - s["start"]) < 1e-6:
                merged[-1]["end"] = s["end"]
            else:
                merged.append(s)
        ref["segments"] = merged
        applied.append(f"segment {s0}-{s1} {label}")
    return applied


def render_png(track: Path, ref, y, sr, env, fps):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    dur = ref["duration_s"]
    fig, ax = plt.subplots(2, 1, figsize=(max(12, dur / 6), 5), sharex=True)
    tt = np.arange(len(y)) / sr
    step = max(1, len(y) // 20000)
    ax[0].plot(tt[::step], y[::step], lw=0.3, color="#666")
    ax[1].plot(np.arange(len(env)) / fps, env / (env.max() or 1), lw=0.6, color="#1f77b4", label="percussive onset")
    for a in ax:
        for s in ref["segments"]:
            a.axvspan(s["start"], s["end"], color="#2ca02c" if s["label"] == "pulse" else "#d62728", alpha=0.10)
    for b in ref["beats"]:
        ax[1].axvline(b, color="#999", lw=0.4)
    for b in ref["downbeats"]:
        ax[1].axvline(b, color="#000", lw=0.8)
    ax[0].set_title(f"{track.name} — green = pulse, red = no_pulse, grey = beats, black = downbeats")
    ax[1].set_xlabel("s")
    fig.tight_layout()
    fig.savefig(track / "reference.png", dpi=80)
    plt.close(fig)


def make(track: Path):
    print(track)
    import librosa
    wav = ensure_audio(track)
    y, sr = librosa.load(wav, sr=SR_ANALYSIS, mono=True)
    duration = len(y) / sr
    beats, downbeats, tracker = track_beats(wav, y, sr)
    segments, env, fps, detail = pulse_segments(y, sr, beats, duration)
    import hashlib
    ref = {
        "version": VERSION,
        # eval refuses to score a track whose audio.wav does not hash to this, so a
        # reference can never silently be applied to a different file.
        "audio_sha256": hashlib.sha256(wav.read_bytes()).hexdigest(),
        "duration_s": round(duration, 3),
        "tracker": tracker,
        "rules": {"win_s": WIN_S, "step_s": STEP_S, "pulse_acf": PULSE_ACF,
                  "pulse_energy": PULSE_ENERGY, "min_seg_s": MIN_SEG_S,
                  "lag_slack_frames": LAG_SLACK},
        "beats": [round(float(b), 4) for b in beats],
        "downbeats": [round(float(b), 4) for b in downbeats],
        "segments": segments,
    }
    ref["overrides_applied"] = apply_overrides(ref, track)
    (track / "reference.json").write_text(json.dumps(ref, indent=1) + "\n", encoding="utf-8")
    (track / "reference.detail.json").write_text(
        json.dumps({"t_acf_energy": detail}) + "\n", encoding="utf-8")
    render_png(track, ref, y, sr, env, fps)
    pulse_s = sum(s["end"] - s["start"] for s in ref["segments"] if s["label"] == "pulse")
    print(f"  {len(ref['beats'])} beats, {len(ref['downbeats'])} downbeats, "
          f"pulse {pulse_s:.0f}/{duration:.0f} s, overrides: {ref['overrides_applied'] or 'none'}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    for arg in sys.argv[1:]:
        make(Path(arg))

"""Device conditions matrix (work/issue-15.md, goal T7): the same clips through the
phone in several "rooms", scored per condition against the near reference.

    python tools/device/matrix.py render                 # eval/device_corpus/<variant>/<track>/
    python tools/device/matrix.py run --batch base       # every cell, resumable
    python tools/device/matrix.py run --batch ab1 --plan ab --arm-b sl_dyn=1 --tracks 1,3,9 --conds near,quiet
    python tools/device/matrix.py report --batch base

A room is a rendered audio variant played at a speaker volume. Level changes are
rendered digitally (exact, repeatable) and the speaker volume stays fixed, except
`loud` (JBL at 1.0) and `small` (the laptop speaker). The sync marker is added by
device_test.sh at full level, so the alignment does not depend on the room.
Each run goes through tools/device/device_test.sh (one run = one cell), which only
plays once the show is open and capturing on the phone.
"""
import argparse
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, fftconvolve, sosfilt

ROOT = Path(__file__).resolve().parents[2]
CORPUS = ROOT / "corpus"
RENDER = ROOT / "eval/device_corpus"
OUT = ROOT / "eval/device_matrix"
# MATRIX_SPEAKER replaces the JBL (e.g. the laptop speaker while the JBL is off);
# the endpoint used is written into each batch's plan.json.
JBL = os.environ.get("MATRIX_SPEAKER", "{0.0.0.00000000}.{C67DF9CC-AECC-47FF-8D34-DD5B39D00616}")
REALTEK = "{0.0.0.00000000}.{DF2B3B27-8C72-404F-9F29-EEC4BAC6C675}"
SR = 48000

# (track, start s, end s) — 60 s windows (field-test protocol, 2026-10-03).
WINDOWS = [
    ("real_fotf_straight_to_the_light", 0, 60),        # clear beat, steady
    ("real_fotf_edm_detection_mode", 60, 120),         # clear, two breaks
    ("real_edm_running_breakdown", 70, 130),           # breakdown -> drop back
    ("real_songwriter_slow_lane_drums_enter", 30, 90), # quiet intro, drums enter
    ("real_piano_entertainer", 0, 60),                 # hard: piano
    ("real_guitar_strum_heart_on_redial", 70, 130),    # no pulse -> strum
    ("real_orch_mountain_king_accel", 74, 134),        # accelerando
    ("real_piano_chopin_nocturne_op9no2", 0, 60),      # quiet, rubato
    ("real_speech_new_may_day", 60, 120),              # no pulse: speech
    ("real_ambient_ossuary5", 0, 60),                  # no pulse: ambient
    ("synth_mus_jump_100_140", 20, 80),                # tempo jump, exact truth
]
# condition -> (audio variant, speaker, volume)
# Volumes never above 0.50 (owner, 2026-10-03: too loud in the room); device_test clamps too.
CONDS = {
    "near": ("dry", JBL, 0.35),
    "loud": ("dry", JBL, 0.50),
    "quiet": ("quiet", JBL, 0.35),   # -18 dB
    "far": ("far", JBL, 0.35),       # hall reverb, -10 dB
    "crowd": ("crowd", JBL, 0.35),   # babble at SNR 0 dB
    "small": ("dry", REALTEK, 1.00),
}
# "small" (laptop speaker) is out: the phone does not hear it on this desk (smoke 2026-10-03,
# NO AUDIO) and the JBL powers off while it idles.
# MATRIX_VOL_SCALE scales every room's speaker volume (loud sessions the owner allows; with
# PROBE_VOL_MAX for device_test's cap). Batches with different scales are not comparable.
VOL_SCALE = float(os.environ.get("MATRIX_VOL_SCALE", "1"))
CONDS = {c: (v, s, round(min(1.0, vol * VOL_SCALE), 3)) for c, (v, s, vol) in CONDS.items()}
OTHERS = ["loud", "quiet", "far", "crowd"]
BABBLE = [("real_speech_new_may_day", (0, 37, 81)), ("synth_speech_n3", (0, 11, 23))]


def load(track, a=0.0, b=None):
    y, sr = sf.read(CORPUS / track / "audio.wav", dtype="float32", always_2d=True)
    y = y.mean(axis=1)
    if sr != SR:
        raise SystemExit(f"{track}: {sr} Hz, expected {SR}")
    return y[int(a * SR): None if b is None else int(b * SR)]


def clip_ref(ref, a, b):
    def shift(v):
        if isinstance(v, (int, float)):
            return round(v - a, 4) if a <= v < b else None
        if isinstance(v, dict) and "start" in v and "end" in v:
            s, e = max(v["start"], a), min(v["end"], b)
            return {**v, "start": round(s - a, 4), "end": round(e - a, 4)} if e > s else None
        return v
    out = dict(ref)
    for k, v in ref.items():
        if isinstance(v, list) and k != "overrides_applied":
            out[k] = [x for x in map(shift, v) if x is not None]
    out["duration_s"] = float(b - a)
    out["clip"] = {"from": a, "to": b}
    return out


def hall(y):
    """RT60 1.8 s, 20 ms predelay, tail low-passed at 4 kHz, DRR -3 dB (seed 0)."""
    rng = np.random.default_rng(0)
    n = int(1.8 * SR)
    tail = rng.standard_normal(n) * np.exp(-6.91 * np.arange(n) / n)
    tail = sosfilt(butter(2, 4000, fs=SR, output="sos"), tail)
    tail *= np.sqrt(10 ** (3 / 10) / np.sum(tail ** 2))  # reverb energy +3 dB over direct
    ir = np.zeros(int(0.02 * SR) + n)
    ir[0] = 1.0
    ir[int(0.02 * SR):] += tail
    w = fftconvolve(y, ir)[: len(y)]
    return w * (np.sqrt(np.mean(y ** 2)) / (np.sqrt(np.mean(w ** 2)) + 1e-12))


def babble(n):
    out = np.zeros(n, dtype=np.float64)
    for track, offs in BABBLE:
        s = load(track)
        for o in offs:
            r = np.roll(np.tile(s, n // len(s) + 2), -int(o * SR))[:n]
            out += r / (np.sqrt(np.mean(r ** 2)) + 1e-12)
    return out / np.sqrt(np.mean(out ** 2))


def fade(y):
    k = int(0.05 * SR)
    y = y.copy()
    y[:k] *= np.linspace(0, 1, k)
    y[-k:] *= np.linspace(1, 0, k)
    return y


def render(_args):
    for track, a, b in WINDOWS:
        ref = clip_ref(json.loads((CORPUS / track / "reference.json").read_text()), a, b)
        dry = fade(load(track, a, b).astype(np.float64))
        pulse = [s for s in ref["segments"] if s["label"] == "pulse"]
        idx = np.concatenate([np.arange(int(s["start"] * SR), int(s["end"] * SR)) for s in pulse]) if pulse else None
        p_rms = np.sqrt(np.mean((dry[idx] if idx is not None and len(idx) else dry) ** 2))
        variants = {
            "dry": dry,
            "quiet": dry * 10 ** (-18 / 20),
            "far": hall(dry) * 10 ** (-10 / 20),
            "crowd": None,
        }
        mix = dry + babble(len(dry)) * p_rms  # SNR 0 dB against the pulse-part rms
        variants["crowd"] = mix * (np.max(np.abs(dry)) / (np.max(np.abs(mix)) + 1e-12))
        for v, y in variants.items():
            d = RENDER / v / track
            d.mkdir(parents=True, exist_ok=True)
            y = np.clip(y, -1, 1).astype(np.float32)
            sf.write(d / "audio.wav", y, SR, subtype="PCM_16")
            r = dict(ref, audio_sha256=hashlib.sha256((d / "audio.wav").read_bytes()).hexdigest(), variant=v)
            (d / "reference.json").write_text(json.dumps(r, indent=1))
        print(f"rendered {track} [{a}-{b}] pulse rms {20 * np.log10(p_rms + 1e-12):.1f} dBFS")


def cells(plan, tracks, conds, arm_b, arm_a=""):
    if plan == "baseline":
        for i, (t, _, _) in enumerate(tracks):
            rot = conds[i % len(conds):] + conds[:i % len(conds)]
            yield from [(t, "near", "a", "")] + [(t, c, "", "") for c in rot] + [(t, "near", "b", "")]
    elif plan == "collect":
        # One near run per FULL corpus track: phone traces with exact truth for phone_eval.
        for t, _, _ in tracks:
            yield (t, "near", "", "")
    elif plan == "ab":
        for i, (t, _, _) in enumerate(tracks):
            for j, c in enumerate(conds):
                order = "ABBA" if (i + j) % 2 == 0 else "BAAB"
                for k, arm in enumerate(order):
                    yield (t, c, f"{k}", arm_b if arm == "B" else arm_a)


def run(args):
    if args.plan == "collect":
        tracks = [(t, 0, None) for t in args.tracks.split(",")]
    else:
        tracks = [WINDOWS[int(i) - 1] for i in args.tracks.split(",")] if args.tracks else WINDOWS
    conds = args.conds.split(",") if args.conds else (OTHERS if args.plan == "baseline" else ["near"])
    base = OUT / args.batch
    base.mkdir(parents=True, exist_ok=True)
    plan = list(cells(args.plan, tracks, conds, args.arm_b, args.arm_a))
    (base / "plan.json").write_text(json.dumps({"plan": args.plan, "arm_b": args.arm_b, "speaker": JBL,
                                                "conds": CONDS, "cells": plan}, indent=1))
    bash = os.environ.get("BASH", "bash")
    for n, (t, c, tag, arm) in enumerate(plan):
        variant, spk, vol = CONDS[c]
        name = f"{n:03d}_{c}{'_' + tag if tag else ''}{'_B' if arm and arm == args.arm_b else ''}"
        out = base / t / name
        sc = out / f"{t}.score.json"
        if sc.exists() and json.loads(sc.read_text()).get("valid"):
            continue
        print(f"[{n + 1}/{len(plan)}] {t} {name}", flush=True)
        env = dict(os.environ, TRACKS=t, CORPUS="corpus" if args.plan == "collect" else f"eval/device_corpus/{variant}", OUT=str(out.relative_to(ROOT)).replace("\\", "/"),
                   PROBE_SPEAKER=spk, PROBE_VOL=str(vol), TRACE="1",
                   EXTRA_CFG=arm or os.environ.get("EXTRA_CFG", ""))
        r = subprocess.run([bash, "tools/device/device_test.sh"], cwd=ROOT, env=env)
        if r.returncode == 3 and c == "quiet":
            # The JBL Flip 6 gates a very low input (entertainer at -18 dB: phone rms 0.0004, 2026-10-05)
            # while louder cells play fine: a silent quiet cell is a lost cell, not a dead speaker.
            print("   quiet cell silent at the phone (speaker gate), skipped", flush=True)
            continue
        if r.returncode in (2, 3, 4):
            # 2 = no phone / no speaker endpoint, 3 = the phone heard nothing,
            # 4 = the speaker dropped mid-file: every later cell would fail too.
            print(f"   stopping the batch (exit {r.returncode}); rerun resumes here", flush=True)
            raise SystemExit(r.returncode)
        if r.returncode != 0:
            print(f"   cell failed (exit {r.returncode}), continuing", flush=True)


def rescore(args):
    """Re-score every cell from its pulled log (new references, scorer fixes). The
    validity rules are device_test.sh's, plus: the marker must lie after the start."""
    py = sys.executable
    for log in sorted((OUT / args.batch).glob("*/*/*.log.jsonl")):
        track = log.name.split(".")[0]
        cond = log.parent.name.split("_", 1)[1].split("_")[0]
        corpus = (ROOT / "corpus" / track) if (OUT / args.batch / "plan.json").exists() and             json.loads((OUT / args.batch / "plan.json").read_text()).get("plan") == "collect" else RENDER / CONDS[cond][0] / track
        sc = log.with_name(f"{track}.score.json")
        if args.out:  # leave the batch's own scores untouched
            sc = ROOT / args.out / args.batch / log.parent.parent.name / log.parent.name / sc.name
            sc.parent.mkdir(parents=True, exist_ok=True)
        r = subprocess.run([py, "tools/device/score_device.py", "--log", str(log), "--track", str(corpus),
                            "--json", str(sc)], cwd=ROOT, capture_output=True, text=True)
        if r.returncode != 0:
            print(f"{log.parent.name} {track}: scoring failed: {r.stderr.strip()[-200:]}")
            continue
        d = json.loads(sc.read_text())
        rows_ = [json.loads(x) for x in log.read_text(encoding="utf-8").splitlines() if x.strip()]
        ticks = [x for x in rows_ if x.get("why") == "tick"]
        first_loud = next((x["t"] for x in ticks if (x.get("rms") or 0) > 0.005), None)
        dur = sf.info(corpus / "audio.wav").duration
        why = []
        if first_loud is None or first_loud < 1000:
            why.append(f"sound already playing when the show started (first loud tick {first_loud} ms)")
        if max(x["t"] for x in rows_) < d["lag_s"] * 1000 + dur * 1000 - 1500:
            why.append("log ends before the track")
        if d["lag_s"] < 0:
            why.append(f"marker before the show start (lag {d['lag_s']} s)")
        d["valid"], d["invalid_why"] = not why, why
        sc.write_text(json.dumps(d, indent=1))
        print(f"{log.parent.parent.name[:24]:24s} {log.parent.name:14s} {d['score']:6.2f} {'valid' if not why else why}")


def rows(batch):
    for sc in sorted((OUT / batch).glob("*/*/*.score.json")):
        d = json.loads(sc.read_text())
        cond = sc.parent.name.split("_", 1)[1]
        yield {"track": d["track"], "cell": sc.parent.name, "cond": cond.split("_")[0],
               "arm": "B" if cond.endswith("_B") else "A", "d": d}


def report(args):
    import statistics as st
    R = list(rows(args.batch))
    print(f"| track | cell | valid | marker dB | p50 dB | score | status | on_beat | tempo | lag ms | hold s | lat s | wd |")
    print("|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for r in R:
        d, m = r["d"], r["d"]["metrics"]
        lat = [x["latency_s"] for x in m.get("latencies") or []]
        print(f"| {r['track'][:26]} | {r['cell']} | {int(bool(d.get('valid')))} | {d.get('level', {}).get('marker_db')} | "
              f"{d.get('level', {}).get('p50_db')} | {d['score']} | {d['status']} | {m.get('on_beat_share')} | "
              f"{m.get('tempo_strict')} | {m.get('grid_lag_ms')} | {m.get('pulse_max_hold_s')} | "
              f"{lat[0] if lat else None} | {d.get('forced_pulse', {}).get('wd')} |")
    # T7: delta to the mean of the track's near runs (same batch, same arm)
    by = {}
    for r in R:
        if r["d"].get("valid"):
            by.setdefault((r["track"], r["arm"]), {}).setdefault(r["cond"], []).append(r["d"])
    print("\n| cond | judged | median Δ | worst Δ | new FAIL | flagged |")
    print("|---|---|---|---|---|---|")
    for c in CONDS:
        ds, flagged, newfail = [], [], 0
        for (t, arm), cs in by.items():
            near = cs.get("near", [])
            if c == "near" or c not in cs or len(near) < 1:
                continue
            nm = st.mean(x["score"] for x in near)
            for x in cs[c]:
                dlt = x["score"] - nm
                ds.append(dlt)
                nf = x["status"] == "FAIL" and all(n["status"] == "PASS" for n in near)
                newfail += nf
                if dlt <= -10 or nf:
                    flagged.append(f"{t[:20]}({dlt:+.0f})")
        if ds:
            print(f"| {c} | {len(ds)} | {st.median(ds):+.1f} | {min(ds):+.1f} | {newfail} | {', '.join(flagged)} |")
    near_pairs = [[x["score"] for x in cs["near"]] for cs in by.values() if len(cs.get("near", [])) >= 2]
    if near_pairs:
        print(f"\nnear repeat |a-b|: median {st.median(abs(p[0] - p[1]) for p in near_pairs):.1f}, "
              f"max {max(abs(p[0] - p[1]) for p in near_pairs):.1f} (n={len(near_pairs)})")


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("render")
    r = sub.add_parser("run")
    r.add_argument("--batch", required=True)
    r.add_argument("--plan", choices=["baseline", "ab", "collect"], default="baseline")
    r.add_argument("--tracks", default="", help="1-based WINDOWS indexes, e.g. 1,3,9 (collect: corpus names)")
    r.add_argument("--conds", default="")
    r.add_argument("--arm-b", default="", help="k=v,... for the B arm (plan ab)")
    r.add_argument("--arm-a", default="", help="k=v,... for the A arm (plan ab), e.g. the previous lever")
    p = sub.add_parser("report")
    p.add_argument("--batch", required=True)
    rs = sub.add_parser("rescore")
    rs.add_argument("--batch", required=True)
    rs.add_argument("--out", default="", help="write the scores under <out>/<batch>/ instead of in place, e.g. eval/t30_align")
    a = ap.parse_args()
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    {"render": render, "run": run, "report": report, "rescore": rescore}[a.cmd](a)


if __name__ == "__main__":
    main()

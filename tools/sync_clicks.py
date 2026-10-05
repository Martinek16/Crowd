# Group sync click test (issue-23, sync spec M0): how far apart the phones'
# beats really are, from one laptop recording.
#
#   python tools/sync_clicks.py rec.wav                 # all tones found
#   python tools/sync_clicks.py rec.wav --phones 2 --ref 2900 --csv beats.csv
#   python tools/sync_clicks.py rec.wav --phones 1         # one phone: every beat, how even
#   python tools/sync_clicks.py --selftest
#
# With `sync_click_enabled` = 1 every phone in a group show plays a 25 ms tone
# 300 ms after each beat of the shared grid. Each phone has its own tone (from
# its avatar seed, table below = SyncTelemetry.toneTableHz). The 300 ms is the
# same on every phone and the native player places the click by the audio
# output clock, so phone-to-phone differences in the recording are the
# differences in when each phone crossed the beat — the error of the clock
# and grid, which is what the audience sees (minus display latency, which
# this does not measure).
#
# Tones: 2900-5400 Hz in 250 Hz steps, so the 2nd and 3rd harmonics of a
# distorting phone speaker (2x the lowest tone = 5800) fall above every tone
# and its guard bands instead of onto another phone. Always pass --phones:
# fewer tones found than phones FAILS (a collision or a silent phone).
#
# Per tone: band-pass (+-60 Hz, the same width for every tone so the envelope
# bias is identical and cancels), envelope, onset = 50 % of the click's peak.
# A click must be 8-60 ms long and carry 4x the energy of the bands half-way
# to the neighbouring tones (sustained notes in the music are longer,
# broadband hits are nearly as loud in the guard bands) and reach 30 % of the
# tone's median click peak (one speaker, one distance). Clicks are paired to
# the reference phone's nearest click within --pair-ms. Resolution (selftest,
# a snare on every click): one onset is off by p95 1.5 ms, max 3 ms.
#
# Only the span where every phone clicks is judged (start the recording
# whenever). Inside it, a beat where a phone has no click within --pair-ms is
# MISSING and fails the test: a beat that late is exactly what this is for.
#
# Needs numpy + scipy: tools/corpus/.venv/Scripts/python.exe has both.
import argparse
import json
import os
import sys
import tempfile

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, hilbert, sosfiltfilt

TONES_HZ = [2900, 3150, 3400, 3650, 3900, 4150, 4400, 4650, 4900, 5150, 5400]

HALF_BW_HZ = 60
GUARD_HZ = 125  # half-way between two tones of the table
GUARD_HALF_BW_HZ = 30
MIN_CLICK_MS, MAX_CLICK_MS = 8, 60
MIN_GAP_MS = 120
TONAL_RATIO = 4.0
MIN_PEAK_FRACTION = 0.3
TARGET_P95_MS, TARGET_MAX_MS = 20.0, 40.0  # spec section 1
# One phone: interval vs beat period. One render frame (8-17 ms) is the
# expected scatter; more means the click or the beat crossing swings.
SINGLE_P95_MS = 20.0


def load(path):
    sr, x = wavfile.read(path)
    x = x.astype(np.float64)
    if x.ndim > 1:
        x = x.mean(axis=1)
    peak = np.max(np.abs(x)) or 1.0
    return sr, x / peak


def envelope(x, sr, lo, hi):
    sos = butter(4, [lo, hi], btype="bandpass", fs=sr, output="sos")
    env = np.abs(hilbert(sosfiltfilt(sos, x)))
    k = max(1, int(sr * 0.001))  # 1 ms smoothing
    return np.convolve(env, np.ones(k) / k, mode="same")


def find_clicks(x, sr, f):
    """Onset times (s) of the clicks at tone f."""
    env = envelope(x, sr, f - HALF_BW_HZ, f + HALF_BW_HZ)
    g = GUARD_HALF_BW_HZ
    guard = 0.5 * (
        envelope(x, sr, f - GUARD_HZ - g, f - GUARD_HZ + g)
        + envelope(x, sr, f + GUARD_HZ - g, f + GUARD_HZ + g)
    )
    floor = np.median(env)
    thr = max(6 * floor, 0.15 * np.percentile(env, 99.9))
    above = env > thr
    edges = np.flatnonzero(np.diff(above.astype(np.int8)))
    if above[0]:
        edges = np.r_[0, edges]
    if above[-1]:
        edges = np.r_[edges, len(env) - 1]
    cands = []  # (onset s, peak)
    for a, b in zip(edges[::2], edges[1::2]):
        dur_ms = (b - a) * 1000 / sr
        if not MIN_CLICK_MS <= dur_ms <= MAX_CLICK_MS:
            continue
        seg = env[a : b + 1]
        p = a + int(np.argmax(seg))
        # Tonal: the band must carry TONAL_RATIO x the guard bands over the
        # whole click. Broadband hits (snare, clap) sit near 2x; clicks >= 6x.
        span = slice(a, b + 1)
        if env[span].mean() < TONAL_RATIO * guard[span].mean():
            continue
        half = 0.5 * env[p]
        i = p
        while i > a and env[i - 1] >= half:
            i -= 1
        # linear interpolation between i-1 (below) and i (at/above)
        if i > 0 and env[i] != env[i - 1]:
            t = (i - 1) + (half - env[i - 1]) / (env[i] - env[i - 1])
        else:
            t = float(i)
        cands.append((t / sr, env[p]))
    # One phone's clicks come from one speaker at one distance: a candidate
    # far weaker than the rest is music leaking into the band.
    if cands:
        floor_peak = MIN_PEAK_FRACTION * np.median([pk for _, pk in cands])
        cands = [(t, pk) for t, pk in cands if pk >= floor_peak]
    onsets = []
    for t, _ in cands:
        if onsets and (t - onsets[-1]) * 1000 < MIN_GAP_MS:
            continue
        onsets.append(t)
    return np.array(onsets)


def pctl(v, q):
    return float(np.percentile(v, q)) if len(v) else float("nan")


def single_phone(clicks, tone, out=print):
    """One phone (pre-M1 check): is the click on every beat, and how even?
    Intervals are compared with their running median (the beat period, which
    follows tempo changes). An interval near 2x / 3x the period = 1 / 2
    missing beats; one far shorter than the period = an extra click. The deviation includes the render frame the beat was seen
    on (one frame = 8-17 ms at 120-60 Hz), so it is the same quantisation the
    display has, not only the audio path."""
    ioi = np.diff(clicks) * 1000
    if len(ioi) < 8:
        out("too few clicks for one phone")
        return {"tone": tone, "n": len(clicks), "pass": False}
    k = 9
    med = np.array([np.median(ioi[max(0, i - k):i + k + 1]) for i in range(len(ioi))])
    steps = np.rint(ioi / med).astype(int)
    missing = int(np.sum(np.clip(steps - 1, 0, None)))
    extra = int(np.sum(steps == 0))
    one = steps == 1
    dev = np.abs(ioi[one] - med[one])
    dmax = float(dev.max()) if len(dev) else float("nan")
    bpm = 60000.0 / float(np.median(med))
    ok = (missing == 0 and extra == 0 and len(dev) > 0
          and pctl(dev, 95) <= SINGLE_P95_MS)
    out(f"one phone, tone {tone} Hz: {len(clicks)} clicks, ~{bpm:.1f} BPM | interval vs "
        f"beat period p50 {pctl(dev, 50):.1f}  p95 {pctl(dev, 95):.1f}  max {dmax:.1f} ms"
        + (f" | MISSING {missing} beats" if missing else "")
        + (f" | EXTRA {extra} clicks" if extra else "")
        + f"  -> {'OK' if ok else 'CHECK'} (p95 <= {SINGLE_P95_MS:.0f}, none missing/extra)")
    return {"tone": tone, "n": len(clicks), "bpm": bpm, "missing": missing,
            "extra": extra, "p50": pctl(dev, 50), "p95": pctl(dev, 95), "max": dmax,
            "pass": ok}


def analyse(x, sr, tones=None, ref=None, phones=None, pair_ms=150.0, csv=None, out=print):
    tones = [f for f in (tones or TONES_HZ) if f + GUARD_HZ + GUARD_HALF_BW_HZ < sr / 2]
    clicks = {f: find_clicks(x, sr, f) for f in tones}
    most = max((len(c) for c in clicks.values()), default=0)
    found = {f: c for f, c in clicks.items() if len(c) >= max(10, 0.2 * most)}
    out(f"recording {len(x) / sr:.1f} s @ {sr} Hz")
    for f, c in sorted(found.items()):
        out(f"  tone {f:5d} Hz: {len(c)} clicks")
    short = bool(phones and len(found) < phones)
    if short:
        out(f"FAIL: {len(found)} tones for {phones} phones - two phones share a "
            "tone (give one a different avatar) or a phone did not click.")
    elif not phones:
        out("note: no --phones given, a phone that never clicked goes unnoticed")
    if phones and len(found) > phones:
        out(f"WARNING: {len(found)} tones for {phones} phones - something else in "
            "the room plays one of the tones; pass --tones.")
    if phones == 1 and found:
        f = ref if ref in found else max(found, key=lambda k: len(found[k]))
        return {"single": single_phone(found[f], f, out)}
    if len(found) < 2:
        out("need at least two phones' clicks")
        return None
    ref = ref if ref in found else max(found, key=lambda f: len(found[f]))
    others = [f for f in sorted(found) if f != ref]
    win = pair_ms / 1000
    # Judge only where every phone clicks: a recording started or stopped
    # while one phone was not yet / no longer clicking is not a sync error.
    t0 = max(c[0] for c in found.values()) - win
    t1 = min(c[-1] for c in found.values()) + win
    rows = []  # per reference click: {tone: diff_ms}
    for t in found[ref]:
        if not t0 <= t <= t1:
            continue
        row = {}
        for f in others:
            c = found[f]
            j = np.searchsorted(c, t)
            best = None
            for k in (j - 1, j):
                if 0 <= k < len(c) and abs(c[k] - t) <= win:
                    if best is None or abs(c[k] - t) < abs(best - t):
                        best = c[k]
            if best is not None:
                row[f] = (best - t) * 1000
        rows.append((t, row))
    out(f"reference: {ref} Hz ({len(rows)} beats where every phone clicks)")
    result = {"ref": ref, "pairs": {}}
    for f in others:
        d = np.array([r[f] for _, r in rows if f in r])
        missing = sum(1 for _, r in rows if f not in r)
        if not len(d):
            out(f"  {f} Hz: no clicks within {pair_ms:.0f} ms of the reference")
            result["pairs"][f] = {"n": 0, "missing": missing}
            continue
        a = np.abs(d)
        jit = np.abs(d - np.median(d))
        out(f"  {f} vs {ref}: n={len(d)}  median {np.median(d):+.1f} ms | "
            f"|diff| p50 {pctl(a, 50):.1f}  p95 {pctl(a, 95):.1f}  max {a.max():.1f} ms | "
            f"around median p95 {pctl(jit, 95):.1f} ms"
            + (f" | MISSING {missing} (> {pair_ms:.0f} ms off)" if missing else ""))
        result["pairs"][f] = {"n": len(d), "missing": missing, "median": float(np.median(d)),
                              "p50": pctl(a, 50), "p95": pctl(a, 95), "max": float(a.max())}
    full = [r for _, r in rows if len(r) == len(others)]
    missing_beats = len(rows) - len(full)
    if full:
        spread = np.array([max(0.0, *r.values()) - min(0.0, *r.values()) for r in full])
        ok = (not short and missing_beats == 0 and pctl(spread, 95) <= TARGET_P95_MS
              and spread.max() <= TARGET_MAX_MS)
        out(f"all {len(found)} phones, spread per beat (n={len(spread)}): "
            f"p50 {pctl(spread, 50):.1f}  p95 {pctl(spread, 95):.1f}  max {spread.max():.1f} ms"
            + (f", {missing_beats} beats MISSING a phone" if missing_beats else "")
            + f"  -> {'PASS' if ok else 'FAIL'} (target p95 <= {TARGET_P95_MS:.0f}, "
            f"max <= {TARGET_MAX_MS:.0f}, none missing, every phone heard)")
        result["spread"] = {"n": len(spread), "missing": missing_beats, "p50": pctl(spread, 50),
                            "p95": pctl(spread, 95), "max": float(spread.max()), "pass": bool(ok),
                            "values": [round(float(v), 2) for v in spread]}
    else:
        out(f"no beat with every phone within {pair_ms:.0f} ms -> FAIL")
        result["spread"] = {"n": 0, "missing": missing_beats, "pass": False}
    if csv:
        with open(csv, "w") as fh:
            fh.write("t_s," + ",".join(f"d{f}_ms" for f in others) + "\n")
            for t, r in rows:
                fh.write(f"{t:.4f}," + ",".join(f"{r[f]:.2f}" if f in r else "" for f in others) + "\n")
        out(f"per-beat rows -> {csv}")
    return result


def synth(sr=48000, seconds=60, bpm=120, seed=1,
          phones=((2900, 0.0), (4150, 7.0), (5150, -12.0)),
          distort=None, late_every=0, late_ms=0.0, skip_every=0, extra_every=0):
    """Recording of phones clicking with known offsets (ms) + 2 ms jitter, over
    noise, a kick drum and snares on the clicks. `distort` = tone whose speaker
    adds a 2nd (-14 dB) and 3rd (-20 dB) harmonic. The last phone is `late_ms`
    late on every `late_every`-th beat and silent on every `skip_every`-th,
    with an extra click 150 ms after every `extra_every`-th beat.
    Returns (sr, x, truth[tone] = onsets s)."""
    rng = np.random.default_rng(seed)
    n = sr * seconds
    x = 0.02 * rng.standard_normal(n)
    beat = 60.0 / bpm
    kick_t = np.arange(int(sr * 0.12)) / sr
    kick = np.sin(2 * np.pi * 60 * kick_t) * np.exp(-kick_t * 30)
    for b in np.arange(0.25, seconds - 0.5, beat):
        i = int(b * sr)
        x[i : i + len(kick)] += 0.8 * kick
        if rng.random() < 0.5:  # snare-like broadband hit
            j = int((b + beat / 2) * sr)
            x[j : j + int(0.05 * sr)] += 0.3 * rng.standard_normal(int(0.05 * sr))
    truth = {}
    m = int(sr * 0.025)
    att, rel = int(sr * 0.002), int(sr * 0.010)
    env = np.ones(m)
    env[:att] = 0.5 * (1 - np.cos(np.pi * np.arange(att) / att))
    env[m - rel :] = 0.5 * (1 - np.cos(np.pi * (rel - np.arange(rel)) / rel))
    k = np.arange(m) / sr
    for p, (f, off_ms) in enumerate(phones):
        wave = np.sin(2 * np.pi * f * k)
        if f == distort:
            wave = wave + 0.2 * np.sin(2 * np.pi * 2 * f * k) + 0.1 * np.sin(2 * np.pi * 3 * f * k)
        ts = []
        for q, b in enumerate(np.arange(1.0, seconds - 1.0, beat)):
            last = p == len(phones) - 1
            if skip_every and last and q % skip_every == skip_every - 1:
                continue
            late = late_ms if (late_every and last and q % late_every == 0) else 0.0
            t = b + (off_ms + late + rng.normal(0, 2.0)) / 1000
            i = int(round(t * sr))
            if i + m < n:
                x[i : i + m] += 0.25 * wave * env
                ts.append(i / sr)
            if extra_every and last and q % extra_every == extra_every - 1:
                j = i + int(0.150 * sr)
                if j + m < n:
                    x[j : j + m] += 0.25 * wave * env
                    ts.append(j / sr)
        truth[f] = np.array(ts)
    return sr, x / np.max(np.abs(x)), truth


def selftest():
    # 1. Three phones, one with a distorting speaker: no phantom phone, every
    #    click found, offsets recovered.
    sr, x, truth = synth(distort=2900)
    lines = []
    res = analyse(x, sr, phones=3, out=lines.append)
    print("\n".join(lines))
    assert res is not None and res["ref"] in truth
    assert set(res["pairs"]) | {res["ref"]} == set(truth), "phantom or lost tone"
    for f, true in truth.items():
        got = find_clicks(x, sr, f)
        assert len(got) == len(true), (f, len(got), len(true))
        # Onset bias is the same for every tone, so only the scatter matters.
        # The synthetic snares land on the clicks, as real music does; they
        # move single onsets by up to ~2.5 ms.
        e = (got - true) * 1000
        err = np.abs(e - np.median(e))
        assert np.percentile(err, 95) < 1.5 and err.max() < 3.0, (f, err.max())
    # Recovered per-beat differences match the truth within 1 ms.
    ref = res["ref"]
    for f in truth:
        if f == ref:
            continue
        true_d = (truth[f] - truth[ref]) * 1000
        assert abs(res["pairs"][f]["median"] - np.median(true_d)) < 1.0
        assert abs(res["pairs"][f]["max"] - np.abs(true_d).max()) < 1.0
    assert res["spread"]["missing"] == 0
    first = res
    # 2. Two phones 5 ms apart, the second 200 ms late on every 5th beat:
    #    those beats are MISSING and the test fails, though the rest is tight.
    sr, x, truth = synth(seconds=30, phones=((3400, 0.0), (4650, 5.0)),
                         late_every=5, late_ms=200.0)
    lines = []
    res = analyse(x, sr, phones=2, ref=3400, out=lines.append)
    print("\n".join(lines))
    assert res["spread"]["missing"] >= 10 and not res["spread"]["pass"], res["spread"]
    assert res["spread"]["p95"] < 20.0  # the tight beats alone would pass
    # --json / --table: pooling two runs keeps every beat and every miss.
    with tempfile.TemporaryDirectory() as d:
        paths = []
        for i, r in enumerate((first, res)):
            paths.append(os.path.join(d, f"r{i}.json"))
            with open(paths[-1], "w") as fh:
                json.dump(r, fh, default=float)
        pooled = table([("case", paths)], out=lambda _: None)["case"]
    assert pooled["n"] == first["spread"]["n"] + res["spread"]["n"]
    assert pooled["missing"] == res["spread"]["missing"] and not pooled["pass"]
    # 3. Three phones expected, two heard: FAIL even though the two agree.
    sr, x, truth = synth(seconds=30, phones=((3400, 0.0), (4650, 3.0)))
    res = analyse(x, sr, phones=3, out=lambda _: None)
    assert not res["spread"]["pass"], res["spread"]
    # 4. One phone (pre-M1 check): steady clicks pass; a silent beat every
    #    10th is counted as missing.
    sr, x, truth = synth(seconds=30, phones=((2900, 0.0),))
    one = analyse(x, sr, phones=1, out=lambda _: None)["single"]
    assert one["pass"] and one["missing"] == 0 and one["p95"] < 8.0, one
    assert abs(one["bpm"] - 120.0) < 1.0, one
    sr, x, truth = synth(seconds=30, phones=((2900, 0.0),), skip_every=10)
    one = analyse(x, sr, phones=1, out=lambda _: None)["single"]
    assert not one["pass"] and one["missing"] == 5, one
    sr, x, truth = synth(seconds=30, phones=((2900, 0.0),), extra_every=10)
    one = analyse(x, sr, phones=1, out=lambda _: None)["single"]
    assert not one["pass"] and one["extra"] == 5, one
    print("selftest OK")


def table(groups, out=print):
    """M1 table from --json results: one row per run, then the runs of each
    case pooled (all beats together). groups = [(label, [json paths])]."""
    out("| case | run | beats | missing | p50 ms | p95 ms | max ms | verdict |")
    out("|---|---|---|---|---|---|---|---|")
    pooled = {}
    for label, paths in groups:
        vals, missing = [], 0
        for path in paths:
            with open(path) as fh:
                s = json.load(fh).get("spread", {})
            v = s.get("values", [])
            vals += v
            missing += s.get("missing", 0)
            out(f"| {label} | {path} | {s.get('n', 0)} | {s.get('missing', 0)} | "
                f"{pctl(v, 50):.1f} | {pctl(v, 95):.1f} | {max(v, default=float('nan')):.1f} | "
                f"{'PASS' if s.get('pass') else 'FAIL'} |")
        ok = (missing == 0 and bool(vals) and pctl(vals, 95) <= TARGET_P95_MS
              and max(vals) <= TARGET_MAX_MS)
        out(f"| **{label}** | all {len(paths)} | {len(vals)} | {missing} | {pctl(vals, 50):.1f} | "
            f"{pctl(vals, 95):.1f} | {max(vals, default=float('nan')):.1f} | "
            f"**{'PASS' if ok else 'FAIL'}** |")
        pooled[label] = {"n": len(vals), "missing": missing, "p50": pctl(vals, 50),
                         "p95": pctl(vals, 95), "max": max(vals, default=float("nan")), "pass": ok}
    return pooled


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("wav", nargs="?")
    ap.add_argument("--json", help="also write the result (with per-beat spreads) here")
    ap.add_argument("--table", nargs="+", metavar="LABEL=a.json,b.json",
                    help="print the M1 table from earlier --json results")
    ap.add_argument("--ref", type=int, help="reference tone (e.g. the host's)")
    ap.add_argument("--phones", type=int, help="phones in the test (warns on a tone collision)")
    ap.add_argument("--tones", help="comma list to search instead of the full table")
    ap.add_argument("--pair-ms", type=float, default=150.0)
    ap.add_argument("--csv")
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest:
        selftest()
        return
    if a.table:
        groups = []
        for g in a.table:
            label, _, paths = g.partition("=")
            groups.append((label, [p for p in paths.split(",") if p]))
        table(groups)
        return
    if not a.wav:
        ap.error("wav file required (or --selftest / --table)")
    sr, x = load(a.wav)
    tones = [int(t) for t in a.tones.split(",")] if a.tones else None
    res = analyse(x, sr, tones=tones, ref=a.ref, phones=a.phones, pair_ms=a.pair_ms, csv=a.csv)
    if a.json and res:
        res["wav"] = a.wav
        with open(a.json, "w") as fh:
            json.dump(res, fh, default=float)
    verdict = (res or {}).get("single") or (res or {}).get("spread") or {}
    sys.exit(0 if verdict.get("pass") else 1)


if __name__ == "__main__":
    main()

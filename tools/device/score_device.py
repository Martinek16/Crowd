"""Score a phone's show log against a corpus track, with the eval's own metrics.

    python tools/device/score_device.py --log log.jsonl --track corpus/<track> [--json out.json]

The phone's `t` is its own audio clock, which started before the laptop pressed
play. The log is put on the file's timeline by ACOUSTICS, not by clocks: the
`rms` column (what the microphone heard, 10 Hz ticks) is cross-correlated with
the rms envelope of what was PLAYED — the sync marker (tools/device/marker.py)
followed by the track — and the best lag (parabola-refined) maps phone time to
file time. Without the marker (`--no-marker`, e.g. a field log of a known
song) periodic music can lock a bar off. That lag absorbs every latency up to the frame
timestamp (laptop output, air, capture), so what is left between a swap row
and the photon is the app's decision → frame time, which the phone MEASURES
(`end` row: `disp_raster_p50_ms`, FrameTiming), plus one refresh period
(raster finish → scan-out, `refresh_hz`) and the panel response
(`scoring.json` → `panel_response_ms`, the only constant left).
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
import soundfile as sf

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/eval"))
import metrics  # noqa: E402

sys.path.insert(0, str(ROOT / "tools/device"))
import marker as sync  # noqa: E402

STEP = 0.1


def envelope_file(wav: Path, with_marker: bool):
    y, sr = sf.read(str(wav), dtype="float32", always_2d=True)
    y = y.mean(axis=1)
    if with_marker:
        y = sync.played(y, sr)
    # Same measure as the log's tick rows: the loudest ~21 ms frame per 100 ms.
    f = int(sr * 0.021)
    n = len(y) // f
    frame_rms = np.sqrt((y[: n * f].reshape(n, f) ** 2).mean(axis=1))
    per = int(round(STEP / 0.021))
    k = len(frame_rms) // per
    return frame_rms[: k * per].reshape(k, per).max(axis=1)


def envelope_log(events):
    ticks = [(e["t"] / 1000.0, e["rms"]) for e in events if e["why"] == "tick" and e.get("rms") is not None]
    if not ticks:
        raise SystemExit("log has no tick rows with rms")
    t = np.array([x for x, _ in ticks])
    v = np.array([x for _, x in ticks])
    grid = np.arange(0, t[-1], STEP)
    return np.interp(grid, t, v)


def marker_lag(events, last=False):
    """Phone time of the marker's first click: the first run of five tick peaks
    whose gaps match CLICKS_S within ±40 ms, the first ≥ 6× the quiet before it,
    the rest ≥ 0.3× the first (100 ms tick rows catch a click's peak unevenly:
    0.44× seen at night volume, 2026-10-01)."""
    pk = [(e["pk"] / 1000.0, e["rms"]) for e in events
          if e["why"] == "tick" and e.get("pk") is not None and e.get("rms") is not None]
    gaps = np.diff(sync.CLICKS_S)
    # last=True (marker after the track): music can fake a click run, the real
    # marker is the last one in the log.
    for i in (range(len(pk) - 1, -1, -1) if last else range(len(pk))):
        t0, v0 = pk[i]
        quiet = [v for t, v in pk[max(0, i - 15):i] if t < t0 - 0.5]
        if not quiet or v0 < 6 * (np.median(quiet) + 1e-4):
            continue
        times, want = [t0], t0
        for g in gaps:
            want += g
            hit = [t for t, v in pk[i + 1:i + 40] if abs(t - want) <= 0.04 and v >= 0.3 * v0]
            if not hit:
                break
            times.append(hit[0])
            want = hit[0]
        if len(times) == len(sync.CLICKS_S):
            # mean over the five clicks: each is one frame (~21 ms) coarse
            return float(np.mean([t - c for t, c in zip(times, sync.CLICKS_S)])) - sync.LEAD_S
    return None


def best_lag(log_env, file_env, max_lag_s=90):
    a = np.log1p(log_env * 100)
    b = np.log1p(file_env * 100)
    a = (a - a.mean()) / (a.std() or 1)
    b = (b - b.mean()) / (b.std() or 1)
    scores = []
    for lag in range(0, min(int(max_lag_s / STEP), len(a) - len(b) // 2)):
        seg = a[lag: lag + len(b)]
        m = min(len(seg), len(b))
        scores.append(float(np.dot(seg[:m], b[:m]) / m) if m > 20 else -1.0)
    s = np.array(scores)
    i = int(np.argmax(s))
    frac = 0.0
    if 0 < i < len(s) - 1:
        den = s[i - 1] - 2 * s[i] + s[i + 1]
        frac = 0.5 * (s[i - 1] - s[i + 1]) / den if den else 0.0
    return (i + frac) * STEP, float(s[i])


# Music alignment (issue-28). `marker_lag` is off by 0 ... -230 ms on some runs: going
# backwards it can accept a run of click TAILS (the decay frames 100-120 ms after
# each click, 0.003-0.02 rms, still >= 6x the silence) as the five clicks. It stays
# as is (history), and the phase metrics are also computed on a lag found by
# cross-correlation: the trace's per-frame rms onsets against the file's rms onsets
# sampled at exactly the same frame times, within +-SEARCH of the marker's lag.
# Music first; the same xcorr on the five clicks guards it (music can lock half a
# beat off: straight_to_the_light, base_n 001_loud, +186 ms at corr 0.29), then the
# clicks, then the marker.
SEARCH_S = 0.25
MUSIC_MIN_CORR = 0.2     # ambient, speech in a crowd, rubato piano stay below
MUSIC_MIN_RATIO = 1.5    # peak / best lag > 60 ms away (half-beat alias)
MUSIC_SPLIT_S = 0.02     # the two halves of the run must agree
CLICKS_MIN_CORR = 0.5    # measured 0.6-1.0 when the marker was heard
CLICKS_SPLIT_S = 0.04
AGREE_S = 0.05           # music vs clicks (measured within ~15 ms when both hold)
FRAME_S = 512 / 48000    # the phone's rms frame (fftSize); a row's t is its END


def load_trace_rms(path: Path, t0_ms: float):
    t, v = [], []
    for line in path.read_text(encoding="utf-8").splitlines():
        if '"features"' in line:
            r = json.loads(line)
            t.append((r["t"] - t0_ms) / 1000.0)
            v.append(r["rms"])
    return np.array(t), np.array(v)


def _onsets(x):
    x = np.log(x + 0.1 * np.median(x) + 1e-7)
    return np.maximum(0.0, np.diff(x, axis=-1))


def _pearson(a, B):
    a = (a - a.mean()) / (a.std() or 1)
    B = B - B.mean(axis=1, keepdims=True)
    sd = B.std(axis=1, keepdims=True)
    return (B / np.where(sd > 0, sd, 1)) @ a / len(a)


def xcorr_lag(tt, tv, y, sr, lag0, lo, hi):
    """Lag (phone s - file s) lining the trace's rms onsets up with the file's
    over file time [lo, hi], 1 ms steps within +-SEARCH_S of lag0, parabola-refined.
    Returns (lag, corr, split_s, ratio) or None: split = |first half - second
    half|, ratio = peak / best corr more than 60 ms from it."""
    win = int(round(FRAME_S * sr))
    c = np.concatenate([[0.0], np.cumsum(y.astype(np.float64) ** 2)])
    lags = lag0 + np.arange(-SEARCH_S, SEARCH_S + 1e-9, 0.001)
    m = SEARCH_S + 0.05
    sel = (tt >= lag0 + lo + m) & (tt <= lag0 + hi - m)
    if sel.sum() < 100:
        return None
    s = np.clip(np.round((tt[sel][None, :] - lags[:, None]) * sr).astype(int) - win, 0, len(y) - win)
    A = _onsets(np.sqrt(np.maximum(0.0, c[s + win] - c[s]) / win))
    T = _onsets(tv[sel])
    h = len(T) // 2

    def peak(r):
        i = int(np.argmax(r))
        f = 0.0
        if 0 < i < len(r) - 1:
            den = r[i - 1] - 2 * r[i] + r[i + 1]
            f = 0.5 * (r[i - 1] - r[i + 1]) / den if den else 0.0
        return float(lags[0] + (i + f) * 0.001), float(r[i])

    r = _pearson(T, A)
    lag, corr = peak(r)
    far = np.abs(lags - lag) > 0.06
    second = max(float(r[far].max()), 1e-3)
    split = abs(peak(_pearson(T[:h], A[:, :h]))[0] - peak(_pearson(T[h:], A[:, h:]))[0])
    return lag, corr, split, corr / second


def align(tt, tv, y, sr, lag0, marker_end=True):
    """(lag, source, corr, diag) for the phase metrics: music, else clicks, else lag0."""
    dur = len(y) / sr
    mus = xcorr_lag(tt, tv, y, sr, lag0, 0.0, dur)
    clk = xcorr_lag(tt, tv, sync.played(y, sr), sr, lag0, dur - 0.5, dur + sync.MARKER_S + 0.5)         if marker_end else None
    mus_ok = bool(mus and mus[1] >= MUSIC_MIN_CORR and mus[3] >= MUSIC_MIN_RATIO and mus[2] <= MUSIC_SPLIT_S)
    clk_ok = bool(clk and clk[1] >= CLICKS_MIN_CORR and clk[2] <= CLICKS_SPLIT_S)
    if mus_ok and clk_ok and abs(mus[0] - clk[0]) > AGREE_S:
        mus_ok = False
    diag = {k: None if v is None else {"lag_s": round(v[0], 4), "corr": round(v[1], 3),
                                       "split_ms": round(v[2] * 1000), "ratio": round(min(v[3], 99), 2), "ok": ok}
            for k, v, ok in (("music", mus, mus_ok), ("clicks", clk, clk_ok))}
    if mus_ok:
        return mus[0], "music", mus[1], diag
    if clk_ok:
        return clk[0], "clicks", clk[1], diag
    return lag0, "marker", None, diag


def shift(events, lag, dur):
    out = []
    for e in events:
        tf = e["t"] / 1000.0 - lag
        if 0 <= tf <= dur:
            out.append({**e, "t": int(round(tf * 1000))})
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--log", type=Path, required=True)
    ap.add_argument("--track", type=Path, required=True)
    ap.add_argument("--json", type=Path)
    ap.add_argument("--trace", type=Path, help="feature trace (default: <track>.trace.jsonl next to the log)")
    ap.add_argument("--no-marker", action="store_true", help="the track was played without the sync marker")
    ap.add_argument("--marker-at", choices=["end", "start"], default="end",
                    help="where the marker was played: after the track (default) or before it (old logs)")
    a = ap.parse_args()
    scoring = json.loads((ROOT / "tools/eval/scoring.json").read_text())
    events = metrics.load_events(a.log)
    ref = json.loads((a.track / "reference.json").read_text())
    if a.no_marker:
        lag, corr = best_lag(envelope_log(events), envelope_file(a.track / "audio.wav", False))
    else:
        start = marker_lag(events, last=a.marker_at == "end")
        if start is None:
            raise SystemExit("sync marker not found in the log — was it played, and loud enough?")
        # The marker follows the track; logs made before 2026-10-03 have it first.
        dur_file = sf.info(a.track / "audio.wav").duration
        lag = start - dur_file if a.marker_at == "end" else start + sync.MARKER_S
        corr = 1.0
    dur = ref["duration_s"]
    shifted = shift(events, lag, dur)
    # On the device the decision already happened after capture; what remains
    # is measured by the phone itself (end row), plus scan-out and the panel.
    end = next((e for e in reversed(events) if e["why"] == "end"), {})
    raster, hz = end.get("disp_raster_p50_ms"), end.get("refresh_hz")
    # + how old the frame already was when the decision was made (capture
    # latency the timestamp does not cover + native -> Dart delivery), measured.
    age = end.get("frame_age_p50_ms")
    fallback = False
    if raster is None or not hz:
        # Too few swaps to measure (a calm track): the model's own median.
        head = next((e for e in events if e["why"] == "header"), {})
        lat = json.loads((ROOT / "tools/eval/device_latency.json").read_text()).get(head.get("model", ""), {})
        if not lat:
            raise SystemExit("no measured display latency in the log and none on file for this model")
        raster, hz, age = lat["disp_raster_p50_ms"], lat["refresh_hz"], lat.get("frame_age_p50_ms")
        fallback = True
    display_ms = (age or 0.0) + raster + 1000.0 / hz + scoring["thresholds"]["panel_response_ms"]
    dev = dict(scoring)
    dev["thresholds"] = {**scoring["thresholds"], "display_latency_ms": display_ms}
    m = metrics.compute(shifted, ref, dev, deterministic=True)
    comp, score = metrics.score(m, dev)
    gates = metrics.gates(m, dev)
    gates.pop("deterministic", None)
    # issue-28: the phase metrics again on the music-aligned lag, next to the
    # marker-aligned ones (the score stays on the marker: history comparable).
    trace = a.trace or a.log.with_name(a.log.name.replace(".log.jsonl", ".trace.jsonl"))
    t0 = next((e.get("t0") for e in events if e["why"] == "header"), None)
    music = {"lag_music_s": None, "lag_music_corr": None, "lag_music_from": None}
    if trace.exists() and t0 is not None:
        tt, tv = load_trace_rms(trace, t0)
        y, sr = sf.read(str(a.track / "audio.wav"), dtype="float32", always_2d=True)
        lag_m, src, corr_m, diag = align(tt, tv, y.mean(axis=1), sr, lag,
                                         marker_end=not a.no_marker and a.marker_at == "end")
        mm = metrics.compute(shift(events, lag_m, dur), ref, dev, deterministic=True)
        for k in ("on_beat_share", "swap_offset_ms", "swap_in_eighth_share"):
            m[f"{k}_music"] = mm[k]
        music = {"lag_music_s": round(lag_m, 4), "lag_music_corr": None if corr_m is None else round(corr_m, 3),
                 "lag_music_from": src, "lag_music_minus_marker_ms": round((lag_m - lag) * 1000, 1),
                 "align_check": diag}
    out = {"track": a.track.name, "lag_s": round(lag, 3), "align_corr": round(corr, 3), **music,
           "display_ms": round(display_ms, 1), "disp_raster_p50_ms": raster,
           "frame_age_p50_ms": age,
           "disp_raster_p95_ms": end.get("disp_raster_p95_ms"), "refresh_hz": hz,
           "score": score, "status": "PASS" if all(gates.values()) else "FAIL", "gates": gates,
           "components": comp, "metrics": m}
    # Per-condition bookkeeping (issue-15 matrix): the level the phone heard, the
    # forced swaps in pulse (the `_rmsGate`-closed signature is `wd` ~4.5 s apart)
    # and which build/config ran, so runs of different rooms or days compare.
    def db(v):
        return round(20 * np.log10(max(v, 1e-6)), 1)
    clicks = [] if a.no_marker else sorted(
        (e["rms"] for e in events if e["why"] == "tick" and e.get("rms") is not None
         and start <= e["t"] / 1000.0 < start + sync.MARKER_S), reverse=True)[:5]
    track_rms = [e["rms"] for e in shifted if e["why"] == "tick" and e.get("rms") is not None]
    out["level"] = {"marker_db": db(float(np.median(clicks))) if clicks else None,
                    **({f"p{q}_db": db(float(np.percentile(track_rms, q))) for q in (10, 50, 95, 99)}
                       if track_rms else {})}
    forced = scoring["thresholds"]["no_pulse_forced_paths"]
    out["forced_pulse"] = {p: sum(1 for e in shifted if e["why"] == f"swap:{p}"
                                  and (metrics.seg_at(ref["segments"], e["t"] / 1000.0) or {}).get("label") == "pulse")
                           for p in forced}
    out["cfg_hash"] = next((e.get("h") for e in events if e["why"] == "cfg"), None)
    out["build"] = {k: v for k, v in next((e for e in events if e["why"] == "header"), {}).items()
                    if k in ("app_version", "build", "sha", "model")}
    if fallback:
        out["display_from"] = "model median (tools/eval/device_latency.json): no swaps to measure in this log"
    if age is None:
        out["warning_age"] = "log predates frame-age measurement: display latency lacks capture+delivery time"
    if corr < 0.5:
        out["warning"] = "weak rms alignment — was the right file playing, loud enough?"
    print(json.dumps({k: v for k, v in out.items() if k != "metrics"}, indent=1))
    if a.json:
        a.json.write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()

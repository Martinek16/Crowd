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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--log", type=Path, required=True)
    ap.add_argument("--track", type=Path, required=True)
    ap.add_argument("--json", type=Path)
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
    shifted = []
    for e in events:
        tf = e["t"] / 1000.0 - lag
        if 0 <= tf <= dur:
            shifted.append({**e, "t": int(round(tf * 1000))})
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
    out = {"track": a.track.name, "lag_s": round(lag, 3), "align_corr": round(corr, 3),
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

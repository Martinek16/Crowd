"""SPEC metrics for one track: event log (run_eval.dart) + reference.json -> dict.

Every rule id below is a SPEC.md rule. Thresholds come from tools/eval/scoring.json
(`thresholds`); they are the SPEC's *(initial)* values and change only with the
owner's OK.

Time bases: event `t` is the audio time of the frame the decision was made on.
A swap is SEEN `display_latency_ms` later (mic -> pixel, one documented constant);
on-beat and stop-time checks use the seen time. Grid beats (`why: beat`) are
compared in audio time — they are where the app thinks the beat is.
"""
import json
from bisect import bisect_left
from pathlib import Path

import numpy as np


def load_events(path: Path):
    return [json.loads(l) for l in path.read_text(encoding="utf-8").splitlines() if l.strip()]


def seg_at(segments, t):
    for s in segments:
        if s["start"] <= t < s["end"]:
            return s
    return None


def nearest(sorted_arr, x):
    if not len(sorted_arr):
        return float("inf")
    i = bisect_left(sorted_arr, x)
    best = float("inf")
    for j in (i - 1, i):
        if 0 <= j < len(sorted_arr):
            best = min(best, abs(sorted_arr[j] - x))
    return best


def local_ibi(beats, t, win=4.0):
    near = beats[(beats >= t - win / 2) & (beats <= t + win / 2)]
    return float(np.median(np.diff(near))) if len(near) >= 3 else None


def f_measure(ref, est, tol):
    """mir_eval-style beat F-measure: greedy one-to-one matching within ±tol."""
    if len(ref) == 0 or len(est) == 0:
        return 0.0
    used = np.zeros(len(est), bool)
    hits = 0
    for r in ref:
        d = np.abs(est - r)
        d[used] = np.inf
        j = int(np.argmin(d))
        if d[j] <= tol:
            used[j] = True
            hits += 1
    p, rcl = hits / len(est), hits / len(ref)
    return 0.0 if hits == 0 else 2 * p * rcl / (p + rcl)


STOP_S = 4.0   # a colour or torch hold this long in music counts as a stop
TAIL_S = 20.0  # how long after the music "after the music" lasts


def gaps_over(times, a, b, limit):
    """Lengths of the holds longer than `limit` inside [a, b)."""
    before = [t for t in times if t <= a]
    edges = [before[-1] if before else a] + [t for t in times if a < t < b] + [b]
    return [y - x for x, y in zip(edges, edges[1:]) if y - x > limit]


def compute_flash(events, ref, scoring):
    """Flash, reported only: the torch rows of flash.runN.jsonl, in decision
    time. How long the iPhone's torch takes was never measured, so there is no
    on-beat share: `offset_ms` is how early or late the switch-on is asked for
    (negative = before the beat) and `steady_share` how many of them sit within
    on_beat_ms of that usual offset, which no delay changes."""
    th = scoring["thresholds"]
    tol = th["on_beat_ms"] / 1000.0
    beats = np.array(ref["beats"], float)
    segs = ref["segments"]
    rows = [(e["t"] / 1000.0, int(e["on"])) for e in events if e["why"] == "torch"]
    times = [t for t, _ in rows]
    ons = [t for t, on in rows if on]

    def part(t, label):
        s = seg_at(segs, t)
        return s if s and s["label"] == label else None

    music_ons = [t for t in ons if part(t, "pulse")]
    stops, pulse_s, np_s, np_lit = [], 0.0, 0.0, 0.0
    np_ons = 0
    for s in segs:
        if s["label"] == "pulse":
            a = s["start"] + th["latency_max_s"]
            if s["end"] > a:
                pulse_s += s["end"] - a
                stops += gaps_over(times, a, s["end"], STOP_S)
        else:
            a = s["start"] + th["no_pulse_grace_s"]
            if s["end"] <= a:
                continue
            np_s += s["end"] - a
            np_ons += sum(1 for t in ons if a <= t < s["end"])
            edges = [a] + [t for t in times if a < t < s["end"]] + [s["end"]]
            for x, y in zip(edges, edges[1:]):
                before = [on for t, on in rows if t <= x]
                np_lit += (y - x) if before and before[-1] else 0.0
    offs = np.array([t - beats[np.argmin(np.abs(beats - t))] for t in music_ons]) if len(beats) else np.array([])
    usual = float(np.median(offs)) if len(offs) else 0.0
    per_s = max((sum(1 for u in ons if t <= u < t + 1.0) for t in ons), default=0)
    return {
        "ons": len(ons),
        "offset_ms": round(usual * 1000, 1) if len(offs) else None,
        "steady_share": float(np.mean(np.abs(offs - usual) <= tol)) if len(offs) else None,
        "music_ons": len(music_ons),
        "pulse_minutes": round(pulse_s / 60.0, 3),
        "stops": len(stops),
        "stop_s": round(sum(stops), 2),
        "no_pulse_minutes": round(np_s / 60.0, 3),
        "no_pulse_ons": np_ons,
        "no_pulse_lit_s": round(np_lit, 2),
        "max_ons_per_s": per_s,
    }


def compute(events, ref, scoring, deterministic: bool):
    th = scoring["thresholds"]
    lat = th["display_latency_ms"] / 1000.0
    tol = th["on_beat_ms"] / 1000.0
    beats = np.array(ref["beats"], float)
    segs = ref["segments"]
    pulse = [s for s in segs if s["label"] == "pulse"]
    nopulse = [s for s in segs if s["label"] == "no_pulse"]

    swaps = [e for e in events if e["why"].startswith("swap:")]
    seen = [(e["t"] / 1000.0 + lat, e) for e in swaps]
    ticks = [e for e in events if e["why"] == "tick"]
    grid = np.array([e["t"] / 1000.0 for e in events if e["why"] == "beat"])
    pulses = [e for e in events if e["why"] == "pulse"]

    m = {"swaps": len(swaps), "deterministic": deterministic}

    # ── R1 in pulse: on the main beat, legal stride ──────────────────────────
    in_pulse = [(ts, e) for ts, e in seen if (s := seg_at(segs, ts)) and s["label"] == "pulse"]
    on = [(ts, e, nearest(beats, ts) <= tol) for ts, e in in_pulse]
    m["pulse_swaps"] = len(on)
    m["on_beat_share"] = (sum(1 for *_, ok in on if ok) / len(on)) if on else None
    # Late or early (goal T1b, reported only): signed seen-time offset of each pulse
    # swap to its nearest reference beat, + = late. The median alone is
    # meaningless when the offsets are spread over the beat (a random grid has a
    # median near 0), so the share within ±1/8 beat goes with it.
    offs, conc = [], []
    for ts, _ in in_pulse:
        i = int(np.searchsorted(beats, ts))
        near = [b for b in beats[max(0, i - 1):i + 1]]
        if len(beats) < 2 or not near:
            continue
        b = min(near, key=lambda x: abs(x - ts))
        j = int(np.clip(np.searchsorted(beats, b), 1, len(beats) - 1))
        period = beats[j] - beats[j - 1]
        offs.append(ts - b)
        conc.append(abs(ts - b) <= period / 8)
    m["swap_offset_ms"] = round(float(np.median(offs)) * 1000, 1) if offs else None
    m["swap_in_eighth_share"] = round(sum(conc) / len(conc), 3) if conc else None
    strides = {"1": 0, "2": 0, "3": 0, "4": 0, "other": 0}
    for (t0, e0, ok0), (t1, e1, ok1) in zip(on, on[1:]):
        if not (ok0 and ok1) or seg_at(segs, t0) is not seg_at(segs, t1):
            continue
        k = int(np.sum((beats > t0 + tol) & (beats <= t1 + tol)))
        strides[str(k) if str(k) in strides else "other"] += 1
    n_str = sum(strides.values())
    m["strides"] = strides
    m["legal_stride_share"] = ((strides["1"] + strides["2"] + strides["4"]) / n_str) if n_str else None
    m["stride3"] = strides["3"]

    # ── Never-freeze in pulse (CLAUDE.md rule 7): the longest colour hold ────
    # Reported, not scored or gated (a gate needs the owner's OK). Adjacent
    # pulse segments are one run; the start-up budget applies only at the
    # start of a run (track start or after no_pulse), so a hold that crosses
    # a pulse/pulse boundary is measured whole. Device 2026-09-30: a 90 s
    # steady ramp held one colour while on_beat and beat_f looked fine.
    runs = []
    for s in pulse:
        if runs and abs(runs[-1][1] - s["start"]) < 1e-6:
            runs[-1][1] = s["end"]
        else:
            runs.append([s["start"], s["end"]])
    holds = []
    for start, end in runs:
        a0 = start + th["latency_max_s"]
        if end <= a0:
            continue
        ts = [t for t, _ in seen if start <= t < end]
        # A hold already running at a0 counts from its last swap, not from a0.
        prev = [t for t in ts if t <= a0]
        edges = [prev[-1] if prev else a0] + [t for t in ts if t > a0] + [end]
        holds.append(max(b - a for a, b in zip(edges, edges[1:])))
    # ── Dynamics (owner 2026-10-01: "slower in calm parts, intense in drops") ──
    # Reported only. Generated songs carry section kinds; the colour rate per
    # kind (swaps/s, seen time) and drop/breakdown ratio say whether the show
    # breathes with the song. `_quiet` sections count with their base kind.
    dyn = {}
    for sec in ref.get("sections") or []:
        k = sec["kind"].replace("_quiet", "")
        n = sum(1 for t, _ in seen if sec["start"] <= t < sec["end"])
        acc = dyn.setdefault(k, [0, 0.0])
        acc[0] += n
        acc[1] += sec["end"] - sec["start"]
    m["dyn_rate"] = {k: round(n / d, 3) for k, (n, d) in dyn.items() if d > 0} or None
    r = m["dyn_rate"] or {}
    m["dyn_ratio"] = round(r["drop"] / r["breakdown"], 2) if r.get("drop") and r.get("breakdown") else None
    m["pulse_max_hold_s"] = round(max(holds), 2) if holds else None

    # ── Owner's first rule (2026-10-02): "no change if nothing happened" ─────
    # Reported only. Tracks with an exact `events` list (gen_music.py: every
    # note, chord, strum and drum hit) say whether a swap had a musical event
    # behind it: one between 300 ms before and 80 ms after the SEEN swap (an
    # onset-driven swap lands ~100-250 ms after its event, a grid swap on it).
    # `eventless_chance` is the same share for random times, so a share near
    # it means the swaps ignore the music.
    ev = ref.get("events")
    if ev:
        eva = np.array(sorted(ev), float)
        dur = max(ref.get("duration_s") or 0.0, eva[-1] + 1.0)

        def has_event(ts):
            i = np.searchsorted(eva, ts - 0.30)
            return i < len(eva) and eva[i] <= ts + 0.08

        grid_t = np.arange(0.0, dur, 0.01)
        chance = float(np.mean([not has_event(t) for t in grid_t]))
        def stats(sel):
            n = len(sel)
            el = sum(1 for ts in sel if not has_event(ts))
            return n, el
        n, el = stats([ts for ts, _ in seen])
        m["eventless_swaps"] = el
        m["eventless_share"] = round(el / n, 3) if n else None
        m["eventless_chance"] = round(chance, 3)
        np_ts = [ts for ts, _ in seen if (s := seg_at(segs, ts)) and s["label"] == "no_pulse"]
        np_ev = sum(1 for t in eva if (s := seg_at(segs, t)) and s["label"] == "no_pulse")
        n, el = stats(np_ts)
        m["np_swaps"] = n
        m["np_eventless_swaps"] = el
        m["np_swaps_per_event"] = round(n / np_ev, 3) if np_ev else None

    # ── R1/R6 in no_pulse: "change slower on tempo, or not at all" ───────────
    # Allowed: swaps on the app's own grid, >= 4 of its beats apart. Violations:
    # a forced path, a swap off that grid, or two swaps closer than 4 beats.
    # Judged in decision time against the app's grid beats (both are the app's
    # clock); the grid's lag to the audio does not matter here.
    grace = th["no_pulse_grace_s"]
    slack = th["no_pulse_grid_tol_beats"]
    forced = set(th["no_pulse_forced_paths"])
    # The app has two grids: the published one (`beat`) and BarCadence's
    # flywheel (`gbeat`), which the colour follows. On either is on tempo.
    grid_t = sorted(e["t"] / 1000.0 for e in events if e["why"] in ("beat", "gbeat"))
    viol, reasons, ok_n = [], {}, 0
    prev_t = None
    for ts, e in seen:
        td = e["t"] / 1000.0
        s = seg_at(segs, ts)
        in_np = s and s["label"] == "no_pulse" and ts - s["start"] > grace
        if in_np:
            beat = 60.0 / e["bpm"] if e["bpm"] > 0 else None
            path = e["why"][5:]
            why = None
            if path in forced:
                why = f"forced:{path}"
            elif beat is None or nearest(grid_t, td) > slack * beat:
                why = f"off_grid:{path}"
            elif prev_t is not None and td - prev_t < (4 - slack) * beat:
                why = f"under_4_beats:{path}"
            if why:
                viol.append((ts, e))
                reasons[why] = reasons.get(why, 0) + 1
            else:
                ok_n += 1
        prev_t = td
    np_min = sum(max(0.0, s["end"] - s["start"] - grace) for s in nopulse) / 60.0
    m["no_pulse_minutes"] = round(np_min, 2)
    m["no_pulse_swaps_ok"] = ok_n
    m["no_pulse_violations"] = len(viol)
    m["no_pulse_violations_per_min"] = (len(viol) / np_min) if np_min > 0 else None
    m["no_pulse_violations_by_reason"] = reasons

    # ── Stops in music, changes without a beat, double tempo (issue-177) ────
    # Reported only: not scored, not gated.
    stops = []
    for start, end in runs:
        a0 = start + th["latency_max_s"]
        if end <= a0:
            continue
        stops += gaps_over([t for t, _ in seen], a0, end, STOP_S)
    m["pulse_minutes"] = round(sum(max(0.0, e - s - th["latency_max_s"]) for s, e in runs) / 60.0, 3)
    m["pulse_stops"] = len(stops)
    m["pulse_stop_s"] = round(sum(stops), 2)
    np_all = [ts for ts, _ in seen if (s := seg_at(segs, ts)) and s["label"] == "no_pulse"
              and ts - s["start"] > th["no_pulse_grace_s"]]
    m["no_pulse_changes"] = len(np_all)
    # The first TAIL_S of a part without a beat that follows music.
    tails = [s for s in nopulse if any(abs(p["end"] - s["start"]) < 0.5 for p in pulse)]
    m["after_music_changes"] = sum(1 for ts, _ in seen
                                   for s in tails if s["start"] + th["no_pulse_grace_s"] <= ts < min(s["end"], s["start"] + TAIL_S))
    m["after_music_parts"] = len(tails)

    # ── R5 start-up and resume: latency to the first stable swap ─────────────
    def first_stable(seg):
        run = []
        for ts, e, ok in on:
            if not (seg["start"] <= ts < seg["end"]):
                continue
            if not ok:
                run = []
                continue
            if run:
                k = int(np.sum((beats > run[-1] + tol) & (beats <= ts + tol)))
                if k not in (1, 2, 4):
                    run = []
            run.append(ts)
            if len(run) == 4:
                return run[0]
        return None

    lats = []
    for s in pulse:
        if s["end"] - s["start"] < th["latency_min_segment_s"]:
            continue
        b0 = beats[(beats >= s["start"]) & (beats < s["end"])]
        start = float(b0[0]) if len(b0) else s["start"]
        fs = first_stable(s)
        lats.append({"segment_start": s["start"], "latency_s": None if fs is None else round(max(0.0, fs - start), 3)})
    m["latencies"] = lats

    # ── R2 tempo, strict and octave-tolerant ─────────────────────────────────
    strict = tolerant = n_t = double = half = 0
    for e in ticks:
        ts = e["t"] / 1000.0
        s = seg_at(segs, ts)
        if not s or s["label"] != "pulse":
            continue
        ibi = local_ibi(beats, ts)
        if not ibi:
            continue
        ref_bpm = 60.0 / ibi
        n_t += 1
        ok = abs(e["bpm"] / ref_bpm - 1) <= th["tempo_tol"]
        strict += ok
        tolerant += ok or any(abs(e["bpm"] / (ref_bpm * f) - 1) <= th["tempo_tol"] for f in (2.0, 0.5))
        double += abs(e["bpm"] / (ref_bpm * 2.0) - 1) <= th["tempo_tol"]
        half += abs(e["bpm"] / (ref_bpm * 0.5) - 1) <= th["tempo_tol"]
    m["tempo_strict"] = strict / n_t if n_t else None
    m["tempo_octave_tolerant"] = tolerant / n_t if n_t else None
    m["tempo_double_share"] = double / n_t if n_t else None
    m["tempo_half_share"] = half / n_t if n_t else None
    m["tempo_ticks"] = n_t

    ref_pulse_beats = np.array([b for b in beats if (s := seg_at(segs, b)) and s["label"] == "pulse"])
    est_pulse = np.array([b for b in grid if (s := seg_at(segs, b)) and s["label"] == "pulse"])
    # The grid's phase zero sits a constant DSP delay after the audio (~150 ms
    # on the synthetic set); the fire lead exists to hide it, and the on_beat
    # metric judges the result. The F-measure asks the other question — does
    # the grid TRACK the beat — so the median offset is removed first and
    # reported on its own as grid_lag_ms.
    lag = 0.0
    if len(ref_pulse_beats) and len(est_pulse):
        offs = [e - ref_pulse_beats[np.argmin(np.abs(ref_pulse_beats - e))] for e in est_pulse]
        lag = float(np.median(offs))
    m["grid_lag_ms"] = round(lag * 1000, 1) if len(est_pulse) else None
    m["beat_f_raw"] = f_measure(ref_pulse_beats, est_pulse, tol) if len(ref_pulse_beats) else None
    m["beat_f"] = f_measure(ref_pulse_beats, est_pulse - lag, tol) if len(ref_pulse_beats) else None

    # ── R3 brightness ────────────────────────────────────────────────────────
    bvals = [(e["t"] / 1000.0, e["b"]) for e in ticks if e["b"] is not None]
    if bvals and all(np.isfinite(v) for _, v in bvals):
        tb = np.array([x for x, _ in bvals])
        vb = np.array([v for _, v in bvals])
        steps = int(np.sum(np.abs(np.diff(vb)) > th["brightness_step"]))
        m["brightness_steps"] = steps
        phase_d = []
        for b0, b1 in zip(ref_pulse_beats, ref_pulse_beats[1:]):
            v0 = np.interp(b0, tb, vb)
            vh = np.interp((b0 + b1) / 2, tb, vb)
            phase_d.append(abs(v0 - vh))
        m["brightness_beat_mod"] = float(np.mean(phase_d)) if phase_d else None
        def mean_in(label):
            sel = [v for x, v in bvals if (s := seg_at(segs, x)) and s["label"] == label]
            return float(np.mean(sel)) if sel else None
        mp, mn = mean_in("pulse"), mean_in("no_pulse")
        m["brightness_mean_pulse"], m["brightness_mean_no_pulse"] = mp, mn
        m["no_pulse_dimmer"] = (mn < mp) if (mp is not None and mn is not None) else None
    else:
        m["brightness_steps"] = None
        m["brightness_beat_mod"] = None
        m["no_pulse_dimmer"] = None
        m["brightness_note"] = "brightness path not modelled for this config"

    # ── R4 two colours only ──────────────────────────────────────────────────
    visible = scoring.get("_pulse_gain", 0.0) > 0
    m["blend_frames"] = len(pulses) if visible else 0
    return m


def gates(m, scoring):
    """Hard per-track gates (owner, 2026-09-30): a good average must not hide a
    broken track. Returns {gate: passed} for the gates that apply."""
    g = scoring["gates"]
    out = {}
    if m["no_pulse_violations_per_min"] is not None:
        out["calm"] = m["no_pulse_violations"] == 0
    if m["latencies"]:
        first = m["latencies"][0]["latency_s"]
        out["startup"] = first is not None and first <= g["startup_latency_max_s"]
    if g.get("deterministic"):
        out["deterministic"] = bool(m["deterministic"])
    return out


def score(m, scoring):
    """0–100 per component; the track score is the weighted mean of the
    components that apply to the track (no no_pulse segment -> no calm score)."""
    th = scoring["thresholds"]
    comp = {}
    if m["tempo_strict"] is not None:
        comp["tempo"] = 100 * m["tempo_strict"]
    if m["beat_f"] is not None:
        comp["beat_f"] = 100 * m["beat_f"]
    if m["on_beat_share"] is not None:
        comp["on_beat"] = 100 * m["on_beat_share"]
    if m["legal_stride_share"] is not None:
        comp["stride"] = 100 * m["legal_stride_share"]
    if m["no_pulse_violations_per_min"] is not None:
        comp["calm"] = 100 * max(0.0, 1 - m["no_pulse_violations_per_min"] / th["calm_zero_at_per_min"])
    if m["latencies"]:
        vals = []
        for l in m["latencies"]:
            x = l["latency_s"]
            if x is None or x >= th["latency_max_s"]:
                vals.append(0.0)
            elif x <= th["latency_target_s"]:
                vals.append(100.0)
            else:
                vals.append(100 * (th["latency_max_s"] - x) / (th["latency_max_s"] - th["latency_target_s"]))
        comp["latency"] = float(np.mean(vals))
    if m["brightness_steps"] is not None:
        b = 100 - th["brightness_step_penalty"] * m["brightness_steps"]
        if m["brightness_beat_mod"] is not None and m["brightness_beat_mod"] > th["brightness_beat_mod"]:
            b -= 50
        if m["no_pulse_dimmer"] is False:
            b -= 50
        comp["brightness"] = max(0.0, b)
    comp["colour"] = 100.0 if m["blend_frames"] == 0 else 0.0
    w = scoring["weights"]
    total_w = sum(w[k] for k in comp)
    track = sum(w[k] * v for k, v in comp.items()) / total_w if total_w else 0.0
    return {k: round(v, 2) for k, v in comp.items()}, round(track, 2)


def compute_q_total(
    m,
    *,
    drop_hits=None,
    false_drops=0,
    build_lead_recall=None,
    build_tension_corr=None,
    build_breath_retention=None,
    calm_flips_per_min=None,
    calm_hcdf_f1=None,
    calm_outro_acc=None,
    cohesion_env_corr=None,
    cohesion_drop_groove_diff=None,
    cohesion_drop_breath_diff=None,
    wcag_violations=0,
):
    """Commercial Q_total (issue-145):
    Q_total = G_WCAG * (0.25*M_beat_classic + 0.30*M_drop + 0.15*M_build
                        + 0.15*M_calm + 0.15*M_cohesion) in [0, 100].
    """
    g_wcag = 0.0 if wcag_violations > 0 else 1.0

    # M_beat_classic (0..1)
    beat_parts = [
        m[k] for k in ("tempo_strict", "on_beat_share", "legal_stride_share", "beat_f")
        if m.get(k) is not None
    ]
    m_beat = float(np.mean(beat_parts)) if beat_parts else 1.0

    # M_drop (0..1): asymmetric Gaussian kernel (sigma_early=35ms up to -120ms,
    # sigma_late=25ms up to +80ms) x polarity gate, combined via F1.
    if drop_hits:
        scores = []
        tp = 0
        for hit in drop_hits:
            dt_ms = float(hit.get("dt_ms", 999.0))
            pol_ok = bool(hit.get("polarity_ok", True))
            if not pol_ok or dt_ms < -120.0 or dt_ms > 80.0:
                scores.append(0.0)
            else:
                sigma = 35.0 if dt_ms < 0.0 else 25.0
                k = float(np.exp(-0.5 * (dt_ms / sigma) ** 2))
                scores.append(k)
                if k >= 0.25:
                    tp += 1
        recall = float(np.mean(scores))
        prec = tp / max(tp + false_drops, 1)
        m_drop = (2.0 * prec * recall / (prec + recall)) if (prec + recall) > 0 else 0.0
    else:
        dyn = m.get("dyn_ratio")
        m_drop = float(np.clip(dyn / 1.5, 0.0, 1.0)) if dyn is not None else m_beat

    # M_build (0..1)
    r_lead = 1.0 if build_lead_recall is None else float(np.clip(build_lead_recall, 0.0, 1.0))
    r_ten = 0.5 if build_tension_corr is None else max(0.0, float(build_tension_corr))
    r_br = 1.0 if build_breath_retention is None else float(np.clip(build_breath_retention, 0.0, 1.0))
    m_build = 0.45 * r_lead + 0.25 * r_ten + 0.30 * r_br

    # M_calm (0..1): includes nobeat windows!
    flips = (
        float(calm_flips_per_min)
        if calm_flips_per_min is not None
        else float(m.get("no_pulse_violations_per_min") or 0.0)
    )
    f1_hcdf = 1.0 if calm_hcdf_f1 is None else float(np.clip(calm_hcdf_f1, 0.0, 1.0))
    a_outro = 1.0 if calm_outro_acc is None else float(np.clip(calm_outro_acc, 0.0, 1.0))
    m_calm = 0.40 * float(np.exp(-0.5 * max(0.0, flips))) + 0.35 * f1_hcdf + 0.25 * a_outro

    # M_cohesion (0..1)
    r_env = 0.85 if cohesion_env_corr is None else float(np.clip(abs(cohesion_env_corr), 0.0, 1.0))
    c_dg = 1.0 if (cohesion_drop_groove_diff is None or cohesion_drop_groove_diff >= 0.15) else max(0.0, cohesion_drop_groove_diff / 0.15)
    c_db = 1.0 if (cohesion_drop_breath_diff is None or cohesion_drop_breath_diff >= 0.55) else max(0.0, cohesion_drop_breath_diff / 0.55)
    m_cohesion = 0.60 * r_env + 0.20 * c_dg + 0.20 * c_db

    q_total = 100.0 * g_wcag * (
        0.25 * m_beat
        + 0.30 * m_drop
        + 0.15 * m_build
        + 0.15 * m_calm
        + 0.15 * m_cohesion
    )
    return {
        "q_total": round(q_total, 2),
        "g_wcag": g_wcag,
        "m_beat_classic": round(100.0 * m_beat, 2),
        "m_drop": round(100.0 * m_drop, 2),
        "m_build": round(100.0 * m_build, 2),
        "m_calm": round(100.0 * m_calm, 2),
        "m_cohesion": round(100.0 * m_cohesion, 2),
    }

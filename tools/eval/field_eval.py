"""Arms on REAL music: field native traces (phone mic, real songs) through the Dart pipeline.

    python tools/eval/field_eval.py                      # every tools/results/field_*.golden.jsonl
    python tools/eval/field_eval.py --set calm_enabled=1 --name calm

The synthetic corpus has a reference beat; field traces do not. What is measured here is what
the owner sees on real music, without a reference:
  calm_share   share of music time the show called NO PULSE (calm_on .. calm_off)
  holds_5s     colour holds > 5 s while the room is not silent, and the longest one
  swaps_min    colour swaps per minute of music
  on_grid      share of swaps within 0.1 beat of the app's own grid (beat / gbeat rows)
Music time = frames whose raw rms is above max(0.002, min(3 x p5, 0.3 x median)) of the session.
2026-10-01: calm_enabled passed the synthetic eval (+7 points) and failed on the owner's real
music (calm 90 % of a clear-beat session). This is the check that would have caught it.
"""
import argparse
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/eval"))
from eval import java_env, default_config, load_config, IS_WIN  # noqa: E402


def normalise(src: Path, dst: Path):
    """Field goldens carry epoch-ms `t`; the runner wants t from the first frame."""
    if dst.exists() and dst.stat().st_mtime > src.stat().st_mtime:
        return
    dst.parent.mkdir(parents=True, exist_ok=True)
    t0 = None
    with src.open(encoding="utf-8") as fi, dst.open("w", encoding="utf-8") as fo:
        for line in fi:
            d = json.loads(line)
            if d.get("type") != "features":
                continue
            t0 = d["t"] if t0 is None else t0
            d["t"] = d["t"] - t0
            fo.write(json.dumps(d) + "\n")


def measure(events):
    ticks = [e for e in events if e["why"] == "tick" and e.get("rms") is not None]
    if not ticks:
        return {}
    rms = sorted(e["rms"] for e in ticks)
    # Relative to the session: a loud, even session has p5 near the median.
    floor = max(0.002, min(3 * rms[len(rms) // 20], 0.3 * rms[len(rms) // 2]))
    music = [e["t"] for e in ticks if e["rms"] > floor]
    music_s = len(music) * 0.1
    loud = set(int(t // 100) for t in music)

    calm_ms, on_at = 0, None
    for e in events:
        if e["why"] == "calm_on":
            on_at = e["t"]
        elif e["why"] == "calm_off" and on_at is not None:
            calm_ms += sum(1 for k in range(int(on_at // 100), int(e["t"] // 100)) if k in loud) * 100
            on_at = None
    if on_at is not None:
        calm_ms += sum(1 for k in range(int(on_at // 100), int(ticks[-1]["t"] // 100)) if k in loud) * 100

    # sl_dyn: share of music time per rate level, from the `dyn` rows.
    lv, at, cur = {"quiet": 0, "drop": 0}, 0, "normal"
    for e in events + [{"t": ticks[-1]["t"], "why": "dyn", "r": "end"}]:
        if e["why"] != "dyn":
            continue
        if cur in lv:
            lv[cur] += sum(1 for k in range(int(at // 100), int(e["t"] // 100)) if k in loud) * 100
        cur, at = e.get("r"), e["t"]

    swaps = [e["t"] for e in events if e["why"].startswith("swap:")]
    # Visible rate changes: the gap between swaps, in beats, rounded to 1/2/4/8; a
    # change counts when the new class holds for 3 swaps (one odd gap is not a change).
    cls = []
    bpm_at = {e["t"]: e.get("bpm") for e in events if e["why"].startswith("swap:")}
    for a, b in zip(swaps, swaps[1:]):
        bpm = bpm_at.get(b) or 0
        if bpm > 0 and b - a < 10000:
            g = (b - a) * bpm / 60000
            cls.append(min((1, 2, 4, 8), key=lambda c: abs(c - g)))
    changes, run_c, run_n = 0, None, 0
    for c in cls:
        if c == run_c:
            run_n += 1
            continue
        run_c, run_n = c, 1
    stable = []
    for c in cls:
        if stable and stable[-1][0] == c:
            stable[-1][1] += 1
        else:
            stable.append([c, 1])
    kept = [c for c, n in stable if n >= 3]
    changes = sum(1 for x, y in zip(kept, kept[1:]) if x != y)
    holds = []
    for a, b in zip(swaps, swaps[1:]):
        gap_loud = sum(1 for k in range(int(a // 100), int(b // 100)) if k in loud) * 0.1
        if gap_loud > 5:
            holds.append(gap_loud)
    grid = sorted(e["t"] for e in events if e["why"] in ("beat", "gbeat"))
    import bisect
    on = 0
    for e in events:
        if not e["why"].startswith("swap:") or not e.get("bpm"):
            continue
        i = bisect.bisect(grid, e["t"])
        near = min([abs(e["t"] - grid[j]) for j in (i - 1, i) if 0 <= j < len(grid)] or [1e9])
        on += near <= 0.1 * 60000 / e["bpm"]
    return {
        "music_min": round(music_s / 60, 1),
        "calm_share": round(calm_ms / 1000 / music_s, 3) if music_s else None,
        "holds_5s": len(holds),
        "longest_hold_s": round(max(holds), 1) if holds else 0,
        "swaps_min": round(len(swaps) / (music_s / 60), 1) if music_s else None,
        "on_grid": round(on / len(swaps), 3) if swaps else None,
        "quiet_share": round(lv["quiet"] / 1000 / music_s, 3) if music_s else None,
        "drop_share": round(lv["drop"] / 1000 / music_s, 3) if music_s else None,
        "rate_changes_min": round(changes / (music_s / 60), 2) if music_s else None,
    }


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser()
    ap.add_argument("--set", action="append", default=[], metavar="KEY=VALUE")
    ap.add_argument("--name", default="base")
    ap.add_argument("--traces", default="tools/results/field_*.golden.jsonl")
    a = ap.parse_args()
    cfg = load_config(default_config())["merged"]
    for kv in a.set:
        k, v = kv.split("=", 1)
        cfg[k] = json.loads(v)
    out = ROOT / "eval/field" / a.name
    tracks = []
    for src in sorted(ROOT.glob(a.traces)):
        name = src.name.split(".")[0]
        tr = ROOT / "eval/field/traces" / f"{name}.jsonl"
        normalise(src, tr)
        tracks.append({"name": name, "trace": str(tr), "out": str(out / name)})
    if not tracks:
        raise SystemExit("no field traces")
    harness = ROOT / "tools/jvm-harness/build/install/jvm-harness/bin" / ("jvm-harness.bat" if IS_WIN else "jvm-harness")
    job = {"config": cfg, "harness": str(harness), "cfg_delay_ms": 700, "runs": 1, "clock": "audio", "tracks": tracks}
    out.mkdir(parents=True, exist_ok=True)
    (out / "job.json").write_text(json.dumps(job), encoding="utf-8")
    r = subprocess.run(["flutter", "test", "tools/eval/run_eval.dart"], cwd=ROOT, shell=IS_WIN,
                       env={**java_env(), "EVAL_JOB": str(out / "job.json")}, capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(r.stdout[-2000:] + r.stderr[-2000:])
    res = {}
    for t in tracks:
        ev = [json.loads(l) for l in (Path(t["out"]) / "events.run1.jsonl").read_text(encoding="utf-8").splitlines() if l.strip()]
        res[t["name"]] = measure(ev)
        print(f"{a.name:14s} {t['name']:12s} {res[t['name']]}")
    (out / "field.json").write_text(json.dumps(res, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()

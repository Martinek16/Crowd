"""The fixed replay of real phone shows (tools/eval/shows.json): the show logs
through the app's code (tools/bench/phone_show.dart) with one set of settings.

A log has no sound, so this says how often the show changes, where it stops and
which tempo it shows, never whether a change landed on the beat.
"""
import json
import os
import subprocess
from pathlib import Path
from statistics import median

from metrics import STOP_S, gaps_over

ROOT = Path(__file__).resolve().parents[2]
TEMPO_TOL = 0.06  # a phone's tempo wobbles more than the reference of a file


def find(folder: Path):
    """The logs of the listed shows that are in `folder` (name starts with the id)."""
    ids = [k for k in json.loads((ROOT / "tools/eval/shows.json").read_text()) if not k.startswith("_")]
    found = {i: sorted(folder.glob(f"{i}*.jsonl")) for i in ids} if folder.is_dir() else {}
    return {i: p[0].resolve() for i, p in found.items() if p}


def measure(run, loud, windows):
    """Changes, stops in loud parts and the tempo windows of one column."""
    changes = sorted(t / 1000.0 for t, _ in run["changes"])
    levels = [r for _, r in loud if r >= 0.004]
    usual = median(levels) if levels else 0.0
    end = loud[-1][0] / 1000.0
    stops = []
    for a, b in zip([0.0] + changes, changes + [end]):
        if b - a <= STOP_S:
            continue
        inside = [r for t, r in loud if a <= t / 1000.0 < b]
        if inside and median(inside) >= 0.5 * usual:
            stops.append(b - a)
    out = {"changes": len(changes), "loud_stops": len(stops), "loud_stop_s": round(sum(stops), 1),
           "tempo": {}}
    for w in windows:
        vals = [b for t, b in run["tempo"] if w["from"] <= t / 1000.0 < w["to"] and b > 0]
        if not vals:
            continue
        share = lambda f: round(sum(abs(v / (w["bpm"] * f) - 1) <= TEMPO_TOL for v in vals) / len(vals), 3)  # noqa: E731
        out["tempo"][w["name"]] = {"expected": w["bpm"], "median": round(median(vals), 1),
                                   "right": share(1.0), "double": share(2.0), "half": share(0.5),
                                   "note": w["note"]}
    return out


def replay(folder: Path, cfg: dict, app: Path, out: Path, env: dict, shell: bool):
    logs = find(folder)
    if not logs:
        return None
    out.mkdir(parents=True, exist_ok=True)
    (out / "shows_cfg.json").write_text(json.dumps(cfg), encoding="utf-8")
    result = out / "shows_runs.json"
    r = subprocess.run(["flutter", "test", "tools/bench/phone_show.dart"], cwd=app, shell=shell,
                       capture_output=True, text=True, encoding="utf-8", errors="replace",
                       env={**env, "SHOWLOGS": ",".join(map(str, logs.values())),
                            "CONFIG": str((out / "shows_cfg.json").resolve()), "SET": "{}",
                            "OUT": str(result.resolve())})
    if r.returncode != 0:
        raise SystemExit("phone replay failed:\n" + r.stdout[-3000:] + r.stderr[-3000:])
    runs = json.loads(result.read_text())
    manifest = json.loads((ROOT / "tools/eval/shows.json").read_text())
    res = {}
    for sid, path in logs.items():
        d = runs[path.name]
        res[sid] = {"effect": d["effect"],
                    **{col: measure(d[col], d["loud"], manifest[sid]["windows"]) for col in ("phone", "replay")}}
    return res

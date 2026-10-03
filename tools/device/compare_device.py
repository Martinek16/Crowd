"""Device vs eval on the SAME played audio: where is the simulation wrong?

    python tools/device/compare_device.py            # every eval/device/<track>.score.json

For each track device-test scored, the offline pipeline is run on exactly what the
laptop played (eval/device/<track>.played.wav: sync marker + track), shifted onto the
track's timeline, and scored with the eval's constants. The two score sets are
printed side by side; a component that differs by more than 5 points is flagged —
that is where the simulation (jvm-harness + replay, 85 ms constant) does not match
the phone (room, mic, AGC, real timing). Writes eval/device/compare.json.
"""
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/eval"))
sys.path.insert(0, str(ROOT / "tools/device"))
import metrics  # noqa: E402
import marker as sync  # noqa: E402
from eval import java_env, default_config, IS_WIN  # noqa: E402

LIMIT = 5.0


def main():
    import argparse
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", type=Path, default=ROOT / "eval/device")
    ap.add_argument("--set", action="append", default=[], metavar="KEY=VALUE",
                    help="the arm the device ran (EXTRA_CFG), applied to the simulation too")
    a = ap.parse_args()
    dev_dir = a.dir if a.dir.is_absolute() else ROOT / a.dir
    scores = sorted(dev_dir.glob("*.score.json"))
    if not scores:
        raise SystemExit("no eval/device/*.score.json — run make device-test first")
    cfg = json.loads(default_config().read_text())["merged"]
    for kv in a.set:
        k, v = kv.split("=", 1)
        cfg[k] = json.loads(v)
    scoring = json.loads((ROOT / "tools/eval/scoring.json").read_text())
    scoring["_pulse_gain"] = float(cfg.get("se_pulse_gain") or 0.0)
    harness = ROOT / "tools/jvm-harness/build/install/jvm-harness/bin" / ("jvm-harness.bat" if IS_WIN else "jvm-harness")
    names = [json.loads(s.read_text())["track"] for s in scores]
    job = {"config": cfg, "harness": str(harness), "cfg_delay_ms": 700, "runs": 1, "clock": "audio",
           "tracks": [{"name": n, "wav": str((dev_dir / f"{n}.played.wav").resolve()),
                       "out": str((dev_dir / "sim" / n).resolve())} for n in names]}
    (dev_dir / "sim").mkdir(exist_ok=True)
    jp = dev_dir / "sim/job.json"
    jp.write_text(json.dumps(job), encoding="utf-8")
    r = subprocess.run(["flutter", "test", "tools/eval/run_eval.dart"], cwd=ROOT, shell=IS_WIN,
                       env={**java_env(), "EVAL_JOB": str(jp)}, capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit(r.stdout[-2000:] + r.stderr[-2000:])

    out, shift = {}, 0.0  # played.wav = track, then the marker (since 2026-10-03)
    for s, n in zip(scores, names):
        dev = json.loads(s.read_text())
        ref = json.loads((ROOT / "corpus" / n / "reference.json").read_text())
        ev = []
        for e in metrics.load_events(dev_dir / "sim" / n / "events.run1.jsonl"):
            tt = e["t"] - shift
            if 0 <= tt <= ref["duration_s"] * 1000:
                ev.append({**e, "t": int(round(tt))})
        m = metrics.compute(ev, ref, scoring, deterministic=True)
        comp, score = metrics.score(m, scoring)
        diffs = {k: round(dev["components"].get(k, float("nan")) - v, 2) for k, v in comp.items()
                 if k in dev["components"]}
        out[n] = {"device": {"score": dev["score"], "components": dev["components"], "status": dev["status"]},
                  "eval": {"score": score, "components": comp, "status": "PASS" if all(metrics.gates(m, scoring).values()) else "FAIL"},
                  "diff": diffs, "flagged": sorted(k for k, d in diffs.items() if abs(d) > LIMIT),
                  "align_lag_s": dev["lag_s"], "display_ms_device": dev.get("display_ms"),
                  "display_ms_eval": scoring["thresholds"]["display_latency_ms"]}
        print(f"\n{n}: device {dev['score']:.2f} ({dev['status']}) vs eval {score:.2f}")
        for k in comp:
            dv = dev["components"].get(k)
            flag = "  <-- >5" if k in out[n]["flagged"] else ""
            print(f"  {k:11s} device {dv if dv is not None else '–':>7}  eval {comp[k]:7.2f}{flag}")
    (dev_dir / "compare.json").write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()

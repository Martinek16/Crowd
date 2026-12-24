"""`make eval`: every corpus track through the real pipeline, scored against SPEC.md.

    python tools/eval/eval.py [--config <file>] [--tracks a,b] [--app-root <dir>]
                              [--out eval] [--runs 2] [--bml <dir>] [--traces <dir>]
                              [--shows <dir>] [--no-model]

Writes eval/score.json and eval/report.html (+ per-track logs in eval/out/<track>/).
`--app-root` points the harness and the Dart runner at another checkout of the app
(used by compare.py); corpus, config and scoring always come from this checkout.

The settings are the bundled ones (assets/dsp_config_default.json = the live row,
`tools/cfg_write.sh check`). Each track runs with the beat model's output, made
from its audio once and kept in eval/beat_ml/ (--bml takes a ready folder), or
without the model (--no-model). --traces replays recorded feature traces instead
of the audio. Basic is scored; Flash, stops, changes without a beat, double tempo
and the replay of two real shows (shows.py) are reported only.
"""
import argparse
import html
import json
import os
import re
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import metrics  # noqa: E402
import shows  # noqa: E402

ROOT = Path(__file__).resolve().parents[2]
IS_WIN = os.name == "nt"


def sh(cmd, cwd, env=None):
    r = subprocess.run(cmd, cwd=cwd, env=env, shell=IS_WIN, capture_output=True, text=True,
                       encoding="utf-8", errors="replace")
    if r.returncode != 0:
        sys.stderr.write(r.stdout[-4000:] + r.stderr[-4000:])
        raise SystemExit(f"failed: {' '.join(map(str, cmd))} (in {cwd})")
    return r.stdout


def java_env():
    env = dict(os.environ)
    if "JAVA_HOME" not in env or "jdk-11" in env.get("JAVA_HOME", ""):
        jbr = Path(r"C:\Program Files\Android\Android Studio\jbr")
        if jbr.exists():
            env["JAVA_HOME"] = str(jbr)
    return env


def sha256(path: Path) -> str:
    import hashlib
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def git(args, cwd):
    return subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True).stdout.strip()


def default_config():
    """What a fresh install runs, and what the live row must match."""
    return ROOT / "assets/dsp_config_default.json"


def load_config(path: Path):
    """An eval snapshot (`merged`) or a flat file of settings."""
    doc = json.loads(path.read_text(encoding="utf-8"))
    if "merged" in doc:
        return doc
    ver = re.search(r"^version:\s*(\S+)", (ROOT / "pubspec.yaml").read_text(), re.M).group(1)
    return {"merged": doc.get("params", doc), "app_version": ver}


def model_outputs(names, folder: Path | None, env):
    """track -> the beat model's output file; made from the audio when missing."""
    if folder is None:
        folder = ROOT / "eval/beat_ml" / sha256(ROOT / "assets/models/beat_ml_int8.onnx")[:8]
        todo = [n for n in names if not (folder / f"{n}.jsonl").exists()
                and (ROOT / "corpus" / n / "audio.wav").exists()]
        if todo:
            print(f"running the beat model on {len(todo)} track(s) …")
            sh([sys.executable, str(ROOT / "tools/bench/gen_beat_ml.py"), str(folder), *todo],
               cwd=ROOT, env=env)
    missing = [n for n in names if not (folder / f"{n}.jsonl").exists()]
    if missing:
        raise SystemExit(f"no beat model output for {', '.join(missing[:5])} in {folder} "
                         f"(--bml <dir>, or --no-model to score the old trackers)")
    return {n: str((folder / f"{n}.jsonl").resolve()) for n in names}


def flash_total(rows):
    add = lambda k: sum(r[k] for r in rows)  # noqa: E731
    per = lambda a, b: round(a / b, 2) if b else None  # noqa: E731
    weigh = lambda k: sum((r[k] or 0) * r["music_ons"] for r in rows)  # noqa: E731
    return {
        "offset_ms": per(weigh("offset_ms"), add("music_ons")),
        "steady_share": per(weigh("steady_share"), add("music_ons")),
        "stops_per_10_min": per(10 * add("stops"), add("pulse_minutes")),
        "stop_s_per_10_min": per(10 * add("stop_s"), add("pulse_minutes")),
        "no_pulse_ons_per_min": per(add("no_pulse_ons"), add("no_pulse_minutes")),
        "no_pulse_lit_share": per(add("no_pulse_lit_s"), 60 * add("no_pulse_minutes")),
        "max_ons_per_s": max(r["max_ons_per_s"] for r in rows),
    }


def summary(results):
    """The numbers that are not in the score, over all tracks."""
    ms = [r["metrics"] for r in results.values()]
    add = lambda k: sum(m[k] or 0 for m in ms)  # noqa: E731
    per = lambda a, b: round(a / b, 3) if b else None  # noqa: E731
    ticks = add("tempo_ticks")
    basic = {
        "stops_per_10_min": per(10 * add("pulse_stops"), add("pulse_minutes")),
        "stop_s_per_10_min": per(10 * add("pulse_stop_s"), add("pulse_minutes")),
        "no_pulse_changes_per_min": per(add("no_pulse_changes"), add("no_pulse_minutes")),
        "after_music_changes_per_part": per(add("after_music_changes"), add("after_music_parts")),
        "double_tempo_share": per(sum((m["tempo_double_share"] or 0) * m["tempo_ticks"] for m in ms), ticks),
        "half_tempo_share": per(sum((m["tempo_half_share"] or 0) * m["tempo_ticks"] for m in ms), ticks),
    }
    out = {"basic": basic}
    flash = [r["flash"] for r in results.values() if "flash" in r]
    if flash:
        out["flash"] = flash_total(flash)
    speech = {n: {"basic_changes": r["metrics"]["no_pulse_changes"],
                  "flash_ons": r.get("flash", {}).get("no_pulse_ons"),
                  "minutes": r["metrics"]["no_pulse_minutes"]}
              for n, r in results.items() if "speech" in n}
    out["speech"] = speech
    return out


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # Windows consoles default to cp1250
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", type=Path, default=None)
    ap.add_argument("--tracks", default="")
    ap.add_argument("--app-root", type=Path, default=ROOT)
    ap.add_argument("--out", type=Path, default=ROOT / "eval")
    ap.add_argument("--runs", type=int, default=2)
    ap.add_argument("--model", default="",
                    help="device model: display latency = its measured loopback + decision->frame latency "
                         "(tools/eval/device_latency.json, from fetch_showlog.py --latency) instead of the 85 ms constant")
    ap.add_argument("--set", action="append", default=[], metavar="KEY=VALUE",
                    help="overlay a config key for this run (an arm); repeatable")
    ap.add_argument("--bml", type=Path, default=None, help="folder of <track>.jsonl beat model outputs")
    ap.add_argument("--no-model", action="store_true", help="score without the beat model")
    ap.add_argument("--traces", type=Path, default=None,
                    help="folder of <track>.jsonl recorded feature traces, replayed instead of the audio")
    ap.add_argument("--shows", type=Path, default=ROOT / "eval/showlogs",
                    help="folder with the show logs listed in shows.json")
    ap.add_argument("--clock", choices=["audio", "wall"], default="audio",
                    help="audio = se_audio_clock on (default); wall = simulated DateTime.now() jitter")
    a = ap.parse_args()

    cfg_path = (a.config or default_config()).resolve()
    if not cfg_path.exists():
        raise SystemExit(f"{cfg_path} missing")
    cfg_doc = load_config(cfg_path)
    overlay = {}
    for kv in a.set:
        k, v = kv.split("=", 1)
        overlay[k] = json.loads(v)
    cfg_doc["merged"] = {**cfg_doc["merged"], **overlay}
    scoring = json.loads((ROOT / "tools/eval/scoring.json").read_text())
    scoring["_pulse_gain"] = float(cfg_doc["merged"].get("se_pulse_gain") or 0.0)
    if a.model:
        lat = json.loads((ROOT / "tools/eval/device_latency.json").read_text()).get(a.model)             if (ROOT / "tools/eval/device_latency.json").exists() else None
        if not lat:
            raise SystemExit(f"no measured latency for {a.model} in tools/eval/device_latency.json "
                             f"(python tools/device/fetch_showlog.py --latency > tools/eval/device_latency.json)")
        # mic -> photon for this model: the input part the loopback calibration
        # measured + the measured decision -> frame + scan-out + panel.
        scoring["thresholds"]["display_latency_ms"] = (
            lat["latcal_ms"] + (lat.get("frame_age_p50_ms") or 0.0) + lat["disp_raster_p50_ms"]
            + 1000.0 / lat["refresh_hz"] + scoring["thresholds"]["panel_response_ms"])
        print(f"display latency for {a.model}: {scoring['thresholds']['display_latency_ms']:.0f} ms")

    want = {t for t in a.tracks.split(",") if t}
    tracks, errors = [], []
    for d in sorted((ROOT / "corpus").iterdir()):
        if not d.is_dir() or (want and d.name not in want):
            continue
        if a.traces:
            if (d / "reference.json").exists() and (a.traces / f"{d.name}.jsonl").exists():
                tracks.append(d)
            continue
        if not (d / "audio.wav").exists() or not (d / "reference.json").exists():
            print(f"skip {d.name}: needs audio.wav and reference.json (make reference)")
            continue
        want_sha = json.loads((d / "reference.json").read_text()).get("audio_sha256")
        if want_sha != sha256(d / "audio.wav"):
            msg = f"{d.name}: audio.wav does not match reference.json audio_sha256 — wrong file, or rerun make reference"
            print("ERROR " + msg)
            errors.append(msg)
            continue
        tracks.append(d)
    if not tracks:
        raise SystemExit("no corpus tracks with audio.wav + reference.json")

    app = a.app_root.resolve()
    env = java_env()
    gradlew = ROOT / "android" / ("gradlew.bat" if IS_WIN else "gradlew")
    if not a.traces:
        print("building jvm-harness …")
        sh([str(gradlew), "-p", str(app / "tools/jvm-harness"), "installDist", "-q"], cwd=app, env=env)
    harness = app / "tools/jvm-harness/build/install/jvm-harness/bin" / ("jvm-harness.bat" if IS_WIN else "jvm-harness")

    out = a.out.resolve()
    (out / "out").mkdir(parents=True, exist_ok=True)
    bml = {} if a.no_model else model_outputs([d.name for d in tracks], a.bml, env)
    flags = cfg_doc["merged"]
    job = {
        "config": cfg_doc["merged"],
        "effects": ["basic", "flash"],
        # The app runs the shared state whenever it is on; so does the eval.
        "show": bool(flags.get("sst_enabled") or flags.get("scg_enabled")),
        "harness": str(harness),
        "cfg_delay_ms": 700,
        "runs": a.runs,
        "clock": a.clock,
        "tracks": [{"name": d.name, "wav": str((d / "audio.wav").resolve()),
                    "out": str(out / "out" / d.name),
                    **({"trace": str((a.traces / f"{d.name}.jsonl").resolve())} if a.traces else {}),
                    **({"bml": bml[d.name]} if d.name in bml else {})} for d in tracks],
    }
    job_path = out / "out" / "job.json"
    job_path.write_text(json.dumps(job), encoding="utf-8")
    print(f"running {len(tracks)} track(s) × {a.runs} through the pipeline …")
    sh(["flutter", "test", "tools/eval/run_eval.dart"], cwd=app, env={**env, "EVAL_JOB": str(job_path)})

    results = {}
    for d in tracks:
        tdir = out / "out" / d.name
        det = True
        for name in ("events", "flash"):
            runs = [(tdir / f"{name}.run{i}.jsonl").read_bytes() for i in range(1, a.runs + 1)]
            det = det and all(r == runs[0] for r in runs)
        events = metrics.load_events(tdir / "events.run1.jsonl")
        ref = json.loads((d / "reference.json").read_text())
        m = metrics.compute(events, ref, scoring, det)
        comp, track_score = metrics.score(m, scoring)
        q_tot = metrics.compute_q_total(m)
        g = metrics.gates(m, scoring)
        status = "PASS" if all(g.values()) else "FAIL"
        results[d.name] = {
            "score": track_score,
            "q_total": q_tot,
            "status": status,
            "gates": g,
            "components": comp,
            "metrics": m,
            "flash": metrics.compute_flash(metrics.load_events(tdir / "flash.run1.jsonl"), ref, scoring),
        }
        failed = [k for k, ok in g.items() if not ok]
        print(f"  {d.name:32s} {track_score:6.2f}  Q={q_tot['q_total']:5.1f}  {status}{'  (' + ', '.join(failed) + ')' if failed else ''}")

    total = round(sum(r["score"] for r in results.values()) / len(results), 2)
    q_total_mean = round(sum(r["q_total"]["q_total"] for r in results.values()) / len(results), 2)
    extra = summary(results)
    # An older checkout (compare.py) has no replay to run.
    replayed = (shows.replay(a.shows, cfg_doc["merged"], app, out / "out" / "shows", env, IS_WIN)
                if app == ROOT else None)
    doc = {
        "summary": extra,
        "shows": replayed,
        "beat_model": not a.no_model,
        "source": "traces" if a.traces else "audio",
        "total": total,
        "q_total": q_total_mean,
        "deterministic": all(r["metrics"]["deterministic"] for r in results.values()),
        "failed_tracks": sorted(n for n, r in results.items() if r["status"] == "FAIL"),
        "errors": errors,
        "app_sha": git(["rev-parse", "--short", "HEAD"], app),
        "app_branch": git(["rev-parse", "--abbrev-ref", "HEAD"], app),
        "app_dirty": bool(git(["status", "--porcelain", "--", "lib", "android"], app)),
        "clock": a.clock,
        "model": a.model or None,
        "overlay": overlay,
        "config": {"file": str(cfg_path.relative_to(ROOT) if cfg_path.is_relative_to(ROOT) else cfg_path), "app_version": cfg_doc["app_version"],
                   "v2_id": (cfg_doc.get("dsp_config_v2") or {}).get("id")},
        "scoring": {k: v for k, v in scoring.items() if not k.startswith("_")},
        "tracks": results,
    }
    (out / "score.json").write_text(json.dumps(doc, indent=1) + "\n", encoding="utf-8")
    (out / "report.html").write_text(report(doc, tracks, out), encoding="utf-8")
    print(f"TOTAL {total}  Q_TOTAL {q_total_mean}  FAIL {len(doc['failed_tracks'])}/{len(results)}  deterministic={doc['deterministic']}  -> {out / 'score.json'}, {out / 'report.html'}")
    print("not scored: " + json.dumps(extra))
    if replayed:
        print("real shows: " + json.dumps(replayed))
    else:
        print(f"real shows: none of the logs in shows.json found in {a.shows}")


# ── report ─────────────────────────────────────────────────────────────────
REASON_COLOUR = {"bl": "#2563eb", "fs": "#7c3aed", "wd": "#dc2626", "tx": "#ea580c", "txm": "#ea580c",
                 "wk": "#ca8a04", "cm": "#0891b2", "cmp": "#0891b2", "cg": "#0891b2", "uc": "#16a34a",
                 "ucm": "#16a34a"}


def timeline(name, ref, events, px_per_s=12):
    dur = ref["duration_s"]
    w, h = int(dur * px_per_s) + 60, 190
    x = lambda t: 50 + t * px_per_s  # noqa: E731
    o = [f'<svg width="{w}" height="{h}" role="img" aria-label="timeline {html.escape(name)}">']
    o.append('<text x="2" y="22" class="lbl">ref</text><text x="2" y="62" class="lbl">app</text>'
             '<text x="2" y="112" class="lbl">bright</text><text x="2" y="162" class="lbl">bpm</text>')
    for s in ref["segments"]:
        cls = "segp" if s["label"] == "pulse" else "segn"
        o.append(f'<rect x="{x(s["start"]):.1f}" y="8" width="{(s["end"]-s["start"])*px_per_s:.1f}" height="24" class="{cls}"/>')
    for b in ref["beats"]:
        o.append(f'<line x1="{x(b):.1f}" x2="{x(b):.1f}" y1="10" y2="30" class="beat"/>')
    for b in ref["downbeats"]:
        o.append(f'<line x1="{x(b):.1f}" x2="{x(b):.1f}" y1="6" y2="34" class="down"/>')
    for e in events:
        if e["why"].startswith("swap:"):
            p = e["why"][5:]
            t = e["t"] / 1000
            o.append(f'<line x1="{x(t):.1f}" x2="{x(t):.1f}" y1="46" y2="76" stroke="{REASON_COLOUR.get(p, "#555")}" '
                     f'stroke-width="1.5"><title>{t:.2f}s {html.escape(p)} bpm {e["bpm"]} {e["st"]}</title></line>')
    ticks = [e for e in events if e["why"] == "tick"]
    pts = [(e["t"] / 1000, e["b"]) for e in ticks if e["b"] is not None and e["b"] == e["b"]]
    if pts:
        o.append('<polyline class="brt" points="' + " ".join(f"{x(t):.1f},{130 - v * 40:.1f}" for t, v in pts) + '"/>')
    bpts = [(e["t"] / 1000, e["bpm"]) for e in ticks]
    if bpts:
        o.append('<polyline class="bpm" points="' + " ".join(f"{x(t):.1f},{180 - min(v, 240) / 240 * 40:.1f}" for t, v in bpts) + '"/>')
    rb = ref["beats"]
    rpts = [((a + b) / 2, 60 / (b - a)) for a, b in zip(rb, rb[1:]) if b > a]
    if rpts:
        o.append('<polyline class="rbpm" points="' + " ".join(f"{x(t):.1f},{180 - min(v, 240) / 240 * 40:.1f}" for t, v in rpts) + '"/>')
    for s in range(0, int(dur) + 1, 10):
        o.append(f'<text x="{x(s):.1f}" y="{h - 2}" class="ax">{s}s</text>')
    o.append("</svg>")
    return "".join(o)


def fmt(v):
    if v is None:
        return "–"
    if isinstance(v, float):
        return f"{v:.3f}" if abs(v) < 10 else f"{v:.1f}"
    return html.escape(json.dumps(v)) if isinstance(v, (dict, list)) else html.escape(str(v))


def report(doc, tracks, out):
    rows = []
    comps = ["tempo", "beat_f", "on_beat", "stride", "calm", "latency", "brightness", "colour"]
    for name, r in doc["tracks"].items():
        cells = "".join(f"<td>{fmt(r['components'].get(c))}</td>" for c in comps)
        rows.append(f"<tr><th scope=row><a href='#{html.escape(name)}'>{html.escape(name)}</a></th>"
                    f"<td class=num><b>{r['score']:.2f}</b></td>"
                    f"<td>{r['status'] if r['status'] == 'PASS' else '<b>FAIL</b> ' + html.escape(', '.join(k for k, ok in r['gates'].items() if not ok))}</td>{cells}"
                    f"<td>{'yes' if r['metrics']['deterministic'] else '<b>NO</b>'}</td></tr>")
    sections = []
    for d in tracks:
        r = doc["tracks"][d.name]
        ref = json.loads((d / "reference.json").read_text())
        events = metrics.load_events(out / "out" / d.name / "events.run1.jsonl")
        mrows = "".join(f"<tr><th scope=row>{html.escape(k)}</th><td>{fmt(v)}</td></tr>" for k, v in r["metrics"].items())
        sections.append(f"<section id='{html.escape(d.name)}'><h2>{html.escape(d.name)} — {r['score']:.2f}</h2>"
                        f"<div class=tl>{timeline(d.name, ref, events)}</div>"
                        f"<details><summary>metrics</summary><table>{mrows}</table></details></section>")
    head = "".join(f"<th scope=col>{c}</th>" for c in comps)
    legend = " ".join(f'<span style="color:{c}">■ {p}</span>' for p, c in REASON_COLOUR.items())
    return f"""<!doctype html><html lang=en><meta charset=utf-8><meta name=viewport content="width=device-width,initial-scale=1">
<title>Crowd eval</title>
<style>
:root{{--bg:#fff;--fg:#111;--mut:#666;--line:#ddd;--p:#16a34a33;--n:#dc262633}}
@media (prefers-color-scheme:dark){{:root{{--bg:#111;--fg:#eee;--mut:#999;--line:#333}}}}
body{{background:var(--bg);color:var(--fg);font:14px system-ui,sans-serif;margin:16px}}
table{{border-collapse:collapse}}td,th{{border-bottom:1px solid var(--line);padding:3px 8px;text-align:left}}
.num{{text-align:right}}.tl{{overflow-x:auto;border:1px solid var(--line);margin:6px 0}}
.segp{{fill:var(--p)}}.segn{{fill:var(--n)}}.beat{{stroke:var(--mut);stroke-width:.6}}.down{{stroke:var(--fg);stroke-width:1.2}}
.brt{{fill:none;stroke:#f59e0b;stroke-width:1.2}}.bpm{{fill:none;stroke:#2563eb;stroke-width:1}}.rbpm{{fill:none;stroke:var(--mut);stroke-dasharray:3 2}}
.lbl,.ax{{fill:var(--mut);font-size:11px}}
</style>
<h1>Crowd eval — total {doc['total']:.2f} · FAIL {len(doc['failed_tracks'])}/{len(doc['tracks'])}</h1>
<p>app {html.escape(doc['app_branch'])} @ {html.escape(doc['app_sha'])}{' (dirty)' if doc['app_dirty'] else ''} ·
config {html.escape(doc['config']['file'])} (v2 row {doc['config']['v2_id']}) ·
deterministic: {'yes' if doc['deterministic'] else '<b>NO</b>'}</p>
<table><tr><th scope=col>track</th><th scope=col>score</th><th scope=col>gates</th>{head}<th scope=col>det.</th></tr>{''.join(rows)}</table>
<p>Timeline rows: <b>ref</b> green = pulse, red = no_pulse, ticks = beats (tall = downbeats) · <b>app</b> swaps by reason {legend} ·
<b>bright</b> panel brightness · <b>bpm</b> app (blue) vs reference (dashed). Swap marks are at decision time (seen {doc['scoring']['thresholds']['display_latency_ms']} ms later).</p>
{''.join(sections)}
</html>
"""


if __name__ == "__main__":
    main()

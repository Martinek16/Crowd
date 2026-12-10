"""One command for a config proposal: corpus + phone-trace replay, upload, gate verdict.

    python tools/eval/propose.py bl_heard=0 [key=value ...] [--name x] [--no-upload]

1. Corpus arm (`eval.py --set ...` -> eval/prop_<name>/score.json) and the phone-trace arm
   (`field_eval.py --set ...` -> eval/field/prop_<name>/field.json, real songs through a phone mic).
2. Baselines: an existing run with no overlay from the same commit (clean tree) and the same config
   snapshot is reused; otherwise one is run (eval/base_<sha>, eval/field/base_<sha>).
3. Both arms and baselines go to Supabase `eval_runs` (upload_runs.py) -> webapp Analysis > Lab.
4. Prints the verdict. The gate is the corpus one (CLAUDE.md): total >= baseline and no track
   down more than `regression_limit_points`, deterministic, no new FAIL. The phone side has no
   reference beat, so it has no gate: it lists the traces that moved the wrong way past
   PHONE_WATCH. Exit code 0 = corpus gate passed, 1 = failed.

Run it in a tree that has the corpus audio, the harness build and the venv (CROWD_ROOT, default
this checkout). Writes nothing to dsp_config; never builds the app.
"""
from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = Path(os.environ.get("CROWD_ROOT") or HERE.parents[1])
IS_WIN = sys.platform == "win32"
PY = ROOT / ("tools/corpus/.venv/Scripts/python.exe" if IS_WIN else "tools/corpus/.venv/bin/python")

# Phone-trace moves worth a look (no reference beat, so these are flags, not a gate):
# metric -> (direction that is worse, smallest move that counts). Kept in step with the webapp's
# lib/engine/evalRank.ts PHONE_WATCH.
PHONE_WATCH = {
    "calm_share": (+1, 0.05),      # NO PULSE share of music time on songs that have a beat
    "holds_5s": (+1, 1),           # colour holds > 5 s during music
    "longest_hold_s": (+1, 2.0),
    "on_grid": (-1, 0.03),         # swaps within 0.1 beat of the app's own grid
}


def git(*args: str) -> str:
    return subprocess.run(["git", *args], cwd=ROOT, capture_output=True, text=True).stdout.strip()


def config_file() -> str:
    ver = re.search(r"^version:\s*([0-9.]+)", (ROOT / "pubspec.yaml").read_text(), re.M).group(1)
    return str(Path("tools/eval/config") / f"{ver}.json")


def run(cmd: list[str]) -> None:
    print("  $", " ".join(str(c) for c in cmd), flush=True)
    r = subprocess.run([str(c) for c in cmd], cwd=ROOT, text=True, encoding="utf-8", errors="replace",
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if r.returncode != 0:
        sys.exit(r.stdout[-3000:] + f"\nfailed: {' '.join(str(c) for c in cmd)}")


def find_corpus_base(sha: str, cfg: str) -> Path | None:
    hits = []
    for p in (ROOT / "eval").glob("*/score.json"):
        d = json.loads(p.read_text(encoding="utf-8"))
        if (d.get("app_sha") == sha and not d.get("app_dirty") and not d.get("overlay")
                and Path((d.get("config") or {}).get("file") or "") == Path(cfg) and d.get("clock", "audio") == "audio"
                and not d.get("model") and len(d.get("tracks") or {}) >= corpus_track_count()):
            hits.append(p)
    return max(hits, key=lambda p: p.stat().st_mtime).parent if hits else None


def corpus_track_count() -> int:
    return sum(1 for d in (ROOT / "corpus").iterdir() if (d / "audio.wav").exists() and (d / "reference.json").exists())


def find_phone_base(sha: str, cfg: str) -> Path | None:
    hits = []
    for m in (ROOT / "eval/field").glob("*/meta.json"):
        d = json.loads(m.read_text(encoding="utf-8"))
        if (d.get("app_sha") == sha and not d.get("app_dirty") and not d.get("overlay")
                and Path(d.get("config_file") or "") == Path(cfg) and (m.parent / "field.json").exists()):
            hits.append(m.parent)
    return max(hits, key=lambda p: (p / "field.json").stat().st_mtime) if hits else None


def write_meta(out: Path, overlay: dict, sha: str, branch: str, dirty: bool, cfg: str) -> None:
    (out / "meta.json").write_text(json.dumps({"app_sha": sha, "app_branch": branch, "app_dirty": dirty,
                                               "config_file": cfg, "overlay": overlay}, indent=1), encoding="utf-8")


def corpus_verdict(base: dict, arm: dict, limit: float) -> tuple[bool, list[str]]:
    lines, regressed = [], []
    for name in sorted(set(base["tracks"]) | set(arm["tracks"])):
        b = base["tracks"].get(name, {}).get("score")
        a = arm["tracks"].get(name, {}).get("score")
        if b is not None and a is not None and a - b < -limit:
            regressed.append((a - b, name))
    new_fail = sorted(set(arm.get("failed_tracks", [])) - set(base.get("failed_tracks", [])))
    ok = arm["total"] >= base["total"] and not regressed and arm.get("deterministic", True) and not new_fail
    lines.append(f"corpus  total {base['total']:.2f} -> {arm['total']:.2f} ({arm['total'] - base['total']:+.2f})  "
                 f"{'PASS' if ok else 'FAIL'}")
    if regressed:
        worst = sorted(regressed)[:8]
        lines.append(f"        {len(regressed)} track(s) down > {limit:g}: " + ", ".join(f"{n} {d:+.1f}" for d, n in worst)
                     + (" …" if len(regressed) > 8 else ""))
    if new_fail:
        lines.append("        new FAIL: " + ", ".join(new_fail))
    if not arm.get("deterministic", True):
        lines.append("        not deterministic")
    return ok, lines


def phone_watch(base: dict, arm: dict) -> list[str]:
    out = []
    for trace in sorted(set(base) & set(arm)):
        for k, (worse, step) in PHONE_WATCH.items():
            a, b = arm[trace].get(k), base[trace].get(k)
            if a is not None and b is not None and (a - b) * worse >= step:
                out.append(f"{trace} {k} {b} -> {a}")
    return out


def main() -> None:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("sets", nargs="+", metavar="KEY=VALUE")
    ap.add_argument("--name", default="")
    ap.add_argument("--no-upload", action="store_true")
    a = ap.parse_args()

    overlay = {}
    for kv in a.sets:
        k, sep, v = kv.partition("=")
        if not sep or not re.fullmatch(r"[a-z0-9_]+", k):
            sys.exit(f"not a key=value config pair: {kv}")
        try:
            overlay[k] = json.loads(v)
        except json.JSONDecodeError:
            sys.exit(f"value of {k} is not JSON (numbers as 1 / 0.5, strings quoted): {v}")
    name = a.name or "_".join(f"{k}{v}" for k, v in overlay.items())
    name = re.sub(r"[^A-Za-z0-9_.-]", "", name)[:60]
    sets = [x for k, v in overlay.items() for x in ("--set", f"{k}={json.dumps(v)}")]

    sha, branch = git("rev-parse", "--short", "HEAD"), git("rev-parse", "--abbrev-ref", "HEAD")
    dirty = bool(git("status", "--porcelain", "--", "lib", "android"))
    cfg = config_file()
    print(f"proposal {name}: {overlay}\napp {branch} @ {sha}{' (DIRTY lib/android: baselines are not reused)' if dirty else ''}, config {cfg}")

    base_dir = None if dirty else find_corpus_base(sha, cfg)
    if base_dir:
        print(f"corpus baseline: reuse {base_dir.name}")
    else:
        base_dir = ROOT / "eval" / f"base_{sha}{'_dirty' if dirty else ''}"
        print("corpus baseline: running")
        run([PY, ROOT / "tools/eval/eval.py", "--out", base_dir])
    arm_dir = ROOT / "eval" / f"prop_{name}"
    print("corpus arm: running")
    run([PY, ROOT / "tools/eval/eval.py", "--out", arm_dir, *sets])

    pbase = None if dirty else find_phone_base(sha, cfg)
    if pbase:
        print(f"phone baseline: reuse {pbase.name}")
    else:
        pbase = ROOT / "eval/field" / f"base_{sha}{'_dirty' if dirty else ''}"
        print("phone baseline: running")
        run([PY, ROOT / "tools/eval/field_eval.py", "--name", pbase.name])
        write_meta(pbase, {}, sha, branch, dirty, cfg)
    parm = ROOT / "eval/field" / f"prop_{name}"
    print("phone arm: running")
    run([PY, ROOT / "tools/eval/field_eval.py", "--name", parm.name, *sets])
    write_meta(parm, overlay, sha, branch, dirty, cfg)

    if not a.no_upload:
        run([sys.executable, HERE / "upload_runs.py", base_dir, arm_dir, pbase, parm])

    limit = json.loads((ROOT / "tools/eval/scoring.json").read_text())["regression_limit_points"]
    load = lambda p: json.loads(p.read_text(encoding="utf-8"))
    ok, lines = corpus_verdict(load(base_dir / "score.json"), load(arm_dir / "score.json"), limit)
    watch = phone_watch(load(pbase / "field.json"), load(parm / "field.json"))
    print("\n".join(["", f"VERDICT {name}", *lines,
                     "phone   " + ("nothing moved the wrong way" if not watch else f"{len(watch)} to look at (no gate, no reference beat):"),
                     *[f"        {w}" for w in watch]]))
    if dirty:
        print("        tree is dirty: the arm and baseline ran on uncommitted code")
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()

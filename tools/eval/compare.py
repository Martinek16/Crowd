"""`make eval-compare BRANCH=x [BASE=main]`: the same eval on two branches, diffed.

    python tools/eval/compare.py --branch feat/x [--base main]

Each ref is checked out into a temporary worktree (eval/.worktrees/<ref>), the eval
tooling of THIS checkout (tools/eval, tools/jvm-harness) is copied over it, and the
eval runs there with THIS checkout's corpus, config snapshot and scoring — so the
only thing that differs between the two arms is the app code. Writes
eval/compare.json and eval/compare.md; exits 1 if the branch fails the gate:
total below base, or any track down by more than `regression_limit_points`.

The copied runner uses SwapEffect/AudioAnalyzer callbacks (onSwapPath,
onBeatPulse, sectionLevel, beatPresence, calmBrightnessScale); a ref older than
those fails to compile and the compare says so rather than guessing.
"""
import argparse
import json
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PY = sys.executable


def run(cmd, cwd):
    r = subprocess.run(cmd, cwd=cwd, text=True, capture_output=True, encoding="utf-8", errors="replace",
                       shell=sys.platform == "win32")
    if r.returncode != 0:
        sys.stderr.write(r.stdout[-3000:] + r.stderr[-3000:])
        raise SystemExit(f"failed: {' '.join(cmd)}")
    return r.stdout


def arm(ref: str, work: Path, extra):
    tree = work / ref.replace("/", "_")
    if tree.exists():
        run(["git", "worktree", "remove", "--force", str(tree)], ROOT)
    run(["git", "worktree", "add", "--detach", str(tree), ref], ROOT)
    try:
        for sub in ("tools/eval", "tools/jvm-harness"):
            dst = tree / sub
            if dst.exists():
                shutil.rmtree(dst)
            shutil.copytree(ROOT / sub, dst, ignore=shutil.ignore_patterns("build", ".gradle", ".kotlin", "__pycache__"))
        shutil.copy2(ROOT / "android/local.properties", tree / "android/local.properties")
        run(["flutter", "pub", "get"], tree)
        out = ROOT / "eval" / f"compare_{ref.replace('/', '_')}"
        run([PY, str(ROOT / "tools/eval/eval.py"), "--app-root", str(tree), "--out", str(out), *extra], ROOT)
        return json.loads((out / "score.json").read_text())
    finally:
        # Our own temporary checkout; the copied tooling makes it dirty by design.
        run(["git", "worktree", "remove", "--force", str(tree)], ROOT)


def main():
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # Windows consoles default to cp1250
    ap = argparse.ArgumentParser()
    ap.add_argument("--branch", required=True)
    ap.add_argument("--base", default="main")
    ap.add_argument("--tracks", default="")
    ap.add_argument("--set", action="append", default=[], metavar="KEY=VALUE",
                    help="overlay a config key on BOTH arms (a ref that does not read it ignores it)")
    a = ap.parse_args()
    extra = ["--tracks", a.tracks] if a.tracks else []
    for kv in a.set:
        extra += ["--set", kv]
    work = ROOT / "eval/.worktrees"
    work.mkdir(parents=True, exist_ok=True)
    base = arm(a.base, work, extra)
    br = arm(a.branch, work, extra)
    limit = json.loads((ROOT / "tools/eval/scoring.json").read_text())["regression_limit_points"]

    rows, regressed = [], []
    for name in sorted(set(base["tracks"]) | set(br["tracks"])):
        b = base["tracks"].get(name, {}).get("score")
        n = br["tracks"].get(name, {}).get("score")
        d = None if b is None or n is None else round(n - b, 2)
        if d is not None and d < -limit:
            regressed.append(name)
        rows.append((name, b, n, d))
    new_fail = sorted(set(br.get("failed_tracks", [])) - set(base.get("failed_tracks", [])))
    ok = br["total"] >= base["total"] and not regressed and br["deterministic"] and not new_fail
    doc = {"base": {"ref": a.base, "sha": base["app_sha"], "total": base["total"]},
           "branch": {"ref": a.branch, "sha": br["app_sha"], "total": br["total"]},
           "delta_total": round(br["total"] - base["total"], 2), "regressed_tracks": regressed,
           "branch_deterministic": br["deterministic"], "new_failed_tracks": new_fail, "pass": ok,
           "tracks": {r[0]: {"base": r[1], "branch": r[2], "delta": r[3]} for r in rows}}
    (ROOT / "eval/compare.json").write_text(json.dumps(doc, indent=1) + "\n", encoding="utf-8")
    md = [f"# eval-compare: {a.branch} vs {a.base}", "",
          f"Total {base['total']:.2f} → {br['total']:.2f} ({doc['delta_total']:+.2f}) · "
          f"{'PASS' if ok else 'FAIL'}" + (f" · regressed > {limit}: {', '.join(regressed)}" if regressed else "")
          + (f" · newly failing gates: {', '.join(new_fail)}" if new_fail else ""), "",
          "| track | base | branch | Δ |", "|---|---|---|---|"]
    md += [f"| {n} | {b if b is not None else '–'} | {c if c is not None else '–'} | "
           f"{'' if d is None else f'{d:+.2f}'}{' ⚠' if n in regressed else ''} |" for n, b, c, d in rows]
    (ROOT / "eval/compare.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    print("\n".join(md))
    sys.exit(0 if ok else 1)


if __name__ == "__main__":
    main()

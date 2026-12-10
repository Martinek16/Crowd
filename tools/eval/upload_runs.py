"""Upload offline eval results to Supabase `eval_runs` so the webapp Lab shows them.

    python tools/eval/upload_runs.py                 # eval/score.json + every eval/*/score.json
    python tools/eval/upload_runs.py eval/arm_calm   # one run directory (or score.json path)

A run is keyed by its directory name + the score file's mtime, so uploading twice is a no-op.
Needs SUPABASE_SERVICE_ROLE_KEY in the environment or in ./.env.local (never printed), the
same way tools/cfg_write.sh does. Phone-trace replays are uploaded as kind=phone: every
eval/field/<arm>/field.json (tools/eval/field_eval.py; real songs through a phone mic, no reference
beat, so no score — the per-trace metrics only) and score.json dirs named *phone* / dev*.

A field run carries no commit or overlay of its own. tools/eval/propose.py writes them to
eval/field/<arm>/meta.json; for older runs without it the overlay is inferred from job.json against
the closest base-like run (name contains "base" or "release") and the run is grouped with it.
"""
from __future__ import annotations

import json
import os
import sys
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(os.environ.get("CROWD_ROOT") or Path(__file__).resolve().parents[2])  # CROWD_ROOT: a tree that has eval/
MAX_LIST = 50  # long per-track lists (latencies, …) are cut to keep a run small


def service_key() -> str:
    key = os.environ.get("SUPABASE_SERVICE_ROLE_KEY", "").strip()
    env = ROOT / ".env.local"
    if not key and env.exists():
        for line in env.read_text(encoding="utf-8").splitlines():
            if line.startswith("SUPABASE_SERVICE_ROLE_KEY="):
                key = line.split("=", 1)[1].strip().strip('"').strip("'")
    if not key:
        sys.exit("SUPABASE_SERVICE_ROLE_KEY is not set and .env.local has none.")
    return key


def trim(v):
    if isinstance(v, list):
        return [trim(x) for x in v[:MAX_LIST]]
    if isinstance(v, dict):
        return {k: trim(x) for k, x in v.items()}
    return v


def row(score_path: Path) -> dict:
    d = json.loads(score_path.read_text(encoding="utf-8"))
    name = score_path.parent.name if score_path.parent != ROOT / "eval" else "baseline"
    mtime = datetime.fromtimestamp(score_path.stat().st_mtime, tz=timezone.utc)
    return {
        "run_key": f"{name}|{int(mtime.timestamp())}",
        "name": name,
        "kind": "phone" if ("phone" in name or name.startswith("dev")) else "corpus",
        "run_at": mtime.isoformat(),
        "app_sha": d.get("app_sha"),
        "app_branch": d.get("app_branch"),
        "app_dirty": d.get("app_dirty"),
        "base_config": d.get("config"),
        "overlay": d.get("overlay") or {},
        "total": d.get("total"),
        "deterministic": d.get("deterministic"),
        "failed_tracks": len(d.get("failed_tracks") or []),
        "tracks": trim(d.get("tracks") or {}),
    }


def config_diff(cfg: dict, ref: dict) -> dict:
    return {k: cfg.get(k) for k in sorted(set(cfg) | set(ref)) if cfg.get(k) != ref.get(k)}


def field_row(field_path: Path, refs: dict[str, tuple[dict, float]]) -> dict:
    """refs: base-like field run name -> (its job.json config, mtime), for runs without meta.json."""
    out = field_path.parent
    d = json.loads(field_path.read_text(encoding="utf-8"))
    mtime = datetime.fromtimestamp(field_path.stat().st_mtime, tz=timezone.utc)
    meta_p = out / "meta.json"
    if meta_p.exists():
        m = json.loads(meta_p.read_text(encoding="utf-8"))
        sha, branch, dirty, overlay = m.get("app_sha"), m.get("app_branch"), m.get("app_dirty"), m.get("overlay") or {}
        base_config = {"file": m.get("config_file")}
    else:
        # ponytail: inferred from the closest base-like run; a run made between two snapshots
        # can land on the wrong one. propose.py writes meta.json, so this only covers old runs.
        cfg = json.loads((out / "job.json").read_text(encoding="utf-8"))["config"] if (out / "job.json").exists() else {}
        # fewest differing keys; then the run itself; then the newest reference
        best = min(refs, key=lambda r: (len(config_diff(cfg, refs[r][0])), r != out.name, -refs[r][1])) if refs and cfg else None
        sha, branch, dirty = None, None, None
        overlay = config_diff(cfg, refs[best][0]) if best else {}
        base_config = {"file": None, "group": f"phone-legacy:{best}",
                       "note": f"no meta.json; overlay inferred from job.json against field run '{best}'"}
    return {
        "run_key": f"field:{out.name}|{int(mtime.timestamp())}",
        "name": out.name,
        "kind": "phone",
        "run_at": mtime.isoformat(),
        "app_sha": sha,
        "app_branch": branch,
        "app_dirty": dirty,
        "base_config": base_config,
        "overlay": overlay,
        "total": None,
        "deterministic": None,
        "failed_tracks": 0,
        "tracks": {t: {"score": None, "metrics": v} for t, v in d.items()},
    }


def field_refs() -> dict[str, tuple[dict, float]]:
    refs = {}
    for job in (ROOT / "eval/field").glob("*/job.json"):
        name = job.parent.name
        if ("base" in name or "release" in name) and (job.parent / "field.json").exists() and not (job.parent / "meta.json").exists():
            refs[name] = (json.loads(job.read_text(encoding="utf-8"))["config"], (job.parent / "field.json").stat().st_mtime)
    return refs


def main(argv: list[str]) -> None:
    if argv:
        paths = [Path(a) / "score.json" if Path(a).is_dir() and not (Path(a) / "field.json").exists()
                 else Path(a) / "field.json" if Path(a).is_dir() else Path(a) for a in argv]
    else:
        paths = [ROOT / "eval/score.json", *sorted((ROOT / "eval").glob("*/score.json")),
                 *sorted((ROOT / "eval/field").glob("*/field.json"))]
    refs = field_refs() if any(p.name == "field.json" for p in paths) else {}
    rows = [field_row(p, refs) if p.name == "field.json" else row(p) for p in paths if p.exists()]
    if not rows:
        sys.exit("no score.json found")
    url = json.load(open(ROOT / "dart_defines/prod.json", encoding="utf-8"))["SUPABASE_URL"]
    key = service_key()
    for i in range(0, len(rows), 20):
        req = urllib.request.Request(
            f"{url}/rest/v1/eval_runs?on_conflict=run_key",
            data=json.dumps(rows[i : i + 20]).encode(),
            method="POST",
            headers={
                "apikey": key,
                "Authorization": f"Bearer {key}",
                "Content-Type": "application/json",
                "Prefer": "resolution=ignore-duplicates,return=minimal",
            },
        )
        with urllib.request.urlopen(req) as r:
            if r.status >= 300:
                sys.exit(f"upload failed: HTTP {r.status}")
    print(f"sent {len(rows)} run(s); runs already in eval_runs are skipped")


if __name__ == "__main__":
    main(sys.argv[1:])

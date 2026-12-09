"""Upload offline eval results to Supabase `eval_runs` so the webapp Lab shows them.

    python tools/eval/upload_runs.py                 # eval/score.json + every eval/*/score.json
    python tools/eval/upload_runs.py eval/arm_calm   # one run directory (or score.json path)

A run is keyed by its directory name + the score file's mtime, so uploading twice is a no-op.
Needs SUPABASE_SERVICE_ROLE_KEY in the environment or in ./.env.local (never printed), the
same way tools/cfg_write.sh does. Phone-trace replays (tools/eval/phone_eval.py) are tagged
kind=phone when their directory name contains "phone" or "dev".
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
        "kind": "phone" if ("phone" in name or "dev" in name) else "corpus",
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


def main(argv: list[str]) -> None:
    if argv:
        paths = [Path(a) / "score.json" if Path(a).is_dir() else Path(a) for a in argv]
    else:
        paths = [ROOT / "eval/score.json", *sorted((ROOT / "eval").glob("*/score.json"))]
    rows = [row(p) for p in paths if p.exists()]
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
    print(f"uploaded {len(rows)} run(s)")


if __name__ == "__main__":
    main(sys.argv[1:])

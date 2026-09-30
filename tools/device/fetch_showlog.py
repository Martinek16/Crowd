"""Download a session's show log from Supabase (Storage `show-logs` + index `show_logs`).

    python tools/device/fetch_showlog.py --session <session_id> --out log.jsonl
    python tools/device/fetch_showlog.py --latest --since 2026-09-30T10:00:00Z --out log.jsonl
    python tools/device/fetch_showlog.py --latency > tools/eval/device_latency.json

Reading needs the SERVICE-ROLE key (the app's anon key may only write parts):
$SUPABASE_SERVICE_ROLE_KEY, or `.env.local` — the same rule as tools/cfg_write.sh.
Parts are concatenated in order; rows are exactly what the phone wrote.
"""
import argparse
import gzip
import json
import os
import sys
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def key():
    k = os.environ.get("SUPABASE_SERVICE_ROLE_KEY")
    env = ROOT / ".env.local"
    if not k and env.exists():
        for line in env.read_text().splitlines():
            if line.startswith("SUPABASE_SERVICE_ROLE_KEY="):
                k = line.split("=", 1)[1].strip()
    if not k:
        sys.exit("SUPABASE_SERVICE_ROLE_KEY not set and not in .env.local")
    return k


def url():
    return json.loads((ROOT / "dart_defines/prod.json").read_text())["SUPABASE_URL"]


def get(path, k, raw=False):
    req = urllib.request.Request(f"{url()}{path}", headers={"apikey": k, "Authorization": f"Bearer {k}"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read() if raw else json.load(r)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--session")
    ap.add_argument("--latest", action="store_true")
    ap.add_argument("--since", default="")
    ap.add_argument("--model", default="")
    ap.add_argument("--latency", action="store_true", help="per-model loopback latency from show_logs")
    ap.add_argument("--out", type=Path)
    a = ap.parse_args()
    k = key()

    if a.latency:
        rows = get("/rest/v1/show_logs?select=device_model,latcal_ms,disp_raster_p50_ms,refresh_hz"
                   "&disp_raster_p50_ms=not.is.null", k)
        per = {}
        for r in rows:
            per.setdefault(r["device_model"] or "?", []).append(r)
        med = lambda xs: sorted(xs)[len(xs) // 2] if xs else None  # noqa: E731
        out = {m: {"latcal_ms": med([r["latcal_ms"] or 0 for r in v]),
                   "disp_raster_p50_ms": med([r["disp_raster_p50_ms"] for r in v]),
                   "refresh_hz": med([r["refresh_hz"] for r in v if r["refresh_hz"]]),
                   "sessions": len(v)} for m, v in sorted(per.items())}
        print(json.dumps(out, indent=1))
        return

    q = "/rest/v1/show_logs?select=*&order=created_at.desc&limit=1"
    if a.session:
        q = f"/rest/v1/show_logs?select=*&session_id=eq.{urllib.parse.quote(a.session)}"
    elif a.latest:
        if a.since:
            q += f"&created_at=gte.{urllib.parse.quote(a.since)}"
        if a.model:
            q += f"&device_model=eq.{urllib.parse.quote(a.model)}"
    else:
        sys.exit("--session or --latest")
    rows = get(q, k)
    if not rows:
        sys.exit("no show log found")
    idx = rows[0]
    lines = []
    for i in range(idx["parts"]):
        name = f"{idx['storage_prefix']}/part_{i:04d}.jsonl.gz"
        lines.append(gzip.decompress(get(f"/storage/v1/object/authenticated/show-logs/{name}", k, raw=True)).decode())
    text = "".join(lines)
    if a.out:
        a.out.write_text(text, encoding="utf-8")
        print(f"{idx['session_id']}: {idx['parts']} parts, {text.count(chr(10))} rows -> {a.out}")
    else:
        sys.stdout.write(text)


if __name__ == "__main__":
    main()

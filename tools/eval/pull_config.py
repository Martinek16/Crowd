"""Snapshot the live DSP config for one app version into tools/eval/config/.

    python tools/eval/pull_config.py 1.0.0+190

Read-only (anon REST, key from dart_defines/prod.json). Reproduces what the phone
merges in visualizer_screen `_fetchAndApplyRemoteConfig`:

    {...dsp_version_config row for the version, ...newest matching dsp_config v2 params}

with the v2 row chosen like `DspConfigV2.selectParams`: active, schema_version <= 1,
min_app_version <= version, rollout bucket (only 100 % rows are taken here — a
partial rollout depends on the device id and is reported instead of guessed) —
or the v2 params alone when they carry `cfg_source_v2_only` = 1 (the single
config table, 2026-09-30). It also reports `old_build_drift`: keys where a build
without that switch would see something else.

Eval runs on the committed snapshot, never on the network, so a score is
reproducible; refresh it deliberately with `make eval-config`.
"""
import json
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
BASE = "https://imnamasuyayjhpnujrdj.supabase.co/rest/v1"


def get(path, key):
    req = urllib.request.Request(f"{BASE}/{path}", headers={"apikey": key, "Authorization": f"Bearer {key}"})
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.load(r)


def semver(v):
    # As DspConfigV2.compareSemver: the build is one more segment (issue-178).
    return [int(x) if x.isdigit() else 0 for x in v.replace("+", ".").split(".")]


def main():
    full = sys.argv[1] if len(sys.argv) > 1 else None
    if not full:
        sys.exit("usage: pull_config.py <app_version>[+build]")
    version = full.split("+")[0]
    key = json.loads((ROOT / "dart_defines/prod.json").read_text())["SUPABASE_KEY"]
    rows = get(f"dsp_version_config?app_version=eq.{version}&select=*", key)
    row = {k: v for k, v in rows[0].items() if v is not None and k not in ("notes", "first_seen_at")} if rows else {}

    v2_rows = sorted(get("dsp_config?select=*", key),
                     key=lambda r: (semver(r.get("min_app_version") or "0"), r["id"]), reverse=True)
    chosen, skipped = None, []
    for r in v2_rows:
        if not r.get("active") or (r.get("schema_version") or 0) > 1:
            continue
        if r.get("min_app_version") and semver(full) < semver(r["min_app_version"]):
            continue
        if (r.get("rollout_pct") or 100) < 100:
            skipped.append(r["id"])
            continue
        chosen = r
        break

    params = chosen["params"] if chosen else {}
    v2_only = float(params.get("cfg_source_v2_only") or 0) >= 0.5
    # As the app merges it (visualizer_screen `_fetchAndApplyRemoteConfig`).
    merged = dict(params) if v2_only else {**row, **params}
    merged.pop("app_version", None)
    # A build that predates `cfg_source_v2_only` still merges the row under the
    # v2 params; the single-table switch is only safe while both give one map.
    old_build = {**row, **params}
    old_build.pop("app_version", None)
    drift = sorted(k for k in set(old_build) | set(merged)
                   if k != "cfg_source_v2_only" and old_build.get(k) != merged.get(k))
    out = {
        "app_version": version,
        "dsp_version_config": row,
        "dsp_config_v2": {"id": chosen["id"], "params": chosen["params"]} if chosen else None,
        "partial_rollouts_skipped": skipped,
        "v2_only": v2_only,
        "old_build_drift": drift,
        "merged": dict(sorted(merged.items())),
    }
    dest = ROOT / "tools/eval/config" / f"{version}.json"
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8")
    print(f"{dest.relative_to(ROOT)}: {len(row)} row keys + v2 id {chosen['id'] if chosen else None} "
          f"-> {len(merged)} keys{' (v2 only)' if v2_only else ''}"
          + (f"; partial rollouts not applied: {skipped}" if skipped else ""))
    if drift:
        print(f"WARNING: builds without the single-table switch see {len(drift)} different keys: {drift[:10]}")


if __name__ == "__main__":
    main()

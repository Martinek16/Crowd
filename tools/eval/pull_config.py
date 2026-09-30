"""Snapshot the live DSP config for one app version into tools/eval/config/.

    python tools/eval/pull_config.py 1.6.7

Read-only (anon REST, key from dart_defines/prod.json). Reproduces what the phone
merges in visualizer_screen `_fetchAndApplyRemoteConfig`:

    {...dsp_version_config row for the version, ...newest matching dsp_config v2 params}

with the v2 row chosen like `DspConfigV2.selectParams`: active, schema_version <= 1,
min_app_version <= version, rollout bucket (only 100 % rows are taken here — a
partial rollout depends on the device id and is reported instead of guessed).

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
    return [int(x) if x.isdigit() else 0 for x in v.split("+")[0].split(".")]


def main():
    version = sys.argv[1] if len(sys.argv) > 1 else None
    if not version:
        sys.exit("usage: pull_config.py <app_version>")
    key = json.loads((ROOT / "dart_defines/prod.json").read_text())["SUPABASE_KEY"]
    rows = get(f"dsp_version_config?app_version=eq.{version}&select=*", key)
    if not rows:
        sys.exit(f"no dsp_version_config row for {version}")
    row = {k: v for k, v in rows[0].items() if v is not None and k not in ("notes", "first_seen_at")}

    v2_rows = sorted(get("dsp_config?select=*", key), key=lambda r: -r["id"])
    chosen, skipped = None, []
    for r in v2_rows:
        if not r.get("active") or (r.get("schema_version") or 0) > 1:
            continue
        if r.get("min_app_version") and semver(version) < semver(r["min_app_version"]):
            continue
        if (r.get("rollout_pct") or 100) < 100:
            skipped.append(r["id"])
            continue
        chosen = r
        break

    merged = {**row, **(chosen["params"] if chosen else {})}
    merged.pop("app_version", None)
    out = {
        "app_version": version,
        "dsp_version_config": row,
        "dsp_config_v2": {"id": chosen["id"], "params": chosen["params"]} if chosen else None,
        "partial_rollouts_skipped": skipped,
        "merged": dict(sorted(merged.items())),
    }
    dest = ROOT / "tools/eval/config" / f"{version}.json"
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8")
    print(f"{dest.relative_to(ROOT)}: {len(row)} row keys + v2 id {chosen['id'] if chosen else None} "
          f"-> {len(merged)} keys" + (f"; partial rollouts not applied: {skipped}" if skipped else ""))


if __name__ == "__main__":
    main()

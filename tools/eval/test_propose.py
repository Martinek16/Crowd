"""propose.py verdict + upload_runs.py field-run inference (issue-94).  python tools/eval/test_propose.py"""
import json
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import propose  # noqa: E402
import upload_runs  # noqa: E402


def doc(total, scores, failed=(), det=True):
    return {"total": total, "deterministic": det, "failed_tracks": list(failed),
            "tracks": {k: {"score": v} for k, v in scores.items()}}


base = doc(80.0, {"a": 80, "b": 80})
# total up, no track down > 2: pass
ok, _ = propose.corpus_verdict(base, doc(80.5, {"a": 79, "b": 82}), 2.0)
assert ok
# total up but one track down 2.5: fail
ok, lines = propose.corpus_verdict(base, doc(81.0, {"a": 77.5, "b": 84.5}), 2.0)
assert not ok and "1 track(s)" in lines[1] and "a -2.5" in lines[1], lines
# exactly -2 is allowed; total equal passes
ok, _ = propose.corpus_verdict(base, doc(80.0, {"a": 78, "b": 82}), 2.0)
assert ok
# total down: fail; new FAIL: fail; non-deterministic: fail
assert not propose.corpus_verdict(base, doc(79.9, {"a": 80, "b": 79.8}), 2.0)[0]
assert not propose.corpus_verdict(base, doc(81, {"a": 81, "b": 81}, failed=["b"]), 2.0)[0]
assert not propose.corpus_verdict(base, doc(81, {"a": 81, "b": 81}, det=False), 2.0)[0]

# phone: only moves the wrong way past the step count
pb = {"t1": {"calm_share": 0.0, "holds_5s": 0, "longest_hold_s": 0, "on_grid": 0.97}}
assert propose.phone_watch(pb, {"t1": {"calm_share": 0.04, "holds_5s": 0, "longest_hold_s": 1.9, "on_grid": 0.95}}) == []
w = propose.phone_watch(pb, {"t1": {"calm_share": 0.2, "holds_5s": 2, "longest_hold_s": 9.0, "on_grid": 0.90}})
assert len(w) == 4, w
assert propose.phone_watch(pb, {"t1": {"calm_share": None, "on_grid": 0.99}}) == []

# field run without meta.json: overlay inferred against the closest base-like run
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    upload_runs.ROOT = root
    for name, cfg in {"base": {"x": 1, "y": 2}, "cfgbase": {"x": 1, "y": 3}, "arm": {"x": 0, "y": 3},
                      "new": {"x": 5, "y": 3}}.items():
        d = root / "eval/field" / name
        d.mkdir(parents=True)
        (d / "job.json").write_text(json.dumps({"config": cfg}))
        (d / "field.json").write_text(json.dumps({"t1": {"calm_share": 0.0}}))
    (root / "eval/field/new/meta.json").write_text(json.dumps({"app_sha": "abc1234", "app_dirty": False,
                                                              "config_file": "c.json", "overlay": {"x": 5}}))
    refs = upload_runs.field_refs()
    assert sorted(refs) == ["base", "cfgbase"], refs
    r = upload_runs.field_row(root / "eval/field/arm/field.json", refs)
    assert r["kind"] == "phone" and r["overlay"] == {"x": 0} and r["base_config"]["group"] == "phone-legacy:cfgbase", r
    assert r["tracks"]["t1"] == {"score": None, "metrics": {"calm_share": 0.0}}
    assert upload_runs.field_row(root / "eval/field/base/field.json", refs)["overlay"] == {}
    r = upload_runs.field_row(root / "eval/field/new/field.json", refs)
    assert r["app_sha"] == "abc1234" and r["overlay"] == {"x": 5} and "group" not in r["base_config"], r
print("ok")

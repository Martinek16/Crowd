# issue-99 — Settings lab that runs by itself

_Renumbered from issue-94 on 2026-12-10 (consolidation). Commits on tools/eval-upload still say issue-94._

## Problem
A config proposal needed hand work: run eval.py, run field_eval.py, find a baseline of the same commit,
upload, then pick A and B in the webapp. Phone-trace replays were never uploaded. Session analysis ran
only when someone opened the Analysis page. A config applied in the field showed up as a bare hash.

## Change
- `tools/eval/propose.py key=value [...] [--name x]`: corpus arm + phone-trace arm, baselines reused
  when a no-overlay run of the same clean commit and config snapshot exists (else run once), all four
  uploaded, verdict printed (corpus gate; phone = flags past PHONE_WATCH, no gate). Exit 1 = gate failed.
  Writes `eval/field/<arm>/meta.json` (commit, overlay) so field runs are grouped by commit.
- `upload_runs.py` uploads `eval/field/*/field.json` as kind=phone; old runs without meta.json get an
  overlay inferred from job.json against the closest base-like run (`base_config.group`).
- Webapp (C:/Crowd/webapp, feat/fleet-analysis): Lab opens on the ranked arms; fleet config filter
  labels itself from dsp_config; Compare defaults to newest config vs the one before; `npm run analyze`
  + `scripts/analyze-task.vbs` for a Windows scheduled task (the webapp is not deployed anywhere).

## Verification
`python tools/eval/test_propose.py`; webapp vitest `evalRank.test.ts`. 41 field runs uploaded.

## Revert
Delete propose.py / test_propose.py and the field part of upload_runs.py;
`delete from eval_runs where kind = 'phone'`.

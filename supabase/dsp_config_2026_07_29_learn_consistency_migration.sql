-- Learner optimises consistency, not a saturated score — 2026-07-29
--
-- DspLearner is wired (main.dart -> BetaTelemetryService.onSessionEnd) and
-- adapts 7 perception-side parameters per device, with an inner band and a
-- regret brake. But its target was:
--     sessionScore = 100 * (1 - 0.6*searching - 0.4*freeze)
-- and in the field searching is 0-3 % and freeze ~0, so it returns 97-100 for
-- EVERY session. A session whose grid sat doubled at 190 BPM the whole time
-- scores the same as one that tracked correctly. The regret brake compares
-- two numbers that never move, so the learner cannot tell whether its own
-- nudge helped or hurt — it has been adapting blind.
--
-- learn_score_v2 keeps the old failure terms and adds the two signals that
-- match what actually matters (owner, 2026-07-29: "the only thing that is
-- really important is that we are CONSISTENT, that it does not create or
-- change something in between"):
--   * tempo stability  — how often the tempo stays put between windows;
--                        186 -> 110 -> 186 flapping is what reads as rushing
--   * beat yield       — beat events per REAL beat; 1.0 is right, below means
--                        missed beats, above means a doubled grid firing
--                        twice. Both directions penalised.
--
-- Scales differ between the two scorers, so the regret brake ignores stored
-- history from the other one rather than reading the switch as a regression.
--
-- A/B expectation: learned overrides start diverging per device in a way that
-- correlates with tempo stability instead of drifting at random. Kill switch:
-- learn_score_v2 = 0.

alter table public.dsp_version_config
  add column if not exists learn_score_v2 double precision;

comment on column public.dsp_version_config.learn_score_v2 is
  'Score the on-device DspLearner optimises. 0 = legacy (searching+freeze only; sits at 97-100 in every field session so the learner adapts blind). 1 = consistency score adding tempo stability and beat-events-per-real-beat. Dart default 0.';

update public.dsp_version_config set learn_score_v2 = 1 where app_version = '1.4.0';

-- AccentProfile: score every candidate cycle against ITS OWN chance level
-- (spec: comparable accent scoring).
--
-- THE DEFECT. AccentProfile scores each candidate cycle by contrast =
-- max(slot) / mean(slot). That number is not comparable between candidates: a
-- longer cycle has more slots, so it has more chances for one of them to come
-- out high, and it wins on material with no pattern at all. Measured, 6000
-- independent patternless trials, share passing the acceptance gate:
--
--     cycle 2   0.2 %       cycle 4   1.5 %
--     cycle 3   0.7 %       cycle 6   3.1 %
--
-- Fourteen times more often for six than for two, on noise. The field verdicts
-- follow that order exactly -- 6 in 133 windows, 4 in 92, 3 in 12, 2 in 8 --
-- which is how the defect was found. The module's answer to "which beat carries
-- the main drum" was therefore mostly noise, and that is why the colour lands on
-- a beat of the bar at chance (25 / 24 / 26 / 25 %).
--
-- THE CORRECTION. The same beats, SHUFFLED, are what chance looks like for this
-- material and this candidate. A candidate passes when its contrast beats every
-- one of the shuffled arrangements, so the chance of passing on patternless
-- material is exactly 1 / (draws + 1) for every candidate, whatever its slot
-- count -- equal by construction rather than by a number chosen to make it so.
-- Nothing is assumed about how the accents are distributed: the null is measured
-- from the material itself, every time, and it is deterministic (seeded from the
-- beat index) so a trace replays identically.
--
-- After the correction, the same 6000 trials: 3.23 / 3.37 / 3.27 / 3.45 %.
--
-- WHY IT IS A SEPARATE KEY. minContrast keeps its key and would change meaning
-- under this scoring, and ap_enabled=1 already means something in the field. The
-- two arms have to stay separable.
--
-- ap_comparable = 1 turns it on. Dart default OFF; NULL leaves it off and the
-- shipped scoring is untouched, bit for bit.

alter table public.dsp_version_config
  add column if not exists ap_comparable double precision;

comment on column public.dsp_version_config.ap_comparable is
  'AccentProfile: judge each candidate cycle against the same beats shuffled, instead of against one fixed contrast threshold shared by candidates that do not face the same odds. Passing on patternless material becomes equally unlikely for every cycle length. Dart default OFF; NULL leaves it off.';

-- No UPDATE. The owner turns it on once a session can confirm it in the field.

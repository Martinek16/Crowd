-- The tempo dwell guard: three legs, each with its own switch (spec 15.38, 15.39).
--
-- Session ecdfe899 (15. 9. 2026, 1.6.2+57): the show ran at 180.8 BPM for 200
-- seconds while the measure answered 130.0 with the best scores of the session,
-- was the tempo source 100 % of the time, and the fused candidate dbpm read
-- 129.7. dwl_hold was 500-501 frames per 10 s window -- a 100 % hold -- and
-- dwl_commit did not fire until t = 130 s. The session's own median tempo was
-- 128.0, so 130 was right from the tenth second.
--
-- Three independent faults produced that. Each ships OFF, so the field arm is
-- byte-identical to today until a column is set.
--
-- tdw_alias_tol     (default 0.08 = today) the alias bands of 2/3 and 3/4
--                   overlap at any tolerance above 5.88 %, so a ratio in
--                   [0.690, 0.720] was two aliases at once. Below the bound
--                   every ratio has at most one target. Clamped to [0, 0.08] so
--                   the revert is reachable from here.
-- tdw_earned_only   (default 0 = today) the first candidate of a session is
--                   written in with no evidence at all, and from the next frame
--                   the true tempo has to beat a 6 s alias dwell protecting a
--                   value that proved nothing. 1 = the long dwell is granted
--                   only to a committed value that itself went through a dwell.
-- tdw_accumulate    (default 0 = today) the old rule needs an unbroken 6 s
--                   inside 8 % of one pending value; the measure's answer
--                   wobbles, so the timer restarted and the window never closed
--                   once in 200 seconds. 1 = the candidates of the window are
--                   kept and read as a MEDIAN.
--
-- tdw_release_ms    (default 0 = off) NOTHING ever re-checked the committed
--                   value. A, B and C are all about how a CHALLENGER wins; none
--                   asks whether the value being defended still has anybody
--                   behind it. Measured over nine sessions, counting a window as
--                   HELD when dwl_hold >= 400 of ~500 frames and SUPPORTED when
--                   the measure, the Dart IOI detector or the native bank sits
--                   within 8 % of the output:
--
--                     c00fd771   132 held    5 supported   1000 s unsupported
--                     b1bb3680   109 held   15 supported    500 s
--                     f7101a34    68 held   28 supported    290 s
--                     016c5088    31 held    0 supported    210 s
--                     59518c62    89 held   21 supported    140 s
--                     ecdfe899    55 held   23 supported     50 s
--                     274d1f9e    30 held   30 supported      0 s
--
--                   c00fd771 ran at 208.1 BPM, frozen to the decimal, for 991
--                   seconds, while the Dart detector said 106-133, the native
--                   bank 156.5 and the measure 72-164. At 208 a beat is 288 ms,
--                   under the 334 ms floor, so half the swaps were discarded
--                   too. 274d1f9e is the control: 30 held, all 30 supported.
--                   Ms with no source behind the committed value before the
--                   guard stops defending it; clamped to [5000, 120000] when on.
--
-- Ablation, across the wobble rate (which is NOT in the telemetry, so it is run
-- as a free parameter rather than invented): seconds to the first commit within
-- 5 % of the true tempo.
--
--   each cell: seconds to the first commit / share of the run whose OUTPUT is
--   on the true tempo -- the second one because leg D does not commit, it
--   RELEASES, so a commit counter cannot see it at all.
--
--   wobble    today     A only    B only    C only    A+B+C   D only  A+B+C+D
--   0.5-2 s    -/0%      -/0%      -/0%   6.0/95%  2.5/97%    -/88%  2.5/97%
--   3-5 s      -/0%   2.5/98%   2.5/98%   6.0/96%  2.5/98%    -/89%  2.5/98%
--   8 s+    6.0/97%   2.5/98%   2.5/98%   6.0/97%  2.5/98%  6.0/97%  2.5/98%
--
-- A and B are indistinguishable from each other in every cell; C is the only leg
-- robust to the unknown; D alone recovers but less cleanly, because it releases
-- and re-bootstraps rather than committing.
--
-- The shape that holds for MINUTES -- a challenger that cannot win and no source
-- backing the committed value -- is escaped by D and by NOTHING ELSE:
--
--   today never | A never | B never | C never | A+B+C never | D 20 s | all 20 s
--
-- Acceptance (the 56e1b34a shape -- that session predates telemetry retention
-- and cannot be replayed): a persistent 1.46x alias against an EARNED commit is
-- held 6.01 s in all five arms. Equality is the pass; the fix must not let an
-- alias through faster than today.

alter table public.dsp_version_config
  add column if not exists tdw_alias_tol    double precision,
  add column if not exists tdw_earned_only  double precision,
  add column if not exists tdw_accumulate   double precision,
  add column if not exists tdw_release_ms   double precision;

comment on column public.dsp_version_config.tdw_alias_tol is
  'Tempo dwell: relative tolerance for the metrical-alias test. Above 5.88 % the bands of 2/3 and 3/4 overlap and a ratio can be two aliases at once. Dart default 0.08 (the shipped value); clamped [0, 0.08].';
comment on column public.dsp_version_config.tdw_earned_only is
  'Tempo dwell: 1 = the long alias dwell is granted only to a committed value that itself went through a dwell, so the bootstrap commit cannot protect itself. Dart default OFF.';
comment on column public.dsp_version_config.tdw_accumulate is
  'Tempo dwell: 1 = the dwell is decided on the MEDIAN of the candidates collected over the window instead of an unbroken run, so one outlier costs one sample instead of the whole window. Dart default OFF.';

comment on column public.dsp_version_config.tdw_release_ms is
  'Tempo dwell: ms the committed tempo may go with NO independent source within 8 % of it before the guard stops defending it and lets the next frame bootstrap. Reads the measure, the Dart IOI detector and the native bank, so one aliasing source cannot trigger it. 0 = off; clamped [5000, 120000] when on.';

-- No UPDATE. The owner switches them on, one leg at a time, so the field can say
-- which one moved what.

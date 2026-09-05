-- Make the forced ('ucm') tag mean what its name says, so se_ucm_pulse_only
-- stops being a no-op.
--
-- The chain tags an on-grid FIRE forced when `tier != BeatChainDecision.fire`.
-- But confidenceTier returns FIRE whenever `gridTrust >= 0.50`, and a locked
-- flywheel holds gridTrust high straight through a passage that has no beats in
-- it. This is the identical defect the weak-drought refresh was rewritten to
-- avoid in 2026-07-07 ("grid trust is exactly the signal that stays high through
-- a beat-less passage, so it must NOT feed the drought clock") — the forced tag
-- was left on the old basis.
--
-- Consequence: `forced` is almost never true, so ucmDemotesToPulse never
-- demotes, and se_ucm_pulse_only = 1 has been live fleet-side doing nothing.
-- Measured in session 6199343d (1.4.7, 132 BPM, 2026-08-15): the 10 s window at
-- t = 60 s logged 5 live onsets ('beats') against 20 colour swaps across 22 beat
-- intervals, and tagged none of them forced. Owner report the same morning: "it
-- worked well while the beat was clear, then it calms down and it just keeps
-- going on its own, not listening".
--
-- _lastStrongMs in the chain already carries the right signal (strong live
-- clarity, or an onset landing on the grid), so the fix is to age the tag
-- against it. Recency rather than same-frame: an onset can be detected a frame
-- or two either side of the fire, and demanding simultaneity would demote
-- essentially every fire.
--
-- Dart default 0 = legacy (the dead tier test), clamp 0-4.
--
-- NULL leaves the Dart default untouched, so other versions are unaffected.

alter table public.dsp_version_config
  add column if not exists se_forced_grace_beats double precision;

comment on column public.dsp_version_config.se_forced_grace_beats is
  'Unified beat chain: beat intervals without live evidence after which an on-grid FIRE is tagged forced. Dart default 0 = legacy tier test, which gridTrust keeps permanently false. Higher = more tolerant. Feeds se_ucm_pulse_only, so raising it above 0 is what actually turns the colour hold on.';

-- B arm for 1.4.7: 1.5 beats.
-- Below 1.0 a single missed onset in otherwise healthy music would demote, which
-- is the "skips beats" complaint we just spent two rounds closing. At 1.5 the
-- colour holds only once live evidence has been gone for more than a beat and a
-- half, and se_ucm_max_hold_fires (6) still forces a swap after ~6 beats, so the
-- palette cannot freeze and the 7 s watchdog stays untouched.
update public.dsp_version_config set se_forced_grace_beats = 1.5 where app_version = '1.4.7';

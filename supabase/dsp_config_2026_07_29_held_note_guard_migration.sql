-- Held-note guard ("trumpet case") — 2026-07-29
--
-- Owner report: someone plays a trumpet holding a long tone, and mid-tone —
-- same note throughout — the colour changes anyway. In that case it should
-- not change at all.
--
-- The chain already had a "sustained-weak suspension" written for exactly
-- this case, and it never engaged. Its drought clock was refreshed by
--     liveStrong = clarity >= fireClarity
-- and clarity is loudness x tempo-confidence. A long held note is LOUD, and
-- the flywheel keeps coasting so the tempo stays confident — clarity stays
-- high, refreshes the clock every frame, the drought never arms, and the
-- chain fires on-grid straight through the note.
--
-- The 2026-07-07 redesign had already removed gridTrust from that clock for
-- precisely this reason ("grid trust is exactly the signal that stays high
-- through a beat-less passage"). It fixed one leak and left the identical one
-- in clarity.
--
-- Loudness is not evidence of a BEAT. Only an onset is. se_sustained_grace
-- says: once no onset at all has been seen for this many beat intervals,
-- loudness alone may no longer keep the clock alive. A real on-grid onset
-- still revives it instantly, so quiet-but-real music is untouched (proven in
-- test/audio/sustained_tone_test.dart: clarity 0.1 with onsets still fires
-- every beat).
--
-- se_wd_respect_hold closes the second half. While the chain holds ON PURPOSE
-- the never-freeze watchdog would still fire a rescue swap after
-- se_watchdog_max_hold_ms (4500) — which IS the mid-tone colour change the
-- owner saw. The watchdog exists for when something is broken, not when the
-- DSP is correctly holding, so a deliberate hold now exempts it. Startup
-- (no swap yet) is never exempt.
--
-- A/B expectation: swaps during sustained instrumental/vocal passages drop to
-- zero; swaps per real beat during normal music unchanged. Kill switches:
-- se_sustained_grace = 0, se_wd_respect_hold = 0.

alter table public.dsp_version_config
  add column if not exists se_sustained_grace  double precision,
  add column if not exists se_wd_respect_hold  double precision;

comment on column public.dsp_version_config.se_sustained_grace is
  'Beat intervals of ZERO onset activity after which loudness alone stops counting as live beat evidence (held-note guard). Dart default 0 = off, clamp [0, 32].';
comment on column public.dsp_version_config.se_wd_respect_hold is
  'Let a deliberate chain hold (weak drought) suppress the never-freeze watchdog rescue, so a held note is not interrupted by a forced swap. Dart default 0 = off.';

update public.dsp_version_config set
    se_sustained_grace = 4,
    se_wd_respect_hold = 1
  where app_version = '1.4.0';

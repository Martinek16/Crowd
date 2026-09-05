-- se_color_anchor_downbeat — 2026-08-03
--
-- Cadence regularity fix. The unified chain FIREs on ~60 % of beats under the
-- evidence-first rule, and the colour swaps on every FIRE, so the palette
-- rides whichever beats happened to have onset evidence — random 1-or-2-beat
-- gaps. Measured on session 295ada5b (1.4.4, basic, 107 BPM): cov_reg 0.49,
-- gaps split 1845 one-beat / 1788 two-beat. That is the "not consistent" look,
-- distinct from the swap OFFSET (off_mean −7 ms, already good).
--
-- When on AND the grid is locked, the colour swaps on a downbeat-anchored grid
-- at a minimum stride of 2 (every other beat), snapped to a bar divisor so the
-- pattern is a regular subdivision. Evidence-first is preserved — only fired
-- beats swap, we pick a regular in-bar subset. A liveness rescue (2× stride)
-- plus the 7 s watchdog keep NEVER-FREEZE. Unlocked / unknown bar position
-- reverts to the plain fire-count stride, so a shaky bar never drives cadence.
--
-- The Dart flag exists (`_colorAnchorDownbeat`, default false) and the pure
-- decision (`anchoredStrideAllows`) is unit-tested; this adds the COLUMN so the
-- lever can be pulled from the fleet config. Added dark (0) for 1.4.4; flip to
-- 1 as the B arm. NEEDS A NEW APK — new Dart code reads the key.
--
-- A/B expectation (basic effect, locked passages): swap `cov_reg` up toward
-- ~0.9 (regular gaps), swaps/min DOWN ~⅓ at mid tempo (every-other-beat vs the
-- current ~1.5-beat average). `off_mean`/`sphase`/lock must NOT move — this
-- selects WHICH fired beats swap, not their timing. If swaps/min collapses or
-- freeze rises, the bar phase is unreliable on this material and the anchor is
-- landing wrong — kill it.
-- Revert: update public.dsp_version_config set se_color_anchor_downbeat = 0
--           where app_version = '1.4.4';

alter table public.dsp_version_config
  add column if not exists se_color_anchor_downbeat double precision;

comment on column public.dsp_version_config.se_color_anchor_downbeat is
  '1 = colour swaps on a downbeat-anchored grid (min every-other-beat) when locked; 0/null = swap on every FIRE (fire-count stride).';

update public.dsp_version_config
  set se_color_anchor_downbeat = 0
  where app_version = '1.4.4' and se_color_anchor_downbeat is null;

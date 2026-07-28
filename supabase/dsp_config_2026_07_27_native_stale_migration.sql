-- Native tempo staleness (Phase 6) — 2026-07-27
--
-- Limbo class (sessions 0c7c3266 / 11f52ea2 / 2b2e5d2f): 68 % of bpm jumps
-- are 3:2/4:3 aliases at native raw conf ~0.13 — permanently below the
-- Kotlin re-blend gate (0.3), so a wrong native tempo is NEVER revalidated
-- yet keeps being reported with steady confidence. The Dart arbiter had to
-- infer staleness from conf/BPM movement (limbo-escape patches, kept).
--
-- native_stale_enabled (Kotlin + Swift, via pushNativeConfig):
--   * nativeTempoConf decays ~0.98/s while the resonator winner has not
--     been re-blended/re-anchored for > 8 s,
--   * a nativeTempoStale bit is emitted in the feature map; the Dart
--     arbiter uses it as ground truth instead of its local heuristic
--     (fallback stays for old builds — unit tests in
--     test/audio/native_stale_test.dart).
-- native_reblend_conf: the re-blend gate itself, default STAYS 0.3 —
--   change only via remote config.
-- A/B expectation: bpm_jumps/min in limbo-class sessions ↓, src flapping ↓.

alter table public.dsp_version_config
  add column if not exists native_stale_enabled double precision,
  add column if not exists native_reblend_conf  double precision;

comment on column public.dsp_version_config.native_stale_enabled is
  'Enable native tempo staleness: conf decay ~0.98/s while stale (>8 s no re-blend) + nativeTempoStale bit in the feature map (>=0.5 = on). Dart/Kotlin/Swift default OFF.';
comment on column public.dsp_version_config.native_reblend_conf is
  'Resonator conf gate above which the winner re-blends into nativeTempoBpm. Default 0.30 (historical value), clamp [0.05, 0.60].';

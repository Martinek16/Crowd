-- 2026-09-12 — plan step 1-3: onset-domain flag + the three cadence levers.
--
-- 1. New dark-launch column `se_onset_domain_fix`.
--
--    `ColorMetronome.onTick(onsetConfirmed:)` used to be fed
--    `gatedOnset >= onsetThreshold`. The threshold is a running median of
--    `nativeOsf * gatingMask` (BeatDetector._updateAdaptiveThreshold), while
--    `gatedOnset` is AutoGain-normalized `features.onset` times the same mask —
--    a different signal on a different scale. On every device that reports
--    native OSF (all of them) the test therefore compared two unrelated
--    numbers, and `cm_weak_osf_knee` rides on that test.
--    1 = compare in the OSF domain the threshold actually lives in.
--    NULL/0 = the legacy comparison, bit-exact.
--
-- 2. Three levers turned on for 1.4.9 (per-lever revert lines at the bottom):
--
--    native_superflux_enabled = 1
--      SuperFlux max-filter (radius 2) on the previous OSF frame. Vibrato and
--      pitch slides on a HELD note (trumpet, organ, pad) shift energy one bin
--      over and read as new onsets without it; at 48 kHz / 512-pt FFT one bin
--      is 93.75 Hz, so even a semitone of vibrato is enough. Shipped in the
--      plugin since v1.2.3 but never enabled.
--      Expect: fewer onsets on sustained material -> avg_thresh falls,
--      good_ratio rises, swaps/beat falls. Drum material must not move.
--
--    cm_target_ms = 900
--      ColorMetronome.targetStride() — constant PERCEIVED colour rate. The eye
--      judges a light show in seconds, not in beats: the stride is chosen so a
--      colour lasts ~900 ms and is then snapped to a whole number of beats
--      (clamp 1-4), which keeps the change ON the tempo instead of drifting
--      through it. 1.4.9 measured 2.37 visual events/s (one every 0.42 s).
--      Expect: swaps/s converges toward ~1.1/s; stride 1 below ~100 BPM,
--      2 around 120-160, 3 above ~180.
--
--    se_grid_commit = 1
--      While locked, park every ColorMetronome swap and commit it on the next
--      grid edge instead of on the chain's lead-shifted `due`. Sessions
--      3dfdf2f2 / 7df10429 committed 97 % of colours on the `cm` path, where
--      the mid-beat guard never triggered (blocks.pg = 0) while 27 % of swaps
--      sat in the middle half of the beat and 44 % landed >60 ms late.
--      Expect: sphase histogram narrows, blocks.gc > 0, path `cg` appears.
--
-- 3. A 1.5.0 row is seeded as a copy of 1.4.9.
--    `fetchDspVersionConfig` returns NULL when no row matches the APK's
--    reported version, and NULL means the session runs on Dart defaults with
--    ZERO remote config — i.e. a version bump silently reverts every tuned
--    value (se_phase_guard_enabled, cm_weak_osf_knee, se_watchdog_max_hold_ms,
--    se_color_anchor_downbeat ...). Seeding the row ahead of the bump is what
--    stops that.

ALTER TABLE dsp_version_config
  ADD COLUMN IF NOT EXISTS se_onset_domain_fix double precision;

COMMENT ON COLUMN dsp_version_config.se_onset_domain_fix IS
  'se_onset_domain_fix: 1 = ColorMetronome onsetConfirmed compares gatedOsf '
  '(native OSF domain, same domain as onsetThreshold) instead of gatedOnset '
  '(AutoGain domain). NULL/0 = legacy mismatched comparison. Dark launch OFF.';

-- Seed 1.5.0 from 1.4.9. Copied through a temp table so the statement stays
-- column-agnostic: an explicit column list would break the next time a lever
-- column is added, which is exactly how rows drift apart.
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM dsp_version_config WHERE app_version = '1.5.0')
  THEN
    CREATE TEMP TABLE _seed_150 ON COMMIT DROP AS
      SELECT * FROM dsp_version_config WHERE app_version = '1.4.9' LIMIT 1;
    UPDATE _seed_150
      SET app_version   = '1.5.0',
          first_seen_at = now(),
          notes         = 'seeded from 1.4.9 on 2026-09-12 so a version bump '
                          'does not strand the build on Dart defaults';
    INSERT INTO dsp_version_config SELECT * FROM _seed_150;
  END IF;
END $$;

UPDATE dsp_version_config
SET native_superflux_enabled = 1,
    cm_target_ms             = 900,
    se_grid_commit           = 1,
    notes = 'superflux ON (held-note false onsets) + cm_target_ms 900 '
            '(constant perceived colour rate) + se_grid_commit (colour lands '
            'on the grid edge). se_onset_domain_fix stays dark. 2026-09-12'
WHERE app_version IN ('1.4.9', '1.5.0');

-- REVERT (per lever, independent):
--   UPDATE dsp_version_config SET native_superflux_enabled = 0    WHERE app_version IN ('1.4.9','1.5.0');
--   UPDATE dsp_version_config SET cm_target_ms             = NULL WHERE app_version IN ('1.4.9','1.5.0');
--   UPDATE dsp_version_config SET se_grid_commit           = NULL WHERE app_version IN ('1.4.9','1.5.0');
--   UPDATE dsp_version_config SET se_onset_domain_fix      = NULL WHERE app_version IN ('1.4.9','1.5.0');

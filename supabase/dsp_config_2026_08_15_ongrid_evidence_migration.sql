-- Off-grid notes are not evidence of a beat — 2026-08-15
--
-- Owner report: "je beat in sustavi in on se kar spreminja" — the colour moves
-- while nothing beat-like is happening, and sometimes ahead of the beat. The
-- intent has always been that everything runs on LIVE evidence; confidence is
-- only there to help hit more of the real beats.
--
-- Measured in session fa406dd7 (1.4.7, ~149 BPM, 12 min): 20–25 colour swaps
-- per 10 s window against 5–15 gated live beats in a window that holds ~24.8
-- grid beats — and `ucm` = 0 in all 71 windows, i.e. se_ucm_pulse_only has been
-- enabled fleet-side while demoting nothing at all.
--
-- Root cause: UnifiedBeatChain ages its evidence clock (_lastOnsetMs) against
-- ANY onset. Dense material — a piano running sixteenths, a chord retriggering
-- — puts an onset in nearly every frame, so the held-note guard never arms,
-- clarity alone keeps _lastStrongMs fresh, weakDrought never engages and no
-- fire is ever tagged `forced`. Same class of leak as gridTrust (2026-07-07),
-- clarity (2026-07-29) and a.isBeat (2026-08-15), one layer further in.
--
-- se_ongrid_evidence refreshes the clock only from onsets landing inside
-- se_onset_refresh_frac (0.2 beat) of the scheduled grid beat. Off-grid notes
-- no longer count, so `forced` becomes real and the already-enabled
-- se_ucm_pulse_only holds the colour while brightness still pulses.
--
-- Never-freeze is preserved: se_ucm_max_hold_fires (Dart default 6) forces a
-- swap after 6 held fires and the 7 s watchdog is untouched.
--
-- Measured in test/audio/unified_beat_chain_test.dart, 40 s at 120 BPM with
-- onsets on the sixteenths between the beats and clarity 0.9:
--   legacy   > 20 fires, 0 forced, drought asleep
--   flag on  < 12 fires, drought engaged; on-grid onsets unchanged (0 forced)
--
-- A/B expectation: `ucm` and blocks.up become > 0 for the first time, `uc` per
-- 10 s window falls toward the live `beats` count, wkd rises during beat-less
-- passages, bpm/lock telemetry unchanged.
-- Kill switch: se_ongrid_evidence = 0. Widen se_onset_refresh_frac if real
-- on-beat onsets are being rejected (goff_sd is the tell).

alter table public.dsp_version_config
  add column if not exists se_ongrid_evidence double precision;

comment on column public.dsp_version_config.se_ongrid_evidence is
  'Only onsets within se_onset_refresh_frac of the grid beat count as live beat evidence. Dart default 0 = legacy (any onset).';

-- Dart default is 0 (legacy); 1.4.7 runs the B arm from the next build.
update public.dsp_version_config set
    se_ongrid_evidence = 1
  where app_version = '1.4.7';

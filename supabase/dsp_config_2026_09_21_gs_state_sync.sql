-- Group mode: carry the host's beat-clock state to clients (kill switch).
--
-- THE DEFECT. A client has no microphone of its own; its AnalyzedAudio is
-- rebuilt from the host's syncTick payload in _parseSyncPayload. That rebuild
-- never set beatClockState, so the field fell back to the AnalyzedAudio
-- constructor default, BeatConfidence.searching -- permanently, on every guest,
-- however cleanly the host was locked.
--
-- Three effects gate on exactly that field:
--
--   FlashEffect     trusted = state != searching. A guest was therefore always
--                   untrusted, so it took the 1500 ms keep-alive path instead
--                   of the every-2-beats concert cadence. Host and guest
--                   blinked at different rates, on different phases, in the
--                   same room.
--   BarsEffect      the bar-grid anchor requires state != searching, so a
--                   guest's colour tide never locked to the grid at all and
--                   free-ran on its own start time.
--   PulseEffectV2   the downbeat accent ring requires state != searching, so a
--                   guest never showed one.
--
-- THE CORRECTION. Bits 2..3 of the existing flags byte (74) of the sync payload
-- were free. The host writes the state there; the client decodes it.
--
-- Encoding is offset by one on purpose. BeatConfidence.locked is enum index 0,
-- so writing the raw index would make an OLD host -- which leaves those bits
-- clear -- decode as `locked` on a NEW client, i.e. trusting a state that was
-- never sent. Wire 0 therefore means "not carried" and decodes to `searching`,
-- which is precisely what every build before 1.6.4 did. Old clients mask only
-- 0x01 / 0x02 and ignore the new bits, so a new host stays wire-compatible with
-- them and the version byte does not move.
--
-- WHY THE DART DEFAULT IS ON. This is a bug fix, not a feature: shipping it OFF
-- would ship the bug. The column exists so the fleet can revert without an APK
-- -- gs_state_sync = 0 makes the host write wire 0, which every client decodes
-- as searching, bit-exact with the old behaviour. NULL keeps it ON.
--
-- A/B EXPECTATION. Client sessions only. swap_count for eff='flash' should stop
-- sitting at the 1500 ms keep-alive rate and track the host's beat cadence;
-- eff='flow' clients should start reporting a locked grid. Host sessions must
-- not move at all.

alter table public.dsp_version_config
  add column if not exists gs_state_sync double precision;

comment on column public.dsp_version_config.gs_state_sync is
  'Group mode: host carries beatClockState in bits 2..3 of the sync payload flags byte, so a client stops defaulting to `searching` and its Flash / Flow / Pulse effects run the same trusted path as the host. Dart default ON (this is a bug fix); set 0 to revert to the pre-1.6.4 wire without an APK. NULL leaves it ON.';

-- No UPDATE. NULL already means ON.

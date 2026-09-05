-- Warm-up hold + settle window retired — 2026-07-31
--
-- Both were added on 07-30/31 to answer the field report "at the start it just
-- changes shades before it starts working". Both made things worse. Already
-- applied to prod as immediate mitigation; this file is the record of why.
--
-- se_warmup_hold_color — held the palette until the beat clock first locked.
--   The lock fires ~2 s into a session, while the tempo estimate is still
--   wrong: session 73fa85dd locked on 183.7 BPM at ~2 s and the true 129.7 only
--   arrived at 9.5 s. So the hold released at precisely the wrong moment. It was
--   not too short or too long — it was watching the wrong signal.
--
-- se_warmup_settle_ms / se_warmup_stride — thinned the colour to one change per
--   4 fires for the first 20 s. At 130 BPM that is ~1.9 s between colours, which
--   the user reported as "it stands still, then changes every couple of seconds".
--   It behaved exactly as designed; the design was wrong.
--
-- THE REPLACEMENT WAS SIMULATED AND REJECTED BEFORE BEING WRITTEN.
-- The candidate: hold until the Dart IOI estimator and the grid agree for N
-- seconds ("locked is not settled"). Simulated against six field sessions using
-- bpm / dart_bpm straight out of beta_dsp_log:
--
--   session    agreement gate            + reject-when-railed
--   73fa85dd   14.0 s  safety valve      14.0 s  safety valve
--   e02aa44e    6.0 s  "agreed" @192.0   14.0 s  safety valve
--   5ab6f403    6.0 s  "agreed" @192.0   14.0 s  safety valve
--   bbe6a74b   14.0 s  safety valve      14.0 s  safety valve
--   ec89809d    6.0 s  "agreed" @192.0   14.0 s  safety valve
--   51db82d0   14.0 s  safety valve      14.0 s  safety valve
--
-- Without a rail guard it "settles" at 6 s because both estimators sit at
-- 192.0 — which is the clamp, not a tempo. Agreement on a wrong number is not
-- evidence; this is the same trap documented on 07-30 ("a value equal to the
-- clamp is not an estimate") wearing a new costume. With a rail guard, genuine
-- agreement never arrives inside the window and every session falls through to
-- the safety valve, making the module an elaborate way to write
-- `if (elapsed > 12 s)` — and a fixed dead delay is the one outcome the user
-- explicitly rejected.
--
-- Conclusion: the warm-up hold has no correct release signal in the data we
-- have. Rather than ship a weaker version, both mechanisms are removed and the
-- session start returns to its pre-07-30 behaviour, which the user described as
-- "everything worked fairly well". The first ~10 s may still track the wrong
-- tempo; that is accepted explicitly ("since we don't have enough data at the
-- start it will probably be a bit odd, just make it work as well as it can").
-- A dead screen is worse than an imperfect one.
--
-- Code for both mechanisms has been deleted, so these columns are now inert.
-- They are left in place rather than dropped: dropping a column breaks older
-- installs that still SELECT it.
--
-- Revert: not advised. se_warmup_hold_color = 1 would do nothing until a
-- release signal exists, and the code that read it is gone.

update public.dsp_version_config
  set se_warmup_hold_color = 0,
      se_warmup_settle_ms = 0,
      se_warmup_stride = null
  where app_version = '1.4.3';

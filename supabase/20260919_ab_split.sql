-- 2026-09-19 — `ab_split`: the arm is chosen on the device, not by a flip.
--
-- The 2026-09-18 evening lost four blocks because the planned A,B,B,A sequence
-- depended on a database write between blocks, triggered by a message, while
-- the owner was playing music. The write never happened and six sessions ran
-- one arm with an identical config fingerprint — nothing in the telemetry could
-- have said the design had not occurred.
--
-- With this column set to 1, the app picks its own arm from the block index it
-- already keeps (`AbSplit`, logged as `abn`), pattern A,B,B,A. Nothing is
-- written to this table during an evening and nobody has to signal anything.
--
-- The arms are ABSOLUTE: A is the guard on (1), B is the guard off (0). They
-- are not derived from this row — an arm defined as "the inverse of whatever
-- the row says" would mean different things in different weeks and the data
-- would stop pooling across evenings.
--
-- The row keeps its authority through a refusal instead: when `ab_split` is 1
-- and `se_phase_guard_enabled` is NOT the A value, the split does NOT run. The
-- session uses the row's value and logs `abx = 2`. The pattern assumes A is the
-- current production default; once production has moved, an evening run against
-- it is measuring something other than what it claims.
--
-- Dark launch: NULL / 0 = off, which is the Dart default too. Nothing changes
-- until a row sets it to 1.
alter table dsp_version_config
  add column if not exists ab_split double precision;

comment on column dsp_version_config.ab_split is
  'A/B block split. 0/NULL = off. 1 = the device picks its arm from the block '
  'index (abn) with pattern A,B,B,A; A = se_phase_guard_enabled 1, B = 0. '
  'Refused (abx=2) when se_phase_guard_enabled is not 1.';

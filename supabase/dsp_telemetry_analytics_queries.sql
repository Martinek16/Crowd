-- Example analytics for Crowd beta_dsp_log (column-oriented arrays).
-- Adjust session_id / time filters as needed.

-- 1) Session summary: mean freeze vs mean break section (vocal / quiet passages)
SELECT
  session_id,
  AVG(f) AS avg_freeze_pct,
  AVG(b) AS avg_break_pct,
  AVG(s) AS avg_searching_pct,
  AVG(l) AS avg_locked_pct
FROM beta_dsp_log d,
  LATERAL (
    SELECT
      i,
      (freeze_pct[i])::float   AS f,
      (break_pct[i])::float    AS b,
      (searching_pct[i])::float AS s,
      (locked_pct[i])::float   AS l
    FROM generate_subscripts(d.freeze_pct, 1) AS i
  ) sub
GROUP BY session_id;

-- 2) Windows where freeze is high AND break is high (expected after DSP fixes)
SELECT
  d.session_id,
  sub.t_s,
  sub.freeze_pct,
  sub.break_pct,
  sub.searching_pct
FROM beta_dsp_log d,
  LATERAL (
    SELECT
      (d.t_s[i])::int           AS t_s,
      (d.freeze_pct[i])::float AS freeze_pct,
      (d.break_pct[i])::float  AS break_pct,
      (d.searching_pct[i])::float AS searching_pct
    FROM generate_subscripts(d.freeze_pct, 1) AS i
    WHERE (d.freeze_pct[i])::float > 0.15
      AND (d.break_pct[i])::float > 0.25
  ) sub;

-- 3) When mbg_side_rejects column exists on beta_dsp_log, compare to swap_count:
--    AVG(mbg_side_rejects[i]::float / NULLIF(swap_count[i]::float, 0)) per session.

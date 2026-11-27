# 07 — Web Platform (`C:\Crowd\webapp`) & Session Observability Audit

## 1. Mobile Session Recording & Telemetry Producers

| Producer | Storage Target | Clock Domain | Sampling / Caps | Notes |
|---|---|---|---|---|
| `SessionEventLogger` (`2,554 L`) | `app_sessions.events` (JSONB) | Wall-clock `DateTime.now()` | Max 5,000; `capEvents` downsamples to 1,200 (first 200 + last 1,000 + 18 protected) | Refuses to log if `GIT_SHA` absent (`:563-571`). Records 34 event types. |
| `BetaTelemetryService` (`1,399 L`) | `beta_dsp_log` + `beta_beat_events` | Wall-clock `DateTime.now()` | 2-s snapshots (max 5,400 ≈ 3 h); per-beat max 7,200; power/thermal every 15 s | Tier 1 heavy upload triggers on anomaly OR `_sampled` (default **`_samplePct = 100`**) OR `_optIn`. |
| `SessionReport` v3 (`1,219 L`) | `app_sessions.report` (JSONB) | Derived (`i*2s` / event `t/1000`) | End-of-session + partial heartbeat | Computes `score`, `findings`, 5 Slovenian `checks`, `config_warnings`, `app_health` (`cold_start_ms`, `ui_p95_ms`, `probes`). |
| `ShowLog` (`124+134 L`) | `show-logs` Storage (`*.jsonl.gz`) + `show_logs` table | **Audio frame timestamp** (`tMs - _t0`) | Lossless, uncapped (`showlog_enabled=0` default) | Logs `swap:*`, `beat`, `gbeat`, `pulse`, `tick` (10 Hz + `pk` RMS), `cfg`, `calm*`, `dyn`. |
| `DisplayLatencyMeter` (`63 L`) | `show_logs` columns + `end` row | `FrameTiming` (µs) | Aggregate `p50`/`p95` + `refresh_hz` | Active only when `showlog_enabled=1`. |
| `SyncTelemetry` (`382 L`) | `app_sessions.events` (`sync_sum` v2) | Wall-clock + `hostMs` | Gated by `sync_tel_enabled=0`; max 4,000 beats, 60,000 rx gaps | Delta-coded host beats, `tx`/`rx.{nm,nd,udp}` stats, optional audible `BeatClickPlayer`. |
| `SupabaseOutbox` (`298 L`) | Disk JSON queue → Supabase | UTC ISO-8601 | Max 200 files, monotonic `seq` preserves FK order | `outbox_keep_local=1` redirects to Android external files for ADB pull (`usb_sync.py`). |
| `Analytics` (`340 L`) | PostHog EU (`eu.i.posthog.com`) | SDK clock | 27 event methods (6 dead); `beat_detected` throttled 30 s | Shares `session_id` UUID with `app_sessions`. |

---

## 2. Five-Stage Session Reconstruction Audit

**Goal:** Trace a single group light event end-to-end across Host Intent → Host TX → Client RX → Client Processed → Client Rendered.

| Stage | Currently Recorded? | Exact Evidence & Gap |
|---|---|---|
| **1. Host Intent** (audio/grid decision) | **Yes** | `logGridSwap` (`visualizer_screen.dart:4120`), `ShowLog.swap` (`:4584`), `sync_sum.b0/bd` (`:3980`). |
| **2. Host TX** (wire send) | **Aggregate only** | `sync_sum.tx` counts packets per channel (`nm`/`nd`/`udp`). **No per-packet host TX timestamp** is logged; only `hostTimeMs` on the wire. |
| **3. Client RX** (socket / HAL receipt) | **Aggregate only** | `BinaryPacket.receivedAtMs` captures socket/native receipt (only when `net_low_latency_enabled=1`), feeding `SyncRxStats` percentiles—**not logged per-swap/per-event**. |
| **4. Client Processed** (scheduler/screen decision) | **Partial** | `grid_swap` logs `(localMs, hostMs, ep, si)` (`:4021`), and `ShowLog` logs `swap:host`, **but** fallback follower swaps (`!_gridActive`) carry no sequence/packet correlation ID. |
| **5. Client Rendered** (GPU raster / panel) | **Aggregate only (with `showlog_enabled=1`)** | `DisplayLatencyMeter` logs session-wide `disp_raster_p50/p95_ms`, **not** per-swap raster timestamps correlated to `(ep, si)`. Physical panel response time is unmeasured. |

**Additional Reconstruction Blockers (Facts):**
1. **No `group_session_id` / `host_session_id`:** Every phone generates its own `session_id`. Cross-device linking relies solely on `event_code` + overlapping `started_at` + `(ep, si)`—and `event_code` is reused across sessions and **omitted from `show_logs`** (`visualizer_screen.dart:1975-1989`).
2. **Clock-domain mismatch & NTP jumps:** `SessionEventLogger`, `BetaTelemetryService`, and `SyncTelemetry` use wall-clock `DateTime.now()`, which jumps on NTP/cellular updates, while `ShowLog` uses audio timestamps.
3. **`capEvents` drops group events:** `_protectedEvents` (`supabase_service.dart:570-589`) omits `grid_swap`, `grid_diag`, `sync_sum`, `sync_ctx`, `session_start`, `session_end`, and `remote_cfg`—meaning long group sessions (>1,200 events) silently discard mid-session sync timelines.

---

## 3. Webapp (`C:\Crowd\webapp`) Architecture & Findings

### Strengths (Already Aligned with Deterministic-First Philosophy)
- **Zero-LLM deterministic diagnostics:** `PlainDiagnosisBanner.tsx` + `lib/plainDiagnostics.ts` compute 5 Slovenian traffic-light checks (`rhythm`, `tempo`, `consistency`, `calm`, `system`), decision breakdowns, and `detectConfigConflicts()` deterministically.
- **High-resolution inspection:** `ShowLogPanel.tsx` + `/api/show-log/[sessionId]` streams and decompresses `*.jsonl.gz` parts from Supabase Storage, detecting stalls, double flashes, off-beat gaps, and BPM ping-pongs.
- **Fleet & Version Comparison:** `fleetReport.ts`, `versionCompareAggregate.ts`, and `132/132` passing Vitest unit tests (`21` test files).

### Critical Defects & Gaps Found
1. **CRITICAL — Hardcoded Fake Fallback Metrics in Mesh Tabs:** When real telemetry fields (`ck`, `off`, `goff`, `ev_s`, `gap_p50`, `rtt`, `loss`) are absent, the UI silently substitutes **fabricated demo numbers** instead of empty states:
   - `MeshClockTab.tsx:133-147`: defaults `medSkew: 3.2`, `medOffset: 6.4`, `medLag: 5.8`, `medLead: 18.5`, and fake `samples = [4, 6, 8, 12, ...]` for the histogram.
   - `MeshGridTab.tsx:110-150`: defaults `medRate: 2.4`, `medGap: 418.0`, `medJit: 7.2`, and fake histogram arrays.
   - `MeshNetworkTab.tsx:107-150`: defaults `medRtt: 14.5/22.0`, `medLoss: 0.1`, fake RTT histogram, and **100% hardcoded `stabilityCohorts`** (`Optimal 72.5%`, `Acceptable 21.0%`, `Elevated 5.2%`, `Lagging 1.3%`)!
2. **CRITICAL — Zero Authentication on Service-Role API:** `/api/show-log/[sessionId]/route.ts` uses `SUPABASE_SERVICE_ROLE_KEY` server-side with **zero auth/session middleware** (`webapp/` has no auth/middleware at all). If deployed beyond localhost, anyone on the internet can enumerate/read any session's show log.
3. **Client-Side Egress & Browser `anon` Queries:** Pages like `analytics/groups/page.tsx:100-111` fetch up to `1,000` full `app_sessions` rows **including raw `events` JSONB** directly in the browser via `anon`.
4. **Monolithic UI Files & Studio Coupling:** `analysis/page.tsx` (335 KB), `sessions/[id]/page.tsx` (108 KB), `analysis/problem/page.tsx` (94 KB), `lib/analysis.ts` (86 KB). API routes `/api/params`, `/api/manifest`, `/api/social-stats` write to local filesystem `../params.json` and `../output/` for the marketing workflow—incompatible with serverless/cloud hosting.
5. **Broken Scale RPC Permission:** `webapp_scale_show_quality_migration.sql:37` defines `get_overview_stats()` as `SECURITY INVOKER` querying `beta_testers`, which `20260914_anon_privileges.sql:99` revoked `SELECT` on for `anon`.

---

## 4. Scalability (5,000–50,000+ Sessions), Deterministic Analytics & Replay

- **Storage & Indexing Bottlenecks:**
  - `bootstrap.sql:898` maintains a full **`GIN (events)`** index on `app_sessions`—causes heavy write amplification and index bloat as JSONB timelines accumulate across tens of thousands of sessions.
  - Zero table retention TTLs (only `<30s` session cleanup exists). `show-logs` Storage has no lifecycle expiry or upload size limit.
  - Moving fleet aggregations to Postgres RPCs (`webapp_scale_show_quality_migration.sql`) is the right direction, provided `SECURITY DEFINER` / authenticated access and table partitioning/retention are added.
- **Deterministic Rules First, AI Optional (Target Fit):**
  - The webapp already implements deterministic scoring, triage (`sessionTriage.ts`), verdict grouping (`sessionVerdict.ts`), and fleet reports (`fleetReport.ts`) with **zero runtime AI dependency**.
  - **Missing closed loop (Testing & Replay):** Recorded `show_logs` (`*.jsonl.gz`) capture exact visual swaps + `10 Hz` RMS, and `field_trace.dart` captures audio features, **but there is no automated pipeline converting flagged field anomalies (`cadence_drop`, `bpm_jump`, `swap_drought`) into labeled regression test fixtures** or replaying webapp findings against `make eval`. Note also `export/page.tsx` still generates manual LLM prompts (`buildLlmPrompt`) rather than structured anomaly packets on demand.

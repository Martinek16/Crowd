# 14 — Recommended Architecture (Current vs. Target)

**Guiding Principle:** Do **not** rewrite Crowd from scratch. The Android capture/FFT core, `BinaryPacket` / `UdpTransport` / `WifiAwarePlugin`, `CrowdTokens` UI, and deterministic `webapp` diagnostics are valuable working assets. Consolidate seams, close security/consent gaps, and simplify authority chains incrementally.

---

## 1. Implemented Today vs. Target Commercial Architecture

### A. Current Ecosystem Architecture (Implemented Today — With Verified Gaps)

```mermaid
flowchart TD
    subgraph "Mobile App (crowd 1.7.3+150)"
        UI["Home -> Setup (Forced Host) -> Visualizer\n(Dead: StartupScreen, GroupModeScreen)"]
        KT["Android Kotlin Core\nAudioReactivePlugin + WifiAware + BlePlugin\n(Radio HAL Hardened)"]
        SW["iOS Swift Core (BROKEN)\nBlePlugin syntax err, MissingPluginException,\nAudio tap drop & restartAudio"]
        DSP["Dart DSP & Visuals\nAudioAnalyzer (8-12 tempo stages)\nSwapEffect 5003L (6 stride, 7 pulse gates)\nWall-clock live vs Audio-clock eval"]
        NET["P2P Star Sync\nUDP 4444 + NAN L2 + BLE Hotspot\n(Unverified >2 phones, NAN DP/ts2 OFF)"]
        TEL["Telemetry & Consent\nSupabaseOutbox + BetaTelemetry (100%)\nPostHog EU (optOut bug, ignores Supabase opt-in)"]
    end

    subgraph "Offline Eval (Local)"
        EVAL["tools/eval + jvm-harness\n65 Synth tracks (14 PASS / 51 FAIL)\n0 of 13 Real tracks scored"]
    end

    subgraph "Backend (Supabase)"
        DB["18 Tables + show-logs Storage\nUnscoped anon writes, exposed waitlist/PIN/crashes,\nin-place row-10 dsp_config mutation"]
    end

    subgraph "Webapp (Localhost Only)"
        WEB["Next.js 15 Diagnostics\nDeterministic PlainDiagnosis + ShowLogPanel\nFAKE fallbacks in 3 Mesh tabs\nNo Auth on service_role API"]
    end

    UI --> DSP
    KT --> DSP
    SW -.-> DSP
    DSP --> UI
    DSP --> NET
    DSP --> TEL
    KT --> EVAL
    TEL -->|"Ignores Opt-Out"| DB
    DB -->|"No Validation/History"| DSP
    DB --> WEB
```

---

### B. Target Commercial Architecture (V1 Android-First Launch & V2 Ready)

```mermaid
flowchart TD
    subgraph "Mobile App (Hardened V1)"
        FLOW["Clean User Flow\nHome -> Solo OR Host OR Join (Nearby / QR / 6-char Code / Deep Link)"]
        HAL["Platform Layer\nAndroid Kotlin (Play-Compliant, Crashlytics)\n+ Fixed iOS Swift Parity (Phase 2)"]
        CORE_DSP["Consolidated DSP Pipeline\n1 Tempo Arbiter + Coupled Phase Grid\n1 Pulse/Calm State + 1 Stride Authority\nAudio-Clock Deterministic + Local WCAG FlashLimiter"]
        SYNC["Verified Star Sync (2-20 Devices)\nUDP + NAN + TimeSync NTP + group_session_id\nGuest Foreground Keep-Alive"]
        PRIV["Consent-Gated Observability\nStrict Opt-In Gate (PostHog + Supabase)\nMonotonic Clocks + Protected Sync Events"]
    end

    subgraph "Offline Eval & CI Gate"
        CI["GitHub Actions + Local Eval\nAnalyze + Unit/E2E + R8 AAB Check\nSynth + Restored Real Music Corpus"]
    end

    subgraph "Hardened Supabase Backend"
        AUTH_DB["Scoped RLS & Security\nSigned/RPC Session Writes, Private PII/Crashes,\nStorage Caps, 90d TTL + GDPR Delete RPC"]
        CFG["Versioned Remote Config\nAppend-Only dsp_config + Range Validator\n+ Instant N-1 Rollback"]
    end

    subgraph "Authenticated Web Observability Platform"
        OBS["Authenticated Next.js Dashboard\nServer-Side Aggregation RPCs\nReal-Only Metrics (Zero Fake Fallbacks)\n5-Stage Timeline + Optional AI Investigation"]
    end

    FLOW --> CORE_DSP
    HAL --> CORE_DSP
    CORE_DSP --> SYNC
    CORE_DSP --> PRIV
    HAL --> CI
    PRIV -->|"Consented Only"| AUTH_DB
    CFG -->|"Validated"| CORE_DSP
    AUTH_DB --> OBS
    OBS -.->|"Flagged Anomalies -> Corpus Fixtures"| CI
```

---

## 2. Five-Stage Session Observability & Correlation Pipeline (Target)

To trace any host/client sync or lighting defect end-to-end deterministically without AI token burn:

```mermaid
flowchart LR
    H1["1. Host Intent\n(group_session_id, ep, si,\nmonotonic_ms, audio_t_ms)"] --> H2["2. Host TX\n(tx_sent_mono_ms,\nchannel: udp|nd|nm)"]
    H2 --> C1["3. Client RX\n(socket/HAL rx_mono_ms,\ntransport, rtt_ms)"]
    C1 --> C2["4. Client Processed\n(scheduler_mono_ms, ep, si,\naction: act|hold|adopt)"]
    C2 --> C3["5. Client Rendered\n(frame_raster_mono_ms,\ndisplay_hz, brightness)"]
    C3 --> WA["Webapp Deterministic Analyzer\nAligns Host vs Client via TimeSync offset,\nFlags desync >50ms, drops, or clock skew"]
    WA -.->|"Optional on flagged anomaly IDs only"| AI["AI Root-Cause Investigator"]
```

---

## 3. Anti-Regression Architectural Rules (Breaking the Fix → Break → Fix Cycle)

1. **Freeze New DSP Features Until Eval Foundation Is Restored:** No new `lib/audio/` modules or config keys until `corpus/real_*` audio + SHA-256 hashes are restored and `make eval` measures real music alongside synthetic tracks.
2. **Eliminate Live vs. Eval Divergence:** Enable `se_audio_clock` and `show_fresh_analyzer` in production so phones execute on the same clock and per-show clean state that offline eval tests.
3. **Single-Authority Consolidation (Incremental, Not a Rewrite):**
   - Merge tempo arbitration toward **one scored arbiter** rather than 8–12 sequential overwrites, and couple the beat grid directly to the published tempo so `beat_f_raw` rises out of `0.228`.
   - Collapse `SwapEffect`'s 6 stride mechanisms and 7 pulse gates into **one `PulseState` (PULSE / NO_PULSE) + one `StridePolicy`**.
4. **Versioned, Validated Remote Config Only:** Ban in-place `PATCH` edits on `dsp_config`. Every config change creates an immutable versioned row validated against min/max bounds and conflict rules, with local WCAG `FlashLimiter` un-bypassable.
5. **Deterministic-First Observability:** Webapp must surface raw "No Data" states rather than fake defaults; anomalies (`cadence_drop`, `desync > 50 ms`, `crash`) are detected deterministically in SQL/TypeScript and exported as corpus/unit-test cases before writing fixes.

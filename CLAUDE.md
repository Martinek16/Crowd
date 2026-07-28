# CLAUDE.md — Crowd App

## Project Summary

Flutter audio-reactive light-show app (Android + iOS), v1.2.4+21. Phones turn into synchronized concert lights: the mic listens, the DSP pipeline finds the beat, effects fire on it. Group mode syncs many phones via Wi-Fi Aware (NAN) P2P — **no internet, no router, no hotspot required**.

**Product philosophy (hard):** Crowd is an intentionally simple auto-utility, not a social or pro app. It must "just work" — no tuning UI for end users. The mic stores nothing. All tuning happens fleet-side via remote config + telemetry.

---

## How We Work (HARD RULES)

1. **Communicate with the user in Slovenian.** Short, simple explanations — no jargon walls. Code and comments stay in English.
2. **NEVER run `flutter build`.** The user builds and self-tests APKs himself from cmd. Your job ends at green tests + clean analyze.
3. **No git commit/push unless explicitly asked.** Work happens on `main`; the user commits at release points himself.
4. **Use Bash `flutter analyze` / `flutter test`** — not Dart/Flutter MCP tools (user rejected them).
5. **Dark-launch everything** (see below). New runtime behavior ships compiled-in but OFF, enabled via remote config. Never change live behavior without a kill switch.
6. **EVIDENCE-FIRST cadence** (replaces the former EVERY-BEAT mandate, owner decision 2026-07-29): swap only on evidence the tempo is actually right — not to keep something happening. Getting the TEMPO right matters more than catching every transient; the tempo tells us far more than individual jumps do. A very fast grid is a suspect, not an achievement: genuinely fast rhythms are rare in this material, and rapid effect spam is the wrong look. **Firing on every other beat is acceptable.** When the evidence is not there, hold — a colour that stands still is better than one that changes at the wrong moment. Half-time folding of a doubled grid is therefore ALLOWED (htg_*), which the old rule forbade.
7. **NEVER-FREEZE mandate:** the visual must never go dark/static during music. The watchdog (`wd`) + textural takeover exist for this — do not weaken them.
8. **New DSP work must be unit-testable offline** — pure Dart modules, no music, no device needed. If you can't write a deterministic test for it, redesign it.
9. **Prefer editing existing files.** No new docs/README unless asked. Reports go in chat (Slovenian), not in .md files.
10. Expensive deep analyses of telemetry are done on cheaper models / in the webapp — don't burn tokens re-deriving session stats.

---

## Development Commands

```bash
flutter analyze --no-pub      # must be: No issues found (0 errors, 0 warnings, 0 infos)
flutter test test/audio       # DSP suite — 241 tests green as of 2026-07-08
flutter test                  # full suite
flutter gen-l10n              # after editing lib/l10n/app_*.arb (9 locales)
```

Do NOT run: `flutter build`, `flutter run` (user runs on-device himself).

---

## Stack

- Flutter, Dart. State: **Riverpod** `StateNotifier`, providers in `lib/app/di.dart`.
- Backend: **Supabase** (telemetry upload, remote DSP config, org events). PostHog analytics.
- Native DSP capture: Kotlin (`AudioReactivePlugin.kt`) / Swift (`AudioReactivePlugin.swift`) — FFT + onset strength (OSF) + native PLL; Dart side does beat tracking, grid, effects.
- Companion telemetry dashboard: **`C:\Crowd\webapp`** (Next.js). Internal only — never user-facing.

---

## Architecture Map (current)

```
lib/
├── main.dart / app/            # Entry, MaterialApp, Riverpod DI
├── audio/                      # DSP pipeline — pure Dart, unit-tested in test/audio
│   ├── audio_analyzer.dart     # Orchestrator; applyRemoteConfig fan-out hub
│   ├── beat_detector.dart      # IOI histogram BPM + tempoOctaveArbiter
│   ├── beat_clock.dart         # Beat grid: phase 0–1, native steer, P-correction,
│   │                           #   TransientGuard, GridPhaseBias (integral leg)
│   ├── grid_phase_bias.dart    # Closes steady-state grid-early bias (bc_bias_*)
│   ├── tempo_octave_arbiter.dart # Time-hysteresis octave fold (toa_*)
│   ├── adaptive_fire_lead.dart # Closed-loop FIRE lead = 85 + emaGoff ms
│   ├── unified_beat_chain.dart # FIRE/COAST/RESET single chain (replaces 8 swap paths)
│   ├── textural_novelty.dart   # Beat-less timing (Foote novelty) for takeover
│   ├── clarity_estimator.dart / device_threshold_normalizer.dart  # low-SNR (SP1)
│   ├── clock_sync.dart / grid_descriptor.dart / swap_scheduler.dart # group grid (SP2)
│   └── ... (pulse/silence/noise-floor/watchdog/auto-gain/etc.)
├── core/
│   ├── session_event_logger.dart / session_report.dart / beta_telemetry_service.dart
│   ├── supabase_service.dart / supabase_outbox.dart   # config fetch + resilient upload
│   ├── dsp_params.dart         # Central param registry (defaults → remote → learned)
│   └── binary_protocol.dart / udp_transport.dart
├── features/
│   ├── visualizer/             # Runtime UI: visualizer_screen.dart (large), effects,
│   │   │                       #   painter, visual_state_machine, camera brand overlay
│   │   └── timing/             # BeatScheduler, TempoLock, phase predictor + gates
│   ├── group_mode/             # NAN/UDP join, QR, org dashboard
│   ├── org_event/              # Organizer events (Supabase)
│   ├── home/ settings/ startup/
├── l10n/                       # 9 locales via ARB (en, sl, de, es, fr, hr, id, it, pt)
├── performance/                # Device profiling, runtime monitor
└── platform/                   # WiFi Aware / BLE / device-state channels, torch
```

**Native:** `android/…/WifiAwarePlugin.kt`, `AudioReactivePlugin.kt` (512-pt FFT + 2048-pt sub-bass ring, binHz=23.44); `ios/Runner/*` same, pre-allocated arrays, iOS 26+ NAN.

---

## DSP Module Convention (follow this pattern for ALL new audio work)

Every new pipeline module is written like `grid_phase_bias.dart` / `tempo_octave_arbiter.dart`:

1. **Pure Dart class** in `lib/audio/` — no Flutter imports, deterministic, injectable time (`nowMs` passed in, never `DateTime.now()` inside the loop).
2. **`applyRemoteConfig(Map<String, dynamic> cfg)`** with a module prefix for keys (e.g. `bc_bias_*`, `toa_*`, `clar_*`). Every key is **clamped** to a safe range. Enable flags are numeric: `>= 0.5` ⇒ on.
3. **Dark launch:** `_enabled = false` by default in Dart. The field turns it on per app version via Supabase config. (Rare inverse case: default ON in Dart with field shipping 0.0 — e.g. `grid_sync_enabled` — only when the code must be reachable but muted.)
4. **`reset()`** clears all evidence; called on state regressions (e.g. drifting→searching).
5. **Guards over cleverness:** min-sample counts, stale freezes, per-step clamps. A grid/effect must never lurch.
6. **Unit tests in `test/audio/<module>_test.dart`** including at least one closed-loop/convergence simulation where applicable. Tests have caught real design bugs (integral overshoot, challenger-run starvation) — write them to try to break the module, not to confirm it.
7. Big header doc-comment: motivation with measured numbers + session IDs, sign conventions, why this design.

**Remote config flow:** Supabase per-version row → `SupabaseService.fetchDspVersionConfig(AppInfo.version)` in visualizer_screen → `DspParams.applyMap(cfg)` + `analyzer.applyRemoteConfig(cfg)` (fans out to detector/clock/sub-modules) + effects' `applyRemoteConfig`. New config columns need a migration in `supabase/` (see existing `dsp_config_*_migration.sql` files) — write the SQL, the user runs it.

---

## Telemetry & A/B Loop (how tuning actually happens)

- `SessionEventLogger` records per-session DSP telemetry (goff, sphase, bpm jumps, swap stats, watchdog fires…) → uploaded to Supabase at session end (`SupabaseOutbox` retries).
- Analysis happens in the **webapp** (`C:\Crowd\webapp`), never in-app.
- Workflow: implement dark-launched → user builds APK → user live-tests in the evening with `<flag>=1` as the B arm → compare telemetry vs baseline → promote or kill via config, no app release needed.
- **goff sign convention (memorize):** measured at gated-onset rising edge vs. grid, locked only. Positive = onset before next grid beat = grid LATE; negative = grid EARLY. `offset = toNext <= beatMs/2 ? toNext : -(beatMs - toNext)`.

---

## Networking / Wire Formats

- UDP port **4444** both sides; host broadcasts `255.255.255.255`; clients **bind 4444** (not ephemeral). NAN PSK `"crowd_nan_sync_2026"`, data-path port 4446.
- Packet: `[Type:U8][Seq:U32LE][Len:U16LE][Payload:N]` (7-byte header).
- AudioFeatures = 44 bytes (11×F32: Env, Onset, Band0–5, RMS, Peak, Centroid). SyncTick payload = 61 bytes: AudioFeatures(44) + BPM(F32) + BeatPhase(F32) + Conf(F32) + Energy(F32) + IsBeat(U8).
- SP2 group sync: host-driven shared beat grid (ClockSync + GridDescriptor + SwapScheduler), kill switch `grid_sync_enabled`.
- Constraints that still bind: NAN-only transport; NAN data path ~4–8 peers/device; iOS 26+ with `com.apple.developer.wifi-aware` entitlement; Android SDF ↔ iOS Bonjour are NOT cross-compatible; client must call `connect(peerId)` after JOIN_ACK; UDP isolate dies on app pause → restart on resume.

---

## UI Conventions

- Responsive: `context.dp(size)` / `context.sp(size)`; baseline 390 px, clamp 80–130%; drop `const` where helpers are used.
- Effects: `paint(canvas, size, features, deltaTimeMs)`; time-based smoothing `exp(-k * dt)`, never fixed lerp. `lib/styles/` is preview-only; `lib/features/visualizer/visualizer_effects.dart` is runtime.
- Color: sRGB forced (no wide gamut); `ColorSafety` clamp at the painter seam.
- Logging: `AppLogger.d/i/w/e('Tag', 'msg')` — never `print()`. Production level = warning.
- Strings: all user-facing text through `lib/l10n/app_*.arb` (9 locales) — no hardcoded UI strings.

---

## Native Notes

- Android: `AudioCaptureService.kt` must start BEFORE `audioRecord.startRecording()` (foreground service; `FOREGROUND_SERVICE_MICROPHONE`, `foregroundServiceType="microphone"` on API 34+).
- iOS: FFT arrays pre-allocated in `init()`; `AVAudioSession.interruptionNotification` → `restartAfterInterruption()` on `.shouldResume`; NAN via `NWParameters.dtls` + `.wifiAware`.
- Native config subset is pushed mid-session via `pushNativeConfig(DspParams.nativeConfigMap())` — no restart needed for threshold changes.

---

## Definition of Done

Work is finished only when ALL of these hold:

1. `flutter analyze --no-pub` → **No issues found.** Zero tolerance, including infos.
2. `flutter test test/audio` (and any other touched suite) → all green. New module ⇒ new test file with breaking-attempt tests.
3. New behavior is behind a default-OFF remote-config flag with clamped keys, `reset()`, and documented A/B expectation (which telemetry metric moves, in which direction).
4. If new config keys: matching `supabase/*_migration.sql` written.
5. No `flutter build`, no commit, no push, no new .md files.
6. Short Slovenian report in chat: what changed, which flag enables it, what to expect in the A/B, test/analyze results.

## graphify

This project has a knowledge graph at graphify-out/ with god nodes, community structure, and cross-file relationships.

Rules:
- For codebase questions, first run `graphify query "<question>"` when graphify-out/graph.json exists. Use `graphify path "<A>" "<B>"` for relationships and `graphify explain "<concept>"` for focused concepts. These return a scoped subgraph, usually much smaller than GRAPH_REPORT.md or raw grep output.
- If graphify-out/wiki/index.md exists, use it for broad navigation instead of raw source browsing.
- Read graphify-out/GRAPH_REPORT.md only for broad architecture review or when query/path/explain do not surface enough context.
- After modifying code, run `graphify update .` to keep the graph current (AST-only, no API cost).

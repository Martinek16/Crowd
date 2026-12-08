# Review instructions — Crowd

Review rules only. Project context lives in `CLAUDE.md`; the target behaviour in `docs/SPEC.md`.
`/code-review` reads this file from `origin/main`, so a change here applies after it is pushed.

## What Important means here

Important = a finding that changes what users or the fleet see without a kill switch, breaks
phones in the same room, leaks data, or blocks a rollback:

- New runtime behaviour that is live by default instead of dark-launched behind a remote flag.
- With the flag OFF, behaviour is not identical to before (defaults, call order, side effects,
  timers, allocations on a hot path).
- A `CLAUDE.md` hard rule or owner rule broken (any of them counts as Important).
- Visual can go dark or static during music (never-freeze, rule 7), or the colour watchdog /
  forced swaps are weakened in CONFIDENT PULSE, or made to fire in NO PULSE.
- Received bytes (UDP, BLE, NAN, deep links, QR, remote config) read without bounds or type checks.
- Secrets, service-role key, PII or raw audio in code, logs, telemetry or `dart_defines/`.
- Supabase: a table or RPC without RLS, a policy that lets the anon key write config, or a
  schema change with no `supabase/*_migration.sql`.

Style, naming, formatting and refactor ideas are Nit at most. Report at most five Nits.

## Do not report

- What CI already enforces: `flutter analyze` findings, failing tests, formatting.
  (279 of 354 Dart files are unformatted on purpose; there is no format gate.)
- Generated files: `lib/l10n/app_localizations*.dart`, `graphify-out/`, `eval/`, `tools/results/`,
  `corpus/`, `build/`, `*.lock`.
- `docs/SPEC.md` content — owner-only. Flag only that it was edited at all (Important).

## Evidence required

- A behaviour claim cites `file:line` in the source, not an inference from a name.
- A telemetry or config claim cites the field's writer. Config `notes` text is not evidence;
  NULL in a config row means the Dart default, not "off".
- "Untested" is a valid finding only when a test that would fail without the change is missing.

## Always check — every change

- References a `work/issue-<n>.md`; structural change updates `docs/ARCHITECTURE.md` in the same commit.
- New config key: clamped to a safe range, numeric enable `>= 0.5`, default OFF in Dart,
  documented in `docs/DSP_CONFIG.md` / `docs/FLAGS_AUDIT.md`. No new flag without an eval result.
- Logging through `AppLogger.d/i/w/e`, never `print()`. User-facing text only through
  `lib/l10n/app_*.arb`, all 9 locales.
- UI: sizes through `context.dp` / `context.sp`; colours from `CrowdTokens` / `AppColors`;
  no purple/fuchsia gradients, glassmorphism or neon glows; smoothing is `exp(-k * dt)`, not a fixed lerp.
- Async: `mounted` checked after `await` in widgets; timers, streams and subscriptions cancelled in `dispose`.

## `lib/audio/` — DSP

- Pure Dart, no Flutter imports, deterministic. Time is injected (`nowMs`); `DateTime.now()`
  or `Stopwatch` inside `lib/audio` is Important.
- `applyRemoteConfig` uses the module's key prefix; every key clamped; `reset()` clears all
  evidence and is called on state regressions.
- Guards over cleverness: min-sample counts, stale freezes, per-step clamps. A grid step that can
  lurch the beat or the colour is Important.
- Tests in `test/audio/<module>_test.dart` must try to break it: flag off = old behaviour, clamps
  at both ends, `reset()`, silence / speech / drop / tempo ramp, closed loop where there is feedback.
- Audio/visual change without an eval result (`make eval-compare`: total >= main, no track down
  more than 2) is not mergeable — report it as Important.

## Group sync — `lib/features/group_mode/`, `lib/core/binary_protocol.dart`, `lib/core/udp_transport.dart`, `lib/audio/clock_sync.dart`, `lib/platform/`

- Wire layout `[Type:U8][Seq:U32LE][Len:U16LE][Payload]`. A layout change must keep older builds
  in the same room working (unknown types ignored, extensions appended after the old payload,
  lengths checked) or state the break. SyncTick v1 core stays 61 bytes.
- `Len` and every count bounds-checked before reading. NAN payloads fit in 255 bytes.
- New sync behaviour behind a remote flag (like `grid_sync_enabled`).
- Wi-Fi locks only for a group show and released in `onPause`; UDP isolate restarted on resume.

## Native — `android/`, `ios/`

- A behaviour change mirrored Kotlin <-> Swift with identical key names, clamps and defaults,
  or the commit says iOS is out of scope.
- Kotlin DSP files (`AudioReactivePlugin`, `WavFileSource`, `OctaveDemotion`, `AudioTrace`) also
  run in `tools/jvm-harness`: no new Android runtime calls on the file-capture path.
- `AudioCaptureService` starts before `audioRecord.startRecording()`. iOS: no allocation in the
  audio callback; FFT buffers come from `init()`.
- New native tuning goes through `DspParams.nativeConfigMap()` -> `pushNativeConfig`, default off.

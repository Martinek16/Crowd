# ANALIZA — svetlobni sistem Crowd proti specifikaciji

Datum: 2026-09-13 · Veja: `fix/1-4-0-field-followup` · `pubspec.yaml`: **1.5.2+41**
Zadnja terenska seja v telemetriji: **1.5.1** (2026-09-12) · Read-only analiza, koda ni bila spremenjena.

---

## 0. Povzetek

Referenčna specifikacija `docs/lighting/svetlobna-pravila.md` **ne obstaja** — ne v delovnem
drevesu, ne v git zgodovini (`git log --all --diff-filter=A`), ne v `.claude/worktrees/*`,
ne v `git stash`. Zato je **Korak 3 (30 vprašanj iz §14) neizvedljiv** in poglavje 3 je prazno
z razlago. Varnostne zahteve §11 so bile navedene v sami nalogi, zato je poglavje 4 popolno.
Poglavje 5 ima stolpec "vrednost v spec" povsod označen kot nedosegljiv.

Stanje kode: pipeline od mikrofona do piksla je dovršen in obsežno merjen, a **nima ločenega
slojnega modela in nima končnega varnostnega omejevalnika**. Omejitve hitrosti so raztresene
po ~7 odločitvenih vejah znotraj `SwapEffect`, vsaka s svojim pragom, dve od njiju pa na
produkcijski konfiguraciji sploh ne delujeta.

**BLOCKERJI**

| ID | Ugotovitev | Dokaz |
|----|-----------|-------|
| **B-1** | Ni končnega omejevalnika bliskov. Nobena koda ne šteje bliskov v drsečem 1-sekundnem oknu in nobena ne more zavrniti izrisa. Omejitve so per-veja in jih je mogoče obiti. | [visualizer_painter.dart:22-27](../../lib/features/visualizer/visualizer_painter.dart#L22-L27), [visualizer_effects.dart:1460-1473](../../lib/features/visualizer/visualizer_effects.dart#L1460-L1473) |
| **B-2** | Izmerjena kršitev WCAG 2.3.1 na terenu: **4 menjave barve v 879 ms** (paleta Rush, ΔL=0.395, polni zaslon). 8 takih dogodkov v 1.4.9. Na 1.5.1 najhujše 3 v 659 ms — točno na meji. | `swap_burst` telemetrija, prod DB, spodaj §4.2 |
| **B-3** | 4 od 6 palet imajo ΔL ≥ 0.10 ob vsaki menjavi (Mono ΔL=1.000, Volt 0.630, Glam 0.413, Rush 0.395). Komentar v kodi trdi nasprotno ("colour swaps (no luminance change)") in na tej trditvi sloni ves nižji prag. | [visualizer_effects.dart:1075-1078](../../lib/features/visualizer/visualizer_effects.dart#L1075-L1078), [models.dart:114-122](../../lib/common/models.dart#L114-L122) |
| **B-4** | Živa konfiguracija 1.5.2 ima `se_beat_refractory = 0`, kar `beatRefractoryBlocks` naredi vedno `false` — edino omejitev v `_commitUnifiedSwap` izklopi remote stikalo brez kodne varovalke. | `dsp_version_config`, [visualizer_effects.dart:241-244](../../lib/features/visualizer/visualizer_effects.dart#L241-L244) |

Ne-blocker, a arhitekturno: **A-GAP-1** — sloji L0–L3 ne obstajajo (§2).

---

## 1. Inventar in dejanska podatkovna pot

### 1.1 Nativni sloj (Kotlin / Swift)

| Pot | Vrstice | Kaj dela |
|---|---|---|
| `android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt` | 1–1800+ | Zajem mikrofona, FFT 512, OSF, 6 pasov, native PLL, emisija preko EventChannel |
| `AudioReactivePlugin.kt:643-790` | 147 | `processAudioLoop()` — glavna zajemna zanka na lastni `Thread` z `MAX_PRIORITY` ([:611-613](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L611-L613)) |
| `AudioReactivePlugin.kt:39` | 1 | `fftSize = 512` (**ne 1024**, kot predpostavlja naloga) |
| `AudioReactivePlugin.kt:35` | 1 | `sampleRate = 48000` |
| `AudioReactivePlugin.kt:865-880` | 15 | Emisijski throttle `featureHz`; `tOut = now - captureLatencyMs` |
| `AudioReactivePlugin.kt:1377-1390` | 13 | `updateCaptureLatency()` — HAL latenca preko `AudioRecord.getTimestamp`, clamp 0–250 ms |
| `AudioCaptureService.kt` | — | Foreground service za zajem v ozadju |
| `ios/Runner/AudioReactivePlugin.swift` | — | iOS ekvivalent |
| `platform/torch_service.dart` | 25 | Fizična LED-svetilka (`setTorch` / `off`) |

### 1.2 Dart DSP (`lib/audio/`, ~50 modulov)

Ključni, ki so v poti do piksla:

| Pot | Vrstice | Kaj dela |
|---|---|---|
| [audio_reactive_bridge.dart](../../lib/audio/audio_reactive_bridge.dart) | 133 | MethodChannel + EventChannel most do nativnega |
| [audio_reactive_controller.dart:166](../../lib/audio/audio_reactive_controller.dart#L166) | 276 | Sprejme `AudioFeatures`, kliče `_analyzer.analyze()` |
| [audio_analyzer.dart:814](../../lib/audio/audio_analyzer.dart#L814) | 2019 | Orkestrator — `analyze(features) → AnalyzedAudio`; hub za `applyRemoteConfig` |
| [beat_detector.dart](../../lib/audio/beat_detector.dart) | 976 | Onset/beat heuristika, adaptivni OSF prag |
| [beat_clock.dart:480-600](../../lib/audio/beat_clock.dart#L480-L600) | 815 | Flywheel mreža — akumulacija faze + PLL steering + onset korekcija |
| [unified_beat_chain.dart](../../lib/audio/unified_beat_chain.dart) | 508 | FIRE / COAST / RESET odločitev; `absoluteMinGapMs = 250` |
| [color_metronome.dart](../../lib/audio/color_metronome.dart) | 459 | **Dejanska avtoriteta za hitrost menjav** (`cm_enabled = 1`) |
| [swap_color_gate.dart:10-25](../../lib/audio/swap_color_gate.dart#L10-L25) | 90 | `colorSwapAllowed()` — tempo-relativni prag + `absoluteMinGapMs = 250` |
| [auto_gain.dart](../../lib/audio/auto_gain.dart) | 231 | AutoGain — po njem je glasnost prostora nevidna (`avg_rms` plosk) |
| [analyzed_noise_gate.dart](../../lib/audio/analyzed_noise_gate.dart) | — | Dušenje vseh reaktivnih polj pod RMS pragom |
| [textural_novelty.dart:191](../../lib/audio/textural_novelty.dart#L191) | 316 | Timbralni prehodi; `absoluteMinGapMs = 250` |
| [pipeline_watchdog.dart](../../lib/audio/pipeline_watchdog.dart) | 194 | Never-freeze varovalka pipelina |
| [basic_show.dart](../../lib/audio/basic_show.dart) | 157 | **Časovnica cue-jev z `atMs` v prihodnosti** — temna izdaja, privzeto OFF |
| [basic_show_link.dart](../../lib/audio/basic_show_link.dart) | 135 | Protokol za razdeljevanje cue-jev gostom |
| [clock_sync.dart](../../lib/audio/clock_sync.dart) | — | Enosmerna ocena ure (min delta v 4 s oknu) |
| [time_sync.dart](../../lib/audio/time_sync.dart) | 219 | Ping-pong ura za BasicShowLink |
| [session_clock.dart:3-6](../../lib/audio/session_clock.dart#L3-L6) | 6 | `Stopwatch` monotona ura procesa |
| [accent_profile.dart](../../lib/audio/accent_profile.dart) | 358 | Kateri beat v taktu nosi glavni boben |
| [onset_density_cadence.dart](../../lib/audio/onset_density_cadence.dart) | 107 | Gostota onsetov → stride |
| [musical_section.dart](../../lib/audio/musical_section.dart) | 180 | build / drop / break / breakdown |

### 1.3 Render in barvna logika (`lib/features/visualizer/`)

| Pot | Vrstice | Kaj dela |
|---|---|---|
| [visualizer_screen.dart](../../lib/features/visualizer/visualizer_screen.dart) | 4632 | Fetch konfiguracije, `Ticker` render zanka, omrežje, svetlost, izbira efekta |
| [visualizer_screen.dart:677-784](../../lib/features/visualizer/visualizer_screen.dart#L677-L784) | 108 | **Render ticker** — vsync, idle throttle, host/client grid tick |
| [visualizer_screen.dart:2130](../../lib/features/visualizer/visualizer_screen.dart#L2130) | — | `_onAnalyzedData` — per-frame vstop avdia v UI |
| [visualizer_painter.dart](../../lib/features/visualizer/visualizer_painter.dart) | 37 | `CustomPainter`, `shouldRepaint => true`; **tu ni nobenega filtra** |
| [visualizer_effects.dart](../../lib/features/visualizer/visualizer_effects.dart) | 2921 | Vsi efekti + celotna odločitvena logika menjav |
| [visualizer_effects.dart:295-2150](../../lib/features/visualizer/visualizer_effects.dart#L295-L2150) | 1855 | `SwapEffect` — **privzeti efekt** (`EffectStyle.values[0]`) |
| [visualizer_effects.dart:2172-2483](../../lib/features/visualizer/visualizer_effects.dart#L2172-L2483) | 311 | `PulseEffectV2` |
| [visualizer_effects.dart:2485-2667](../../lib/features/visualizer/visualizer_effects.dart#L2485-L2667) | 182 | `BarsEffect` ("Flow"/tide) — edini bralec senzorja |
| [visualizer_effects.dart:2669-2921](../../lib/features/visualizer/visualizer_effects.dart#L2669-L2921) | 252 | `FlashEffect` — zaslon + LED-svetilka |
| [visual_state_machine.dart](../../lib/features/visualizer/visual_state_machine.dart) | 199 | idle→hold→decay ovojnica svetlosti |
| [main_beat_gate.dart](../../lib/features/visualizer/main_beat_gate.dart) | 123 | **`allow()` se nikoli ne kliče** — samo `record()` (§7, G-9) |
| [swap_cadence.dart](../../lib/features/visualizer/swap_cadence.dart) | 243 | full / half-time / bar-only regulator |
| [acoustic_evidence.dart](../../lib/features/visualizer/acoustic_evidence.dart) | 163 | Ali zvok sploh je (silent / playing / masked) |
| [timing/beat_scheduler.dart](../../lib/features/visualizer/timing/beat_scheduler.dart) | 145 | V2 scheduler — shadow mode, ne vpliva na sliko |
| [common/color_safety.dart](../../lib/common/color_safety.dart) | 176 | Soft-knee kompresija nasičenosti + top-edge clamp |
| [common/color_palettes.dart](../../lib/common/color_palettes.dart) | 57 | **Samo predogled** — ne renderira se |
| [common/models.dart:114-122](../../lib/common/models.dart#L114-L122) | — | `paletteColors` — **dejanske barve predstave** |

### 1.4 Omrežje

| Pot | Vrstice | Kaj dela |
|---|---|---|
| [core/udp_transport.dart](../../lib/core/udp_transport.dart) | 271 | UDP socket (broadcast, ne multicast za sync) |
| [core/binary_protocol.dart](../../lib/core/binary_protocol.dart) | 103 | Postavitev paketov (`syncTick`, `joinAck`, …) |
| [features/group_mode/group_repository.dart](../../lib/features/group_mode/group_repository.dart) | 1590 | Odkrivanje, Wi-Fi Aware, oddaja/sprejem |
| [platform/network_lock_service.dart](../../lib/platform/network_lock_service.dart) | — | MulticastLock + WifiLock |

### 1.5 Senzorji — velika vrzel proti predpostavkam naloge

**`SensorFusionManager` ne obstaja.** Iskal sem z `grep -rn "accelerometer|magnetometer|ambientLight|barometer|gyroscope|SensorFusion" lib/ --include="*.dart"`.
Edini zadetek: [visualizer_effects.dart:2518](../../lib/features/visualizer/visualizer_effects.dart#L2518) — `accelerometerEventStream()` v `BarsEffect`.
Magnetometra, senzorja svetlobe, barometra in žiroskopa v `lib/` ni.

Prav tako **ne obstajajo**: `ColorChangeGate`, `PitchStabilityDetector`, `SpeechLikelihoodEstimator`.
Funkcionalni ekvivalent `ColorChangeGate` je razpršen čez `SwapColorGate` + `ColorMetronome` +
`MainBeatGate` + `SwapCadenceRegulator` + odločitveno verigo v `SwapEffect.onAnalyzedAudio`.
Ekvivalenta za pitch-stability in speech-likelihood ni nikjer.

Baterija/toplota: [beta_telemetry_service.dart:189-202](../../lib/core/beta_telemetry_service.dart#L189-L202) vzorči na ~15 s;
uporablja se za `_recomputeBrightnessCap()` ([visualizer_screen.dart:1197](../../lib/features/visualizer/visualizer_screen.dart#L1197)).

### 1.6 Dejanska podatkovna pot

```
 MIKROFON (Android AudioRecord, UNPROCESSED / VOICE_RECOGNITION)
   │  512 vzorcev @ 48 kHz, brez prekrivanja  ⇒ hop = 10,67 ms
   ▼
 ┌──────────────────────────────────────────────────────────────┐
 │ NATIVNA NIT (Thread.MAX_PRIORITY)  AudioReactivePlugin.kt    │
 │  Hann okno → FFT 512 radix-2 → 6 pasov                       │
 │  sub-bass FFT 2048 iz ring bufferja, vsak 3. frame (~15 Hz)  │
 │  OSF (spectral flux, whitening, adaptivni prag)              │
 │  native PLL → nativeTempoBpm / nativeBeatPhase / nativeIsBeat│
 │  bass-veto: nativeIsBeat=false če bands[1] < bassVetoMin     │
 └───────────────────────┬──────────────────────────────────────┘
                         │  throttle: featureHz (30 safe / 60 balanced+high)
                         │  tOut = now − captureLatencyMs   ⟵ HAL kompenzacija
                         │  mainHandler.post { eventSink.success(...) }
                         ▼
 ┌──────────────────────────────────────────────────────────────┐
 │ DART GLAVNI ISOLATE  (isti kot UI in render — NI ločen)      │
 │                                                              │
 │ AudioReactiveBridge.eventStream                              │
 │   → AudioReactiveController:166  _analyzer.analyze(features) │
 │       → AudioAnalyzer.analyze()  audio_analyzer.dart:814     │
 │           AutoGain → NoiseFloorGate → BeatDetector           │
 │           → BeatClock (flywheel, _phase += dt/periodMs)      │
 │           → TempoOctaveArbiter / NativeOctaveGuard           │
 │           → AccentProfile / MusicalSection / Clarity / DGI   │
 │         ⇒ AnalyzedAudio                                      │
 │   → VisualizerScreen._onAnalyzedData:2130                    │
 │       _applyNoiseGate() → telemetrija → _updateActiveColors  │
 │       → _updateAutoBrightness()   (ScreenBrightness plugin)  │
 │       → _currentEffect.onAnalyzedAudio(gated, nowMs, …)      │
 │            └─ SwapEffect.onAnalyzedAudio                     │
 │                 followerMode? → return (klient sledi gostu)  │
 │                 watchdog (drought ≥ 4500 ms) → _commitWatchdogSwap
 │                 RMS gate                                     │
 │                 DensityCadence / PeakGoff / AdaptiveLead     │
 │                 _pgPending? → phaseGuardCommitDue + absOk(250)│
 │                 UnifiedBeatChain.step() ⇒ FIRE/COAST/RESET   │
 │                 ColorMetronome.onTick() ⇒ cmSwap             │
 │                   ├ phaseGuardDefers → park (+ pulse)        │
 │                   └ _commitUnifiedSwap(path:'cm')  ⟵ BREZ gap│
 │                 sicer FIRE → stride + colorSwapAllowed(250)  │
 │                   → _commitUnifiedSwap / _commitUnifiedPulse │
 │                 ⇒ _showingA = !_showingA                     │
 └───────────────────────┬──────────────────────────────────────┘
                         │
 ┌───────────────────────▼──────────────────────────────────────┐
 │ RENDER TICKER  visualizer_screen.dart:677  (vsync 60/120 Hz) │
 │   _frameTimeMs, beat-flash decay                             │
 │   host/client grid tick (deljena ura)                        │
 │   idle throttle: 250 000 µs (~4 fps) če tišina ali basic     │
 │   _repaintNotifier.value = !value                            │
 └───────────────────────┬──────────────────────────────────────┘
                         ▼
 ValueListenableBuilder → RepaintBoundary → CustomPaint
                         ▼
 VisualizerPainter.paint  visualizer_painter.dart:22
   currentEffect.paint(canvas, size, colorA, colorB, settings, dt)
                         ▼
 SwapEffect.paint  visualizer_effects.dart:2058
   base = _showingA ? a : b                 ⟵ ODTENEK
   pulse = _vsm.advance(dt); gain = pulseGainAt(conf)
   če pulse*gain > 0: brightenPreservingSaturation / lerp→bela  ⟵ SVETLOST
   c.drawRect(Offset.zero & s, _fillPaint)   ⟵ EN pravokotnik
                         ▼
                    PIKSEL  (NI omejevalnika za to točko)

 Vzporedno, samo Flash: FlashEffect.active → TorchService.setTorch()
                        visualizer_screen.dart:2485
```

### 1.7 Dve poti — katera je aktivna

| Pot | Status | Dokaz |
|---|---|---|
| **Reaktivna** (`SwapEffect` gauntlet + `ColorMetronome`) | **AKTIVNA** — vse terenske seje `effect_style='basic'` | `cm_enabled = 1` v `dsp_version_config` |
| **BasicShow** (cue-ji z `atMs` v prihodnosti) | **NEAKTIVNA** — temna izdaja | [basic_show.dart:35](../../lib/audio/basic_show.dart#L35) `enabled = false`; stolpca `basic_show_enabled` v prod tabeli sploh ni |
| **Grid sync** (deljena ura gost→klient) | Pogojno aktivna | `grid_sync_enabled` je **NULL** ⇒ Dart privzeto `true` ([visualizer_screen.dart:325](../../lib/features/visualizer/visualizer_screen.dart#L325)) |
| **V2 BeatScheduler** | Shadow mode, brez vpliva na sliko | [visualizer_effects.dart:1691](../../lib/features/visualizer/visualizer_effects.dart#L1691) |
| **Legacy `onAudio`** | Mrtva na `basic` poti | [visualizer_effects.dart:1434-1447](../../lib/features/visualizer/visualizer_effects.dart#L1434-L1447) |

---

## 2. Slojni model: stanje — **A-GAP-1**

Specifikacija zahteva L0 base hue / L1 accent / L2 pulse (svetlost) / L3 FX.
**Te ločnice v kodi ni.** Ni razreda, polja ali vmesnika, ki bi predstavljal sloj;
ni kompozicijskega koraka, ki bi sloje zlival.

### Kje se določi ODTENEK

[visualizer_effects.dart:2077](../../lib/features/visualizer/visualizer_effects.dart#L2077):

```dart
final base = _showingA ? a : b;
```

En boolean izbere med dvema barvama iz palete. Nič vmes — ni hue prostora,
ni interpolacije, ni akcentne barve. Odtenek je binaren.

### Kje se določi SVETLOST

Dva ločena kraja:

1. **Znotraj slike** — [visualizer_effects.dart:2078-2086](../../lib/features/visualizer/visualizer_effects.dart#L2078-L2086):

```dart
final gain = pulseGainAt(_bpmConfidence);
if (pulse > 0.01 && gain > 0) {
  final boost = pulse * gain;
  _fillPaint.color = _pulseSaturate
      ? ColorSafety.brightenPreservingSaturation(base, boost)
      : Color.lerp(base, const Color(0xFFFFFFFF), boost)!;
} else {
  _fillPaint.color = base;
}
```

2. **Zunaj slike, na nivoju zaslona** — [visualizer_screen.dart:2360](../../lib/features/visualizer/visualizer_screen.dart#L2360)
`_updateAutoBrightness(gated)` → `ScreenBrightness.setApplicationScreenBrightness()`.
To je sistemska svetlost panela, ne piksel.

### Presoja

Odtenek in svetlost **sta** dva ločena izraza v `paint()` (`base` vs. `boost`) — v tem
ozkem smislu A-GAP-1 ni "isti izraz". Ampak:

* Oba se zlijeta v **eno** `Color` vrednost pred enim samim `drawRect`.
  Po tej točki jih ni več mogoče razločiti, zato jih tudi ni mogoče neodvisno omejiti.
  To je neposreden vzrok za B-1: varnostni omejevalnik bi moral videti ločeno
  luminančno komponento, pa je ni.
* Odločitev "menjaj barvo" in "utripni svetlost" prideta iz **istega** dogodka
  (`UnifiedBeatChain` FIRE) in se ločita šele v vejah
  [:1956-1961](../../lib/features/visualizer/visualizer_effects.dart#L1956-L1961) /
  [:2045-2050](../../lib/features/visualizer/visualizer_effects.dart#L2045-L2050).
  Nista neodvisna sloja, ampak dve možnosti ene odločitve — kar dokumentira tudi
  migracija `kill_beat_refractory`: ker si delita `_lastVisualEventMs`, je pulz
  **pojedel** 97 % parkiranih menjav barve.
* L1 (accent) in L3 (FX) nimata nobene reprezentacije. `AccentProfile` meri, kateri
  beat nosi glavni boben, a rezultat gre v *hitrost* menjave (`cm_accent`), ne v
  ločen akcentni sloj.

**A-GAP-1 potrjen**: sistem ima en sloj (polnilo) z dvema modulatorjema, ne štiri sloje.

---

## 3. Kontrolni seznam (30 vprašanj iz §14)

**NI IZVEDLJIVO.** Datoteka `docs/lighting/svetlobna-pravila.md` ne obstaja.

Kje sem iskal:
* `ls docs/` — obstajajo samo `CHANGELOG.md`, `DSP_CONFIG.md`, `DSP_MODULES.md`, `ab_flags.md`, `specs/`, `superpowers/`, `Diploma_Miha_Martinek_osnutek.docx`
* `find . -iname "*svetlobna*" -o -iname "*lighting*"` — 0 zadetkov
* `git log --all --diff-filter=A --name-only | grep -iE "lighting|svetlob|pravila"` — 0 zadetkov
* `git stash list` — prazno
* `find . -name "*.md"` po celotnem drevesu vključno z `.claude/worktrees/` — datoteke ni

Vprašanj si ne izmišljujem in nanje ne odgovarjam po spominu. Ko dokument dodaš,
je to poglavje edino, ki ga je treba dopolniti — poglavja 1, 2, 4–9 stojijo samostojno.

---

## 4. Varnostni pregled — **najvišja prioriteta**

### 4.1 Zahteva: največ 3 bliski v katerikoli 1 sekundi

**Status: MANJKA kot mehanizem, KRŠENO kot izmerjeno dejstvo.**

Nikjer v `lib/` ni kode, ki bi štela bliske v drsečem enosekundnem oknu in na tej podlagi
zavrnila izris. Preveril sem z `grep -rn "flash|WCAG|photosensit|epilep|seizure" lib/`.
Vsi zadetki so komentarji ali per-modul pragovi, nobeden ni omejevalnik.

Kar obstaja, je **sedem neodvisnih pragov po vejah**:

| # | Veja | Prag | Dokaz | Velja? |
|---|---|---|---|---|
| 1 | `onAudio` (legacy) | `_dynamicMinGap` IN `_absoluteMinSwapGapMs` = 250 ms | [:1439-1441](../../lib/features/visualizer/visualizer_effects.dart#L1439-L1441) | mrtva pot na `basic` |
| 2 | `_commitUnifiedSwap` | `beatRefractoryBlocks(frac: _beatRefractoryFrac)` | [:1462](../../lib/features/visualizer/visualizer_effects.dart#L1462) | **NE** — živ `se_beat_refractory = 0` |
| 3 | izhod iz tišine | `absOk` 250 ms | [:1751-1752](../../lib/features/visualizer/visualizer_effects.dart#L1751-L1752) | da |
| 4 | parkirana menjava (phase guard) | `absOk` 250 ms | [:1861](../../lib/features/visualizer/visualizer_effects.dart#L1861) | da |
| 5 | **`cm` (ColorMetronome, glavna pot)** | **noben** v `visualizer_effects` | [:1958](../../lib/features/visualizer/visualizer_effects.dart#L1958) | zanaša se na `cm_min_gap_frac = 0.75` v modulu |
| 6 | FIRE (evidence) | `colorSwapAllowed(minGapFrac: 0.55, absoluteMinGapMs: 250)` | [:2007-2013](../../lib/features/visualizer/visualizer_effects.dart#L2007-L2013), [swap_color_gate.dart:10-25](../../lib/audio/swap_color_gate.dart#L10-L25) | da |
| 7 | watchdog / textural | noben ob commitu; `TexturalNovelty.absoluteMinGapMs = 250` interno | [:1555-1563](../../lib/features/visualizer/visualizer_effects.dart#L1555-L1563), [textural_novelty.dart:191](../../lib/audio/textural_novelty.dart#L191) | delno |

Komentar pri #2 trdi:

> `// ── v1.1.0 absolute swap-rate floor ───`
> `// Hard floor enforced on EVERY swap path — main, force, pre-schedule,`
> `// freeze-escape, side. No matter what the music does, no two colour`
> `// changes can happen closer than this gap.`
> — [:1063-1066](../../lib/features/visualizer/visualizer_effects.dart#L1063-L1066)

To **ni res**: `_absoluteMinSwapGapMs` se v `_commitUnifiedSwap`, `_commitTexturalSwap`
in `_commitWatchdogSwap` ne pojavi. `grep -n "_absoluteMinSwapGapMs"` vrne samo vrstice
1078, 1441, 1752, 1861.

### 4.2 Izmerjena dejanska frekvenca bliskov

Telemetrija ima točno pravo metriko: `swap_burst` se sproži pri **≥3 menjavah v 1000 ms**
([session_event_logger.dart:293-294](../../lib/core/session_event_logger.dart#L293-L294),
[:952-968](../../lib/core/session_event_logger.dart#L952-L968)).

Poizvedba nad prod bazo (`imnamasuyayjhpnujrdj`, tabela `app_sessions`):

| Verzija | Bursti | max n | najkrajše okno | Seje |
|---|---|---|---|---|
| 1.4.9 | 5220 | **4** | 351 ms | 30 |
| 1.5.0 | 23 | 3 | 857 ms | 1 |
| **1.5.1** | **23** | **3** | **659 ms** | 3 |

Razčlenjeno po paleti, 1.4.9:

| Paleta | n | Št. | Najkrajše okno | Pot |
|---|---|---|---|---|
| Rush `#FF1060,#00EAB0` | **4** | 4 | 879 ms | `uc` |
| Surf `#FF7A00,#00BFFF` | **4** | 4 | 898 ms | `cm`/`uc` |
| Rush | 3 | 845 | **351 ms** | `cm` |
| Glam `#FF00C0,#FFD000` | 3 | 386 | 398 ms | `cm` |
| Mono `#000000,#FFFFFF` | 3 | 39 | 879 ms | `cm` |

**Zaključek**: WCAG 2.3.1 dovoljuje največ 3 bliske v katerikoli sekundi.
4 menjave v 879 ms na paleti Rush (ΔL = 0.395, polni zaslon) je **kršitev**, ne mejni primer.
Zgodila se je 8-krat na prodovi kodi.

Na 1.5.1 je najhujše izmerjeno 3 v 659 ms — **točno na meji**. Ta rezerva ni posledica
varovalke v kodi, ampak vrednosti `cm_target_ms = 1100` in `se_phase_guard_prox = 0.15`
v remote konfiguraciji. Isti binary je pri drugih vrednostih dal 4.

**Dodatna opomba o podcenjevanju**: burst okno je kljub komentarju "sliding" dejansko
*tumbling* — [:952-955](../../lib/core/session_event_logger.dart#L952-L955) resetira
`_burstWindowStartMs`, ko okno poteče. Menjave, ki premostijo mejo okna, se ne štejejo.
Resnično drseče okno bi našlo več burstov. Številke zgoraj so spodnja meja.

**Opozorilo o `gap_p05`**: `gap_p05` (do 12 ms na 1.5.1) meri razmike med *vizualnimi
dogodki* — menjava **ali** pulz — ne med dvema menjavama
([session_event_logger.dart:738](../../lib/core/session_event_logger.dart#L738) bere
`_visualGapsMs`, ki ga polni `_noteVisualEvent`). Ker je `se_pulse_gain = 0`, pulzi ne
izrišejo ničesar. **Te 12 ms ne smeš brati kot 83 Hz utripanje.** Za varnost šteje samo
`swap_burst`.

### 4.3 Zahteva: prepoved utripanja nasičene rdeče

**Status: IZPOLNJENO za dobavljene palete, NI IZPOLNJENO za Custom.**

WCAG definira "saturated red" kot R/(R+G+B) ≥ 0.8. Izračun nad
[models.dart:114-122](../../lib/common/models.dart#L114-L122):

| Paleta | max R/(R+G+B) | Nasičena rdeča? |
|---|---|---|
| Mono | 0.333 | ne |
| Barça `#A50044` | 0.708 | ne |
| Surf `#FF7A00` | 0.676 | ne |
| Glam `#FF00C0` | 0.570 | ne |
| Volt | 0.444 | ne |
| Rush `#FF1060` | 0.695 | ne |

Nobena dobavljena paleta ne doseže 0.8 — ampak nobena koda tega ne **preverja**.
`ColorPalette.custom` bere `settings.customColor1/2/3`
([models.dart:132-139](../../lib/common/models.dart#L132-L139)), kjer uporabnik lahko
izbere `#FF0000` (R/(R+G+B) = 1.000). `ColorSafety.toSafeGamut` hue pusti pri miru
po zasnovi ([color_safety.dart:74-76](../../lib/common/color_safety.dart#L74-L76)),
zato čista rdeča preide nedotaknjena.

**Produkcijsko tveganje: DA**, odvisno od uporabnikove izbire.

### 4.4 Zahteva: PWM / osvežitev izven 3–30 Hz

**Status: IZPOLNJENO.**

| Vir | Frekvenca | Dokaz |
|---|---|---|
| Osveževanje zaslona | 60 / 120 Hz | `refresh_rate = 120.000007629395` v telemetriji; `_setupHighRefreshAndBrand()` [:1260](../../lib/features/visualizer/visualizer_screen.dart#L1260) |
| Render ticker | vsync (60/120 Hz) | [:677](../../lib/features/visualizer/visualizer_screen.dart#L677) |
| LED-svetilka (Flash) | ≤ 1,43 Hz | `_minToggleGapMs = 700` [:2702](../../lib/features/visualizer/visualizer_effects.dart#L2706); clamp min 334 ms ⇒ absolutni max 1,50 Hz na cikel |
| Idle repaint | ~4 Hz | `_idleRepaintIntervalUs = 250000` [:529](../../lib/features/visualizer/visualizer_screen.dart#L529) |

Idle repaint pade v 3–30 Hz pas, a ne spreminja vsebine (konstantno polnilo v tišini),
zato ni blisk. Ni tveganja. PWM panela je zunaj nadzora aplikacije.

### 4.5 Zahteva: omejevalnik kot ZADNJI korak v render verigi

**Status: MANJKA. To je B-1.**

Zadnji korak verige je [visualizer_painter.dart:22-27](../../lib/features/visualizer/visualizer_painter.dart#L22-L27):

```dart
@override
void paint(Canvas canvas, Size size) {
  final colorA = colors.first;
  final colorB = colors.length > 1 ? colors[1] : colors.first;
  currentEffect?.paint(canvas, size, colorA, colorB, settings, deltaTimeMs);
}
```

Brez pogoja, brez zgodovine, brez štetja. Painter je čisti prehod.
`shouldRepaint => true` ([:30-36](../../lib/features/visualizer/visualizer_painter.dart#L30-L36)).

`ColorSafety` — edini kandidat za "seam" — se ne kliče tu, ampak pri viru palete
([visualizer_screen.dart:3172](../../lib/features/visualizer/visualizer_screen.dart#L3172)),
in ne omejuje hitrosti, samo nasičenost. (Mimogrede: `CLAUDE.md` trdi "`ColorSafety` clamp
at the painter seam" — v kodi clampa ni na seam, ampak pri viru; `brightenPreservingSaturation`
na [:2062](../../lib/features/visualizer/visualizer_effects.dart#L2062) in
[:2082](../../lib/features/visualizer/visualizer_effects.dart#L2082) *dviguje* vrednost
**po** clampu.)

### 4.6 Menjava barve JE blisk — B-3

Vsa nižja mejna vrednost (250 ms namesto 334 ms) sloni na tej trditvi v kodi:

> `// 250 ms = 4 Hz; below WCAG 2.3.1's 3 Hz flash floor for luminance, but for`
> `// *colour* swaps (no luminance change) 4 Hz is the perceptual sweet spot.`
> — [:1075-1077](../../lib/features/visualizer/visualizer_effects.dart#L1075-L1077)

Izračun relativne luminance (WCAG sRGB formula) nad dejanskimi barvami predstave:

| Paleta | A | L(A) | B | L(B) | ΔL | Splošni blisk? |
|---|---|---|---|---|---|---|
| Mono | `#000000` | 0.000 | `#FFFFFF` | 1.000 | **1.000** | **DA** |
| Barça | `#004D98` | 0.076 | `#A50044` | 0.084 | 0.008 | ne |
| Surf | `#FF7A00` | 0.352 | `#00BFFF` | 0.445 | 0.093 | ne (tesno) |
| Glam | `#FF00C0` | 0.251 | `#FFD000` | 0.664 | **0.413** | **DA** |
| Volt | `#CCFF00` | 0.844 | `#9B59FF` | 0.213 | **0.630** | **DA** |
| Rush | `#FF1060` | 0.225 | `#00EAB0` | 0.620 | **0.395** | **DA** |

Kriterij WCAG: ΔL ≥ 0.10 ob temnejši < 0.80, čez > 25 % vidnega polja.
Telefon na iztegnjeni roki v temni dvorani daleč preseže 25 %.

**4 od 6 palet torej proizvedejo splošni blisk ob VSAKI menjavi.** Trditev v komentarju
je napačna in z njo tudi utemeljitev praga 250 ms.

`ColorSafety` tega ne ublaži: komprimira samo nasičenost nad kolenom 0.70 in hue pusti
nespremenjen. Mono ima S = 0 → ostane 0.000 ↔ 1.000 nedotaknjen.

Auto-brightness (floor 15–22 %, ceiling 40–75 % — [visualizer_screen.dart:3209-3218](../../lib/features/visualizer/visualizer_screen.dart#L1324-L1330))
množi obe barvi enako, zato **razmerja** relativnih luminanc ne spremeni.

---

## 5. Tabela pragov (magic numbers)

Stolpec "spec" je povsod `n/a` — dokumenta ni (§3).
Stolpec "živo" = dejanska vrednost v `dsp_version_config` za `app_version = '1.5.2'`,
`NULL` pomeni, da velja Dart privzeta vrednost.

### 5.1 Hitrost menjav in varnost

| Vrednost | Kje | Kaj predstavlja | Živo 1.5.2 | Spec | Opomba |
|---|---|---|---|---|---|
| `334` | [visual_state_machine.dart:46](../../lib/features/visualizer/visual_state_machine.dart#L46) | `kPhotosensitivityFloorMs` = 1000/3 Hz | konst. | n/a | **Definiran, a ga `SwapEffect` ne uporablja** |
| `250` | [visualizer_effects.dart:1078](../../lib/features/visualizer/visualizer_effects.dart#L1078) | `_absoluteMinSwapGapMs` (`final`, ni remote) | 250 | n/a | Velja na 3 od 7 vej; komentar trdi "EVERY path" |
| `334.0` | [visualizer_effects.dart:1067](../../lib/features/visualizer/visualizer_effects.dart#L1067) | `_strongMinGapMs` (P0 force-swap) | `se_strong_min_gap` NULL | n/a | clamp [334, 1000] |
| `0.0` | [visualizer_effects.dart:940](../../lib/features/visualizer/visualizer_effects.dart#L940) | `_beatRefractoryFrac` | **`se_beat_refractory = 0`** | n/a | ⇒ `beatRefractoryBlocks` vedno `false` ⇒ **B-4** |
| `0.7` | [visualizer_effects.dart:747](../../lib/features/visualizer/visualizer_effects.dart#L747) | `_colorMinGapFrac` (delež beata) | **0.55** | n/a | Pri 180 BPM = 183 ms, zato prevlada 250 ms dno |
| `true` | [visualizer_effects.dart:746](../../lib/features/visualizer/visualizer_effects.dart#L746) | `_colorMinGapEnabled` | NULL ⇒ true | n/a | |
| `330.0` | [visualizer_effects.dart:1115](../../lib/features/visualizer/visualizer_effects.dart#L1115) | `_minGapMs` | `se_min_gap_ms = 550` | n/a | |
| `250` | [swap_color_gate.dart:15](../../lib/audio/swap_color_gate.dart#L15) | `colorSwapAllowed` privzeti `absoluteMinGapMs` | ni remote | n/a | Klicno mesto ga **ne** prepiše |
| `250` | [unified_beat_chain.dart:231](../../lib/audio/unified_beat_chain.dart#L231) | `step(absoluteMinGapMs:)` privzeto | — | n/a | "anti-strobe floor" |
| `250` | [textural_novelty.dart:204](../../lib/audio/textural_novelty.dart#L204) | `TexturalNovelty.absoluteMinGapMs` | — | n/a | |
| `200` | [main_beat_gate.dart:70](../../lib/features/visualizer/main_beat_gate.dart#L70) | `_mainMinGapMs`, clamp dol na **80** | — | n/a | **`allow()` se nikoli ne kliče** — mrtvo |

### 5.2 ColorMetronome (dejanska avtoriteta hitrosti)

| Vrednost | Kje | Kaj | Živo 1.5.2 | Spec |
|---|---|---|---|---|
| `false` | [color_metronome.dart:51](../../lib/audio/color_metronome.dart#L51) | `enabled` | **`cm_enabled = 1`** | n/a |
| — | [color_metronome.dart:140](../../lib/audio/color_metronome.dart#L140) | `cm_target_ms` — želeni razmik | **1100** | n/a |
| `0.0` | [color_metronome.dart:104](../../lib/audio/color_metronome.dart#L104) | `minGapFrac` | **0.75** | n/a |
| `400` | [color_metronome.dart:55](../../lib/audio/color_metronome.dart#L55) | `slowMs` (≈150 BPM) | NULL | n/a |
| `5000` | [color_metronome.dart:60](../../lib/audio/color_metronome.dart#L60) | `strideHoldMs` | NULL | n/a |
| `0.5` | [color_metronome.dart:72](../../lib/audio/color_metronome.dart#L72) | `minConf` | NULL | n/a |
| `4` | [color_metronome.dart:64](../../lib/audio/color_metronome.dart#L64) | `breakStride` | NULL | n/a |
| clamp `1..4` | [color_metronome.dart:46](../../lib/audio/color_metronome.dart#L46) | `targetStride` | — | n/a |

### 5.3 Svetlost (pulz in zaslon)

| Vrednost | Kje | Kaj | Živo | Spec |
|---|---|---|---|---|
| — | [visualizer_effects.dart:2078](../../lib/features/visualizer/visualizer_effects.dart#L2078) | `se_pulse_gain` | **0** ⇒ pulz nevidnen | n/a |
| `false` | [visualizer_effects.dart:804](../../lib/features/visualizer/visualizer_effects.dart#L804) | `_pulseSaturate` | `se_pulse_saturate = 0` | n/a |
| `400` | [visual_state_machine.dart:68](../../lib/features/visualizer/visual_state_machine.dart#L68) | `minHoldMs` privzeto | — | n/a |
| `4.0` | [visual_state_machine.dart:68](../../lib/features/visualizer/visual_state_machine.dart#L68) | `decayK` (~250 ms razpolovna) | — | n/a |
| `0.62` | [visual_state_machine.dart:95](../../lib/features/visualizer/visual_state_machine.dart#L95) | hold = 62 % beata, clamp [default, 1000] | — | n/a |
| `0.30` | [visual_state_machine.dart:79](../../lib/features/visualizer/visual_state_machine.dart#L79) | `_lowConfidenceCutoff` | — | n/a |
| `700` | [visual_state_machine.dart:99](../../lib/features/visualizer/visual_state_machine.dart#L99) | hold pri nizki confidence (≈86 BPM) | — | n/a |
| `0.15–0.22` | [visualizer_screen.dart:1324-1325](../../lib/features/visualizer/visualizer_screen.dart#L1324-L1325) | auto-brightness floor | — | n/a |
| `0.40–0.75` | ista | auto-brightness ceiling | — | n/a |
| `0.85/0.95/1.0` | [visualizer_screen.dart:1221-1225](../../lib/features/visualizer/visualizer_screen.dart#L1221-L1225) | `_deviceBrightnessFactor` (low/mid/high) | — | n/a |
| `0.60` | [visualizer_screen.dart:1207](../../lib/features/visualizer/visualizer_screen.dart#L1207) | ročna svetlost × `_maxBrightness` | — | n/a |
| `90 s` | [visualizer_screen.dart:1305](../../lib/features/visualizer/visualizer_screen.dart#L1305) | interval ponovnega izračuna capa | — | n/a |

### 5.4 Fazni in stride pragovi

| Vrednost | Kje | Kaj | Živo | Spec |
|---|---|---|---|---|
| `0.18` | [visualizer_effects.dart:486](../../lib/features/visualizer/visualizer_effects.dart#L486) | `_phaseProximity` | `se_phase_proximity` NULL | n/a |
| `0.25` | [visualizer_effects.dart:844](../../lib/features/visualizer/visualizer_effects.dart#L844) | `_phaseGuardProx` | **0.15** | n/a |
| `true` | [visualizer_effects.dart:843](../../lib/features/visualizer/visualizer_effects.dart#L843) | `_phaseGuardEnabled` | **1** | n/a |
| `560.0` | [visualizer_effects.dart:477](../../lib/features/visualizer/visualizer_effects.dart#L477) | `_strideBandMinMs` (meja N=1→2 ≈120 BPM) | NULL | n/a |
| `40.0` | [visualizer_effects.dart:477](../../lib/features/visualizer/visualizer_effects.dart#L477) | `_strideHystMs` (mrtvi pas ~100–120 BPM) | NULL | n/a |
| `380.0` | [visualizer_effects.dart:1117](../../lib/features/visualizer/visualizer_effects.dart#L1117) | `_gridQuantMinMs` | NULL | n/a |
| `0.40` | [visualizer_effects.dart:1118](../../lib/features/visualizer/visualizer_effects.dart#L1118) | `_gridQuantMargin` | NULL | n/a |
| `2` | [visualizer_effects.dart:779](../../lib/features/visualizer/visualizer_effects.dart#L779) | `_colorAnchorMinStride` | — | n/a |

### 5.5 Prag "močnega" beata (P0 bypass)

| Vrednost | Kje | Kaj | Živo | Spec |
|---|---|---|---|---|
| `0.78` | [visualizer_effects.dart:1059](../../lib/features/visualizer/visualizer_effects.dart#L1059) | `_strongOsfThresh` | `se_strong_osf` NULL | n/a |
| `0.40` | [visualizer_effects.dart:1063](../../lib/features/visualizer/visualizer_effects.dart#L1063) | `_strongConfThresh` (znižano z 0.55) | NULL | n/a |
| `0.30` | [visualizer_effects.dart:1064](../../lib/features/visualizer/visualizer_effects.dart#L1064) | `_strongSubBassThresh` | NULL | n/a |

### 5.6 Never-freeze / watchdog

| Vrednost | Kje | Kaj | Živo | Spec |
|---|---|---|---|---|
| `true` | [visualizer_effects.dart:617](../../lib/features/visualizer/visualizer_effects.dart#L617) | `_watchdogEnabled` | NULL ⇒ true | n/a |
| `7000` | [visualizer_effects.dart:618](../../lib/features/visualizer/visualizer_effects.dart#L618) | `_watchdogMaxHoldMs`, clamp [3000, 20000] | **4500** | n/a |
| `0.25` | [visualizer_effects.dart:1048](../../lib/features/visualizer/visualizer_effects.dart#L1048) | `_freezeEscapeEnergyThresh` | NULL | n/a |
| `6000/2000/24000` | [textural_novelty.dart:201-203](../../lib/audio/textural_novelty.dart#L201-L203) | `minHoldMs`/`takeoverHoldMs`/`maxHoldMs` | — | n/a |
| `8000` | `_droughtThresholdMs`, [session_event_logger.dart](../../lib/core/session_event_logger.dart) | prag za `swap_drought` | — | n/a |

### 5.7 Detekcija sekcij in kadenca

| Vrednost | Kje | Kaj | Spec |
|---|---|---|---|
| `1.8 / 3.0` | [swap_cadence.dart:51-52](../../lib/features/visualizer/swap_cadence.dart#L51-L52) | `_raiseToHalfTime` / `_raiseToBarOnly` | n/a |
| `2.2 / 1.2` | [swap_cadence.dart:55-56](../../lib/features/visualizer/swap_cadence.dart#L55-L56) | `_lowerToHalfTime` / `_lowerToFull` | n/a |
| `4000` | [swap_cadence.dart:44](../../lib/features/visualizer/swap_cadence.dart#L44) | `_densityWindowMs` | n/a |
| `800` | [swap_cadence.dart:63](../../lib/features/visualizer/swap_cadence.dart#L63) | `_minHoldMs` | n/a |
| `240.0` | [swap_cadence.dart:68](../../lib/features/visualizer/swap_cadence.dart#L68) | `_bpmCapHalfTime` | n/a |
| `0.60 / 3.0` | [visualizer_effects.dart:1041-1042](../../lib/features/visualizer/visualizer_effects.dart#L1041-L1042) | `_presenceDampThresh` / `Scale` (do 2.8×) | n/a |

### 5.8 Flash efekt

| Vrednost | Kje | Kaj | Živo | Spec |
|---|---|---|---|---|
| `2` | [visualizer_effects.dart:2703](../../lib/features/visualizer/visualizer_effects.dart#L2703) | `_toggleEveryNBeats`, clamp [1,8] | `fe_flash_every_n` NULL | n/a |
| `700` | [visualizer_effects.dart:2706](../../lib/features/visualizer/visualizer_effects.dart#L2706) | `_minToggleGapMs`, **clamp [334, 5000]** | NULL | n/a |
| `true` | [visualizer_effects.dart:2721](../../lib/features/visualizer/visualizer_effects.dart#L2721) | `_trustGateEnabled` — komentar pravi "BEFORE STORE SHIP revert to false" | `fe_trust_gate` NULL ⇒ **ostane true** | n/a |
| `1500` | [visualizer_effects.dart:2721](../../lib/features/visualizer/visualizer_effects.dart#L2721) | `_untrustedGapMs` | NULL | n/a |
| `9.0` | [visualizer_effects.dart:2837](../../lib/features/visualizer/visualizer_effects.dart#L2837) | afterglow decay k (~250 ms rep) | — | n/a |
| `0.85 / 0.40–0.65` | [visualizer_effects.dart:2851](../../lib/features/visualizer/visualizer_effects.dart#L2851) | `_peakHold` drop / normal | — | n/a |
| `0.12` | [visualizer_effects.dart:2856](../../lib/features/visualizer/visualizer_effects.dart#L2856) | delež barve A v beli | — | n/a |
| `1500` | [visualizer_effects.dart:2755](../../lib/features/visualizer/visualizer_effects.dart#L2755) | silence watchdog ⇒ svetilka ugasne | — | n/a |

### 5.9 ColorSafety

| Vrednost | Kje | Kaj | Spec |
|---|---|---|---|
| `0.04` | [color_safety.dart:51](../../lib/common/color_safety.dart#L51) | `defaultClampAmount` ⇒ kanali ≤ 245 | n/a |
| `0.92` | [color_safety.dart:55](../../lib/common/color_safety.dart#L55) | `defaultSaturationCap` | n/a |
| `0.85` | [color_safety.dart:59](../../lib/common/color_safety.dart#L59) | `coldSaturationCap` (hladni pas) | n/a |
| `0.70` | [color_safety.dart:63](../../lib/common/color_safety.dart#L63) | `softKneeSaturation` | n/a |
| `0.40` | [color_safety.dart:67](../../lib/common/color_safety.dart#L67) | `valueCompensation` | n/a |
| `175–280°` | [color_safety.dart:71-72](../../lib/common/color_safety.dart#L71-L72) | hladni pas (cyan→violet) | n/a |

### 5.10 Nativni DSP in omrežje

| Vrednost | Kje | Kaj | Spec |
|---|---|---|---|
| `512` | [AudioReactivePlugin.kt:39](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L39) | `fftSize` | n/a |
| `48000` | [AudioReactivePlugin.kt:35](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L35) | `sampleRate` | n/a |
| `30/60/60` | [quality_profile.dart:24-29](../../lib/audio/quality_profile.dart#L24-L29) | `featureHz` safe/balanced/high | n/a |
| `2048` | [AudioReactivePlugin.kt](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt) | sub-bass FFT, vsak 3. frame (~15 Hz) | n/a |
| `0–250 ms` | [AudioReactivePlugin.kt:1389](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1389) | clamp `captureLatencyMs` | n/a |
| `40.0` | [visualizer_effects.dart:1087](../../lib/features/visualizer/visualizer_effects.dart#L1087) | `_systemLatencyMs` | n/a |
| `20.0` | [visualizer_effects.dart:1097](../../lib/features/visualizer/visualizer_effects.dart#L1097) | `_psScheduleBiasMs`, clamp [−20, 30] | n/a |
| `38.0` | [visualizer_effects.dart:1092](../../lib/features/visualizer/visualizer_effects.dart#L1092) | `_psFireWindowWidthMs` | n/a |
| `4000.0` | [clock_sync.dart:25](../../lib/audio/clock_sync.dart#L25) | `ClockSync._windowMs` | n/a |
| `4000` | [visualizer_screen.dart:345](../../lib/features/visualizer/visualizer_screen.dart#L345) | `_gridStaleMs` | n/a |
| `30000` | [visualizer_screen.dart:354](../../lib/features/visualizer/visualizer_screen.dart#L354) | `_gridCoastMs` | n/a |
| `5 s / 2 min` | [visualizer_screen.dart:379-380](../../lib/features/visualizer/visualizer_screen.dart#L379-L380) | `_heartbeatTimeout` / `_hostGoneTimeout` | n/a |
| `1500 / 500` | [visualizer_screen.dart:438-439](../../lib/features/visualizer/visualizer_screen.dart#L438-L439) | `_audioStallMs` / `_stallHeartbeatMs` | n/a |
| `120 ms` | [basic_show.dart:36](../../lib/audio/basic_show.dart#L36) | `leadMs`, clamp [80, 300] | n/a |

---

## 6. Live / performance pregled

### 6.1 Ali render zanka alocira objekte na frame?

**DA, a različno po efektih.**

`SwapEffect.paint` ([:2058-2087](../../lib/features/visualizer/visualizer_effects.dart#L2058-L2087)) — **lahek**:
`_fillPaint` je polje, ne alocira se. Na frame nastanejo `Offset.zero & s` (`Rect`),
in ob pulzu `Color.lerp(...)` ali `HSVColor.fromColor` v
`brightenPreservingSaturation` ([color_safety.dart:108-119](../../lib/common/color_safety.dart#L108-L119)).
Ker je `se_pulse_gain = 0`, se ta veja v produkciji ne izvaja — ostane 1 `Rect` na frame.
Zanemarljivo.

`PulseEffectV2.paint` ([:2357-2453](../../lib/features/visualizer/visualizer_effects.dart#L2357-L2453)) — **težak**:
* [:2381-2385](../../lib/features/visualizer/visualizer_effects.dart#L2381-L2385) — `ui.Gradient.radial` + 2 `Color` + 1 `List` na frame, ko `_impactFlash > 0.01`
* [:2439-2449](../../lib/features/visualizer/visualizer_effects.dart#L2439-L2449) — **na val na frame**: `ui.Gradient.radial` (native shader), 3× `withValues()`, 2 literal `List`
* `_maxWaves` do 3 ⇒ do ~3 shaderjev + 9 Color + 6 List + closure v `removeWhere` na frame
* Pri 120 Hz je to ~1440 shader alokacij/s. Kandidat za GC jitter.

`FlashEffect.paint` ([:2824-2879](../../lib/features/visualizer/visualizer_effects.dart#L2824-L2879)) — **srednje**:
`_blackPaint`/`_flashPaint` sta polji; `Color.lerp` + `withValues` na frame, ko sveti.
`TextPainter` je predpomnjen po kvantiziranem alfa (`_brandAlphaQ`) — dobro rešeno
([:2887-2919](../../lib/features/visualizer/visualizer_effects.dart#L2887-L2919)).

**Blažilec**: idle throttle na ~4 fps med tišino in pri `basic`
([visualizer_screen.dart:776](../../lib/features/visualizer/visualizer_screen.dart#L776)) +
`RepaintBoundary` ([:3586](../../lib/features/visualizer/visualizer_screen.dart#L3586)).
V terenski telemetriji sta `frame_p95_ms` in `frame_drop_pct` za 1.5.1 **NULL**,
torej to ni izmerjeno na trenutnem buildu.

### 6.2 Ali DSP teče v ločenem isolate/threadu?

**Deljeno — nativni del da, Dart del NE.**

* **Nativno**: `processAudioLoop()` na lastni niti z `Thread.MAX_PRIORITY`
  ([AudioReactivePlugin.kt:611-613](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L611-L613)). FFT, OSF, PLL so tam. Dobro.
* **Dart**: `eventSink?.success(event)` se objavi na `mainHandler`
  ([:1063](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1063)),
  EventChannel dostavi v **glavni Dart isolate**. Tam teče
  `AudioAnalyzer.analyze()` ([audio_analyzer.dart:814](../../lib/audio/audio_analyzer.dart#L814), 2019 vrstic)
  z vsemi ~50 moduli, `BeatClock`, `UnifiedBeatChain`, `ColorMetronome`,
  celoten `SwapEffect.onAnalyzedAudio` (~470 vrstic odločitev) — **vse na UI niti**,
  do 60×/s, poleg izrisa.
  Nikjer v `lib/` ni `Isolate.spawn` ali `compute()` — preveril z
  `grep -rn "Isolate|compute\(" lib/audio/ lib/features/visualizer/visualizer_screen.dart`.

**Posledica**: vsak zastoj v DSP neposredno izpusti render frame in obratno.
Zaenkrat ni izmerjeno kot problem, ker je koda skalarna in poceni, a ni strukturne varovalke.

### 6.3 Dejanska hop velikost in latenca analize

```
Hop = 512 vzorcev / 48 000 Hz = 10,67 ms  (BREZ prekrivanja — read(fftSize) na iteracijo)
```
[AudioReactivePlugin.kt:710-714](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L710-L714)

Razčlenitev latence (Android, `balanced`, 60 Hz zaslon):

| Člen | ms | Vir |
|---|---|---|
| HAL vhod (mikrofon → AudioRecord) | 20–150 tipično, clamp 250 | `updateCaptureLatency()` [:1377-1390](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1377-L1390) |
| Zbiranje okvirja (512 vzorcev) | 10,67 | hop |
| Sredina Hann okna | 5,33 | pol okna |
| FFT + pasovi + OSF + PLL | ~0,3–1 | `avgDspMs` v telemetriji |
| `featureHz` kvantizacija | 0–16,67 (pri 60 Hz) | [:865](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L865) |
| mainHandler.post + EventChannel | ~1–5 | platform channel |
| Dart analiza + odločitev | ~1–3 | isti isolate |
| Čakanje na vsync | 0–16,67 (60 Hz) / 0–8,33 (120 Hz) | `createTicker` |
| Kompozicija + panel | ~16–33 | Flutter pipeline |

**Latenca analize brez HAL: ~35–60 ms.** Z HAL: **~55–210 ms.**

Kompenzacija: nativni `tOut = now − captureLatencyMs` odšteje HAL
([:871](../../android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L871)),
Dart `_systemLatencyMs = 40` + `_psScheduleBiasMs = 20` pa strelja 60 ms vnaprej.
Za neprijavljeni ostanek obstaja loopback kalibracija
([latency_calibration.dart:1-20](../../lib/audio/latency_calibration.dart#L1-L20)),
stikalo `se_lat_cal_enabled`.

### 6.4 `DateTime.now()` ali nesejan `Random()` v render poti?

**`DateTime.now()`: DA, en primer v `paint()`.**

[visualizer_effects.dart:2372](../../lib/features/visualizer/visualizer_effects.dart#L2372)
znotraj `PulseEffectV2.paint`:

```dart
final nowMs = DateTime.now().millisecondsSinceEpoch;
```

`paint()` že prejme `deltaTimeMs`, `_spawnWave` pa shrani `wave.startMs` iz
`onAnalyzedAudio`-jevega `nowMs` — torej iz druge časovne baze. Napaka v starosti vala je
razlika med tema dvema urama. Ni katastrofalno (obe sta wall-clock ms), a je kršitev
konvencije "injected time" iz `CLAUDE.md`, zaradi česar val ni deterministično testabilen.

`SwapEffect.paint` in `FlashEffect.paint` sta čista — uporabljata samo `deltaTimeMs`.

`visualizer_screen.dart` ima ~25 klicev `DateTime.now()`, a **v render tickerju ne za čas
animacije**: ticker uporablja `elapsed.inMicroseconds`
([:679](../../lib/features/visualizer/visualizer_screen.dart#L679)).
`DateTime.now()` v tickerju je samo na host-stall heartbeat poti
([:743](../../lib/features/visualizer/visualizer_screen.dart#L743)) in za grid tick —
tam je wall-clock pravilna izbira, ker se primerja z uro gosta.

**`Random()`: NE v render poti.** Edini `Random()` v `lib/audio/` je
[simulated_audio_source.dart:12](../../lib/audio/simulated_audio_source.dart#L12) — testni vir.
V `visualizer_effects.dart` ni nobenega. Vsa variacija valov je deterministična iz avdia,
kar je izrecno dokumentirano ([:2137-2140](../../lib/features/visualizer/visualizer_effects.dart#L2137-L2140))
in je pravilna odločitev za sinhrono množico.

### 6.5 Faza: sidro ali akumulacija?

**AKUMULACIJA** — [beat_clock.dart:490](../../lib/audio/beat_clock.dart#L490):

```dart
final periodMs = 60000.0 / _bpm;
_prevPhase = _phase;
_phase += dt / periodMs;
```

Nato se dodajo tri korekcije:
* `_phase += err * steer * phaseCorrGainMult` — native PLL steering ([:502](../../lib/audio/beat_clock.dart#L502))
* `_phase += phaseError * corrStrength * phaseCorrGainMult` — onset korekcija ([:560](../../lib/audio/beat_clock.dart#L560))
* `_phase += gridPhaseBias.phaseStep(...)` — integralna noga ([:567-572](../../lib/audio/beat_clock.dart#L567-L572))

in ovoj ([:576-577](../../lib/audio/beat_clock.dart#L576-L577)).

To je **flywheel/PLL** zasnova, ne sidro. Posledice:
* Faza drifta med `dt` vzorci; napaka je odvisna od zgodovine, ne od absolutnega časa.
* Dve napravi z isto glasbo se **ne** zbližata sami od sebe — vsaka akumulira svojo fazo.
  Zato obstaja grid sync (§6.6).
* `_beatInBar` / `_barIndex` sta števca, ne izpeljanki iz sidra
  ([:591-597](../../lib/audio/beat_clock.dart#L591-L597)); en zgrešen beat trajno premakne
  položaj takta, dokler ne pride do re-anchoringa ([:720](../../lib/audio/beat_clock.dart#L720)).

Izjema: **`BasicShow` je sidrni sistem** — cue ima absoluten `atMs` in
`frame(hostMs)` ga izračuna iz ure ([basic_show.dart:124-137](../../lib/audio/basic_show.dart#L124-L137)).
"A retained event is immutable: a new tempo never moves an announced flash"
([basic_show.dart:5](../../lib/audio/basic_show.dart#L5)). To je pravilna zasnova — a je izklopljena.

### 6.6 Skupna sinhronizirana ura?

**DA, dve neodvisni implementaciji, obe delujoči.**

1. **`SessionClock`** ([session_clock.dart:3-6](../../lib/audio/session_clock.dart#L3-L6)) —
   procesno-lokalna monotona ura (`Stopwatch`). Ni med napravami.

2. **`ClockSync`** ([clock_sync.dart](../../lib/audio/clock_sync.dart)) — enosmerna ocena:
   `delta = localRecv − hostSend`; offset = **minimum** delte v drsečem 4 s oknu
   ([:25](../../lib/audio/clock_sync.dart#L25), [:47-56](../../lib/audio/clock_sync.dart#L47-L56)).
   Brez ping-ponga, jaha na obstoječih `syncTick` paketih.
   `hostTime(localMs) => localMs − _offsetMs` ([:61](../../lib/audio/clock_sync.dart#L61)).

3. **`TimeSync`** ([time_sync.dart](../../lib/audio/time_sync.dart)) — ping-pong (t0/t1/t2)
   za `BasicShowLink` ([basic_show_link.dart:102-103](../../lib/audio/basic_show_link.dart#L102-L103)).
   Ločena pot, ker je BasicShow ločen protokol.

`BasicShowLink.hostTime` ima dodatno monotono varovalko:
`if (estimate > _highestHostMs) _highestHostMs = estimate` — slew ure ne sme
ponoviti končane tranzicije ([basic_show_link.dart:38-43](../../lib/audio/basic_show_link.dart#L38-L43)). Lepo.

### 6.7 Se cueji razporejajo v prihodnost ali izvajajo takoj?

**Odvisno od poti — in aktivna pot izvaja TAKOJ.**

| Pot | Vedenje | Dokaz |
|---|---|---|
| `SwapEffect` reaktivni gauntlet (**AKTIVNO**) | Takoj: `_showing = !_showingA` v istem frameu kot odločitev | [:1466](../../lib/features/visualizer/visualizer_effects.dart#L1466) |
| Pre-scheduling znotraj `SwapEffect` | Pol-sistem: streljanje `_systemLatencyMs` **pred** predvidenim beatom, a še vedno takojšnja izvedba | [:1080-1097](../../lib/features/visualizer/visualizer_effects.dart#L1080-L1097) |
| Phase guard park | Odlog do naslednjega roba mreže, ne do absolutnega časa | [:1845-1872](../../lib/features/visualizer/visualizer_effects.dart#L1845-L1872) |
| Klientski grid tick | Razporejeno: `_clientSwapScheduler.currentSwapIndex(hostNow)` — barva je čista funkcija indeksa | [:2789-2800](../../lib/features/visualizer/visualizer_screen.dart#L2789-L2800) |
| **`BasicShow` (NEAKTIVNO)** | **Pravo razporejanje**: `BasicCue(id, atMs, durationMs, from, to, pulse)` z `atMs = nowMs + msToNextBeat − captureAge`, `leadMs` 120 ms | [basic_show.dart:95-107](../../lib/audio/basic_show.dart#L95-L107) |

`BasicShow` je edini pravi `startAt` sistem in je ravno tisti, ki je izklopljen.
Gost celo prilagodi `leadMs` p95 RTT-ju gostov + 54 ms
([basic_show_link.dart:85-86](../../lib/audio/basic_show_link.dart#L85-L86)) — pravilna zasnova,
neuporabljena.

### 6.8 Kaj se zgodi ob izgubi omrežja za 5 s?

Sledenje kodi za **klienta** (`VisualizerRole.client`), kjer je vpliv največji:

**t = 0 s** — zadnji `syncTick`. `_resetHeartbeatTimeout()`
([:1454-1482](../../lib/features/visualizer/visualizer_screen.dart#L1454-L1482)) je postavil
`_heartbeatTimeoutTimer` na 5 s in zabeležil `_lastPacketReceivedMs`.

**t = 0–4 s** — `_gridFresh` je `true` ([:2772-2776](../../lib/features/visualizer/visualizer_screen.dart#L2772-L2776)).
`_gridMeasurable` je `true` (`ageMs ≤ _gridCoastMs = 30 000`).
Render ticker še naprej kliče `_handleClientGridTick(eff)` vsak frame
([:769-773](../../lib/features/visualizer/visualizer_screen.dart#L769-L773)).
`_clientSwapScheduler.currentSwapIndex(hostNow)` **ekstrapolira** zadnjo mrežo naprej.
**Slika se normalno menja, uporabnik ne opazi ničesar.** `ClockSync` offset ostane zadnji znani.

**t = 4 s** — `_gridFresh` postane `false`. Edina posledica: spread telemetrija se neha
beležiti, da ne onesnaži baseline. `_gridActive` je še vedno `true` (vezan na
`_gridMeasurable`, ne na `_gridFresh` — [:2781](../../lib/features/visualizer/visualizer_screen.dart#L2781)).
**Slika se še vedno menja.**

**t = 5 s** — `_heartbeatTimeoutTimer` sproži
([:1470-1481](../../lib/features/visualizer/visualizer_screen.dart#L1470-L1481)):
* `setState(() => _isConnectionLost = true)` — pokaže se overlay "izgubljena povezava"
* `logConnectionEvent('disconnected', detail: 'heartbeat_timeout')`
* `_scheduleAutoRejoin()` — tihi ponovni join z eksponentnim backoffom
  ([:1487-1500](../../lib/features/visualizer/visualizer_screen.dart#L1487-L1500))
* `_connectionLostTimer = Timer(2 min, …)` za `_isHostGone`

**Odgovor na vprašanje**: pri točno 5 s se **svetlobna predstava ne prekine**.
Mreža coasta do 30 s, barva se še naprej menja v koraku z zadnjo znano gostovo mrežo.
Vidna sprememba je samo UI overlay. Faze ni treba vnovič sinhronizirati, ker
`currentSwapIndex` deluje iz deljene ure, ne iz štetja paketov.

Če se povezava vrne pred 30 s: `_resetHeartbeatTimeout()` počisti overlay, resetira
`_lastReceivedSequence` in `_packetLossCount`. `_gridSeedIndex` ima forward-only varovalko
([:2795-2799](../../lib/features/visualizer/visualizer_screen.dart#L2795-L2799)), da jitter ure
ne zavrti A/B nazaj.

Po 30 s: `_gridMeasurable` pade, `_gridActive` postane `false`,
`SwapEffect.followerMode` pa ostane `true` za klienta
([:3272](../../lib/features/visualizer/visualizer_screen.dart#L3272)).
**Tu je tveganje**: v `followerMode` `onAnalyzedAudio` takoj vrne
([:1580-1582](../../lib/features/visualizer/visualizer_effects.dart#L1580-L1582)) in edini vir
menjav je `applyHostSwap`, ki ga ni. Klient bi obstal na eni barvi.
Nisem našel kode, ki bi po izteku coasta `followerMode` vrnila na `false` —
`grep -n "followerMode" visualizer_screen.dart` da samo nastavitev ob gradnji efekta.
**Tega nisem uspel dokončno ovreči; glej vprašanje Q-4.**

Za **gosta** brez avdio okvirjev: stall heartbeat re-oddaja `syncTick` vsakih 500 ms po
1500 ms tišine ([:738-753](../../lib/features/visualizer/visualizer_screen.dart#L738-L753)),
tako da se skupina ne zamrzne.

---

## 7. Vrzeli in prioritizacija

| ID | Zahteva (§) | Stanje | Vpliv na uporabnika | Zahtevnost | Prioriteta |
|---|---|---|---|---|---|
| **G-1** | §11 omejevalnik kot zadnji korak | MANJKA | Fotosenzitivno tveganje; brez varovalke lahko remote config ali nova veja proizvede >3 blisk/s | **S** | **P0** |
| **G-2** | §11 max 3 bliski / 1 s | KRŠENO (izmerjeno 4 v 879 ms na 1.4.9; 3 v 659 ms na 1.5.1) | Enako kot G-1, potrjeno na terenu | **S** (pokrito z G-1) | **P0** |
| **G-3** | §11 prepoved nasičene rdeče | MANJKA za Custom paleto | Uporabnik izbere `#FF0000`, dobi utripajočo nasičeno rdečo | **S** | **P0** |
| **G-4** | Menjava barve = luminančni blisk | NASPROTUJE — koda predpostavlja ΔL=0 pri 4/6 palet z ΔL ≥ 0.10 | Napačna utemeljitev praga 250 ms; podcenjeno tveganje | **S** | **P0** |
| **G-5** | `se_beat_refractory=0` izklopi edino omejitev v `_commitUnifiedSwap` | NASPROTUJE — varnost je remote-tunable brez kodnega dna | Ena SQL vrstica lahko odstrani zadnjo omejitev | **S** | **P0** |
| **G-6** | §? Slojni model L0–L3 | MANJKA (A-GAP-1) | Ni akcentnega sloja, ni FX sloja; pulz in barva se pobijata (97 % parkiranih menjav pojedenih) | **L** | **P1** |
| **G-7** | Cueji razporejeni v prihodnost | DELNO — `BasicShow` obstaja, a je OFF; aktivna pot izvaja takoj | Med napravami ostane razpršenost latenc; grid sync to reši samo v skupinskem načinu | **M** | **P1** |
| **G-8** | Faza iz sidra | NASPROTUJE — `_phase += dt/periodMs` | Solo naprave se ne uskladijo brez omrežja; drift se akumulira | **L** | **P1** |
| **G-9** | Mrtvi vzvodi: `MainBeatGate.allow()`, `BeatTwinDetector`, `SignalMemory` nikoli brani | MANJKA (dead code) | Trije dokumentirani varovalni mehanizmi, ki jih ni v poti | **S** | **P2** |
| **G-10** | Latenca v `PulseEffectV2` iz `DateTime.now()` v `paint()` | NASPROTUJE konvenciji | Nedeterministično, ni offline testabilno | **S** | **P2** |
| **G-11** | Alokacije shaderjev na frame v `PulseEffectV2` | DELNO | Do ~1440 `ui.Gradient.radial`/s pri 120 Hz; možen GC jitter | **M** | **P2** |
| **G-12** | Dart DSP na UI isolate | DELNO | Vsak zastoj DSP izpusti frame in obratno | **L** | **P2** |
| **G-13** | Senzorji (fuzija) | MANJKA — samo accelerometer v `BarsEffect` | Ni ambientne kompenzacije svetlosti, ni orientacije | **M** | **P3** |
| **G-14** | `fe_trust_gate` komentar "revert before store ship" neizpolnjen | DELNO | Stikalo je `NULL` ⇒ ostane `true`; ni jasno, ali je namerno | **S** | **P3** |
| **G-15** | `CLAUDE.md` trdi "ColorSafety clamp at painter seam" — v kodi je pri viru | Dokumentacijska napaka | Zavaja pri prihodnjem delu na varnosti | **S** | **P3** |

---

## 8. Načrt sprememb (P0 in P1)

Vodilo: **ena nova datoteka, en klicni mesto.** Prepis aplikacije ni potreben in ga ne
predlagam — obstoječi pipeline je dober, manjka mu samo zadnji varovalni korak.

### 8.1 P0 — `FlashLimiter` (pokriva G-1, G-2, G-3, G-4, G-5)

**Nova datoteka**: `lib/features/visualizer/flash_limiter.dart` (~90 vrstic, čisti Dart)

```dart
/// Zadnji korak render verige. Šteje luminančne prehode v drsečem 1 s oknu
/// (WCAG 2.3.1) in vrne barvo, ki jo je varno izrisati.
class FlashLimiter {
  FlashLimiter({this.maxFlashesPerSecond = 3, this.deltaLThreshold = 0.10});

  final int maxFlashesPerSecond;
  final double deltaLThreshold;

  /// Vrne barvo za izris. Ko bi [wanted] pomenil blisk čez proračun,
  /// vrne zadnjo izrisano barvo (zadržanje), ne črne — never-freeze velja.
  Color admit(Color wanted, int nowMs);

  /// True, ko bi bil [wanted] zavrnjen. Za telemetrijo in teste.
  bool wouldBlock(Color wanted, int nowMs);

  /// Relativna luminanca po sRGB formuli WCAG. @visibleForTesting
  static double relativeLuminance(Color c);

  /// R/(R+G+B) >= 0.8 — WCAG definicija nasičene rdeče. @visibleForTesting
  static bool isSaturatedRed(Color c);

  void reset();
  void applyRemoteConfig(Map<String, dynamic> cfg); // fl_enabled, fl_max_per_s, fl_delta_l
}
```

**Dotakne se**:
* `lib/features/visualizer/flash_limiter.dart` — nova
* `lib/features/visualizer/visualizer_painter.dart` — **edino** klicno mesto:

```dart
// visualizer_painter.dart:22 — zadnji korak, kot zahteva spec
@override
void paint(Canvas canvas, Size size) {
  final colorA = limiter.admit(colors.first, SessionClock.nowMs);
  final colorB = colors.length > 1
      ? limiter.admit(colors[1], SessionClock.nowMs)
      : colorA;
  currentEffect?.paint(canvas, size, colorA, colorB, settings, deltaTimeMs);
}
```

Ker vsi efekti rišejo skozi ta painter, en klic pokrije `SwapEffect`, `PulseEffectV2`,
`BarsEffect` **in** `FlashEffect` hkrati. To je root-cause popravek, ne zaplata po vejah.

* `lib/core/dsp_params.dart` — 3 novi ključi (`fl_enabled`, `fl_max_per_s`, `fl_delta_l`)
* `supabase/dsp_config_2026_09_13_flash_limiter_migration.sql` — 3 stolpci

**Nasičena rdeča (G-3)**: `admit()` ob `isSaturatedRed(wanted) && isSaturatedRed(prev) == false`
zniža nasičenost pod 0.8 prek `ColorSafety` — hue ostane, samo R-delež pade.
Alternativa (manj kode): v `resolveColors` ([models.dart:132-139](../../lib/common/models.dart#L132-L139))
zavrni Custom barve z R/(R+G+B) ≥ 0.8 že pri izbiri. **Priporočam to** — prepreči
problem namesto da ga popravlja vsak frame.

**Kako se testira** — `test/features/visualizer/flash_limiter_test.dart`, čisti Dart,
brez naprave in glasbe:
1. `relativeLuminance` proti znanim vrednostim (`#000000` → 0.0, `#FFFFFF` → 1.0, `#CCFF00` → 0.844)
2. 4 menjave Mono v 800 ms ⇒ 4. je zavrnjena, izpis ostane pri 3.
3. 3 menjave v 999 ms ⇒ vse sprejete; 4. pri 1001 ms ⇒ sprejeta (okno je zdrsnilo)
4. Barča par (ΔL = 0.008) pri 50 ms ⇒ **nič** ni zavrnjeno (ni blisk)
5. `isSaturatedRed('#FF0000')` ⇒ true; `'#A50044'` ⇒ false
6. Never-freeze: po zavrnitvi nikoli ne vrne črne, vedno prejšnjo barvo
7. **Regresija iz terena**: ponovi zaporedje iz 1.4.9 burst dogodka
   (4 menjave Rush v 879 ms) in preveri, da limiter zadrži četrto

**A/B pričakovanje**: `swap_burst` z `n ≥ 4` pade na 0; `n = 3` ostane.
Skupni `swaps`/beat se ne premakne za več kot ~2 % (bursti so redki: 23 na 3 seje).
Kill: `fl_enabled = 0`.

**Revert**: `update public.dsp_version_config set fl_enabled = 0 where app_version = '1.5.3';`

### 8.2 P0 — popravi trditev v kodi (G-4)

**Dotakne se**: samo komentar + ena konstanta v
[visualizer_effects.dart:1069-1078](../../lib/features/visualizer/visualizer_effects.dart#L1069-L1078).

* Komentar "for *colour* swaps (no luminance change)" zamenjaj z izmerjeno tabelo ΔL iz §4.6.
* `_absoluteMinSwapGapMs` iz `final int = 250` → `VisualStateMachine.kPhotosensitivityFloorMs` (334).
* Komentar "Hard floor enforced on EVERY swap path" popravi — ni res; ali dodaj klic
  v `_commitUnifiedSwap`, da postane res.

Brez novega razreda. Diff ~15 vrstic.

**Testira se**: obstoječi `test/audio/color_metronome_test.dart` in
`test/features/visualizer/phase_guard_test.dart` morata ostati zelena; dodaj en test,
ki zatrdi `_absoluteMinSwapGapMs >= 334`.

### 8.3 P0 — kodno dno pod `se_beat_refractory` (G-5)

**Dotakne se**: [visualizer_effects.dart:1460-1467](../../lib/features/visualizer/visualizer_effects.dart#L1460-L1467),
popravek 3 vrstic:

```dart
void _commitUnifiedSwap(int nowMs, AnalyzedAudio a, {...}) {
  if (!forced && !parked && _visualRefractoryBlocks(nowMs, a)) { _logBlock('rf'); return; }
  // NOVO: kodno dno, ki ga remote config ne more izklopiti.
  if (nowMs - _lastColorSwapMs < _absoluteMinSwapGapMs) { _logBlock('abs'); return; }
  ...
}
```

Isto v `_commitTexturalSwap` in `_commitWatchdogSwap`. Enako v `cm` veji je s tem pokrito,
ker gre skozi `_commitUnifiedSwap`.

**Pozor**: watchdog mora ostati izjema ob `_lastColorSwapMs <= 0` (prvi frame seje) —
sicer se predstava ne prižge. To je edini `forced` primer, ki ga pustimo.

**Testira se**: nov test v `test/features/visualizer/` — 10 zaporednih klicev
`_commitUnifiedSwap` v 100 ms ⇒ največ 1 menjava; `blocks.abs` = 9.

**A/B**: `blocks.abs` mora biti ~0 v normalnem delovanju (limiter §8.1 lovi isto stvar
en sloj višje). Če ni 0, imamo drugo pot, ki je nismo našli.

### 8.4 P1 — L2 pulz iz L0/L1 (G-6, delno)

Najmanjši korak, ki odpravi merjeno škodo (97 % parkiranih menjav pojedenih), ne pa
celotnega slojnega modela:

**Dotakne se**: [visualizer_effects.dart:1509-1527](../../lib/features/visualizer/visualizer_effects.dart#L1509-L1527) —
`_commitUnifiedPulse` naj piše v **svoj** `_lastPulseEventMs`, ne v skupni `_lastVisualEventMs`.
`_visualRefractoryBlocks` dobi parameter, kateri števec bere.

Popravek ~10 vrstic, brez novega razreda. To je predpogoj za pravi L0–L3 model,
ne pa ta model sam.

**Testira se**: obstoječi `phase_guard_test.dart` razširi — parkiran swap, ki mu sledi pulz,
mora še vedno commitati na naslednjem robu mreže.

**A/B**: `blocks.rf` mora ostati 0 tudi, ko `se_beat_refractory` vrnemo na > 0.
Potem lahko refractory spet vklopimo brez izgube barve.

### 8.5 P1 — vklopi `BasicShow` kot razporejevalnik (G-7)

Koda je napisana, testirana in izklopljena. Ne piši nove — **prižgi obstoječo**:

1. Dodaj manjkajoče stolpce v `dsp_version_config` (`basic_show_enabled`, `basic_target_ms`,
   `basic_calm_ms`, `basic_min_gap_ms`, `basic_lead_ms`) — v prod tabeli jih **ni**,
   zato `applyRemoteConfig` nikoli ničesar ne prebere.
2. `basic_show_enabled = 1` na testni verziji, primerjaj `sphase` histogram in `gap_p50`
   proti reaktivni poti.

**Dotakne se**: samo migracija + config. Nič Dart kode.
`FlashLimiter` (§8.1) mora biti zunaj pred tem — `BasicShow` ima svoj `minGapMs` (clamp 600–1500),
kar je varno, a je limiter še vedno zadnja beseda.

### 8.6 Vrstni red implementacije

Vsak korak pusti aplikacijo delujočo in je samostojno revertabilen.

| # | Korak | Zakaj ta vrstni red |
|---|---|---|
| 1 | §8.2 — popravi komentar in `250 → 334` | Ničelno tveganje, takoj odstrani napačno utemeljitev |
| 2 | §8.3 — kodno dno v treh commitih | Zapre B-4 na obstoječi arhitekturi, brez novih datotek |
| 3 | §8.1 — `FlashLimiter` + test + migracija (`fl_enabled = 0`) | Dark launch; koda je notri, vedenje nespremenjeno |
| 4 | `fl_enabled = 1` na terenu | A/B: `swap_burst n≥4` → 0 |
| 5 | §8.4 — loči pulz od menjave | Odpre pot za ponovni vklop `se_beat_refractory` |
| 6 | §8.5 — migracija za `basic_*` stolpce + A/B | Razporejanje v prihodnost, brez nove kode |

Koraka 1–3 sta en APK. Korak 4 je samo SQL. Koraka 5–6 lahko počakata na naslednji cikel.

**Rewrite ni upravičen.** Utemeljitev z dokazi: nativni DSP je čist in na pravi niti;
`ClockSync` in `BasicShow` sta pravilno zasnovana; `ColorSafety` je premišljen;
telemetrijska zanka je izjemna. Manjka en varovalni sloj (~90 vrstic) in trije
majhni popravki. Vse drugo v tem poročilu je P2/P3 higiena.

---

## 9. Odprta vprašanja

1. **Kje je `docs/lighting/svetlobna-pravila.md`?** Brez nje je Korak 3 (30 vprašanj) prazen
   in stolpec "spec" v §5 nedosegljiv. Je v drugem repoju, v `C:\Crowd\webapp`, ali še ni napisana?

2. **Je `se_beat_refractory = 0` mišljeno trajno?** Migracija `kill_beat_refractory` pravi
   "code-side root fix ships in the next APK", a `_beatRefractoryFrac` je v kodi še vedno
   privzeto `0.0` in popravka (parkirani commiti obidejo refractory) nisem našel.
   Je bil izpuščen, ali je `parked: true` na [:1864](../../lib/features/visualizer/visualizer_effects.dart#L1864)
   ta popravek?

3. **`MainBeatGate.allow()`, `BeatTwinDetector`, `SignalMemory` — mrtvi ali parkirani?**
   Vsi trije so instancirani, konfigurirani in resetirani, a njihova odločitvena metoda
   se nikoli ne kliče. Naj jih izbrišem, ali čakajo na ponovni vklop?

4. **Klient po 30 s brez gosta** (`_gridCoastMs` potekel, `followerMode` ostane `true`):
   ali obstaja pot nazaj v reaktivni način, ali klient res obtiči na eni barvi?
   Kode za povrnitev nisem našel — glej §6.8.

5. **`fe_trust_gate`**: komentar na [:2716-2718](../../lib/features/visualizer/visualizer_effects.dart#L2716-L2718)
   pravi "BEFORE STORE SHIP either revert to false OR set fe_trust_gate=0.0".
   Stolpec je `NULL` ⇒ ostaja `true`. Je bila odločitev, da ostane, ali je bilo pozabljeno?

6. **Zakaj stolpcev `basic_*` ni v prod `dsp_version_config`?** `BasicShow.applyRemoteConfig`
   bere `basic_show_enabled`, `basic_target_ms`, `basic_calm_ms`, `basic_min_gap_ms`,
   `basic_lead_ms` — nobenega od teh stolpcev v tabeli ni. Je bila migracija izpuščena,
   ali je modul namerno zamrznjen?

7. **Custom paleta**: ali obstaja UI omejitev pri izbiri barv, ki je nisem našel?
   `resolveColors` sprejme poljuben `Color` brez preverjanja; iskal sem v
   `lib/features/settings/`, a so bile tri datoteke pravkar izbrisane (`git status`: `D`).
   Je izbirnik barv odstranjen?

8. **Je `PulseEffectV2` še v uporabi na terenu?** Vse seje 1.5.x imajo `effect_style = 'basic'`.
   Če je Pulse dejansko mrtev, sta G-10 in G-11 brezpredmetna.

9. **Sta `frame_p95_ms` in `frame_drop_pct` na 1.5.1 `NULL` namerno?** Brez njiju ne morem
   potrditi ali ovreči G-11 (GC jitter iz shader alokacij). Je telemetrija okvirjev
   izklopljena na tem tieru?

10. **Ali obstaja zunanja zahteva po WCAG skladnosti** (App Store review, B2B pogodba,
    prireditveni prostor), ki bi določila, ali je "3 v 659 ms" sprejemljivo?
    Zakonsko ni prepovedano; vprašanje je vaš prag tveganja.

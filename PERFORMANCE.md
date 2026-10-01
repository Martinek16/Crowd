# PERFORMANCE.md

Analiza zmogljivosti, Crowd 1.6.3+69. Ciljna naprava: Samsung SM-G780G
(Exynos 1080, 1080×2400, 120 Hz panel, Mali-G77 MP11).

**Vse številke v tem dokumentu so IZRAČUNANE iz kode (frekvenca × delo na klic),
nobena ni izmerjena na napravi.** Vsaka najdba ima zato predpisan merilni
postopek. Dokler meritve ni, je prihranek ocena.

---

## Povzetek

1. Največji posamezni strošek na UI izolatu je `org_dash_screen`: `setState`
   celotnega 6675-vrstičnega drevesa ~47-krat na sekundo iz avdio toka.
2. Drugi je skriti blagovni znak (`BrandPainter`): `saveLayer` čez cel zaslon pri
   120 Hz IN izklop 4 Hz idle-throttle-a v Basic načinu (~30× več izrisov).
3. `measuredFpsFromFrameTimes` kopira in sortira do 3600 elementov 4-krat na
   sekundo, samo zato da izračuna p95, ki se po prvi minuti ne premakne več.
4. Native DSP izračuna poln 2048-točkovni FFT, da prebere **dva** bina (1 in 2).
5. Gostitelj v skupini pri 8 odjemalcih serializira isti paket 10-krat na tick.
6. `sendNanUdp` blokira Android main thread do 240-krat na sekundo.
7. Native telemetrija `avgDspMs` meri blokirajoči `AudioRecord.read`, ne DSP —
   proračun avdio niti danes ni merljiv. To je prvo, kar je treba popraviti.
8. Dart DSP veriga sama (~50 modulov) je skalarna, brez alokacij v vročih zankah
   in ni problem.

---

## FAZA 1 — Inventar periodičnih poti

### A. Native avdio nit (Kotlin, `recordingThread`)

| Kaj | Frekvenca | Nit | Delo na klic |
|---|---|---|---|
| `AudioReactivePlugin.processAudioLoop` ([AudioReactivePlugin.kt:1097](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1097)) | 93,75 Hz (512 vzorcev @ 48 kHz) | lastna Thread | blokirajoč `AudioRecord.read`, nato `processFrame` |
| `processFrame` ([:905](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L905)) | 93,75 Hz | audio | polnjenje sub-bass ringa (512 iteracij), RMS+Hann (512), FFT 512 (2304 metuljev), 256 sqrt, `computeBands`, `computeSpectralCentroid` (255), `computeMelWeightedOsf` (2×255), `computeSpectralFlux` (255), `updateTempoTracking` (29 resonatorjev) |
| `computeSubBassFromRingBuffer` ([:1174](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1174)) | 31,25 Hz (vsak 3. buffer) | audio | 2048 modulo + 2048 množenj z oknom, poln 2048-točkovni FFT (11264 metuljev), nato **2 bina** |
| `computeBands` ([:1210](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1210)) | 93,75 Hz | audio | `FloatArray(6)` alokacija + ~255 seštevanj |
| `sendFeatureEvent` ([:1290](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1290)) | **46,875 Hz** (glej Fazo 2) | audio → main Handler | `mapOf` s 16 ključi + `bands.toList()` (6 boxanih Float) + `Handler.post` |
| `sendTelemetryEvent` ([:1383](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1383)) | 1 Hz | audio → main | 19-ključni map, `getAudioRoute()`, `isPowerSaveMode()`, `getThermalState()` |
| `updateCaptureLatency` | 1 Hz | audio | `AudioTimestamp` poizvedba |

### B. Dart avdio cevovod (UI izolat, EventChannel callback)

| Kaj | Frekvenca | Nit | Delo na klic |
|---|---|---|---|
| `AudioReactiveBridge.audioEventStream.map` ([audio_reactive_bridge.dart:93](lib/audio/audio_reactive_bridge.dart#L93)) | 46,9 Hz | UI izolat | dekodiran `Map` (16 String ključev + 16 boxanih double + `List` s 6 boxanimi) → `AudioFeatures.fromMap` |
| `AudioAnalyzer.analyze` ([audio_analyzer.dart:882](lib/audio/audio_analyzer.dart#L882)) | 46,9 Hz | UI izolat | ~1200 vrstic skalarne logike: AutoGain, VenueCalibrator, NoiseFloorGate, BeatDetector, BeatClock, PulseDetector, TempoOctaveArbiter, NativeOctaveGuard, HalfTempoGuard, ClarityEstimator, MusicalSection, PipelineWatchdog, AttackDetector. Brez alokacij v zankah (ringi so predalocirani `Float64List`), 2 `pow`, 2 `exp` |
| konstrukcija `AnalyzedAudio` | 46,9 Hz | UI izolat | 1 objekt s ~70 polji |
| `VisualizerScreen._onAnalyzedData` ([visualizer_screen.dart:2363](lib/features/visualizer/visualizer_screen.dart#L2363)) | 46,9 Hz | UI izolat | `GridShadow.onAnalyzed`, `SessionEventLogger.sampleBeat` (~50 imenovanih argumentov, ~60 vej), `GridOffsetProbe.step`, `BetaTelemetryService.onAudioFrame` (~40 akumulatorjev), `applyAnalyzedNoiseGate`, `resolveColors`, `_updateAutoBrightness` (throttle 10 Hz), `effect.onAnalyzedAudio`, ≥3× `DateTime.now()` |
| `SwapEffect.onAnalyzedAudio` ([visualizer_effects.dart:2033](lib/features/visualizer/visualizer_effects.dart#L2033)) | 46,9 Hz | UI izolat | ~600 vrstic: UnifiedBeatChain, ColorMetronome, GridPhaseBias, OnsetPeakGoff, OnsetDensityCadence, BeatDriftMonitor, TexturalNovelty, SwapQualityMonitor, AdaptiveFireLead |
| `BeatClock.accentProfile.onBeat` → `_evaluate` ([accent_profile.dart:382](lib/audio/accent_profile.dart#L382)) | na bit (~2 Hz) | UI izolat | poceni pot; z `ap_comparable=1` pa 4 kandidati × 31 permutacij × 64 zamenjav ≈ 7800 `Random.nextInt` na bit |
| `SilenceDetector.process` | 46,9 Hz do prvega zvoka, potem no-op | UI izolat | 2× `DateTime.now()` dokler je tiho |
| `GroupRepository.observeBasic` (gostitelj) | 46,9 Hz | UI izolat | `DateTime.now()` + `BasicShow.observe` |

### C. Izris (UI izolat)

| Kaj | Frekvenca | Nit | Delo na klic |
|---|---|---|---|
| `_renderTicker` ([visualizer_screen.dart:751](lib/features/visualizer/visualizer_screen.dart#L751)) | 120 Hz (vsak vsync) | UI izolat | frame-time statistika, decay beat-flasha, grid tick gostitelja/odjemalca, idle odločitev; ob ne-idle flip `_repaintNotifier` |
| idle throttle | 4 Hz kadar `_isSilent` ali Basic | — | **izklopljen, ko je `_brandActive`** |
| `VisualizerPainter.paint` → `effect.paint` | do 120 Hz | UI (build) + raster | `shouldRepaint` vedno `true`; SwapEffect: 1 `drawRect` čez zaslon; PulseEffectV2: `drawRect` + do 3 `ui.Gradient.radial` + `drawCircle`, `sqrt`, `pow`, `DateTime.now()` |
| `_BeatFlashPainter` ([visualizer_screen.dart:4348](lib/features/visualizer/visualizer_screen.dart#L4348)) | do 120 Hz ko je intenziteta > 0,001 (Pulse/Flow) | UI + raster | nov `Paint` + `RadialGradient.createShader` + `drawRect` čez zaslon; **brez `RepaintBoundary`** |
| `BrandPainter` ([camera_visible_brand_painter.dart:23](lib/features/visualizer/camera_visible_brand_painter.dart#L23)) | 120 Hz ko `_brandActive` | UI + raster | String ključ + `saveLayer(Offset.zero & size)` čez cel zaslon + `drawPicture` + `restore`, `BlendMode.plus` |
| `Scaffold(backgroundColor: Colors.black)` | vsak izris | raster | poln zaslon pod neprozornim polnilom efekta |
| `_slowTickerTimer` ([:866](lib/features/visualizer/visualizer_screen.dart#L866)) | 4 Hz | UI izolat | `_recomputeBrandActive()` → `measuredFpsFromFrameTimes` (kopija + sort do 3600 elementov), `_slowTicker.value++`, `logFollowerStale` |
| `org_dash_screen._onAnalyzedData` ([org_dash_screen.dart:518](lib/features/group_mode/org_dash_screen.dart#L518)) | 46,9 Hz | UI izolat | konča z `setState(() => _lastAudio = analyzed)` → **rebuild celotnega dashboarda** (483 klicnih mest `context.dp()/sp()` v datoteki) |

### D. Omrežje

| Kaj | Frekvenca | Nit | Delo na klic |
|---|---|---|---|
| Gostitelj `sendSyncPacket` ([group_repository.dart:1330](lib/features/group_mode/group_repository.dart#L1330)) | 30 Hz na bitu / 20 Hz normalno / 8 Hz tišina | UI izolat | 1× `toBytes()` za NAN, nato **še enkrat za vsakega UDP prejemnika** (znotraj `UdpTransport.send`) |
| `WifiAwareChannel.sendNanDataNoWait` | 1× na odjemalca na tick (do 240/s pri 8 odjemalcih @30 Hz) | UI izolat → platform thread | MethodChannel `Map` s 3 ključi; v Kotlinu `InetAddress.getByName` + blokirajoč `socket.send` **na main threadu** |
| `UdpTransport.send` | 1× na unicast prejemnika + 1 broadcast | UI izolat → UDP izolat | `Map` s 4 ključi čez `SendPort` (kopija), v izolatu `InternetAddress(String)` parse na vsak send |
| UDP sprejem | do 3× kopije istega ticka (NAN + unicast + broadcast) | UDP izolat → UI izolat | `Map` s 4 ključi čez `SendPort`, `BinaryPacket.fromBytes`, šele nato dedupe po `sequence` |
| `_basicTimer` ([group_repository.dart:207](lib/features/group_mode/group_repository.dart#L207)) | 25 Hz kadar `basicLink.enabled` | UI izolat | `basicLink.poll` + morebiten paket |
| `_announceTimer` / `_hostHeartbeatTimer` / `_clientTimeoutTimer` | 0,5 Hz / 0,33 Hz / 0,033 Hz | UI izolat | majhno |
| `_heartbeatSendTimer` (odjemalec) | 0,05 Hz | UI izolat | 1 paket |
| `_gridDiagTimer` | 0,33 Hz | UI izolat | telemetrijski zapis |
| `_clientCountTimer` (gostitelj) | 0,5 Hz | UI izolat | `setState` samo ob spremembi |

### E. Senzorji, zaslon, baterija

| Kaj | Frekvenca | Nit | Opomba |
|---|---|---|---|
| `accelerometerEventStream(uiInterval)` ([visualizer_effects.dart:3048](lib/features/visualizer/visualizer_effects.dart#L3048)) | ~15 Hz | platform → UI izolat | prižge se v konstruktorju `BarsEffect` in teče **tudi ko Bars ni aktiven efekt** (efekt ostane v `_effectCache`) |
| `ScreenBrightness.setApplicationScreenBrightness` ([:1588](lib/features/visualizer/visualizer_screen.dart#L1588)) | do 10 Hz, prepuščeno skozi `BrightnessSteps.admit` (eps 0,005) | UI → platform | vsak zapis je `window.setAttributes` → Android traversal |
| `WakelockPlus.enable()` | enkrat na sejo | — | zaslon ostane prižgan |
| `WIFI_MODE_FULL_LOW_LATENCY` + `MulticastLock` ([MainActivity.kt:95](android/app/src/main/kotlin/com/crowd/lightshow/MainActivity.kt#L95)) | med skupinsko sejo | — | Wi-Fi radio brez power-save; nujen za sync, a je največja omrežna baterijska postavka |
| `AudioCaptureService` foreground notification | trajno | — | zanemarljivo |
| Torch (`FlashEffect`) | ob vsakem `paint` | platform | `CameraManager.setTorchMode` |

### F. Zagon

`main()` → `_bootstrap()` ([main.dart:53](lib/main.dart#L53)) pred `runApp` zaporedno awaita:
`SystemChrome.setPreferredOrientations`, `setEnabledSystemUIMode`, `AppInfo.init()`
(platform channel), `SharedPreferences.getInstance()`, `DeviceParamStore.load()`,
`SupabaseService.init()` (`Supabase.initialize` bere persistirano sejo z diska).
Vse to je pred prvim frame-om; splash je zadržan s `FlutterNativeSplash.preserve`.

---

## FAZA 2 — Proračuni

### Avdio

- Perioda DSP bufferja: 512 / 48000 = **10,667 ms**, 93,75 bufferjev/s.
  Celoten `processFrame` mora zaključiti znotraj tega.
- Vrata za emit so `(now - lastFeatureTime) >= (1000 / featureHz)` s **celoštevilskim**
  deljenjem ([AudioReactivePlugin.kt:1059](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1059)).
  Pri `featureHz=60` je prag 16 ms, buffer pa 10,667 ms ⇒ emit na **vsak drugi buffer
  = 46,875 Hz**, ne 60 Hz. Pri `featureHz=45` je prag 22 ms ⇒ vsak tretji buffer
  = 31,25 Hz. Pri `featureHz=30` prag 33 ms ⇒ vsak četrti = 23,4 Hz.
  **Balanced in high profil torej oba dostavljata 46,9 Hz.**
- Ocenjena poraba na buffer (šteta iz kode, ne izmerjena):
  512-točkovni FFT ≈ 2304 metuljev ≈ 23 000 float operacij; magnitude 256 `sqrt`;
  OSF + flux + centroid + bands ≈ 1000 operacij. Skupaj ≈ 30 000 op.
  Na vsak tretji buffer še 2048-točkovni FFT ≈ 11 264 metuljev ≈ 113 000 op
  plus 2048 modulo in 2048 množenj.
  **Amortizirano: ≈ 30 000 + 115 000/3 ≈ 68 000 operacij na buffer.**
  Sub-bass FFT je torej ≈ 56 % amortiziranega dela na avdio niti.
- Koliko od 10,667 ms se dejansko porabi: **ni znano.** `avgDspMs` vzame
  `System.nanoTime()` **pred** blokirajočim `AudioRecord.read`
  ([:1100](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1100)),
  kar je v komentarju tudi priznano. Vrednost je zato ≈ perioda hopa in ne pove nič
  o rezervi. **To je edina manjkajoča številka, brez katere se avdio proračuna ne da
  zapreti.**
- Dart cevovod: 46,9 klicev/s `analyze` + `_onAnalyzedData` + `effect.onAnalyzedAudio`.
  Proračun ni frame-time, ampak 21,3 ms med dvema feature dogodkoma; ker pa vse teče
  na UI izolatu, vsak klic jé iz istih 8,33 ms kot izris.

### UI

- 120 Hz panel (`FlutterDisplayMode.setHighRefreshRate()` v vizualizatorju) ⇒
  **8,33 ms na frame**. Če visoki način ne uspe: 16,7 ms.
- Ticker teče 120×/s; v ne-idle stanju sproži izris 120×/s, čeprav se avdio stanje
  posodablja 46,9×/s. Za Basic in tišino idle throttle spusti na 4 Hz —
  **razen če je `_brandActive`, takrat je 120 Hz** ([:849](lib/features/visualizer/visualizer_screen.dart#L849)).
- Fill rate: 1080×2400 = 2,59 Mpx. Ena polna plast pri 120 Hz = 311 Mpx/s.
  Trenutne polne plasti v Pulse načinu: Scaffold črnina + ozadje efekta +
  do 3 obroči z radialnim gradientom + beat flash gradient + brand `saveLayer`
  ⇒ ~6× overdraw ≈ 1,9 Gpx/s.
- `org_dash_screen`: 46,9 rebuildov/s celotnega drevesa. Vsak `context.dp()` je
  `MediaQuery.sizeOf` lookup; datoteka ima 483 klicnih mest.

### Omrežje

- Paket: 7 B glave + 99 B payloada = **106 B**.
- Gostitelj, 8 odjemalcev, 30 Hz: 8 NAN sendov + 8 unicast + 1 broadcast = 17 sendov/tick
  = 510 sendov/s ≈ **54 kB/s**, od tega 240 MethodChannel klicev/s in
  270 `SendPort` sporočil/s.
- Odjemalec: do 3 kopije na tick ⇒ do 90 paketov/s, vsak gre skozi izolat-hop in
  `BinaryPacket.fromBytes`, preden dedupe zavrže 2/3.
- Feature EventChannel: 16 String ključev (141 znakov) + 11 float64 + 6-elementni
  seznam ⇒ **≈ 351 B na dogodek**, 46,9/s ≈ **16,5 kB/s** in ≈ 40 Dart objektov na
  dogodek (≈ 1900 objektov/s na UI izolatu).

### Baterija

Vrstni red velikosti (ocena, ne meritev): zaslon (AMOLED, svetlo polnilo čez cel
zaslon) >> Wi-Fi brez power-save (`WIFI_MODE_FULL_LOW_LATENCY`, samo skupinski način)
> GPU fill > CPU (Flutter UI izolat) > native DSP > mikrofon > senzor.
`BrightnessSteps` (§18.1-a) je edini obstoječi protiukrep za zaslon in je še
dark-launched (`brt_stepped=0`).

---

## FAZA 3 — Najdbe

Razvrščeno po razmerju prihranek/trud. Prihranki so **ocene iz kode**, dokler
meritev ne pove drugače.

| # | Mesto | Frekvenca | Strošek (ocena) | Vzrok | Predlog | Pričakovan prihranek | Tveganje za vedenje | Trud |
|---|---|---|---|---|---|---|---|---|
| 1 | `processAudioLoop` ([:1100](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1100)) | 93,75 Hz | — | `startDsp = System.nanoTime()` je vzet PRED blokirajočim `read`, zato `avgDspMs` meri periodo hopa | premakni štoparico za `read` ali dodaj drugo polje `dspOnlyMs` | ne prihrani CPU, ampak **odklene vse ostale meritve na avdio niti** | nič vidnega; spremeni pomen telemetrijskega stolpca | XS |
| 2 | `org_dash_screen._onAnalyzedData` ([:562](lib/features/group_mode/org_dash_screen.dart#L562)) | 46,9 Hz | rebuild celotnega 6675-vrstičnega drevesa + do 483 `MediaQuery` lookupov | `setState(() => _lastAudio = analyzed)` | `_lastAudio` → `ValueNotifier<AnalyzedAudio?>`; `_buildMiniViz` in BPM tekst v `ValueListenableBuilder` + `RepaintBoundary`; brez `setState` | največja posamezna postavka na UI izolatu; ocena −60…−80 % build faze v org načinu | nič (isti pikslji, ista frekvenca) | S |
| 3 | `BrandPainter.paint` ([:50](lib/features/visualizer/camera_visible_brand_painter.dart#L50)) | 120 Hz ko aktiven | `saveLayer` čez cel zaslon (2,59 Mpx offscreen) na frame | plast se odpre čez `Offset.zero & size`, čeprav maska pokriva le ~90 % širine × ~30 % višine | shrani pravokotnik ob gradnji maske (`Picture.cullRect`) in kliči `saveLayer(glyphRect, paint)` | offscreen površina −~65 %; GPU čas overlaya −~65 % | nič (isti pikslji) | S |
| 4 | `measuredFpsFromFrameTimes` ([:33](lib/features/visualizer/camera_brand_gate.dart#L33)) | 4 Hz | `List<double>.from(3600)` + `sort` ≈ 42 500 primerjav na klic ⇒ ~170 k primerjav/s + ~115 kB/s smeti | p95 se preračuna od začetka na vsak slow tick | memoiziraj po `frameTimesMs.length` (ko lista doseže 3600, se ne spremeni več) in sortiraj v predalociran `Float64List` scratch | −~170 k primerjav/s, −115 kB/s alokacij | nič (identična vrednost) | XS |
| 5 | `computeSubBassFromRingBuffer` ([:1174](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1174)) | 31,25 Hz | poln 2048-točkovni FFT (≈113 k op) za bina **1 in 2** (`loBin=1`, `hiBin=2`) | FFT izračuna 1024 binov, uporabi 2 | dva Goertzel filtra čez isti okenjeni buffer (≈2×2048×3 ≈ 12 k op); matematično isti DFT koeficient | −~90 % tega bloka ⇒ −~50 % amortiziranega dela avdio niti | float zaokroževanje; vrednost ista do ~1e-6 | M |
| 6 | `_BeatFlashPainter` v `build()` ([:3921](lib/features/visualizer/visualizer_screen.dart#L3921)) | do 120 Hz (Pulse/Flow) | ker ni v `RepaintBoundary`, vsak flash frame ponovno posname display list celotne zgornje plasti Stacka (značke, pike, overlayi) | manjkajoča meja plasti | ovij `ValueListenableBuilder` v `RepaintBoundary` | ponovno snemanje display liste zgornje plasti pade s 120 Hz na 0 | nič (kompozicijski vrstni red se ne spremeni) | XS |
| 7 | `UdpTransport.send` ([:59](lib/core/udp_transport.dart#L59)) + `sendSyncPacket` ([:1388](lib/features/group_mode/group_repository.dart#L1388)) | do 270×/s | `packet.toBytes()` se izvede znova za vsakega prejemnika; `Map` s 4 ključi čez `SendPort`; `InternetAddress(String)` parse v izolatu na vsak send | API sprejema `BinaryPacket`, ne bajtov | dodaj `sendBytes(Uint8List, ...)`; v izolatu cachiraj `InternetAddress` po nizu (max ~16 vnosov) | −~250 serializacij/s in −250 parse/s pri 8 odjemalcih | nič | S |
| 8 | `WifiAwarePlugin.sendNanUdp` ([:615](android/app/src/main/kotlin/com/crowd/lightshow/WifiAwarePlugin.kt#L615)) | do 240/s | blokirajoč `socket.send` + `InetAddress.getByName` na **Android main threadu** — na njem teče Choreographer, ki dostavlja vsync Flutterju | MethodChannel handler privzeto teče na platform threadu | premakni pošiljanje na `HandlerThread`; cachiraj `InetAddress` po peer IP | odstrani do 240 blokirajočih syscallov/s z main threada | nič (pot je že fire-and-forget) | S |
| 9 | `BarsEffect._initSensor` ([:3048](lib/features/visualizer/visualizer_effects.dart#L3048)) | 15 Hz | akcelerometer teče celo sejo, ker efekt ostane v `_effectCache`, tudi ko ni aktiven | naročnina se odpre v konstruktorju, zapre pa šele ob `dispose` | odpri/zapri naročnino v `_updateActiveEffect` (dodaj `onActivate`/`onDeactivate`) | 15 platform dogodkov/s + poraba senzorja, kadar Bars ni prikazan | nizko: ob vrnitvi na Bars se `_xBaseline`/`_yBaseline` ponovno ustalita v ~3 s, enako kot ob prvem prikazu | S |
| 10 | `sendFeatureEvent` ([:1309](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1309)) | 46,9 Hz | ≈351 B/dogodek, ≈40 Dart objektov/dogodek (≈1900 obj/s), 16 UTF-8 ključev v vsakem sporočilu | shema je String→dynamic map | fiksni `DoubleArray(18)` (StandardMessageCodec ima hitro pot → `Float64List` brez boxanja) + ločen redki map za spremembe sheme | payload −~57 %, alokacije na UI izolatu z ~1900/s na ~50/s | srednje: zahteva usklajeno spremembo Kotlin+Swift+Dart in verzijo protokola | M |
| 11 | `fft()` ([:1841](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1841)) | 93,75 + 31,25 Hz | twiddle rekurenca: 4 množenja + 2 seštevanja na metulj poleg samega metulja | ni tabele twiddle faktorjev | predizračunaj `cos`/`sin` tabeli (n/2) ob `start` | −~30 % časa FFT | nizko: rezultat je numerično **natančnejši**, bitno drugačen; v projektu ni Kotlin testnega ogrodja | S |
| 12 | ring unroll ([:1177](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1177)) | 31,25 Hz | 2048 modulo (`subBassSize` je `val`, ne `const`) | modulo namesto dveh zveznih odsekov | dva `for` odseka (od `startIdx` do konca, nato od 0) ali `and (subBassSize-1)` | −2048 celoštevilskih deljenj na klic | nič | XS |
| 13 | `computeBands` ([:1212](android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt#L1212)) | 93,75 Hz | `FloatArray(6)` na buffer na avdio niti | funkcija vrača novo polje | predalociraj polje kot field in ga vrni (kopija v `lastBands` že obstaja) | ~94 majhnih alokacij/s manj na avdio niti | nič | XS |
| 14 | `PulseEffectV2.paint` ([:2887](lib/features/visualizer/visualizer_effects.dart#L2887)) | do 120 Hz | na val na frame: 2 `List`, 3 `Color`, 1 `ui.Gradient.radial` (native Skia objekt); plus `DateTime.now()` in `sqrt` na frame | gradient se gradi na novo vsak frame | `DateTime.now()` → `SessionClock.nowMs`; cachiraj `exitR` po `Size`; ponovno uporabi ista seznama za colors/stops | ~2000 Dart alokacij/s manj; native shader ostane (alpha se res spreminja) | nič | S |
| 15 | `Scaffold(backgroundColor: Colors.black)` ([:3894](lib/features/visualizer/visualizer_screen.dart#L3894)) | vsak izris | polna črna plast pod neprozornim polnilom efekta | privzeta Scaffold barva | `backgroundColor: Colors.transparent` (vsi efekti začnejo z `drawRect` čez cel zaslon) | −1 polna plast (311 Mpx/s pri 120 Hz) | **nizko-srednje**: če kateri efekt kdaj ne zapolni zaslona, se pokaže artefakt; zahteva GPU-overdraw preverbo | XS |
| 16 | `_countdownTimer` + `_uiTimer` ([:227](lib/features/group_mode/org_dash_screen.dart#L227), [:356](lib/features/group_mode/org_dash_screen.dart#L356)) | 2× 1 Hz | dva neodvisna `setState(() {})` celotnega drevesa | dva časovnika za isto stvar | združi v enega | 1 rebuild/s manj (zanemarljivo dokler #2 ni rešen; po #2 sta to edina rebuilda) | nič | XS |
| 17 | `_BrandMaskCache.get` ([:96](lib/features/visualizer/camera_visible_brand_painter.dart#L96)) | 120 Hz | interpolacija niza za ključ + primerjava na frame | ključ je String | shrani `_lastSize`/`_lastText` kot polji in primerjaj brez niza | 120 String alokacij/s manj | nič | XS |
| 18 | `GroupRepository.observeBasic` ([:202](lib/features/group_mode/group_repository.dart#L202)) | 46,9 Hz (gostitelj) | `DateTime.now().millisecondsSinceEpoch` — alokacija `DateTime` na frame | mešanica `SessionClock` in stenske ure v isti vrstici | uporabi razliko proti `a.raw.timestamp` ali `SessionClock` | 47 alokacij/s manj | nizko: `captureAgeMs` se meri proti stenski uri, ki je isti vir kot timestamp — preveri predznak | XS |

---

## Merilni protokol

Vse izvedljivo z eno napravo (SM-G780G) in računalnikom. Za vsako meritev velja:
**isti profilni APK (`--profile`), ista pesem, ista glasnost, ista razdalja, isti
remote config, 3 ponovitve po 3 minute, primerjaj mediano.**

### M0 — osnovni posnetek (pred vsem)

```bash
adb shell dumpsys gfxinfo com.crowd.lightshow reset
# 3 min seje
adb shell dumpsys gfxinfo com.crowd.lightshow framestats > before.txt
```

Beri: `Total frames rendered`, `Janky frames`, `50th/90th/95th/99th percentile`,
`Number Missed Vsync`, `HISTOGRAM`.

```bash
adb shell dumpsys batterystats --reset
# 15 min seje pri fiksni svetlosti
adb shell dumpsys batterystats > batt_before.txt
```

Beri: poraba za uid aplikacije, `Wifi running`, `Estimated power use (mAh)`.

`flutter run --profile` + DevTools:

- **Performance** → Flutter Frames: UI vs Raster čas, p90.
- **CPU Profiler** → 30 s vzorec med glasbo, `Bottom Up` po `Self time`.
- **Memory** → `Allocations` in pogostost GC (Scavenge/s).

### M1 — najdba #1 (avdio proračun)

Po popravku štoparice preberi novo vrednost iz telemetrije (`beta_dsp_log`).
**Metrika, ki mora pasti pod prag:** `dspOnlyMs` p95 < 5 ms (polovica 10,667 ms hopa).
Če je že zdaj pod tem, so vse native optimizacije (#5, #11, #12, #13)
nizkoprioritetne — ne izvajaj jih.
Alternativa brez telemetrije: Perfetto z `Trace.beginSection("dsp")` okoli `processFrame`.

### M2 — najdba #2 (org dashboard)

Pred: DevTools → Performance → vklopi **Track Widget Builds**, 30 s med živo sejo v
org načinu. Zabeleži število `build` klicev `OrgDashScreen` na sekundo in UI frame
time p90.
Po: isti postopek. **Mora pasti:** `OrgDashScreen.build` z ~47/s na ~1/s; UI frame
time p90 v `gfxinfo` histogramu.

### M3 — najdbe #3, #6, #15 (GPU / overdraw)

```bash
adb shell setprop debug.hwui.overdraw show
adb shell dumpsys gfxinfo com.crowd.lightshow framestats
```

Iz `framestats` seštej `DrawStart→SyncQueued` in `GpuCompleted−SwapBuffers`.
**Mora pasti:** povprečen GPU čas na frame v Pulse načinu in število `Janky frames`.
Za #3 dodatno: DevTools → Performance → `Raster` track, išči `saveLayer` med
Timeline Events.

### M4 — najdba #4 (p95 sort)

Lastna instrumentacija, brez UI:

```dart
final sw = Stopwatch()..start();
measuredFpsFromFrameTimes(_frameTimesMs);
// zabeleži sw.elapsedMicroseconds
```

Pred: pričakovano naraščanje z ~0 µs na ~300–600 µs po 30 s seje.
**Mora pasti:** čas klica konstanten pod 5 µs po prvem izračunu.
Dodatno: DevTools Memory → pogostost Scavenge dogodkov mora pasti.

### M5 — najdbi #7, #8 (omrežje)

Ena naprava zadostuje, ker merimo **oddajno** stran. Zaženi gostitelja brez
odjemalcev in v testnem buildu napolni `_clientAddresses` z 8 naslovi
(`127.0.0.1:4444`).

- DevTools CPU Profiler → `Self time` za `BinaryPacket.toBytes` in `UdpTransport.send`.
- Perfetto → thread `main` (Android) → čas v `sendNanUdp`.

**Mora pasti:** `toBytes` self time; zasedenost main threada med sejo.

### M6 — najdbi #5, #11 (native DSP)

Predpogoj: M1 končan. Uporabi obstoječo WAV file-source pot (`WavFileSource`,
`fileSink` JSONL) — deterministična in brez mikrofona: poženi isti WAV pred in po,
primerjaj povprečje `dspOnlyMs` in **diffaj JSONL**, da potrdiš, da se `bands[0]`
ne spremeni za več kot 1e-5.

### M7 — zagon

```bash
adb shell am force-stop com.crowd.lightshow
adb shell am start -W -n com.crowd.lightshow/.MainActivity
```

Beri `TotalTime`. Dodatno `flutter run --profile --trace-startup` →
`start_up_info.json`, polje `timeToFirstFrameRasterizedMicros`. 5 ponovitev, mediana.

### M8 — baterija

Enaka pesem, 20 min, `autoBrightness` izklopljen in svetlost fiksirana, enak način
povezljivosti, naprava pred začetkom ohlajena pod 30 °C.
`dumpsys batterystats` → `Estimated power use (mAh)` za uid aplikacije.
**Opozorilo:** šum te meritve na eni napravi je velik; brez najmanj 3 ponovitev na
stran razlik pod ~10 % ne interpretiraj.

---

## Spremeni vedenje — ne izvajaj brez odobritve

| Mesto | Predlog | Prihranek (ocena) | Kaj se vidno spremeni |
|---|---|---|---|
| `_renderTicker` ([:851](lib/features/visualizer/visualizer_screen.dart#L851)) | izriši največ 60×/s v Pulse/Flow (avdio stanje se posodablja 46,9×/s) | GPU fill in raster čas −50 % v teh načinih | gibanje obročev je lahko manj gladko na 120 Hz panelu |
| `_brandActive` ([:846](lib/features/visualizer/visualizer_screen.dart#L846)) | izklopi skriti znak (remote `brand=0`) | v Basic načinu se izris vrne s 120 Hz na 4 Hz (**~30×**), plus odpade `saveLayer` | funkcija izgine (marketinška, ne funkcionalna) |
| `BrightnessSteps` ([:44](lib/features/visualizer/brightness_steps.dart#L44)) | prižgi `brt_stepped=1` (že zgrajeno, dark-launched) | do 600 panel zapisov/min → nekaj na minuto; zaslon je največja baterijska postavka | svetlost se spreminja stopničasto namesto zvezno |
| `quality_profile.featureHz` ([:22](lib/audio/quality_profile.dart#L22)) | `balanced` nazaj na 45 ⇒ 31,25 Hz namesto 46,9 Hz | Dart DSP in promet po platform kanalu −33 % | manj vzorcev za detekcijo bita; ravno to je bilo namerno dvignjeno |
| `main.dart` ([:132](lib/main.dart#L132)) | `SupabaseService.init()` brez `await`, z gate Future za prve porabnike | čas do prvega frame-a −(čas inicializacije Supabase) | prvi remote-config fetch lahko zamudi; tveganje tekmovanja z `fetchDspVersionConfig` |
| Scaffold ozadje (#15) | prozorno namesto črnega | −1 polna plast | možen artefakt na prvem frame-u, če efekt ne zapolni zaslona |

---

## Večji posegi

### V1 — Dart DSP veriga v ločen izolat

**Kaj:** `AudioAnalyzer` + `SwapEffect.onAnalyzedAudio` + `SessionEventLogger` +
`BetaTelemetryService` v worker izolat; UI izolat dobi le izrisne parametre
(barva A/B, faza, svetlost) prek `SendPort`.

**Strošek:** velik. Ves DSP je že čist Dart in deterministično testiran, kar je
pogoj — a `SwapEffect` je prepleten z UI stanjem (`_effectCache`, `drawGate`,
`TorchService`, group repo). Realno nekaj tednov plus popolna regresija A/B telemetrije.

**Prihranek:** UI izolat izgubi 46,9 klicev/s celotnega DSP cevovoda; frame time p99
se odveže od avdio jitterja. Brez M1/M2 ni znano, ali je to sploh ozko grlo —
**ne začenjaj, dokler DevTools CPU profiler ne pokaže, da DSP veriga jé merljiv
delež 8,33 ms proračuna.**

### V2 — binarni feature kanal (nadgradnja #10)

**Kaj:** namesto `EventChannel` z mapo uporabi `BasicMessageChannel` z `BinaryCodec`
in ročno pakiranje v `ByteData`, ali FFI ring buffer, kjer Kotlin piše v deljen
`DirectByteBuffer`, Dart pa bere brez kopije.

**Strošek:** srednji do velik; zahteva usklajen Kotlin + Swift + Dart, verzioniranje
protokola in nov golden test.

**Prihranek:** ≈16,5 kB/s → ≈3 kB/s in ~1900 objektov/s → ~50/s na UI izolatu.
FFI ring buffer dodatno odstrani 46,9 `Handler.post` klicev/s z Android main threada.

### V3 — native DSP v NDK (C/C++) z NEON

**Kaj:** FFT, magnitude, bands in OSF v C z ARM NEON intrinziki.

**Strošek:** velik; nova gradbena veriga, brez obstoječega testnega ogrodja
(CLAUDE.md pravilo 8 zahteva offline testabilnost — potreben bi bil lasten C test
harness ali primerjava golden JSONL).

**Prihranek:** 2–4× na FFT delu. **Skoraj zagotovo nepotreben**: iz #5 in #11 se
dobi ~60 % istega prihranka za delček truda, in dokler M1 ne pokaže, da je avdio nit
blizu 10,667 ms, je celoten native DSP proračunsko nepomemben.

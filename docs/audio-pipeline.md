# Crowd — Audio Pipeline

**Verzija:** April 2026
**Pokriva:** celoten audio stack, od mikrofona do vizualizatorja

---

## 1. Pregled

Audio pipeline pretvori surovi mikrofonski signal v strukturirane podatke (`AnalyzedAudio`), ki jih vizualizator za vsak okvir nariše na zaslon. Arhitektura je razdeljena med native (Android/iOS) DSP sloj in Dart sloj.

```
Mikrofon (native DSP)
    │  MethodChannel / EventChannel
    ▼
AudioReactiveBridge          ← platforma ↔ Dart most
    │  Stream<AudioEvent>
    ▼
AudioReactiveController      ← start/stop, fallback logika
    │  AudioFeatures (raw)
    ▼
AudioAnalyzer                ← BPM, beat phase, gain, venue cal.
    │  AnalyzedAudio (enriched)
    ▼
VisualizerPainter            ← riše efekt na CustomPaint canvas
```

---

## 2. Platforma ↔ Dart most (`AudioReactiveBridge`)

| Channel | Vrsta | Namen |
|---------|-------|--------|
| `crowd/audio_reactive` | MethodChannel | start, stop, setConfig, getPlatformInfo |
| `crowd/audio_reactive_stream` | EventChannel | tok AudioFeatures + telemetry |

Native plat izvrši DSP (FFT, resonantni filter bank, PLL) in pošlje mapo (`Map<dynamic, dynamic>`) pri vsakem okviru. Bridge jo razčleni v `AudioFeatures`.

---

## 3. `AudioFeatures` — surovi DSP izhod

Nespremenljiv snapshot enega audio okvirja. Vse vrednosti so normalizirane na [0, 1].

### Osnovni polji (vedno prisotni)

| Polje | Opis |
|-------|------|
| `env` | Zglajen energijski ovoj (attack/release filter) |
| `onset` | Indikator prehodnih udarcev (envelope delta + spektralni flux) |
| `rms` | Root-mean-square energija okvira |
| `peak` | Koničasta amplituda okvira |
| `timestamp` | Čas v ms od epohe |
| `bands[6]` | 6-pasovna porazdelitev energije (glejte spodaj) |

### 6-pasovni frekvenčni razpis

| Indeks | Ime | Razpon | Opomba |
|--------|-----|--------|--------|
| `[0]` | sub_bass | 20–60 Hz | Izolacija basa/kick bobnov |
| `[1]` | bass | 60–250 Hz | Splošni bas |
| `[2]` | low_mid | 250–600 Hz | Spodnji sredini |
| `[3]` | mid | 600–2000 Hz | Glasovni register |
| `[4]` | high_mid | 2–6 kHz | Prisotnost, klarineti |
| `[5]` | treble | 6–20 kHz | Visokotonci, sibilanti |

### Native DSP polji (naprava; null na starejših buildih / simulatorju)

| Polje | Opis |
|-------|------|
| `nativeTempoBpm` | BPM iz resonantnega filter banka — stabilnejši od Dart IOI |
| `nativeTempoConf` | Zaupanje v nativni BPM (0–1) |
| `nativeBeatPhase` | PLL faza (0–1) — 0.0 = udarec, 0.5 = sredina |
| `nativeIsBeat` | Diskretni udarec iz PLL; zanesljiv med glasbenim breakdownom |
| `nativeOsf` | Mel-utežena onset strength function; bas/kick 4× bolj poudarjen |

### Dodatni spektralni polji (naprava; null na starejših buildih)

| Polje | Opis |
|-------|------|
| `spectralCentroid` | Svetlost zvoka (0=bas, 1=visokotonci), izračunano na surovih FFT bininih |
| `spectralFlux` | Half-wave rectified sprememba spektra; odporen na reverb |

### Žični format (UDP sinhronizacija Host → Clients)

`AudioFeatures.toRawBytes()` vrne 44 bajtov:

```
[Env:F32][Onset:F32][Band0-5:F32×6][RMS:F32][Peak:F32][Centroid:F32]
```

Clients rekonstruirajo `AudioFeatures` s `fromRawBytes()` in ga takoj predajo analizatorju.

---

## 4. `AudioAnalyzer` — obdelava v Dart

`AudioAnalyzer.analyze(features)` vzame en `AudioFeatures` in vrne `AnalyzedAudio`. Kliče se sinhrono pri vsakem okviru.

### Korak 1 — AutoGain normalizacija

`AutoGain` sproti prilagaja ojačanje glede na RMS, da so vizualni izhodi stabilni ne glede na glasnost prizorišča. Vrne `normalizedEnv`, `normalizedOnset`, `normalizedRms`.

### Korak 2 — Kalibracija prizorišča (`VenueCalibrator`)

Prvih ~5 s (150 okvirjev pri 30 Hz) vzorči ambient RMS in klasificira prostorsko okolje:

| Profil | Ambient RMS | Nastavitve |
|--------|-------------|------------|
| `quiet` | < 0.015 | Nižji gain target (0.20), bolj občutljivi onsets, počasnejši BPM decay |
| `moderate` | 0.015–0.06 | Privzeto (gain 0.25, onset ×1.0, decay 0.88) |
| `loud` | > 0.06 | Višji gain (0.30), manj občutljivi onsets (×1.25), hitrejši decay (0.83) |

Po začetni kalibraciji se vsake ~60 s preveri, ali se ambient RMS ni spremenil za faktor 2×. Če je, se avtomatsko rekalibrira (npr. prehod iz predskupine na glavnega izvajalca).

### Korak 3 — Noise floor gating

Gating maska `[0, 1]` zaduši onset signal pod ambient šumom (množnik `(rms/noiseFloor − 0.8) / 0.5`). Preprečuje lažne BPM detekcije od množičnega gneča ali klimatske naprave.

### Korak 4 — Beat detection (`BeatDetector` — Dart IOI)

Dart fallback, ko native DSP ni na voljo:
- IOI histogram (5 ms bini, razpon 250–2000 ms = 30–240 BPM)
- Adaptivni onset threshold
- Faza z napovednima korekcijo in samopopravljanjem

**Prioriteta BPM in faze:**

```
1. nativeTempoBpm  (conf > 0.12)  ← resonantni filter bank, prednostno
2. BeatDetector.bpm               ← Dart IOI, ko je bolj zaupan
3. nativeBeatPhase                ← vedno pred IOI fazo
```

### Korak 5 — Spektralni centroid

Prednost: `spectralCentroid` iz native FFT (bistveno bolj natančen). Fallback: izračun iz 6-pasovnih energij z uteženim povprečjem. Oboji glajenimi z adaptivno stopnjo:
- Aktivni signal → hitra sleditev (0.18)
- Tišina → počasi nazaj na 0.5 (0.005)

### Korak 6 — Energetski profil (`EnergyProfile`)

Histereza preprečuje tresoče stanje med prehodi:

```
calm ←(energy < avg×0.6)→ moderate ←(energy < avg×1.4)→ intense
                         ←(energy > avg×0.8)→           ←(energy > avg×1.8)→
```

Povprečje temelji na drsečem oknu 30 s (O(1) krožni buffer, 1200 slotov).

### Korak 7 — `isBeat` detekcija

```
1. nativeIsBeat (PLL hardware event)     ← na napravi vedno non-null
2. phaseCrossed (prevPhase > 0.75 && phase < 0.25)  ← ko conf ≥ 0.15
3. BeatDetector.isBeat                   ← zadnja možnost
```

### Korak 8 — `phaseIntensity` (kontinuiran tempo oscilator)

```
phaseIntensity = cos²(phase × π)
```

Vrednost 1.0 natančno na udaru, 0.0 na sredi med udarci. Nič ne temelji na onset eventieh — varno v hrupnih prostorih brez lažnih utripov. Efekti v glasnih prostorih naj preferirajo to namesto `isBeat`.

### Korak 9 — `PulseDetector`

Zazna ritmične transiente z uteženim bas signalom (50% sub-bass, 30% bass, 20% low-mid) in spectralFlux. Izhodi:
- `isPulse` — zaupanja vreden udarec (dual-condition gate + anti-spam)
- `pulseConfidence` — 0–1
- `isFallbackPulse` — sintetičen udarec, če >1 s brez pravega
- `medianPulseIntervalMs` — median interval med udarci

### Korak 10 — Beat-aligned pulse filter (`isOnBeatPulse`)

Filtrira `isPulse` glede na bližino naslednjega napovedenega udarca. Okno se zoži z rastočim zaupanjem:

| Zaupanje BPM | Okno |
|---|---|
| > 0.65 | ±85 ms |
| 0.35–0.65 | ±130 ms |
| < 0.35 | ±220 ms |

### Korak 11 — `BeatClock` (vlaknjeni nihalnik)

Kontinuiran fazni oscilator z lastnimi stanji zaupanja. Teče neodvisno od onset detekcije — faza se vedno napreduje, tudi med glasbenim breakdownom (ko ni transientnih udarcev).

**Stanja:**

| Stanje | Pogoj za vstop | Opis |
|--------|---------------|------|
| `locked` | 5+ zaporednih potrjenih udarcev | Tesna fazna zaklenitev |
| `drifting` | 3+ zamujenih iz locked; 8+ zamujenih = searching | Sledenje z negotovostjo |
| `searching` | 4+ potrjenih = drifting | Izgubil tempo, agresivno resetira |

Fazna korekcija:
- Native PLL steer: locked 5%, drifting 15%, searching 30% per okvir
- Onset korekcija pri močnih udarih: locked 8%, drifting 25%, searching 50%

**BPM hitrost (`bpmVelocity`):**

Zglajen koeficient spremembe tempa v BPM/sekundo (α=0.08). Pozitivna vrednost = pospeševanje, negativna = upočasnjevanje. Izračunana samo v stanjih `locked` in `drifting` — v `searching` se postopoma razblinja (×0.80/okvir), da zastarele vrednosti ne onesnažijo ponovnega zaklepa. Tipičen razpon v DJ setih: ±10 BPM/s.

---

## 5. `AnalyzedAudio` — obogaten izhod

Celotni izhod `AudioAnalyzer.analyze()`:

| Polje | Vir | Opis |
|-------|-----|------|
| `raw` | `AudioFeatures` | Originalni surovi podatki |
| `normalizedEnv/Onset/Rms` | AutoGain | Normalizirani 0–1 |
| `bpm` | Native / IOI | Zaznani BPM (0 = neznan) |
| `bpmConfidence` | Native / IOI | Zaupanje 0–1 |
| `beatPhase` | Native PLL / IOI | Faza v taktu (0=udarec, 0.5=sredina) |
| `isBeat` | PLL / phase crossing | Udarec v tem okvirju |
| `spectralCentroid` | Native FFT / bands | Svetlost 0–1 |
| `energyLevel` | Zglajenost | Splošna energija 0–1 |
| `energyProfile` | Histereza | `calm/moderate/intense` |
| `gainFactor` | AutoGain | Trenutni faktor ojačanja |
| `gatedOnset` | Noise floor | Onset pod pragom šuma = 0 |
| `phaseIntensity` | `cos²(phase×π)` | Kontinuiran oscilator 0–1 |
| `isPulse` | PulseDetector | Ritmičen tranzient zaznan |
| `isOnBeatPulse` | PulseDetector + beat alignment | Udarec v oknu udarca |
| `isFallbackPulse` | Timer | Sintetičen, ko >1 s tišine |
| `bpmVelocity` | BeatClock | Sprememba BPM/s (+ = pospeševanje); 0 v searching |
| `msToNextBeat` | BPM + phase + velocity | Ms do naslednjega udarca (hitrostno korigiran pri \|vel\| > 0.2) |
| `beatClockState` | BeatClock | `locked/drifting/searching` |
| `flywheelPhase` | BeatClock | Kontinuirana faza 0–1 |

---

## 6. `AudioReactiveController`

Centralni krmilnik za audio sistem:

```
AudioReadinessState: idle → initializing → running
                                         → error
```

**Zagon (`start()`):**
1. Inicializira `PerformanceManager` (profil naprave)
2. Poskusi zagnati native audio prek `AudioReactiveBridge`
3. Če native odpove z ne-permission napako → fallback na `SimulatedAudioFeaturesSource`
4. Permission napaka se propagira naprej (pokazati mora UI)

**Fallback način:**
`SimulatedAudioFeaturesSource` generira sintetične `AudioFeatures` za testiranje UI na emulatorju ali ko mikrofon ni na voljo.

**Streama:**

| Stream | Vsebina | Kdaj se kliče |
|--------|---------|---------------|
| `featuresStream` | `AudioFeatures` (raw) | Vsak okvir |
| `analyzedStream` | `AnalyzedAudio` (enriched) | Vsak okvir |

---

## 7. `SilenceDetector`

Prikaže overlay samo na začetku prve seje — enkrat ko zazna audio, ga nikoli več ne prikaže:

- Prag amplitude: 0.02 (env)
- Prag tišine: 5 s brez zvoka → prikaže overlay
- Ko zazna zvok: trajno odstrani overlay (celo med kasnejšimi premori)
- `dismiss()`: ročno zapreti (tap na overlay)

---

## 8. Adaptivna frekvenca syncTick (Host → Clients)

Host pošilja `AudioFeatures` (44 bytes UDP) gostom z adaptivno frekvenco:

| Stanje signala | Frekvenca | Interval |
|---|---|---|
| Udarec / onset | 30 Hz | 33 ms |
| Normalni signal | 20 Hz | 50 ms |
| Tišina | 8 Hz | 125 ms |

Clients prejmejo `AudioFeatures`, ga predajo `AudioAnalyzer.analyze()` in rišejo efekt sinhroniziran z hostom. Interpolacija beat phase med paketi zagotavlja gladko animacijo.

---

## 9. `BetaTelemetryService` — DSP telemetrija za beta testerje

Zbira DSP podatke med sejo za opt-in beta testerje. Deluje tako za host (lokalni mikrofon) kot client (sprejeti sync podatki) — oba vlečeta iz istega `onAudioFrame` handlera.

**Strategija vzorčenja:**

| Stopnja | Interval | Opis |
|---------|----------|------|
| Okvir | ~25 ms | Akumulacija v 2-sekundno okno (zero-alloc) |
| Okno | 2 s | Flush snapshot v RAM (maks. 900 vrstic = 30 min) |
| Mid-session | ~5 min | Pošlje batch v Supabase; buffer skrajša na zadnjih 5 min |
| Konec seje | ob `stopSession()` | Zaključni batch + ocena (1–5 zvezdic) |

**Polja v vsakem snapshot (2-sekundno povprečje):**

| Polje | Opis |
|-------|------|
| `bpm`, `bpm_conf` | Povprečni BPM in zaupanje okna |
| `bpm_vel_avg` | Povprečna BPM hitrost (podpisana — zazna gradualni drift) |
| `bpm_vel_max` | Največja absolutna BPM hitrost v oknu |
| `rms`, `rms_db` | Povprečni RMS in ekvivalent v dBFS (−60 do 0) |
| `energy`, `is_beat_pct` | Energija in odstotek okvirjev z udarcem |
| `bands[6]` | Povprečna 6-pasovna energija |
| `centroid`, `agc_gain` | Spektralni centroid in AGC faktor |
| `osf_avg`, `osf_max` | Onset strength (povprečje in vrh) |
| `silent_pct` | Delež tihih okvirjev (RMS < 0.006) |
| `freeze_pct` | Delež okvirjev: glasba igra, BPM zaupanje prenizko za swap (diagnostika Bug 1) |
| `pulse_conf_avg` | Povprečno zaupanje pulse detektorja (visoko + nizek beat rate = lažni pozitivni) |

**Meje pomnilnika:**
- Snapshot buffer: maks. 900 vrstic v RAM; po uspešnem mid-session flushu skrajšan na zadnjih 150 (≈ 5 min)
- Beat event buffer: maks. 3 600 vrstic; po flushu skrajšan na 300 (≈ 5 min pri 60 BPM)
- Ob napaki omrežja buffer **ni** skrajšan — podatki se ohranijo do naslednjega uspešnega flushu

---

## 10. Razpored modul → razred

| Datoteka | Razred / Enum |
|----------|--------------|
| `audio_features.dart` | `AudioFeatures` |
| `audio_analyzer.dart` | `AudioAnalyzer`, `AnalyzedAudio`, `EnergyProfile` |
| `audio_reactive_bridge.dart` | `AudioReactiveBridge`, `AudioBridgeException` |
| `audio_reactive_controller.dart` | `AudioReactiveController`, `AudioReadinessState` |
| `beat_detector.dart` | `BeatDetector` (Dart IOI histogram) |
| `beat_clock.dart` | `BeatClock`, `BeatConfidence` |
| `auto_gain.dart` | `AutoGain` |
| `venue_calibrator.dart` | `VenueCalibrator`, `VenueProfile`, `CalibrationSettings` |
| `pulse_detector.dart` | `PulseDetector` |
| `silence_detector.dart` | `SilenceDetector` |
| `simulated_audio_source.dart` | `SimulatedAudioFeaturesSource` |
| `quality_profile.dart` | `QualityProfile`, `AudioConfig` |
| `beta_telemetry_service.dart` | `BetaTelemetryService` (opt-in DSP telemetrija) |

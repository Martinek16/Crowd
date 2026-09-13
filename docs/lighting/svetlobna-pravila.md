# CROWD — Specifikacija svetlobne režije

**Kdaj, kako in zakaj se barva spremeni na koncertu — prevedeno v deterministična pravila za aplikacijo Crowd**

Verzija: 1.0 · 12. 9. 2026
Namen dokumenta: referenčna specifikacija, ob kateri agent primerja obstoječo kodo (beat engine, `ColorChangeGate`, `SensorFusionManager`, render sloj, UDP multicast sync).

---

## 0. Kako brati ta dokument

- **[VIR]** = pravilo izhaja iz prakse svetlobnih oblikovalcev, proizvajalcev ali standardov (viri na koncu).
- **[PREDLOG]** = konkretna številka/prag, ki ga predlagam kot privzeto vrednost za Crowd. Ni sveto — je pa **določeno**, da ga lahko koda preveri in kalibrira.
- **[VARNOST]** = ni pogajalno. Kršitev pomeni pravno in zdravstveno tveganje.

Vsi pragovi so v tabelah označeni eksplicitno, da jih agent lahko išče po imenu spremenljivke.

---

## 1. Temeljno spoznanje: barva se NE menja na beat

To je najpomembnejši stavek v dokumentu in najpogostejša napaka audio-reaktivnih aplikacij.

Profesionalna svetlobna režija deluje v **hierarhiji časovnih ravni**. Vsaka raven ima svoj parameter in vsaka se spreminja z drugo frekvenco:

| Raven | Trajanje (pri 120 BPM) | Kaj se spreminja | Kako pogosto |
|---|---|---|---|
| **Song / set** | 3–5 min | Barvna paleta (2–3 barve) | 1× na skladbo |
| **Sekcija** (verse, chorus, drop, breakdown) | 15–60 s | **Osnovna barva (hue)** | 4–8× na skladbo |
| **Fraza** (8 taktov) | 16 s | Akcentna barva, smer efekta | ~2× na sekcijo |
| **Takt** (bar, 4 dobe) | 2,0 s | Menjava A↔B, chase korak | po potrebi |
| **Doba** (beat) | 0,5 s | **Samo svetlost** (pulse) | vsako dobo |
| **Podrazdelitev** (1/8, 1/16) | 250 / 125 ms | Strobo, sparkle, fill | le v vrhuncih |

> "Če imaš en cue za vsako sekcijo strukture skladbe, si verjetno na pravi poti." — Mark LaPierre [VIR]
>
> Past, ki se ji je treba izogniti: "vsaka skladba je izgledala popolnoma enako, luči so utripale ob vsakem udarcu bobna." — ProSoundWeb [VIR]

### 1.1 Slojni model za Crowd

Render izhod = kompozicija štirih slojev. **Vsak sloj ima svojo dovoljeno frekvenco sprememb.**

```
L0  BASE       hue + saturation          menja se SAMO na meji sekcije/fraze
L1  ACCENT     druga barva iz palete      menja se na meji takta (samo pri visoki energiji)
L2  PULSE      modulacija svetlosti       vsaka doba (ali 1/2, 1/8 — odvisno od BPM)
L3  FX         strobo, bump, wave, blackout   dogodkovno, s cooldownom
```

Izhod:
```
rgb = toRGB( mix_OKLCH(L0.color, L1.color, L1.weight) )
       * envelope(L2)            // 0.0–1.0 multiplikator svetlosti
       * fx(L3)                  // override ali dodatek
       * batteryThrottle * userBrightness
```

**Invarianta #1:** L2 in L3 nikoli ne smeta spremeniti *hue*. Smeta samo svetlost/kontrast.
**Invarianta #2:** L0.hue se ne sme spremeniti, če od zadnje spremembe ni minilo `minColorHold` (glej §6.4).

---

## 2. Slovar in vhodni signali

### 2.1 Kaj Crowd že ima (vhodi)

| Signal | Izvor | Območje | Opomba |
|---|---|---|---|
| `rms` | FFT 1024 | 0–1 | po AGC normalizaciji |
| `subBass` | bini 20–60 Hz | 0–1 | kick, bas drop |
| `lowMid` | 60–250 Hz | 0–1 | bas linija, telo |
| `mid` | 250–2000 Hz | 0–1 | vokal, snare |
| `high` | 2–8 kHz | 0–1 | hi-hat, zrak, sweep |
| `spectralFlux` | onset detection | 0–1 | surova onset funkcija |
| `spectralCentroid` | Hz → normaliziran | 0–1 | "svetlost" zvoka |
| `bpm` | flywheel clock | 40–220 | s faznim popravkom |
| `beatPhase` | flywheel | 0–1 | 0 = downbeat |
| `pulseConfidence` | OSF adaptive | 0–1 | kako zanesljiv je beat |
| `pitchStability` | `PitchStabilityDetector` | 0–1 | zaviranje sustained tonov |
| `speechLikelihood` | `SpeechLikelihoodEstimator` | 0–1 | zaviranje govora |
| `energyScore` | `SensorFusionManager` | 0–1 | gyro + accel + baro |
| `spatialZone` | magnetometer | enum | levo / sredina / desno |
| `stageColor` | ambient light | RGB ali null | sinhronizacija z odrom |
| `crowdTrigger` | accel (dvignjene roke) | bool | |
| `battery` | sistem | 0–1 | throttle |

### 2.2 Izpeljane metrike (dodati, če jih še ni)

```
E        = smooth(rms, τ=350ms)                        // energija, AGC 30 s okno
dE       = dE/dt, izračunan na 1 s oknu                // naklon energije (build detection)
density  = onsets/s / baselineOnsets                   // gostota dogodkov (snare roll)
tilt     = (high + mid) / (subBass + lowMid + ε)       // spektralni naklon; pri filter sweepu raste
valence  = clamp( 0.5 + 0.5*(tilt_norm - bass_norm) )  // topla vs. hladna barva
arousal  = clamp( 0.55*E + 0.30*density + 0.15*energyScore )
clarity  = pulseConfidence * (1 - speechLikelihood) * (1 - 0.6*pitchStability)
barPhase = (beatsSinceAnchor mod 4) / 4
phrase   = floor(beatsSinceAnchor / 32)                 // 8-taktna fraza v 4/4
```

**Valence in arousal** (Russellov circumplex) sta standardni par za preslikavo glasbe v barvo; implementacija open-source projekta `music-reactive-lighting` uporablja isti model — bas-dominantna energija → hladne barve, harmonično-visokofrekvenčna → tople. [VIR]

---

## 3. Stanjski avtomat sekcij

Barva se menja **ob prehodih med temi stanji** — to je 90 % pravila "kdaj".

```
                 ┌──────────┐
                 │ SILENCE  │◄──────────────────┐
                 └────┬─────┘                   │
                      ▼                         │
   ┌────────────► AMBIENT ◄──────┐              │
   │                 │           │              │
   │                 ▼           │              │
   │             GROOVE ─────► BREAKDOWN ───────┤
   │              │   ▲           ▲             │
   │              ▼   │           │             │
   │            BUILD │           │             │
   │              │   │           │             │
   │              ▼   │           │             │
   └──────────── DROP ┴───────────┘             │
                      │                          │
                      └──────► OUTRO ────────────┘
```

### 3.1 Pogoji prehodov [PREDLOG za pragove, [VIR] za strukturo]

| Stanje | Vstopni pogoj | Min. trajanje | Opomba |
|---|---|---|---|
| `SILENCE` | `E < 0.05` zadrži **1,5 s** | 2 s | med skladbami, aplavz |
| `AMBIENT` | `E < 0.25` IN `clarity < 0.35` | 4 takte | intro, ambient pad, govor |
| `GROOVE` | `E ∈ [0.25, 0.70]` IN `clarity > 0.50` | 4 takte | verse, main, kitica |
| `BUILD` | `dE > +0.06/s` **≥ 4 s** IN `density > 1.8×` IN `tilt` narašča IN `subBass` pada | 2 takte | filter sweep + snare roll |
| `DROP` | `Δ subBass ≥ +0.35` v **250 ms** IN `E > 0.75` IN prihaja iz `BUILD` ali je na meji fraze | 4 takte | tudi: chorus pri pop/rock |
| `BREAKDOWN` | `Δ E ≤ −0.35` v 1 taktu IN `subBass < 0.20`, zadrži 2 takta | 4 takte | reset energije |
| `OUTRO` | `E` pada **> 8 s** IN `density < 0.4×` | — | |

**Pravilo faze:** prehod v `DROP` se **vedno** izvede na predvideni downbeat naslednje fraze (`beatsSinceAnchor mod 32 == 0`), ne v trenutku detekcije. EDM strukture so grajene v mnogokratnikih 8/16/32 taktov [VIR] — to daj v uporabo: `nextPhraseBoundary()` je planer, ne ugibanje.

**Anticipacija [VIR]:** "Če pritisneš GO na downbeat, je tvoj cue že prepozen." Vse načrtovane spremembe sproži **`t_downbeat − latency`**, kjer `latency = renderLatency + networkLatency + 40 ms`. Za Crowd: `preTrigger = 80–150 ms` [PREDLOG].

### 3.2 Posebnost: build → drop tranzicija (najpomembnejši trenutek)

Realna režija skoraj nikoli ne gre gladko iz builda v drop. Uporabi eno od treh kanoničnih variant — izberi deterministično glede na dolžino builda:

| Varianta | Pogoj | Izvedba |
|---|---|---|
| **Dark bar** (najmočnejša) | build ≥ 8 taktov | zadnja **2 doba** builda: blackout (V=0), nato **snap** na drop barvo na downbeat |
| **Whiteout** | build 4–8 taktov | zadnji **1 takt**: ramp saturacije → 0 (belo), V → 1.0; na downbeat snap na drop barvo |
| **Ramp** | build < 4 takte ali nizka `clarity` | linearni dvig V in S skozi build, brez blackouta |

Dolžina strobo/utripanja med buildom: frekvenca utripa **raste linearno** od 1/4 (ena doba) do 1/8, **nikoli hitreje od varnostne meje** iz §11.

---

## 4. Barvne palete

### 4.1 Koliko barv

- **Največ 2 kontrastni barvi na skladbo + belo/peak** [VIR — LaPierre: "omeji paleto na dve kontrastni barvi na skladbo namesto kroženja skozi mnogo možnosti"].
- Splošno pravilo odrske razsvetljave: **3–5 odtenkov največ**, sicer izgled postane "moten/siv" [VIR].
- Vsaka barva naj obstaja v **4 saturacijskih stopnjah** (100 / 75 / 50 / 25 %) [VIR], da lahko sistem zniža intenziteto brez menjave hue.

Za Crowd to pomeni objekt palete:

```json
{
  "baseA":   { "h": 186, "s": 0.86, "v": 1.00 },
  "baseB":   { "h": 336, "s": 0.92, "v": 1.00 },
  "accent":  { "h": 216, "s": 0.70, "v": 0.85 },
  "peak":    { "h": 186, "s": 0.10, "v": 1.00 },
  "ambient": { "h": 186, "s": 0.60, "v": 0.30 }
}
```

**Pravilo izbire B:** `hueB = wrap(hueA + Δ)`, kjer `Δ ∈ [150°, 210°]` (komplement) za napetost, ali `Δ ∈ [30°, 60°]` (analogno) za harmonijo. Komplementarni pari (rdeča/cian, modra/rumena, zelena/magenta) dajo na odru "prijeten izgled" in največji kontrast [VIR].

### 4.2 Preslikava glasbe → hue (kvadranti)

Ne uporabljaj zvezne preslikave `frekvenca → hue` (daje neberljivo mavrično kašo). Uporabi **kvadrantno tabelo + fino nastavitev**.

| Kvadrant | `arousal` | `valence` | Razpoloženje | Hue A | S | V | Primer |
|---|---|---|---|---|---|---|---|
| Q1 | < 0.45 | < 0.50 | melanholija, intima | **215–245°** globoka modra | 0.70–0.85 | 0.30–0.55 | balada, breakdown |
| Q2 | < 0.45 | ≥ 0.50 | toplina, upanje | **25–45°** amber | 0.55–0.75 | 0.40–0.60 | akustika, intro |
| Q3 | ≥ 0.45 | < 0.50 | napetost, agresija | **345–10°** rdeča / **285–300°** vijolična | 0.90–1.00 | 0.75–1.00 | bass drop, metal |
| Q4 | ≥ 0.45 | ≥ 0.50 | evforija | **180–195°** cian / **310–330°** magenta | 0.85–1.00 | 0.85–1.00 | chorus, dance drop |

Podpora iz prakse [VIR]: rdeča = nujnost/strast/napetost; modra = izolacija, melanholija, noč; amber/rumena = upanje, intima, udobje; zelena = narava (in ob desaturaciji nelagodje). Vesele skladbe → rumene in oranžne, melanholične → modre in sivke, intenzivni trenutki → rdeče.

**Fina nastavitev znotraj kvadranta:**
```
hue = quadrantBase + (spectralCentroid - 0.5) * 24°     // svetlejši zvok → hue proti hladnejšemu robu
s   = clamp(quadrantS + 0.25 * (arousal - 0.5), 0, 1)
v   = clamp(quadrantV_min + (quadrantV_max - quadrantV_min) * E^0.8, 0, 1)
```

**Glasbeni tonovski način (če je na voljo):** molovske skladbe premakni hue za **−15°** proti hladnejšemu (isti prijem uporablja `music-reactive-lighting`) [VIR].

### 4.3 Sekcija → vloga barve

| Sekcija | L0 (base) | L1 (accent) | Kontrast |
|---|---|---|---|
| `SILENCE` | ambient, V ≤ 0.08 | — | — |
| `AMBIENT` | Q1/Q2 barva, S ×0.75, V 0.25–0.40 | izklopljen | nizek |
| `GROOVE` | baseA, S 0.75, V 0.45–0.70 | baseB, utež ≤ 0.25, menja se na 4 takte | srednji |
| `BUILD` | **hue ZAKLENJEN** (brez menjave!) | S → 0 proti koncu (razbarvanje) | narašča |
| `DROP` | baseB (nasprotna barva kot v groove) | baseA, alternacija **na takt** | maksimalen |
| `BREAKDOWN` | Q1 modra, S 0.80, V 0.30 | izklopljen | nizek |
| `OUTRO` | baseA, V pada linearno | — | pada |

**Ključno pravilo kontrasta:** `DROP` mora dati barvo, ki je od `GROOVE` oddaljena **≥ 90° hue** ali **≥ 0.35 v svetlosti**. Če ni, občinstvo ne zazna, da se je kaj zgodilo. To je primerljivo z "zakleni dve kontrastni barvi in ju uporabljaj izmenično".

### 4.4 Sinhronizacija z odrom

Če `stageColor != null` in zaupanje senzorja > 0.6:
- `hueA` se **zvleče (pull)** proti hue odra z utežjo 0.6, vendar ohrani lastno saturacijo,
- ali (boljši izgled) `hueA = stageHue`, `hueB = wrap(stageHue + 180°)` — občinstvo postane komplement odra.
- Frekvenca posodobitve te preslikave: **največ 1× na 4 takte**, sicer utripa.

---

## 5. Tempo: kaj se zgodi pri počasnih in hitrih bitih

To je tabela, ki jo koda mora imeti. Osnova: `beatMs = 60000 / BPM`, `barMs = 4 × beatMs`.

| BPM | beat (ms) | takt (ms) | Razred | Pulse delitev | Attack / Decay | Osnovni fade (1 takt) |
|---|---|---|---|---|---|---|
| 50 | 1200 | 4800 | very slow | 1/2 (vsaki 2 dobi) | 40 / 900 ms | 4800 ms |
| 60 | 1000 | 4000 | slow (balada) | 1/2 | 35 / 780 ms | 4000 ms |
| 70 | 857 | 3429 | slow | 1/1 | 30 / 670 ms | 3429 ms |
| 80 | 750 | 3000 | slow-mid | 1/1 | 25 / 580 ms | 3000 ms |
| 90 | 667 | 2667 | mid | 1/1 | 20 / 500 ms | 2667 ms |
| 100 | 600 | 2400 | mid | 1/1 | 18 / 430 ms | 2400 ms |
| 110 | 545 | 2182 | mid | 1/1 | 15 / 380 ms | 2182 ms |
| **120** | **500** | **2000** | mid-fast | 1/1 | 12 / 340 ms | **2000 ms** |
| 128 | 469 | 1875 | house | 1/1 (+1/8 akcenti) | 12 / 310 ms | 1875 ms |
| 140 | 429 | 1714 | fast | 1/1 | 10 / 280 ms | 1714 ms |
| 150 | 400 | 1600 | fast | 1/1 | 10 / 260 ms | 1600 ms |
| 160 | 375 | 1500 | fast | 1/1 | 8 / 240 ms | 1500 ms |
| 174 | 345 | 1379 | dnb | **1/2 obvezno** | 8 / 220 ms | 1379 ms |
| 180 | 333 | 1333 | very fast | **1/2 obvezno** | 8 / 210 ms | 1333 ms |
| 200 | 300 | 1200 | hardcore | **1/2 ali 1/4 (half-time)** | 8 / 190 ms | 1200 ms |

Referenca za osnovni fade [VIR]: "takt pri 120 BPM = 2 sekundi. Če želiš, da cue traja en takt, naj bo 2-sekundni cue."

### 5.1 Pravila po tempo razredih

**Počasni biti (BPM < 90) — "dihanje"**
- Pulse ni utrip, ampak **dihanje**: `decay ≈ 0.8 × beatMs`, pulse floor **0.35** (nikoli ne pade v temo).
- Menjave barve na **2-taktne** meje so dovoljene (ker je takt dolg), a `minColorHold` ostaja v ms, ne v taktih.
- **Prepovedano:** strobo, snap prehodi, chase hitrejši od 1/1. Počasna glasba + hitre luči = vizualni nered.
- Prehodi so izključno **crossfade**, dolžine 1–2 takta (3–8 s).
- Prostorski efekt: počasen val čez občinstvo, **1 prehod čez celo dvorano = 2 takta**.

**Srednji tempo (90–140) — "groove"**
- Kanonično območje. Pulse 1/1, `decay ≈ 0.6 × beatMs`, floor 0.25 (verse) / 0.55 (chorus).
- Akcentna barva alternira na takt samo v `DROP`/`CHORUS`.
- Chase korak = 1 doba; val čez dvorano = 1 takt.

**Hitri biti (BPM > 160) — "half-time"**
- **Obvezno:** polnokontrastni dogodki (snap, strobo, blackout) se preklopijo na **polovični čas** (vsak 2. beat). Razloga sta dva: (1) vizualna — pri > 4 utripih/s oko zazna zgolj "brenčanje" brez ritma; (2) **varnostni** — glej §11.
- Pulse na vsako dobo je dovoljen **samo z nizkim kontrastom** (Δ svetlosti ≤ 25 %, mehak fade, brez preklopa v temo).
- Hue se menja **redkeje**, ne pogosteje: `minColorHold` v ms ostane enak, kar pri hitrem tempu pomeni več taktov.

### 5.2 Nejasni / šibki biti (`clarity < 0.40`)

Ne glede na BPM: preklopi v **free-running način**.
- Pulse se ne veže na detektirane onsete, ampak na **sinusni LFO** s periodo `beatMs` iz flywheela (ta drži zadnji zanesljivi tempo).
- `pulseDepth` se skalira s `clarity`: `depth = 0.15 + 0.55 × clarity`. Pri `clarity → 0` je izhod skoraj statičen washing.
- Barve se v tem načinu menjajo **le po času** (glej §6.4), ne po dogodkih.

### 5.3 Glasno vs. tiho pri jasnem beatu

Matrika vedenja (`E` × `clarity` × tempo razred):

| `E` | `clarity` | Način | Pulse depth | FX dovoljeni |
|---|---|---|---|---|
| < 0.15 | poljuben | `IDLE_GLOW` | 0.05 | ne |
| 0.15–0.35 | < 0.4 | `AMBIENT_BREATHE` | 0.15 | ne |
| 0.15–0.35 | ≥ 0.4 | `SOFT_PULSE` | 0.30 | ne |
| 0.35–0.70 | < 0.4 | `WASH_DRIFT` | 0.20 | ne |
| 0.35–0.70 | ≥ 0.4 | `GROOVE_PULSE` | 0.55 | bump (redko) |
| > 0.70 | < 0.4 | `LOUD_WASH` (npr. wall of noise, aplavz) | 0.35 | ne (brez beata ni strobo!) |
| > 0.70 | ≥ 0.4 | `PEAK_DRIVE` | 0.85 | bump, strobo, chase, wave |

Opomba: **glasno + nejasen beat ≠ vrhunec.** Aplavz, feedback, govor v mikrofon in šum množice so glasni, a nimajo ritma. `SpeechLikelihoodEstimator` in `PitchStabilityDetector` sta tu odločilna — če kateri koli presega prag, se `clarity` poruši in sistem gre v `LOUD_WASH`, ne v strobo.

---

## 6. Kdaj točno se sme barva spremeniti

### 6.1 Dovoljeni sprožilci (samo ti)

| ID | Sprožilec | Sloj | Tip prehoda |
|---|---|---|---|
| `T1` | prehod stanja sekcije (§3) | L0 | glej §6.3 |
| `T2` | meja fraze (32 dob) + `significance ≥ prag` | L0 | crossfade 1 takt |
| `T3` | meja takta v `DROP` | L1 | snap |
| `T4` | `crowdTrigger` (dvignjene roke, ≥ 40 % naprav) | L1 + L3 | bump |
| `T5` | sprememba `stageColor` (≥ 30° hue, potrjena 2×) | L0 | crossfade 2 takta |
| `T6` | timeout (`t > maxColorHold`) | L0 | crossfade 2 takta |
| `T7` | ukaz s strežnika / režiserja (cue) | vsi | kot določa cue |

Karkoli drugega — posamezen kick, posamezen onset, posamezna sprememba spektra — **ne sme** premakniti hue.

### 6.2 Funkcija pomembnosti (`ColorChangeGate`)

Predlagana formula za oceno, ki jo Crowd že ima v zasnovi [PREDLOG za uteži]:

```
significance =
    0.30 * subBassDelta_norm        // skok energije v basu
  + 0.20 * onBeatPulseAlignment     // ali dogodek pade na dobo (1.0 na downbeat, 0.5 na dobo 3, 0 vmes)
  + 0.15 * beatClockLocked          // flywheel v zaklenjenem stanju
  + 0.15 * centroidShift_norm       // premik spektralnega težišča > 0.15
  + 0.20 * pulseConfidence
  - 0.40 * speechLikelihood
  - 0.25 * pitchStability
```

Sprememba L0 se zgodi **samo če veljajo VSI trije pogoji hkrati**:

1. `significance ≥ 0.62` [PREDLOG]
2. `now - lastColorChange ≥ minColorHold` (§6.4)
3. `isPhraseBoundary(±1 doba)` **ALI** sprožilec je `T1` s stanjem `DROP`/`BREAKDOWN`

Histereza: po sprožitvi dvigni prag na `0.72` za naslednjih 8 taktov, nato se linearno vrne na 0.62. To prepreči "plaz" sprememb v gostih odsekih.

### 6.3 Prehod: fade ali snap

| Situacija | Tip | Trajanje |
|---|---|---|
| `GROOVE` → `BUILD` | brez menjave hue | — |
| `BUILD` → `DROP` | **SNAP** | ≤ 60 ms |
| `DROP` → `BREAKDOWN` | crossfade | 2 takta |
| `BREAKDOWN` → `GROOVE` | crossfade | 1 takt |
| `AMBIENT` → `GROOVE` | crossfade | 1 takt |
| `→ SILENCE` | fade out | 1,5 s |
| `SILENCE` → karkoli | fade in | 1 takt ali 2 s |
| L1 alternacija v `DROP` | snap | ≤ 40 ms |
| `T5` (oder) | crossfade | 2 takta |
| `T6` (timeout) | crossfade | 2 takta (namerno neopazno) |

Pravilo: **snap uporabi samo takrat, ko glasba sama naredi rez.** Če v zvoku ni transienta, snap izgleda kot napaka.

### 6.4 Časovne omejitve zadrževanja barve

```
beatMs      = 60000 / bpm
barMs       = 4 * beatMs
minColorHold = max(4 * barMs, 2500 ms)        // absolutni pod-prag 1200 ms tudi pri kaosu
maxColorHold = 90_000 ms                       // po tem sproži T6, sicer izgleda "zataknjeno"
```

Dodatno globalno dušenje [PREDLOG]:
- **≤ 12 sprememb L0 na minuto** (drseče okno 60 s). Realna režija je pod 8.
- **≤ 3 spremembe L0 v katerem koli oknu 10 s.**
- `AMBIENT`/`SILENCE`: `minColorHold` × 2.

### 6.5 Interpolacija barve

- Interpoliraj v **OKLCH / Oklab**, ne v RGB in ne v HSV. RGB-interpolacija med npr. modro in rumeno gre skozi umazano sivo; Oklab je perceptualno enakomeren [VIR].
- Hue interpoliraj po **krajši poti po krogu** (`shortest hue arc`). Oranžna → magenta mora iti skozi rdečo, ne skozi cian. [VIR]
- Za glajenje uporabi **krožni EMA** (`circular exponential moving average`), ne aritmetičnega povprečja kotov.
- **Inercija palete pri visoki energiji:** ko `arousal > 0.70`, dvigni inercijo na **0.95** — barva se praktično zaklene in ne migeta. [VIR]
- Gamma: svetlost korigiraj z `out = in^2.2` (oz. tabelo), ker je človeško zaznavanje svetlosti logaritemsko. Brez tega je spodnja tretjina obsega neuporabna. [VIR]

---

## 7. Sloj pulza (L2) — svetlost na dobo

```
// ob vsaki dobi (ali po delitvi iz §5)
onBeat(t):
    target = 1.0
    envelope = attackThenDecay(attackMs, decayMs)

brightness(t) = floor + (1 - floor) * envelope(t - tLastBeat)
```

| Sekcija | `floor` | `decay` faktor | delitev |
|---|---|---|---|
| `AMBIENT` | 0.70 | 0.9 × beatMs | 1/2 |
| `GROOVE` | 0.30 | 0.6 × beatMs | 1/1 |
| `BUILD` | 0.40 → 0.10 (pada) | 0.5 → 0.25 × beatMs | 1/1 → 1/8 |
| `DROP` | 0.55 | 0.45 × beatMs | 1/1 |
| `BREAKDOWN` | 0.60 | 0.85 × beatMs | 1/2 |

Pomembno: `floor` v `DROP` je **višji**, ne nižji. V vrhuncu mora biti svetlo ves čas; pulz je modulacija na vrhu, ne utripanje iz teme. Utripanje iz teme pri visoki energiji je (a) grdo, (b) varnostno tvegano.

**Debounce utripov:** med dvema "bloom"/bump dogodkoma vsaj **120 ms** [VIR] — to prepreči, da bi sistem sledil hi-hatom namesto groovu.

---

## 8. Efekti (L3) in kdaj so dovoljeni

| Efekt | Pogoj | Trajanje | Cooldown |
|---|---|---|---|
| `BUMP` (kratek blisk v akcentni barvi) | `significance > 0.75` IN na dobi 1 ali 3 | 80–150 ms | 1 takt |
| `CHASE` (zamik po conah) | `GROOVE`/`DROP`, `clarity > 0.6` | trajno | — |
| `WAVE` (val čez dvorano) | `DROP` ali `crowdTrigger` | 1–2 takta na prehod | 4 takte |
| `SPARKLE` (naključni pikseli) | `high > 0.6` IN `AMBIENT`/`BREAKDOWN` | trajno | — |
| `STROBE` | **samo** `BUILD` (zadnji 2 takta) ali `DROP` prvi takt | ≤ 2 takta naenkrat | 8 taktov |
| `BLACKOUT` | dark-bar pred dropom, ali `SILENCE` | ≤ 2 dobi | 16 taktov |
| `BREATHE` | `AMBIENT`, balada | trajno | — |

**Delež efektnega časa:** `STROBE + BLACKOUT` skupaj **≤ 5 % trajanja seta** [PREDLOG]. Če je več, izgubi učinek in postane moteče.

### 8.1 Prostorska pravila (zone)

Crowd ima `spatialZone` iz magnetometra — izkoristi ga, to je edina prava prednost pred navadnim strobom.

```
zoneCount  = 3 (levo, sredina, desno) ali N pri finejši delitvi
phaseOffset(zone) = (zoneIndex / zoneCount) * waveDurationMs
waveDurationMs    = 1 takt (srednji tempo) | 2 takta (počasno) | 1/2 takta (drop)
```

- `WAVE`: barva potuje čez cone; v `DROP` naj bo hitrost **1 prehod na takt**.
- `SPLIT`: leva polovica = baseA, desna = baseB, menjava na 2 takta. Uporabno v `GROOVE`, dramatično pri "call and response" delih.
- **Vse cone morajo imeti isto povprečno svetlost** — sicer izgleda, kot da polovica občinstva nima delujoče aplikacije.

---

## 9. Sinhronizacija med napravami

To je edina stvar, kjer napačna arhitektura uniči vse ostalo. Če vsaka naprava sama odloča o barvi, bo množica izgledala kot naključen šum, tudi če je algoritem popoln.

**Pravilo:** barvne odločitve (L0, L1, L3) so **razporejene v prihodnost**, ne izvedene takoj.

```
Sporočilo (UDP multicast):
{
  "seq":        12345,
  "startAtUs":  <skupna ura>,      // 150–300 ms v prihodnosti
  "layer":      "L0",
  "from":       {h,s,v},
  "to":         {h,s,v},
  "transition": "crossfade" | "snap",
  "durationMs": 2000,
  "bpm":        128.0,
  "beatAnchorUs": <ura downbeata>
}
```

- **L2 (pulz) se ne pošilja** — vsaka naprava ga generira lokalno iz `bpm` + `beatAnchorUs`. Tako ostane gladek tudi ob izgubi paketa.
- Vsak paket pošlji **3×** z zamikom 15 ms (UDP nima garancije).
- Vsako sporočilo mora biti **idempotentno** in vsebovati absolutno ciljno stanje, ne relativnega ukaza. Izgubljen paket se popravi ob naslednjem.
- Naprava, ki ne prejme paketa **> 5 s**, preide v lokalni `free-running` način z zadnjim znanim BPM in paleto, z zmanjšano depth (da odstopanje ni opazno).
- Razporejanje 150–300 ms v prihodnost hkrati reši anticipacijo iz §3.1 — cue bo na downbeatu, ne za njim.

---

## 10. Anti-vzorci — kaj koda NE sme delati

1. **Menjava hue na vsak beat / na vsak onset.** Največja napaka. Izgleda kot pokvarjena božična lučka in naredi občinstvo nepovezano.
2. **Mavrično kroženje (`hue += k` vsak frame).** Nobena profesionalna režija tega ne počne. Če vidiš v kodi `hue = (hue + delta) % 360` v render zanki, je to napaka.
3. **Utripanje iz popolne teme pri visoki energiji.** Kontrast 0 → 1 je varnostno tvegan (§11) in izgleda cenen. Uporabi floor.
4. **Linearna preslikava glasnosti v svetlost brez AGC.** V tihem prostoru nič ne utripa, v glasnem je vse nasičeno. [VIR]
5. **Direktno mapiranje FFT binov na barvo.** Energija se koncentrira v nekaj binih; večina spektra je prazna. Uporabi mel/perceptualne pasove. [VIR]
6. **Barvna interpolacija v RGB.** Gre skozi sivo.
7. **Reagiranje na govor in aplavz kot na glasbo.** Med skladbami mora aplikacija iti v `AMBIENT`, ne v strobo.
8. **Odločanje na napravi brez skupne ure.** Glej §9.
9. **Več kot 5 hkratnih barv v sliki.** [VIR]
10. **Strobo brez cooldowna ali brez zgornje meje frekvence.** Glej spodaj.

---

## 11. [VARNOST] Fotosenzitivnost — trde omejitve

Približno **1 od 100 ljudi ima epilepsijo, od teh jih ima ~3 % fotosenzitivno obliko**; najbolj ogrožena je starost 7–19 let [VIR]. Pri občinstvu 5000 ljudi je to statistično 1–2 osebi — v neposredni bližini ekrana telefona.

### Trde meje (implementiraj kot zadnji filter v render verigi, ne kot priporočilo)

| Pravilo | Vrednost | Vir |
|---|---|---|
| **Največ 3 bliski v katerikoli 1 sekundi** | ≤ 3 Hz | WCAG 2.3.1 [VIR] |
| Prepovedano območje periodičnega utripanja | **3–30 Hz**, vrh tveganja **15–20 Hz** | [VIR] |
| "Blisk" = par nasprotnih prehodov svetilnosti | ≥ 20 cd/m² spremembe, ko je temnejši del pod 160 cd/m² | WCAG [VIR] |
| **Nasičena rdeča**: nikoli ne utripaj | `R/(R+G+B) ≥ 0.8` z Δ kromatičnosti > 0.2 | WCAG red flash threshold [VIR] |
| PWM / osvežitev zaslona | ≥ 1 kHz (nikoli v 3–30 Hz) | IEEE 1789-2015 [VIR] |
| Trajanje neprekinjenega strobo dela | ≤ 2 takta, nato ≥ 8 taktov premora | [PREDLOG] |
| Opozorilo uporabniku | ob prvem zagonu + možnost trajnega izklopa | [VIR — obvezna signalizacija na prizoriščih] |

### Posledica za tempo (izpeljano pravilo)

```
beatRateHz = bpm / 60

if (beatRateHz > 3.0)                     // tj. BPM > 180
    polnokontrastni dogodki → half-time (vsak 2. beat)

if (bpm > 360)  → quarter-time            // teoretično, double-time napake flywheela
```

Pri **180 BPM je utrip na vsako dobo natanko 3 Hz — to je zgornja meja.** Vse nad tem mora v half-time. To je hkrati vizualno pravilno (§5.1) in pravno varno.

### Dodatno

- **Nujni izklop:** ena poteza / en gumb, ki takoj postavi napravo v mirni način. Profesionalna prizorišča to zahtevajo za strobe [VIR].
- **Nastavitev "reduced flashing"** v aplikaciji: omeji vse spremembe svetlosti na `Δ ≤ 0.25` in prepove `STROBE`, `BLACKOUT`, `BUMP`. Ta način naj upošteva tudi sistemsko nastavitev *Reduce Motion / Reduce Flashing*, če jo OS izpostavi.
- Uporabnikov globalni `brightness` drsnik mora biti **multiplikator na koncu verige**, da nastavitev ne pokvari kontrastnih pragov.

---

## 12. Degradacija in robni primeri

| Primer | Zaznava | Vedenje |
|---|---|---|
| Telefon v žepu | senzor bližine / osvetlitve < 5 lx, brez gibanja | zmanjšaj osvežitev, ohrani sync |
| Baterija < 20 % | sistem | `V_max ×= 0.6`, izklopi `STROBE`, osvežitev 30 fps |
| Baterija < 10 % | sistem | samo L0 + počasen dih, 15 fps |
| Izguba multicasta | brez paketa > 5 s | free-running iz zadnjega BPM, `depth ×= 0.6` |
| Tempo se izgubi | `clarity < 0.25` za 8 s | `AMBIENT_BREATHE` s fiksno periodo 2000 ms |
| Double/half tempo napaka | `bpm` skok za faktor ~2 | zahtevaj potrditev 4 zaporednih taktov, preden sprejmeš |
| Govor / napoved | `speechLikelihood > 0.6` | `AMBIENT`, hue zaklenjen, brez FX |
| Aplavz | `E` visok, `clarity < 0.3`, spektralno plosko | `LOUD_WASH`, počasen dih, topla barva |
| Med skladbami | `SILENCE` > 3 s | počasen `BREATHE` v ambient barvi, V ≤ 0.15 |
| Prevroč telefon | termalni signal | kot baterija < 20 % |

---

## 13. Referenčni psevdokod (glavna zanka)

```pseudo
vsak frame (60 fps):
    f = analyzeAudio()                      // §2.1
    d = deriveMetrics(f)                    // §2.2
    section = sectionFSM.update(d)          // §3

    // --- L0: osnovna barva ---
    if (section.changed):
        target = paletteFor(section, d.valence, d.arousal)   // §4.2, §4.3
        schedule(L0, target, transitionFor(section.from, section.to))   // §6.3
    else:
        sig = significance(f, d)                                        // §6.2
        if (sig >= gate.threshold
            && now - lastColorChange >= minColorHold                    // §6.4
            && isPhraseBoundary(d, tolerance=1 beat)
            && rateLimiter.allows()):
                schedule(L0, nudgedPalette(d), crossfade(1 bar))
                gate.raiseThreshold(0.72, for=8 bars)

    // --- L1: akcent ---
    if (section == DROP && isBarBoundary(d)):
        schedule(L1, alternate(baseA, baseB), snap)
    else if (section in [BUILD, AMBIENT, BREAKDOWN, SILENCE]):
        L1.weight = 0

    // --- L2: pulz (lokalno, brez omrežja) ---
    div = pulseDivision(bpm, section)                   // §5, §5.1
    L2  = envelope(beatPhase, div, floorFor(section), decayFor(bpm, section))

    // --- L3: efekti ---
    fx = selectFX(section, d, cooldowns)                // §8

    // --- kompozicija in varnostni filter ---
    color = compose(L0, L1, L2, fx)
    color = oklchSmooth(color, inertia(d.arousal))      // §6.5
    color = gammaCorrect(color)
    color = photosensitivityLimiter(color, history)     // §11  ← ZADNJI, NEPREKLICNO
    color = clampBattery(color) * userBrightness
    render(color)
```

Funkcija `photosensitivityLimiter` mora hraniti drseče okno zadnje 1 s in **zavrniti** vsak prehod, ki bi povzročil 4. blisk v tem oknu, ter vsak nasičen rdeč blisk. Zavrne tako, da namesto snapa izvede 120 ms fade.

---

## 14. Kontrolni seznam za primerjavo s kodo

Vprašanja, na katera naj agent odgovori ob pregledu repozitorija:

**Arhitektura**
1. Ali obstaja ločitev na sloje L0/L1/L2/L3, ali render zanka računa barvo v enem koraku?
2. Ali kjerkoli v render zanki obstaja `hue += x` (mavrica)? → napaka #2
3. Ali barvne odločitve nastanejo lokalno na napravi, ali so razporejene prek multicasta z `startAt` časom? → §9
4. Ali se L2 (pulz) pošilja po omrežju? (Ne bi se smel.)

**Časovna pravila**
5. Ali obstaja `minColorHold`? Kakšna je vrednost in ali je izražena v ms ali taktih?
6. Ali obstaja omejevalnik hitrosti sprememb (npr. ≤ 12/min)?
7. Ali `ColorChangeGate` zahteva mejo fraze/takta, ali sproži takoj ob preseženem pragu?
8. Ali je implementirana anticipacija (`preTrigger`), ali se cue izvede v trenutku detekcije?
9. Ali obstaja histereza praga po sprožitvi?

**Struktura glasbe**
10. Ali obstaja detekcija sekcij (build/drop/breakdown), ali koda pozna samo "energijo"?
11. Ali obstaja števec fraz (32 dob) in `nextPhraseBoundary()`?
12. Ali je build→drop prehod poseben primer (dark bar / whiteout), ali samo zvezna funkcija energije?

**Tempo**
13. Ali obstaja tabela/funkcija `pulseDivision(bpm)` s half-time pravilom nad 160–180 BPM?
14. Ali sta `attack`/`decay` funkciji BPM, ali fiksni konstanti?
15. Kaj se zgodi pri `clarity < 0.4` — ali obstaja free-running LFO način?
16. Ali obstaja zaščita pred double/half tempo napako flywheela?

**Barva**
17. V katerem prostoru se interpolira? (Iščem OKLCH/Oklab; HSV je sprejemljiv kompromis, RGB je napaka.)
18. Ali hue interpolacija izbere krajšo pot po krogu?
19. Ali je gamma korekcija prisotna?
20. Koliko barv je hkrati v sliki v najbolj gostem primeru? (Meja: 5)
21. Ali je `stageColor` iz senzorja svetlobe omejen na ≤ 1 posodobitev na 4 takte?

**Varnost — najvišja prioriteta pregleda**
22. **Ali obstaja globalni omejevalnik na ≤ 3 bliske/s?** Če ne obstaja, je to blokirna napaka pred kakršnokoli javno uporabo.
23. Ali je preverjen prag nasičene rdeče (`R/(R+G+B) ≥ 0.8`)?
24. Ali `photosensitivityLimiter` teče **zadnji** v verigi, za vsemi efekti in za uporabnikovim drsnikom svetlosti?
25. Ali obstaja način "reduced flashing" in ali upošteva sistemsko nastavitev?
26. Ali je največja frekvenca strobo efekta trdo omejena, ali izhaja iz BPM brez zgornje meje?
27. Ali obstaja cooldown med strobo odseki?

**Odpornost**
28. Kaj se zgodi ob izgubi multicasta za 5 s?
29. Ali baterijsko dušenje spreminja hue (ne bi smelo) ali samo V?
30. Ali `speechLikelihood` in `pitchStability` dejansko vplivata na `clarity` in s tem na FX, ali sta le zabeležena?

---

## 15. Povzetek v enem odstavku

Na koncertu se barva spreminja **po strukturi skladbe, ne po zvoku**. Svetlobni oblikovalec ima za skladbo dve kontrastni barvi, ju zamenja na mejah sekcij (kitica → refren → build → drop → breakdown), prehode izvede v dolžini enega takta, snap prihrani za trenutek, ko glasba sama naredi rez, in na dobo modulira **samo svetlost**. Hitrejši ko je tempo, **redkeje** se menja barva in **počasneje** (v half-time) se izvajajo polnokontrastni dogodki — tako zaradi berljivosti kot zaradi trde meje 3 bliskov na sekundo. Ko beat ni jasen ali ko je glasno brez ritma (aplavz, govor), sistem ne sme v strobo, ampak v mirno dihanje. Vse odločitve o barvi morajo biti razporejene v prihodnost prek skupne ure, sicer množica ni ena luč, ampak tisoč naključnih.

---

## Viri

- [Lighting Music Basics 4 – The Cueing, Mark LaPierre](https://www.mlp-lighting.com/programming/lighting-music-basics-4-the-cueing/) — cue na vsako sekcijo, anticipacija pred downbeatom, dolžina cuea = takt (120 BPM → 2 s), dve kontrastni barvi na skladbo
- [Lighting Music Basics 3 – The Palettes, Mark LaPierre](https://www.mlp-lighting.com/programming/lighting-music-basics-3-the-palettes/) — barvna paleta v 4 saturacijskih stopnjah
- [Pro Production: Approaches To Cueing The Music With Concert Lighting, ProSoundWeb](https://www.prosoundweb.com/pro-production-approaches-to-cueing-the-music-with-concert-lighting/) — struktura skladbe, najintenzivnejša svetloba na refren, barva po razpoloženju, past utripanja na vsak boben
- [Stage Lighting Design, Part 6: Color, ETC](https://blog.etcconnect.com/stage-lighting-design-part-6) — komplementarne barve, saturacija, vidnost
- [Stage Lighting Color Theory: Rules, Emotions and Real-World Applications, XMLite](https://www.xmlitelighting.com/stage-lighting-color-theory-rules-emotions-and-real-world-applications/) — omejitev na 3–5 odtenkov, barve po razpoloženju in žanru
- [EDM Song Structure, Hyperbits](https://hyperbits.com/blog/edm-song-structure/) — 8/16/32-taktne fraze, intro/build/drop/breakdown, tension & release
- [Lighting for BPM Festivals: Timecode vs Busking, Ticket Fairy](https://www.ticketfairy.com/blog/lighting-for-bpm-festivals-timecode-vs-busking) — timecode vs. busking, Ableton Link / ShowKontrol BPM, fallback chase
- [music-reactive-lighting (GitHub, CanYuzbey)](https://github.com/CanYuzbey/music-reactive-lighting) — valence/arousal model, krožni EMA, inercija palete 0.95 nad arousal 0.70, 120 ms debounce
- [Audio Reactive LED Strips Are Diabolically Hard, Scott Lawson](https://scottlawsonbc.com/post/audio-led) — mel pasovi namesto surovega FFT, AGC, temporalno glajenje, gamma
- [PixMob — Our Effects](https://pixmob.com/our-effects) — kategorije efektov komercialnih sistemov: unifying, grouping, spatialized, animated
- [PixMob IR/DMX reverse engineering (GitHub, sean1983)](https://github.com/sean1983/pixmob-ir-dmx-control) — model ukaza: barva + fade in/out + časovno vratarjenje, verjetnostna razpršitev
- [Understanding Success Criterion 2.3.1, W3C WAI](https://www.w3.org/WAI/WCAG20/Understanding/three-flashes-or-below-threshold) — največ 3 bliski/s, general flash threshold, red flash threshold
- [Photosensitive epilepsy, Epilepsy Society](https://epilepsysociety.org.uk/about-epilepsy/epileptic-seizures/seizure-triggers/photosensitive-epilepsy) — območje 3–30 Hz, vrh 16–25 Hz, prevalenca, pravilo 3/s
- [Stage Strobe Safety & Compliance Guide, LiteLEES](https://www.litelees.com/guides/stage-strobe-safety-compliance/) — 3–30 Hz rizično območje z vrhom 15–20 Hz, IEEE 1789-2015, obvezna signalizacija, nujni izklop
- [grandMA3 Speed Masters, MA Lighting](https://help.malighting.com/grandMA3/2.3/HTML/masters_speed.html) — BPM master, sinhronizacija več sekvenc na isto hitrost

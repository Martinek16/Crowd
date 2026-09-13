# FAZA 0 — diagnostika pred metronomsko arhitekturo

Datum: 2026-09-13. Obseg: preverjanje 0.1–0.3, brez spremembe produkcijskega vedenja.
Status: **zaključeno, čaka potrditev pred fazo 1.**

## Kratek povzetek

| Vprašanje | Odgovor |
|---|---|
| 0.1 Se menjave barve kvantizirajo na 250 ms? | **Ne.** Najslabši primer je 16,7 ms (reaktivna pot) oz. 33,3 ms (mrežna pot). Domneva iz naloge ne drži. |
| 0.1 Je idle throttle vseeno P0? | **Napaka pravilnosti, ne vidna napaka.** Svetlostni pulz teče ~15× prepočasi, a je zaradi `se_pulse_gain = 0` na vseh verzijah na zaslonu neviden. Popravek je pravilnostni, ne vizualni. |
| 0.2 Ali bass-veto ubije glasbo brez basa? | **Ni dokazano in ni merljivo.** Na terenu ni nobene seje z nizkim basom; delež reševalnih poti se z basom ne premakne. |
| 0.3 Kdo odda menjave? | **96 % enotna veriga** (`uc` + `cm` + `ucm`). Watchdog + textural skupaj 1,2–1,5 %. |

Glavna posledica za načrt: neenakomernost ne prihaja iz reševalnih poti, ampak iz
odločanja znotraj ene same poti. `GridEngine` torej ne rabi premagati sedmih
vratarjev za večino slike — nadomestiti mora časovnico `uc`/`cm`.

---

## Dokumenti in meja faze

- Izhodišče je [ANALIZA.md](ANALIZA.md); specifikaciji sta
  [svetlobna-pravila.md](svetlobna-pravila.md) in [osnovni-efekt.md](osnovni-efekt.md)
  (v3 nadomešča v2, `osnovni-efekt.md:3`). Ob zajemu faze 0 sta datoteki še ležali
  v `docs/specs/`; poenoteno v `docs/lighting/` 2026-09-13.
- Faza 0 samo raziskuje trenutno implementacijo. Načrtovanje in implementacija
  v3 nista del te faze.

> **Posodobitev po fazi 2.** Najdba iz §0.1 (časovna baza animacij) je popravljena:
> izrisovalnik dobi `_paintDeltaMs`, izmerjen razmik med narisanima okvirjema.
> Imena testov, navedena spodaj, so se ob tem spremenila — paket je isti
> (`test/features/visualizer/idle_repaint_throttle_diagnostic_test.dart`), meritve
> pa so ohranjene kot regresijski zapis. Ta dokument ostaja posnetek stanja ob
> zajemu, ne tekoče stanje kode.

## Omejitve razlage telemetrije

Štejemo programsko potrjene menjave, ne dejansko prikazanih pikslov.
`logSwap` poveča števec poti (`lib/core/session_event_logger.dart:927`), ta se
izpiše v `beat_sample.swaps` (`lib/core/session_event_logger.dart:765`).
Interval agregiranja je 10 s (`lib/core/session_event_logger.dart:300`).

```dart
void logSwap(String path, {String kind = 'swap'}) {
  if (!isStarted) return;
  _swapPaths[path] = (_swapPaths[path] ?? 0) + 1;
```

Pomembne omejitve:

- `swap_drought` nastane šele ob naslednji menjavi, ko je razmik vsaj 8000 ms;
  začetnega in nedokončanega razmika ne zajame
  (`lib/core/session_event_logger.dart:296`, `:937`). Ni števec vseh obdobij
  brez menjav in sam po sebi ne dokazuje, da je med razmikom igrala glasba.
- Dejanski prag `swap_burst` je **3**, ne 5, kot še piše v komentarjih
  (`lib/core/session_event_logger.dart:293`). Koda okno ponastavi po več kot
  1000 ms in izpis zavira 2000 ms (`:952`, `:958`). Število izpisov zato ni
  število vseh hitrih zaporedij.
- Omejitev dnevnika je 5000 dogodkov; `cap_reached` označuje prekinjeno
  beleženje (`lib/core/session_event_logger.dart:86`, `:1232`).
- Splošni `BetaTelemetryService.onColorSwap()` šteje tudi druge efekte: Pulse
  (`lib/features/visualizer/visualizer_effects.dart:2253`), Flow (`:2580`),
  Flash (`:2816`). Zato uporabljamo poti iz `beat_sample.swaps`.
- **Ni intervalne histogramske metrike.** Izhodiščnega `swap_interval_cv` iz
  obstoječe telemetrije ni mogoče izračunati; to metriko je treba dodati, preden
  se A/B iz faze 4 sploh lahko meri.

---

## 0.1 — Idle throttle med predvajanjem glasbe

### Ali se pri `EffectStyle.basic` in aktivni glasbi render throttla na ~4 fps?

**Da.** Konstanta je `_idleRepaintIntervalUs = 250000`
(`lib/features/visualizer/visualizer_screen.dart:529`), veja pa:

```dart
bool idle;
if (swapChanged || _beatFlashIntensity > 0.002) {
  idle = false;
} else if (_isSilent || _currentStyle == EffectStyle.basic) {
  idle = true;
} else {
  idle = false;
}
if (_brandActive) idle = false;
if (idle && nowUs - _lastRepaintUs < _idleRepaintIntervalUs) return;
```

(`lib/features/visualizer/visualizer_screen.dart:764`–`:776`)

Vse veje pogoja, po vrsti:

| Veja | Vrednost pri basic + aktivna glasba | Dokaz |
|---|---|---|
| `swapChanged` | true samo v okvirju takoj po menjavi barve | `visualizer_screen.dart:711`, `:777` |
| `_beatFlashIntensity > 0.002` | **vedno false** — basic je izrecno izvzet iz beat-flasha | `visualizer_screen.dart:2416`, `:2436` |
| `_isSilent` | false (glasba igra) | `visualizer_screen.dart:799` |
| `_currentStyle == EffectStyle.basic` | true | `visualizer_screen.dart:767` |
| `_brandActive` | false, razen ko je skriti brand overlay prižgan | `visualizer_screen.dart:775` |

Ker je pri basic stilu beat-flash izklopljen, je **edino, kar lahko prekine idle
med glasbo, dejanska menjava barve.** Med menjavami teče izris pri 4 fps.
Izmerjeno v `test/features/visualizer/idle_repaint_throttle_diagnostic_test.dart`
(test `active basic music settles at about 4 repaint frames per second`).

### Ali menjava barve sproži takojšen repaint?

Da. `swapChanged` se vzorči na `visualizer_screen.dart:711`, izračun `idle` pa
šele na `:764`. Reaktivne menjave se zgodijo v `onAnalyzedAudio`
(`lib/features/visualizer/visualizer_effects.dart:1571`), torej **izven** klica
tikerja — ob naslednjem vsyncu je `swapChanged` že true in okvir se izriše.

### Najslabša kvantizacija menjave

| Pot menjave | Kje se zgodi obrat | Najslabši zamik |
|---|---|---|
| Reaktivna (`uc`, `cm`, `ucm`, `wd`, `tx`) | avdio callback, `visualizer_effects.dart:1571` | **1 vsync = 16,7 ms** pri 60 Hz |
| Mreža gostitelja / klienta | znotraj tikerja, za vzorčenjem `swapChanged` (`visualizer_screen.dart:726`, `:762` proti `:711`) | **2 vsync = 33,3 ms** |
| `BasicShow` (dark, `basic_show_enabled = 0`) | znotraj `paint()`, `visualizer_effects.dart:2061` | **250 ms** |

Testa `reactive or packet-driven swap repaints on the next vsync` in
`grid swap inside ticker waits exactly one additional vsync` to potrdita.

**Zaključek: trditev iz naloge, da se menjave kvantizirajo na 250 ms, ne drži.**
Idle throttle ni vzrok neenakomernosti barvnih menjav.

Opomba za pozneje: če se `BasicShow` kdaj promovira iz dark-launcha, podeduje
250 ms kvantizacijo, ker obrat živi v `paint()`.

### Kar pa idle throttle DEJANSKO pokvari — svetlostni pulz (P0)

Izrisovalnik dobi `deltaTimeMs: _frameTimeMs`
(`lib/features/visualizer/visualizer_screen.dart:3601`), `_frameTimeMs` pa je
razlika **tikerja**, ne razlika med izrisi:

```dart
_frameTimeMs = (nowUs - _lastTickerTimestampUs) / 1000.0;
```

(`lib/features/visualizer/visualizer_screen.dart:681` — nad `return` na `:776`,
torej se posodobi tudi v preskočenih okvirjih.)

Edini klic `advance()` za `SwapEffect` živi v `paint()`:

```dart
final pulse = _vsm.advance(deltaTimeMs);
```

(`lib/features/visualizer/visualizer_effects.dart:2076`; stroj je
`VisualStateMachine(minHoldMs: 150, decayK: 5.5)`, `:1424`–`:1425`.)

Posledica: **stanje pulza napreduje za 16,67 ms simuliranega časa na vsak
IZRIS**, ne na vsak vsync. Pri basic stilu je hitrost izrisa 4 Hz plus en okvir
na menjavo.

Izmerjeno (`_vsmDiagnostics` v istem testu):

| Količina | Vrednost |
|---|---|
| Življenjska doba pulza, simulirano (150 ms hold + razpad do 0,02) | 866 ms |
| Izmerjena hitrost izrisa na terenu (4 Hz + 0,83 menjave/s) | 207 ms/izris |
| Življenjska doba istega pulza v realnem času | **10,6 s** |
| Povprečni razmik med menjavami (1.5.1) | 1205 ms |
| Kolikokrat se pulz ponovno sproži, preden bi razpadel | **8,8×** |

Pri 4 fps idle tleh brez menjav je faktor natanko 250 / 16,67 = **15×**
(test `brightness pulse plays back 15x slow when the idle floor owns paints`).

Zato `pulse` praktično nikoli ne pade — stanje stroja je trajno blizu 1,0.

**Kaj to pomeni na zaslonu: nič.** Živa vrednost `se_pulse_gain` je **0** na vseh
štirih relevantnih verzijah (glej tabelo spodaj), zato veja
`if (pulse > 0.01 && gain > 0)` (`visualizer_effects.dart:2079`) nikoli ne steče in
polnilo ostane čista `base` barva (`:2085`). Prvotna različica tega poročila je
navajala `_pulseGain` do 0,30 — to je Dartov privzetek
(`visualizer_effects.dart:800`), ne živa vrednost. Popravek: napaka časovne baze je
resnična in jo je vredno popraviti kot **pravilnostno** napako, **ni** pa vzrok za
nobeno vidno neenakomernost na terenu.

| Verzija | `se_pulse_gain` | `se_pulse_saturate` | `se_pulse_warmup_floor` | `se_ucm_pulse_only` |
|---|---|---|---|---|
| 1.4.9 | **0** | 0 | 0,4 | 1 |
| 1.5.0 | **0** | 0 | 0,4 | 1 |
| 1.5.1 | **0** | 0 | 0,4 | 1 |
| 1.5.2 | **0** | 0 | 0,4 | 1 |

(`dsp_version_config`, poizvedba Q7 v [QUERIES.md](QUERIES.md). Vrednost je 0, ne
`NULL`, zato se res uveljavi: `if (pulseGain != null)` na
`visualizer_effects.dart:1284`.)

Vse tri seje, iz katerih je izračunanih 207 ms/izris, so **1.5.1**, torej
`se_pulse_gain = 0`.

Posledica za terensko meritev: 1.5.1 ima 1,31 pulza/s proti 0,83 menjave/s, in
**vseh 1,31 pulza/s je na zaslonu nevidnih**. Zadržana menjava danes ne proizvede
nadomestnega svetlobnega dogodka — slika preprosto obstane. To je skladno z zahtevo
"brez utripanja", a pomeni tudi, da kanal pulza trenutno ne nosi nobene informacije.

Stranska najdba: `_avgFrameMs` se posodablja samo pri `deltaTimeMs < 200`
(`visualizer_effects.dart:2069`), dobi pa vedno 16,67, zato ostane 16,0. Polje se
nikjer ne bere (`:1015`, `:2070`, `:2117`) — mrtvo, kandidat za brisanje.

### Priporočilo za 0.1 (posodobljeno po meritvi `se_pulse_gain`)

Popravek **ni** odstranitev throttla — ta prihrani baterijo in menjav ne zamuja.

1. **Izrisovalniku podati resnično razliko med izrisi** namesto `_frameTimeMs`.
   Pravilnostni popravek, koristi vsem štirim efektom (vsak `paint()`, ki animira
   po `deltaTimeMs`, ima danes hitrost animacije vezano na hitrost izrisovanja).
   Ker je `se_pulse_gain = 0`, na osnovnem efektu **ne spremeni ničesar vidnega**.
   Uvrščeno v fazo 2, zadnja postavka.
2. `idle = false` dokler `_vsm.intensity > 0` — **se ne izvede.** V ciljni
   arhitekturi osnovni efekt nima VSM; nadomesti ga pravilo iz v3 §10 (vsync v vseh
   stanjih razen `HOLD`). Uvrščeno v fazo 4.

Stranski učinek popravka 1 na ostale efekte je treba preveriti: `PulseEffectV2` in
`FlowEffect` nimata idle veje (idle je samo `_isSilent` ali `basic`), zato dobita
resnično delto le v tišini, kjer se itak nič ne dogaja. `FlashEffect` vozi svetilko
iz `paint()` — tam je resnična delta izboljšava, ne tveganje.

---

## 0.2 — Bass-veto pri glasbi brez basa

**Nizek bas lahko odstrani nativne beat dogodke, ne pomeni pa, da vse menjave
preidejo na watchdog.** Terenski podatki tega scenarija sploh ne vsebujejo.

### Kaj veto dejansko odstrani

`android/app/src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt:854`:

```kotlin
updateTempoTracking(gatedOsf, now)
```

`AudioReactivePlugin.kt:860`:

```kotlin
if (nativeIsBeat && bands[1] < bassVetoMin) {
    nativeIsBeat = false
    if (pendingBeatCount > 0) pendingBeatCount--
}
```

- `bands[1]` je pas 60–250 Hz (`AudioReactivePlugin.kt:287`), **normaliziran z
  lastnim tekočim maksimumom tega pasu** (`:139`, `bandNormEnabled = true`
  privzeto; `:945`). To ni absolutna glasnost in ni delež basa v spektru.
- Privzeti prag 0,13 (`AudioReactivePlugin.kt:192`); remote ključ
  `native_bass_veto_min` (`:371`); Dartov register dopušča 0–0,40, 0 = izklop
  (`lib/core/dsp_params.dart:639`).
- **Zato solo klavir ali a cappella vokal ne pomenita samodejno vetov.** Tekoči
  maksimum se prilagodi glasbi, ki igra. `bands[1]` pade pod 0,13 samo ob
  *relativnem* upadu basa glede na nedavni bas iste skladbe.
- Tempo se posodobi **pred** vetom, izhod še vedno pošlje BPM, confidence, fazo
  in OSF (`AudioReactivePlugin.kt:881`). `beatToSend` je
  `nativeIsBeat || pendingBeatCount > 0` (`:869`).
- `lastBeatMs` se ob kandidatu že premakne (`:1470`, `:1480`), veto tega ne
  razveljavi — zavrnjeni kandidat porabi nativni refractory interval.

### Nadaljnje veje v Dartu

`lib/audio/audio_analyzer.dart:1420` in `:1440`:

```dart
if (features.nativeIsBeat != null) {
  final bool nativeTick = features.nativeIsBeat!;
  effectiveIsBeat =
      (_nativeGateEnabled && nativeTick) ? gridTrusted : nativeTick;
} else if (effectiveBpm > 0 && effectiveConf > relaxedConfFloor) {
  effectiveIsBeat = phaseCrossed;
```

Nativni `false` ni `null`, zato **ne** pade v Dartov phase/flywheel fallback
(`:1442`). Ob vključenem `aa_unified_clock` pa poznejša koda to prepiše
(`lib/audio/audio_analyzer.dart:1455`):

```dart
if (_unifiedClock) {
  effectiveIsBeat = !_silentState && _beatClock.didBeatFire &&
      features.timestamp - _canonicalLastBeatMs >= 0.65 * 60000 / effectiveBpm;
}
```

`BeatClock` lahko sproži dogodek s prehodom faze (`lib/audio/beat_clock.dart:582`),
`SwapEffect` pa kliče `UnifiedBeatChain.step` z BPM, `msToNextBeat`, confidence in
stanjem mreže (`lib/features/visualizer/visualizer_effects.dart:1874`). `a.isBeat`
vpliva na `liveOnset` (`:1897`) in fazno varovalo (`:1851`), ni pa edina ura menjav.

| Pogoj pri klavirju, kitari ali vokalu | Posledica, podprta s kodo |
|---|---|
| Normalizirani bas ob kandidatu doseže prag | Veto ne poseže (`AudioReactivePlugin.kt:860`). |
| Bas pod pragom, tempo/faza uporabna | Kandidat odstranjen, načrtovane menjave iz mreže ostanejo mogoče (`AudioReactivePlugin.kt:881`; `visualizer_effects.dart:1874`). |
| Mreža išče ali je confidence prenizek | Ob vključenem textural modulu se uporabi teksturna novost (`visualizer_effects.dart:1773`, `:1805`). |
| Teksturna menjava ne nastopi, obstaja onset rob | Ob vključenem energy-pulse modulu samo pulz svetlosti (`visualizer_effects.dart:1807`). |
| Nobena druga pot ne menja barve | Watchdog prekine mirovanje, če je omogočen in ni deliberate-hold izjeme (`visualizer_effects.dart:1599`). |

Watchdog je pred RMS-vrnitvijo (`:1600`, `:1615`), zato pri zaprtem RMS-gatu
lokalna reaktivna pot lahko ostane samo na watchdogu. `groupBasicShow`, lokalni
`basicShow` in `followerMode` pa se vrnejo še pred tem (`:1572`, `:1573`,
`:1582`), zato lokalne razlage ne smemo prenesti na vse omrežne načine.

### Terenska korelacija

Zajem: vse končane seje z `report.audio_input.bass_ratio`, `duration_s > 60`
(n = 188).

| Statistika `bass_ratio` | Vrednost |
|---|---|
| min | 0,218 |
| p05 | 0,235 |
| p50 | 0,279 |
| max | 0,371 |

Delež reševalnih poti po košu basa (basic seje, `duration_s > 300`):

| Koš | Seje | Povpr. bas | Menjave | `wd`+`tx`+`txm` | `cm` | `uc`+`ucm` |
|---|---|---|---|---|---|---|
| `bass < 0,20` | **0** | — | — | — | — | — |
| `0,20–0,28` | 82 | 0,256 | 242 939 | **1,71 %** | 6,4 % | 91,9 % |
| `≥ 0,28` | 84 | 0,308 | 274 853 | **1,79 %** | 22,8 % | 75,3 % |

Dve ugotovitvi:

1. **Seje z nizkim basom v bazi ne obstajajo.** Najnižji izmerjen `bass_ratio` je
   0,218. Terenski test glasbe brez basa še ni bil opravljen.
2. Delež reševalnih poti se med košema ne premakne (1,71 % proti 1,79 %). Nobene
   sledi, da nižji bas potisne sliko na watchdog.

Metodološka omejitev, ki je ni mogoče obiti z obstoječimi podatki:
`bass_ratio` = `(bands[0]+bands[1]) / vsota 6 pasov`, povprečeno čez sejo
(`lib/core/beta_telemetry_service.dart:793`–`:796`). To **ni** količina, ki jo
veto testira (`bands[1]`, normaliziran z lastnim maksimumom). Za vzročni dokaz
manjkajo nativni števci: kandidati pred vetom, zavrnitve, oddani dogodki in odmev
uporabljenega praga. `beat_sample` teh podatkov ne nosi
(`lib/core/session_event_logger.dart:741`).

### Priporočilo za 0.2

Bass-veto **ni** dokazan vzrok terenske težave in ga trenutno ni mogoče meriti.
Predlog: ne vlagati vanj. Če ga hočemo izključiti dokončno, je najcenejša pot en
nativni števec `bass_veto_n` v obstoječem telemetrijskem izhodu — ne pa
sprememba obnašanja.

---

## 0.3 — Kdo dejansko odda največ menjav

Zajem: prod baza `imnamasuyayjhpnujrdj`, `app_sessions` z `app_version like '1.5%'`
in `ended_at is not null`. Vse štiri seje so `effect_style = 'basic'`.
Skupaj 10 354 s (2,9 h). Vir: `beat_sample.swaps`.

### Po verziji

| Verzija | Seje | Trajanje | Menjave | menjav/s | `uc` | `cm` | `ucm` | `wd` | `tx` |
|---|---|---|---|---|---|---|---|---|---|
| 1.5.1 | 3 | 8 983 s | 7 474 | 0,83 | 5 329 (71,3 %) | 1 835 (24,6 %) | 199 (2,7 %) | 101 (1,4 %) | 10 (0,1 %) |
| 1.5.0 | 1 | 1 371 s | 1 182 | 0,86 | 900 (76,1 %) | 257 (21,7 %) | 11 (0,9 %) | 12 (1,0 %) | 2 (0,2 %) |

### Po seji

| Seja | Verzija | Trajanje | Menjave | menjav/s | Razdelitev |
|---|---|---|---|---|---|
| `866c8859` | 1.5.1 | 5 643 s | 4 186 | 0,742 | uc 2 844, cm 1 106, ucm 143, wd 84, tx 9 |
| `4e455394` | 1.5.1 | 2 643 s | 2 648 | 1,002 | uc 1 901, cm 695, ucm 43, wd 9 |
| `7c4e729b` | 1.5.1 | 697 s | 640 | 0,918 | uc 584, cm 34, ucm 13, wd 8, tx 1 |
| `3dda6199` | 1.5.0 | 1 371 s | 1 182 | 0,862 | uc 900, cm 257, ucm 11, wd 12, tx 2 |

Pulzi in anomalije:

| Seja | Pulzi | pulzov/s | `swap_drought` | `swap_burst` |
|---|---|---|---|---|
| `866c8859` | 7 475 | 1,32 | 0 | 9 |
| `4e455394` | 3 119 | 1,18 | 0 | 10 |
| `7c4e729b` | 1 155 | 1,66 | 0 | 0 |
| `3dda6199` | 1 869 | 1,36 | 0 | 23 |

Blokade (`beat_sample.blocks`): 1.5.1 `pg` 4 855, `up` 53; 1.5.0 `pg` 802, `up` 2.

### Branje

- **96 % barve pride iz ene poti.** `uc`, `cm` in `ucm` gredo vse skozi
  `_commitUnifiedSwap` (`lib/features/visualizer/visualizer_effects.dart:1456`).
  `cm` **ni** ločen modul — je tik ColorMetronome, poslan skozi isti commit z
  drugo oznako (`visualizer_effects.dart:1958`).
- **Nemetronomski del slike je majhen:** `wd` + `tx` = 1,5 % (1.5.1) oz. 1,2 %
  (1.5.0). Plus `ucm` (anti-freeze max-hold verige, `:1480`) 2,7 % oz. 0,9 %.
  Skupaj **4,2 %**.
- `swap_drought` = 0 v vseh štirih sejah. Slika se v produkciji ne ustavlja.
- `pg` blokad je 4 855 proti 7 474 potrjenim menjavam: **39 % vseh odločitev se
  parkira** za rob mreže. Tu je površina neenakomernosti, ne pri watchdogu.

### Popravek obstoječega znanja

Spominska opomba `project_colormetronome_owns_swaps.md` (ColorMetronome lastnik
97 % menjav) velja za 1.4.9. V 1.5.x je `cm` samo 21–25 %, `uc` pa 71–76 %.
Opombo je treba posodobiti.

### Omejitve zajema

- Samo 4 seje, 2,9 h. Za oceno trenda premalo; za oceno razmerja poti dovolj,
  ker je razmerje enako v obeh verzijah in v vseh sejah.
- Trenutni HEAD je 1.5.2+41, sej te verzije v bazi še ni. Žive vrstice so
  1.5.0 in 1.5.1.
- Izhodiščnega `swap_interval_cv` iz teh podatkov ni mogoče izračunati.

---

## Verifikacija

```
flutter test test/features/visualizer/idle_repaint_throttle_diagnostic_test.dart
  → 8 tests, All tests passed
flutter analyze --no-pub
  → No issues found! (18,6 s)
```

Produkcijskega vedenja ta faza ne spremeni: dodan je samo diagnostični test
`test/features/visualizer/idle_repaint_throttle_diagnostic_test.dart`.

Revert: `git checkout -- test/features/visualizer/idle_repaint_throttle_diagnostic_test.dart`
(oziroma izbris datoteke — je neposlana novost).

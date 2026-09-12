# CROWD — Specifikacija OSNOVNEGA efekta (Swap), v2

Verzija 2.0 · 13. 9. 2026
Nadomešča §1–§8 dokumenta `crowd-svetlobna-pravila.md` **za osnovni efekt**.
Varnostna pravila (§11) in slojni model ostanejo v veljavi nespremenjeni.

**Pot v repozitoriju:** `docs/lighting/osnovni-efekt.md`
(v1 dokument shrani kot `docs/lighting/svetlobna-pravila.md` — agent ga ni našel, ker ga ni bilo v repu)

---

## 0. Kaj je osnovni efekt (definicija naročnika)

> Dve barvi. Ena gori, dokler ne pride bit — takrat se zamenja na drugo.
> Druga gori do naslednjega bita. **Enakomerno, v hitrosti glasbe. Brez utripanja.**
> Konsistentno in točno. Brez zamujanja in brez prehitevanja.

To je **metronom**, ne reaktivni efekt. Ta razlika določa celotno arhitekturo.

---

## 1. Osrednje pravilo: mreža oddaja, zvok krmili

Trenutna koda ob vsakem onsetu vpraša *"ali naj zdaj zamenjam barvo?"* in odgovor da
sedem neodvisnih vratarjev (§4.1 analize). Zato je slika neenakomerna — vsaka menjava
je nova odločitev, in vsaka odločitev lahko pade drugače.

Metronom deluje obratno:

```
NAROBE (današnja koda):
   onset → 7 vratarjev → mogoče menjava        ⇒ neenakomerno po zasnovi

PRAVILNO:
   mreža tiktaka sama → VEDNO menjava ob tiku  ⇒ enakomerno po zasnovi
   zvok NE sproža menjav — zvok samo popravlja hitrost in fazo mreže
```

**Invarianta:** v osnovnem efektu obstaja **natanko en** vir menjave barve — tik mreže
(v ritmični glasbi) ali posamezen napad tona (v neritmični). Vsi ostali viri se ugasnejo:

| Vir menjave | Status v osnovnem efektu |
|---|---|
| Tik mreže / napad tona | **EDINI DOVOLJEN** |
| `_commitWatchdogSwap` (drought 4500 ms) | **UGASNI** — v mreži drought ni mogoč; v neritmični glasbi je mirovanje pravilno |
| `TexturalNovelty` (timbralni prehod) | **UGASNI** |
| freeze-escape | **UGASNI** |
| P0 force-swap ob "močnem beatu" (obide razmike) | **UGASNI** |
| `_commitUnifiedPulse` | **UGASNI** (in nehaj jemati `_lastVisualEventMs`) |
| legacy `onAudio` | **IZBRIŠI** |

Vsak od teh je danes dokazan vir neenakomernosti. Watchdog je najhujši: med zadržanim
klavirskim akordom prisili menjavo po 4,5 s — točno tisto, česar naročnik noče.

---

## 2. Štiri stanja

```
            ┌──────────┐
            │   HOLD   │  tišina — ena barva stoji, nič se ne dogaja
            └────┬─────┘
                 │ prvi napad
         ┌───────▼────────┐
         │   ATTACK       │  ni stabilnega tempa, so pa razločni napadi
         │   (rubato)     │  → menjava ob VSAKEM napadu, nič vmes
         └───┬────────▲───┘
   4 periodični│      │ razpad periodičnosti
     napadi    │      │
         ┌─────▼──────┴───┐
         │   GRID_LOCK    │  stabilen tempo — mreža tiktaka, zvok jo krmili
         └───┬────────▲───┘
    clarity  │        │ clarity se vrne
     pade    │        │
         ┌───▼────────┴───┐
         │   GRID_COAST   │  mreža tiktaka naprej, popravki ZAMRZNJENI
         └────────────────┘  vizualno NERAZLOČLJIVO od GRID_LOCK
```

### 2.1 HOLD (tišina)

| Parameter | Vrednost |
|---|---|
| Vstop | `rms < noiseFloor` neprekinjeno **1500 ms** |
| Vedenje | trenutna barva ostane, **nobene menjave**, render lahko pade na 4 fps |
| Izstop | prvi napad z `confidence > 0.5` → `ATTACK`, menjava **takoj** (napad je sidro) |

### 2.2 ATTACK (rubato / redki dogodki)

Klavir, akustična kitara, govorjeni uvod, ambientalni del. Tempa ni ali ni stabilen.

| Parameter | Vrednost |
|---|---|
| Vstop | zvok je, `tempoConfidence < 0.45` ali IOI-ji ne grupirajo |
| Vedenje | menjava **ob vsakem zaznanem napadu**, in samo takrat |
| Minimalni razmik | **334 ms** (varnostno dno) — napadi bližje se izpustijo |
| Maksimalni razmik | **ni ga.** Zadržan ton = nobene menjave. To je pravilno, ne napaka |
| Kaj je napad | oster porast fluxa: vrh z vzponom ≥ 2 okvirja in padcem; plato ne šteje |
| Izstop | 4 zaporedni IOI-ji znotraj ±12 % → `GRID_LOCK`, sidro na zadnjem napadu |

**Ključno:** tu ni watchdoga. Ko klavirist drži akord, se nič ne premakne. Ko pritisne
naslednjo tipko, se barva zamenja. To je tisto, kar bi naredil človek.

### 2.3 GRID_LOCK (ritmična glasba)

| Parameter | Vrednost |
|---|---|
| Vstop | `tempoConfidence ≥ 0.55` in 4 zaporedni skladni IOI-ji |
| Vedenje | mreža tiktaka; menjava ob vsakem tiku, **brez izjem** |
| Krmiljenje | zvok popravlja **samo** tempo in fazo, po omejitvah iz §4 |
| Izstop | `clarity < 0.35` za > 2 s → `GRID_COAST`; tišina 1500 ms → `HOLD` |

### 2.4 GRID_COAST (zvok nejasen, tempo znan)

| Parameter | Vrednost |
|---|---|
| Vstop | `clarity < 0.35` za > 2 s, ali bass-veto ubije beate, ali maskiran zvok |
| Vedenje | **mreža tiktaka naprej z zadnjim tempom.** Popravki tempa in faze so zamrznjeni |
| Vizualno | **identično GRID_LOCK.** Gledalec ne sme opaziti prehoda |
| Izstop | `clarity > 0.50` za 2 s in fazna napaka < 20 % → nazaj v `GRID_LOCK` |
| Timeout | po **30 s** coasta brez potrditve: če je zvok prisoten, → `ATTACK` in ponovno iskanje; če ni, → `HOLD` |

**To je najpomembnejše stanje za robustnost.** Telefon ne sliši dobro; ne rabi pa slišati
vsakega bita. Rabi slišati dovolj, da ugotovi tempo — potem si takt šteje sam.
Bobnar, ki mu med nastopom ugasne monitor, ne neha igrati.

---

## 3. Mreža: kako pogosto se menja barva

Menjava se nikoli ne zgodi hitreje od bita in vedno na mnogokratniku bita.

```
interval = stride × beatPeriod
stride ∈ {1, 2, 4}                      // nikoli 3, nikoli 1/2
beatPeriod = 60000 / bpm
```

### 3.1 Izbira stride

Cilj: interval čim bližje **1100 ms** (obstoječi `cm_target_ms`, potrjen na terenu).

```
stride = argmin over {1,2,4} of |stride × beatPeriod − 1100|
subject to: stride × beatPeriod ≥ 400 ms     // varnostna rezerva nad 334
```

| BPM | beat | stride | interval | menjav/s |
|---|---|---|---|---|
| 60 | 1000 | 1 | 1000 | 1,00 |
| 75 | 800 | 1 | 800 | 1,25 |
| 90 | 667 | 2 | 1333 | 0,75 |
| 100 | 600 | 2 | 1200 | 0,83 |
| 120 | 500 | 2 | 1000 | 1,00 |
| 128 | 469 | 2 | 938 | 1,07 |
| 140 | 429 | 2 | 857 | 1,17 |
| 160 | 375 | 2 | 750 | 1,33 |
| 174 | 345 | 4 | 1379 | 0,73 |
| 180 | 333 | 4 | 1333 | 0,75 |

**Posledica: burst je po konstrukciji nemogoč.** Najhitrejši možni interval je 400 ms
(2,5 Hz) — pod mejo 3 Hz iz WCAG 2.3.1. Metronomska arhitektura reši varnostni problem
sama od sebe; `FlashLimiter` ostane kot zadnja varovalka za druge efekte in za custom barve.

### 3.2 Menjava stride

Stride se sme spremeniti **samo**:
1. na meji takta (kjer se mreže stride 1, 2 in 4 poravnajo — brez podvojenega ali izpuščenega tika),
2. če je nov stride bližje cilju za **> 25 %**,
3. največ **1× na 5 s** (obstoječi `strideHoldMs`).

Ob spremembi se faza ohrani. Nikoli ne sme nastati tik, ki je bližje od 334 ms prejšnjemu.

### 3.3 Sidro namesto akumulacije

Trenutno: `_phase += dt / periodMs` → drift, dve napravi se ne zbližata (§6.5 analize).

Zahtevano:
```
swapIndex(t) = floor( (t − anchorUs − leadUs) / intervalUs )
barva = (swapIndex % 2 == 0) ? A : B
```

Barva je **čista funkcija časa**. Ni stanja `_showingA`, ki bi se lahko razsinhroniziralo.
Naprava, ki se priključi sredi skladbe, pride v pravilno barvo takoj.
Ta vzorec že obstaja v kodi za kliente (`_clientSwapScheduler.currentSwapIndex(hostNow)`) —
razširi ga na gosta in na solo način.

`anchorUs` se premakne samo ob nadzorovanem popravku faze (§4.2) ali ob re-anchoringu.

---

## 4. Krmiljenje: kako zvok vpliva na mrežo

Zvok sme spremeniti tri stvari, vsako z omejitvijo hitrosti. **Nikoli ne sme neposredno
sprožiti menjave.**

### 4.1 Tempo

| Situacija | Ukrep |
|---|---|
| `|Δbpm| < 3 %` | slew ≤ **2 BPM/s**, neopazno |
| `3–8 %` | zahtevaj skladnost **4 zaporednih taktov**, nato slew ≤ 4 BPM/s |
| `> 8 %` (nova skladba, oktavna napaka) | zahtevaj **8 zaporednih taktov**, nato re-anchor na naslednji meji takta |
| razmerje ≈ 2,0 ali 0,5 | oktavna napaka — razreši z `AccentProfile` (kje je glavni boben), ne s surovim tempom |

### 4.2 Faza

```
e = krožno povprečje faznih napak zadnjih 8 zaznanih beatov   // −0.5 … +0.5
```

| `|e|` | Ukrep |
|---|---|
| < 0,04 | nič (znotraj šuma) |
| 0,04–0,20 | popravi **≤ 4 % periode na bit** (pri 500 ms = 20 ms) — konvergira v 2–3 s, neopazno |
| 0,20–0,35 | isto, a zahtevaj `clarity > 0,6` |
| > 0,35 (offbeat) | **trd re-anchor**, največ **1× na 10 s**, in samo po 2 s visoke zanesljivosti |

Trd re-anchor da eno neenakomerno vrzel. To je sprejemljivo enkrat na 10 s; trajno
napačna faza ni sprejemljiva nikoli.

### 4.3 Stride

Glej §3.2. Edini dodatni vhod: `MusicalSection` — v `breakdown`/`break` je dovoljeno
podvojiti stride (mirnejša slika), a **samo na meji takta** in samo če traja ≥ 8 s.

---

## 5. Točnost: brez zamujanja in prehitevanja

### 5.1 Proračun zakasnitve

Menjava se **razporedi v prihodnost**, ne izvede ob detekciji:

```
tSwapWallClock = anchorUs + k × intervalUs
tRender        = tSwapWallClock − leadUs
leadUs = captureLatency + analysisLatency + renderLatency + panelLatency
```

Izmerjeno v analizi (§6.3): analiza ~35–60 ms brez HAL, HAL 20–150 ms (že kompenziran
nativno), render + panel ~16–33 ms. Trenutni pavšal `_systemLatencyMs = 40` + bias 20 = 60 ms.

**Zahteva:** `leadUs` naj pride iz **meritve, ne iz konstante.**
`latency_calibration.dart` (loopback) že obstaja — vklopi ga (`se_lat_cal_enabled`) in
rezultat shrani per napravo. Kjer kalibracija ni mogoča, uporabi tabelo po razredu naprave.

### 5.2 Render mora znati izrisati v pravem trenutku — **PREVERI TO PRVO**

Analiza omenja idle throttle na **~4 fps pri tišini in pri `basic` efektu**
(`_idleRepaintIntervalUs = 250000`, `visualizer_screen.dart:529`, `:776`).

Če se ta throttle uporablja tudi med predvajanjem glasbe, se vsaka menjava kvantizira
na **250 ms** — kar sámo po sebi pojasni celotno neenakomernost.

Zahteva:
- med `GRID_LOCK`, `GRID_COAST` in `ATTACK` mora render teči na vsync (≥ 60 Hz),
- ali pa mora vsaka menjava sprožiti **takojšen** repaint, ne čakati na idle tik,
- throttle na 4 fps je dovoljen **samo** v `HOLD`.

### 5.3 Merila sprejemljivosti

| Metrika | Zahteva | Kako se meri |
|---|---|---|
| Enakomernost (GRID) | koeficient variacije intervalov **< 3 %** | telemetrija `swap_interval_cv` |
| Odstopanje posameznega intervala | p95 **< 25 ms** od nominalnega | `grid_jitter_p95` |
| Poravnanost z zvokom | p95 **< 30 ms** od dejanskega beata | loopback test + kamera 240 fps |
| Najkrajši interval | **≥ 334 ms**, vedno | `swap_burst` = 0 pri n ≥ 4 |
| Najdaljši interval v GRID | ≤ **1,25 ×** nominalnega | nova metrika `grid_drought` |
| Menjav med zadržanim tonom | **0** | ročni test: klavirski akord 10 s |
| Naprave v isti barvi | ≥ **97 %** hkrati | obstoječa spread telemetrija |
| Prehod LOCK ↔ COAST viden? | **ne** | slepi test, 5 ljudi |

---

## 6. Da telefon "sliši" bolje

Telefon sliši slabše od človeka. Rešitev ni boljši mikrofon, ampak **manjša odvisnost
od sprotnega poslušanja**.

| Problem | Ukrep |
|---|---|
| AutoGain splošči dinamiko | za detekcijo beata uporabljaj **relativni flux po pasovih**, ne absolutne glasnosti |
| Bass-veto ubije beate pri glasbi brez basa (klavir, akustika) | veto naj velja **samo, ko mreža ni zaklenjena**. Ko smo v `GRID_LOCK`, ga ignoriraj |
| Zadržani toni proizvajajo flux (vibrato, swell) | napad = **vrh z vzponom in padcem**, ne plato. Zahtevaj `flux[t] > 1,6 × mediana(flux[t−5..t−1])` in padec v 3 okvirjih |
| Oktavne napake (pol/dvojni tempo) | razreši prek `AccentProfile` (kje je glavni boben v taktu), ne prek surovega tempa |
| Maskiran zvok (telefon v žepu, hrup množice) | to je `GRID_COAST`, ne `HOLD`. `AcousticEvidence` že loči `masked` — poveži ga s coastom |
| Sub-bass FFT teče na ~15 Hz | dovolj za tempo, premalo za fazo. Za fazo uporabljaj širokopasovni OSF (10,67 ms hop) |
| En sam tempo kandidat | teči **comb filter / avtokorelacijo** čez onset ovojnico za 3 kandidate in izberi po skladnosti čez 4 takte |

**Zlato pravilo:** za zaklep tempa potrebujemo nekaj sekund dobrega zvoka. Potem lahko
coastamo minute. Zato je vsa energija vredna vložka v *zanesljivost zaklepa*, ne v
detekcijo vsakega posameznega bita.

---

## 7. Kaj s preostalimi tremi efekti

Osnovni efekt je metronom. Ostali trije (Pulse, Flow/Bars, Flash+svetilka) stojijo
na isti mreži — **ne dobijo vsak svoje logike menjav**.

```
GridEngine  ──► swapIndex(t), phase(t), bpm, mode
      │
      ├──► Swap   : barva = index % 2
      ├──► Pulse  : ovojnica iz phase(t), barva iz istega indexa
      ├──► Flow   : val z zamikom iz phase(t)
      └──► Flash  : vklop na vsak N-ti index (že ima `_toggleEveryNBeats`)
```

Tako so vsi štirje efekti med seboj konsistentni in vsi podedujejo varnostne omejitve.
Slojni model L0–L3 iz v1 spec ostane pravi cilj; `GridEngine` je L0 + časovna os.

---

## 8. Kaj se ugasne (seznam za implementacijo)

| Modul / veja | Ukrep | Zakaj |
|---|---|---|
| `_commitWatchdogSwap` | ugasni v osnovnem efektu | prisili menjavo med zadržanim tonom |
| `TexturalNovelty` swap | ugasni | nekontroliran drugi vir menjav |
| freeze-escape | ugasni | isto |
| P0 strong-beat force-swap | ugasni | obide vse razmike, vir burstov |
| `_commitUnifiedPulse` → `_lastVisualEventMs` | loči števca | poje 97 % parkiranih menjav |
| legacy `onAudio` | izbriši | mrtva koda |
| `MainBeatGate`, `BeatTwinDetector`, `SignalMemory` | izbriši **po** refaktorju | `allow()` se nikoli ne kliče |
| 7 vratarjev razmika | nadomesti z eno mrežo | vir neenakomernosti |
| `basic_*` stolpci v `dsp_version_config` | **dodaj migracijo** | zato `BasicShow` nikoli ni deloval |

---

## 9. Kaj ostane iz v1 specifikacije

| v1 § | Status za osnovni efekt |
|---|---|
| §11 varnost (3 bliski/s, nasičena rdeča, PWM) | **velja v celoti**, nespremenjeno |
| §9 sinhronizacija (startAt, heartbeat, idempotenca) | **velja**, in je zdaj lažja — barva je funkcija časa |
| §1 slojni model L0–L3 | cilj ostaja; osnovni efekt je L0 + mreža, L1–L3 ugasnjeni |
| §4 barvne palete po razpoloženju | **ne velja za osnovni efekt** — paleto izbere uporabnik/organizator |
| §3 detekcija sekcij | uporabna samo za stride (§4.3), ne za menjave barve |
| §5 tempo tabela | velja, a poenostavljena v §3.1 |
| §7 pulse sloj | **ugasnjen** (`se_pulse_gain = 0` je že pravilno) |
| §8 efekti (bump, strobo, wave) | ne za osnovni efekt |

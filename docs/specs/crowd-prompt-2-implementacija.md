# Prompt #2 za agenta — od analize do metronoma

Pred zagonom:
1. Kopiraj `crowd-svetlobna-pravila.md` → `docs/lighting/svetlobna-pravila.md`
2. Kopiraj `crowd-osnovni-efekt-v2.md` → `docs/lighting/osnovni-efekt.md`
3. Kopiraj prejšnjo analizo → `docs/lighting/ANALIZA.md` (če je še ni tam)

---

```text
# NALOGA: Osnovni efekt Crowd → metronomska arhitektura

Nadaljuješ delo iz `docs/lighting/ANALIZA.md`, ki si ga (ali tvoj predhodnik) napisal.
Analiza je bila odlična in jo sprejemam v celoti. Zdaj imaš dva nova dokumenta:

- `docs/lighting/svetlobna-pravila.md` — dokument, ki ga prej nisi našel. Zdaj obstaja.
  S tem postane izvedljiv Korak 3 iz prejšnje naloge (30 vprašanj).
- `docs/lighting/osnovni-efekt.md` — **v2 specifikacija samo za osnovni efekt.
  Ta ima prednost pred v1, kjer se razhajata.**

## Kaj se je spremenilo v razumevanju izdelka

Naročnik je pojasnil, kaj osnovni efekt JE:

> Dve barvi. Ena gori, dokler ne pride bit — takrat se zamenja na drugo.
> Druga gori do naslednjega bita. Enakomerno, v hitrosti glasbe. BREZ UTRIPANJA.
> Konsistentno in točno. Brez zamujanja in brez prehitevanja.

To je metronom, ne reaktivni efekt. Trenutna koda je zgrajena kot reaktivni efekt:
ob vsakem onsetu sedem vratarjev odloča, ali naj zamenja barvo. Zato je neenakomerna
po zasnovi. Specifikacija v2 opisuje ciljno arhitekturo: mreža tiktaka sama, zvok
popravlja samo tempo in fazo, nikoli ne sproža menjav neposredno.

Simptom, ki ga rešujemo: pri glasnem, jasnem beatu dela; pri vsem ostalem
(tiho, akustično, zadržani toni, maskiran zvok) je zmedeno in neenakomerno.

## FAZA 0 — Tri stvari, ki jih moraš preveriti PRED kakršnokoli kodo

Odgovori na vsako z `file:line` in odsekom kode. Če je odgovor na prvo pritrdilen,
je to verjetno glavni vzrok težave in vse ostalo lahko počaka.

**0.1 — Idle throttle med predvajanjem glasbe.**
`_idleRepaintIntervalUs = 250000` (`visualizer_screen.dart:529`) in pogoj na `:776`.
Natančno ugotovi: ali se pri `EffectStyle.basic` in ob AKTIVNI glasbi render kdaj
throttla na ~4 fps? Sledi vsem vejam pogoja. Če da:
  - Ali menjava barve sproži takojšen repaint, ali čaka na naslednji idle tik?
  - Kolikšna je najslabša kvantizacija menjave v ms?
Če se menjave kvantizirajo na 250 ms, je to P0 in pojasni celotno neenakomernost.
Izmeri, ne sklepaj: dodaj začasno instrumentacijo ali napiši test.

**0.2 — Bass-veto pri glasbi brez basa.**
`nativeIsBeat = false` če `bands[1] < bassVetoMin` (`AudioReactivePlugin.kt`).
Kaj se zgodi pri solo klavirju, akustični kitari, vokalu a cappella?
Ali pipeline potem sploh dobi beate, ali gre vse v watchdog?
Poišči terenske seje z nizkim `bass` in poglej razmerje `swap_drought` / `swap_burst`.

**0.3 — Kdo dejansko odda največ menjav.**
Telemetrija loguje `path` pri vsakem swapu (`cm`, `uc`, `wd`, `tx`, …).
Naredi razčlenitev po `path` za zadnje seje 1.5.x in povej, v katerem deležu
menjave pridejo iz `ColorMetronome` in v katerem iz watchdoga / texturala / force-swapa.
To pove, koliko slike danes ni metronomske.

Rezultate faze 0 zapiši v `docs/lighting/FAZA0.md` in **ustavi se**. Počakaj na potrditev,
preden greš v fazo 1.

## FAZA 1 — Dokončaj analizo (zdaj, ko spec obstaja)

Dopolni `docs/lighting/ANALIZA.md`:
- Poglavje 3: odgovori na vseh 30 vprašanj iz §14 `svetlobna-pravila.md`,
  z `file:line` dokazom za vsako, kot v prejšnji nalogi.
- Poglavje 5: zapolni stolpec "spec" z vrednostmi iz obeh dokumentov.
  Kjer se živa vrednost in spec razhajata za > 20 %, to označi.

## FAZA 2 — P0 varnost (potrjen načrt iz §8 analize)

Izvedi po tvojem lastnem vrstnem redu iz §8.6, koraki 1–3:
1. `§8.2` — popravi napačen komentar o ΔL, `250 → 334`.
2. `§8.3` — kodno dno v `_commitUnifiedSwap`, `_commitTexturalSwap`, `_commitWatchdogSwap`.
3. `§8.1` — `FlashLimiter` + testi + migracija, `fl_enabled = 0` (dark launch).
Tvoj načrt je bil dober, drži se ga. Dodaj samo eno stvar:
`FlashLimiter` mora ob zavrnitvi logirati v telemetrijo (`fl_blocked`), da vidimo,
ali se po fazi 3 sploh še kdaj sproži.

Ne nadaljuj v fazo 3, dokler testi iz `§8.1` niso zeleni.

## FAZA 3 — `GridEngine` (jedro)

Nova datoteka `lib/audio/grid_engine.dart`. Namen: en sam vir časa za vse efekte.

```dart
enum GridMode { hold, attack, gridLock, gridCoast }

class GridEngine {
  /// Čista funkcija: kateri swap indeks velja ob času t.
  int swapIndexAt(int tUs);

  /// Faza znotraj trenutnega intervala, 0..1. Za Pulse in Flow efekt.
  double phaseAt(int tUs);

  GridMode get mode;
  double get bpm;
  int get strideBeats;      // 1, 2 ali 4
  int get intervalUs;
  int get anchorUs;
  double get confidence;

  /// Edini vhod iz avdia. NE vrača "zamenjaj zdaj" — samo posodobi mrežo.
  void ingest(AnalyzedAudio a, int nowUs);

  void applyRemoteConfig(Map<String, dynamic> cfg);
}
```

Zahteve, vse iz `osnovni-efekt.md`:
- §3.3 — sidro, ne akumulacija. `swapIndexAt` mora biti čista funkcija `t`.
- §3.1 — izbira stride iz {1,2,4}, cilj 1100 ms, spodnja meja 400 ms.
- §3.2 — stride se menja samo na meji takta, z 25 % histerezo, max 1×/5 s.
- §4.1 — slew tempa 2 BPM/s pod 3 % odstopanja; potrditev čez 4 oz. 8 taktov nad tem.
- §4.2 — fazni popravek ≤ 4 % periode na bit; trd re-anchor max 1×/10 s.
- §2 — štiri stanja s pragovi, kot so zapisani. `ATTACK` nima maksimalnega razmika.
- §6 — bass-veto se ignorira, ko je `mode == gridLock`.

`GridEngine` ne sme uvažati ničesar iz `lib/features/` — je čisti Dart, testabilen brez naprave.

**Testi** (`test/audio/grid_engine_test.dart`), vsi brez naprave in brez zvoka,
z vbrizganim časom:
1. Konstanten 120 BPM, 60 s: CV intervalov < 1 %, vsi intervali 1000 ms ± 5 ms.
2. Tempo 120 → 124 v enem koraku: konvergira v < 3 s, noben interval ne odstopa > 25 ms.
3. Tempo 120 → 60 (oktavna napaka): mreža se NE premakne prej kot po 8 taktih.
4. `clarity` pade na 0 za 20 s: mreža tiktaka naprej, CV ostane < 3 %, mode == gridCoast.
5. Offbeat sidro (faza 0,5): popravi se v < 10 s; natanko en interval sme odstopati.
6. Rubato (IOI 700, 1400, 500, 2100 ms): mode == attack, menjava ob vsakem napadu,
   nobene menjave med 2100 ms tišine.
7. Zadržan ton 10 s (flux plato, brez vrhov): **0 menjav**.
8. Najkrajši interval čez vse teste: ≥ 334 ms.
9. Dve instanci z istim sidrom in 80 ms zamika ure: `swapIndexAt` isti v 99 % vzorcev.
10. Golden: posnetek `test/assets/*.wav` → zapis indeksov → primerjava z referenco.

## FAZA 4 — Priklop

1. `SwapEffect` prebere barvo iz `grid.swapIndexAt(now)`. Polje `_showingA` izgine.
2. Ugasni vse ostale vire menjav po seznamu iz `osnovni-efekt.md` §8.
   Ugasni jih **za flagom** (`grid_engine_enabled`), ne z brisanjem — hočemo A/B in revert.
3. `_commitUnifiedPulse` dobi svoj `_lastPulseEventMs` (načrt §8.4 analize).
4. Render: odpravi kvantizacijo iz faze 0.1, če obstaja.
5. Nove telemetrijske metrike: `swap_interval_cv`, `grid_jitter_p95`, `grid_mode_ratio`
   (delež časa v vsakem od štirih stanj), `grid_drought`, `fl_blocked`.

A/B pričakovanja:
- `swap_interval_cv` < 3 % (danes neznano, izmeri baseline pred vklopom)
- `swap_burst` z n ≥ 4: 0
- `swap_drought`: 0 v `gridLock`/`gridCoast`, poljubno v `attack` (tam je pravilno)
- delež menjav iz poti `wd`/`tx`/`force`: 0

## FAZA 5 — Zakasnitev

1. Vklopi `se_lat_cal_enabled` (loopback kalibracija) in shrani rezultat per naprava.
2. `leadUs` naj pride iz meritve, ne iz `_systemLatencyMs = 40`.
3. Verifikacija s kamero 240 fps: |čas menjave − čas beata| p95 < 30 ms.
   Napiši navodilo za ta test v `docs/lighting/TEST_LATENCE.md`, da ga lahko ponovim sam.

## Odgovori na tvojih 10 vprašanj

1. **Kje je spec?** Ni je bilo. Zdaj je v `docs/lighting/`. Tvoja odločitev, da si poglavje
   pustil prazno namesto da bi si izmislil odgovore, je bila pravilna.
2. **`se_beat_refractory = 0` trajno?** Za zdaj da, ker brez njega pulz poje menjave.
   Po fazi 4 (ločena števca) ga vrnemo na > 0. Dodaj kodno dno takoj (faza 2).
3. **`MainBeatGate`, `BeatTwinDetector`, `SignalMemory`** — mrtvi. Ne briši jih v fazi 2;
   izbriši jih v ločenem commitu po fazi 4, ko je `GridEngine` v produkciji.
4. **Klient po 30 s brez gosta** — to je prava napaka, popravi jo v fazi 4:
   ko `_gridMeasurable` pade, mora `followerMode` nazaj na `false` in klient preide
   na lokalni `GridEngine`. Napiši test.
5. **`fe_trust_gate`** — pusti kot je, ni prioriteta. Odpri issue.
6. **Manjkajoči `basic_*` stolpci** — migracija je bila izpuščena. Z `GridEngine` postane
   `BasicShow` odvečen (`GridEngine` je njegova posplošitev), zato migracije NE delaj;
   namesto tega v fazi 4 presodi, ali `BasicShow` izbrisati ali obdržati kot referenco.
   Povej, kaj priporočaš, ne odloči sam.
7. **Custom paleta** — dodaj omejitev pri izbiri (tvoja priporočena varianta iz §8.1):
   zavrni barve z R/(R+G+B) ≥ 0,8. Če je izbirnik odstranjen, to samo zabeleži.
8. **`PulseEffectV2` živ?** Da — izdelek ima 4 efekte (3 na zaslonu + 1 s svetilko).
   Pulse in Flow sta načrtovana, ne mrtva. G-10 in G-11 ostaneta veljavna, a P2.
9. **Frame telemetrija NULL** — vklopi jo, rabimo jo za oceno G-11.
10. **Zunanja zahteva po WCAG?** Ni znane pogodbene zahteve in nisem pravnik.
    Obravnavaj 3 bliske/s kot trdo izdelčno pravilo ne glede na to: aplikacija se
    uporablja pred tisoč ljudmi hkrati, popravek je poceni, izmerjena kršitev obstaja.

## Pravila dela

- Vsaka trditev o kodi ima `file:line`.
- Po vsaki fazi se ustavi in poročaj. Ne veriži faz brez potrditve.
- Vse novo za flagom, vse revertabilno z eno SQL vrstico.
- Ne prepisuj aplikacije. Tvoja ocena iz §8.6 ("rewrite ni upravičen") drži tudi zdaj —
  `GridEngine` je ena nova datoteka, ki nadomesti odločitveno verigo, ne pipeline.
- Kjer se `osnovni-efekt.md` moti glede kode, povej. Spec je pisan brez vpogleda v repo.
```

---

## Kaj pričakujem nazaj

| Faza | Izhod | Odločitev, ki jo sprejmem jaz |
|---|---|---|
| 0 | `FAZA0.md`, 3 odgovori | ali je idle throttle glavni vzrok |
| 1 | dopolnjena `ANALIZA.md` | nič, samo pregled |
| 2 | 1 APK + 1 SQL | vklop `fl_enabled` na terenu |
| 3 | `grid_engine.dart` + 10 testov | ali so merila sprejemljivosti prava |
| 4 | priklop za flagom | vklop `grid_engine_enabled` na testni verziji |
| 5 | kalibracija + test latence | konec |

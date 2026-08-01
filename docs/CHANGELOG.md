# Changelog

Kaj smo spremenili, kdaj in zakaj. **Vsaka sprememba obnašanja dobi vnos — tudi če je samo
sprememba vrednosti v `dsp_version_config`.** Trenutno stanje konfiguracije je v
[DSP_CONFIG.md](DSP_CONFIG.md).

Format vnosa:

```
### YYYY-MM-DD — kratek naslov
**Kaj:** …
**Zakaj:** …
**Zastavica / ključ:** …
**Pričakovanje v A/B:** katera metrika, v katero smer
**Povrnitev:** ukaz ali commit
**Izid:** (dopolni po meritvi) obdržano / povrnjeno / še meri
```

---

## Stanje commitov

> **Rešeno 2026-07-28/29.** Zaostanek, opisan spodaj, je commitan: `561ffe7` (izdaja 1.4.0,
> 101 datotek) in nato veja `fix/1-4-0-field-followup` s `540df00`, `fd34c97`, `7f623c3`,
> `3485aa3`, `89b32ee`, `ff4a623`. PR ni odprt — `gh` ni prijavljen in GitHub MCP vrača
> `Bad credentials`; veja je pushana in čaka na klik.
>
> *Prejšnje stanje (zgodovinsko):* zadnji commit je bil `d1260fc` (1.3.0, 2026-07-16),
> vse ostalo pa je ležalo v delovnem drevesu. **To je bil razlog, da ni bilo nikjer
> zapisano, kaj se je spremenilo.** Vnosi za tisto obdobje so nazaj napolnjeni iz imen
> migracij in git stanja; kjer manjka "zakaj", je bilo izgubljeno.
>
> Namenoma **niso** commitane: `.swarm/`, `ruvector.db`, `docs/*.docx` (osebno),
> `prod.bat`.

### 2026-07-31 — 1.4.4: privzete vrednosti poravnane s floto

**Kaj:** Verzija `1.4.3+32` → **`1.4.4+33`**, nova config vrstica (kopija 1.4.3).
`native_osf_beat_thresh` 0,70 → **0,55** in `native_adaptive_osf_floor` 0,35 → **0,28**
v Dart, Kotlin in Swift. Migracija: `supabase/dsp_config_2026_07_31_v144_row_migration.sql`.

**Zakaj:** vprašanje z terena — "preveri, da stvar deluje dobro **brez** audio learninga;
učenje je namenjeno le temu, da malce izboljša glede na napravo". Pravilna zahteva, in
razkrila je neskladje: `dsp_version_config` že mesece pošilja 0,55/0,28, prevedene privzete
vrednosti pa so ostale na 0,70/0,35.

Izmerjeno (seja `880ea8ab`, 43 min): normaliziran OSF pri zaznanih dobah p50 **0,59**,
p90 **0,88**. Prag 0,70 spusti ~25 % dob, 0,55 pa ~63 %. Stara privzeta vrednost je bila
torej preprosto prestroga.

Prevedena vrednost se pokaže samo ob **prvem zagonu brez omrežja** — edini primer, ki ga
predpomnjena konfiguracija ne pokrije — a tam je naprava tekla z opazno slabšim
zaznavanjem kot v vseh drugih sejah na isti napravi. To je natanko tista skrita
razhojenost, zaradi katere so bile napake pol-tempa tako težko najdljive.
Učenje sme obnašanje izboljšati, ne sme pa biti pogoj, da sploh deluje.

**Ob tem popravljen test:** preverjanje notranjega pasu je imelo vpisano `0,70` in je padlo
ob legitimni spremembi uglaševanja. Zdaj izpelje pričakovanje iz `p.defaultValue`, torej
preverja pravilo in ne konkretne številke.

**Preverjeno:** `flutter analyze` čist, 725 testov zelenih.

**Povrnitev:** `native_osf_beat_thresh = 0.70`, `native_adaptive_osf_floor = 0.35`.

### 2026-07-31 — oba popravka zagona umaknjena; učenje pospešeno na hladni napravi

**Kaj:** Iz kode odstranjena `se_warmup_hold_color` in `se_warmup_settle_ms` /
`se_warmup_stride`; v configu na 0/null. Novo: `learned_state` in `oct` telemetrija,
`DspLearner.stepScaleForSessions`. Migracija:
`supabase/dsp_config_2026_07_31_warmup_retire_migration.sql`.
Commiti: `5a0334e`, `b4b9af3`, `cb69283`.

**Prijava:** "na začetku potrebuje skoraj pol minute, stoji pri miru, potem se spreminja
vsakih par sekund niti ne na beat; verjetno ima veze, ker sem resetiral audio learning".

**Oba moja popravka zagona sta bila napačna in gresta ven.**

`se_warmup_settle_ms=20000` + `stride=4` je pri 130 BPM pomenil ~1,9 s med barvami —
natanko prijavljeno "vsakih par sekund". Deloval je točno po načrtu; načrt je bil napačen.
`se_warmup_hold_color` pa se je sprostil ob prvem zaklepu ure, ta pa pade ~2 s v sejo,
ko je tempo še napačen (seja `73fa85dd`: zaklep na 183,7 ob ~2 s, pravi 129,7 šele ob 9,5 s).
Ni bil predolg ne prekratek — gledal je napačen signal.

**Nadomestilo je bilo simulirano in zavrnjeno, preden bi ga napisal.** Kandidat: zadrži,
dokler se oba ocenjevalnika tempa ne strinjata. Simulacija na šestih terenskih sejah
(`bpm` / `dart_bpm` iz `beta_dsp_log`):

| seja | strinjanje | + zavrni ob stropu |
|---|---|---|
| 73fa85dd | 14,0 s ventil | 14,0 s ventil |
| e02aa44e | **6,0 s "strinjata se" pri 192,0** | 14,0 s ventil |
| 5ab6f403 | **6,0 s pri 192,0** | 14,0 s ventil |
| bbe6a74b | 14,0 s ventil | 14,0 s ventil |
| ec89809d | **6,0 s pri 192,0** | 14,0 s ventil |
| 51db82d0 | 14,0 s ventil | 14,0 s ventil |

Brez zaščite se "strinjata" pri 192,0 — kar je **clamp, ne tempo**. Strinjanje na napačni
številki ni dokaz; ista past kot 07-30 ("vrednost, enaka meji, ni ocena"), v novi preobleki.
Z zaščito pravo strinjanje nikoli ne pride znotraj okna in vse seje padejo na varnostni
ventil — modul bi bil zapleten `if (minilo je 12 s)`, mrtev zaslon pa je izrecno zavrnjen.

**Sklep:** zadržanje ob zagonu nima pravilnega signala za sprostitev v podatkih, ki jih
imamo. Namesto šibkejše različice gre oboje ven; zagon se vrne v stanje pred 07-30.
Prvih ~10 s lahko še vedno lovi tempo — to je sprejeto ("ker na začetku nimamo dovolj
podatkov, bo verjetno malo čudno, ampak naj deluje kar se da dobro").

**Dve slepi pegi zaprti (telemetrija):**
- `learned_state` — nič ni beležilo, ali ima naprava naučene parametre. Resetirana naprava
  je bila neločljiva od pokvarjene, kar je to sejo poslalo po napačni poti.
- `oct` — Kotlin je vedno štel namerne prepolovitve oktave, Dart pa jih ni bral. Prva
  meritev: 1 prepolovitev v 43 min, kar je razbremenilo to pot kot vzrok pol-tempa.

**Učenje na hladni napravi:** `stepScaleForSessions` — 3× prvi dve seji, 2× naslednji dve,
nato 1×. Konvergenca ~3 seje namesto ~10. Varnost je strukturna, ne optimistična:
`nudgeGuarded` vsak rezultat obreže na notranji pas (±20 % razpona), zato večji korak
prej doseže rob pasu, ne more pa iz njega; regret zavora še vedno razveljavi slab premik.

**Preverjeno:** `flutter analyze` čist, 725 testov zelenih (11 novih).

**Povrnitev:** `se_warmup_hold_color = 1` ni smiselno — koda, ki ga je brala, je izbrisana.

### 2026-07-31 — "zaklenjeno" ni "ustaljeno": nastavitveno okno ob zagonu

**Kaj:** Nova ključa `se_warmup_settle_ms` (20000) in `se_warmup_stride` (4) za 1.4.3.
Migracija: `dsp_config_warmup_settle`.

**Prijava:** "na začetku deluje precej slabo, premika preveč in skače sem in tja".

**Izmerjeno** (seja `5ab6f403`, 1.4.3, 60 min — prva z zadržanjem barve v buildu):

```
 1,2 s  drifting, bpm 185
 3,2 s  venue_cal: profile 'loud'
 4,4 s  → LOCKED pri 185          ← zadržanje barve se tu sprosti (wu = 7 blokad)
 6,5 s  swap_burst, in nato vsakih ~2,5 s
10–50 s dbpm = 192.0 (clamp), src_nat = 1.0   ← tempo je še vedno napačen
60   s  dbpm = 182.5, src_nat = 0.07          ← šele tu se ustali
```

**Ugotovitev, ki jo prejšnji popravek ni zajel:** ura se zaklene v 4,4 s, kar sprosti
zadržanje — ampak tempo, na katerega se je zaklenila, je še vedno artefakt clampa. IOI
histogram še ni videl dovolj onsetov, adaptive whitening pa potrebuje čas, da njegovi
tekoči maksimumi po binih sploh kaj pomenijo. **"Locked" torej ni isto kot "settled".**

**Zakaj ne podaljšam trdega zadržanja:** mrtev zaslon minuto dolgo je slabši od napačne
barve, in NEVER-FREEZE to tako ali tako prepoveduje. Namesto tega se v nastavitvenem oknu
kadenca le **upočasni** — barva vsake 4 sprožitve namesto vsako. Show teče od prve dobe,
samo ne premetava, dokler se ocena še premika. Stride se lahko samo dvigne, nikoli zniža,
zato ne more pospešiti ničesar.

**Kar je v tej seji že dobro:**

| | vrednost |
|---|---|
| `off_mean` (odmik menjave) | **+2,6 ms** čez 5285 menjav — najboljše doslej |
| `locked_pct` | 0,962 |
| `wu` blokade | 7 — zadržanje ob zagonu deluje |

**Kar ostaja:** `ontime` je 249 od 5285 (4,7 %), histogram je bimodalen — 1850 menjav > 60 ms
zgodaj, 1779 > 60 ms pozno, sredina redka. Povprečje je pravo, posamezna menjava pa ne.
To je razpršenost, ne zamik, in prehitevanje je ne bo popravilo — kar panel Diagnosis zdaj
tudi izrecno pove.

**Povrnitev:** `se_warmup_settle_ms = 0`.

### 2026-07-30 — prehitevanje zadelo; zadržanje barve ob zagonu; držan ton

**Prehitevanje je pristalo.** Seja `ec89809d` (DJ set, 12 min, `se_lead_target_early_ms=90`):

| lead | `off_mean` |
|---|---|
| 75 | +45,8 ms (pozno) |
| 110 | −43,1 ms (zgodaj) |
| **90** | **−5,4 ms**, early 655 / late 643 — uravnoteženo |

Sistematični zamik je odpravljen. **Ostaja razpršenost:** `ontime` je 7 od 1305 (0,5 %),
histogram je bimodalen — 536 menjav > 60 ms zgodaj, 388 > 60 ms pozno, sredina prazna.
Povprečje je pravo, posamezna menjava pa ne. To je uporabnikovo "ni konsistenten".

**Zagon seje — nova koda, `se_warmup_hold_color` (dark, za 1.4.3 vklopljen na 1).**
Terenska prijava: "na začetku kar menja neke odtenke, naj takoj začne delati kot je".
V `ec89809d` se to vidi natanko:

```
0,7 s  bpm_state_change → drifting, bpm 192.0, conf 1.0   ← 192 je clamp, conf je artefakt
2,5 s  prva menjava barve
3,3 s  venue_cal: unreliable = true
5,8 s  → locked, bpm 183.2                                 ← šele tu je tempo pravi
```

Šest sekund menjav na tempu, ki je bil artefakt clampa. Popravek: dokler se ura ni **enkrat**
zaklenila, sprožitev utripne svetlost in **zadrži paleto** (`_logBlock('wu')`). Zapah je
latched — poznejši padec nazaj v drifting ga NE ponovno naoroži, sicer bi vsak prelom sredi
seta zamrznil barvo. NEVER-FREEZE je spoštovan: utrip gre na vsako dobo, watchdog nedotaknjen.

**Držan ton:** `se_sustained_grace` 4 → **3**. Prijava: "za daljše tone inštrumentov deluje
bolje, ni pa še čisto ok". Pri 4 dobah in 157 BPM traja ~1,5 s, preden glasnost neha šteti kot
dokaz — prvi sekundi in pol držanega tona torej še vedno menjata. Pri 3 je to ~1,15 s.
Zmerno, ker `se_wd_respect_hold=1` pomeni, da watchdog med zadržanjem ne rešuje.

**Datoteke:** `visualizer_effects.dart` (+ getterja za test), migracija
`dsp_config_warmup_hold_color` (nova kolona `se_warmup_hold_color`).
`flutter analyze` čist, 727 testov zelenih (5 novih).

**Povrnitev:** `se_warmup_hold_color = 0`, `se_sustained_grace = 4`.

### 2026-07-30 — adaptive whitening je odlepil histogram od stropa (obdržati)

**Rezultat.** Seja `bbe6a74b` (1.4.3, 17 min, `native_whitening_enabled=1`) proti vsem
prejšnjim:

| | prej | z whiteningom |
|---|---|---|
| `dart_bpm` | pripet na strop (192, pa 210) v 100 % oken | **134,5 — realna vrednost** |
| vir tempa | native, drseč 166→65 | Dart, `src_nat` = **0,0** |
| `cov_reg` (konsistentnost razmika) | 0,73–0,83 | **0,90** |
| `lock` | 0,96–0,99 | 0,969 |

**To je bil vzrok večine celodnevnih simptomov.** Histogram je z boljšim OSF prvič dobil
udarce namesto notne gostote in nehal bežati na strop; s tem je odpadla tudi potreba po
native viru, ki je drsel navzdol. Whitening ostane vklopljen — po dnevu premikanja pragov
je to prva sprememba, ki je naslovila kakovost signala in ne mej nad njim.
Ironija za zapisnik: parkiran je bil 2026-07-06 kot sokrivec SuperFluxa, ki je medtem padel
sam. Štiri tedne smo tuning gradili nad signalom, ki ga je ta ena zastavica popravila.

**Kaj ostaja, oboje izmerjeno prek `swq`:**

```
early 1295 (74 %) | late 434 (25 %) | ontime 21 (1,2 %) | off_mean −43,1 ms
hist[<−60 ms] = 1105    gaps: 1 doba 1573 (90 %), 2 dobe 142
```

1. **Prehitevanje je prestreljeno.** Pri `se_lead_target_early_ms` = 75 je bil `off_mean`
   **+45,8 ms** (pozno), pri 110 je **−43,1 ms** (zgodaj). Ničla leži vmes → **90**.
2. **Grozdenje.** 90 % menjav je točno eno dobo narazen, ostalih 10 % pride prehitro:
   pri 134 BPM je doba 447 ms, absolutna meja v `colorSwapAllowed` pa 250 ms, tako da se
   sub-beat menjava prerine. `se_color_min_gap_frac` 0,7 → **0,9** (0,9 × 447 = 402 ms).

**Zastavici:** `se_lead_target_early_ms` = 90, `se_color_min_gap_frac` = 0,9.
Ortogonalni — `swq` meri `off_mean` in `cov_*` ločeno, zato ju je varno premakniti hkrati.

**Pričakovanje:** `off_mean` proti 0 in `ontime` bistveno nad 1,2 %; `swap_burst` dol,
`cov_reg` ostane ≥ 0,9.

**Povrnitev:** `se_lead_target_early_ms = 110`, `se_color_min_gap_frac = 0.7`.

### 2026-07-30 — dvig stropa ovržen; oba ocenjevalnika sta pokvarjena

**Kaj:** `bpm_range_max` 210 → **192** (revert), `native_whitening_enabled` → **1**.
`tfg_enabled` ostaja 1.

**Kar je ovrglo dvig stropa.** Seja `9b0c2d45` (1.4.3, 27 min, `bpm_range_max=210`):

```
dart_bpm = 210.0 v VSEH oknih, celo sejo
mreža:  166 → 147 → 107 → 82 → 65 → 68 → 83   (postopno drsenje navzdol)
src_nat = 1.00, goff_sd 104 → 265 ms
```

210 je natanko novi strop. Prej je bil Dart pripet na 192, zdaj na 210 — **ne teče na 190,
ker bi bila glasba 190, ampak se pripne na katerikoli strop dobi.** Prejšnja diagnoza
("glasba je 190, strop 192 je pretesen") je bila napačna; pravilna je, da IOI histogram na tem
materialu sistematično pobegne navzgor, ker prevladujejo 8./16.-notni onseti — kar je isti
mehanizem, ki ga komentar pri `hb_fold` že opisuje za v1.2.7.

Torej **noben od dveh ocenjevalnikov ni uporaben za to glasbo**: Dart je pripet na strop,
native drsi navzdol. Zato tudi noben nadaljnji poseg v pragove ali arbitra ne more pomagati —
oba vira sta slaba, izbira med njima pa ni rešitev.

**`tfg` je bil vklopljen in ni pomagal — in zdaj vem zakaj.** Drsenje gre po majhnih korakih:
147/166 = 0,88, 107/147 = 0,73, 98/107 = 0,92, 82/98 = 0,84, 65/87 = 0,75. Guard lovi padce
pod `drop_ratio` = 0,80, torej ujame le nekatere, kumulativnega drifta pa ne vidi. **Varovalo z
relativnim pragom na en korak ne ustavi kumulativnega drsenja.** Ostaja vklopljen (škode ne dela),
ni pa to rešitev.

**Zato `native_whitening_enabled = 1`.** To je edina obstoječa ročica, ki naslavlja **kakovost
OSF** namesto pragov nad njim. Po literaturi (Stowell & Plumbley, adaptive whitening) normalizira
vsak bin po njegovem nedavnem maksimumu in dvigne F-measure onset detekcije za >10 odstotnih
točk; je kavzalna in poceni. Pri nas je bila parkirana 2026-07-06 **skupaj s SuperFluxom**, torej
nikoli izmerjena sama — SuperFlux je medtem dobil svojo sodbo (upokojen 07-30), whitening pa ne.

**Pričakovanje:** čistejši OSF ⇒ IOI histogram dobi udarce namesto notne gostote ⇒ `dart_bpm`
se odlepi od stropa (192) in začne kazati različne vrednosti. To je edini pravi test: če
`dart_bpm` ostane pripet na 192, whitening ni dovolj in naslednji korak je percussive-only OSF
(NINOS² ali HPSS) iz raziskave.

**Povrnitev:** `native_whitening_enabled = 0`, `bpm_range_max` je že nazaj na 192.

### 2026-07-30 — `tfg_enabled=1`: sesutje tempa po prelomu

**Prijava:** "deluje veliko bolje, samo po nekem času izgubi konsistentnost, zamuja, zamenja
ravno vmes med beati".

**Najdeno v časovnem poteku `beat_sample`** (seja `f41ee452`, 1.4.3, 27 min):

```
 0–14,3 min   mreža 192 BPM   goff −15..−58 ms   goff_sd 71–110   ← dobro
15,2 min      prelom          goff_sd 252        avg_thresh 0,09  ← mehek odsek
16,8–27 min   mreža 73,3 BPM  goff −92..−200 ms  goff_sd 160–250  ← zataknjeno
```

Tempo se je po mehkem odseku sesul z 192 na 73,3 in tam ostal **12 minut**. `sphase` se je iz
razpršenosti po sredini premaknil v skrajni koš ([…,0,8] / […,0,9]) — to je uporabnikovo
"zamenja ravno vmes med beati". Prvih 14 minut je bilo dobrih; degradacija je dogodkovna,
ne postopna.

**Zakaj `tfg` in ne `toa`.** `TempoFloorGuard` je napisan natanko za ta mehanizem: med prelomi
IOI histogram izgubi čist vrh, energija se razlije na dolge intervale in vrh pristane na
najnižjem košu. Njegova motivacija navaja, da 31 od 91 izmerjenih padcev pristane pri ≤ 72 BPM
— naših 73,3 je v tem oknu. Varen je po zasnovi: nikoli ne vsili novega tempa, najslabše kar
naredi je, da zadrži trenutnega (`_maxHoldMs` 20 s).

`TempoOctaveArbiter` bi bil tu **napačen**: po komentarju v `beat_detector.dart:47` zlaga
izzivalce na *trenutni* tempo, torej bi napačen lock utrdil, ne popravil. Ostaja izklopljen.

**Zastavica:** `tfg_enabled = 1` za 1.4.3 (privzeti pragovi: `drop_ratio` 0,80,
`min_hold` 1,5 s, `release_frac` 0,92, `max_hold` 20 s).

**Pričakovanje:** po mehkem odseku mreža ostane pri zavezanem tempu namesto padca proti 70;
`goff_sd` ne skoči nad ~150 ms; ni več 10-minutnih odsekov na napačni oktavi. Če se sesutje
vseeno zgodi, je prelom daljši od 20 s in `tfg_max_hold_ms` je naslednja ročica.

**Povrnitev:** `tfg_enabled = 0`.

**Opomba o merilu:** `swap_burst` (prag 3 menjave v 1 s) je pri hitri glasbi **neuporaben** —
pri 189 BPM je menjava na vsako dobo 3,15/s, torej se sproži po definiciji. Zaradi tega sem
zjutraj napačno vrnil fold; vrnjen je na 0. Prag bi moral biti relativen na tempo.

### 2026-07-30 — 1.4.3: kadenca nazaj gor, strop dvignjen

**Kaj:** Verzija **1.4.3+32**. Nova config vrstica (kopija 1.4.2) z `bpm_range_max = 210`.
Na obeh vrsticah: `se_color_fold_min_ms` 400 → **0**, `se_lead_target_early_ms` 75 → **110**.
Migracija: `supabase/dsp_config_2026_07_30_v143_lead_fold_ceiling_migration.sql`.

**Zakaj fold proč:** dodan je bil, ko je mreža nihala 70↔190 in je barva utripala. Z odpravljeno
oktavo (mreža 190 v 96 % oken) tistega vzroka ni več, fold pa zdaj samo še jemlje kadenco:
veriga sproži na ~64 % dob, fold pa šteje **sprožitve**, ne dob, zato dve sprožitvi obsežeta tri
dobe. Brez folda pade barva na vsako sprožitev ≈ 500 ms pri 188 BPM (~2/s), kar ostane pod
pragom za burst (3/s). Absolutna meja 250 ms v `colorSwapAllowed` ostaja kot zaščita pred strobom.

**Zakaj strop 210:** meje `BeatDetector` so v tem buildu prvič remote-nastavljive. 192 je bil
strop, ob katerega je bil ~190 BPM material trajno pripet — natanko to je sprožalo `isRailed`
in predajalo mrežo native oceni, zataknjeni na 70. Učinek šele ob 1.4.3 buildu.

**Povrnitev:** `se_color_fold_min_ms = 400`, `se_lead_target_early_ms = 75`, `bpm_range_max = 192`.
Če `swap_burst` spet naraste, je nestabilna mreža in ne fold.

**POPRAVLJENO isti dan — izklop folda je bil napačna presoja.** Prva 1.4.3 seja (`e7b0ea17`,
9 min, mreža stabilna na 189 BPM) je dala **`swap_burst` = 169** proti 2–3 s foldom. Domneva,
da je bil fold potreben le zaradi nihanja oktave, je bila napačna: pri 189 BPM je sprožitev na
vsako dobo že sama po sebi ~1,9/s in v grozdih preseže prag 3/s. Fold vrnjen na **400** na
obeh vrsticah. Kar ostaja odprto, je da `colorFoldStride` šteje **sprožitve** in ne dob —
pri ~64 % FIRE deležu zato stride 2 pomeni ~3 dobe. To je koda, ne konfiguracija, in čaka
oceno leada iz prve zaključene 1.4.3 seje.

**Kar dvig stropa je dal** (`e7b0ea17`, `bpm_range_max` še ni aktiven, guard=0 pa je):
mreža 189 BPM, `goff_sd` **48,1 ms** — najboljši izmerjeni doslej (bilo 100–160), `lock` 0,992,
`good_ratio` 0,465 — tudi najboljši. `oct` = 0.

### 2026-07-30 (pozno) — oktava rešena, `swq` prvič izmeril, kje smo

**Potrditev popravka.** Seja `51db82d0` (1.4.2, 10 min, `aa_railed_ioi_guard=0`) proti
`880ea8ab` (isti build, guard=1):

| | guard ON | guard OFF |
|---|---|---|
| mreža | 70 BPM v 65 % oken | **190 BPM v 96 %** |
| `src_nat` | 1,0 | **0,013** |
| razmerje dart/mreža | 2,7 | **1,00** |
| `goff_sd` | 100–160 ms | **58,5 ms** |
| `swap_burst` | 296 → 2 | **3** |
| `good_ratio` | 0,422 | **0,459** (najboljši doslej) |

Oktavni problem, ki je bil vzrok vseh treh terenskih simptomov, je odpravljen z eno
konfiguracijsko vrstico.

**Prvi `swap_quality` blob** (n=581) — modul, vklopljen zjutraj, je oddal svoj prvi podatek:

```
late 413 (71 %) | early 132 (23 %) | ontime 36 (6 %)   off_mean +31,8 ms
hist [<-60: 73, -60..-30: 51, -30..-15: 19, ±15: 18, +15..+30: 16, +30..+60: 189, >+60: 215]
cov_mode 3  cov_reg 0,73
```

Dve stvari, ki ju doslej nismo mogli videti:

1. **71 % menjav je prepoznih, samo 6 % točnih** (±25 ms). 215 jih je več kot 60 ms pozno.
   Ker je `goff` −52,6 ms (mreža prehiteva glasbo) in menjava zaostaja za mrežo 32 ms, pade
   menjava ~20 ms pred zvok — cilj `se_lead_target_early_ms` pa je 75 ms. **Manjka ~55 ms.**
   Vzrok je strukturen: `AdaptiveFireLead` zapira zanko na `goff`, torej meri, kje je
   **mreža**, ne kje je **menjava**. Zamik med FIRE in dejansko zamenjano barvo zanka ne vidi.
2. **Razmik med menjavami je 3 dobe** (73 % konsistentno), ne 2 kot bi dal fold 400.
   Razlaga: veriga sproži na ~64 % dob (1233 FIRE-ov na ~1924 dob), fold pa šteje FIRE-e,
   ne dob — 2 FIRE-a torej obsežeta 3 dobe. Pri 188 BPM to pomeni barvo vsakih ~1,05 s,
   kar je uporabnikovo "ne zamenja, kjer je jasen beat".

**Kaj sem spremenil:** `se_lead_target_early_ms` 75 → **110** (ena ročica, obstoječa, clamp
40–140). Naslavlja točko 1 — pričakovanje: `off_mean` proti 0, `late` delež dol, `ontime` gor.
Točke 2 se nisem dotaknil: zahteva odločitev med več menjavami in tveganjem, da se utripanje
vrne, in to ni moja odločitev.

**Povrnitev:** `se_lead_target_early_ms = 75`.

**Izid:** še meri.

### 2026-07-30 (večer) — strop tempa je bil past, ne varovalo

**Kaj:** `aa_railed_ioi_guard = 0` za 1.4.2 (takoj, brez APK). Koda: `bpm_range_min` /
`bpm_range_max` sta končno ožičena v `BeatDetector` — kolona je obstajala od začetka in
ni bila povezana z ničimer, zato je bil strop 192 dejansko trdo kodiran.

**Prijava:** webapp kaže, da je vse v redu, v resnici pa efekt pogosto ne menja na jasno
dobo, ni konsistenten, in — najbolj povedno — *"menja na vsako drugo, potem vmes prestavi
in je za dve premaknjen, potem spet vsako drugo"*.

**Kaj so pokazali podatki** (seja `880ea8ab`, 1.4.2, 43 min):

| | vrednost |
|---|---|
| Dart ocenjevalnik | **190 BPM v 100 % oken**, konsistentno |
| mreža | **70 BPM v 65 % oken**, 190 v 24 % |
| `src_nat` | 1,0 — ves čas native |
| OSF pri dobah | p50 0,592 proti povprečju 0,373 — **zdrav** |
| `oct` | **1** — Kotlinova pot prepolavljanja je sprožila enkrat |

**Veriga vzrokov, končno cela.** Glasba teče ~190 BPM. `BeatDetector._maxBpm` je 192, torej
sedi material eno enoto pod stropom — IOI histogram je trajno na svojem clampu, `isRailed`
bere true, in `aa_railed_ioi_guard` (dodan 2026-07-29 z utemeljitvijo "histogram na stropu
ni dokaz") preda mrežo native ocenjevalniku. Ta pa je zataknjen na 70 BPM. Guard je torej
pravilno ugotovil, da Dartu ni za zaupati, in krmilo predal nečemu slabšemu.
**Strop, ki ga resnični material doseže, ni varovalo — je generator napak.**

**Zakaj "prestavi za dve":** `colorFoldStride` računa iz trenutnega tempa mreže. Pri 190
(316 ms) je fold 2, pri 70 (857 ms) je 1. Mreža niha med njima, torej niha tudi fold —
vzorec "vsaka druga" se ob vsakem preklopu prestavi. Fold ni kriv; le naredi nihanje vidno.

**Zakaj webapp kaže zdravo:** `locked_pct` = 0,998. Mreža JE popolnoma stabilna — na napačni
oktavi. Vsaka metrika, ki meri stabilnost namesto pravilnosti, bo tak posnetek ocenila kot
odličen. Isti vzorec kot 2026-07-26 (glej `project_halftempo_visual_static`).

**`oct = 1` zapre eno vejo:** Kotlinova oktavna degradacija je v 43 minutah sprožila enkrat,
torej **ni kriva** in `native_alt_bass_ratio` ni tarča. Native resonator se zaklene nizko sam.
Točno zato je bilo prav, da tega prejšnjič nismo ugibali.

**Zastavica / ključ:** `aa_railed_ioi_guard = 0` (takoj). Nova ožičitev: `bpm_range_max`
(clamp 150–260) in `bpm_range_min` (30–100), privzeti vrednosti nespremenjeni, torej je
odsotnost kolone bit-enaka s prej. Rabi nov APK.

**Pričakovanje:** `src_nat` pade proti 0 (Dart 190 namesto native 70), mreža se ustali
okoli 190, fold ostane trdno 2 in "prestavljanje za dve" izgine. Po naslednjem APK-ju
dvigni `bpm_range_max` na ~210, da material sploh ne bo več blizu stropa.

**Povrnitev:** `aa_railed_ioi_guard = 1`; `bpm_range_max` nazaj na 192 (ali odstrani).

**Izid:** še meri.

### 2026-07-30 (popoldne) — meritev popravi jutranji popravek

**Prva seja po jutranjih spremembah** (`b5007525`, 1.4.1, 23 min, 809 oken) je izmerila,
kaj je vsaka od obeh sprememb naredila. Ena je bila prava, ena narobe:

| | 22:42 (prej) | b5007525 (po) |
|---|---|---|
| `pg` + `up` blokade | 501 | **0** |
| watchdog rešitve | 3 / 12 | **2** |
| menjave/s | 1,31 | 2,04 |
| **`swap_burst`** | 70 | **296** |

**Kaj to pomeni.** Parkiranje in zamrzovanje barve sta odpravljena — to je držalo.
Toda utripanje, ki ga je uporabnik prijavil takoj zatem, je **posledica te iste spremembe**:
burstov je 4× več. Prijava ni opisovala prejšnjega stanja, ampak novo.

**Zakaj `se_color_fold_min_ms = 320` tega ne bi rešil.** Porazdelitev tempa mreže v tej seji:
p50 155,9 / p75 172,4 / p90 181,8 / max 191,9. Fold pri 320 ms ujame samo mreže nad ~187 BPM
= **6,3 % oken**. Vrednost je bila izpeljana iz prejšnje seje, kjer je mreža nihala do 192, in
ne velja za to porazdelitev.

**Popravek (1.4.2):**
- `se_color_fold_min_ms` 320 → **400** — ujame vse nad ~150 BPM, torej ~55 % oken. Pri p50
  156 BPM (385 ms) korak 2 ⇒ barva ~770 ms, kar je ritem in ne strobo. Svetlost še naprej
  utripne ob vsaki zadržani sprožitvi, zato se ne vrne prejšnje "zamrzne".
- `se_ucm_pulse_only` 0 → **1** — revert jutranjega reverta. Podatki mu dajo prav: 193
  `ucm` (grid-forced, šibek dokaz) sprožitev je zdaj šlo skozi kot polne barvne menjave in
  prispevalo h grozdenju. Kot pulzi so bile pravilno obravnavane.
- `se_phase_guard_enabled` **ostane 0** — ta polovica jutranje spremembe je dokazano dobra
  (`pg` 379 → 0, `wd` 12 → 2, brez slabosti v `goff`).

**Pričakovanje:** `swap_burst` nazaj proti ~70 ali niže, `pg`/`up` ostaneta 0, `wd` ostane ≤ 2.
Če burst ostane visok, je grozdenje v samem nihanju mreže in ne v barvni kadenci — takrat je
naslednji korak plast 1 (oktava), z `oct` telemetrijo kot dokazom.

**Povrnitev:** `se_color_fold_min_ms = 320`, `se_ucm_pulse_only = 0` za `1.4.2`.

**Opomba (varnost, ločeno od DSP):** anon ključ iz `dart_defines/prod.json` ima **pisalne
pravice** na `dsp_version_config` — PATCH prek REST uspe. Ta ključ je v vsakem APK-ju, torej
lahko kdorkoli z dekompiliranim APK-jem spremeni DSP konfiguracijo celotne flote. Za tuning
je to udobno, za produkcijo ni. RLS bi moral dovoliti anon `select`, ne `update`.

### 2026-07-30 — 1.4.2: utripanje med dvema barvama = ista nestabilna oktava, druga stran

**Kaj:** Verzija `1.4.1+30` → **`1.4.2+31`**. Nov ključ `se_color_fold_min_ms = 320` in
prenos celotne konfiguracijske vrstice na 1.4.2.
Migracija: `supabase/dsp_config_2026_07_30_v142_row_and_colour_fold_migration.sql`.

**Prijava:** "barva ena se na beat spremeni na barvo dve in potem nazaj na barvo eno" —
bere se kot utripanje med dvema barvama, ne kot ritem.

**Kaj NI hrošč:** Basic po zasnovi izmenjuje **točno dve** barvi palete (`_showingA` toggle;
vsaka paleta v `models.dart` ima dve barvi). A→B→A samo po sebi je pravilno.

**Kaj JE hrošč — hitrost.** Pri mreži 192 BPM se barva zamenja vsakih ~312 ms; trije preklopi
v sekundi nehajo brati kot doba in začnejo brati kot strobo. To je **isti vzrok kot prejšnja
prijava, viden z druge strani**: mreža ne stoji na pol tempa, ampak **niha** med pol in polnim
(`src_nat` 0,50–0,62, razmerje 1,17–1,71, 20 BPM skokov v 11 min):

| mreža | barva na | kako se bere |
|---|---|---|
| ~95 | ~630 ms, pol jih varovala parkirajo | "ne menja na vsak beat", "zamrzne" |
| ~192 | ~312 ms | "menja tja in nazaj", utripanje |

Ena nestabilna oktava, dva nasprotna simptoma. (70 `swap_burst` dogodkov v 660 s — prag za
burst je **3** menjave v sekundi, ne 5; komentar nad konstanto je zastarel.)

**Zakaj obstoječa varovala tega ne ujamejo:** `colorSwapAllowed` ima absolutno mejo 250 ms
(hardcoded privzeti argument, brez remote ročice) in tempo-relativno 0,7 × `beatMs`. **Obe se
računata iz trenutnega tempa mreže** — ko se mreža podvoji, se obe prepolovita
(0,7 × 312 = 218 ms, pod absolutno mejo). Varovalo, umerjeno na količino, ki je napačna, te
napake ne more ujeti.

**Popravek:** `colorFoldStride` je zgrajen točno za to. Pri 320 ms:
mreža 192 → korak 2 → barva ~625 ms (utripanje izgine); mreža 95 → korak 1 → **nespremenjeno**
(počasna polovica nihanja se ne poslabša); mreža ≤158 → nedotaknjeno. Svetlost še vedno utripne
ob vsaki zadržani sprožitvi.

**Zakaj je bilo doslej 0:** Dart komentar ga veže na EVERY-BEAT mandat z 2026-07-06. Lastnik ga
je 2026-07-29 zamenjal s pravilom "dokaz najprej", ki izrecno pravi, da je sprožitev na vsako
drugo dobo sprejemljiva in da je polovično zvijanje dovoljeno. Ničla je ostanek preklicanega
pravila, ne živa odločitev.

**Prenos vrstice na 1.4.2 — obvezno pred buildom.** `fetchDspVersionConfig()` išče po
`AppInfo.version`. Build 1.4.2 brez vrstice 1.4.2 ne prebere ničesar in vse pade na Dart
privzete: `swq_enabled`, `clar_dgi_relief`, `native_superflux_enabled` (nazaj **ON** —
upokojeni arm!), `se_ucm_pulse_only` in `se_phase_guard_enabled` (nazaj na parkiranje barve),
htg/dgi/hb_fold. Točno tako se je izgubil prenos 1.3.0 → 1.3.1 (`bc_bias`, `ugoff`). Migracija
zato kopira **celo vrstico**, ne našteva ključev.

**Pričakovanje v A/B:** `swap_burst` → skoraj 0; menjave/min dol **samo** v oknih, kjer je
mreža nad ~187 BPM; `sphase`/`goff` nespremenjena. Če menjave/min padejo tudi pri normalnem
tempu, fold lovi legitimne hitre skladbe in je 320 prenizko.

**Povrnitev:** `se_color_fold_min_ms = 0` za `1.4.2`.

**Izid:** še meri.

### 2026-07-30 — barva je bila parkirana, ne izgubljena (terenska prijava)

**Prijava:** dve seji 1.4.1 (`1bf89275` 22:11, `f1f796d0` 22:42, obe basic, SM-G780G) —
barva se ne menja na vsak beat, vidno obstane in se potem prebudi, ne premika se
istočasno z glasbo, včasih kar preneha.

**Past v številkah:** `swaps_total` pravi 82–99 % dob. To NE pomeni menjave barve —
šteje sprožitve verige, ne dejanske zamenjave palete.

**Izmerjeni vzrok, dve plasti.**

*Plast 1 — mreža je oktavo prenizko.* Dart IOI tempo in tempo mreže se razlikujeta za
skoraj natanko 2×, in to točno takrat, ko arbiter uporablja native vir:

| `src_nat` | razmerje dart/mreža |
|---|---|
| ~1,00 | 1,87–2,20 (95,5 proti 192,0) |
| ~0,00 | 1,00–1,04 |
| 0,35–0,84 (preklaplja) | 1,17–1,71, 20 BPM skokov v 11 min |

**Ni regresija 1.4.1:** 1.4.0 kaže isto (18:06 razmerje 1,97; 09:53 2,20). Zato je
`hb_fold_enabled=1` — edina novost 1.4.1 na tem področju — **oproščen** in ostaja.

*Plast 2 — in to je tisto, kar se vidi.* Pri mreži na pol tempa pade vsak pravi glasbeni
beat **sredi** dobe mreže, in prav tam dva varovala zadržita barvo:

| seja | dob | `pg` | `up` | zadržanih |
|---|---|---|---|---|
| 22:42 (660 s) | 992 | 379 | 122 | **501 (~50 %)** |
| 22:11 (1754 s) | 2185 | 113 | 80 | 193 (~9 %) |

`pg` = fazno varovalo sredi dobe (utrip da, barvo parkira do naslednjega roba).
`up` = ucm→pulz degradacija. Veriga torej strelja na dobo, paleti pa je rečeno naj čaka.
Nato pade `wd` (12 in 3 watchdog rešitve) — paleta stoji, dokler je 7-sekundna meja
živosti ne prisili. **"Zamrzne in se prebudi" je natanko to** — izmerjeno, ne ugibano.

**Zakaj zniževanje `se_phase_guard_prox` NE pomaga:** varovalo blokira, dokler je
|faza − 0,5| < prox. Pri mreži na pol tempa pravi glasbeni beat leži **pri 0,5** — v
mrtvem središču blokiranega okna. Vsak prox nad spodnjo mejo 0,05 torej blokira ravno
tiste menjave, ki so glasbeno pravilne. Okno je treba umakniti, ne zožiti.

**Kaj sem spremenil (samo plast 2, oba reverta na Dart privzeto — nobena nova ročica):**
`se_ucm_pulse_only` 1 → **0** (A/B z 2026-07-20, nikoli potrjen, prenesen z vrstice 1.3.0)
in `se_phase_guard_enabled` → **0** (dokumentirani kill switch z 2026-07-18).
Migracija: `supabase/dsp_config_2026_07_30_unpark_colour_migration.sql`. **Deluje takoj,
brez novega APK-ja.**

**Pričakovanje:** menjave barve/min gor za približno delež zadržanih (~50 % v 22:42),
`wd` → ~0, `pg`/`up` → 0. Vizual naj neha obstajati. Ostane pa **ena barva na en glasbeni
beat pri mreži na pol tempa** — kar je tisto, kar uporabnik hoče — ne pa pravilna mreža.

**Tveganje, odkrito:** brez varovala bo FIRE sredi dobe na *pravilni* mreži zdaj zamenjal
barvo namesto zadržal — to je off-beat videz, ki ga je varovalo preprečevalo. Gledati je
treba `goff` / `sphase` razmaz na sejah, kjer je mreža prava (`src_nat` ~0, razmerje ~1,0).
Če se tam razmaže, gre varovalo nazaj gor in popravek se mora preseliti na plast 1.

**Zakaj se plasti 1 nisem lotil:** Kotlin ima pot za oktavno degradacijo
(`octaveFixEnabled` — prepolovi, ko so vmesne dobe šibke), katere bas-varovalo je zdaj
`native_alt_bass_ratio = 1.0`. Pri 1,0 test `bassWeak < bassStrong × 1.0` prehaja ob
**vsaki** najmanjši razliki, torej je varovalo praktično neaktivno in je utemeljen sum.
**Ampak:** števec prepolovitev (`octaveHalvesCount`) je v Kotlinu obstajal in ga Dart ni
nikoli prebral, zato ni nobenega dokaza, ali ta pot sploh sproži ali pa se resonator sam
zaklene na sub-harmonik. To sta dva različna hrošča z dvema različnima popravkoma —
ugibanje tu je natanko napaka, ki jo ta projekt ves čas plačuje.

**Novo merilo (koda, gre z naslednjim APK-jem):** `dspOctaveHalves` je speljan v
`beat_sample` kot `oct` (delta na okno). Prisoten ⇒ Kotlinova pot prepolavljanja je
sprožila; odsoten ⇒ resonator se je sam zaklenil nižje. Naslednja seja to odloči.
Datoteke: `performance_metrics.dart`, `audio_reactive_controller.dart`,
`session_event_logger.dart`, `visualizer_screen.dart`.

**Povrnitev:** `se_ucm_pulse_only = 1`, `se_phase_guard_enabled = 1` za `1.4.1`.

**Izid:** še meri.

### 2026-07-30 — Pulse in Flash dobila degradacijsko popuščanje (in našla starejšo luknjo)

**Kaj:** `beatTrigger()` v `visualizer_effects.dart` popušča oba pragova nizkega tiera
sorazmerno z degradacijo: `prag × (1 − clar_dgi_relief × degradationIndex)`. Nov ključ
`clar_dgi_relief`, za 1.4.1 nastavljen na **0,30** (enako kot `dgi_fire_relief`).
Migracija: `supabase/dsp_config_2026_07_30_clar_dgi_relief_migration.sql`.

**Zakaj:** Degradacija je od 1.4.0 zvezna (`dgi_enabled=1`) in trije porabniki pragove
popuščajo — adaptivni onset prag v detektorju, native gate, in fire-clarity v
`UnifiedBeatChain`. Prva dva sta skupna, tretji je **samo Basic**: verigo poganja
`SwapEffect` in nihče drug. Pulse in Flash sprožata prek `beatTrigger()`, katerega nizki
tier zadrži vse, dokler ni `clarity ≥ 0,5` ALI `gridTrust ≥ 0,5` — in prav ta dva signala
razdalja poteptata. Na drugem koncu dvorane je torej Basic streljal na popuščenem pragu,
Pulse in Flash pa utihnila na fiksnem. Ista glasba, dve različni sodbi, razlika je bila
samo v tem, po kateri poti efekt teče. 1.4.0 jima je dal časovni rob (`ant_enabled`),
popuščanja pragov pa ne — ostala sta na pol pretvorjena.

**Kar sem našel med tem — starejša in tišja napaka:** ključi `clar_*` so bili ožičeni
**samo** v `SwapEffect.applyRemoteConfig`. `visualizer_screen` konfigurira le tisti efekt,
ki ga zgradi, zato seja, začeta neposredno v Pulse ali Flash, `clar_*` **nikoli ni
uporabila** in je tekla na Dart privzetih. Nov ključ bi bil torej brez učinka točno za tista
dva efekta, za katera obstaja. Ožičenje je zdaj v `applyBeatTriggerRemoteConfig()`, klicano
neodvisno od izbranega stila. Posledica za nazaj: vsako prejšnje terensko branje
`clar_high_clarity` / `clar_grid_trust_min` je veljalo **samo za Basic seje**.

**Obseg:** Pulse in Flash. Basic ne kliče `beatTrigger` — nespremenjen. Flow (`BarsEffect`)
ima svoj gate na taktni mreži (`bpmConfidence ≥ 0,25`), ne na clarity, zato je namenoma
nedotaknjen. Flashev `fe_trust_gate` (conf ≥ 0,28) **ni** popuščen — obstaja zato, da
prepreči "vtripa preveč", in njegovo rahljanje je ločen poskus z nasprotnim tveganjem.

**Zastavica / ključ:** `clar_dgi_relief` (Dart privzeto 0,0 = brez učinka; omejeno na 0,6,
zato prag ne pade pod 0,2 — mrtev signal še vedno zadrži, kar pokriva test).

**Pričakovanje v A/B** (Pulse/Flash seje na razdalji): aktivnost/min **gor**, `good_ratio`
gor ali enako, `goff` / razmazanost faze **se ne sme razširiti** (tam bi se pokazalo, če
popuščanje spusti skozi off-beat hevristične pulze), freeze/boredom dol ali enako.
Basic seje morajo biti bit-enake — vsak premik tam pomeni, da je ušlo ožičenje.

**Povrnitev:** `clar_dgi_relief = 0` za `1.4.1`.

**Izid:** še meri — potrebuje nov APK (koda ni v trenutnem buildu).

### 2026-07-30 — SuperFlux upokojen; merilnik kakovosti menjav vklopljen

**Kaj:** Za 1.4.1: `native_superflux_enabled = 0` (bil 1 od 2026-07-29) in
`swq_enabled = 1`. Samo konfiguracija, nobene spremembe kode.
Migracija: `supabase/dsp_config_2026_07_30_superflux_retired_swq_on_migration.sql`.

**Zakaj — najprej lestvica, ker od nje visijo vsi pragovi.** Telemetrijski `osf` je
normaliziran (`osf / osfRunningMax`, `AudioReactivePlugin.kt:1050`), zato premik
lestvice premakne vse OSF-pragove naenkrat. Surova povprečja bi mešala lestvico z
glasnostjo, zato je OSF razdeljen po `rms_db` (isti telefon, isti dan; B = ena seja
`1bf89275` z `remote_cfg n=14`, A = štiri seje istega dopoldneva z `n=13` + vsa 1.4.0):

| rms_db | A povprečje → B | A p95 → B p95 |
|--------|-----------------|---------------|
| −40..−35 | 0,230 → 0,102 | 0,418 → 0,184 |
| −35..−30 | 0,232 → 0,120 | 0,434 → 0,225 |
| −30..−25 | 0,262 → 0,147 | 0,431 → 0,215 |
| −25..−20 | 0,286 → 0,155 | 0,411 → 0,224 |

Pri enaki glasnosti torej cela porazdelitev pade na ~45–55 % prejšnje. Ostrina
(p95/p50), ki naj bi se dvignila, se ni: 1,66 v B proti 1,44–1,80 v izhodišču — v šumu.
Max-filter je signal stisnil, ni pa bolje ločil vrhov od dna.

**Ali je treba prekalibrirati tiste štiri pragove?** Ne. Adaptivna pot je pragu že sama
sledila navzdol (`avg_thresh` 0,348 → 0,136 v locked, `osf_gate` 0,522 → 0,429). Prag ni
stal na napačnem mestu — poslabšalo se je razmerje signal/dno. Zato bi prekalibracija
`native_osf_beat_thresh` / `native_adaptive_osf_floor` / `htg_onset_min` / `sr_osf_gate_*`
tega arma ne rešila; z izklopom SuperFluxa se lestvica vrne na staro in te štiri številke
ostanejo veljavne, nespremenjene.

**Izid SuperFluxa: povrnjeno.** Vse tri "ne sme" vrstice iz migracije 2026-07-29 so padle,
v isto smer kot parkirani test v1.2.3:

| Metrika | A → B | Zahteva |
|---------|-------|---------|
| `goff_sd`, locked | 100,7 → 161,6 ms (p50 91,6 → 158,1) | se ne sme razširiti |
| BPM skoki/min | 0,38 → 0,67 | se ne sme dvigniti |
| `locked_pct` | 0,93–0,99 → 0,907 | ≥ 0,93 |
| `good_ratio` (na dobo) | 0,386–0,46 → 0,335 | naj se dvigne |

Dva neodvisna testa (v1.2.3 na drugi strojni opremi in drugi glasbi, zdaj 1.4.1) kažeta
isti podpis, zato velja klavzula o upokojitvi iz 07-29 migracije: arma ne ponavljamo.
Pošteni zadržki: B je ena seja, nalaganje je bilo delno, material je bil bolj kaotičen
(del seje `clock=drifting`). Verdikt nosi glasnostno izravnan premik lestvice in ponovitev
v1.2.3 podpisa, ne posamične razlike te ene seje.

**swq_enabled — zakaj zdaj.** `SwapQualityMonitor` je v kodi od 1.3.0, a ni nikoli tekel:
zastavica je bila prižgana na vrstici 1.3.0, preden je bila koda v APK-ju, in se ni prenesla
naprej. V 1.4.1 buildu koda JE, ožičena je v `visualizer_screen.dart:3207` (menjava →
`recordSwap`) in oddana ob koncu seje (`:1796`). Meri odklon menjave v predznačenih
milisekundah (predznak kot `goff`: + = prepozno) in histogram razmikov v dobah, samo v
locked stanju. Vklop v isti migraciji kot izklop SuperFluxa je nameren: merilnik hočemo
brati nad znano dobrim izhodiščem.

**Zastavica / ključ:** `native_superflux_enabled=0`, `swq_enabled=1`.
`swq_tol_ms` (25) in `swq_min_conf` (0,5) puščena na Dart privzetih — ena ročica naenkrat.

**Pričakovanje v A/B:** v `app_sessions.events` se pojavi dogodek `swap_quality` z `n > 0`,
`off_mean` v ms, `cov_mode` ≈ 2 in `cov_reg` kot delež pravilnosti. Nič drugega se ne sme
premakniti — če se katera DSP metrika premakne, monitor ni tako pasiven, kot je zasnovan,
in gre zastavica takoj nazaj na 0. Ker izhodiščni `goff` teče okoli −60 ms s sd ~100, bo
pri toleranci 25 ms večina menjav uvrščena kot "prezgodaj", ne "točno" — to je poštena
meritev, ne napačno nastavljena toleranca; podrobnost nosi histogram (±15/30/60 ms).

**Povrnitev:** `native_superflux_enabled = 1` (vrne SuperFlux) oz. `swq_enabled = 0`
(ugasne merilnik) za `1.4.1`.

**Izid:** še meri — čaka naslednji večerni test.

### 2026-07-29 — držan ton je menjal barvo sredi tona ("trobenta")

**Kaj:** Nova ključa `se_sustained_grace=4` in `se_wd_respect_hold=1` za 1.4.0.
Koda: `unified_beat_chain.dart` — glasnost ne šteje več kot dokaz dobe, ko ni bilo
nobenega onseta 4 dobe zapored; `visualizer_effects.dart` — namerno mirovanje verige
izvzame watchdog.

**Zakaj:** V verigi je že obstajala zaščita `sustained-weak suspension`, v komentarju
izrecno poimenovana "trumpet solo" — in **se ni nikoli vklopila**. Ura živega dokaza se
je osveževala z `clarity >= fireClarity`, `clarity` pa je *glasnost × zaupanje v tempo*.
Držan ton je glasen, vztrajnik teče naprej, zato clarity ostane visoka vsak okvir in
suša se ne sproži. Redesign 2026-07-07 je isto napako že odkril pri `gridTrust` in jo
odstranil iz te ure — popravil je eno luknjo in identično pustil v `clarity`.
Druga polovica: tudi ob pravilnem mirovanju je watchdog po 4500 ms vsilil menjavo, kar
je *bila* tista menjava sredi tona.

**Zastavica / ključ:** `se_sustained_grace` (Dart privzeto 0 = izklop), `se_wd_respect_hold`.

**Pričakovanje v A/B:** swapi med zadržanimi inštrumentalnimi/vokalnimi pasusi → 0;
swapi na pravo dobo med normalno glasbo nespremenjeni. Tiha, a resnična glasba ne sme
trpeti — test poganja clarity 0.1 z onseti in še vedno dobi sprožitev na vsako dobo.

**Povrnitev:** `se_sustained_grace = 0`, `se_wd_respect_hold = 0`. Commit `ff4a623`.

**Izid:** še meri — čaka jutranji test.

---

### 2026-07-29 — učilnik se je učil po oceni, ki se nikoli ne premakne

**Kaj:** `learn_score_v2=1` za 1.4.0. `DspLearner` dobi novo ciljno funkcijo.

**Zakaj:** `DspLearner` je vpet (`main.dart:137`) in prilagaja 7 parametrov zaznave na
napravo, z notranjim pasom in zavoro obžalovanja. Ampak je optimiziral
`100*(1 - 0.6*searching - 0.4*freeze)`, na terenu pa je `searching` 0–3 % in `freeze` ~0
⇒ ocena **97–100 v vsaki seji**. Seja z gridom, ki je ves čas stal na 190 BPM, je dobila
enako oceno kot pravilna. Zavora je primerjala dve nepremični številki — učilnik ni mogel
vedeti, ali je njegov popravek pomagal. **Prilagajal se je na slepo na vsaki napravi.**

**Zastavica / ključ:** `learn_score_v2` (Dart privzeto 0).

**Pričakovanje v A/B:** naučeni override-i se začnejo premikati v korelaciji s
stabilnostjo tempa namesto naključno. Izmerjena ločljivost: stara ocena loči popolno
sejo od izmerjene napake za < 1.5 točke, nova za > 45.

**Povrnitev:** `learn_score_v2 = 0`. Commit `89b32ee`.

**Izid:** še meri.

---

### 2026-07-29 — pravilo EVERY-BEAT zamenjano z EVIDENCE-FIRST; zlaganje dvojnega tempa vklopljeno

**Kaj:** `CLAUDE.md` pravilo 6 prepisano po odločitvi lastnika. `htg_enabled=1`,
`htg_onset_min=0.25`, `htg_min_bpm=160`, `htg_hold_ms=6000`, `htg_weak=0.30` za 1.4.0.

**Zakaj:** Lastnik: *"zanašamo se na oprijemljive podatke, da je tempo pravilen … zelo
hiter ritem verjetno ni pogost … ni nič narobe, če zamenjamo na vsako drugo."* Staro
pravilo je zlaganje izrecno prepovedovalo. Grid stoji na 186–190 BPM cele seje (96 %
oken v `fe951790`, 93 % v `6cf34d0b`) ob `lock: EXCELLENT`.
Zakaj je zlaganje prejšnjič odpovedalo: `htg_onset_min` je bil **0.5**, izmerjeni
`osf_avg` te flote pa je **0.18–0.33** — prag podpore je stal *nad* povprečnim onsetom,
zato se pravi vmesni udarci niso nikoli šteli in vsaka hitra mreža je izgledala
podvojena. 0.25 je tik pod izmerjenim povprečjem.

**Zastavica / ključ:** `htg_enabled`.

**Pričakovanje v A/B:** seje na 180–190 BPM padejo na ~90–95; `bpm_jump` redkejši;
swapov na pravo dobo proti 1.0.

**Povrnitev:** `htg_enabled = 0`. Commit `3485aa3`.

**Izid:** še meri. **Opozorilo:** seja `07-29 00:44` je bila spet na 190.1 BPM — ni
potrjeno, ali je bil guard za to sejo že aktiven.

---

### 2026-07-29 — anticipacija dobe za Pulse in Flash

**Kaj:** Nov `lib/audio/beat_anticipator.dart`. `ant_enabled=1`, `ant_lead_ms=75` za 1.4.0.

**Zakaj:** Samo `SwapEffect` je tekel skozi `UnifiedBeatChain`, ki sproži `fireLeadMs`
**pred** napovedano dobo in tako nadoknadi ~70–100 ms poti mikrofon→piksel. Pulse in
Flash sta klicala `beatTrigger()`, ki sproži **reaktivno** ob `isBeat` — torej celo
zakasnitev prepozno, vsako dobo, vso sejo. Zato je Basic sedel na dobo, ostala dva pa za
njo. Deli se **samo časovni rob**; vsak efekt obdrži svojo instanco, svoje gate in svoj
izgled. Flow namenoma ni vpet — njegova slika prosto teče po taktni mreži.

**Zastavica / ključ:** `ant_enabled` (Dart privzeto 0 ⇒ reaktivni rob gre nespremenjen skozi).

**Pričakovanje v A/B:** Pulse in Flash vizualno sedeta na dobo kot Basic; swapi na beat
nespremenjeni.

**Povrnitev:** `ant_enabled = 0`. Commit `fd34c97`.

**Izid:** še meri — rabi nov build.

---

### 2026-07-29 — telemetrija vira tempa (`src_nat`, `dart_bpm`)

**Kaj:** Dva nova stolpca v `beta_dsp_log` + **razširjen sprožilec**
`beta_dsp_log_append_arrays()`. `AnalyzedAudio` dobi `bpmSourceIsNative` in `dartBpm`.

**Zakaj:** Grid stoji na meji ~190 BPM cele seje, oktavo pa lahko zagreši **eden od dveh**
ocenjevalnikov (native resonator ali Dart IOI histogram) in v naloženi telemetriji ju ni
bilo mogoče ločiti. Ugibanje je enkrat že stalo vklopa `HalfTempoGuard`.
Branje: če se `dart_bpm` ujema z `bpm` pri ~190, oktavo zagreši histogram; če
`dart_bpm` kaže ~95 ob `bpm` 190, jo zagreši native, `src_nat` pa pove, koliko seje je
imel v lasti.

**Zastavica / ključ:** brez — čisto opazovalno, noben del DSP ju ne bere.

**Pomembno:** oba stolpca sta dodana tudi v sprožilec. Vsak polje, ki v njem manjka, se
ob vsakem 2-minutnem flushu **prepiše** namesto doda in postane zamaknjeno glede na
`bpm`/`t_s` — napaka, ki jo je migracija 2026-07-26 popravljala za 27 stolpcev.

**Povrnitev:** ni potrebna. Commit `7f623c3`.

**Izid:** čaka prve podatke.

---

### 2026-07-29 — hitrejši zagon: `bc_warmup_music_anchored=1`

**Kaj:** Vklopljeno za 1.4.0 (koda že obstaja, bila je dark).

**Zakaj:** Hitri warm-up se je začel ob odprtju aplikacije. Če je glasba prišla čez nekaj
sekund, je bilo okno pokurjeno na tišini in prvi takti so se lovili. Zdaj se ura zažene
ob prvem nesilentnem okvirju.

**Pričakovanje v A/B:** čas do locka pod 10.3 s (1.4.0 povprečje); najslabši primer pod 24 s.

**Povrnitev:** `bc_warmup_music_anchored = 0`.

**Izid:** še meri.

---

### 2026-07-28 — watchdog 7000 → 4500 ms

**Kaj:** `se_watchdog_max_hold_ms = 4500` za 1.4.0 (stolpec dodan isti dan).

**Zakaj:** Izmerjena zamrznitev 6 s (`freeze_pct 0.947`, resnost HIGH) tik po 16 s tišine
in 12 s izgube locka, ob `freeze_escapes = 0` — 7-sekundni prag ji je za las ušel.

**Pričakovanje v A/B:** `freeze` dogodki/uro → 0.

**Izid:** seja `07-28 20:06` (46 min, najdaljša) je imela **0 zamrznitev in 0
swap_drought** — prvi tak vzorec. n=1. **Stranski učinek:** prispeval je k menjavam sredi
držanega tona; ublaženo z `se_wd_respect_hold` 2026-07-29.

---

### 2026-07-28 — trije popravki napak iz 1.4.0 (device parity, saturacija, native decay)

**Kaj:** `device_threshold_normalizer.dart` — invariant "parity sme gate samo popuščati"
prestavljen na eno mesto (`clarityFloor`/`nativeConfFloor`/`nfAbsMin`); pri `nf_abs_min`
je manjkal in je lahko prag **dvignil**. `audio_analyzer.dart` — saturacijski protiukrep
časovno omejen (`sat_max_hold_ms`, privzeto 4000). Kotlin+Swift — odstranjen razpad
`nativeTempoConf`.

**Zakaj:** (1) Glasna seja ima vse percentile visoke; surovi trigger bi dvignil prag šuma
in zaprl SNR gate. (2) `isSaturating` je pri zvočniku ob telefonu **kronično**, ne
prehodno stanje — fazna korekcija je bila trajno prepolovljena in grid ni imel s čim
popravljati. (3) Razpad je bil aritmetično nemočen: EMA vrne `conf` z utežjo 0.1 vsak
klic, ~100× hitreje od 0.98/s, ravnovesje se premakne ~0.4 %. Če bi ga ojačal, bi conf
padel pod native pragova 0.45 in 0.30 in native beati bi ugasnili.

**Izid:** Telemetrija je kasneje pokazala, da sta (1) in (2) na terenu **večinoma
neaktivna** — `agc_gain` je tekel 2.0–6.9 (nikoli blizu praga 0.5), trigger nf pa se
klampa na ≤ 0.005 ob izmerjenem nf 0.005–0.064. Popravka sta kljub temu pravilna in
testa pribijeta invarianta. Commit `540df00`.

---

### 2026-07-28 — rollback 1.4.0 NAPISAN IN NIKOLI POGNAN

**Kaj:** `dsp_config_2026_07_28_140_rollback_to_baseline_migration.sql` označen SUPERSEDED.

**Zakaj:** Po terenskem poročilu ("zamuja ali prihiteva", "ne menja efekta") sem pripravil
vrnitev vseh osmih vzvodov na 0. Telemetrija je nato pokazala, da bi bilo to **poslabšanje**.
Pri **enakem tempu** (oba ~123 BPM; surova primerjava je bila zavedena, ker je v 1.4.0
igrala hitrejša glasba):

| | 1.3.2 | 1.4.0 |
|---|---|---|
| dogodkov na pravo dobo | 0.937 | **1.013** |
| locked | 0.874 | **0.957** |
| gate_pass | 0.902 | **0.953** |
| swapov na dobo | 0.601 | **0.756** |

Prav tako **ni upada znotraj seje** — yield skozi sejo v obeh verzijah rahlo *raste*.

**Izid:** povrnitev opuščena, datoteka obdržana z analizo v glavi.

---

### 2026-07-27 — 1.4.0: osem faz za degradirane pogoje, vse prižgane naenkrat

**Kaj:** Nova vrstica `dsp_version_config` za 1.4.0, zgrajena s kopiranjem 1.3.2 (vse
prejšnje nastavitve podedovane), plus vseh osem novih zastavic na 1: `rgm_hyst_enabled`,
`sat_enabled`, `dgi_enabled`, `nsb_enabled`, `vcal_recal_enabled`, `dtn_ext_enabled`,
`native_stale_enabled`, `gs_shared_lead_enabled`. Novi moduli: `degradation_index.dart`,
`regime_hysteresis.dart`, `no_sub_bass.dart`, razširitve `BeatClock`/`BeatDetector`/
`DeviceThresholdNormalizer`/`VenueCalibrator`/`UnifiedBeatChain`/`GridDescriptor`/
`AdaptiveFireLead`, native staleness bit. Wire format 97 → 99 bajtov.

**Zakaj:** Flota 1.3.0: le 51.6 % dob prečisti vse gate, OSF single-gate failure 46.6 %,
`ucm` swapi 20–55 % sej.

**Zakaj vse naenkrat:** lastnik je izrecno zahteval najboljšo nastavitev; vsaka faza je
omejena na režim, ki ga druge ne dotikajo. **Retrospektivno je bila to napaka** — ko je
prišla pritožba, ni bilo mogoče pripisati krivde nobenemu posameznemu vzvodu.
Namenoma **ni** spremenjeno: `native_reblend_conf` ostaja 0.30.

**Povrnitev:** vsaka faza ima svoje stikalo; skupna vrstica je v SUPERSEDED migraciji.

**Izid:** boljše od 1.3.2 pri enakem tempu (tabela zgoraj); oktava tempa **ni** rešena.

---

### 2026-07-27 — `se_color_min_gap_frac` 0.85 POVRNJEN (poslabšal ritem, ne izboljšal)

**Kaj:** `se_color_min_gap_frac` za 1.3.2 nastavljen nazaj na `null` ⇒ velja privzeta vrednost
0.7 iz Darta (`visualizer_effects.dart:387`).

**Zakaj:** Vzvod je bil vklopljen, da bi bila menjava barv bolj enakomerna. Meritev na 7 sejah
kaže nasprotno. Ker SNR prostora razloži ~84 % variance ritma, primerjam **ostanek** =
izmerjen cadence cv − cv, ki ga napove SNR prostora (nižje je bolje):

| verzija | sej | SNR | cv izmerjen | cv pričakovan | **ostanek** | menjav/dobo |
|---|---|---|---|---|---|---|
| 1.3.0 | 26 | 10.43 | 0.393 | 0.311 | **+0.082** | 0.647 |
| 1.3.1 | 11 | 5.91 | 0.546 | 0.444 | **+0.102** | 0.548 |
| 1.3.2 | 7 | 6.25 | 0.602 | 0.431 | **+0.172** | 0.503 |

Pri primerljivih prostorih (SNR ≥ 5.5) je mediana ostanka 1.3.1 ≈ +0.036, 1.3.2 ≈ +0.137;
6 od 7 sej 1.3.2 ima pozitiven ostanek, najslabši sta prav najdaljša in najbolj tiha
(5aba5d44 107 min, +0.179; 1ab74295 +0.190).

**Mehanizem:** vrata `colorSwapAllowed` menjave ne **prestavijo**, ampak jo **zavržejo**
(FIRE se degradira v svetlobni utrip). Pri 0.85 doboe se zaporedje presledkov razpre v
1–2–1–3 dobe namesto enakomernega, torej je varianca večja, ne manjša. Vzvod dela ravno
obratno od namena.

**Zastavica / ključ:** `dsp_version_config.se_color_min_gap_frac` = `null` (1.3.2).

**Pričakovanje v A/B:** ostanek cadence cv pade nazaj proti +0.10 ali nižje; menjav/dobo se
vrne proti 0.55.

**Povrnitev:** `update dsp_version_config set se_color_min_gap_frac = 0.85 where app_version = '1.3.2';`

**Izid:** povrnjeno (vzvod ubit).

### 2026-07-27 — primerjava verzij pokaže tudi okolje (sicer primerjamo prostore, ne verzij)

**Kaj:** Webapp povsod, kjer primerja verzije, zdaj prikaže tudi povprečni SNR prostora:
nov stolpec **SNR (room)** v tabeli Version telemetry (obe postavitvi — Overview vrstice in
transponirana Versions tabela), nova ploščica **SNR (room)** v `VersionCompareHero`, ter
rumeno opozorilo nad ploščicami, ko se okolji dveh verzij razlikujeta dovolj, da samo prostor
premakne pričakovani `cadence cv` za ≥ 0,05. SNR namenoma **ni** obarvan zeleno/rdeče — ni
ocena, je okoliščina.

**Zakaj:** izmerjeno na 1.3.x kohortah (končane seje, prod):

| verzija | sej s SNR | povpr. SNR | pričakovani cadence cv |
|---|---|---|---|
| 1.3.0 | 25 | 10,62 | 0,31 |
| 1.3.1 | 11 | 5,91 | 0,44 |
| 1.3.2 | 3 | 4,51 | 0,51 |

1.3.2 je bila testirana v bistveno težjih prostorih kot 1.3.0. Ker SNR pojasni ~84 % variance
v rednosti barvne kadence (`CADENCE_SNR_MODEL`), je bila vsaka razlika "1.3.2 je slabša od
1.3.0" pretežno meritev sobe, ne buildov. Brez tega stolpca tega ni bilo videti nikjer.

**Zastavica / ključ:** ni je — samo prikaz. Podatek se bere z JSON-potjo
`snr_est:report->audio_input->snr_est` neposredno v obstoječih poizvedbah `app_sessions`
(cel `report` se ne prenaša). Povprečje je **na sejo**, ne na DSP vrstico, da dolge seje ne
prevladajo.

**Pričakovanje v A/B:** ni A/B — odslej je vsak A/B berljiv. Ko primerjaš dve verziji,
najprej poglej SNR; če se opozorilo prižge, deltam desno ne verjemi kot vzročnim.

**Povrnitev:** odstrani stolpec `"SNR (room)"` iz `VERSION_METRIC_HEADERS` in klic
`environmentConfounded` iz `VersionCompareHero.tsx`. Agregata (`avgSnrEst`) lahko ostaneta —
sta neškodljiva.

**Izid:** obdržano.

### 2026-07-27 — ocena se meri glede na okolje, ne absolutno

**Kaj:** V `webapp/lib/analysis.ts` je nov model `CADENCE_SNR_MODEL` +
`expectedCadenceCv(snr)`. Postavka »Swap cadence regularity« se zdaj ocenjuje po **razliki**
med izmerjenim cv in tistim, ki je pri danem SNR sploh dosegljiv, ne po absolutnem pragu.
**Zakaj:** Meritev na 39 končanih sejah 1.3.x (27. 7.): `cv ≈ 0,859 − 0,234·ln(snr_est)`,
**R² = 0,84**. Okolje pojasni 84 % razpršenosti kakovosti slike. Ocena v poročilu na napravi
pojasni le 28 % (R² 0,28) — seja pri SNR 1,4 je dobila 75, seja pri SNR 20 pa 80.
Absolutni prag torej večinoma meri, v kateri sobi je telefon stal, ne kako dela app.
Posledica prej: tiha soba = vse videti pokvarjeno, in učinka spremembe konfiguracije
ni bilo mogoče videti.
**Zastavica / ključ:** ni je — samo webapp, ne vpliva na app.
**Pričakovanje v A/B:** sprememba konfiguracije se vidi kot premik razlike (rezidual),
neodvisno od prizorišča. Seje v tihem prostoru niso več avtomatsko »slabe«.
**Povrnitev:** v postavki cadence uporabi le vejo `expected == null` (absolutni pragovi).
**Izid:** še meri. Model ponovno prilagodi, ko bo flota večja ali ko se logika menjav
bistveno spremeni: `regr_slope`/`regr_intercept`/`regr_r2` od cv na `ln(snr_est)`.

### 2026-07-26 — ocena v webappu se je "zatikala" na 8.00 (stopničast strop)

**Kaj:** V `webapp/lib/analysis.ts` je bil strop za počasen prvi lock trda vrednost 8.0.
Zdaj je zvezen: 30 s → 9,5; 60 s → 8,0; 120 s → 7,0; 240 s → 6,0.
**Zakaj:** Uporabnik je opazil, da ocena kaže točno 8.00, čeprav je vsota postavk večja.
Ni šlo za napako v seštevku — postavke so se seštele npr. v 9,6, nato pa jih je strop odrezal
na 8,0. Dve težavi: (1) pri 30,0 s ni stropa, pri 30,1 s pade za 1,6 točke; (2) seja s 116 s
in seja z 31 s sta dobili isto oceno. Zato je izgledalo "zataknjeno".
Sejo `1e832de3` (26. 7. ob 23:11, 1.3.2) je zaklenilo šele po **116 s** — to je resnična
težava, ne napaka merjenja, in se ujema s pritožbo "problem je največkrat na začetku, ko je
veliko šumov". Po popravku ta seja dobi ~7,1 namesto 8,00.
**Zastavica / ključ:** ni je — samo webapp, ne vpliva na app.
**Pričakovanje v A/B:** ocene se razpršijo; počasen start se vidi kot številka, ne kot plato.
**Povrnitev:** vrni `limit: 8.0` v `CAP_RULES` in odstrani `slowLockCeiling`.
**Izid:** obdržano.

### 2026-07-26 — barvni min-gap 0.7 → 0.85 (barve se ne držijo, utripanje)
**Kaj:** `se_color_min_gap_frac = 0.85` na 1.3.2. Barva lahko zamenja šele, ko je od zadnje
menjave minilo vsaj 0.85 dobe. Vse bližje se degradira v utrip svetlosti — efekt še vedno
sproži na vsako dobo (mandat EVERY-BEAT ostane).
**Zakaj:** terensko poročilo — »barva se zamenja in takoj nazaj, ena barva samo za moment«.
SwapEffect je **dvostanjski preklop** (`_showingA ? a : b`), zato vsaka odvečna menjava skoči
naravnost nazaj na prejšnjo barvo. `colorSwapAllowed` ima absolutno dno 250 ms; pri 0.7 je bila
tempo-relativna meja pri 177 BPM samo 237 ms, torej **nižja od absolutne — sploh ni delovala**.
Pri 0.85 je 288 ms, prava naslednja doba pa je 339 ms → zakonite menjave gredo skozi z 51 ms
rezerve, lažne pod-dobne pa ne.
**Zastavica / ključ:** `se_color_min_gap_frac` (do danes ni imel stolpca — glej vnos spodaj).
**Pričakovanje v A/B:** `cv` (koeficient variacije menjav-na-dobo) mora pasti z ~0.53 proti
~0.35; povprečje menjav-na-dobo sme rahlo pasti; `swaps_total` malenkost nižji. Če se barve
začnejo držati predolgo ali slika obstane, povrni.
**Povrnitev:** `update dsp_version_config set se_color_min_gap_frac = null where app_version = '1.3.2';`
**Izid:** še meri — nastavljeno pred testom 2026-07-27.

### 2026-07-26 — odklenjenih 83 modulskih ključev (med njimi cel `toa_*`)
**Kaj:** `dsp_config_2026_07_26_unlock_module_cfg_keys_migration.sql`. `dsp_version_config` ima
zdaj **304 stolpcev** (prej 222); `bootstrap.sql` popravljen enako.
**Zakaj:** prejšnje odklepanje je pokrilo 136 ključev registra `DspParams`. **Ni pa pokrilo
ključev, ki jih moduli berejo neposredno iz surovega cfg mapa** v svojem `applyRemoteConfig()` —
generator, ki hodi po registru, jih ne vidi (ista past kot `clar_icon_*`). Takih je bilo 83 in
vsi so bili trdo zaklenjeni: cel `toa_*` (tempo-octave arbiter), `tg_*` (transient guard),
`bdm_*` (drift monitor), vse ojačitve `bc_bias_*` (obstajal je samo `bc_bias_enabled`),
`se_unified_chain_enabled`, `se_watchdog_*` in `se_color_min_gap_*`.
**Zastavica / ključ:** ni. Vsi novi stolpci so NULL → **nič se ne spremeni v obnašanju.**
**Vir resnice:** `grep -rhoE "cfg\['[a-z0-9_]+'\]" lib` minus obstoječi stolpci. Ponovi to,
preden spet trdiš, da je kaj odklenjeno.
**Opomba o tipih:** `telemetry_heavy_enabled` / `telemetry_pause_flush` se berejo kot
`?.toString() != 'false'`, `telemetry_sample_pct` pa gre skozi `int.tryParse` — zato so
`boolean` / `integer`, ne `double precision`. Stolpec double bi se izpisal kot »0« in nikoli
ne bi ujel primerjave.
**Povrnitev:** `alter table dsp_version_config drop column if exists <ime>;`
**Izid:** aplicirano na produkciji. **Beta še čaka.**

### 2026-07-26 — ocena v webappu: dodana »Swap cadence regularity«
**Kaj:** `webapp/lib/analysis.ts` — proračun »Visual delivery« razdeljen: hitrost menjav 1.2 → 0.7,
novih 0.5 za **enakomernost** menjav. Skupek ostaja 10.
**Zakaj:** vse zadnje seje so kazale 9.5–9.65, kar ne pove ničesar. Razlog: vsaka dimenzija je
široka planota — hitrost menjav dobi polne točke kjerkoli med 20 in 150/min, zmrznitev 0 %,
dolgčas 0, zakasnitev »solo« → polno. **Nobena metrika ni merila, kar uporabnik dejansko vidi.**
Nova metrika meri `cv` menjav-na-dobo po oknih z zaklenjeno mrežo.
**Umerjeno na floti** (2026-07-26, n=36 sej 1.3.x, ≥30 zaklenjenih oken): glasne seje
(≥ −30 dBFS) so pri `cv` 0.30–0.31 **v vseh verzijah**, tihe pri 0.53–0.64. Stara ocena teh dveh
skupin ni ločila. Pragovi: cv ≤0.30 → 0.5 t; 0.45 → 0.3; 0.65 → 0.1; ≥0.90 → 0.
**Stranska ugotovitev:** razlika 1.3.0 proti 1.3.1 v tej metriki je bila **navidezna** — 23 od 24
sej 1.3.0 je bilo glasnih, 7 od 11 sej 1.3.1 tihih. Krivec je **tiho zvočno polje, ne verzija.**
**Povrnitev:** git revert spremembe v `webapp/lib/analysis.ts`.
**Izid:** `npx tsc --noEmit` čist.

### 2026-07-26 — opuščena načrtovana ročica `aa_native_gate_clarity` 0.45 → 0.30
**Kaj:** naslednja načrtovana ročica se **ne bo** izvedla.
**Zakaj:** izmerjeno na seji `7e4afe9b` — `clarity` na okno teče 0.80–0.85 skozi vso sejo
(samo prvi dve okni 0.35 in 0.54), torej daleč nad pragom 0.45. Znižanje praga ne bi naredilo
nič. Ročica je bila predlagana na domnevi, ne na meritvi.
**Izid:** opuščeno. To je bilo mogoče preveriti šele, odkar se `clarity` beleži na okno.

### 2026-07-26 — odklenjenih zadnjih 76 parametrov registra
**Kaj:** pognana `dsp_config_2026_07_26_unlock_remaining_registry_migration.sql` na produkciji.
`dsp_version_config` ima zdaj 222 stolpcev (prej 146) in se ujema z `bootstrap.sql`.
**Zakaj:** ključ registra brez stolpca je v terenu **trdo zaklenjen** na Dart privzeto vrednost —
spremeniš ga lahko samo z novo izdajo aplikacije. Takih je bilo 76, med njimi cel `native_*` sklop,
`pd_*` (zaznava pulza), `ag_*` (samodejno ojačanje) in `ps_*` (napovednik faze). Preverjeno:
**vseh 136 ključev registra ima zdaj stolpec, nič ni več trdo zaklenjeno.**
**Zastavica / ključ:** ni. Vsi stolpci so NULL, `applyMap()` pa upošteva samo številske vrednosti,
zato je NULL stolpec enak neobstoječemu — **nič se ne spremeni v obnašanju.**
**Povrnitev:** stolpci so prazni; za vrnitev sheme `alter table ... drop column`, a ni razloga.
**Izid:** aplicirano. Komentarji stolpcev iz migracije niso preneseni (samo dokumentacija —
vsebina je v datoteki migracije). **Beta še čaka.**

### 2026-07-26 — popravljen prožilec `beta_dsp_log_append_arrays` (27 polj se je prepisovalo)
**Kaj:** prožilec je obdeloval le 31 od 58 polj tabele `beta_dsp_log`. Preostalih 27 je navaden
UPDATE **prepisal** z zadnjim 2-minutnim kosom namesto da bi jih dodal. Po prvem izpisu so
vsebovala samo rep seje in bila zamaknjena glede na `bpm`/`rms`/`swap_count`.
**Zakaj:** vsaka časovna analiza tipa `unnest(bpm, gate_pass_pct)` čez sejo z več izpisi je bila
tiho napačna — vključno s prej navedeno vrednostjo »a2v 19 ms«. Ko dodaš nov stolpec polja, ga
moraš vpisati tudi v prožilec, sicer se ne dodaja.
**Manjkala so:** `a2v_lat_avg_ms`, `a2v_lat_max_ms`, `a2v_lat_samples`, `bass_ratio_avg`,
`battery_pct`, `beat_state`, `clarity`, `effect_rec`, `fade_pct`, `force_swaps`, `frame_drop_pct`,
`frame_p95_ms`, `gate_knee_margin_avg`, `gate_mask_avg`, `gate_nf_avg`, `gate_pass_pct`,
`gate_snr_avg`, `hpr`, `latency_ms`, `music_conf`, `novelty`, `onset_density`, `presence_avg`,
`rms_range`, `tg_rejects`, `thermal`, `transitions`.
**Zastavica / ključ:** ni — popravek sheme, aplikacija se ne spreminja.
**Povrnitev:** `supabase/dsp_telemetry_2026_07_26_append_trigger_all_columns.sql` (prejšnja
definicija je v zgodovini gita).
**Izid:** aplicirano na produkciji, preverjeno s testnim vpisom (tri zaporedne izpise — float8,
text, smallint in integer polja se pravilno dodajajo). Preverjeno tudi, da zdaj nobeno polje ne
manjka. **Stare vrstice ostanejo okrnjene — teh podatkov ni mogoče obnoviti.**
Zrcaljeno v `supabase/bootstrap.sql`. **Beta baza še čaka.**

### 2026-07-26 — beleženje `clarity` na okno
**Kaj:** nov stolpec `beta_dsp_log.clarity` (`double precision[]`, dodano na produkcijo) in
povprečje `ClarityEstimator` na 2-sekundno okno v `beta_telemetry_service.dart` +
`supabase_service.dart`. Dodan tudi `rms_db` v isti izpis.
**Zakaj:** `clarity` (glasno × tempo-zanesljivo, 0..1) je vhod v vrata native PLL takta: pod
`aa_native_gate_clarity` (Dart dno 0.45) cevovod ZADRŽI namesto menja. Ta vrata so v Dartu
privzeto **vklopljena** (`_nativeGateEnabled = true`) in noben konfiguracijski stolpec jih ne
ugaša — torej so živa. Brez `clarity` v dnevniku ne moremo ločiti dveh primerov: resnično
brezritmičnega odseka in vrat, ki dušijo menjave na tihi, a povsem plesni glasbi. Oboje se bere
kot »vizual stoji«.
**Zastavica / ključ:** ni — samo dodatno polje, brez spremembe obnašanja. Starejše verzije
aplikacije ga preprosto ne pišejo.
**Povrnitev:** `alter table public.beta_dsp_log drop column if exists clarity;`
**Izid:** `flutter analyze --no-pub` brez težav, `flutter test test/audio` 339/339 zeleno.
Potreben je nov build, da začnejo naprave polje pisati. **To je predpogoj za naslednjo ročico:**
če je vizual še vedno statičen po izklopu `htg`, znižamo `aa_native_gate_clarity` 0.45 → 0.30.

### 2026-07-26 — izklop `half_tempo_guard` (najden vzrok »vizual stoji«)
**Kaj:** `htg_enabled = 0` za 1.3.1 in 1.3.2 v produkciji. V kodi
`half_tempo_guard.dart` privzeta vrednost `_enabled` `true` → `false`.
**Zakaj:** komentar v vrsticah 40–42 je izrecno pisal *»A/B TEST 2026-07-18: ON for on-device
testing. BEFORE STORE SHIP either revert to false OR set htg_enabled=0.0«* — in to se ni nikoli
zgodilo. Stolpec `htg_enabled` je bil NULL, torej je veljala Dart privzeta vrednost `true`, zato
je modul **tekel v produkciji**. Vsem mrežam nad 160 BPM prepolovi tempo, kadar je podpora onsetov
videti asimetrična. Pri tišjem ali oddaljenem zvoku šibki off-beat onseti padejo pod
`htg_onset_min = 0.5`, parnost postane lažno asimetrična in modul prepolovi **pravilno** mrežo.
Pri glasnem zvoku off-beat onseti preživijo, zato se napaka ne pokaže — natanko to je uporabnik
opisal.
**Dokaz:** seja `88adf487` — 414 od 561 oken (74 %) pri 77–91 BPM z `locked` 0.80–1.00, kar je
prepolovljenih 154–182 BPM; `findings` kaže nihanje 79.8 ↔ 130–180 skozi vso sejo. Gostota menjav
tam 1.26–1.81 na 2 s proti 2.89 pri 179.7 BPM. Telemetrija je kazala zdravo, ker je mreža *bila*
stabilna — le na napačni oktavi.
**Zastavica / ključ:** `htg_enabled`.
**Pričakovanje v A/B:** delež oken pod 100 BPM naj močno pade; gostota menjav na 2 s naj se pri
enaki glasnosti približa vrednostim iz oken pri 180 BPM (~2.9); `good_ratio` naj zraste z 0.428.
Kontrolna metrika, ki se NE sme poslabšati: `locked` delež (trenutno ~0.95) in število sprožitev
nadzornika.
**Povrnitev:** `update dsp_version_config set htg_enabled = null where app_version in ('1.3.1','1.3.2');`
(vrne na Dart privzeto vrednost, ki je zdaj `false`) — za dejansko vrnitev starega obnašanja
`set htg_enabled = 1`.
**Izid:** testi `half_tempo_guard_test.dart` 11/11 zeleni (testi si modul prižgejo sami, zato
sprememba privzetka nanje ne vpliva). Konfiguracija velja takoj tudi za naprave na 1.3.1 —
**ni potreben nov build za preveritev.**

### 2026-07-26 — 1.3.2 kot novo izhodišče
**Kaj:** `pubspec.yaml` 1.3.1+27 → 1.3.2+28. V produkciji ustvarjena vrstica `dsp_version_config`
za 1.3.2 = vseh 20 ključev iz 1.3.1 **plus** šest povrnjenih iz 1.3.0 (`bc_bias_enabled=1`,
`ugoff_enabled=1`, `se_ucm_pulse_only=1`, `se_weak_grace_beats=3`, `se_lead_target_early_ms=75`,
`se_color_fold_min_ms=0`). Skupaj 26 ključev.
**Zakaj:** vrstica za 1.3.1 je nastala prazna in izgubila šest natuninganih vrednosti iz 1.3.0 —
med njimi vse `se_*`, ki krmilijo menjavo efektov. Namesto popravljanja žive 1.3.1 (ki teče kot
A-veja meritve za nizek SNR) začnemo čisto na 1.3.2.
**Zastavica / ključ:** vrstica sama; nič novega ni vklopljenega — nobena `*_enabled` zastavica
razen dveh, ki sta bili žive že v 1.3.0.
**Pričakovanje:** menjava efektov naj se vrne na obnašanje iz 1.3.0. Metrika: gostota menjav na
2 s pri primerljivi glasnosti, in vizualni vtis (ne sme več "stati").
**Povrnitev:** `delete from dsp_version_config where app_version = '1.3.2';` — ampak potem naprave
padejo na Dart privzete vrednosti, zato raje posamezne ključe na NULL.
**Izid:** vrstica ustvarjena in preverjena. Čaka build 1.3.2.

### 2026-07-26 — umeritev mikrofonskega merilnika
**Kaj:** `_SignalMeter` pragovi `_floor 0.020 / _strong 0.05` → `_floor 0.009 / _mid 0.0127 /
_strong 0.018`, dodan doslej nedosegljiv 2-črtični nivo. `soundQuality()` privzeti
`rmsLow/rmsHigh` 0.04/0.09 → 0.009/0.018.
**Zakaj:** stari pragovi so zrcalili noise gate, ki ne obstaja več (native prag tišine je v 1.3.1
0.002, torej 10× nižje). Izmerjeno na 54 302 oknih: **11.6 % vseh oken je risalo nič barvnih
črtic, medtem ko je bila mreža zaklenjena 86.5 %**. Uporabnik je poročal, da ob tapu na zaslon ni
nobene barvne črtice.
**Zastavica / ključ:** ni — sprememba privzetih vrednosti v Dartu.
**Pričakovanje:** merilnik naj se ujema s telemetrijo; seja s povprečnim rms 0.0139 (lock 95 %) ne
sme več brati "slabo".
**Povrnitev:** git revert datotek `sound_quality.dart` + `visualizer_screen.dart`.
**Izid:** `flutter analyze` čist, testi 12/12 zeleni. Še ni preverjeno na napravi.

### 2026-07-26 — odklenjena ikona kakovosti zvoka
**Kaj:** dodani stolpci `clar_icon_enabled`, `clar_icon_good`, `clar_icon_bad` (vsi NULL).
**Zakaj:** ključi se berejo mimo registra `DspParams`, zato jih generirana migracija ni zajela in
ikone ni bilo mogoče vklopiti — trdo zaklenjeno.
**Zastavica / ključ:** `clar_icon_enabled` (`>= 0.5` = vklop).
**Pričakovanje:** brez spremembe obnašanja — samo odklep.
**Povrnitev:** `update dsp_version_config set clar_icon_enabled = null where app_version = '<v>';`
**Izid:** pognano na **prod**. **Beta še čaka.**

### 2026-07-26 — odklep preostalega registra (76 stolpcev)
**Kaj:** `dsp_config_2026_07_26_unlock_remaining_registry_migration.sql`.
**Zakaj:** vsi ključi registra brez stolpca so bili v terenu trdo zaklenjeni na Dart privzeto vrednost.
**Izid:** **še ni pognano ne na prod ne na beta.** Prod ima 146 stolpcev, `bootstrap.sql` ~222.

### 2026-07-25 — prilagodljivost na glasnost
**Kaj:** `dsp_config_2026_07_25_loudness_adaptivity_migration.sql`.
**Izid:** stolpci obstajajo, vrednosti niso nastavljene.

### 2026-07-24 — nizek SNR / oddaljenost, B-arm za 1.3.1
**Kaj:** migraciji `dsp_config_2026_07_24_adaptive_osf_floor_distance` in
`dsp_config_2026_07_24_lowsnr_distance_barm`. V produkciji za 1.3.1 nastavljeno:
`native_osf_beat_thresh=0.55`, `native_adaptive_osf_floor=0.28`, `native_adaptive_osf_ios=1`,
`aa_ng_knee=0.6`, `native_silence_rms=0.002`.
**Zakaj:** app dela pri mikrofonu od blizu, pade pa pri hladnem zagonu na ~2 m.
**Izid:** živo, še meri.

### 2026-07-24 — vrstica za 1.3.1 ustvarjena BREZ podedovanih nastavitev iz 1.3.0
**Kaj:** nova vrstica `dsp_version_config` za 1.3.1. Šest vrednosti, ki so bile žive in natuninganje
v 1.3.0, ni bilo prenesenih: `bc_bias_enabled=1`, `ugoff_enabled=1`, `se_ucm_pulse_only=1`,
`se_weak_grace_beats=3`, `se_lead_target_early_ms=75`, `se_color_fold_min_ms=0`.
**Zakaj:** nenamerno — vrstica je nastala prazna.
**Pričakovanje:** `se_*` so parametri menjave efektov, `bc_bias`/`ugoff` pa poravnave mreže. To je
najverjetnejša razlaga za poročilo "v neki verziji je delalo dobro, zdaj je pomešano".
**Povrnitev:** prenesi vseh šest vrednosti iz vrstice 1.3.0 v vrstico 1.3.1.
**Izid:** **odprta regresija, še ni odpravljena.**

### 2026-07-20 — dvoumni preklop, B-arm
**Kaj:** `dsp_config_2026_07_20_ambiguous_switch_barm_migration.sql`.
**Izid:** stolpci obstajajo, ni nastavljeno.

### 2026-07-18 — natančnost dob
**Kaj:** `dsp_config_2026_07_18_beat_fidelity_migration.sql`.
**Izid:** stolpci obstajajo, ni nastavljeno.

### brez datuma — migracije brez zapisa
`dsp_config_bc_bias_enable_130`, `dsp_config_ugoff_enable`,
`dsp_config_superflux_isolation_barm`, `dsp_config_unclear_beat_calm`,
`dsp_config_weak_grace_beats`. Datoteke obstajajo, motiva ni bilo nikjer zapisanega.
Prvi dve sta bili pognani (vidno kot `bc_bias_enabled=1` / `ugoff_enabled=1` pri 1.3.0).

---

## Odprte ugotovitve

### Polovični tempo — vizual "stoji"
Seja `88adf487-3efd-417b-a1c4-240091b1a734` (−37.1 dB, 19 min): **414 od 561 oken (74 %) sedi pri
77–91 BPM z `locked` 0.80–1.00** — sistem je *samozavestno* zaklenjen na polovični tempo. Gostota
menjav tam 1.26–1.81 na 2 s, pri 179.7 BPM pa 2.89. Polovična kadenca efektov se očem bere kot
"statično".

Zakaj je telemetrija lagala: lock ~95 %, nič zamrznitev, nič prisilnih menjav, a2v 19 ms,
`swaps_total/total_beats` ≈ 1. Vsaka glavna metrika je zdrava, ker mreža **je** stabilna — le na
napačni oktavi.

Ubite hipoteze (ne ponavljaj): `break_pct` pri tihem vhodu (break *raste* z glasnostjo);
dolgi mrtvi odseki (najdaljši niz brez menjave je 6 s).

Opozorilo: `HalfTempoGuard` obstaja, a zvija tempo **navzdol** (`_minBpm = 160`) — to je nasprotna
smer od te napake. Pred posegom je potrebna referenčna resnica o dejanskem tempu skladbe.

### 14 poti do menjave barve
`onColorSwap()` se kliče s **14 različnih mest** v `visualizer_effects.dart` (SwapEffect commit
poti, PulseEffect na val, FlowEffect na dobo, FlashEffect na preklop). `swap_count` je zato
števec "dogodkov vizualne dostave", **ne** zajamčena sprememba barve.

---

## 1.3.0 — 2026-07-16 (`d1260fc`)
time-sync, swap-quality, tempo-floor-guard, config-v2, sound-quality.

## 1.2.6+23 — 2026-07-11 (`679ac55`)
Prenova groova, telemetrijski cevovod, čiščenje repozitorija.

## 1.1.4+14 — 2026-06-01 (`6de3d2e`)
Izhodiščni posnetek pred prenovo groova.

## 1.1.3+13 — 2026-05-31 (`edca4b7`)
Disciplina menjave izven dobe.

## 1.1.1+11 — 2026-05-25 (`8832281`)
Prenova discipline menjave efektov.

## 1.0.9 — 2026-05-22 (`95772b0`)
Dno nizkega zaupanja za ambientalne / jazz / akustične pogoje.

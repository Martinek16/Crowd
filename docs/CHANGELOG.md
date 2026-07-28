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

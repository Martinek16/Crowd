# ODPRTO — najdeno, zapisano, ne lotevam se

Pravilo proti spirali: dokler zaklenjena mreža na kliku 120 BPM ne da **60
menjav od 60, z napako tempa znotraj širine pasu** (§6.1-a), se ne preiskuje
nič drugega. Vsaka najdba pride sem in počaka.

**Merilo 1 je zeleno od 14. 9. 2026** (52 / 53 v oknu, tempo −0,3 %). Seznam
spodaj s tem **ni** odprt za delo: vsaka točka čaka na svojo vrsto in na
lastnikovo besedo.

Vsaka vrstica ima: kaj je izmerjeno, zakaj čaka, in kaj bi jo razsodilo.
Trditev brez številke tukaj ni najdba, ampak domneva — in tako je označena.

---

## 0. NA VRHU — čas do mreže (zagon), cilja še ni

Lastnikova največja pritožba, in zelene točke 1 in 2 jo zlahka skrijejo, ker se
merita na **zaklenjeni** mreži. Zato stoji tukaj, ne na dnu.

**Izmerjeno** (klik 120 BPM in osem podokvirnih zamikov): mreža prevzame po
**5,08–7,02 s = 10,2–14,0 dob**. Hitrost menjav v zagonu proti mreži je po
§4.2-b **1,19–1,38×** (prej 1,98–2,21×), najkrajši interval v zagonu 0,490 s
(prej 0,334; dno 0,334 drži).

**Cilj se ne postavi na kliku.** Ni počasen zaklep, ampak hitrost potrjevanja
(`bpmConfidence` na poti P0) — zapisano v projektnem spominu kot »cold-start
dead window«, in `bc_*` se zato ne rahlja. Številka za (a) pride po meritvi na
pravi glasbi.

Merilo se ne meša: številka čez celo traso je **podatek**, nikoli cilj — ATTACK
menja na dogodek, mreža na tik, in povprečje čez oba ne opisuje nobenega.

## 0a. Lastnikova seja 14. 9. 2026 — parkiranje raste s tempom, in tempo je napačen

Dve seji na 1.6.2: **2ceeaab8** (632 s, tri tempo-planote) in **f7101a34** (240 s).

| odsek | fused BPM | dart BPM | native BPM | parkirano | sgap vrh |
|---|---|---|---|---|---|
| A 10–205 s | **157,9** | 128,8 | 163,2 | **39,5 %** | 3–4 dobe |
| B 210–395 s | **91,1** | 89,0 | 86,1 | **21,6 %** | **2 dobe** |
| C 400–632 s | **138,6** | 139,0 | 86,1 (obtičal) | **41,3 %** | 4–5 dob |
| f7101a34 | **200,0** | **97,5** | 200,0 | **44,9 %** | vse ≥ 3 dobe |

**Hipoteza potrjena v smeri:** delež parkiranih odločitev raste s fused tempom
(21,6 % pri 91 → 39–45 % pri 139–200), in v hitrih odsekih se razmiki raztegnejo
na 3, 4 ali 5 dob brez vzorca — natanko »niti ne na vsako drugo, ampak na vsako
3, 4 ali kar nekaj«. Edini odsek z vrhom pri **2 dobah** je B, in to je edini,
ki je bil videti dobro.

**Ampak parkiranje je posledica, ne vzrok.** V treh od štirih primerov je fused
tempo napačen, ker je arbiter vzel **nativno** vrednost:

* `f7101a34`: dart je vse štiri minute govoril **97,5** (pravi tempo Hold the
  Line), nativna banka **200,0**, in predstava je tekla na **200**.
* odsek A: dart 128,8, nativno 163,2, predstava na **157,9**.

Pri 200 BPM je doba 300 ms, kar je pod dnom 334 ms — zato se vsaka druga
odločitev parkira **po konstrukciji**. Visok `blocks.pg` pri visokem tempu je
torej **merilo napačnega tempa**, ne samostojna okvara.

**Pripis pesmim: NE DA SE zanesljivo.** `f7101a34` je skoraj zagotovo Hold the
Line (dart 97,5 = tempo pesmi, trajanje 4:00 = dolžina pesmi). Za tri planote v
`2ceeaab8` pa se podatki in vrstni red ne ujemajo: dobra je **srednja**, lastnik
pa pravi, da je bila dobra **tretja**. Dokler tega ne razreši lastnik, pripisa ne
delam.

## 0b. Nativna banka je kvantizirana na 5 BPM, brez interpolacije

`tempoCandidates` v `AudioReactivePlugin.kt`: **60, 65, 70 … 200** — 29 celic,
korak **5 BPM**, in `detectedBpm = tempoCandidates[bestIdx]`. Interpolacije ni.

* **163,2 in 86,1 NISTA središči celic.** Sta fiksni točki glajenja
  `0,92 × staro + 0,08 × novo` med dvema sosednjima celicama: 163,2 = 64 % 165 +
  36 % 160, 86,1 = 22 % 90 + 78 % 85. Vrednost, ki se tri minute ne premakne za
  decimalko, pomeni, da banka ves čas niha med istima dvema celicama.
* **200,0 JE celica — zadnja.** Tja pristane vse, kar pobegne navzgor.
* Pri 160 BPM je ena celica **3,1 %**, šestkrat več od pasu 0,5 %, ki smo ga na
  Dart strani pravkar izborili. Isti razred kot §15.36, samo nativno.

Popravek je isti kot tam: **mreža je iskalni pripomoček, ne odgovor** — po zmagi
celice se perioda določi znotraj koraka. To je nativna sprememba in čaka na
odločitev lastnika.

## 0c. Najkrajša pot: preklopi SAMO izbiro tempa

Šiv obstaja in je en sam. V `audio_analyzer.dart` (~1072) se `effectiveBpm` in
`effectiveConf` postavita na eni sami točki — ali iz nativne banke ali iz
Dartovega IOI detektorja. Tretji vir se vstavi tam, pod svojim stikalom
(`bex_tempo_src`), in **ne vpliva na nič drugega**: ne na menjave, ne na mrežo,
ne na efekte. Vse te berejo tempo od tod naprej.

Kaj manjka do tega preklopa, po vrsti:

1. **Dogodki na živi poti.** Mera potrebuje napade. `AttackDetector` je danes
   temen (`atk_enabled = 0`) in stoji zunaj glavne poti. Rabi se pognati znotraj
   analizatorja **samo kot vir za mero** — `atk_enabled` vratari vedenje menjav,
   ne merjenja. Vhod (`nativeOsf`) analizator že dobiva.
2. **Mera v analizatorju**, ne v `GridEngine` (ta je temen). Modul je čisti Dart
   brez odvisnosti, zato je to premik ene vrstice konstrukcije.
3. **Pravilo zaupanja** s histerezo: vzemi periodo mere, ko je `score` nad
   pragom (vstop ~0,60, izstop ~0,50, vzdržano ~2 s), sicer obdrži današnjega
   arbitra. Rezerva med mrežnim hi-hatom (0,64) in zadržanim tonom (0,49) je
   **0,15**, zato je histereza pogoj, ne okras (§6.5-e).
4. **Arbitraža z oktavnimi varovalkami** po §6.5-b: mera **predlaga**, štiri
   varovalke smejo periodo **zložiti za cele oktave** in nič drugega; vsako
   nestrinjanje v telemetrijo (`bex_dis_oct`, `bex_dis_other`, `bex_dis_bpm`).
5. **Telemetrija:** `bex_bpm`, `bex_score`, `bex_prec`, `bex_src` na okno — da
   prva seja pokaže, ali je pomagalo, ob `sgap_ms` (§13-b).
6. **Konfiguracija:** `bex_tempo_src` (0/1) + obstoječi `bex_*`; stolpci v
   `dsp_version_config`, migracija.
7. **Test, ki najprej pade iz pravega razloga:** tok dogodkov pri 97,5 BPM,
   nativna banka trdi 200,0 — z `bex_tempo_src = 1` mora `effectiveBpm` biti
   97,5 ± 1 %. To je natanko nocojšnja seja `f7101a34`, kot test.

**Zakaj je to najkrajša pot do vidne razlike:** pin, celica in nasičenje pri 200
po konstrukciji ne morejo zmagati, če ne pojasnijo dogodkov — mera periode ne
jemlje od nobenega estimatorja, ampak jo oceni iz tega, kar se je res zgodilo.
In ker je šiv en sam, je revert eno stikalo.

Cena: ~90–250 µs na odločitev, odločitev vsakih 250 ms (izmerjeno, AOT).

## 1. Detektor napadov služi dvema namenoma hkrati

**Izmerjeno.** Peak-hold OSF (§15.33) je dvignil občutljivost:

| gradivo | prej | zdaj |
|---|---|---|
| klik, samo kick | 59 napadov / 120 dob (49 %) | **109 / 120 (91 %)** |
| klik + hi-hat na osminkah | 1,82 napada/s | **3,47/s**, 208 / 120 (173 %) |

Hi-hat **je** resničen tranzient, zato to ni napaka detektorja. Napaka je, da isti
izhod odgovarja na dve vprašanji: (a) »je bil to dogodek« in (b) »je ta glasba
pregosta, da bi ji zaupali«. Pri (b) hi-hat sproži varovalko gostote 3,0/s in
motor ostane v `hold` 98 % časa.

**Delovna hipoteza lastnika (ne izvedena):** mreža ne sme uživati vseh napadov,
ampak samo kandidate za dobo. Hi-hat je resničen, a **šibek glede na kick v isti
glasbi** — ista misel kot enote namesto trdih številk: »napad« je absoluten,
»najmočnejši napadi te glasbe« je relativen.

**Praga 3,0/s se ne dotikam.** Čaka na zeleno točko 1.
**Ukrepano 14. 9. 2026, delno.** Mreža zdaj šteje v gostoto **kandidate za
dobo** — napade, ki pridejo skupaj s poročano dobo; kjer doba ne obstaja (prosti
čas), šteje vse, ker takrat ni rešetke, za katero bi bil kdo kandidat. Okno
živosti dobe je **dve dobi**, ne dve sekundi (glasbena enota; test 13 to zahteva).

| trasa | prej | zdaj |
|---|---|---|
| klik + hi-hat, čas v `gridLock` | **0 %** (hold 98 %) | **36 %** |
| klik + hi-hat, menjave | 4 | 29 |
| klik, samo kick | 60 / 60, cv 0,007 | **nespremenjeno** |

**Merilo »obe trasi enako« še ni doseženo, in vzrok ni več v mreži.** Hi-hat ne
doda samo napadov — pokvari **sledilnik dobe**:

| | klik, samo kick | klik + hi-hat |
|---|---|---|
| poročane dobe | **1,80/s** | **0,70/s** |
| ocena tempa p50 | **120,000** | **111,6** (vrhovi pri 120, 115, 90, 110) |

Mreža ne more izenačiti dveh tras, na katerih ji cevovod poda dvakrat manj dob
in razpršen tempo. Nadaljevanje je **gorvodno** (točka 2), ne v motorju.

Dve smeri, ki sta bili izmerjeni in **zavrženi**, da ju kdo ne poskusi znova:

* **Sub-bas ne loči kicka od hi-hata.** `subBassTrigger` ob napadu: kick p50
  **0,828**, hi-hat p50 **0,837**. Ista številka.
* **Uvrstitev po moči NI bila preizkušena — bila je nemogoča** (lastnikov
  popravek, 14. 9. 2026). `nativeOsf` je odrezan pri 1,0, zato nad tem pragom ne
  more razvrstiti ničesar; »hi-hat ima p90 = 1,000 enako kot kick« je bila
  ugotovitev o merilu, ne o uvrstitvi (§15.35). Na neodrezanih količinah se
  ločita čisto: `peak` kick p10 **0,429** proti hat p90 **0,160**, `rms` 0,232
  proti 0,050, `onset` 0,571 proti 0,600. Uvrstitev **deluje** — a je najbrž
  ne rabimo, glej naslednjo vrstico.

* **Položaj je boljši od barve zvoka, in že imamo mero zanj.** §6.5 (F-mera
  pojasnjevalne moči) na obeh trasah izbere **120 BPM / 500 ms**; na trasi s
  hi-hatom je precision **0,514** — mreža pojasni natanko kicke, hi-hati so med
  njimi. Brez novega klasifikatorja in brez novega praga. **Past:** brez pasu
  40–220 BPM zmaga 240 BPM (F 0,928), zato mera sama oktave ne reši.
  Manjka **okenska** izvedba v motorju; meritev je offline.

**Drugi podatek, 14. 9. 2026 (sintetični DJ odsek).** Isti efekt na gradivu z
rezom, breakdownom in dropom: če hi-hat šteje kot napad, je motor v `hold`
**celotno skladbo** in naredi **nič** menjav v ustaljenih delih. Edine menjave v
vsem odlomku padejo **v breakdown**, kjer hi-hata ni — svetlobna predstava torej
teče natanko takrat, ko glasbe ni, in ugasne, ko se vrne. Z napadi samo na kicku
je ista trasa povsem zdrava (cv 0,017 / 0,013 / 0,009 po odsekih).

To je najmočnejši argument doslej za lastnikovo hipotezo: mreža ne sme uživati
vseh napadov, ampak kandidate za dobo.


## 1a. Vzporedna meritev teče (korak 2 od treh) — in kaj je že pokazala

`BeatExplanation` (§6.5) teče v motorju **ob** varovalki gostote in **ne premakne
ničesar**; `bex_enabled = 0` je privzetek, `--bex` v orodju ga prižge za meritev.

| trasa | varovalka drži | score p50 | precision p50 | bpm p50 |
|---|---|---|---|---|
| klik, samo kick | **0 s (0 %)** | 0,937 | 1,000 | 120,25 |
| klik + hi-hat | **33 s (57 %)** | 0,667 | 0,538 | 120,25 |
| rampa 120→124 | ne drži | 1,000 | 1,000 | 123,52 (pravo 124) |
| DJ, samo kick | ne drži | 0,991 | 1,000 | 139,38 (pravo 140) |
| DJ, kick + hi-hat | ne drži | 0,661 | **0,500** | **139,38** |

**Nestrinjanje, prešteto:** na trasi s hi-hatom varovalka **22-krat** drži
sekundo, ki jo mera vidi kot mrežo (prag 0,55), in **enkrat** obratno. Na vseh
drugih trasah nestrinjanj ni.

Mera pove isti tempo z in brez hi-hata (139,38 obakrat, znotraj enega koraka
kandidatne mreže), kar je jedro sprejemnega merila.

**Korak 3 (odstranitev varovalke) čaka na pravo DJ traso** — §6.5-e: rezerva med
hi-hatom (0,64) in zadržanim tonom (0,49) je 0,15, izmerjena na gradivu brez
odmeva, vokala in kompresije.

## 2. S hi-hatom tempo bere 90 namesto 120

**Izmerjeno** na `click120_kick_hat8`: končni tempo **89,99 (−25 % proti 120)**,
stride 1, menjave 4 / pričakovano 90 (4 %).

Domneva iz predaje je bila, da gre za podokvirno amplitudno modulacijo v
resonatorski banki. Po popravku B to **ni** več verjetno: motor je v `hold` 98 %
časa zaradi gostote (točka 1), torej se tempo bere v stanju, ki mu mreža itak ne
sledi. Ponovno izmeriti **po** točki 1 in po odločitvi o točki 1 tega seznama.

## 3. Sidranje na glavno dobo je vklopljeno in brez učinka (D)

**Izmerjeno prej** (seje 1.6.1): delež menjav na glavni dobi **22,7 %**, naključje
je 25 %. Najnižji segment 17,8 % pri 86,9 BPM.

Sum: `se_color_anchor_fold_ms = 600` v bazi proti `0,0` v kodi. Pri vsem pod
100 BPM `anchorMinStrideFor` vrne 1 in `anchoredStrideAllows(minStride: 1)`
dovoli menjavo na vsako dobo — sidranje je izničeno (§12.6).

**Kaj bi razsodilo:** `swap_bar` / `swap_bar_pg` iz §11.6 na eni seji, ali pa
ista meritev na trasi, ko mreža sploh tikne. Danes na kliku ni merljivo: mreža
po 5 s ne naredi nobene menjave.

## 4. `MusicalSectionDetector` — zamuda ni izmerjena

§5.4 zahteva, da se uporabi na **enem** mestu. Koliko okvirjev za glasbo prižge
`section`, ni izmerjeno nikoli. Do meritve je vsaka trditev o buildupu in dropu
domneva. Takti, fraze, buildup in drop so **naslednji izdelek**, ne del tega.

## 5. Zlata trasa z zadržanim tonom manjka

Korpus danes: klik (kick), klik (kick + hi-hat), osem faznih zamikov. Vse je
udarno gradivo. Manjka trasa, kjer je **ton zadržan** in napadov skoraj ni —
natanko primer, ki ga §4.3 in `HOLD` obravnavata, in edini, kjer se vidi, ali
tišina res ni okvara (§4.2-a). Zahteva napravo (link 1), zato čaka.

Manjkajo tudi: house 128, DnB 174, balada 68, solo klavir, DJ rez, živa zasedba
(§14, testa 29 in 30).

## 6. Testa 29 in 30 sta še preskočena

Trase so zdaj v repozitoriju (`test/audio/goldens/`, 724 KB stisnjeno), test pa
rabi `.expected.json` ob vsaki. Referenca, posneta danes, bi zabetonirala mrežo,
ki ne tikne. Vežeta se, ko je točka 1 zelena.

## 7. Zemljevid repozitorija

Ni ga in `graphify` ga ne nadomesti za to nalogo: vprašanje »kdo vse premakne
barvo« ima danes odgovor samo v glavi. Preden se stara reaktivna pot briše, mora
obstajati seznam vseh risalnih poti in vseh piscev barve — sicer se varovalka
spet postavi na eno od njih (§11.5).

## 8. Trde številke na poti od zvoka do menjave

Popis vseh in ocena »je izražena v pravi enoti« je naročen, a **ni** začet:
lastnik hoče predlog, ne spremembe. Znani kandidati: 560 ms, absolutno dno 0,25,
3 napadi/s, `kAbsMinIntervalUs` 334 ms, okno 8 dob, 2 s zaupanja, 10 s razmika
med re-sidranji, 150 ms `kScheduleAheadUs`. Cilj ni prag, ki se uči — cilj je
prag, izražen v dobah ali v razmerju do okolice.
## 10. Breakdown: REŠENO — HOLD ne kvari in ne pozabi

Prvotni meritvi sta kažali izbiro med dvema napakama: vrata zaprta → 27 menjav
brez dobe pod njimi; vrata odprta → drop odgovorjen 1,96 dobe prepozno, na tretji
dobi.

Vzrok druge številke je bil napačen pomen HOLD: mreža je fazo **vrgla stran** in
jo je morala po dropu znova pridobiti. Popravljeno (lastnikova formulacija):
**HOLD pomeni NE KVARI, ne POZABI** — mreža tiho šteje naprej po zadnji znani
periodi in fazi in ob vrnitvi udarcev nadaljuje na prvem naslednjem tiku.

| vrata | menjave v breakdownu | prva menjava po dropu |
|---|---|---|
| 0 (kot se ladja) | 27 | 0,33 dobe, **na prvi dobi** |
| 3500 | **2** | **0,33 dobe, na prvi dobi** |

Oba lastnikova pogoja sta izpolnjena. **Vrata ostajajo 0, dokler jih lastnik ne
odpre** — odločitev je njegova, številki sta zdaj obe znani.


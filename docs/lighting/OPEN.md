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
**Drugi podatek, 14. 9. 2026 (sintetični DJ odsek).** Isti efekt na gradivu z
rezom, breakdownom in dropom: če hi-hat šteje kot napad, je motor v `hold`
**celotno skladbo** in naredi **nič** menjav v ustaljenih delih. Edine menjave v
vsem odlomku padejo **v breakdown**, kjer hi-hata ni — svetlobna predstava torej
teče natanko takrat, ko glasbe ni, in ugasne, ko se vrne. Z napadi samo na kicku
je ista trasa povsem zdrava (cv 0,017 / 0,013 / 0,009 po odsekih).

To je najmočnejši argument doslej za lastnikovo hipotezo: mreža ne sme uživati
vseh napadov, ampak kandidate za dobo.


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
## 10. Breakdown: mreža nadaljuje (COAST), pravilo pa pravi HOLD

**Izmerjeno** na sintetičnem DJ odseku, 25 s breakdowna brez bobnov (zadržan
pad, soba ni tiha):

| vrata `grid_hold_nobeat_ms` | menjave v breakdownu | prva menjava po dropu |
|---|---|---|
| **0** (kot se ladja) | **27** | 0,36 dobe, na **prvi dobi** |
| 3500 | **2** | 1,96 dobe, na **tretji dobi** |

§4.2-a (lastnikova odločitev): »menjava pomeni bit; ko bita ni, se ne premakne
nič«. Po tem pravilu je pravilen **HOLD**, in motor danes **COAST** — vrata, ki
bi to uredila, obstajajo in so zaprta, ker trčijo s tremi merili sprejemljivosti
(zapisano v `grid_engine.dart`).

Cena vrat je izmerjena in ni nič: drop se po njih oglasi **dve dobi pozneje in
ne na prvi dobi**, ker mora mreža ob vrnitvi bobnov skovati novo epoho, namesto
da bi tekla naprej. Odločitev je lastnikova; številki sta zdaj obe znani.


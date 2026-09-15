# CROWD — Osnovni efekt (Swap), specifikacija v3 — implementacijska

**Verzija 3.58** · 15. 9. 2026 · **nadomešča v2 v celoti**
Pot: `docs/lighting/osnovni-efekt.md`

### Dnevnik sprememb

| Verzija | Kaj |
|---|---|
| 3.0 | prva utrjena verzija |
| 3.1 | faza 0: bass-veto degradiran, `deltaTimeMs` in vrstni red tikerja (§10), izhodišča (§13) |
| 3.2 | faza 1: definicija clarity (§4.0), `MusicalSectionDetector` (§5.4), never-freeze razrešen (§15.9) |
| 3.3 | faza 2: pravilo o vzponu odpravljeno (§4.3), `grid_jitter_max` primaren (§13), golden = trase (§14.1) |
| 3.4 | faza 3: absolutno dno 0,25 (§4.3), SuperFlux NE, varovalka gostote 3/s (§4.3), test 13 o menjavah (§14), dedup 70 ms potrjen (§9.1), COAST pri T/N 24 dB (§16.2) |
| 3.5 | vmesnik pred implementacijo: `GridInput` namesto `AnalyzedAudio` (§3.1.1), načelo meje "odločitve o signalu noter, odločitve o času ven", clarity je izhod mreže, ne vhod (§3.1.2) |
| 3.58 | **§15.40: vrednost, ki je nihče ne preverja več, ni več dokaz** — devet sej, `c00fd771` je tekla **208,1 BPM zmrznjeno 991 sekund**, ko je Dart detektor govoril 106–133, nativna banka 156,5 in mera 72–164; **132 zadržanih oken, 5 podprtih**. `274d1f9e` je kontrola: 30 zadržanih, vseh 30 podprtih. Četrta noga `tdw_release_ms` bere **neodvisne vire**, ne zlitega kandidata, sicer ne loči tega od seje 56e1b34a |
| 3.57 | **§15.38: varovalka, ki varuje svojo lastno prejšnjo napako** in **§15.39: toleranca, širša od polovice razmika med tarčami, ne razlikuje** — seja `ecdfe899`: predstava je tekla **180,8 BPM 200 sekund**, medtem ko je mera govorila **130,0** s svojimi najboljšimi ocenami seje in `dbpm` 129,7; `dwl_hold` 500/501 okvirjev na okno. Tri neodvisne noge, vsaka s svojo zastavico, in ablacija čez neznano (`tdw_alias_tol`, `tdw_earned_only`, `tdw_accumulate`) |
| 3.56 | **§13-e: vrstni red poročanja sence** — najprej `shadow_pg_ms` (in če je mediana tik ob osmini intervala, se odvisnost od dogovora pove PREJ), potem delež `tick`/`quiet`/`nogrid`, nazadnje `shadow_sgap` proti 3,0–4,0. Zapisano tudi, da popravek prednjačenja na SM-G780G **ni preverjen na terenu**, ker kalibracijski ostanek tam ni bil nikoli izmerjen |
| 3.55 | **§13-e dopolnjen s tretjo tiho okvaro: senca mora nositi isto prednjačenje kot Živa pot.** V tej gradnji latence zajema ne dostavlja nihče, zato je edini vir kalibracijski ostanek zanke; brez vezi bi senca tekla s privzetih 60 ms in `shadow_bar` / `shadow_pg` bi primerjala dve različno fazirani mreži |
| 3.54 | **§13-e: senca odgovarja s štirimi številkami, vsaka ob svoji na Živi poti** — `shadow_sgap` deli z **istim** `beatMs` kot `sgap`; `shadow_bar` polni **isti** taktomer kot `swap_bar`; `shadow_pg` pove, kaj bi mreža naredila v 40 % odločitev, ki jih `pg` parkira, in loči **tikne / je tiho / mreže sploh ni**; senčni `AttackDetector` ni več vezan na `atk_enabled` |
| 3.53 | **§6.2.3 potrjen čez vse gradivo (15. 9. 2026)** — pas 560 ms da nominalno 648–1037 ms, vidno pa je **1282–2083 ms**: **`pg` parkira 40 % odločitev v vseh štirih razredih tempa**, vse druge varovalke skupaj 2,7 % |
| 3.52 | **§12.7: trditev o konfiguraciji mora priti iz VRSTICE, nikoli iz privzetka** — trdil sem »`bex_tempo_src` je še vedno 0«, ker sem prebral kodni privzetek; vrstica je bila 1, in `src_bex = 0,992` v isti seji je to že dokazoval |
| 3.51 | **§6.5-h: precision se teži z močjo** — napaka 3:2 (187,2 proti 125) gre skozi oktavne varovalke nedotaknjena; utežena mera jo zavrne (187,5 → 125,0). **§6.5-i: metrični sorodniki so znana luknja** — primerja se samo z oktavami |
| 3.50 | **§13-c: POVPREČJE DVEH ODGOVOROV NI ODGOVOR** — zaključek, ne opomba: predstava je tekla pri 149,3, medtem ko so viri govorili 128,4 / 127,8 / 134,5; **telemetrijsko polje se izpiše tudi ob ničli** (§13-d), in `bex_hold_max_s` meri najdaljše neprekinjeno zadržanje |
| 3.49 | **§6.5-g: vir tempa se menja ob DOKAZU, nikoli ob odsotnosti dokaza** — mera ob nestabilnem odgovoru **zadrži** zadnjo sprejeto vrednost; skoki tempa čez 10 % **25 → 1**; polja `src_bex`, `bex_take`, `bex_hold` se izpišejo tudi pri 0 |
| 3.48 | **§6.5-f: prevzem je STABILNOST + dno, ne prag** — stabilnost sama pusti zadržan ton čez v 27 % odločitev, ker si zaporedne odločitve delijo 97 % okna; N = 8 in dno 0,55 dasta **nič** lažnih prevzemov in glasbo v 2,75–4,5 s |
| 3.47 | **§13-b: ujemanje na oko ni dokaz** — pri 200 BPM na 97,5 BPM pesmi sta se dve napaki izničili v muzikalno pravilno kadenco 600 ms; **vsaj ena metrika mora biti v absolutnem času** in to je zdaj `sgap_ms` |
| 3.46 | **§13-a: izhodišče se je z 1.6.2 premaknilo in še ni izmerjeno** — `frameMs` in peak-hold OSF spreminjata Živo pot, zato primerjave s 1.5.1 in 1.6.1 niso več konsistentne; **§15.36 velja tudi nativno**: banka ima celice **na 5 BPM** brez interpolacije |
| 3.45 | **§11.3-a: Mono je spet črno-bela, z izrecno izjemo lastnika** (14. 9. 2026) — strop ΔL 0,45 je bil naša lastna rezerva nad WCAG 2.3.1, ne standard; ščiti invarianta 2 (334 ms) in §11.4 |
| 3.44 | **§15.36: diskretna mreža kandidatov je sama po sebi stalna pristranskost** — 128 kandidatov = korak 1,35 % = do ±0,67 % stalne napake; perioda se po zmagi **prilagodi na pojasnjene dogodke** (najmanjši kvadrati). Klik 120,008 (prej 120,25), DJ 140,05 (prej 139,38) |
| 3.43 | **§6.5-d: perioda brez moči, faza z močjo** — uteževanje faze ni optimizacija, ampak pogoj; **§6.5-e: prag zaupanja je najožji del verige** (rezerva 0,06–0,08) in odstranitev varovalke gostote čaka na pravo DJ traso |
| 3.41 | **§6.5-a: prednost je RAZSODNIK IZENAČENJA, ne varovalka oktave** — pas 40–220 BPM je nosilni del: 240 BPM ni kandidat, zato na hi-hat gradivu **vsaka σ od 0,55 do 2,0 izbere 120,25 BPM**. Izbrana σ = **1,10**, ker nagiba k polovičnemu tempu pri DnB najmanj; **arbitraža med mero in štirimi oktavnimi varovalkami** poimensko, nestrinjanja v telemetrijo; modul `beat_explanation.dart` temen (`bex_enabled = 0`) |
| 3.40 | **§4.2-c: HOLD ne kvari in ne POZABI** — vrata `grid_hold_nobeat_ms` so odslej **3500 ms kodni privzetek**, ker s hranjeno fazo ne stanejo ničesar; **§15.35: količina, odrezana pri 1,0, ne more razvrščati**; **§6.5 potrjena z meritvijo** — položaj loči hi-hat od kicka brez novega klasifikatorja |
| 3.39 | **§14.3: sintetični DJ odsek = merilo 3a, ne 3** — rez, breakdown in drop na motorju; sledi rezu v **6 dobah**, cv po odsekih 0,017 / 0,013 / 0,009, drop odgovorjen v **0,36 dobe na prvi dobi**; pas 0,5 % ostaja začasen |
| 3.38 | **Merilo 1 preformulirano** (lastnik, 14. 9. 2026): »tempo 120,000« je zahtevalo pas 0 in je bilo v protislovju s §6.1-a; zdaj |napaka tempa| ≤ širina pasu. §14.-1e dobi vrstico o napaki, ki podre VSE trditve hkrati |
| 3.37 | **Dokaz je MEDIANA okna, ne dvoje enakih zaporednih okvirjev** — pri šumu ocene 6 % je mreža po rezu obtičala 15,7 % mimo glasbe; z mediano 0,3 %. **§6.2-a: dve varovalki dna**, obe izmerjeni kot prelom invariante 2 |
| 3.36 | **§6.1-a: pas tolerance JE stalna pristranskost, ne zaostanek** — rampa in 20 s držanega tempa: **+1,08 % ostane**, pas zožen 2 % → 0,5 %, izmerjeno **+0,13 %**; **§14.-1e: dve pravili merjenja** (kapica proti lokalnemu nominalu, bisecirane menjave) |
| 3.35 | **§14.-1d: popolnoma periodičen vhod ne preizkusi korektorja** — `cv = 0,000` na kliku pomeni prosti tek, ne sledenje; trasa z rampo 120 → 124 BPM in njene štiri trditve. Generator dobi varianto `ramp` |
| 3.34 | **§4.2-b: zagon teče v istem udobnem pasu kot mreža** — razmerje hitrosti menjav ATTACK : mreža **2,21x → 1,35x**, najkrajši interval v zagonu 0,334 → 0,490 s; **nikoli ne povpreči čez dva namerno različna režima** (lastnikovo pravilo). Zaklenjena mreža na kliku: cv **0,000** |
| 3.33 | **§3.1.0-b: kovanje epohe je DOGODEK, ne kadenca** — dokaz v dobah, ne v milisekundah; epohe na kliku **17** (prej 41, pred tem 30), interval točno 1,000 s. Prehod se ne pripne ob rezu, dno ne stisne sidra z lastne mreže |
| 3.32 | **§15.34: magična vrednost v polju navadnega tipa bo uporabljena kot navadna vrednost** — »ne tikne« postane `null`, ne `1 << 40`; prevajalnik je naštel **15 mest**, ki so oznako brala kot razmik. §15.33 (podokvirna faza) zapisan z meritvijo. Menjave na kliku **65 / 60 (110 %)** — prej 10 / 60 (17 %) |
| 3.31 | **§14.-1c dopolnjen z meritvijo: številki 49 % in »`_pending` se zavrže« sta zastareli.** Napadi na kliku so **91 %** (peak-hold §15.33), mreža pa ne tikne iz drugega razloga — sidro pristane **12,7 dneva** v prihodnosti. Zlate trase v repozitoriju, `docs/lighting/OPEN.md` odprt |
| 3.30 | **§15.32: čas v DSP je štetje vzorcev, ne branje ure** — 5,7 % napake tempa, izmerjeno in popravljeno; **§14.1b: replika z nadomestkom ni replika**; **§6.6: mreža ne preglasuje lastnega tika** (fazna varovalka vanjo ne gre); §6.2.2 faza na glavno dobo; §6.2.3 pas se meri po varovalkah; §11.6 `swap_bar`; §12.6 konfiguracija sme uglaševati, ne ugasniti |
| 3.29 | **§14.1a: člen 1 zgrajen** — Kotlin bere WAV skozi isti DSP; štiri razlike proti mikrofonski poti naštete, nobena skrita |
| 3.28 | **§6.5 popravljen: F-mera samo nad NAPADI, okno v DOGODKIH, log-normalna prednost z merilom umerjanja namesto številke**; vrata HOLD štejejo UDARCE (bit ali napad), prag `max(3,5 s, 4 dobe)`; test 11 razcepljen na 11a/11b, merilo COAST→STALE prepisano |
| 3.27 | **§4.2-a: tišina ni okvara** — lastnikova odločitev s sprejetim tveganjem, vrata `grid_hold_nobeat_ms` zgrajena in ZAPRTA (trčijo s tremi merili sprejemljivosti); **§6.5: predlog arbitra po POJASNJEVALNI MOČI** — brezdimenzijska F-mera namesto primerjave dveh nezdružljivih zaupljivosti; `se_pulse_gain` omejen na 0,30 v kodi (§11.5) |
| 3.26 | **§11.5: varovalka, ki pokriva eno od več risalnih poti, ni varovalka** — `FlashLimiter` se seli na zadnjo skupno točko pred izrisom; **§13.4: dogodek brez svoje velikosti je nemerljiv** — vsak narisan okvir zapiše svoj ΔL in vir; `sha` v `session_start`; `brt_dhist` z mejo natanko na `brt_write_eps` |
| 3.25 | **§12.6: privzetek v kodi je edina zagotovljena vrednost** — revizija 327 ključev, dva nevarna privzetka popravljena (`se_pulse_gain` 0,30 → 0,0, `fl_enabled` false → true); **§15.31: prazna poverilnica ni napaka, je tišina** — vidno opozorilo v aplikaciji in zavrnitev izdajne gradnje brez `--dart-define-from-file`; §14 popravek številke WCAG (ev_s je štel nevidne pulze) |
| 3.24 | **§18.1-a: svetlost v stopnjah, ne zvezno** — 4–5 nivojev, histereza, zadrževanje, rampa, prag zapisa 0,005 in `brt_writes_min` kot merilo, ali pravilo drži; §18.1-b sunek ob dropu pod vprašajem; **§18.6-a popravljena z meritvijo: solo pot NI čista** — izrisana barva je `lerp(paleta, bela, x)` z x do 0,27 |
| 3.23 | **§18.6-a: izrisana barva == paletna barva, bit za bitom** — svetlost izključno prek panela; §18.7 odprto vprašanje o stopnjah panela, z izmerjenim delom |
| 3.22 | **§12.4: vsak remote ključ ima test, ki ga nastavi na NE-privzeto vrednost in trdi o opazljivi razliki**; §12.5 stolpec pred kodo prisili preverbo poti; §16 opomba o obeh robovih izpeljane številke |
| 3.21 | §17.7a obseg mreže po vlogi, **s pridržkom za Q-4 v istem zapisu**; §17.9 seznam paritete iOS — dva mehanizma, ne dvanajst; §17.4 iOS izven kandidature za gosta; pasti §15.29 (izpeljana številka, pravilna v ustaljenem, napačna v robnem) in §15.30 (skupen ključ z dodatnim pogojem na eni platformi) |
| 3.16 | §4.3 mediana z razlogom in prelom izenačenja; §14.-1a neopazljiva varovalka se dokumentira; pasti §15.26 (ista številka, dva pomena čez platformi), §15.27 (mrtev geter z napačnim pragom je past), §15.28 (popravek POMENA doda polje); §17.7 latentna razhajanja med platformama; §17.8 prag, postavljen proti drugi količini, ni več umerjen |
| 3.15 | **§14.-1: vsak nov test se mora enkrat pokazati rdeč** — in mutacijski pregled je našel 9 testov, ki niso padli od ničesar, in 16 mehanizmov brez testa; `tPendingTick` odstranjen kot druga pot do istega učinka (§3.1); meja 9a vezana na `kPhaseCorrFrac`; pasti §15.24 in §15.25 |
| 3.14 | `GridInput.minScheduleAheadUs` (§3.1.1, §4.2), splošno pravilo popravka ure (§7.2), sidro spada na dobo (§3.1), faza se meri na LASTNI mreži dob (§6.2), dno se meri od tika, ki ga odhajajoča epoha res sproži (§3.1), pripenjanje in vrsta tikov sta isto pravilo (§6.2.0), zmanjšano utripanje izvedeno (§11.4), **test ne sme brati za nazaj (§14.0)**, pasti §15.21–§15.23 |
| 3.10–3.13 | presečišča stanje × epoha (§4.2), razporeditveni odlog po poslušalcih (§4.2), nesimetrična histereza gostote — dvojna (§4.3), razlikovalec pripenjanja je namen (§6.2.0), test 13 trdi od zaskočitve (§14), pasti §15.19 in §15.20, metodološka opomba o presečiščih (§16), **§18 svetlost prepisana v celoti** |
| 3.9 | §6.2.0: sunek proti prehodu. §3.1 (pripni na stari tik) in §6.2 (premakni sidro) sta si nasprotovala — fazni popravek se je ob pripenjanju vsakič izničil in faza se ni popravila nikoli, pri nobeni toleranci. Trditev 9a popravljena: postopen popravek premakne vsak interval, "natanko en" velja samo za prehod |
| 3.7–3.8 | prevzem epohe: pripenjanje na tik stare epohe (§3.1), čakajoča epoha s tremi pravili (§3.1.0-a), poravnava pri stride ≥ 2 (§6.2.1) in `beatStrength` v `GridInput`, test 9 razdeljen na 9a/9b/9c, pasti §15.17 in §15.18 ločeni, §16.12 znana omejitev |
| 3.6 | §17 raznolikost naprav: naprava se prilagaja z enim samim številom (`leadUs`); preverjanje dejanskega avdio vira (§17.3); izvolitev gosta po sluhu (§17.4); seznam, kaj se ne sme prilagajati (§17.5); testna matrika (§17.6). Palete popravljene: Mono → bela/topla bela, Volt → `#AEDD00`/`#B583FF`, Barça → `#2E7FE8`/`#E84D8A` (§11.3). Rezidualni proračun ure (§7.1) in njegova vez z `spread_pct` (§13). Nova past §15.16 (indeks ni menjava). |

**Vsaka nadaljnja sprememba dvigne številko v tej tabeli in v glavi.**
Če se ne ujemata, dokument ni veljaven.

v2 je opisal pravilno idejo, a je imel luknje, ki bi se pokazale šele na terenu.
Ta verzija je prehod čez vse robne primere, ki sem jih našel. Kjer nečesa ne vem
zanesljivo, je to označeno v §16, ne skrito.

---

## 1. Definicija in domet

> Dve barvi. Ena gori do bita, druga do naslednjega. Enakomerno, v hitrosti glasbe.
> Brez utripanja. Brez zamujanja in prehitevanja.

**Domet:** ta dokument opisuje `GridEngine` — skupno časovno os za vse štiri efekte —
in `SwapEffect`, ki je njen najpreprostejši odjemalec.

**Zunaj dometa:** izbira palete (organizator), sekcije glasbe, razpoloženjske barve.

---

## 2. Osrednje pravilo

```
NAROBE:    zvok → vratarji → mogoče menjava
PRAVILNO:  mreža tiktaka sama → menjava ob tiku
           zvok NE sproža menjav; zvok samo definira novo epoho
```

**Invarianta 1.** Barva je **čista funkcija časa in trenutne epohe**. Ni polja
`_showingA`, ki bi se lahko razsinhroniziralo.

**Invarianta 2.** Med dvema menjavama ne sme miniti manj kot `kAbsMinIntervalUs = 334 000`.
Ta meja je v kodi, ne v konfiguraciji, in je noben remote flag ne more izklopiti.

**Invarianta 3.** Vsaka časovna vrednost je `int` mikrosekund iz `SyncedClock`.
Nikjer v mreži, efektih ali renderju ni `DateTime.now()`.

---

## 3. Model epoh — osrednja podatkovna struktura

Tu je v2 imel resno luknjo: rekel je "barva je funkcija časa", ni pa povedal, kaj se
zgodi ob spremembi tempa ali stride. Ob spremembi intervala se **parnost indeksa skoči
poljubno** — kar pomeni izpuščeno menjavo ali dve menjavi v istem trenutku.

Rešitev: mreža ni par (sidro, interval), ampak **epoha**.

```dart
class GridEpoch {
  final int id;            // monotono naraščajoč; višji vedno zmaga
  final int anchorUs;      // čas PRVEGA tika te epohe, v skupni uri
  final int intervalUs;    // >= 334 000
  final int parity;        // barva ob anchorUs: 0 = A, 1 = B
  final int strideBeats;   // 1, 2, 3 ali 4
  final double bpm;
  final GridMode mode;
}

Color colorAt(int tUs) {
  final k = floorDiv(tUs - anchorUs, intervalUs);   // POZOR: floor, ne truncate
  return ((k + parity) & 1) == 0 ? colorA : colorB;
}

int nextSwapUs(int tUs) =>
    anchorUs + (floorDiv(tUs - anchorUs, intervalUs) + 1) * intervalUs;
```

### 3.1 Ustvarjanje nove epohe

Nova epoha se ustvari samo ob: spremembi tempa čez prag, spremembi stride, preloma,
re-anchoringa faze, prevzema od gosta, ali vstopa iz `HOLD`/`ATTACK`.

```
newEpoch(tStartDesired, intervalUs):

  tFloor = max( tStartDesired,
                now + kScheduleAheadUs,          // 150 ms
                minScheduleAheadUs,              // omrežna omejitev (§3.1.1)
                tLastSwap + kAbsMinIntervalUs )  // 334 ms, IZPELJAN (§15.17)

  tStart = staraEpoha == null
             ? tFloor
             : staraEpoha.nextSwapUsAtOrAfter(tFloor)   // PRIPNI na stari tik

  parity            = trenutnoPrikazanaJeA(tStart − 1) ? 1 : 0
  carriedLastSwapUs = staraEpoha.lastSwapUsAt(tStart − 1)
  anchor            = tStart
  id                = prejsnjiId + 1
```

**Zakaj max in ne zaporedje preverb.** Zaporedje `if`-ov pusti, da poznejši
razveljavi prejšnjega, odvisno od tega, kateri slučajno veže. Max tega ne more.

> **`tPendingTick` je bil v maxu do 3.15 in je odstranjen.** Pravilo »stara epoha
> ima tik v vrsti, ne začni pred njim« je **isti učinek** kot pripenjanje spodaj,
> dosežen po drugi poti: `nextSwapUsAtOrAfter(tStart)` vrne prvi star tik na ali
> po `tStart`, `tStart` pa je vedno za `now`, zato rezultat nikoli ni pred
> naročenim tikom. Dokaz, da sta bila odveč drug drugemu: mutacijski pregled je
> vsakega posebej odstranil in **noben test ni padel**, ker je drugi opravil delo
> — §15.24 v živo. Eno pravilo, eno mesto.

**Zakaj pripenjanje na tik stare epohe.** Max da spodnjo mejo, stara epoha pa med
`now` in novim sidrom **še tiktaka**. Start, ki pristane 40 ms za starim tikom, da
dve vidni menjavi 40 ms narazen — stari tik, nato novo sidro — in dno, merjeno od
`now`, tika, ki se še ni zgodil, ne more videti. Pristanek **na** starem tiku naredi
prevzem zastonj: vsi stari tiki do tja odtiktajo normalno, prevzem se zgodi na enem
od njih, noben interval se ne skrajša. **Neviden po konstrukciji, ne po sreči.**

Izjema: poravnava iz §6.2.1 se namenoma **ne** pripne — njen namen je natanko en
skrajšan interval. Splošno pravilo, katera sprememba se pripne in katera ne, je v
§6.2.0.

**Dno se meri od tika, ki ga odhajajoča epoha RES sproži.** `tLastSwap` v maxu je
zadnja menjava pred `now`. Stara epoha pa tiktača še naprej do `tStart`, in eden
izmed teh tikov lahko pade znotraj 334 ms pred novim sidrom, čeprav tisti pred
`now` ni. Pripenjanje to skrije, ker pristane natanko **na** tiku; sprememba, ki se
po §6.2.0 ne sme pripeti, te zaščite nima. Zato po izračunu `tStart`:

```
ponovi največ 4×:
    tPrej = staraEpoha.lastSwapUsAt(tStart − 1)
    če  tStart − tPrej >= kAbsMinIntervalUs:  končaj
    tStart = tPrej + kAbsMinIntervalUs
```

Zanka je omejena, ne `while`: premik naprej lahko pripelje predse še **en** star
tik, nikoli več, ker so stari tiki med sabo že vsaj eno dno narazen.

**Sidro spada na DOBO, ne na `now + 150 ms`.** 150 ms iz maxa je **dno, kdaj se
epoha sme začeti**, ne predpis, **kam** gre sidro. Sidro pri `now + 150 ms` postavi
mrežo šestino dobe za glasbo na toku, ki je bil od prvega okvirja popolnoma
enakomeren, §6.2 pa nato štiri popravke lazi nazaj — vsak en skrajšan interval po
40 ms, viden, na mreži, ki ni imela razloga biti napačna. Zato:

```
tStartDesired = prva doba na ali po (now + kScheduleAheadUs)
              = zadnjaDoba + ceil((now + 150 ms − zadnjaDoba) / beatUs) * beatUs
```

Izmerjeno: brez tega je bil test 1 (»vsak interval 1000 ± 5 ms«) 960 ms štirikrat
zapored; s tem je razpršenost **nič**.

### 3.1.0-a Čakajoča epoha

```dart
GridEpoch? _current;   // velja zdaj
GridEpoch? _pending;   // sidro v prihodnosti, še ne velja

GridEpoch? _epochAt(int tUs) =>
    (_pending != null && tUs >= _pending!.anchorUs) ? _pending : _current;
```

Epoha s sidrom v prihodnosti se uveljavi **ob sidru, ne ob prihodu** (§8.2).
Namestitev takoj izgleda neškodljivo in ni: aritmetika nove epohe sega nazaj z
**novim** intervalom, zato barva, ki jo poroča za *zdaj*, ni ista kot tista na
zaslonu. Zaslon preklopi ob namestitvi in nazaj ob sidru — dve menjavi, nič
narazen, iz spremembe, ki bi morala biti nevidna. Glej §15.18.

Tri pravila, vsa izpeljana iz odpovedi, ki so se zgodile med implementacijo:

1. **Največ ena čakajoča epoha.** Dokler ena čaka, se nova za isti cilj ne kuje.
   Sicer se prestavi vsak okvir 150 ms naprej in **nikoli ne prispe**.
2. **Primerjaj proti odločitvi** (`_pending ?? _current`), **nikoli proti zaslonu.**
   Primerjava proti prikazani epohi je natanko tisto, kar sproži pravilo 1.
3. **Pred prvo pravo epoho ni nadomestne, ki bi tiktakala.** `_current == null`
   pomeni eno mirujočo barvo.

Tretje je bilo najbolj zahrbtno: nadomestna epoha z intervalom 1 s je pomenila,
da je vsako branje pred prvim pravim sidrom padlo na fantomski 1 Hz metronom. V
testu se je pokazalo kot **"0 menjav v 55 s"** — kar izgleda kot mrtva mreža, v
resnici pa je bila epoha, ki se je ves čas prestavljala.

To zagotavlja tri stvari hkrati: trenutna barva se ne spremeni pred časom, naslednja
menjava pade tja, kamor mora, in med njima je varen razmik. **Vsaka sprememba mreže gre
skozi to funkcijo. Nikjer drugje se `anchorUs` ali `intervalUs` ne spreminjata.**

### 3.1.0-b Kovanje epohe je DOGODEK, ne kadenca

Lastnikova odločitev, 14. 9. 2026. Nova epoha nastane **samo** ob spremembi
periode, faze čez toleranco, koraka ali načina. V ustaljenem `gridLock` se ne
skuje nobena.

**Zakaj je bilo to sploh vprašanje.** Ocena tempa na popolnoma enakomernem kliku
bere 120,000 v **93 % okvirjev** in nekaj drugega v ostalih: 67 okvirjev pri
60,7 (zdrs oktave), peščica pri 103, 110,8 in 117,3. Kdor kuje na okvir, ki to
reče, skuje **42 periodičnih epoh in 164 osvežitev metapodatkov na minuto** na
gradivu, ki tempa ni spremenilo — in vsaka od njih je priložnost za neenakomeren
interval.

**Dokaz se meri v DOBAH, ne v milisekundah.** »Dovolj dolgo, da verjamem« je
glasbena količina; dve dobi sta najmanj, kar ne more biti en sam osamelec.
Enota je dana s tempom, ki ga ta odgovor sam trdi.

**In dokaz je MEDIANA okna, ne dvoje enakih zaporednih okvirjev.** Prva izvedba
je zahtevala »dve dobi **istega** odgovora« s toleranco 1 %. Na kliku to dela,
ker 93 % okvirjev bere isto številko. Na pravi glasbi ne: standardni odklon
ocene tempa je bil na Paint It Black **8,4 BPM = ~6 %**, in dva zaporedna
okvirja, ki se ujemata znotraj 1 %, sta takrat met kovanca. Pravilo, ki na to
čaka, **ne zbere nič in ne skuje nič** — nasprotna okvara od pristranskosti iz
§6.1-a, in na kliku popolnoma nevidna.

Izmerjeno na sintetičnem toku s tem šumom in rezom 120 → 140 BPM:

| pravilo dokaza | kje mreža konča po rezu |
|---|---|
| dve dobi **istega** odgovora (1 %) | **991 808 µs = 121 BPM**, 15,7 % mimo glasbe |
| **mediana** okna dveh dob | **854 168 µs**, 0,3 % mimo |

Mediana je ista misel, narejena odporna: je trditev o **dveh dobah gradiva**
namesto o dveh okvirjih, prenese osamelce (60,7 tam, kjer je glasba 120), in
skuje interval, ki ga ima **glasba**, ne tistega, ki ga je trdil zadnji šumni
okvir. Tudi `bpm` v epohi je medianin, ne zadnjega okvirja.

Okno je natanko `kMintEvidenceBeats` dob in drži **en vzorec starejši od okna**
(običajen drsni idiom): brez tega je razpon vedno tik pod oknom, pogoj
»razpon ≥ okno« drži samo ob natančnem izenačenju, in mreža ne skuje ničesar.
Ta napaka za ena je padla na vseh trditvah o sledenju hkrati.

```
  kovanja epoh na kliku (60 s):   30  ->  41  ->  17
  (pred §15.34 / po njem / z dokazom v dobah)
```

Tri robne razmere, vse izmerjene, nobena ni domneva:

1. **Rez ni nihanje.** 128 → 174 ni decimalka, ki plava, ampak drug komad, in
   §6.3 zahteva ponoven zaklep v dveh taktih. Dve dobi pri 174 sta 0,69 s, torej
   dokaz reza ne zadržuje — zato je pravilo eno samo in izjeme ni.
2. **Rez se ne PRIPNE.** Pripenjanje na tik odhajajoče epohe ohrani njeno fazo
   — natanko to naredi 3 % spremembo tempa nevidno in natanko to postavi rez
   pol dobe mimo nove glasbe. Izmerjeno: kovanje je zahtevalo 21,435 s,
   pripenjanje ga je premaknilo na 21,569 (tik stare mreže 937,5 ms), fazna
   napaka proti novi dobi **−0,362**, in 2,4 s pozneje je trdo re-sidranje to
   plačalo s **334 ms intervalom na zaslonu**.
   Merilo je **doba, ne interval**, in najprej zloženo v oktavo: sprememba
   koraka podvoji interval pri istem tempu (mora se pripeti), branje 60,7 pri
   glasbi 120 pa je zdrsnjena oktava, ne drug komad.
3. **Dno ne stisne sidra z lastne mreže.** Ko 334 ms veže, se `start` premakne
   za **cel interval nove epohe**, ne na `prejšnjiTik + 334`. Stisk počisti dno
   in postavi sidro tja, kamor dno pade — **mimo mreže, na kateri je epoha
   zgrajena**. Izmerjeno (test 3, 90 → 130): stisk je sidro premaknil 292 ms s
   svoje dobe, fazna napaka 0,37, trdo re-sidranje 3 s pozneje in **drugi**
   kratek interval. S korakom po celem intervalu prehod stane **daljši**
   interval namesto kratkega in korektorju faze ne ostane nič.

**Izmerjeno na zlati trasi po vsem tem** (`click120_kick`, 120 BPM, korak 2):

```
window  from 7,200 s          (zaklenjena mreža, brez zagona)
swaps   52 / expected ~53     (99 %)
interval median 1,000 s   min 0,960 s   max 1,000 s
cv      0,011                 cilj <= 0,03
final   1,000 s, korak 2, 120,000 BPM   (0,0 % proti 120,0)
```

### 3.1.1 `GridInput` — kaj sme čez mejo

`GridEngine` ne sprejema `AnalyzedAudio`. Ta tip vleče odvisnosti iz
`lib/features/` v modul, ki mora biti čisti Dart, in test bi moral zgraditi cel objekt,
da izrazi primer, ki uporablja tri polja.

Načelo, iz katerega sledi vse ostalo v tem razdelku:

> **`GridEngine` sprejema odločitve o signalu in proizvaja odločitve o času.
> Znotraj njega ni obdelave signala.**

Razmejitev, ki iz tega sledi:

| Kaj | Kje | Zakaj |
|---|---|---|
| Detekcija napada (§4.3, vsi štirje členi) | **zunaj**, v analizatorju | je obdelava signala. Mreža dobi `bool` |
| Varovalka gostote (3/s) | **znotraj** | je politika, ne DSP — odloča, v katero stanje gremo |
| Stride, slew tempa, fazni popravek, epohe | **znotraj** | je čas |
| Detekcija sekcije, textural novelty | **zunaj** | signal; mreža dobi rezultat |

```dart
enum Meter { unknown, fourFour, threeFour, sixEight }

class GridInput {
  const GridInput({
    required this.nowUs,
    this.bpm = 0,                 // 0 = tempo neznan
    this.bpmConfidence = 0,
    this.snrNorm = 0,
    this.energy = 0,              // AGC-normalizirana; za prelom in tišino
    this.isSilent = false,
    this.beatDetected = false,    // bit je padel v tem okvirju
    this.attackDetected = false,  // napad po §4.3, vsi štirje členi uveljavljeni
    this.beatInBar,               // null, če takt ni znan
    this.meter = Meter.unknown,
    this.section = MusicalSection.steady,
    this.texturalNovelty = false, // znak preloma, §6.3
    this.captureLatencyUs = 0,
  });

  final int nowUs;
  final double bpm;
  final double bpmConfidence;
  final double snrNorm;
  final double energy;
  final bool isSilent;
  final bool beatDetected;
  final bool attackDetected;
  final int? beatInBar;
  final Meter meter;
  final MusicalSection section;
  final bool texturalNovelty;
  final int captureLatencyUs;
}
```

**Privzetki so obvezni, ne kozmetika.** Test mora znati napisati

```dart
GridInput(nowUs: t, bpm: 120, bpmConfidence: 0.8, beatDetected: true)
```

in nič drugega. Če kak test potrebuje več kot štiri polja, da izrazi svoj primer, je to
znak, da je vmesnik prezapleten — to je treba povedati, ne obiti.

Polja se ne dodajajo tiho: vsako je nova odvisnost na analizator.

#### `minScheduleAheadUs` — omrežna omejitev, ne dejstvo

```dart
final int minScheduleAheadUs;   // privzeto 0
```

Nobena epoha se ne sme začeti prej kot toliko od zdaj. Vrednost postavi **omrežni
sloj**, ker je edini, ki ve, kdo posluša: 0 za solo ali gosta brez klientov,
`max(20 ms, p95_rtt / 2)` za gosta s klienti, več na slabem omrežju v dvorani.

Uporaba:

| Epoha | Dno |
|---|---|
| periodična | `max(kScheduleAheadUs, minScheduleAheadUs)` |
| enkratna (`ATTACK`) | `minScheduleAheadUs` |

**Zakaj omejitev in ne dejstvo.** Mreži bi lahko podali število klientov ali RTT —
a mreža sprejema odločitve o **času** in jih ne izpeljuje iz topologije (§3.1.1).
Poleg tega bi taka izvedba potrebovala dogovorjeno vrednost za »nihče ne posluša«,
kjer `max(20 ms, 0)` napravi, ki ne rabi nobene zamude, vsili 20 ms.

### 3.1.2 `clarity` je IZHOD mreže, ne vhod

§4.0 definira

```
clarity = w1*bpmConfidence + w2*snr_norm + w3*phaseAgreement
phaseAgreement = 1 − 2 × |e|
```

`e` je krožna fazna napaka **proti lastni mreži**. Zunanji modul je ne more izračunati,
ker `e` obstaja samo znotraj `GridEngine`. Če bi `clarity` prišla po `GridInput`, bi
nastala krožna odvisnost — in odkrila bi se šele med implementacijo, ko bi bil vmesnik
že povsod.

Zato:

| Količina | Smer |
|---|---|
| `bpmConfidence`, `snrNorm` | **v** mrežo, po `GridInput` |
| `clarity` | **iz** mreže, kot `grid.clarity` |

`grid.clarity` je hkrati vir za telemetrijo in za odločitve o stanjih (§4.1). Pragovi
`clarity < 0.35` in `clarity > 0.50` se torej ocenjujejo na vrednosti, ki jo mreža
izračuna sama.

### 3.2 Zakaj je to pomembno za omrežje

Epoha je hkrati sinhronizacijsko sporočilo. Je majhna, absolutna in idempotentna.
Naprava, ki jo prejme, ne rabi vedeti ničesar o preteklosti.

```
EPOCH { id, anchorUs, intervalUs, parity, strideBeats, bpm, mode }   // periodična glasba
SWAP_AT { id, atUs }                                                 // ATTACK način, posamezen dogodek
```

Pravilo sprejema: **sprejmi samo, če `id > trenutniId`.** S tem so paketi izven vrstnega
reda in podvojitve rešeni brez dodatne logike.

---

## 4. Stanja

```
HOLD ──prvi napad──► ATTACK ──4 skladni IOI──► GRID_LOCK
  ▲                    ▲  │                       │  ▲
  │                    │  └───razpad periodike────┘  │
  │                 clarity                    clarity│
  │                 se vrne                      pade │
  │                    │  ┌──────────────────────────┘
  │                    │  ▼
  │              GRID_COAST ──30 s brez potrditve──► GRID_COAST_STALE
  └──────tišina 1500 ms, iz kateregakoli stanja───────────────┘
```

### 4.0 Kaj je `clarity`

v3.0 je `clarity` uporabljal v štirih pragovih, ni je pa nikjer definiral. Pregled kode
je pokazal, zakaj je to problem: pravila §2.2 dokumenta o svetlobni režiji navajata
`speechLikelihood` in `pitchStability` kot vhoda, **in nobeden od njiju v izvorni kodi ne
obstaja** — `ClarityEstimator.update()` sprejme samo `snr`, `bpmConfidence`, `state` in
`dtMs`. Prag brez definirane količine ni prag.

```
clarity = w1 * bpmConfidence + w2 * snr_norm + w3 * phaseAgreement
privzeto: w1 = 0.45, w2 = 0.25, w3 = 0.30
phaseAgreement = 1 − 2 × |e|,  kjer je e krožna fazna napaka iz §6.2
```

`phaseAgreement` je nova komponenta in najpomembnejša od treh: meri, ali mreža
**dejansko drži**, ne ali je zvok glasen. Brez nje bi aplavz — širokopasoven, glasen,
brez periodike — dal visoko clarity in sistem bi se zaklenil na ploskanje.

Uteži so **predlog, ne meritev**. Kalibracija je blokirana do pravega posnetka aplavza
in govora (§16.9); sintetični šum je za to neuporaben (§14.2).

### 4.1 Pragovi in obvezno zadrževanje

| Stanje | Vstop | Min. zadrževanje | Izstop |
|---|---|---|---|
| `HOLD` | `rms < noiseFloor` **1500 ms** | 500 ms | prvi napad `conf > 0.5` |
| `ATTACK` | zvok je, `tempoConf < 0.45` ali IOI ne grupirajo | **4 s** | 4 zaporedni IOI znotraj ±12 % |
| `GRID_LOCK` | `tempoConf ≥ 0.55` + 4 skladni IOI | **4 s** | `clarity < 0.35` za 2 s |
| `GRID_COAST` | `clarity < 0.35` za 2 s | **2 s** | `clarity > 0.50` za 2 s **in** `|e| < 0.20` |
| `GRID_COAST_STALE` | 30 s v `COAST` brez potrditve | — | ista kot COAST, a zadošča **2 takta** skladnosti namesto 4 |

**Min. zadrževanje je obvezno.** Brez njega stanja plapolajo na meji in slika postane
neenakomerna ravno tam, kjer je bila prej v redu. To je bila luknja v v2.

### 4.2 `HOLD` — tišina

Barva stoji. Nič se ne dogaja. Render sme pasti na 4 fps. Ekran sme zatemniti.

**Izstop je poseben:** prvi napad zamenja barvo **takoj** (to je ena sama menjava, ki v
najslabšem primeru pomeni, da je kašelj zamenjal barvo — nepomembno), a stanje ostane
`HOLD`, dokler ne pride drugi napad v 3 s. Šele takrat gremo v `ATTACK`.

Brez tega bi vsak zvok v dvorani med odmorom zagnal celoten stroj.

#### Presečišča stanje × epoha

Tri mesta, kjer stanje in model epoh trčita. Nobenega ni v nobenem pravilu
posebej — vsa tri so **med** pravili, kar je razlog, da jih je našla šele
implementacija.

| Presečišče | Pravilo |
|---|---|
| `HOLD` → `GRID_LOCK` **neposredno** | Diagram §4 riše `HOLD → ATTACK → GRID_LOCK`, a telefon, ki se pridruži sredi skladbe z že zaklenjenim tempom, ne sme presedeti 4 s v `ATTACK`, da pride do mreže, ki jo že ima. `ATTACK` je za gradivo brez uporabnega tempa, ne obvezna čakalnica |
| `HOLD` **ustavi** mrežo | V modelu, kjer je barva čista funkcija časa, stanja "pavza" ni. Vstop v `HOLD` zamenja epoho z **enkratno**, zasidrano ob zadnji menjavi: barva, ki gori, in noben tik za njo |
| `ATTACK` je **zaporedje enkratnih epoh** | Vsak napad je svoja epoha, zasidrana ob napadu, z intervalom, ki nikoli več ne tikne. `colorAt` ostane čista funkcija, absolutno dno pa velja skozi `newEpoch` — dva napada znotraj 334 ms data **eno** menjavo, ne dveh |

#### Razporeditveni odlog v `ATTACK` je odvisen od poslušalcev

```
scheduleAheadUs = (smoGost && imamoKliente) ? max(20 ms, p95_rtt / 2) : 0
```

Od 3.14 to ni več formula v besedilu, ampak polje: `GridInput.minScheduleAheadUs`
(§3.1.1). Izračun ostane pri omrežnem sloju, mreža ga samo upošteva.

Fiksnih 150 ms iz §3.1 v `ATTACK` **ne uporabljaj niti v skupini.** Napad je
zaznan že 35–60 ms po dogodku; s 150 ms povrhu bi bili ~200 ms pozni, kar je
daleč čez prag, pri katerem se zamuda vidi. Pravilo 150 ms obstaja zato, da
**omrežna** epoha doseže vse pred sprožitvijo — pri lokalnem enkratnem dogodku
brez klientov ni koga čakati.

### 4.2-a Tišina NI okvara — odločitev lastnika, 13. 9. 2026

> **Ko ni bita, se ne premakne nič. Ne pri 40 s, ne pri minuti, nikoli.
> Menjava barve POMENI bit.**

| | Pravilo |
|---|---|
| vstop | ni **udarca** (bit **ali** napad) `max(3,5 s, 4 dobe)` → barva obstane, **0 menjav** |
| izstop | bobni nazaj → prva menjava na **NASLEDNJEM TIKU mreže**, ne takoj |
| nadomeščanje | **nobenega.** Intervali, ki jih je hold presedel, se niso zgodili |
| nesimetrija | vstop počasen (sekunde dokazov), izstop hiter (**en bit**) |
| watchdog | v HOLD **ne teče** |
| »zataknjen motor« | **biti so prisotni IN epoha ne napreduje** — ne »nič se ne premika« |

Zadnja vrstica je posledica prve: »nič se ne premika« je odslej **pravilno
vedenje**, zato ne more biti več alarm. Alarm je `beatsInHold > 0`.

**Svetlost ni izjema in ni menjava.** Je nivo, ki počasi sledi glasnosti
(§18.1-a). V tihem delu se spusti za stopnjo in **stoji**.

> **SPREJETO TVEGANJE, 13. 9. 2026.** Med govorom voditelja čez tiho podlago
> dvorana stoji na eni barvi, morda minute. Lastnik to sprejema.
> Ublažitev: zaslon ostane prižgan (§18.6), svetlost sledi glasnosti po nivojih
> (§18.1-a), in v skupinskem načinu ima organizator ročni vzvod (§18.5).

#### Odsotnost DOKAZA proti dokazu o ODSOTNOSTI

Prva izvedba je vrata obesila na napačen signal in je zato izgledalo, da pravilo
trči s `COAST`. Protislovje je bilo **navidezno** (lastnikov popravek,
13. 9. 2026):

| signal | kaj pomeni | kam vodi |
|---|---|---|
| `clarity = 0` | **analiza ne razume, kar sliši** — hrup, popačen PA, množica. Glasba igra, udarci **so** | `COAST`, tika naprej |
| ni udarcev | **ni česa razumeti** | `HOLD` |

Zato vrata **niso** vezana na clarity in **niso** vezana na glasnost. Vezana so
na **odsotnost udarcev**, in s tem je pravilo »menjava pomeni bit« izpolnjeno
dobesedno.

**Udarec je bit ALI napad.** Ti dve nista isti vhod: rubato gradivo nosi svoje
udarce kot **napade**, in merilo 12 pelje 30 s napadov z `beatDetected` ves čas
`false`. Vrata, ki štejejo samo bite, gredo naravnost skoznje — in prav to,
ne dolžina praga, je prvo izvedbo polomilo. Časovnik zato teče na
`max(_lastBeatUs, _lastAttackUs)`.

**Prag `max(3,5 s, 4 dobe)`:** pri 120 BPM vladajo milisekunde, pri 60 BPM štiri
dobe (4 s). Počasna glasba ni kaznovana, ker je počasna, in najdaljši premor
merila 12 (2,1 s) ostane z rezervo zunaj vrat.

#### Kaj se je zgodilo z merili

Po popravku vrat padeta od štirih ogroženih meril **dve**, in obe sta bili
prepisani namesto upokojeni:

| merilo | prej | po popravku |
|---|---|---|
| 12. rubato | padlo | **preživi nedotaknjeno** |
| 16. rez 128 → 174 z energijsko vrzeljo | padlo | **preživi nedotaknjeno** |
| 11. clarity 0 šestdeset sekund | padlo | **razcepljeno na 11a/11b** |
| COAST → STALE nikoli nazaj v HOLD | padlo | **prepisano** |

**Test 11 je bil RAZCEPLJEN, ne upokojen in ne spremenjen.** Njegov vhod je bil
premalo določen: 60 s energije brez bitov in brez napadov. Komentar je trdil
`COAST` (»zvok je, nič ne potrjuje mreže«), vhod je trdil `HOLD` (ni česa
potrjevati **s čim**). Če bi vhodu samo dodali udarce, bi izgubili pokritost
primera, ki zdaj ni več nedefiniran:

```
11a  energija + udarci + snrNorm 0,05, 60 s  ->  COAST, tika, CV < 3 %, nikoli HOLD
11b  energija BREZ udarcev, 60 s             ->  HOLD
```

`11b` je Bed of Roses v jeziku motorja: lastnikova odločitev je s tem postala
**trditev namesto izbrisa**.

Enako `COAST → STALE`, po isti logiki:

```
STALE Z udarci      ->  teče naprej ali znova zaskoči
STALE BREZ udarcev  ->  pade v HOLD
```

Staro merilo je reklo »nikoli nazaj v HOLD«, pika — kar pomeni mrežo, ki tika v
prazno sobo za vedno.

### 4.2-c HOLD pomeni NE KVARI, ne POZABI — in zato so vrata odprta

Do 14. 9. 2026 so vrata `grid_hold_nobeat_ms` ostala **0**, ker je bila izbira
med dvema napakama. Izmerjeno na sintetičnem DJ odseku (25 s breakdowna brez
bobnov, nato drop):

| vrata | menjave v breakdownu | prva menjava po dropu |
|---|---|---|
| 0 | 27 (krši »menjava pomeni bit«) | 0,36 dobe, na prvi dobi |
| 3500 | 2 (pravilno) | **1,96 dobe, na tretji dobi** |

Drop je najpomembnejši trenutek v komadu in dve dobi zamude sta hujši od obojega
— a vzrok ni bil v vratih, ampak v **pomenu** HOLD: mreža je fazo vrgla stran in
jo je morala po dropu znova pridobiti.

> **Pravilo (lastnik, 14. 9. 2026).** HOLD pomeni **NE KVARI**, ne **POZABI**.
> Mreža v HOLD tiho šteje naprej po zadnji znani periodi in fazi; samo barve ne
> premika. Ob vrnitvi udarcev nadaljuje na **prvem naslednjem tiku** te iste
> mreže — brez ponovnega iskanja.

Po popravku sta obe številki pravi hkrati: **2 menjavi** v breakdownu **in** prva
menjava po dropu **0,33 dobe, na prvi dobi**.

Cena vrat je s tem nič, zato ni več razloga, da bi bila zaprta: **3500 ms je
kodni privzetek** (§12.6 — privzetek v kodi je edina zagotovljena vrednost, torej
mora biti pravilna vrednost tam). Oddaljena `0` jih še vedno ugasne.

#### Sprejemni test »Bed of Roses«

Na **trasi značilk** (`test/audio/grid_hold_test.dart`), ne z ročnim ogledom:
odlomek bobni → 24 s petja brez tolkal, glasno → bobni nazaj.

| | Trditev | Izmerjeno |
|---|---|---|
| (a) | med petjem **0** menjav | 0 |
| (b) | prva menjava po vrnitvi leži na bitu (`<= kPhaseCorrFrac × interval`) | na tiku |
| (c) | v prvih 4 s ni več menjav, kot jih predpisuje stride | <= 4 |

> **Kar ta test NI.** Trasa je **sintetizirana**, ne zajeta — determinististično
> zaporedje `GridInput` okvirjev, brez naprave in brez zvoka. To zadošča za
> trditev o **motorju**; ni golden, ker golden pride z resničnega DSP (§14.1,
> člen 1), in ta pot še ni zgrajena.

Mutacije potrjene rdeče in vrnjene (§14.-1): vrata na 0; hiter izstop odstranjen
(prva menjava 3 s pozneje namesto enega intervala); `_freezeGrid` izpuščen ((a)
pušča in (c) najde 5 namesto največ 4 — nadomeščanje, ki ga model ne sme
dopustiti); vrata obešena na **clarity** namesto na udarce (»STALE z udarci teče
naprej« pade, kar je ves smisel razlikovanja); vrata izklopljena (11b in »STALE
brez udarcev« padeta).

**Tri najdbe iz izvedbe, vse izmerjene:**

1. HOLD je **ušel nazaj v mrežo brez bita**: obroč IOI še vedno nosi zadnjih
   pet intervalov bobnov, ki so pravkar utihnili, in zaupljivost tempa pevca
   čez zadržan akord ne pade. Vstop ob 27,0 s, izstop ob 27,5 s na dwellu, brez
   bita — **53-krat čez en sam peti odlomek.** Vrnitev v mrežo mora zahtevati
   bit prav tako kot menjava.
2. `_beatAlignedStart` čez hold vrne sidro **12 dni v prihodnosti**
   (1 099 538 127 776 us), ker projicira iz `_lastBeatUs`. Ob izstopu je
   `nowUs` po konstrukciji udarec, zato se sidro postavi na `nowUs + interval`
   in projekcije ni.
3. `_thaw` se je klical tudi na **hladni** poti iz HOLD, ki ima svoje minting
   spodaj — prvi zaklep seje je skoval drugo epoho z drugim sidrom. Merilo 16
   je strošek preštelo: **en neenakomeren interval** po rezu 128 → 174. `_thaw`
   pripada samo holdu, ki je res zamrznil mrežo.

### 4.2-b Zagon teče v istem udobnem pasu kot mreža

Lastnikova zahteva: **predaja se ne sme videti.** Merilo zagona je zato svoje in
se nikoli ne povpreči skupaj z zaklenjeno mrežo — ATTACK menja na **dogodek**,
mreža na **tik**, in ena številka čez oba opisuje nobenega (isto pravilo kot
ena ocena čez rock in DJ set, druga raven).

Tri številke, vse na zlati trasi (klik 120 BPM in osem podokvirnih zamikov):

| | prej | zdaj |
|---|---|---|
| **a** čas do mreže | 5,08–7,02 s = **10,2–14,0 dob** | nespremenjeno |
| **b** hitrost ATTACK : mreža | 1,98–**2,21×** | 1,19–**1,38×** |
| **c** najkrajši interval v zagonu | 0,334–0,436 s | **0,490 s** (dno 0,334 drži) |

**a** je v dobah, ne v sekundah: »koliko časa je bila dvorana brez mreže« je
glasbena količina, in pet sekund je deset dob housa ali tri dobe balade. Cilj se
postavi po meritvi na pravi glasbi, ne zdaj.

**b** je bilo dvakrat prehitro, in to je natanko tisto, kar naredi predajo
vidno: nenadna umiritev na polovico ob trenutku, ko gledalec ne sme opaziti
ničesar. Pravilo:

> Napad zamenja barvo samo, če je od zadnje menjave minil **interval, ki bi ga
> mreža izbrala za ta tempo** (doba × korak). Kjer tempa **ni**, pasu ni in
> pravilo ne velja — hitrosti mreže, ki je ni, ni mogoče presegati.

Zadnji stavek ni izjema, ampak meja pojma. Rubato (test 12: napadi 700, 1400,
500 in 2100 ms narazen) je gradivo brez tempa, in pas iz konfiguriranih 600 ms
mu je **pojedel 7 od 26 menjav** — porušil §4.2 (ena menjava na napad) na
gradivu, zaradi katerega ATTACK sploh obstaja. Gostoto v prostem času lovi
varovalka 3/s, ne ta pas.

Ostanek 1,3× so okvirji na začetku, ko tempa še ni: tam pasu po tem pravilu ni.

**c** ima drugi vzrok in drugo pravilo. Prvi tik mreže je pristal **334 ms** za
zadnjo menjavo iz ATTACK — dno, ne pas. Ko odhajajoča epoha **ne tikne**, ni
tika, na katerega bi se pripeli (§3.1), in dno je edina zaščita, ki ostane; je
pa napačne velikosti. Zato je najmanjši razmik ob prevzemu iz enkratne epohe
**interval nove epohe**, ne absolutno dno: to je hitrost, s katero bo predstava
tekla naprej.

Zaklenjena mreža po tem popravku: **cv 0,000**, mediana = min = max = 1,000 s.

### 4.3 `ATTACK` — rubato, redki dogodki, zadržani toni

Menjava ob vsakem napadu. **Nobenega maksimalnega razmika. Nobenega watchdoga.**
Klavirist drži akord 30 sekund → barva stoji 30 sekund.

#### Kaj je napad

```
napad(t) ⟺  flux_norm[t] >= 0.25                      ← ABSOLUTNO DNO, prvi člen
        ∧  flux[t] je lokalni maksimum čez ±3 okvirje
        ∧  flux[t] > 1.6 × mediana(flux[t−5..t−1])
        ∧  ∃ k ∈ {1,2,3} : flux[t+k] < 0.5 × flux[t]
```

**Absolutno dno je prvi člen, ker je najcenejše in pobriše največ.** Brez njega so vsi
členi relativni, in ko je `mediana(prej) ≈ 0`, pogoj `v > 1,6 × mediana` prepusti karkoli.
Izmerjena posledica (`tool/measure_attack_robustness.dart`):

| pogoj | lažni napadi/s brez dna | z dnom 0,25 |
|---|---|---|
| čist klik 128 BPM, suho | **2,60** | 0,00 |
| SNR 30 dB | 0,30 | 0,03 |
| SNR 6 dB | 0,30 | 0,00 |
| en udarec v klubu (poln sobni odziv) | **17 zaznav čez 832 ms** | **1** |

Kontraintuitivno in pomembno: **najhujše je pri ČISTEM zvoku.** Na terenu bi to odkrili
šele, ko bi nekdo testiral z dobrim ozvočenjem in se čudil, zakaj je slabše kot v klubu.
Priklic se z dnom ne poslabša za nobeno vrednost SNR.

**Mediana, ne povprečje, in razlog ni statističen.** Pet okvirjev za drugim
udarcem vsebuje prvega. Povprečje ta vrh prenese v prag — izmerjeno 0,22 proti
resničnemu ozadju 0,05 — in tišji udarec izgine. Glasbeno je to mali boben tik
za bas bobnom ali drugi udarec flama: **detektor, ki po vsakem glasnem dogodku
za 50 ms ogluši**, in to na mestu, kjer je ritmične informacije največ.
Mediana tega vrha ne vidi.

**Izenačenje pri lokalnem maksimumu se prelomi NAZAJ.** Strogo večje nazaj,
večje-ali-enako naprej. Raven vrh se tako javi na okvirju, ko je zvok **prišel**,
ne ko je nehal biti glasen. Obratna izbira javi vsak tak udarec en okvir pozno,
daljši ravni vrh pa še pozneje.

**Vzpona se ne zahteva.** Prejšnja različica je zahtevala vzpon čez ≥ 2 okvirja, na
teoriji, da hitrost vzpona loči tranzient od zadržanega tona. Ne loči: suh, blizu
mikrofoniran bobnik naraste znotraj enega 10,67 ms okvirja, tako da bi pravilo zavrnilo
ostro tolkalo. Loči ga **padec, ki sledi** — zadnji člen.

#### Varovalka gostote

```
če je gostota napadov > 3/s, vzdržana >= 1 s
   ⇒ tok ni redek ⇒ to ni ATTACK ⇒ stanje HOLD (barva stoji)
```

`ATTACK` obstaja za redke, razločne dogodke. Gost in neperiodičen tok ne sme dati ne
mreže ne menjav ob napadih — dati mora **mirovanje**. To ni zaplata za detektor, je
pravilo stanjskega avtomata.

Prag 3/s ni ugibanje. Izmerjeno, delež časa, ko bi varovalka zadrževala:

| vir | napadov/s | > 2/s | **> 3/s** | > 4/s | > 6/s |
|---|---|---|---|---|---|
| zadržan ton 30 s | 5,9 | 100 % | **93 %** | 71 % | 35 % |
| množični šum | 7,7 | 99 % | **98 %** | 94 % | 71 % |
| rubato | 0,8 | 0 % | **0 %** | 0 % | 0 % |
| klik 128 BPM | 1,9 | 11 % | **0 %** | 0 % | 0 % |
| klik 174 BPM (DnB) | 2,7 | **73 %** | **1 %** | 0 % | 0 % |

#### Histereza varovalke je nesimetrična v **dveh** stvareh

```
vstop:  gostota > 3,0/s, merjeno čez drseče 2 s okno, BREZ števca vzdržanosti
izstop: gostota < 1,5/s, vzdržano >= 2 s, S števcem
```

Nesimetričen ni samo prag — nesimetričen je tudi **način merjenja**, in to je
splošno pravilo, ne posebnost te varovalke:

> **Količina, merjena čez okno, ne rabi zahteve po vzdržanosti** — ta le podvoji
> glajenje in zamakne odziv. **Stanje, ki mora vztrajati, jo rabi.**

Izmerjeno: napadi prihajajo kot Poissonov tok, zato se pri resničnih 5,4/s
števec v posamezni sekundi vsakih nekaj sekund spusti na 3 ali manj. Zahteva po
**neprekinjeni** vzdržanosti nad pragom je zato vsak padec ponastavila in
varovalka se je zaskočila šele po **5,2 s** na toku, ki je bil gost od prvega
trenutka. Z 2 s oknom kot edinim glajenjem se zaskoči po 2,9 s in ne popusti.

> **Kaj se zgodi brez histereze — ne tisto, kar bi človek pričakoval.** Padec
> gostote ne spusti napada mimo varovalke v `HOLD`. Promovira `HOLD → ATTACK`,
> kjer se po zasnovi menja ob **vsakem** napadu. Izmerjeno na zadržanem tonu:
> `gridLock → hold` ob 11,8 s, `hold → attack` ob 17,9 s, menjava, `attack →
> hold` 240 ms pozneje, in spet ob 23,1 s. Stanjski avtomat plapola, vsaka
> promocija pa stane vidno menjavo sredi zadržanega tona.

Ločnica leži med 2,7 (174 BPM) in 5,9 (zadržan ton). **2/s je trda spodnja meja** — tam
varovalka začne zadrževati legitimen DnB 73 % časa. **6/s je previsoko** — zadržan ton
meri 5,9/s in sedi točno na pragu, zato bi se sprožil le 35 % časa prav tam, kjer je bil
napisan.

Z absolutnim dnom in to varovalko je zadržan ton rešen. **Novega spektralnega člena ne
pišemo, in SuperFluxa ne vklapljamo** — glej §14.2 in §16.11.

#### Ostala pravila

| Pravilo | Vrednost |
|---|---|
| Dedup odmeva | dva napada bližje od **70 ms** = en napad (glej §9.1 za dokaz, da 70 ms drži) |
| Minimalni razmik menjav | 334 ms; napadi bližje se izpustijo brez menjave |
| Veto ob rokovanju | če je `|Δaccel| > prag` v oknu ±100 ms, napad zavrni (drgnjenje telefona, žep) |
| Visokopasovni filter | detekcija napadov ignorira < 80 Hz (veter, rumble, rokovanje) |

### 4.4 `GRID_LOCK` in `GRID_COAST`

`COAST`: mreža tiktaka naprej, popravki tempa in faze **zamrznjeni**.
Vizualno **mora biti nerazločljivo** od `LOCK` — to je merilo sprejemljivosti, ne želja.

`COAST_STALE` (po 30 s): mreža še vedno tiktaka. Edina razlika je, da se prag za ponovni
zaklep zniža. **Ne pada v `HOLD`, dokler je zvok prisoten.** v2 je tu imel napako:
predpisal je vrnitev v `ATTACK` po 30 s, kar bi pri telefonu v žepu povzročilo vidno
zaustavitev sredi skladbe.

---

## 5. Mreža: kako pogosto

```
beatPeriodUs = 60 000 000 / bpm
intervalUs   = strideBeats × beatPeriodUs
```

### 5.1 Izbira stride

```
stride = najmanjši iz dovoljenega nabora, za katerega velja
         stride × beatPeriod >= kMinIntervalMs        (privzeto 600 ms)
če takega ni → največji iz nabora
```

**Nabor je odvisen od takta** — v2 je predpostavljal 4/4, kar je napaka za valček:

| Zaznan takt | Dovoljeni stride |
|---|---|
| neznan (privzeto) | {1, 2} |
| 4/4 potrjen (`AccentProfile`) | {1, 2, 4} |
| 3/4 potrjen | {1, 3} |
| 6/8 | {1, 3} če je bit osminka, sicer {1, 2} |

Rezultat pri `kMinIntervalMs = 600`:

| BPM | beat | stride | interval | menjav/s |
|---|---|---|---|---|
| 50 | 1200 | 1 | 1200 | 0,83 |
| 60 | 1000 | 1 | 1000 | 1,00 |
| 75 | 800 | 1 | 800 | 1,25 |
| 90 | 667 | 1 | 667 | 1,50 |
| 110 | 545 | 2 | 1091 | 0,92 |
| 120 | 500 | 2 | 1000 | 1,00 |
| 128 | 469 | 2 | 938 | 1,07 |
| 140 | 429 | 2 | 857 | 1,17 |
| 160 | 375 | 2 | 750 | 1,33 |
| 174 | 345 | 2 | 690 | 1,45 |
| 180 | 333 | 2 | 667 | 1,50 |

Razpon intervala **667–1200 ms**, najhitreje **1,5 menjave/s**. To je 2× pod varnostno
mejo 3 Hz — burst je po konstrukciji nemogoč, ne glede na to, kaj naredi glasba.

`kMinIntervalMs` je edini nastavljiv parameter te tabele (dovoljeno 400–1200).
Pri 1000 dobiš vedenje, podobno današnjemu `cm_target_ms = 1100`. **To je številka,
ki jo je treba A/B testirati, ne predpisati** — glej §16.

### 5.2 Histereza stride

Brez nje sistem "lovi" na meji (pri `kMinIntervalMs = 600` je meja pri 100 BPM):

```
stride gor:   ko stride × beatPeriod < kMinInterval × 0.95
stride dol:   ko (stride−1 nivo) × beatPeriod > kMinInterval × 1.15
poleg tega:   držanje >= 5 s  IN  sprememba samo na meji takta
```

Meja takta zato, ker se tam poravnajo mreže vseh stride vrednosti — sprememba ne
proizvede ne podvojenega ne izpuščenega tika. Če takt ni znan, dovoli spremembo na
sodem bitu in zahtevaj 8 s držanja.

### 5.3 Meje tempa

| Parameter | Vrednost |
|---|---|
| Veljaven BPM | **40–220**. Izven → zavrni oceno, ne prilagajaj |
| Preferirana oktava | tista, katere `beatPeriod` je najbližje **500 ms** (človeško preferirano tapkanje), razen če `AccentProfile` pove drugače |
| `bpm` NaN / 0 / ∞ | zavrni, ohrani zadnjo epoho, poveči števec napak |

---

### 5.4 `MusicalSectionDetector` — obstaja, uporabi ga na enem mestu

Pregled kode je pokazal, da detekcija sekcij **že obstaja** in je ni treba pisati:
`MusicalSectionDetector` s stanji `steady` / `buildup` / `drop` / `breakSection`, s
histerezo, in se že prenaša po omrežju (bajt [73] v `syncTick`).

`GridEngine` ga uporabi na **enem** mestu in nikjer drugje:

| Sekcija | Kaj sme |
|---|---|
| `breakSection` | podvoji stride — **samo** na meji takta in **samo** če traja ≥ 8 s |
| `buildup` | **nič**. Ne sme pospešiti menjav |
| `drop` | **nič** za mrežo |
| `steady` | **nič** |

Načelo: sekcija sme vplivati samo na to, kar je **odpustljivo, če je narobe**. Napačno
zaznan breakdown pomeni, da se barva za nekaj taktov menja pol počasneje — tega nihče ne
opazi. Napačno zaznan buildup, ki bi pospešil menjave, bi bil takoj viden in bi pri tem
kršil varnostno mejo.

## 6. Krmiljenje

### 6.1 Tempo

| `|Δbpm|` | Ukrep |
|---|---|
| < 1 % | nič (šum) |
| 1–3 % | slew ≤ **2 BPM/s** |
| 3–8 % | zahtevaj 4 skladne takte, nato slew ≤ 4 BPM/s |
| 8–12 % | zahtevaj 8 skladnih taktov, nato nova epoha |
| razmerje 1,98–2,02 ali 0,49–0,51 | **oktavna napaka ali pol/dvojni čas**: tempo ostane, spremeni se samo stride. Mreža se ne premakne |
| > 12 % | kandidat za prelom (§6.3) |

Slew pomeni: `intervalUs` se spreminja postopoma, vsaka sprememba skozi `newEpoch()`
na naslednji meji tika. Nikoli sredi intervala.

### 6.1-a Pas tolerance JE stalna pristranskost, ne zaostanek

»+1,1 % na koncu rampe« ima dve možni razlagi in **razločiti ju je poceni**:
zaostanek (sledilnik zaostaja, dokler se tempo premika — neškodljiv) ali
pristranskost (sistematična napaka, ki ostane). Test je rampa, **ki se ustavi**:
120 → 124 BPM čez 60 s, nato **20 s držanih 124**.

Izmerjeno s pasom 2 %: interval **978 218 µs** proti resničnim 967 742 — in
tam je **ostal vseh 20 sekund**. Pristranskost, ne zaostanek.

**Pas tolerance je pristranskost sama.** Mreža znotraj pasu ni nikoli pozvana,
naj se premakne, torej je največja napaka natanko širina pasu. Fazni korektor jo
skrije: pri 1,08 % je vsak interval 10,5 ms prekratek, kar korektor pobere s
sunkom vsak četrti interval — nič ni videti narobe, medtem ko mreža teče na
napačnem tempu in vsak sunek stane malo neenakomernosti.

Pas je bil 2 %, ker je bila edina alternativa kovanje ob vsakem nihaju okvirja.
**Dokazno pravilo (§3.1.0-b) je tisto, ki je ozek pas naredilo dostopen:** dve
dobi istega odgovora vratarijo kovanje ne glede na širino pasu.

| pas | pristranskost po 20 s držanega tempa | epohe na kliku (60 s) |
|---|---|---|
| 2 % | **+1,08 %** | 17 |
| **0,5 %** | **+0,13 %** | **8** |

Ožji pas je epoh **zmanjšal**, ne povečal: osamelci, ki so prej padli znotraj
pasu in sprožili osvežitev metapodatkov, zdaj padejo ven in jih ustavi dokaz.

Preostalih 0,13 % je pravi zaostanek: vrednost zadnjega kovanja, zamrznjena, ko
se je glasba nehala premikati. 5 ms na sekundo je pod enim okvirjem cevovoda.

#### Merilo sprejemljivosti, ki iz tega sledi

Lastnikova preformulacija, 14. 9. 2026. Prvotno besedilo je zahtevalo »tempo
**120,000**« — kar je zahteva po **pasu nič** in je v protislovju s pravilom tega
razdelka. Mreža, ki je znotraj pasu, ni pozvana, naj se premakne; zahtevati od
nje ničlo pomeni zahtevati, da pasu ni.

> **Merilo 1.** Na zaklenjeni mreži: menjave **60 / 60**, **|napaka tempa| ≤
> širina pasu** (danes 0,5 %), in **noben fazni popravek čez lastno kapico**.

Izmerjeno na kliku: 52 / 53 v oknu, tempo **119,690 = −0,3 %**, kapica nikoli
presežena. **Zeleno.**


### 6.2 Faza

`e` = krožno povprečje faznih napak zadnjih 8 zaznanih bitov, v območju −0,5 … +0,5.

| `|e|` | Ukrep |
|---|---|
| < 0,04 | nič |
| 0,04–0,20 | popravek **≤ 4 % periode na bit**; pri 500 ms je to 20 ms |
| 0,20–0,35 | isto, a zahtevaj `clarity > 0,6` |
| > 0,35 | trd re-anchor, **največ 1× na 10 s**, po 2 s visoke zanesljivosti |

Fazni popravek se **ne sme** izvesti manj kot 100 ms pred naslednjim tikom — sicer bi
menjava lahko skočila nazaj ali se podvojila. Popravke zbiraj in uveljavi takoj **po** tiku.

### 6.2.0 Sunek proti prehodu — dve vrsti spremembe mreže

§3.1 zahteva, da se nova epoha **pripne na tik stare**. §6.2 hoče **premakniti
sidro za 20 ms**. Če se fazni popravek pripne, se vsakič izniči na tik, s katerega
je hotel oditi — in faza se ne popravi **nikoli**, koliko koli toleranc uglašuješ.

Razrešitev: to nista ista vrsta spremembe.

| | **SUNEK** (nudge) | **PREHOD** (transition) |
|---|---|---|
| Kdaj | samo fazni popravek | interval, stride, re-anchor, poravnava, prelom, prevzem od gosta |
| Interval | **nespremenjen** | se lahko spremeni |
| Premik sidra | **≤ 4 % intervala** | poljuben |
| Parnost | **nespremenjena** | preračunana |
| Pripenjanje na stari tik | **NE** | **DA** (§3.1) |
| Vidni učinek | naslednji tik 20 ms drugje | prevzem na tiku, neviden |

**Sunek je varen brez pripenjanja**, ker je premik manjši od intervala in vrstni
red tikov ostane — dvojna menjava ni mogoča. Vseeno velja preverba: po sunku
naslednji tik ne sme biti bližje od 334 ms zadnji menjavi.

**Trdi re-anchor (`|e| > 0,35`) je PREHOD, ne sunek.** Sme dati en neenakomeren
interval. Sunek ga ne sme nikoli.

> **Razlikovalec pripenjanja je NAMEN, ne ime.** Pravilo ni "sunek se ne pripne,
> prehod se":
>
> | Pripenjanje | Kdaj |
> |---|---|
> | **velja** | prehodi, ki fazo **ohranjajo**: sprememba intervala, sprememba stride, prevzem od gosta |
> | **ne velja** | vse, kar fazo **premika**: trdi re-anchor, poravnava §6.2.1, sunek |
>
> Pripenjanje bi novo sidro postavilo na natanko tisto fazo, ki jo zapuščamo —
> popravek bi se izničil sam, vsakič, pri katerikoli toleranci. Absolutno dno iz
> §3.1 ščiti oba primera, zato je cena en neenakomeren interval in nič hujšega.

> **Pripenjanje in `tPendingTick` sta ISTO pravilo, in oba morata odpasti.**
> Odstraniti pripenjanje ni dovolj. V maxu iz §3.1 sedi še `tPendingTick` — »stara
> epoha ima tik v vrsti« — in ta po drugi poti naredi natanko isto: potisne novo
> sidro na star tik. Izmerjeno pri testu 9b: poravnava je hotela sidro pri
> 22 500 000, `tPendingTick` ga je postavil na 23 000 000, kar je **celo število
> starih intervalov** od prejšnjega sidra. Popravek se je izničil, mreža se ni
> premaknila, in edini vidni znak je bil, da se poravnava ni nikoli zgodila.
>
> `tPendingTick` obstaja, da se naročena menjava ne izbriše (test 4). Pri
> fazno-premikajočem prehodu pa ta naročeni tik ni izbrisan — je **prestavljen
> naprej**, in to je natanko tisti en skrajšan interval, ki ga §6.2.1 zahteva.
> Ostane samo dno iz §3.1, in to je dovolj.

#### Faza se meri na LASTNI mreži dob, ne na zadnjem poročanem tempu

Doba, proti kateri se meri fazna napaka, je **`interval / stride` trenutne epohe**,
ne `60 / bpm` iz zadnjega vhoda. Razlika se pokaže natanko pri oktavni napaki, ki
§6.1 obstaja, da jo prezre:

> 120 → 60 BPM. Interval ostane 1000 ms (stride 2 → 1), mreža se pravilno **ne**
> premakne. Poročana doba pa se podvoji s 500 na 1000 ms, in polovica dob mreže
> naenkrat izgleda kot **pol dobe fazne napake** — `|e| = 0,5`, kar je trdi
> re-anchor. Mreža bi se torej premaknila zaradi ravno tiste oktavne napake, ki jo
> §6.1 zavrača.

Mreža dob se spremeni **samo tam, kjer se ustvari nova epoha**, in ob prevzemu od
gosta (`applyEpoch`) pride skupaj z epoho. Osvežitev metapodatkov na mestu (§6.1,
pol/dvojni tempo) je ne spremeni — to je bistvo.

### 6.2-a Dve varovalki dna, obe izmerjeni kot prelom invariante 2

Obe sta iz iste družine: **dno se preverja proti eni epohi, medtem ko barvo
premika druga.** Obe sta bili najdeni šele na dovolj živem gradivu.

**1. Popravek naprej ne sme seči nazaj čez tik, ki je ŽE PADEL.** §6.2 varuje
tik, ki prihaja (100 ms pred njim se ne popravlja); tistega za hrbtom ni varoval
nihče. Premik sidra naprej za več, kot je minilo od zadnjega tika, ta tik
**vrne v prihodnost**: barva se od-zamenja in zamenja znova.

Izmerjeno na zlati trasi: menjavi **693 µs narazen**, tretja 25 ms zatem, in
`under 334 ms` = 2. Meja je natančna, ne okrogla — premik mora ostati **strogo
pod** časom od zadnjega tika. Izenačenje je dovoljeno: tik, ki pristane natanko
na »zdaj«, je po aritmetiki, ki ga bere, še vedno v preteklosti (indeks se
poveča **ob** sidru), in test 10 je natanko ta primer — doba 37 851 µs za tikom,
popravek 37 851 µs.

**2. Dno velja tudi čez PREDAJO.** Čakajoča epoha dobi sidro na varni razdalji
od zadnjega tika odhajajoče — nato pa sunek premakne **ta tik**. Izmerjeno na
zanašajočem toku: kovanje je sidro postavilo na 25,257 s, zadnji stari tik je bil
24,923 (334 ms, natanko dno), sunek +40 ms štiri sekunde pozneje je tik premaknil
na 24,963, in gledalec je videl dve barvi **294 ms narazen**.

Sunek se v tem primeru **opusti, ne obreže**: okno se v dveh dobah napolni in
popravi znova, obrezan popravek pa ni več popravek, ki je bil izmerjen.

### 6.2.1 Poravnava pri stride ≥ 2

Pri `stride = 1` dvoumnosti ni. Pri `stride >= 2` ima mreža **več veljavnih faz na
interval**, in biti na napačni od njih **ni fazna napaka — je celoštevilska**:

```
premik pol bita       →  |e| = 0,2   →  §6.2 gladko popravi
premik cel bit        →  |e| = 0,0   →  §6.2 je SLEPA
```

Zvezni fazni člen iz §6.2 tega ne more videti. Na terenu bi se pokazalo kot
"luči gredo na off-beat", ob popolnoma **enakomerni** sliki — najtežja vrsta
napake za diagnozo.

```
alignErr = (dobaTika − 1) mod strideBeats        // 0 = poravnano
popravek = premik sidra za alignErr × beatPeriod  // cel bit, faza nedotaknjena
```

Trije viri, po zanesljivosti:

| # | Vir | Kdaj |
|---|---|---|
| 1 | `beatInBar` + `meter` | takt znan ⇒ deterministično |
| 2 | `beatStrength` | takt neznan: primerjaj povprečno moč bitov **na** tikih proti bitom **med** njimi, čez ≥ 8 intervalov. Če so vmesni dosledno močnejši, smo zamaknjeni |
| 3 | nič | `stride = 1`, ali premalo podatkov — **ne ugibamo** |

Vir 2 zahteva polje `GridInput.beatStrength` (moč onseta ob zaznanem bitu, 0–1).
To je **namerna razširitev vmesnika, ne tiha**: brez nje je poravnava pri neznanem
taktu nerešljiva. To je tudi drugi razlog, zakaj `meter` in `beatInBar` obstajata.

Kdaj se popravi:

- **ob vsakem nastanku epohe** — zastonj, sidro se izbere tako, da je `alignErr = 0`;
- **med zaklepom** — `alignErr != 0` neprekinjeno ≥ 2 s pri `bpmConfidence >= 0,6`
  ⇒ nova epoha s popravkom, največ **1× na 10 s** (ista omejitev kot trdi re-anchor).

Nastane natanko **en skrajšan interval**. Pri stride 2 in 120 BPM je to 1000 → 500 ms,
varno nad dnom 334 ms.

### 6.3 Prelom (DJ rez, menjava skladbe)

Zahtevana **dva** neodvisna znaka v oknu 2 s:

| Znak | Prag |
|---|---|
| Energijska vrzel | `E < 0.40 ×` drseče povprečje, ≥ 300 ms |
| Timbralni skok | `TexturalNovelty` nad pragom — modul dobi **novo vlogo**: ne sproža menjav, samo javlja prelom |
| Trajna fazna napaka | `|e| > 0.30` štiri zaporedne bite kljub zaklepu |
| Tempo izven slewa | `|Δbpm| > 12 %` pri `conf > 0.6` |

Ravnanje:
1. Mreža **coasta naprej s starim tempom** skozi prehod.
2. Ocenjevalnik tempa se popolnoma ponastavi (ne slew).
3. Re-anchor na prvi zanesljiv downbeat nove skladbe: **2 takta** skladnosti, ne 8.
4. Nastane natanko en neenakomeren interval, poravnan z rezom v glasbi.

Cilj: ponovni zaklep ≤ 2 takta (~4 s pri 120 BPM). Med tem nobena menjava ni bližja od 334 ms.

**Kaj NI prelom:** spinback, rewind, loop roll, stutter, filter sweep, en sam preskočen
bit. Vse motnje krajše od **1 s** se ignorirajo brez izjeme.

**Spinback se vrne v isto fazo — to ga dela motnjo in ne rez.** Po tem se loči od
preloma bolj zanesljivo kot po trajanju: rez pusti glasbo drugje, spinback jo pusti
tam, kjer je bila.

#### Izmerjeno 14. 9. 2026: ista mera reši tudi hi-hat

Lastnikova hipoteza: hi-hata ni treba ločiti od kicka **po zvoku**. Osminski
hi-hat je resničen tranzient na napovedljivo **NE-dobnem mestu**, torej ga
razlikuje **položaj**, in to je natanko količina, ki jo §6.5 že meri — katera
perioda in faza najbolje **pojasni** opaženi tok dogodkov.

Preizkušeno na obeh zlatih trasah, F-mera nad napadi (toleranca ±50 ms, faza
pretaknjena v korakih po 5 ms):

| trasa | najboljše v dovoljenem pasu 40–220 BPM | recall | **precision** |
|---|---|---|---|
| klik, samo kick | **120 BPM / 500 ms**, F = **0,956** | 0,916 | **1,000** |
| klik + hi-hat | **120 BPM / 500 ms**, F = **0,654** | 0,899 | **0,514** |

Ista perioda in ista faza zmagata na obeh. Na trasi s hi-hatom je **precision
0,514**: mreža pojasni **natanko polovico** napadov — kicke — ostali pa so
**med** njimi. To je dobesedno »kandidati za dobo«, brez novega klasifikatorja,
brez novega praga in brez merjenja barve zvoka.

> **POGOJ UPORABE MERE — in ni ga mogoče »poenostaviti«.** Mera pojasnjevalne
> moči **ne rešuje oktave in je nikoli ne bo**: to je njena lastnost, ne
> pomanjkljivost. Na gradivu s hi-hatom brez omejitve zmaga **240 BPM / 250 ms**
> s F = 0,928, ker hi-hate pojasni **tudi**. Zato sta **pas tempa 40–220 BPM
> (§5.3) in log-normalna prednost iz tega razdelka obvezna dela mehanizma**, ne
> dodatka. Kdor ju odstrani, ne dobi enostavnejše mere, ampak metronom na
> osminkah.
>
> Izmerjeno s prednostjo (σ = 0,55 v log domeni, središče 120 BPM),
> `tool/measure_explanatory_power.dart`: obe trasi izbereta **120,25 BPM**,
> p10 = p50 = p90 — brez razpršenosti čez cel tek.

#### 6.5-a Prednost je RAZSODNIK IZENAČENJA, ne varovalka oktave

Merilo (lastnik): prednost **sme prelomiti izenačenje, ne sme premagati dokaza.**

Prvi račun je rekel, da je najšibkejša delujoča σ = 0,80, in **ta račun je bil
napačen na poučen način**: ocenjeval je 240 BPM, ki je **zunaj pasu 40–220** in
zato sploh ni kandidat, ki bi ga mehanizem lahko izbral. Številka, izmerjena
proti nečemu, česar mehanizem ne počne — ista družina kot §15.35.

Izmerjeno na modulu, kick + hi-hat na osminkah, 20 s:

| σ | izbrano | score |
|---|---|---|
| 0,55 | 120,25 BPM | 0,640 |
| 0,80 | 120,25 BPM | 0,640 |
| **1,10** | **120,25 BPM** | 0,640 |
| 1,50 | 120,25 BPM | 0,640 |
| 2,00 | 120,25 BPM | 0,640 |

**Oktavni pobeg na tem gradivu ustavi PAS, ne prednost.** Pas je nosilni del
mehanizma; brez njega mera izbere 240 BPM, ker hi-hate pojasni tudi (F = 0,969
proti 0,708) — to ostane zapisano kot pogoj uporabe.

Za kaj je torej prednost: za oktavne pare, kjer sta **obe polovici v pasu** —
87/174, 100/200, 60/120. Tam nagiba, in močna prednost nagiba v napačno smer:

| σ | 174 BPM | 87 BPM | nagib k napačni polovici |
|---|---|---|---|
| 0,55 | 0,796 | 0,843 | **5,9 %** |
| 0,80 | 0,898 | 0,922 | 2,7 % |
| **1,10** | 0,945 | 0,958 | **1,4 %** |

**Izbrano: σ = 1,10** — najšibkejša smiselna. Nič izmerjenega ne potrebuje
močnejše, močnejša pa bi hitro glasbo sistematično brala na polovičnem tempu.
Ali je tudi 1,4 % preveč, razsodi šele prava trasa pri 174 BPM (OPEN, točka 5).

**Faza se tehta z močjo, sicer pristane na hi-hatih.** Kicki in hi-hati so enako
številni in pol periode narazen, zato **položaj sam** ne more povedati, kateri so
doba: neuteženo krožno povprečje je pristalo **218 ms** od kicka, torej na
hi-hatih. Uteži so izmerjene vrednosti istega detektorja (kick 0,833, hi-hat
0,498) in so edino, kar izenačenje prelomi.

#### 6.5-d Perioda brez moči, faza z močjo

Dve ločeni trditvi, in kdor ju zlije v eno, bo mehanizem »poenostavil«:

> **Perioda je čisto položajna.** Katera perioda pojasni dogodke, se odloči brez
> vsakega merjenja glasnosti ali barve zvoka. Tu velja »brez klasifikatorja«.
>
> **Faza NI.** Pri enakem številu kickov in hi-hatov, pol periode narazen,
> položaj sam ne more povedati, kateri so doba. Neuteženo krožno povprečje je
> pristalo **218 ms od kicka — na hi-hatih**. Mera bi periodo zadela in fazo
> zgrešila za pol dobe: menjava na **vsaki protidobi**.

Uteževanje faze z močjo napada zato **ni optimizacija, ampak pogoj**. Uteži so
izmerjene vrednosti istega detektorja (kick 0,833, hi-hat 0,498, §15.35), in
edino, kar to izenačenje prelomi.

Posledica za besedilo, ki kroži: trditev **»brez klasifikatorja« velja za
periodo**, ne za fazo. Faza uporabi eno skalarno lastnost dogodka — njegovo moč —
in nič drugega; to ni razvrščanje v razrede, je pa uporaba moči, in če se to
zamolči, bo pravilo prebrano napačno.

#### 6.5-h Precision se teži z močjo — 3:2 gre sicer skozi

Seja `59518c62` (build 55, `bex_tempo_src = 1`): zadržanje je delovalo —
`src_bex` **0,992**, ena sama vrednost tempa čez petnajst minut, brez skokov.
Držala pa je **187,2 BPM**, medtem ko je Dartov detektor govoril ~125.

**187,2 / 125 = 1,498 — razmerje 3:2, ne oktava.** Vse štiri oktavne varovalke
zlagajo samo za faktor 2, log-normalna prednost pri σ = 1,1 pa med 187 in 125
skoraj ne razlikuje. Napaka za faktor 1,5 gre torej skozi mehanizem nedotaknjena,
in zadržanje jo je nato držalo četrt ure: **jecanje je zamenjalo za samozavestno
napako**, kar je huje.

Mreža pri 1,5× živi od **šibkih** dogodkov — osmink, sinkop, prehodov — in zadene
le vsako tretjo močno dobo. Če se dogodki štejejo enako, zmaga. Če se precision
teži z močjo, ki jo dogodek nosi — isto načelo, kot ga §6.5-d že uporablja za
**fazo** — ne zmaga več:

| šibki dogodki pri | neuteženo | **uteženo** |
|---|---|---|
| 0,33 × kick | 187,5 | **125,0** |
| 0,50 × kick | 187,5 | **125,0** |
| 0,67 × kick | 187,5 | 187,5 |

Zadnja vrstica ni odpoved, ampak **meja in je poštena**: ko protidobe nosijo dve
tretjini energije kicka, hitrejša mreža res pojasni večino glasbe, in mera, ki bi
še vedno rekla 125, bi trdila nekaj, česar signal ne podpira.

Cena drugje, izmerjena na istih štirih gradivih: hi-hat postane **bolj**
prepričljiv (score 0,640 → 0,741, precision 0,485 → 0,612, ker hi-hat nosi malo
energije), čist klik nespremenjen, zadržan ton 0,469 → **0,490** — še vedno pod
dnom 0,55, a rezerva se stisne z 0,081 na **0,060**. To je številka, ki jo je
treba gledati.

Privzetek: **vklopljeno** (`bex_weighted = 1`).

#### 6.5-i Znana luknja: primerjamo se samo z OKTAVAMI

Zapisano 15. 9. 2026, tudi če popravek pride pozneje.

Kandidat se danes primerja samo s sorodniki **×2 in ÷2**. Razmerja **×1,5, ÷1,5,
×3, ÷3, ×4, ÷4** niso nikjer — zato je 3:2 **slepa pega po konstrukciji**, in
§6.5-h jo zapre samo toliko, kolikor so protidobe šibkejše od dob.

Kar manjka: kandidat naj se primerja s celim **metričnim sorodstvom**, in kjer
sorodnik pojasni **močne** dogodke bolje, zmaga sorodnik. To je ista misel kot
uteževanje, le da se ne odloča med vsemi periodami, ampak znotraj družine, kjer
so napake sistematične in redke.

Dokler tega ni: vsaka trditev o pravilnem tempu velja **do faktorja 1,5**, in
`bex_bpm`, ki se od `dbpm` razlikuje za 1,45–1,55, je sum, ne uspeh.

#### 6.5-g Vir tempa se menja ob DOKAZU, nikoli ob njegovi odsotnosti

Prva seja z mero na napravi (`56c7ab48`, 1.6.2+54, `bex_tempo_src = 1`):

| | vrednost |
|---|---|
| `bex_score` | **0,613** (dno 0,55 — rezerva 0,06) |
| `bex_prec` | 0,639 |
| `src_bex` | **0,634** — mera je bila vir v 63 % okvirjev |
| `bex_bpm` | **128,4** |
| `dbpm` | 127,8 |
| `nbpm` | 134,5 |
| `avg_bpm` (fused) | **149,3** |
| hitrost dob iz `beats` | 94,1/min |

**Mera in Dartov detektor se ujemata na 0,6 BPM.** Nativna banka je 6 BPM višje,
**fused pa 21 BPM nad obema** — torej se ne ujema z nobenim od virov. To ni
vprašanje, kateri ocenjevalnik je boljši: povprečje dveh odgovorov ni odgovor.

> **Pravilo (lastnik, 14. 9. 2026).** Vir tempa se sme zamenjati samo ob
> **dokazu**, nikoli ob **odsotnosti dokaza**. Ko mera nima prevzemljivega
> odgovora, se `effectiveBpm` **ne vrne** k staremu arbitru, ampak **zadrži**
> zadnjo sprejeto vrednost, dokler ne pride nova.

Izmerjeno na toku, kjer nativna banka niha med 140 in 200, tretjina dob pa je
šibkih — 8572 okvirjev:

| | skoki tempa > 10 % | delež, ko je vir mera |
|---|---|---|
| star arbiter (`bex_tempo_src = 0`) | **25** | — |
| mera z zadržanjem (`= 1`) | **1** | **98 %** |

Tveganje, poimenovano: če se gradivo spremeni in mera nikoli več ne postane
stabilna, je zadržani tempo star, dokler ne postane. Na vsem izmerjenem gradivu
postane stabilna v 2,75–4,5 s, in `bex_hold` v telemetriji pokaže, če bi se to
začelo premikati proti »zadržano za vedno«.

**Polja se izpišejo tudi, ko so 0.** `src_bex`, `bex_take` in `bex_hold` so bila
prej pogojena na vrednost nad nič, zato jih v oknih brez prevzema ni bilo — in
polja, ki pri ničli izgine, ni mogoče ločiti od polja, ki ni bilo nikoli
izvedeno. To je §12.2 eno raven nižje.

#### 6.5-f Prevzem: stabilnost odgovora, z dnom pod njo

Lastnikov predlog, 14. 9. 2026: prag naj **ne** bo glavno merilo zaupanja, ker je
0,15 razmika med hi-hatom (0,64) in zadržanim tonom (0,49) pretesno in je
uglaševanje znotraj tega uglaševanje na sintetiko. Glavno merilo naj bo
**stabilnost odgovora**: mera prevzame šele, ko vrne isto periodo N zaporednih
odločitev.

**Izmerjeno, in stabilnost sama ne zadošča.** 30 s vsakega gradiva, odločitev
vsakih 250 ms:

| pravilo | zadržan ton (5,9/s) | aplavz (12/s) |
|---|---|---|
| N = 4, dno 0,45 | **prevzame v 27 % odločitev** | 1 % |
| N = 8, dno 0,45 | 14 % | 0 % |
| N = 4, dno 0,55 | 1 % (en niz pri 209 BPM) | 0 % |
| **N = 8, dno 0,55** | **0 %** | **0 %** |

**Zakaj stabilnost sama pade:** zaporedni odločitvi sta 250 ms narazen v **8 s
oknu**, torej si delita **97 % dogodkov** — nista neodvisni. »Isti odgovor
štirikrat« je skoraj zastonj, in Poissonov tok pri 5,9 napada/s ga da po
naključju. Osem odločitev (2 s) **in** dno, ki ga šum ne doseže, ju ločita.

Izbrano: **N = 8, toleranca 2 %, dno 0,55.**

| gradivo | prvi prevzem | delež odločitev | bpm |
|---|---|---|---|
| klik 120, kick | 14. (3,5 s) | 89 % | 120,0 |
| klik 120, kick + hi-hat | 11. (2,75 s) | 92 % | 120,0 |
| pesem 97,5 | 18. (4,5 s) | 80 % | 97,5 |
| pesem 160 + hi-hat | 14. (3,5 s) | 88 % | 160,0 |
| **zadržan ton 5,9/s** | **nikoli** | 0 % | — |
| **aplavz 12/s** | **nikoli** | 0 % | — |

Dno 0,55 je **višje** od lastnikovega predloga 0,45 in nadomesti predlagani vstop
0,58: ni razsodnik, je **zapora proti šumu**, in razsodi stabilnost.

Vse to je merjeno na **sintetičnih dogodkovnih tokovih**, ne na posneti glasbi.
Trasa z zadržanim tonom z naprave je še vedno na seznamu (OPEN, točka 5) in je
edina, ki lahko te številke potrdi na pravem gradivu.

#### 6.5-e Prag zaupanja je najožji del verige — in zato varovalka gostote ostane

Score loči gradivo:

| gradivo | score |
|---|---|
| čist kick 120 | ~0,94 |
| kick + hi-hat na osminkah | **0,640** |
| zadržan ton, 5,9 napada/s | **~0,49** |
| aplavzu podobno, 12/s | ~0,41 |

Prag mora ležati med 0,49 in 0,64 — **rezerva 0,06–0,08 na vsako stran**. To je
najožji del celotne verige, in izmerjen je na **sintetičnem** gradivu, ki nima
odmeva, vokala ne mastering kompresije.

> **Odločitev lastnika, 14. 9. 2026.** Vzporedna meritev (korak 2) gre naprej
> takoj. **Odstranitev varovalke gostote (korak 3) ne sme temeljiti na
> sintetičnem gradivu** — čaka na pravo DJ traso. Če se rezerva 0,06 na njej
> zdrobi, to vidimo **preden** je varovalka vržena stran, ne potem.

Do takrat mera in varovalka tečeta **vzporedno**, mera brez vpliva na sliko.

#### 6.5-b Kdo odloča, ko se mera in oktavne varovalke NE strinjata

Dva mehanizma na isti količini sta natanko pogoj, iz katerega je nastal problem
sedmih poti. Razmerje mora biti **zapisano**, ne emergentno.

| nestrinjanje | zmaga | zakaj |
|---|---|---|
| mera 120, varovalka 60/240 (**oktavno sorodno**) | **varovalka** | mera ima na oktavi dokazano slepo pego (240 BPM, F = 0,969 na hi-hatu). Varovalke so nastale iz terenskih odpovedi, ne iz sintetike |
| mera 120, veriga 103 (**ni oktavno sorodno**) | **mera**, če je njen score nad pragom zaupanja; sicer veriga | tu mera meri natanko to, kar je vprašanje: katera perioda pojasni dogodke |
| veriga pade na dno tempa (`tempo_floor_guard`) med breakdownom, mera drži prejšnjo periodo | **mera**, dokler je score nad pragom | če dogodkov ni, score pade sam in mera neha trditi — varovalka takrat ni preglasovana, ampak se strinjata |

> **Pravilo.** Mera **predlaga** periodo; oktavne varovalke jo smejo **zložiti za
> cele oktave** in nič drugega. Nobena od njiju ne sme periode premakniti mimo
> druge po drugi poti.

**Vsako nestrinjanje se zabeleži**, sicer čez pol leta spet ugibamo:

```
bex_dis_oct    nestrinjanja oktavne družine (mera proti varovalki)
bex_dis_other  nestrinjanja, ki niso oktavna
bex_dis_bpm    [mera_bpm, veriga_bpm] ob zadnjem nestrinjanju
bex_score_p50  mediana score v seji
```

Po mesecu se iz tega vidi, kako pogosto se to sploh zgodi in **kdo je imel prav**
(sodnik je mreža, ki je nato dejansko zaskočila).

#### 6.5-c Dve lastnosti izvedbe, ki sodita v spec

**Odločanje na 250 ms, ne na okvir.** Mera se ne računa vsak okvir, ampak ob
dogodkih in ob odločitvah. S tem je **250 ms spodnja meja odzivnosti na rez** —
pri 140 BPM je to 0,58 dobe, torej znotraj dveh taktov, ki jih §6.3 dovoli. Ni
posledica, ki bi jo kdo odkril pozneje: zapisana je vnaprej.

**Fazorska (inkrementalna) izvedba se NE uporabi, in razlog ni cena.** Vsota
fazorjev `Σ exp(2πi·t/p)` je pri enakem številu kickov in hi-hatov pri periodi
dobe **skoraj nič** — nasprotni fazi se izničita — zato bi fazorska mera dobo
zavrgla natanko na gradivu, zaradi katerega vse to gradimo. Tolerančno štetje
(dogodki znotraj ±p/12 od faze) te lastnosti nima. Če bo cena kdaj problem, je
pravilna pot **histogram faz**, ne fazorji.


**Meritev je offline** (globalni optimum čez celo traso). Kar manjka, je
**okenska** izvedba v motorju — to je naslednja gradnja, ne ta.


### 6.5 PREDLOG: arbiter po POJASNJEVALNI MOČI, ne po zaupljivosti

**Predlog, ne izvedba.** Ne implementirati brez skupnega pregleda.

#### Kaj je narobe zdaj

Arbiter primerja `nconf` in `dconf` kot eno številko. Nista:

| | Dart (`dconf`) | Native (`nconf`) |
|---|---|---|
| formula | `best / (total·0,1 + best·0,5)` | `best / active · 2,5` |
| podlaga | vrh IOI histograma razmikov med onseti | energija najmočnejšega resonatorja |
| nasičenje pri 1,0 | delež **>= 20 %** | delež **>= 40 %** |
| glajenje | nobeno | dve zaporedni EMA (≈209 ms + ≈429 ms) |
| tipično na glasbi | **0,45** | **0,17** |

Pravilo `limbo` se glasi `dartConf > 2,5 × nativeConfEma`. Z izmerjenima
tipičnima vrednostma je `0,45 > 0,425` — **izpolnjeno že s samo razliko v
lestvici**, brez vsakršnega dokaza o tem, kateri estimator je boljši.

> **Lestvic NE poenotiti.** To bi bilo uglaševanje artefakta. Meriti je treba
> nekaj, kar je **primerljivo po konstrukciji**.

#### Prepričanost meri NOTRANJE SOGLASJE, ne resničnosti

To ni načelna pripomba, ampak izmerjena (§15.32): resonatorska banka je na kliku
120,0 BPM poročala **115 BPM pri `nativeTempoConf = 1,000`**. Prepričanost je
bila upravičena — zmagovalec je res prevladoval — in odgovor je bil 5,7 % narobe.

> **Nobena varovalka, zgrajena na prepričanosti, te napake ne more ujeti.**
> Prepričanost pove, kako močno se estimator strinja sam s sabo. O tem, ali se
> strinja z **glasbo**, ne pove ničesar.

Mera pojasnjevalne moči bi jo ujela takoj: mreža pri 115 BPM čez onsete na 120
zdrsne za **celo dobo v 12 sekundah**, torej bi `recall` in `precision` padla
vidno že znotraj enega okna. To je utemeljitev te mere, ne njena opomba.

#### Predlagana mera

Za vsak kandidatni **beat period** `P` (native, Dart, trenutna mreža) in fazo
`φ`, čez okno zadnjih napadov `(t_i, s_i)`:

```
d_i        = razdalja t_i do najbližjega tika mreže (φ + kP)
hit_i      = max(0, 1 - d_i / (τ·P))          τ ≈ 0,10
precision  = Σ s_i·hit_i / Σ s_i            koliko NAPADOV mreža pojasni
recall     = delež TIKOV, ki imajo napad blizu sebe
F(P)       = 2·precision·recall / (precision + recall)
ocena(P)   = F(P) · w(P)                    w je prednost iz odstavka spodaj
```

`φ` se izbere tako, da `F` maksimizira — kar je ista operacija, ki jo mreža
**tako ali tako rabi**, da svojo fazo sploh postavi. Mera zato ni nov mehanizem;
je `gridTrust`, zapisan eksplicitno.

`F` je **brezdimenzijska**, v [0, 1], in izračunana **enako za vsakega
kandidata** ne glede na to, od kod je prišel. Dve številki `F` sta primerljivi
po konstrukciji; `nconf` in `dconf` nista.

#### Samo NAPADI, ne vsi onseti — in zakaj brez tega mera odpove

Prva različica tega predloga je računala čez **vse** onsete, in bi zato
sistematično izbrala **najgostejšo mrežo, ki vse pojasni**. Pri sinkopirani
glasbi z onseti na osminkah dobi osminska mreža `F = 1,00`, prava doba pa
`0,67` — arbiter bi vedno izbral dvojni tempo. Uteževanje po moči to omili,
ne odpravi.

Zato se mera računa **samo nad napadi po §4.3**, torej nad dogodki, ki so
prešli **vse štiri** člene: absolutno dno 0,25, lokalni maksimum čez ±3
okvirje, > 1,6× mediane prejšnjih petih, in zaton pod polovico v treh okvirjih.

Sinkopirane osminke praviloma padejo na **drugem in tretjem** členu: niso
lokalni maksimum proti okoliškim udarcem, in redko presežejo 1,6× tekoče
mediane — ker mediano postavljajo prav močnejši udarci na dobah.

| gradivo | osminska mreža | dobna mreža | zmaga |
|---|---|---|---|
| sinkopirana melodija, napadi na dobah | precision 1,0, **recall 0,5** → 0,67 | 1,00 | **doba** |
| half-time (kick na 1 in 3) | četrtinska: recall 0,5 → 0,67 | 1,00 | **doba** |
| breakbeat, napadi res mimo mreže | pojasni več | precision pade | **osminska** |

**Cena, ki jo to prinese:** napadi so redkejši od onsetov — približno 2/s proti
8/s — zato mora biti okno daljše in mera je počasnejša. Glej naslednji odstavek.

#### Okno v DOGODKIH, ne v sekundah

```
okno = zadnjih 16–24 napadov, z zgornjo časovno mejo ≈ 12 s
```

Fiksno časovno okno nosi protislovje, ki ga ni mogoče razrešiti z izbiro
številke: **dovolj dolgo za statistiko pri redkih napadih je predolgo za prehod
med komadoma.** Štetje dogodkov se prilagodi samo — v gosti glasbi je 20 napadov
nekaj sekund, v redki dlje — in časovna meja skrbi, da okno ne preživi prehoda,
kjer se je tempo res spremenil.

Pod **štirimi** napadi v oknu:

```
F = null
```

**Ne 0 in ne 1.** `null` pomeni »ta mera nima mnenja«, in arbiter takrat
**obdrži, kar je imel**. Ničla bi vir prevrgla ob vsakem tihem taktu; enica bi
zabetonirala, kar je bilo nazadnje res. Ista poteza kot §4.2-a: odsotnost
dokaza ni dokaz odsotnosti.

#### Prednost za človeški razpon — in MERILO, ne številka

```
w(P) = exp( -(ln(BPM/120))² / (2σ²) )
```

| σ | kazen za faktor 2 | branje |
|---|---|---|
| 0,35 | ×0,14 | ni prednost, je trd rez |
| 0,69 | ×0,61 | še vedno premočno |
| **1,1** | **×0,86** | izhodišče, **izrecno začasno** |

> **Merilo umerjanja ni številka, ampak lastnost:**
>
> **Prednost sme prelomiti IZENAČENJE in ne sme premagati DOKAZA.**
>
> Operativno, na trasah: če prednost premakne odločitev tam, kjer je razlika v
> `F` **nad ≈ 0,2**, je premočna in `σ` se poveča. Če ne prelomi niti
> izenačenja pod ≈ 0,05, je prevelika in se zmanjša. `σ ≈ 1,1` je prvi poskus,
> ne ugotovitev.

#### Pravilo preklopa

Namesto Schmittovega prožilnika na `nconf`:

```
preklopi, ko ocena(izzivalec) - ocena(trenutni) > marža, vzdržano N sekund
```

Marže so primerljive med viroma, ker je `F` brezdimenzijska in računana enako.
Pragov 0,12 / 0,08 ni več — bila sta umerjena na `nconf` na glasbi (0,17), na
kliku pa je bil isti `nconf` **0,954** (§17.8).

#### Kaj se zgodi pri stride >= 2

Mera se računa na mreži **DOB**, ne na mreži menjav. Ocenjevanje na intervalu
menjav bi nagradilo dvakrat daljšo periodo za to, da pojasni pol manj napadov.
Stride je ločena odločitev (§6.2) iz `grid_min_interval_ms` in pride **po**
izbiri periode, ne vanjo.

#### ZNANA OMEJITEV: hitra glasba v človeškem razponu

Pri drum'n'bassu okoli 174 BPM mera **ne more** ločiti pristnega dvojnega tempa
od napake. Obe branji sta glasbeno zagovorljivi in `F` ju oceni skoraj enako.
Prednost tu ne pomaga: `ln(174/120) = 0,37`, kazen `×0,94` — skoraj nič.

To je **zapisana omejitev, ne rešena**. Pot iz nje obstaja — organizator žanr
pozna, in namig o razponu tempa je v skupinskem načinu legitimen vhod — a ni
del tega predloga in ne pride zdaj.

#### Kaj ostaja odprto

Šest številk, in vse se določijo **na trasah, ne za mizo**: `τ`, velikost okna
v dogodkih, njegova časovna meja, `σ`, marža in `N`.

### 6.6 Mreža NIKOLI ne preglasuje lastnega tika

Odločitev lastnika, 14. 9. 2026. Razlog ni, da fazna varovalka škoduje — čeprav
pri 146 BPM parkira **72 %** odločitev — ampak da je v mreži **protislovna**:

> **Tik mreže JE faza.** Varovalka, ki tik parkira, ker mu ne zaupa, parkira
> lastno trditev motorja.

```
če mreža fazi ne zaupa:  jo POPRAVI (§6.2)  ali  NEHA tikati (HOLD / COAST)
tretje možnosti — tikniti in menjavo preskočiti — NI
```

Natanko tretja možnost proizvaja neenakomernost, ki je edina stvar, ki je efekt
ne sme imeti.

**Izmerjeno na stari poti** (seja `0fb58147`, 16 min, šest segmentov). Delež
odločitev, ki jih je parkirala mid-beat varovalka, proti tempu:

| BPM | 85,9 | 86,9 | 93,0 | 103,0 | 132,1 | 146,0 |
|---|---|---|---|---|---|---|
| **parki** | 20 % | 26 % | 30 % | 52 % | 77 % | **72 %** |
| oblika razmikov `sgap` | | `[0,0,84,15,1,0]` | `[0,1,19,71,6,3]` | | | `[0,1,4,29,39,27]` |

Parki rastejo s tempom **monotono**: doba se krajša, ista časovna napaka je večji
delež dobe, več sprožitev pade sredi. Pri 87 BPM en visok stolpec pri dveh dobah
(84 %); pri 146 BPM **noben stolpec** — razmiki 3, 4 in 5+ dob brez vzorca.

**Stare poti se ne popravlja.** Je izhodišče, in popravek bi uničil primerjavo.
Zgornja tabela je njena **izmerjena lastnost**, zapisana zato.

### 6.2.2 Pri koraku >= 2 se faza VEDNO veže na glavno dobo takta

Pri koraku 2 obstajata dve fazi — na 1 in 3, ali na 2 in 4. Popolnoma enakomerna
menjava na napačni polovici je še vedno napačna: **to ni vprašanje natančnosti,
ampak faze.**

> **Pravilo.** Faza se veže na **prvo dobo takta**, nikoli na tisto, na kateri se
> je mreža slučajno zagnala. Ob spremembi ritma se faza **postavi znova** na
> glavno dobo, tudi če perioda ostane ista.

**Izmerjeno na stari poti:** 209 od 919 menjav na glavni dobi = **22,7 %**.
Standardna napaka je ~1,4 %, torej je to 1,6 sd od naključnih 25 % —
**nerazločljivo od naključja**, in daleč od ~50 %, ki bi jih dala pravilno vezana
faza pri koraku 2. Več od tega trditev ne pove.

> **Omejitev, ki gre zraven:** telemetrija razdelitve po posamezni menjavi nima.
> Sklep, da sta pokvarjeno sidranje in fazna varovalka **dva ločena mehanizma**,
> stoji na korelaciji čez šest segmentov — delež parkov se giblje 20–77 %,
> delež na glavni dobi ostane 18–29 % brez zveze — in je zato **delovna
> resnica, ne dokaz.** §11.6 doda polje, ki to razsodi dokončno.

### 6.2.3 Pas udobne hitrosti je merilo za IZBIRO koraka — in meri se PO varovalkah

Korak ni privzeta vrednost, ampak posledica pravila: **vidna hitrost menjav naj
leži v udobnem pasu, predlog 0,5–1,5 menjave/s**, in korak se izbere tako, da jo
tja postavi.

Pravilo pasu **obstaja** (`strideForBpm`), a cilja na `beat × stride ∈ [520, 600] ms`,
kar je **1,67–1,92 menjave/s** — dvakrat do trikrat nad želenim pasom.

In kar pride na zaslon, ni to:

| segment | nominalno pri koraku 2 | **dejansko** |
|---|---|---|
| 146 BPM | 1,22/s | **0,63/s** |
| 132 BPM | 1,10/s | 0,70/s |
| 103 BPM | 0,86/s | 0,65/s |
| 93 BPM | 0,77/s | 0,54/s |
| 87 BPM | 0,72/s | 0,71/s |

> **Kadenca, ki jo gledalec vidi, ni kadenca, ki jo pravilo izbere.** Pravilo
> izbere ~1,8/s, varovalke zavržejo dve tretjini, in kar ostane pristane v
> udobnem pasu **po naključju** — z neenakomernostjo kot ceno.
>
> **Zato se pas meri na DEJANSKI hitrosti po vseh varovalkah, nikoli na
> nominalni.** Nominalna številka opisuje namen, ne slike.

Posledica za §6.6: ko fazne varovalke v mreži ni, nominalna in dejanska hitrost
sovpadeta — in šele takrat je pas mogoče uglasiti.

#### 6.2.3-a Izmerjeno čez vse gradivo, 15. 9. 2026

Prvič izmerjeno na petih sejah z mero, 973 oken, razrezano po `dbpm`:

| razred | doba | korak | nominalno | **vidno** | vidno/nominalno | **dob na menjavo** | parkirano |
|---|---|---|---|---|---|---|---|
| < 100 | 654 ms | 1 | 654 ms | **2083 ms** | 3,19× | **3,19** | 37,4 % |
| 100–130 | 519 ms | 2 | 1037 ms | **1562 ms** | 1,51× | **3,01** | 40,1 % |
| 130–160 | 423 ms | 2 | 846 ms | **1351 ms** | 1,60× | **3,19** | 40,3 % |
| > 160 | 324 ms | 2 | 648 ms | **1282 ms** | 1,98× | **3,96** | 40,1 % |

**Pravilo §6.2.3 je s tem potrjeno na terenu:** pas se ne meri pred varovalkami.
Nominalni razmik iz `strideForBpm` (pas 560 ms, histereza 40) je 648–1037 ms;
kar gledalec vidi, je 1282–2083 ms.

**Ena sama varovalka nosi skoraj vse.** Po razlogih, 973 oken:

| razlog | kaj je | zavrženih |
|---|---|---|
| **`pg`** | fazna varovalka sredi dobe — menjavo parkira na naslednji rob mreže | **3856 (98,8 %)** |
| `abs` | absolutno dno 334 ms | 105 (2,7 %) |
| `up` | `ucm` degradira v pulz | 41 |
| `rf`, `rfp`, `gc` | refraktorni pas, pulzna različica, coast | **0** |

Delež parkiranega je **40 % v vseh štirih razredih** — ne raste s tempom, kot je
prej kazalo: prej izmerjenih 20 % pri 86 BPM in 72–77 % pri 132–146 je bilo na
drugem gradivu in drugi verziji, in po §13-a s temi številkami ni primerljivo.

**Popravek moje prejšnje trditve.** Rekel sem, da je kadenca »skoraj neodvisna od
tempa, ~1,2 s«. Natančneje: v milisekundah se giblje 1282–2083 (razpon 1,6×), v
**dobah** pa 3,0–4,0 (razpon 1,3×) — torej je bližje konstanti v **dobah** kot v
milisekundah. Oblika napake je: **korak 2 z 40 % parkiranja da ~3,3 dobe**, in
razred < 100 dobi korak 1, a vseeno 3,19 dobe, kar pomeni, da tam parkiranje
poje več, kot ga `blocks` pove.

**Scenarij B — korak po TAKTU** (≤ 130 BPM dve dobi, nad tem štiri), z istim 40 %
parkiranjem:

| razred | nominalno | po varovalkah | menjav/s (danes → B) |
|---|---|---|---|
| < 100 | 2 dobi | **3,2 dobe** (2090 ms) | 0,48 → 0,48 |
| 100–130 | 2 dobi | **3,3 dobe** (1731 ms) | 0,64 → 0,58 |
| 130–160 | 4 dobe | **6,7 dobe** (2835 ms) | 0,74 → 0,35 |
| > 160 | 4 dobe | **6,7 dobe** (2162 ms) | 0,78 → 0,46 |

Torej: korak po taktu naredi kadenco **muzikalno poravnano, a počasnejšo** — pri
130+ za polovico. Sam po sebi ne odpravi občutka izpuščanja; odpravi ga šele
skupaj z zmanjšanjem parkiranja, ker je 40 % tisto, kar iz dveh dob naredi 3,3.

Brez izvedbe. Odločitev je lastnikova.

### 6.4 Tabela situacij v DJ setu

| Situacija | Kaj mreža naredi | Vidno? |
|---|---|---|
| Beatmatchan crossfade | **nič** — tempo in faza nespremenjena | ne |
| Pitch fader ±2 % | slew | ne |
| 126 → 130 postopno | slew, morda stride na meji takta | ne |
| 87 → 174 (pol/dvojni) | tempo ostane, spremeni se stride | ne |
| Trd rez 128 house → 174 DnB | prelom: coast → reset → re-anchor v 2 taktih | en interval, poravnan z rezom |
| Spinback, rewind, stutter | ignorira | ne |
| Acapella čez beat | `COAST` | ne |
| MC na mikrofonu | `COAST`, nato `COAST_STALE` | ne |
| Silence drop | coast 1,5 s, nato `HOLD` | barva obstane — pravilno |
| Swing / shuffle | neenakomerne so osminke, ne biti | ne |
| Živ bend, tempo drsi | slew, neprekinjeno | ne |
| Bend se ustavi med skladbama | `HOLD`, nato sveže sidro | ne |
| Dva odra na festivalu | glasnejši zmaga; ob dvoumnosti `COAST` | ne |
| Občinstvo ploska v ritmu | mreža se lahko zaklene na ploskanje — sprejemljivo | ne |

---

## 7. Čas, ura in življenjski cikel — **največja luknja v v2**

v2 je predpisal "vse iz `SyncedClock`", ni pa povedal, kaj se zgodi, ko se telefon
uspava, zamenja avdio pot ali izgubi mikrofon. Vsaka od teh stvari premakne sidro.

### 7.1 Ura

```
SyncedClock.nowUs() = monotonicUs + offsetUs
```

| Zahteva | Vrednost |
|---|---|
| Osnova | **monotona** ura (`Stopwatch` / `SystemClock.elapsedRealtimeNanos`) |
| `DateTime.now()` | dovoljen **samo** za omrežno korelacijo z gostom, nikoli za mrežo ali render |
| Ocena odmika | mediana zadnjih **9** meritev (odporna na en zakasnjen paket) |
| Uveljavljanje odmika | slew **≤ 2 ms/s**, nikoli skok |
| **Rezidualna razpršenost po korekciji** | **< 20 ms** med napravami. To je proračun, ne meritev — glej §13 za to, kaj iz njega sledi |
| Prepoved | popravek ure v oknu **±100 ms** okoli tika |
| Zaznava preskoka | če `monotonicUs` skoči za > 2 s naenkrat, obravnavaj kot `suspend` (§7.2) |

### 7.2 Življenjski cikel aplikacije

| Dogodek | Kaj naredi mreža |
|---|---|
| Aplikacija gre v ozadje | mreža teče naprej, če foreground service drži mikrofon; sicer zamrzni |
| Vrnitev iz ozadja / zaslon nazaj | **preveri starost epohe.** Če je `now − lastAudioUs > 5 s`: nova epoha z re-anchorom. Če manj: nadaljuj obstoječo |
| Zaslon ugasne | render ustavi, mreža teče naprej; ob prižigu barva takoj pravilna (čista funkcija) |
| Klic / avdio fokus izgubljen | `HOLD`, epoha zamrznjena. Ob vrnitvi fokusa: nova epoha |
| Druga aplikacija vzame mikrofon | isto kot zgoraj |
| **Zamenjava avdio poti** (BT slušalke, USB, priklop) | **`captureLatency` se spremeni** ⇒ obvezno ponovno meri in ustvari novo epoho. Brez tega mreža obvisi 50–200 ms mimo |
| Termalno dušenje | mreža nespremenjena, render lahko pade na 30 fps, svetlost pada |
| Battery saver | isto — **časovnica se nikoli ne spreminja zaradi baterije**, samo svetlost in fps |
| Doze / aggressive OEM killer | foreground service; ob vrnitvi kot "vrnitev iz ozadja" |
| Posodobitev aplikacije med dogodkom | nova seja, sveže sidro |

> **Splošno pravilo, katero stanje se na preskok ure sploh odzove.** Tabela zgoraj
> pove, *kaj* narediti, ne pa *komu*. Odgovor ni »preskok ure vedno re-anchora«:
>
> **Popravek ure je potreben tam, kjer obstaja načrtovana prihodnost, ki je zdaj
> napačna. Kjer je ni, ni česa popravljati.**
>
> | Stanje | Načrtovana prihodnost | Ob preskoku / spremembi poti |
> |---|---|---|
> | `GRID_LOCK`, `GRID_COAST`, `GRID_COAST_STALE` | tiki naprej v času | **re-anchor**, nepripet: staro sidro je natanko tisto, kar je narobe |
> | `HOLD` | nobene — enkratna epoha, zmrznjena barva | **nič** |
> | `ATTACK` | nobene — zaporedje enkratnih epoh | **nič**; sprememba zakasnitve vpliva šele na naslednji napad, prek `leadUs` |
>
> Isto pravilo velja tudi zunaj ure: kjer ni naročenega tika, ni kaj premikati.

**Pravilo:** baterija, toplota in svetlost smejo spreminjati **samo svetlost in fps**.
Nikoli intervala, nikoli stride, nikoli sidra. Ta ločnica mora biti vidna v kodi.

> **G-17 — danes kršeno.** `setRuntimeQualityMultiplier`
> (`visualizer_effects.dart:1404-1419`) množi `_gapFloorLockedMs`,
> `_gapFloorSearchingMs` in `_strongMinGapMs` z 1,0 / 1,5 / 2,5 glede na baterijo in
> termalno stanje ob začetku seje. Telefon s prazno baterijo je torej **izven ritma
> množice** — v skupinskem načinu to pomeni napravo, ki menja po svojem. Popravek v
> fazo 4.
>
> **Posledica za meritve, ki velja že zdaj:** vsako izhodiščno merjenje razmikov je s
> stanjem baterije onesnaženo. `swap_interval_cv` segmentiraj po `battery_level`
> (`QUERIES.md` Q9), sicer primerjaš dve različni predstavi kot eno.

---

## 8. Skupina in omrežje

### 8.1 Načelo: skladnost pred točnostjo

Množica, kjer so **vsi** 40 ms pozni, izgleda popolno.
Množica, kjer je polovica točna in polovica 40 ms zamaknjena, izgleda pokvarjeno.

Zato: ko je gost prisoten, naprava **vedno** sledi gostovi epohi, tudi če lokalni
mikrofon meni drugače in tudi če je ocena odmika ure nepopolna. Lokalni `GridEngine`
teče naprej v senci, a ne riše.

### 8.2 Pravila

| Situacija | Ravnanje |
|---|---|
| Epoha prejeta | sprejmi, če `id > trenutni`; sicer zavrzi |
| Epoha z `anchorUs` v prihodnosti | uveljavi ob `anchorUs`, ne takoj |
| Pozen pridružitelj | dobi trenutno epoho ob `joinAck` — takoj pravilna barva |
| Ponovna oddaja | vsaka epoha 3× z 15 ms zamika + periodično vsakih 500 ms |
| Izguba gosta < 10 s | **ne delaj nič** — epoha teče naprej, nihče ne opazi |
| Izguba gosta > 10 s | preklopi na lokalni `GridEngine`, a **nadaljuj obstoječo epoho**, dokler zvok ne zahteva nove. Brez vidnega skoka |
| Gost se vrne | njegov `id` je višji ⇒ prevzame; če se tempo ujema, je prehod neviden |
| Dva gosta (razcep omrežja) | zmaga višji `id`; ob izenačenju višji `deviceId` |
| Odmik ure negotov > 30 ms | vseeno sledi gostu (§8.1) |
| Indeks bi šel nazaj (jitter ure) | **forward-only varovalka** — indeks se nikoli ne zmanjša |

**Napaka, ki jo je treba popraviti:** danes klient po 30 s ostane v `followerMode` in
obstane na eni barvi (Q-4 iz analize). Zgornja tabela to odpravlja.

### 8.3 Izbira gosta

Gost naj bo telefon, ki najbolje sliši. Dodaj v UI: priporočilo, da je gostiteljska
naprava blizu miksete ali PA, in prikaz kakovosti signala (`clarity`, `tempoConf`),
da organizator vidi, ali je dobro postavljena.

---

## 9. Zvok: da telefon "sliši" bolje

| Problem | Ukrep |
|---|---|
| AutoGain splošči dinamiko | detekcija naj uporablja **relativni flux po pasovih**, ne absolutne glasnosti |
| Bass-veto ubije beate pri klavirju/akustiki | veto velja **samo, ko mreža ni zaklenjena**; v `GRID_LOCK` ga ignoriraj |
| Zadržani toni s tremolom/swellom | napad = vrh z vzponom in padcem, ne plato (§4.3) |
| Odboji v dvorani (dvojni onset) | dedup 70 ms |
| Rokovanje, veter, žep | visokopasovni filter > 80 Hz + veto iz pospeškomera |
| Klipanje mikrofona pri močnem PA | zaznaj nasičenje ⇒ `confidence` dol ⇒ `COAST`, ne napačen zaklep |
| Oktavna dvoumnost | `AccentProfile` + preferenca 500 ms (§5.3) |
| En sam tempo kandidat | avtokorelacija / comb filter za **3 kandidate**, izbor po skladnosti čez 4 takte |
| Sub-bass FFT teče ~15 Hz | dovolj za tempo, premalo za fazo — za fazo širokopasovni OSF (hop 10,67 ms) |
| Zunanji vir tempa (CDJ, Ableton Link) | `setExternalClock(bpm, downbeatUs, confidence)` povozi mikrofon; zaklep je trenuten |

**Zlato pravilo:** za zaklep potrebujemo nekaj sekund dobrega zvoka, potem lahko coastamo
minute. Vsa energija gre v **zanesljivost zaklepa**, ne v detekcijo vsakega bita.

### 9.1 Odboji v dvorani — 70 ms drži

Vprašanje je bilo, ali dedup 70 ms ujame odboj, ki ga dvorana doda k direktnemu zvoku.
Izmerjeno s sintetiziranim sobnim odzivom (`--room`, geometrija po metodi zrcalnih virov,
odboj = dodatna pot / 343 m/s):

| soba | tla | strop | stranska stena | **zadnja stena** | > 70 ms? |
|---|---|---|---|---|---|
| mali prostor (4 m) | 4,0 ms | 7,3 ms | 8,3 ms | **23,3 ms** (−18 dB) | ne |
| klub (8 m) | 3,3 ms | 6,1 ms | 14,4 ms | **46,6 ms** (−21 dB) | ne |
| dvorana (22 m) | 2,3 ms | 4,5 ms | 37,8 ms | **128,3 ms** (−25 dB) | **DA** |

Meja je pri razdalji do zadnje stene ~12 m. Klub je pod njo, dvorana čez.

**Kljub temu 70 ms ostane in okna ne podaljšujemo.** Razloga sta dva:

1. Z absolutnim dnom 0,25 (§4.3) **nobena soba ne proizvede druge zaznave**. Odboj je
   18–25 dB pod direktnim zvokom in normalizirani OSF, ki ga ustvari, je pod dnom.
   Izmerjeno: en izoliran udarec da 1 zaznavo v vsaki od treh sob.
2. Daljše okno bi bilo **škodljivo**. 128 ms je pri 117 BPM šestnajstinka — pravi
   glasbeni dogodek. Okno, ki lovi odboj, požre hitre note.

**Odboj od zadnje stene je problem praga, ne problem časovnega okna.** Dedup 70 ms
ostane za zgodnje odboje (tla, strop, stranske stene — vsi pod 40 ms v vseh treh sobah),
kjer je res dvojni onset istega dogodka.

---

## 10. Render

| Zahteva | Vrednost |
|---|---|
| Frekvenca | vsync (60/120 Hz) v `ATTACK`, `LOCK`, `COAST`, `COAST_STALE` |
| Idle throttle na 4 fps | dovoljen **samo** v `HOLD` |
| Izris menjave | ob prvem okvirju `≥ tSwap`. **Nikoli pred njim.** Zamuda do 1 okvirja (8–16 ms) je sprejemljiva, prehitevanje ni |
| Izpuščen okvir | menjava se izriše z zamudo, mreža se **ne** popravlja |
| Sprememba osveževanja (120 → 60) | brez vpliva na mrežo |
| Barva | `colorAt(tRenderUs)` — ne predpomnjena vrednost iz `onAnalyzedAudio` |

**Preveri prvo:** `_idleRepaintIntervalUs = 250000` pri `EffectStyle.basic`. Če se
uporablja med glasbo, se menjave kvantizirajo na 250 ms in to samo po sebi pojasni
celotno neenakomernost.

### 10.1 Zakasnitev

```
tRender = tSwap − leadUs
leadUs  = captureLatency + analysisLatency + renderLatency + panelLatency
```

| Zahteva | Vrednost |
|---|---|
| `leadUs` vir | **meritev**, ne konstanta. Vklopi `se_lat_cal_enabled` (loopback kalibracija že obstaja) |
| Ponovna meritev | ob vsaki zamenjavi avdio poti (§7.2) |
| Rezerva | kjer kalibracija ni mogoča, tabela po razredu naprave; privzeto 60 ms (današnja vrednost) |
| Verifikacija | kamera 240 fps, p95 `|tMenjave − tBita|` < 30 ms |

---

## 11. Varnost in palete

### 11.1 Trde meje (nespremenjene iz v1 §11)

| Pravilo | Vrednost |
|---|---|
| Največ bliskov | **3 v katerikoli 1 s** (WCAG 2.3.1) |
| Minimalni interval | 334 ms, v kodi, neizklopljiv |
| Nasičena rdeča | `R/(R+G+B) ≥ 0.8` se ne sme utripati |
| PWM / osvežitev | izven 3–30 Hz |
| `FlashLimiter` | zadnji korak verige, za vsemi efekti in za drsnikom svetlosti |

Pri `kMinIntervalMs = 600` je najhitrejša menjava 1,5 Hz. `FlashLimiter` v osnovnem
efektu **nikoli ne bi smel sprožiti**. Če se sproži, je to napaka mreže — logiraj in
preišči, ne obravnavaj kot normalno delovanje.

### 11.2 Če limiter vseeno blokira

Blokirana menjava pomeni, da indeks teče naprej, prikazana barva pa ne. Posledica je
ena podvojena dolžina intervala, nato se samo popravi. **Ne poskušaj dohitevati** —
dohitevanje bi proizvedlo ravno burst, ki ga preprečujemo.

### 11.3 Pravila za palete — novo

Dve pravili, ki izhajata iz merjenih vrednosti v analizi:

```
1. OBE barvi:  HSV V >= 0.85     — telefon mora dejansko svetiti
2. |ΔL| <= 0.45                  — razlika relativnih luminanc (WCAG sRGB)
```

Presoja obstoječih palet:

| Paleta | ΔL | V obeh | Presoja |
|---|---|---|---|
| Barça `#004D98`/`#A50044` | 0,008 | 0,60 / 0,65 | ⚠ zelo temni — telefon komaj sveti |
| Surf `#FF7A00`/`#00BFFF` | 0,093 | 1,0 / 1,0 | ✅ |
| Glam `#FF00C0`/`#FFD000` | 0,413 | 1,0 / 1,0 | ✅ |
| Rush `#FF1060`/`#00EAB0` | 0,395 | 1,0 / 0,92 | ✅ |
| Volt `#CCFF00`/`#9B59FF` | 0,630 | 1,0 / 1,0 | ❌ presega ΔL |
| **Mono `#000000`/`#FFFFFF`** | 1,000 | 0,0 / 1,0 | ❌❌ **odstrani** — črna pomeni ugasnjen telefon, kar je v svetlobni predstavi nesmisel, in hkrati največji možni blisk |

#### 11.3-a Mono je izjema — odločitev lastnika, 14. 9. 2026

Mono je **spet `#000000`/`#FFFFFF`**. Zamenjava iz 13. 9. (hladna bela proti topli
beli) je bila po lastnikovi sodbi »grda in neprimerna«, in črno-bela je natanko
tisto, čemur je ta paleta namenjena.

| | vrednost | pravilo |
|---|---|---|
| ΔL | **1,000** | strop 0,45 — **izjema** |
| V temne barve | **0,0** | dno 0,85 — **izjema** |

**Kaj še vedno ščiti gledalca in se ne sme rahljati:** invarianta 2 drži menjave
najmanj **334 ms** narazen, kar je meja treh bliskov na sekundo iz WCAG 2.3.1, in
§11.4 (zmanjšano utripanje) jo za tistega, ki to potrebuje, še razpolovi. Strop
0,45 je bila **naša lastna rezerva nad standardom**, ne standard.

**Izjema je ena in ostane ena.** Test 27 izpusti Mono; test **27b** preveri, da je
seznam izjem dolg natanko eno ime — izjema, ki se širi, ni izjema, ampak izbrisano
pravilo.

Črna je **čista `#000000`**: na OLED zaslonih so to ugasnjeni piksli, kar je
najbolj črno, kar telefon zmore. `ColorSafety` spodnjega roba nikoli ne dviguje
(obrezuje samo vrh, zato se bela izriše pri 245), §18.6-a pa ohrani izrisano
barvo kot paletno, bit za bitom.

Priporočilo (ostaja za ostale): Mono odstrani ali zamenjaj črno z globoko modro (`#101840`).
Volt uravnotež — zamenjaj `#CCFF00` z nekaj temnejšim (`#9BC400`, ΔL pade pod 0,45).
Barça je brand paleta; če ostane, zvišaj V obeh barv.

**Custom paleta:** validacija ob izbiri, ne ob vsakem okvirju. Zavrni `R/(R+G+B) ≥ 0.8`,
zavrni `V < 0.85`, opozori pri `|ΔL| > 0.45`.

### 11.4 Način "zmanjšano utripanje" (dostopnost)

Naiven pristop (podvoji interval) razsinhronizira napravo z množico.
Pravilno: naprava ostane v isti epohi in **menja barvo vsak drugi tik**.
Ostane usklajena, le pol počasnejša. Dodatno: `|ΔL|` se zmanjša z zmehčanjem obeh barv
proti skupni srednji svetlosti.

Izvedeno kot branje, ne kot druga epoha:

```dart
barvaJeB(t) = ((floorDiv(epoha.swapIndexAt(t), 2) + epoha.parity) & 1) != 0
```

Epoha, sidro in interval so **isti kot pri vseh drugih** — spremeni se samo, kako
se iz indeksa dobi barva. Naprava s tem ostane na isti mreži kot množica; en telefon
v svojem ritmu je bolj opazen kot en telefon pri polovični hitrosti.

---

### 11.6 `swap_bar` — števec brez PORAZDELITVE ne loči dveh mehanizmov

§6.2.2 je izmeril 22,7 % menjav na glavni dobi. Dva mehanizma bi to lahko
proizvedla, in telemetrija ju ni mogla ločiti:

1. sidranje ne deluje (§12.6: `se_color_anchor_fold_ms` ga pri <= 100 BPM izniči)
2. fazna varovalka parkirano menjavo odda znova na naslednjem robu mreže — in
   tam ni več glavna doba

Šest-segmentna korelacija je rekla »dva ločena mehanizma«, kar je verjetnost,
ne najdba.

> **Pravilo (§13.4 na kadenco).** Dogodek brez svojega **položaja** je prav tako
> nemerljiv kot dogodek brez svoje velikosti. Vsaka menjava zapiše **dobo v
> taktu**, in ločeno za parkirane in neparkirane.

```
swap_bar      [n0, n1, n2, n3]   neparkirane, po dobi v taktu
swap_bar_pg   [n0, n1, n2, n3]   parkirane
```

Pravilno sidran korak 2 da vse v reži 0 in 2 polja `swap_bar`. Če je `swap_bar`
sidran in `swap_bar_pg` ploska, sidranje **deluje** in ga uniči varovalka; če sta
ploski obe, sidranje **nikoli ni delalo**. Ena seja razsodi.

Poročano iz **enega** mesta — tam, kjer se barva potrdi — da nobena pot ne more
prispevati k števcu, ne da bi prispevala k porazdelitvi.

### 11.5 Varovalka, ki pokriva ENO od več risalnih poti, ni varovalka

`FlashLimiter` je stal v `VisualizerPainter`, pred klicem `effect.paint`. Tam
vidi **paletni par** in nič drugega. Preverjal je torej menjavo barve, in bil
slep za vse, kar `SwapEffect.paint` z barvo naredi **potem**:

| Pot | Kaj naredi z barvo | Ali jo je varovalka videla |
|---|---|---|
| menjava A/B | `base = _showingA ? a : b` | da |
| svetlostni pulz | `lerp(base, bela, pulz × se_pulse_gain)` | **ne** |
| skupinsko prelivanje | `lerp(a, b, mix)` + `brightenPreservingSaturation` | **ne** |

Pulzna pot je pri tem **edina brez lastnega dna**: `_commitUnifiedSwap` gre skozi
absolutno dno 334 ms, `_commitUnifiedPulse` pa **ne** — njegova edina zapora je
udarna refraktorna doba, ki velja **samo ob zaklenjeni uri**. Na nezaklenjeni uri
pulzna pot nima nobene omejitve hitrosti.

Danes je tiha samo zato, ker je `se_pulse_gain = 0`. To je **remote ključ**: ena
vrstica v eni tabeli jo oživi (§12.6).

> **Pravilo.** Varovalka stoji na **zadnji skupni točki pred izrisom**, meri
> **dejansko vrednost**, ki bo narisana, in šteje **vse** poti. Dna na
> posameznih poteh smejo ostati kot **optimizacija**; jamstvo niso več.

Izvedeno kot `SwapEffect.drawGate` — en šiv, skozi katerega gre vsako polnjenje
zaslona skupaj z oznako poti (`swap`, `pulse`, `grp`).

**Izmerjeno (`test/features/visualizer/draw_gate_test.dart`), zelena podlaga,
`fl_delta_l = 0,10`, 4 sekunde:**

| `se_pulse_gain` | hitrost pulzov | brez šiva | s šivom |
|---|---|---|---|
| 0,60 (največ, kar dovoli omejitev) | 5,0 Hz | **20 bliskov** = 5,0/s | 13 = 3,25/s |
| 0,60 | 4,0 Hz | 16 | 13 |
| 0,60 | 3,3 Hz | 13 | 12 |
| 0,60 | 2,5 Hz | 10 | 10 (nedotaknjeno) |
| 0,30 | 6,0 / 5,0 / 4,0 / 3,3 Hz | **0** | 0 |
| 0,30 | 2,5 Hz | 10 | 10 |

Dve stvari iz te tabele:

1. **Pri `se_pulse_gain = 0,30` kršitve ni pri nobeni hitrosti.** VSM (drži
   150 ms, `decayK = 5,5`) med pulzi ne pade dovolj globoko, da bi nastal
   *blisk*; nad 3,3 Hz zaslon sedi na **dvignjenem platoju**, kar po WCAG ni
   blisk. To je **najdba, ne jamstvo**: velja za to ojačanje, ta zaton in to
   barvo, ta trije pa so vsi remote.
2. **Pri 0,60 — kar en zapis v bazo lahko naredi — je kršitev takojšnja.**

Pod dovoljeno hitrostjo šiv **ne spremeni ničesar** (10 → 10). Varovalka, ki
reže tudi tisto, kar je dovoljeno, duši efekt, in mandat proti zamrznitvi je
razlog, zakaj to šteje.

## 12. Konfiguracija — lekcija iz `basic_*`

V analizi je bilo ugotovljeno, da `BasicShow` nikoli ni deloval, ker **stolpcev v bazi
ni bilo** in je `applyRemoteConfig` tiho ničesar ne prebral. Isto se je zgodilo z
`se_beat_refractory = 0`, ki je tiho izklopil edino varovalko.

Tri pravila, ki to preprečita za vedno:

1. **Privzete vrednosti živijo v kodi.** Baza samo povozi. Manjkajoč stolpec nikoli ne
   sme izklopiti funkcije — mora pustiti kodni privzetek.
2. **Ob zagonu preveri prisotnost.** `GridEngine.applyRemoteConfig` naj zabeleži, kateri
   pričakovani ključi so manjkali, in to pošlje v telemetrijo. Tiho manjkanje je prepovedano.
3. **Varnostni parametri niso remote.** `kAbsMinIntervalMs`, prag nasičene rdeče in
   `FlashLimiter` so `const` v kodi. Remote lahko naredi sistem samo **bolj** konzervativen,
   nikoli manj.

Ključi za `GridEngine`:

| Ključ | Privzeto | Območje | Remote? |
|---|---|---|---|
| `grid_enabled` | false (dark launch) | bool | da |
| `grid_min_interval_ms` | 600 | 400–1200 | da |
| `grid_tempo_slew_bpm_s` | 2.0 | 0,5–8 | da |
| `grid_phase_corr_frac` | 0.04 | 0,01–0,10 | da |
| `grid_reanchor_cooldown_ms` | 10000 | 4000–30000 | da |
| `grid_coast_stale_ms` | 30000 | 10000–120000 | da |
| `grid_rupture_signals` | 2 | 2–3 | da |
| `kAbsMinIntervalMs` | **334** | — | **ne** |

---

### 12.4 Vsak remote ključ ima test, ki dokazuje, da ga kdo BERE

Tri generacije iste lekcije, in tretja je najhujša, ker vsi obstoječi mehanizmi
rečejo, da je vse v redu:

| Kaj se zgodi | Primer | Kaj ujame |
|---|---|---|
| stolpca **ni** | `basic_*` | `remote_cfg.miss` |
| stolpec je, vrednost **0** | `se_beat_refractory = 0` | pregled konfiguracije |
| stolpec je, **dostavljen**, in **nihče ga ne bere** | `grid_min_interval_ms` | **nič** |

`miss` dokazuje **dostavo**, ne **uporabe**. Ključ, ki pride in ga nihče ne
prebere, mu je po konstrukciji neviden.

> **Pravilo.** Vsak remote ključ ima **en test**, ki ga nastavi na **ne-privzeto**
> vrednost in trdi o **opazljivi razliki**. Če take trditve ni mogoče napisati,
> je ključ bodisi **neuporabljen** bodisi **neopazljiv** — in oboje se **zapiše**,
> ne domneva (§14.-1a).

To je §14.-1, prenesen na konfiguracijo: **ključ, ki ga je mogoče nastaviti na
vrednost, ki ne spremeni ničesar, je prazen zelen test v drugi obliki.**

Poleg tega: kjer vrednost živi na **obeh** straneh — v kodi kot konstanta in v
migraciji kot stolpec — to trdi test. Ujemanje **imen** ne zadošča; dve strani se
lahko strinjata o `grid_phase_corr_frac` in razhajata o tem, koliko je.

### 12.5 Stolpec, dodan PREJ, kot ga koda rabi

Metoda, ne naključje. Stolpec, ki obstaja pred kodo, prisili preverbo **poti do
konca** namesto preverbe **imena**: nekdo mora vprašati, kaj to vrednost prebere,
in tam se pokaže, če je ne prebere nihče.

`grid_min_interval_ms` je bil natanko tak primer — brez stolpca, dodanega
vnaprej, bi manjkajoče ožičenje ostalo skrito do stopnje C, kjer bi se kazalo kot
»mreža ne upošteva nastavitve intervala« in bi ga iskali v **motorju**, ne v
posredovanju.

Nasprotna smer je nevarna: **koda, ki čaka na stolpec, je funkcija, ki tiho nikoli
ne teče** (§12.2).

### 12.6 Privzetek v kodi je EDINA zagotovljena vrednost

Konfiguracija je **izboljšava, ne pogoj.** Gradnja brez poverilnic ne pogreša
ničesar in ne prijavi ničesar: `miss` dokazuje dostavo **ključa**, ne dostave
**konfiguracije kot take**. Ključa, ki ga ni s čim primerjati, ni mogoče
pogrešati.

> **Pravilo.** Za vsak remote ključ velja vprašanje: **če konfiguracija nikoli
> ne pride, ali je ta vrednost tista, ki jo hočem?** Če ne, privzetek v kodi je
> napačen — ne stolpec.

**Revizija, opravljena 13. 9. 2026.** 327 različnih ključev, ki jih moduli
razčlenjujejo iz `cfg`. Razdelitev:

| Skupina | Koliko | Ali vprašanje grize |
|---|---|---|
| številski pragovi (`*_ms`, `*_frac`, `*_thresh`, …) | 287 | **Ne.** Privzetek je *ista* uglašena številka, ki jo hočemo; stolpec obstaja za A/B, ne za pravilnost |
| stikala, privzeto `false` (temni zagon) | 25 | **Ne**, z eno izjemo: kadar je »izklopljeno« samo po sebi nevarno |
| stikala, privzeto `true` | 8 | **Ne po sebi**, a 7 od 8 ima v bazi `null` — torej je privzetek v kodi **trajno** dostavljena vrednost, ne rezerva |
| **našlo se: privzetek ≠ tisto, kar hočemo** | **2** | popravljena, glej spodaj |

#### Dva popravka

| Ključ | Privzetek prej | Varen? | Zdaj |
|---|---|---|---|
| `se_pulse_gain` (`_pulseGain`) | **0,30** | **NE** — krši §18.6-a ob zagonu: izrisana barva postane `lerp(paleta, bela, t)`. Izmerjeno na 1.6.0+42, `t` do 0,27 | **0,0** |
| `fl_enabled` (`FlashLimiter._enabled`) | **false** | **NE** — varovalka proti fotoobčutljivosti je odsotna natanko v gradnji, ki je nihče ne gleda | **true** |

`fl_enabled` je nameščena **obrnjeno** glede na pravilo temnega zagona, in to je
edini modul, kjer je to pravilna smer. Ostalo pravilo drži: `fl_enabled = 0` je
na **vseh** vrsticah `dsp_version_config`, torej se v terenskem vedenju **ni
spremenilo nič** — odpadel je samo primer, ko varovalke sploh ni.

Oba popravka imata test, ki se je **enkrat pokazal rdeč iz pravega razloga**
(§14.-1): `test/features/visualizer/default_safety_test.dart`.

#### 12.7 Trditev o konfiguraciji mora priti iz VRSTICE, nikoli iz privzetka

Obrnjena smer §12.6. Tam je pravilo: **privzetek v kodi je edina zagotovljena
vrednost** — zato mora biti pravilen. Tu je pravilo o **govorjenju**: kaj v
resnici teče na flotni napravi, pove **samo vrstica v `dsp_version_config`**.

Zgodilo se je 15. 9. 2026: zapisal sem »`bex_tempo_src` je v bazi še vedno 0« in
lastniku predlagal, naj ga prižge. Vrstica za 1.6.2 je bila **1** — že pred sejo
`59518c62`. Nisem prebral vrstice; prebral sem **kodni privzetek** in migracijo,
ki sem jo sam napisal, in ju izgovoril kot stanje flote.

**Dokaz je bil v istem sporočilu.** `src_bex = 0,992` pomeni, da je mera bila vir
v 99 % okvirjev — kar je mogoče **samo**, če je `bex_tempo_src = 1`. Meritev je
mojo trditev ovrgla, preden sem jo izrekel, in tega nisem opazil.

> **Pravilo.** Vsaka trditev o tem, kaj je vklopljeno, se opre na **poizvedbo v
> vrstico**, ne na privzetek, ne na migracijo, ne na spomin. Če poizvedbe ni, se
> reče »nisem preveril«, ne številke.

Sorodno v projektnem spominu: »Config notes lie — read the column value« in
»napačna vrstica: verzija iz APK-ja izbere vrstico, ne pubspec«. Ista družina,
tretjič.

#### Konfiguracija sme UGLAŠEVATI pravilo, ne UGASNITI ga

Tretji primer iste družine, in prvi, kjer je smer obrnjena: ne privzetek, ki je
nevaren, ampak **vrednost iz baze, ki tiho izklopi mehanizem, ki bi s kodnim
privzetkom delal.**

```dart
int anchorMinStrideFor(double bpm) {
  if (_colorAnchorFoldMs <= 0 || bpm <= 0) return _colorAnchorMinStride;  // 2
  return (60000.0 / bpm) < _colorAnchorFoldMs ? _colorAnchorMinStride : 1;
}
```

| `se_color_anchor_fold_ms` | pri 87 BPM (doba 691 ms) | učinek |
|---|---|---|
| **0,0** (kodni privzetek) | vrne **2** | sidranje na glavno dobo velja |
| **600** (v bazi na 1.6.1) | vrne **1** | `anchoredStrideAllows(minStride: 1)` dovoli menjavo na **vsako** dobo — sidranje je **brez učinka** |

Pri vsakem komadu na ali pod 100 BPM torej `se_color_anchor_downbeat = 1`
**nima nobenega učinka**, čeprav je vklopljen. Izmerjeno se ujema: najnižji delež
menjav na glavni dobi v seji je bil **17,8 %**, v segmentu pri 86,9 BPM.

> **Pravilo.** Konfiguracija sme pravilo, ki ga spec zahteva, **uglaševati** —
> premakniti prag, spremeniti časovno konstanto — ne sme pa ga **ugasniti**.
> Kjer vrednost lahko mehanizem izniči, mora biti to v imenu ključa ali za
> ločenim stikalom, ki se vidi.

#### Kar revizija ni popravila, a je zapisala

`grid_sync_enabled` ima kodni privzetek **`true`** in v bazi **`null`**. To ni
rezerva — to je dostavljena vrednost na vsaki gradnji, in posledica je
zapisana že prej: skupinski način kaže navaden metronom namesto glasbe. Ostaja
odprto, ker ni v obsegu tega popravka; **zapisano je, ne domnevano** (§14.-1a).

#### Zakaj je 287 številskih pragov varnih brez pregleda enega po enem

Ker je pri njih privzetek **po konstrukciji** tisti, ki ga hočemo: to je
uglašena vrednost, zapisana v kodi in v komentarju z meritvijo. Stolpec obstaja,
da jo je mogoče **premakniti** v A/B, ne da bi bila koda brez njega napačna.
Vprašanje §12.6 grize samo tam, kjer se privzetek in želena vrednost
**razhajata** — in razhajata se natanko v dveh primerih: ko je privzetek
**A/B vrednost** (kot `se_pulse_gain`), in ko je »izklopljeno« **samo po sebi
nevarno** (kot `fl_enabled`). Ta dva vzorca sta iskalni obrazec za naslednjič,
ne seznam 327 vrstic.

---

## 13. Telemetrija

Brez teh metrik ne moremo dokazati izboljšave. **Izmeri jih na trenutni kodi, preden
karkoli vklopiš** — potrebujemo izhodišče.

| Metrika | Kaj meri | Cilj |
|---|---|---|
| `swap_interval_cv` | koeficient variacije intervalov v `LOCK`/`COAST` | < 3 % |
| **`grid_jitter_max`** | **največje** odstopanje od nominalnega intervala | **< 25 ms — PRIMARNO merilo** |
| `grid_jitter_p95` | p95 odstopanja | sekundarno; velja **samo pri `swap_gap_n >= 20`** |
| `grid_mode_ratio` | delež časa v vsakem od 5 stanj | — |
| `grid_epoch_rate` | novih epoh na minuto | < 6 |
| `grid_reanchor_count` | trdi re-anchori na sejo | < 10 |
| `grid_rupture_count` | zaznani prelomi | ≈ število skladb |
| `grid_drought` | interval > 1,25 × nominalnega v `GRID` | 0 |
| `swap_burst` (obstaja) | ≥ 3 menjave v 1 s | n ≥ 4 mora biti 0 |
| `fl_blocked` | kolikokrat je `FlashLimiter` blokiral | 0 v `GRID` |
| `swap_path` (obstaja) | izvor menjave | 100 % `grid` |
| `cfg_missing_keys` | manjkajoči remote ključi | 0 |
| `latency_cal_ms` | izmerjena zakasnitev | — |
| `spread_pct` (obstaja) | delež naprav v isti barvi | > 97 % |

**`spread_pct > 97 %` in `< 20 ms` iz §7.1 sta ista zahteva, zapisana dvakrat.**
Dve napravi z rezidualnim odmikom `d` se ne strinjata o barvi natanko `d / interval`
časa, torej:

```
soglasje >= 1 − rezidual / interval
20 ms rezidual, najkrajši interval 667 ms (§5.1)  ⇒  soglasje >= 97,0 %
```

Številki sta se ujeli neodvisno — 20 ms je bilo zapisano v proračunu ure, 97 % kot
telemetrijski cilj — in to ni naključje, ampak ista fizika z dveh strani.
**Nobene od njiju ne spreminjaj brez druge.** Če rezidual naraste na 30 ms, pade
`spread_pct` na 95,5 % in cilj je nedosegljiv, ne glede na to, kako dobra je mreža.

Za primerjavo, kaj velja brez korekcije ure: 80 ms nepopravljenega odmika pri
1000 ms intervalu da natanko 92 % soglasja. Test 25 trdi oboje — izpeljani prag s
korekcijo kot primarno trditev in 92 % brez nje kot dokumentacijo lastnosti.

**Zakaj je `max` primaren, ne `p95`.** Zanima nas najhujše **vidno** odstopanje, in eno
samo 200 ms odstopanje se vidi — p95 ga skrije. Poleg tega nearest-rank p95 **je**
maksimum, dokler okno ne drži vsaj ~20 razmikov: ista številka torej pomeni dve različni
statistiki, odvisno od tega, koliko menjav je okno slučajno vsebovalo. Pri današnjih ~7
razmikih na 10 s okno ne kvalificira nobeno okno.

### 13-c Povprečje dveh odgovorov ni odgovor

Prva seja z mero (`56c7ab48`): štiri števke iz istih oken.

| vir | BPM |
|---|---|
| mera (`bex_bpm`) | **128,4** |
| Dartov detektor (`dbpm`) | **127,8** |
| nativna banka (`nbpm`) | 134,5 |
| **kar je predstava res uporabila** (`avg_bpm`) | **149,3** |

Predstava ni tekla po **nobenem** viru. Tekla je po nečem vmes — po vrednosti, ki
nastane, ker se vir med sejo menja in se rezultati mešajo.

> **Zaključek.** Povprečje dveh odgovorov ni odgovor. **En vir z zadržanjem je
> boljši od dveh z arbitrom, tudi če bi bila oba posamezno boljša od mere** —
> ker uporabnik ne sliši, kateri vir ima prav, ampak sliši **menjavo**.

Izmerjeno (§6.5-g): skoki tempa čez 10 % **25 → 1**, mera vir **98 %** časa.

### 13-d Telemetrijsko polje se izpiše tudi ob ničli

`src_bex` in `bex_take` sta bila pogojena na vrednost **nad nič**. V oknih brez
prevzema ju torej ni bilo — in odsotnost je takrat pomenila **dvoje**: »vrednost
je bila 0« ali »mehanizem sploh ni tekel«. Prva seja z mero je bila zaradi tega
prebrana kot »polj ni«, čeprav sta bila v 135 od 155 oken.

> **Pravilo.** Telemetrijsko polje se izpiše **vedno, ko je mehanizem tekel**,
> tudi ob ničli. Pogojevanje izpisa na »več kot nič« je **prepovedano**.

Isti razred kot §15.32–36: nekaj, kar ni vrednost — tu **odsotnost** — nosi dva
različna pomena hkrati.

**Kar iz tega sledi za zadržanje:** delež (`bex_hold`) ne pove, ali je bilo
zadržanje eno dolgo ali sto kratkih, in samo prvo je okvara. Zato se meri tudi
**`bex_hold_max_s`** — najdaljše neprekinjeno zadržanje v seji. Zadržanje, daljše
od ~20 s med glasbo, ki jasno igra, je nova okvara; meri se, da jo vidimo prej,
kot jo sliši lastnik. Na tem se **ne gradi ničesar**, dokler se ne pokaže.

### 15.38 Varovalka, ki varuje svojo lastno prejšnjo napako

**Kaj se je zgodilo.** Seja `ecdfe899`, 15. 9. 2026. Predstava je tekla pri
**180,8 BPM** dvesto sekund. V istem času je mera (§6.5) govorila **130,0** z
ocenami 0,79–0,87 — najboljšimi cele seje — bila je vir tempa **100 % časa**, in
zliti kandidat `dbpm` je bil **129,7**. Mediana `avg_bpm` cele seje je 128,0,
torej je bilo 130 pravilno od desete sekunde. `dwl_hold` je bil **500–501
okvirjev na okno**, kar je stoodstotno zadrževanje, in `dwl_commit` ni padel do
130. sekunde.

Mehanizem: ob prvem okvirju je `_committedBpm` prazen, zato se **prvi kandidat
vpiše brez vsakega dokaza** — tu je bilo to 181,0 iz nativnega sledilnika. Od
naslednjega okvirja naprej je **pravi tempo izzivalec** in mora premagati
varovalko, ki ščiti vrednost, ki ni dokazala ničesar.

> **Pravilo (§15.38).** Varovalka sme ščititi samo vrednost, ki si je svoje
> mesto **prislužila**. Vrednost, vpisana zato, ker je bilo mesto prazno, ne
> dobi zaščite. Kdor vpiše prvi, sicer dobi varovalko — in varovalka takrat
> sodi kandidata proti **svojemu lastnemu izhodu**, ne proti gradivu.

To je družina »merilo, ki meri samo sebe«, v obliki, ki jo je najtežje opaziti:
varovalka deluje točno tako, kot je napisana, in prav zato drži napako.

### 15.39 Toleranca, širša od polovice razmika med tarčami, ne razlikuje

Metrične tarče razvrščene: 0,5 · 2/3 · 0,75 · 4/3 · 1,5 · 2,0. Dve sosednji
tarči `a < b` imata **nepokrivajoča se relativna pasova** samo, dokler velja

    tol < (b − a) / (b + a)

Za 2/3 in 0,75 je ta meja **5,88 %**. Poslana toleranca je bila **8 %**, zato
sta se pasova prekrivala na [0,690 … 0,720] in je razmerje v tem območju bilo
**hkrati dva aliasa**. Kateri od njiju je dobilo, je odločal vrstni red seznama.

> **Pravilo (§15.39).** Toleranca, širša od polovice razmika med tem, kar naj
> bi razlikovala, ne razlikuje. Meja se **izpelje iz seznama tarč** in se
> preveri s testom, ne vpiše kot številka. Razvrstitev gre na **najbližjo**
> tarčo, nikoli na prvo, ki se ujame.

Ista družina kot zožitev tolerančnega pasu 2 % → 0,5 % (§6.1-a).

**Kar to NE dokaže.** Razmerje te seje, 130/181 = 0,7182, je 4,24 % od 0,75.
Pri toleranci 4 % odpade za **0,24 odstotne točke**. Tako tanka rezerva ni
zdravilo in §15.39 ni utemeljen s to sejo — utemeljen je z geometrijo seznama
tarč, ki velja brez vsake seje. Če bi ga utemeljevali s tem, da »na `ecdfe899`
zdaj deluje«, bi popravili številko namesto mehanizma (§14.-1c).

### 15.40 Vrednost, ki je nihče ne preverja več, ni več dokaz

§15.38 in §15.39 govorita o tem, kako **izzivalec** zmaga. Nobeno od njiju ne
postavi vprašanja, ki je večje: ali ima vrednost, ki jo varovalka brani, **še
koga za sabo**?

Izmerjeno čez devet sej (1.6.1 in 1.6.2, 14.–15. 9. 2026). Okno šteje kot
**zadržano**, ko je `dwl_hold ≥ 400` od ~500 okvirjev, in kot **podprto**, ko je
kateri koli od treh neodvisnih virov — mera, Dart IOI detektor, nativna banka —
znotraj 8 % izhoda:

| seja | zadržana okna | podprta | najdaljši nepodprt tek |
|---|---|---|---|
| `c00fd771` | 132 | **5** | **1000 s** |
| `b1bb3680` | 109 | 15 | 500 s |
| `f7101a34` | 68 | 28 | 290 s |
| `016c5088` | 31 | **0** | 210 s |
| `59518c62` | 89 | 21 | 140 s |
| `ecdfe899` | 55 | 23 | 50 s |
| `274d1f9e` | 30 | **30** | **0 s** |

`c00fd771` je tekla pri **208,1 BPM, zmrznjeno na decimalko, 991 sekund**. Pri
208 BPM je doba 288 ms, dno pa 334 ms, zato je bila povrhu vsaka druga menjava
zavržena. Nič v aplikaciji ni govorilo 208,1 — šestnajst minut.

`274d1f9e` je razlog, da je to merilo in ne slutnja: 30 zadržanih oken, vseh 30
podprtih. Varovalka, ki dela svoje delo, izgleda popolnoma drugače.

> **Pravilo (§15.40).** Vrednost, ki jo varovalka brani, mora svoje mesto
> **ohranjati**, ne le enkrat prislužiti. Ko je nihče ne podpira dlje od
> `tdw_release_ms`, se varovalka **umakne** — obveza se izbriše in naslednji
> okvir zažene znova, kot na začetku seje. Ne »commitaj kandidata«: to bi
> predstavo izročilo tistemu, kar je bilo slučajno na zaslonu ob izteku ure.

**In zakaj mora brati VIRE, ne zlitega kandidata.** Na zlitem številu sta seja
`c00fd771` (nihče se ne strinja) in seja `56e1b34a` (en vir aliasira, druga dva
še vedno držita pravi tempo) **isti odčitek**. Umik v drugem primeru je natanko
regresija, ki jo varovalka obstaja preprečevat. Šele trije neodvisni viri ju
ločijo — in test, ki to drži, pade, če se podpora bere iz enega samega števila.

### 13-e Senca odgovarja s štirimi številkami, vsaka ob svoji na Živi poti

Senčna mreža (`grid_shadow`) teče ob Živi poti, ne riše ničesar in je edini
način, da ena terenska seja da **oba** odgovora na istem zvoku in iz iste
gradnje. Da je primerjava neposredna in ne zgolj vzporedna, mora biti vsaka
senčna številka **zgrajena iz istega imenovalca** kot njena živa dvojnica.

| Številka | Senca | Živa pot | Zakaj je primerljiva |
|---|---|---|---|
| Razmik med menjavama **v dobah** | `shadow_sgap` | `sgap` (danes **3,0–4,0**) | obe delita z istim `beatMs` okna (zliti tempo), ne vsaka s svojim |
| Enakomernost | `shadow_cv` | `swap_interval_cv` | isti izračun, isto okno |
| Delež menjav **na glavni dobi** | `shadow_bar` | `swap_bar` | oba polni **isti** taktomer BeatClock; senca svojega nima in si ga ne sme izmisliti |
| Kaj se zgodi tam, kjer `pg` parkira | `shadow_pg` | `blocks.pg` (**40 %** odločitev) | isti trenutek, dve odločitvi |

**Zadnja vrstica je razlog za celo sejo.** `shadow_pg` ni ena številka, ampak
tri, in razlika med njimi je vsa vsebina:

* **`tick`** — mreža v tistem trenutku teče in njen tik pade blizu: mreža bi
  tam preprosto **zamenjala**, kjer Živa pot parkira.
* **`quiet`** — mreža teče, a ta trenutek ni njen tik: mreža **drži iz svojega
  razloga**, ne zato, ker ji je nekdo to preprečil.
* **`nogrid`** — senčna epoha sploh ne tikne (HOLD, enkratni ATTACK): mreža
  tam **nima kaj povedati** in se je ne sme šteti kot da se s parkiranjem
  strinja.

»Blizu« je osmina senčnega intervala na vsako stran, torej četrtina mreže. Ker
je vsak prag dogovor, se poleg treh števcev izpiše **`shadow_pg_ms`** —
mediana dejanske razdalje do najbližjega tika — tako da se delitev lahko
ponovno izpelje brez zaupanja tisti osmini. Razdalja **−1** (`nogrid`) v to
mediano ne gre; to je natanko §15.32.

**Tri stvari, ki bi meritev pokvarile tiho:**

1. **Senčni `AttackDetector` ne sme biti vezan na `atk_enabled`.** Ta zastavica
   odloča, kaj napad sme narediti **menjavam**, ki jih gledalec vidi. Senca ne
   riše, zato tam nima česa varovati — z ugasnjenim detektorjem pa bi senčna
   mreža ostala brez poti ATTACK in brez varovalke gostote, in tak tek bi se
   poročal kot »odgovor mreže«. Isti razlog in ista vrstica kot pri detektorju
   same mere (§6.5-e).
2. **Razdalja se meri od najnovejšega okvirja, ne od tistega, ki je pravkar
   zapustil čakalno vrsto.** Senčna vrsta zaostaja za `lookaheadFrames` (§4.3),
   kar je ~64 ms — pri 120 BPM **13 % dobe**. Merjeno od zaostalega okvirja bi
   vsaka primerjava nosila stalno pristranskost in se brala kot »mreža zamuja«.
   Rešetka epohe je definirana ob vsakem času, zato vprašanje o najnovejšem
   okvirju ne stane nič.
3. **Senca mora nositi isto prednjačenje (`leadUs`) kot Živa pot.** V tej
   gradnji latence zajema ne dostavlja nihče — edina izmerjena vrednost je
   kalibracijski ostanek zanke (`LatencyCalibrationStore`), ki ga Živa pot
   uporabi kot `calibrationLatencyLeadMs`. Brez te vezi bi senca razporejala s
   privzetih 60 ms, Živa pot pa bi sprožala prej — in `shadow_bar` ter
   `shadow_pg` bi primerjala **dve različno fazirani mreži**. Isto pravilo kot
   imenovalec `shadow_sgap`: primerjava rabi eno prednjačenje, ne dveh.

   > **Zapisano, da se čez mesec ne bere kot terenski dokaz.** Na napravi
   > SM-G780G kalibracijski ostanek zanke najverjetneje **ni bil nikoli
   > izmerjen**, torej je 0, in popravek tam danes ne spremeni nobene številke.
   > Popravek je pravilen in nujen; **preverjen na terenu ni**.

**Vrstni red poročanja sence (lastnik, 15. 9. 2026).** Številke se ne poročajo v
vrstnem redu, v katerem nastanejo, ampak tako, da bralec ve, koliko jim sme
verjeti, preden jih prebere:

1. **`shadow_pg_ms`** — mediana razdalje do najbližjega tika. Če je **tik ob
   osmini intervala**, je delitev `tick`/`quiet` odvisna od dogovora in to se
   pove **PREJ**, ne za številkami. Če je globoko pod njo, je `tick` trden.
2. **`shadow_pg`** — delež `tick` / `quiet` / `nogrid`.
3. **`shadow_sgap`** — razmik v dobah proti današnjim **3,0–4,0**.

Prvi dve povesta **zakaj**, tretja pove, ali je **bolje** — in tretjo lastnik
sliši. Nobena od njih ne stoji sama.

Izhodišče, proti kateremu se to bere, je §6.2.3 (15. 9. 2026): vidna kadenca je
**1282–2083 ms** oziroma **3,0–4,0 dobe** v vseh štirih razredih tempa, in
`pg` nosi **98,8 %** zavrženih odločitev.

### 13-b Ujemanje na oko ni dokaz — in zakaj tega ni videla nobena metrika

**Kaj se je zgodilo.** Seja `f7101a34`, 14. 9. 2026, Hold the Line (**97,5 BPM**).
Aplikacija je tekla pri **200 BPM**: doba 300 ms, dno pa je 334 ms, zato je bila
vsaka druga menjava zavržena in preostale so padale vsakih **600 ms**. Prava doba
pesmi je **615 ms**.

Dve napaki — dvojni tempo in dno, ki reže — sta se **izničili** in dali
muzikalno pravilno kadenco. Lastnik je to ocenil kot najboljše, kar je tisti
večer videl.

> **Pravilo.** **Ujemanje na oko ni dokaz.** Dve napaki se lahko pri enem tempu
> izničita in pri drugem seštejeta. Sprejemno merilo mora biti vezano na
> **izmerjen tempo gradiva**, ne na videz — in ne na tempo, ki ga aplikacija
> misli, da igra.

**Zakaj tega ni pokazala nobena metrika.** `sgap`, `swap_interval_cv`,
`ev_beat` in »delež na glavni dobi« so izraženi v **dobah aplikacije**. Če je
tempo napačen, so napačni z njim — in izgledajo **najbolj zdravo** natanko
takrat, ko je napaka notranje dosledna. Odsek B iste seje ima vrh `sgap` pri
**dveh dobah** in je zato izgledal kot dober; to sta bili **dve napačni dobi**
(91 BPM na 160 BPM pesmi).

> **Pravilo za §13.** Vsaj ena metrika v vsakem oknu mora biti v **absolutnem
> času** ali merjena **proti znanemu tempu gradiva**. Brez nje je telemetrija
> slepa natanko za tisto napako, ki jo imamo.

**Izvedeno: `sgap_ms`** — isti razmiki med menjavami, v milisekundah, sedem
košev `[<250, 250–350, 350–500, 500–700, 700–1000, 1000–1500, >1500]`. Ne rabi
tempa, da se prebere: 600 ms je 600 ms, ne glede na to, ali aplikacija misli, da
teče pri 100 ali pri 200, in lastnik ga lahko drži ob pravi tempo posnetka.

Kandidata, ki bosta to dopolnila, ko bosta na voljo na živi poti: **`bex_bpm` in
`bex_prec`** iz §6.5 — perioda, ocenjena **iz dogodkov**, torej neodvisna od
katerega koli estimatorja. Danes ju ni v seji, ker sta mreža in detektor napadov
temna.

### 13-a Izhodišče se je z 1.6.2 PREMAKNILO in še ni izmerjeno

1.6.2 nosi **dva nativna popravka, ki spreminjata živo pot**, ne le senčno:

| popravek | kaj se je spremenilo |
|---|---|
| §15.32 `frameMs` | korak resonatorske banke je bil izpeljan iz razlike dveh odčitkov ure (11 ms v dveh klicih od treh), zdaj iz `fftSize / sampleRate` = 10,667 ms — **5,7 % napake tempa odpravljene** |
| §15.33 peak-hold OSF | moč napada se ne točkovno vzorči več, ampak drži vrh čez okvir značilk — **napadi 49 % → 91 %** na kliku |

Oba popravka vplivata na `nbpm`, `dbpm`, `avg_bpm`, gostoto napadov in vse, kar iz
njih sledi.

> **Posledica za vsako primerjavo.** Številke iz **1.5.1 in 1.6.1 niso več
> primerljive** s številkami iz 1.6.2. Vsaka trditev oblike »prej je bilo X,
> zdaj je Y« čez to mejo je **nekonsistentna**, dokler ni izmerjeno **novo
> izhodišče na 1.6.2**, po vrstah gradiva.
>
> Tabela spodaj (1.5.1) ostane kot zgodovina in se **ne dopolnjuje** z vrsticami
> iz 1.6.2 — novo izhodišče dobi svojo tabelo, ko bo zbrano (§15.28: popravek
> pomena doda polje, ne popravi obstoječega).

### Izhodišče, izmerjeno pred vklopom (1.5.1)
### Izhodišče, izmerjeno pred vklopom (1.5.1)

| Metrika | Izhodišče | Cilj |
|---|---|---|
| `swap_path` | `uc` 71,3 % · `cm` 24,6 % · `ucm` 2,7 % · `wd` 1,4 % · `tx` 0,1 % | 100 % `grid` |
| `blocks.pg` / menjave | 4 855 / 7 474 = **39 % odločitev parkiranih** | **0 %** |
| `swap_burst` z n ≥ 4 | 0 (max n = 3, najkrajše okno 659 ms) | 0 |
| `swap_interval_cv` | **0,151** (dobro okno) · **0,543** (okno z lovljenjem tempa) | < 0,03 |

39 % parkiranih odločitev je merilo tega, koliko se današnja časovnica odloča s
**parkiranjem in izpuščanjem** namesto z uro. V modelu epoh se ne parkira nič.

#### `swap_interval_cv`: prva meritev, 13. 9. 2026

Obstajal je 0-krat v 30 000 oknih vseh prejšnjih verzij — ne zato, ker bi bil
prag previsok, ampak ker koda, ki ga oddaja, **še nikoli ni bila v nameščeni
gradnji** (§15.31). Prva gradnja s poverilnicami (1.6.1+43) ga je dala v 2 od
15 oken:

| bpm | `cv` | `jitter p95` | `n` | `drought` | `sgap` |
|---|---|---|---|---|---|
| 123,1 | **0,151** | 462 ms | 10 | 1 | `[0,0,9,1,0,0]` — devet razmikov po 2 dobi |
| 155,5 | **0,543** | 2 979 ms | 5 | 2 | `[0,0,0,1,2,2]` — 3, 4 in 5 dob |

Cilj je 0,03. Današnja koda je torej **5× do 18× dlje**, in to je številka, ki
je v celotni fazi 3 manjkala.

> **Kaj ta meritev NI.** Vir je bil umeten klik na 120 BPM, ne glasba; `n` je 5
> oziroma 10. Detektor je iz enakomernega klika bral 123 in 155 BPM, kar pove
> več o sterilnosti vira kot o kodi. Številka zdaj **obstaja** — njena
> vrednost za A/B pride iz prve seje z resnično glasbo.

---

### 13.4 Dogodek brez svoje VELIKOSTI je nemerljiv

`_visualGapsMs` je bil mešanica menjav barve in svetlostnih pulzov v enem
seznamu, in je zavedel dve ločeni analizi:

| Trditev iz mešanega seznama | Kaj je bilo v resnici |
|---|---|
| »najkrajši razmik je 9 ms« | pulz tik ob menjavi — dve **različni** poti z različnima zaporama |
| »87,5 % oken krši prag 334 ms« | po samih menjavah: **0,41 %** razmikov pod 0,75 dobe |
| »73 oken čez 3 dogodke/s« | pulzi so bili pri `se_pulse_gain = 0` **nevidni**; po menjavah največ **2,00/s** |

Ločitev `_swapGapsMs` je pozdravila ta primer. Pravilo naj pozdravi vse:

> **Vsak dogodek, ki spremeni slikovne pike, zapiše svojo VELIKOST in svoj
> VIR.** Velikost je `ΔL` po WCAG relativni luminanci — ista količina, v kateri
> je nastavljen `fl_delta_l`, da sta števec in prag sploh primerljiva.
> Filtriranje se zgodi pri **analizi**, ne pri štetju.

Števec dogodkov brez `ΔL` ne more trditi **ničesar** o WCAG. Lahko reče samo,
kolikokrat se je nekaj zgodilo, in prav ta stavek je bil trikrat prebran kot
kršitev.

**Polja v `beat_sample`:**

| Polje | Kaj |
|---|---|
| `dl_n` | število okvirjev, v katerih se je izrisana luminanca spremenila |
| `dl_max` | največji `\|ΔL\|` v oknu |
| `dl_hist` | porazdelitev `\|ΔL\|`: `<0,02 / 0,02–0,10 / 0,10–0,25 / >=0,25` — meja 0,10 je prav prag splošnega bliska |
| `dl_flash` | preslikava **vir → število** dogodkov nad pragom. Vprašanje »katera pot dela bliske« brez tega nima odgovora |
| `dl_flash_s` | bliski na sekundo, za neposredno primerjavo s 3/s |

Prag, po katerem se šteje `dl_flash`, se ob vsaki uveljavitvi konfiguracije
prepiše iz `FlashLimiter.deltaLThreshold`, da se števec in varovalka ne moreta
razhajati (§17.8).


## 14. Testi

Vsi brez naprave, brez zvoka, z vbrizganim časom (`test/audio/grid_engine_test.dart`):

> **Pravilo, ki velja za vse teste:** merilo sprejemljivosti trdi o tem, **kar gledalec
> vidi** — o menjavah, intervalih, barvah. Notranje signale (napade, flux, stanja
> detektorja) merimo v ločenih diagnostičnih testih, ki niso merilo sprejemljivosti.
> Test, ki trdi o notranjem signalu, se pokvari ob vsaki spremembi implementacije, ki
> gledalcu ni vidna.

### 14.-1 Vsak nov test se mora ENKRAT pokazati rdeč iz pravega razloga

```
pokvari tisto, kar test preverja
potrdi, da pade
popravi nazaj
```

Če ne pade, test ne preverja tega, kar misliš. **Zelen test, ki ne trdi ničesar,
je slabši od rdečega:** rdeč pove, da nekaj ne dela, prazen zelen pove, da vse dela.

Posebej za teste, ki berejo stanje **po** teku: motor je čista funkcija brez
zgodovine, zato mora biti vsako vprašanje o preteklosti posneto **sproti**, med
tekom, in ne postavljeno po njem (§14.0).

#### Kaj je pokazal prvi sistematičen pregled

54 mutacij čez `grid_engine.dart` in `grid_trace.dart`, vsaka posamična in
povrnjena. Rezultat pred popravki:

| Najdba | Število |
|---|---|
| testov, ki jih ni ubila **nobena** mutacija | **9** (10, 15, 20, 23, 25, 27 in trije trasni) |
| mehanizmov, ki jim ni padel **noben** test | **16** |

Tri vrste napak, vse tri splošne:

1. **Tavtologija.** Property test je bral prag iz konstante, ki jo preverja
   (`GridEngine.kAbsMinIntervalUs`). Znižanje dna na 1 ms je premaknilo tudi
   trditev in ni padlo nič. Številka pripada WCAG 2.3.1, ne kodi — test nosi
   svojo kopijo, koda se primerja z njo na enem mestu.
2. **Simetrična primerjava.** Test 23 je primerjal gosta s klientom; oba tečeta
   isto kodo, zato se vsaka napaka v njej izniči in test se strinja sam s sabo.
   Pričakovanje mora biti izračunano **v testu**, iz epohe, ne prebrano iz
   drugega izvoda iste kode.
3. **Vhod, ki mehanizma ne doseže.** Test 15 je podrsaval ob pragu jasnosti,
   kjer se stanje tako ali tako ne bi premaknilo — trditev »največ en prehod«
   je držala tudi z obema časovnikoma na nič. Vhod mora prag **prečkati**, ne
   lebdeti ob njem.

Ista tri vprašanja postavi vsakemu novemu testu: *ali bere svojo mejo iz tega,
kar preverja; ali primerja dva izvoda istega; ali njegov vhod mehanizem sploh
doseže.*

#### 14.-1a Neopazljiva varovalka se DOKUMENTIRA, ne pretvarja

Ne da se vsake varovalke opazovati od zunaj. `atk_floor` je primer: omejitev na
1,0 in neomejena vrednost 9,0 oba utišata modul, zato ju **noben test ne loči**.
Varovalka ostane — CLAUDE.md jo zahteva pri vsakem oddaljenem ključu — in test
zapiše, da je ne preverja in zakaj.

> Test, ki pove »te omejitve ni mogoče opazovati in je ne preverjam«, je boljši
> od testa, ki se dela, da jo preverja. Slednji je natanko prazen zelen test.

Isto velja za mehanizem, ki ga okolje ne dopušča pognati: števec znižanj
kakovostnega profila sedi v `_downgradeProfile`, do katerega se v enotskem testu
ne pride brez ločenega pladnja in kanala do platforme. Zapisano v kodi ob števcu,
ne zamolčano.

#### Mehanizemski testi so ločeni od meril sprejemljivosti

Trideset testov iz §14 trdi o tem, kar gledalec vidi. Mehanizem, ki ga nobeden
od njih ne pokrije, dobi **ločen** test v skupini `mechanism`, ki pove, katero
mutacijo odgovarja. Mehanizem brez takega testa je ali pokrit zgoraj ali pa ne bi
smel obstajati — tretje možnosti ni.

### 14.-1c Številka brez PRIČAKOVANE VREDNOSTI ni meritev

»swaps 6« je podatek: **ne more biti napačen**, ker nič ne pove, koliko bi jih
moralo biti. »swaps 6 / pričakovano ~60 (10 %)« je meritev, in 90-odstotne
vrzeli poročilo ne more več preživeti.

Ena jo je. Klik 120 BPM pri koraku 2 da eno menjavo na sekundo; poročal sem
»6 menjav« in čez njih izračunal `swap_interval_cv`, ne da bi kjerkoli zapisal,
da jih manjka 95 %.

> **Pravilo.** Vsako orodje, ki poroča številko o skladnosti, izpiše zraven
> **KAJ BI MORALO BITI** in razmerje. Velja za menjave, epohe, gostoto napadov
> in tempo.

Izvedeno kot `--expect-bpm` v `tool/capture_trace.dart`:

```
attacks    59 / expected ~120  (49 %)   0.98/s, gap cv 0.338
mode       hold 2 %  attack 7 %  gridLock 92 %
swaps       6 / expected ~60   (10 %)
final      interval 1.000 s, stride 2, bpm 120.000  (-0.0 % vs 120.0)
```

**Dve najdbi že v prvem teku s tem izpisom**, obe bi brez njega ostali neopaženi:

#### 1. Motor je zaskočen 92 % časa in vseeno ne menja

`gridLock 92 %`, perioda **1,000 s**, tempo **120,000** — vse pravilno. In
vendar se barva po **4,07 s** ne spremeni več čez preostalih 56 sekund, medtem
ko številke epoh rastejo do 21.

Prvih šest menjav pade v čas, ko je motor v `ATTACK` (ena menjava na napad, po
načrtu). Ob 5,08 s vstopi v `gridLock` in od tam **nobena epoha ne pride do
svojega prvega tika**: `_newEpoch` ob vsakem klicu zavrže čakajočo epoho
(`_pending = null`), in če je naslednja skovana prej, kot čakajoča doseže svoje
sidro, prikazana ostane tista izpred vseh njih.

§3.1 ta primer že opisuje kot znano past — »vsakič 150 ms dlje, zato nikoli ne
prispe in mreža ne tikne sploh« — in varovalka, ki jo lovi, očitno ne pokriva
te poti. **Odprto, ne popravljeno.**

#### 2. Nativni OSF vidi le vsak drugi udarec

`attacks 49 %` na kliku, kjer so vsi udarci **identični po konstrukciji**.

To **ni** člen §4.3: detektor na sintetičnih enakih pulzih potrdi **100 %**
(preverjeno ločeno, oblika impulza in oblika z zatonom). Vzrok je nad njim —
**nativni OSF sam.** V 60 s je le **60 okvirjev** z `nativeOsf > 0,25`, mediana
razmika med vrhovi je **1003 ms** namesto 500.

Vzrok je zamik podokvirja: perioda 500 ms je **46,875 koraka** po 10,667 ms,
torej vsak udarec pade drugam znotraj koraka in višina OSF se s to fazo
spreminja za faktor dve:

| faza udarca v koraku | povprečni vrh OSF | delež čez 0,25 |
|---|---|---|
| 0,000–0,125 | 0,282 | 43 % |
| 0,500–0,625 | **0,517** | 60 % |
| 0,875–1,000 | **0,242** | **20 %** |

Absolutno dno 0,25 iz §4.3 leži **sredi** tega nihanja, zato pade polovica
identičnih udarcev.

Ista družina kot §15.32: **celoštevilska mreža, na kateri neceloštevilska
perioda aliasira.** Tam je bila ura, tu je okvir.

#### Popravek k obema najdbama, izmerjeno 14. 9. 2026

Obe številki zgoraj sta bili pravilni **takrat** in sta danes zastareli. Zapisani
ostajata, ker je smer meritve del najdbe.

**K najdbi 2 — popravljeno v izvoru.** Peak-hold čez okvir značilk (§15.33) je
odpravil podokvirni zamik: OSF se ne točkovno vzorči več, ampak drži vrh med
dvema poročiloma.

```
attacks    109 / expected ~120  (91 %)   1.82/s, gap cv 0.290     — prej 59 (49 %)
```

Sprejemni test faznega pomika, osem podokvirnih zamikov istega klika
(`test/audio/goldens/click120_ph0..7`), da **59, 59, 60, 59, 59, 59, 59, 59**
napadov od 60 — 98–100 % in enako čez vseh osem. Prej je isti test nihal za
faktor dve.

**K najdbi 1 — vzrok je bil napačno pripisan.** »`_newEpoch` ob vsakem klicu
zavrže čakajočo« je res in **ni zadostno**: tudi ena sama čakajoča epoha ne bi
nikoli prispela. Izmerjeno z merilnikom kovanj na
`test/audio/goldens/click120_kick`:

```
mesto kovanja (60 s)        skupaj   od tega ubije čakajočo
  meta/gridLock                 636       636
  periodic/gridLock              44        43
  nudge/gridLock                  4         4
  align/gridLock                  2         2
  attack/*                       10         7
menjave: vseh 10 je enkratnih epoh iz ATTACK (0,576 … 5,077 s).
po vstopu v gridLock ob 5,098 s: 0 menjav / pričakovano ~55  (0 %)
```

Vsako periodično kovanje **zahteva zdravo sidro** (npr. 25,104 s) in ga
pripenjanje iz §3.1 premakne na **1 099 511,6 s naprej — 12,7 dneva**:

```
start = _epoch.nextSwapUs(start - 1);     // §3.1, pripni na tik stare epohe
```

Odhajajoča epoha je enkratna epoha iz ATTACK, katere `intervalUs` je
`_noTickIntervalUs = 1 << 40` — vrednost, ki pomeni »ta epoha nikoli več ne
tikne«. `nextSwapUs` je ne prepozna kot oznako in pošteno vrne sidro + 2^40 µs.
Isto družino §15.x že opisuje pri `_thaw` (»sidro 12 dni stran, izmerjeno
1 099 538 127 776 us«); tam je bila pot popravljena, tu ne.

Kovanje epoh kot kadenca (636 + 44 na minuto v ustaljenem `gridLock`) je torej
**druga** napaka, ne ista. Popravek gre po vrsti: najprej sidro, ki ni v
prihodnjem tisočletju, nato kovanje kot dogodek.

### 14.-1d Popolnoma periodičen vhod ne preizkusi korektorja

`cv = 0,000` na kliku 120 BPM, mediana = min = max = 1,000 s, je videti kot
najboljši možni rezultat. Ni. Na vhodu, ki se **ne premika**, je fazni korektor
**nedejaven**, in mehanizem, ki ne teče, ni preizkušen — §14.-1a, samo na ravni
celega podsistema namesto enega testa. Prosti tek in sledenje dasta na takem
vhodu **isto številko**.

Zato mora korpus vsebovati traso, ki se premika. Najcenejša je rampa tempa:
**120 → 124 BPM, linearno, čez 60 s** (`python tool/audio/make_click.py ramp`).

Štiri trditve, in vsaka je izbrana tako, da **pade**, če mreža ne sledi:

| trditev | izmerjeno |
|---|---|
| mreža sledi rampi | končni interval **978 ms** proti resničnim 968 ms (+1,1 %, znotraj lastne 2 % tolerance) |
| mreža se premika z glasbo | mediana intervala pade z **1000 → 980 ms** med prvo in zadnjo tretjino |
| ostane enakomerna, in cv **ni nič** | **0,019** (cilj ≤ 0,03; nič bi pomenilo prosti tek) |
| noben popravek čez lastno mejo | največji **39 945 µs** proti kapici 39 929 µs istega intervala |
| kovanja ostanejo redka | **2 kovanji**, 6 osvežitev metapodatkov, 12 sunkov = 21 epoh v 60 s |

Kontrola, da trditve niso prazne: z `kMintEvidenceBeats` na 100 000 (mreža ne
skuje nikoli več) test pade na prvi trditvi — interval 998 618 µs proti 967 742,
**3,2 % mimo glasbe**.

> **Pravilo.** Nobena trditev o sledenju se ne sme sprejeti na gradivu, ki
> stoji. Enakomernost se meri na mirnem vhodu, **sledenje na premikajočem**, in
> obe številki sta potrebni.

Ta test je sintetičen (vbrizgan `GridInput`, brez DSP) in zato **ni zlata
trasa**: pove, kaj naredi motor, ne kaj vidi detektor. WAV z isto rampo je v
generatorju, da se ista trditev izmeri tudi skozi pravi cevovod, ko bo naprava
na voljo.

### 14.-1e Dve pravili merjenja, obe kupljeni z rdečim testom

Nista opombi. Vsaka je razred napake, ki naslednjo meritev **tiho** pokvari.

**1. Kapica se meri proti LOKALNEMU nominalu, ne proti povprečju teka.**
Na rampi se nominal sam skrči za 32 ms, zato povprečje čez cel tek razglasi
zadnje intervale za popravke, čeprav so preprosto nov tempo. Tekoča mediana
petih sosedov sledi rampi in ignorira posamezne popravke — natanko količina,
proti kateri je kapica sploh definirana.

**2. Trenutek menjave se BISECIRA, nikoli ne prebere iz okvirja, v katerem je
opažen.** Okvir je 10 ms, kapica na sekundnem intervalu je 40 ms: branje po
okvirjih nosi četrtino merjene količine kot šum. Trditev o 4 % kapici, izmerjena
z 10 ms kvantizacijo, ni trditev o kapici.

**3. Napaka, ki podre VSE trditve hkrati, je srečna.** Drsno okno je hranilo
samo vzorce znotraj okna, zato je bil razpon vedno tik **pod** oknom in pogoj
»razpon ≥ okno« resničen samo ob natančnem izenačenju. Učinek: mreža ni skovala
ničesar, nikoli.

Našel sem jo v eni minuti — **ker je padlo vseh pet testov sledenja naenkrat**,
klik, rampa, rez in šumni rez skupaj. Nevarna različica iste napake je tista, ki
podre **eno** trditev: takrat se popravlja test, ne koda.

> **Pravilo branja.** Ko pade cela družina testov hkrati, je vzrok skoraj vedno
> **en** in **pod** njimi — išči ga tam, ne v vsakem testu posebej. Ko pade en
> sam, je vprašanje, ali je kriva koda ali trditev, resnično odprto.

Dodatek k §14.-1: **prag testa se ne bere iz konstante, ki jo test preverja.**
Test »pristranskost ≤ `kIntervalToleranceFrac`« je trdil `x ≤ x` — pas nazaj na
2 % in test je ostal zelen s pristranskostjo 1,08 %. Prag je zdaj izpisan
(0,5 %), poleg pa stoji trditev, da konstanta v kodi tega praga ne sme preseči.

### 14.0 Menjave se **snemajo sproti**, nikoli ne berejo za nazaj

Motor nima zgodovine. Vprašanje »katera barva je gorela ob 25 s«, postavljeno po
koncu teča, se odgovori tako, da se **trenutna** epoha razteže nazaj — in to
nariše popolnoma enakomerno mrežo, karkoli se je v resnici zgodilo. Vsak prevzem,
vsak skrajšan interval in vsaka izpuščena menjava izginejo.

To ni teoretično. Prva izvedba pomožnih funkcij je brala za nazaj, in posledica je
bila, da so štirje testi — 1, 6, 9a in 26 — **tekli zeleno, ne da bi karkoli
trdili**. Test 1 (»vsak interval 1000 ± 5 ms«) je meril aritmetiko zadnje epohe same
s sabo. Šele test 9b, ki je zahteval **natanko en** skrajšan interval, je bil dovolj
strog, da mu raztežena mreža ni zadostila — in šele ta ena rdeča trditev je
razkrila, da so ostale štiri prazne.

```
vsak okvir:  motor.ingest(vhod)
             barva = motor.isColorBAt(now)
             če se je barva spremenila:
                 bisekcija med prejšnjim in tem okvirjem → točen čas menjave
```

Bisekcija, ne vzorčenje na 1 ms: znotraj okvirja je lahko največ en tik (dno je
334 ms, okvir 10 ms), vzorčenje na hitrosti vhoda pa kvantizira legalnih 334 ms na
330 ms in javi kršitev, ki se ni zgodila — meritev, ki pokvari to, kar meri.

**Splošno:** kjer ima sistem čisto funkcijo časa **brez zgodovine**, je edini
veljaven zapis tisti, ki nastane sproti. Rekonstrukcija za nazaj ne meri sistema,
ampak zadnjo obliko njegovih parametrov.

**Mreža**
1. 120 BPM, 60 s: CV < 1 %, vsi intervali 1000 ± 5 ms.
2. `floorDiv` pri `t < anchor`: indeks pravilen, ni podvojenega intervala na meji.
3. Sprememba stride 1 → 2: **nobena** menjava ni izpuščena ali podvojena; barva ob prehodu se ne skoči.
4. Sprememba intervala sredi intervala: nova epoha se uveljavi šele na naslednjem tiku.
5. 10 000 naključnih zaporedij sprememb epohe: nikoli dve menjavi < 334 ms narazen (property test).

**Tempo in faza**
6. 120 → 124: konvergira < 3 s, noben interval ne odstopa > 25 ms.
7. 120 → 60: mreža se ne premakne prej kot po 8 taktih.
8. 87 → 174: tempo ostane, stride se spremeni, **nobene** vidne spremembe ritma.
9a. `stride 1`, premik pol bita, takt znan. Pol bita je `|e| = 0,5`, kar §6.2
    usmeri v **trdi re-anchor** — in prva trditev je razlog, da je to edini možen
    odgovor: postopen popravek premakne 4 % periode na okno 8 bitov, pol bita bi
    torej trajalo ducat oken, več kot minuto, test pa zahteva 15 s. Trditve:
    `|e| < 0,04` v ≤ **15 s** (ne 10 — okno 8 bitov zaostaja za popravkom),
    **natanko en** neenakomeren interval (re-anchorjev), vsi ostali znotraj
    `max(25 ms, kPhaseCorrFrac × interval)`, noben interval < 334 ms.
    Meja je vezana na **mehanizem**, ne na fiksno številko: ravna meja 25 ms
    prepove legalen popravek pri vsakem intervalu nad 625 ms.
    Fazo meri **ob bitu**, ne ob okrogli uri: ob poljubnem trenutku meriš
    razdaljo do najbližjega tika, kar je na pravilno poravnani mreži karkoli.
    > Prejšnja oblika te trditve je zahtevala »nobeno odstopanje > 25 ms« in si
    > s tem nasprotovala: 4 % od 800 ms je 32 ms, torej je prepovedovala prav
    > mehanizem, ki ga preverja. Kapica in trditev morata biti **ista številka**.
9b. `stride 2`, premik en bit, takt **znan**: §6.2.1 popravi < 10 s, natanko en
    **skrajšan** interval, ≥ 334 ms.
9c. `stride 2`, premik en bit, takt **neznan**, `beatStrength` ploska:
    **nobenega popravka**. Dokumentirana omejitev (§16.12), ne napaka — trdi, da
    sistem ne ugiba, ko ne ve.
10. Fazni popravek 50 ms pred tikom: se **ne** uveljavi pred tikom.

**Stanja**
11. `clarity` = 0 za 60 s: mreža tiktaka, CV < 3 %, stanje `COAST` → `COAST_STALE`, **nikoli `HOLD`**.
12. Rubato (IOI 700, 1400, 500, 2100): `ATTACK`, menjava ob vsakem napadu, nič med 2100 ms.
13. Zadržan ton 30 s: **0 MENJAV od trenutka, ko se varovalka gostote zaskoči**
    (izmerjeno 2,9 s po začetku tona). Ne od nič: varovalka meri **rate**, rate
    pa rabi okno, in dokler ga ne napolni, ne more vedeti, da je tok gost. V tem
    času mreža **coasta**, kar §4.4 zahteva, da je vizualno nerazločljivo od
    `LOCK` — glasba je pravkar utihnila in nič še ne pove drugače. Tiki v tem
    oknu so **pravilni, ne kršitev**. Ne "0 napadov" — napadi so notranji signal, menjava
    je vidna pogodba. Ton sme proizvesti hrupen tok napadov (izmerjeno 5,9/s), dokler
    varovalka gostote iz §4.3 poskrbi, da iz njega ne pride nobena menjava. Gostoto
    napadov meri **ločen diagnostični test, ki ni merilo sprejemljivosti.**
14. Kašelj v tišini: ena menjava, stanje ostane `HOLD`.
15. Plapolanje na meji `clarity` = 0,35: min. zadrževanje prepreči > 1 prehod v 4 s.

**Prelom**
16. Rez 128 → 174 z energijsko vrzeljo: zaklep v ≤ 2 taktih, natanko en neenakomeren interval.
17. Spinback 800 ms: **nobene** spremembe epohe.
18. En sam znak preloma (samo energijska vrzel): **ne** sproži preloma.

**Ura in cikel**
19. Preskok monotone ure za 10 s (suspend): nova epoha, ne divji indeks.
20. Slew odmika ure ±30 ms med tekom: indeks se nikoli ne zmanjša.
21. Sprememba `captureLatency` (BT slušalke): nova epoha, `lead` posodobljen.

**Omrežje**
22. Epohe prispejo izven vrstnega reda: obvelja najvišji `id`.
23. Pozen pridružitelj sredi epohe: takoj pravilna barva.
24. Gost izgine 15 s: klient nadaljuje isto epoho, brez vidnega skoka, nato preide na lokalno.
25. Dve instanci, 80 ms zamika ure: `colorAt` enak v > 99 % vzorcev.

**Varnost**
26. `FlashLimiter` blokira eno menjavo: en podvojen interval, **brez** dohitevanja.
27. Vsaka paleta: `ΔL ≤ 0.45`, `V ≥ 0.85`, `R/(R+G+B) < 0.8`.
28. Način zmanjšanega utripanja: naprava ostane v epohi, menja na vsak drugi tik.

**Golden**
29. `test/assets/*.wav` (vsaj: house 128, DnB 174, balada 68, solo klavir, DJ mix z rezom,
    živ bend) → zapis epoh in menjav → primerjava z referenco.
30. 100 ponovitev istega WAV → identičen hash (determinizem).

### 14.1 Kako nastanejo golden testi — golden ni zvok, golden je trasa značilk

```
enkratno, orodje:  WAV → resnični Kotlin pipeline → AudioFeatures v JSON
v testih, vedno:   JSON trasa → GridEngine → primerjava epoh in menjav
```

**Ekstraktorja v Dartu ne pišemo.** ~250 vrstic zrcala `AudioReactivePlugin.kt` bi bila
druga implementacija DSP-ja. Od prve bo odstopala, in test bi potem preverjal zrcalo,
ne resnične poti — kar je slabše od nobenega testa, ker izgleda kot pokritost.

Zajem: če nativni vtičnik zna sprejeti datoteko neposredno, uporabi to — pot je čista.
Če ne, predvajaj skozi zvočnik v mikrofon in **zapiši v orodje, katera pot je bila
uporabljena**, ker druga nosi sobo in mikrofon.

**Testi 1–28 tega ne rabijo.** So čisti `GridEngine` z vbrizganim časom in brez zvoka.
Samo 29 in 30 rabita trase.

### 14.1a Člen 1 — zgrajen 13. 9. 2026, in štiri razlike, ki jih nosi

Vtičnik **zna** sprejeti datoteko neposredno, torej velja čista pot.
`WavFileSource.kt` bere 16-bitni PCM, mono ali stereo (povpreči v mono), pri
**katerikoli** frekvenci vzorčenja — ki jo vtičnik **prevzame**. Datoteke ne
prevzorčujemo: prevzorčevalnik bi bil druga implementacija dela cevovoda, in prav
to §14.1 prepoveduje. Datoteka, ki ne ustreza, je **zavrnjena z razlogom**,
nikoli tiho pretvorjena.

**Sproži jo datoteka, ne stikalo:**

```
adb push click.wav /sdcard/Android/data/com.crowd.lightshow/files/golden_in.wav
(zaženi predstavo kot običajno)
adb pull /sdcard/Android/data/com.crowd.lightshow/files/golden_out.jsonl
```

Sprožilec živi v aplikacijinem lastnem imeniku, kamor lahko pišeta samo adb in
aplikacija — uporabnikova naprava ga nima nikoli. Brez spremembe v Dartu, brez
vmesnika, brez posebne različice gradnje, in ničesar, kar bi ostalo vklopljeno
po pomoti.

#### Razlike proti mikrofonski poti — vse štiri, nobena skrita

| # | Razlika | Zakaj je neizogibna |
|---|---|---|
| 1 | **Ura je števec vzorcev**, `framesReadTotal × 1000 / sampleRate`, ne stenska ura | To je **namen** datotečne poti. Stenska ura bi isti glasbi ob vsakem predvajanju dala druge časovne žige, kar je edina stvar, ki je golden ne sme imeti |
| 2 | `updateCaptureLatency()` **ne teče** | Ni `AudioRecord`-a, torej ni časovnega žiga HAL. `dspCaptureLatencyMs` ostane na začetni vrednosti |
| 3 | Okvirji **ne gredo na kanal do Darta** | Datotečni tek ni uravnan s strojno opremo — teče tako hitro, kot zmore CPU. Dvominutni WAV bi v nekaj sekundah poslal ~11 000 okvirjev na glavno nit (ANR) in živi Dart cevovod gnal po 200× pospešeni časovnici, katere stanje bi bilo nesmisel. **JSONL JE izhod datotečnega teka; zaslon ostane temen namerno** |
| 4 | Ni ospredne storitve in ni `applyMicFieldDimension()` | Oboje pripada zajemu z mikrofona. Nima učinka na DSP, ima pa na razvrščanje niti — zato je `avgDspMs` iz datotečnega teka **neprimerljiv** s terenskim |

`processFrame` in vse pod njim uporabljata **izključno** posredovani `nowMs`, ne
stenske ure — preverjeno, ne domnevano: edini trije klici
`System.currentTimeMillis()` v vtičniku so v zanki in v telemetriji, nobeden v
DSP-ju. Zato je vse od FFT do nativnega PLL na datotečnem teku **bitno ista
koda** kot na terenu.

Vsak zapisan okvir nosi `"src": "file"`, da trase ali telemetrije iz takega teka
ni mogoče zamenjati z mikrofonsko sejo.

#### Orodje — tri členki, in ena od njih je na napravi

```
1. naprava   WAV → AudioReactivePlugin.kt → dogodkovni kanal → raw.jsonl
2. offline   raw.jsonl → pravi AudioAnalyzer → GridTrace JSON
3. testi     GridTrace → GridEngine → primerjava epoh in menjav
```

| Člen | Kje | Datoteka |
|---|---|---|
| 1 | **naprava, ročno** | še ni — glej spodaj |
| 2 | `dart run tool/capture_trace.dart --in raw.jsonl --out ...` | `tool/capture_trace.dart` |
| 3 | `flutter test test/audio/grid_trace_test.dart` | `lib/audio/grid_trace.dart` |

Člen 2 je offline in determinstičen, ker je `AudioAnalyzer` čist Dart brez lastne
ure in brez Flutter uvozov — ista datoteka da isto traso na prenosniku v sekundi.

**Člen 1 manjka in ga ne izmislim.** Zahteva ali pot v vtičniku, ki sprejme
datoteko, ali predvajanje skozi zvočnik v mikrofon. Kar je bilo uporabljeno, se
**zapiše v traso** (`TraceCapture.nativeFile` / `speakerToMic` / `synthetic`),
ker drugo nosi sobo in mikrofon, prvo pa ne — in trasa, ki ne pove katero, se ne
da primerjati s traso, ki pove.

#### Zlata trasa hrani ZNAČILKE, ne `GridInput`

Preslikava iz značilk v `GridInput` je odločitev, ki se še sprejema (faza 4).
Če bi bila zamrznjena v tisoče posnetih okvirjev, bi prva sprememba zahtevala
ponoven zajem vseh tras. Zato trasa hrani, kar je cevovod **videl**, preslikava
pa je na enem mestu, v `GridTraceFrame.toGridInput()`, in se ob spremembi vse
obstoječe trase samo znova izpeljejo.

Isto velja za »napad«: §4.3 pravi, da vse štiri klavzule uporabi analizator, in
danes jih ne — noben modul še ne lasti pojma. V preslikavi je zato zapisano, kaj
je namestek in zakaj, na enem mestu, ne razpršeno po trasah.

### 14.1b Replika, ki katerikoli člen NADOMESTI s približkom, ni replika

`replayTrace` je motorju podajal `attackDetected` iz nadomestka:

```dart
attackDetected: osfTrigger > onsetThreshold && gatingMask > 0.0
// komentar ob tem: "It is NOT the rule; it is the part of the rule that exists"
```

To je test **ravni**, ne dogodka: en udarec nad pragom traja več okvirjev in se
šteje večkrat. Štirje členi §4.3 — absolutno dno, lokalni maksimum čez ±3
okvirje, 1,6× mediane prejšnjih petih, zaton pod polovico v treh — se niso
izvajali sploh.

**Komentar je bil pravilen in nezadosten: koda je to vedela, poizvedba pa ne.**

> **Pravilo.** Vsak nadomestek mora biti:
> **(a)** poimenovan na mestu, **(b)** glasen — replika ob zagonu izpiše seznam
> členov, ki niso pravi, **(c)** prepovedan v vsaki trditvi o skladnosti.
>
> Prazen seznam nadomestkov je edina vrednost, ki sme nastopiti v trditvi o
> skladnosti.

Izvedeno: `replayTrace` po novem privzeto vrti **pravi** `AttackDetector` (z
zamikom `lookaheadFrames`, kot na živi poti), nadomestek je na izrecno zahtevo
(`allowStandIns: true`), in `GridTraceResult.substitutes` ga nosi. Orodje izpiše
`rule §4.3 applied in full` ali `!! NOT A CONFORMANCE RUN` **pred vsako številko**.

#### Kaj se je spremenilo, ko je bil vezan pravi člen

| trditev iz sence | prej (nadomestek) | zdaj (pravilo) |
|---|---|---|
| menjave na kliku | **0** | **6** (kick) · 7 (kick+hi-hat) |
| epohe | 750 | **15** (kick) · 415 (kick+hi-hat) |
| končni tempo | 113,225 | **120,000** (kick) |
| `swap_interval_cv` | ni izračunljiv | **0,354** (kick) · 0,388 |
| gostota napadov | »4/s, varovalka zaskoči« | **0,98/s** (kick) · **1,82/s** (kick+hi-hat) |

**Vsaka od teh trditev je bila o nadomestku, ne napačna — o nečem drugem.**
Posebej zadnja: z resničnim pravilom je gostota **daleč pod pragom 3,0/s**, torej
enakomeren osminski hi-hat res pade na členu »> 1,6× mediane«, kot bi moral.
Sum na varovalko gostote je bil artefakt nadomestka.

### 14.3 Sintetični DJ odsek — merilo 3a, in zakaj ni merilo 3

Pravi posnetek se je zamikal, zato obstaja nadomestek: 45 s pri 124 BPM, **rez
brez prehoda** na 140, 45 s, **25 s breakdowna** brez bobnov z zadržanim padom,
**drop** na prvo dobo, 45 s. Vsak udarec je zamaknjen za nekaj ms in ocena tempa
je izpeljana iz teh zamaknjenih razmikov — pas, preverjen samo na ničelnem šumu,
ni preverjen.

| meritev | izmerjeno |
|---|---|
| sledi rezu 124 → 140 | **6,0 dob** (§6.3 dovoljuje dva takta = 8) |
| cv, ustaljeno 124 / 140 / po dropu | **0,017 / 0,013 / 0,009** |
| epohe ob rezu / ob dropu | 2 in 2 v šestih sekundah — ne nič, ne mletje |
| epohe v ustaljenem | 9 na 34 s, skoraj vse fazni sunki |
| drop | prva menjava **0,36 dobe** za dropom, **na prvi dobi** |
| breakdown | mreža **nadaljuje**; glej `OPEN.md` točko 10 |
| končni tempo | 853 320 µs proti 857 143 = **−0,45 %**, znotraj pasu |
| invarianta 2 | nikjer prekršena |

> **Omejitev, ki gre zraven vsake od teh številk.** To je tok značilk, ne zvok:
> preverja **motor**, ne verige. Nima harmonske vsebine, odmeva, vokala ne
> mastering kompresije, torej o vedenju DSP na pravi glasbi **ne pove nič**.
> Zato je to **merilo 3a**; merilo 3 ostane odprto, in pas 0,5 % ostane začasen,
> dokler ga ne potrdi zajeta trasa s prave glasbe.

Ena številka iz prvega teka je bila **napačna iz mojega merjenja, ne iz motorja**:
poročal sem interval 320 ms ob rezu, kar bi bil prelom invariante 2. Menjave so
bile brane po okvirju (21,3 ms) namesto bisecirane — natanko §14.-1e, pravilo 2,
napisano tri ure prej. Bisecirano je isti interval **334 ms**.


### 14.2 Meje sintetičnega korpusa

Generator (`tool/generate_golden_audio.dart`) pokriva **časovnico točno** — mreža, tempo,
stride, faza, prehodi stanj, detekcija preloma. Kar ne pokriva:

| Ne pokriva | Posledica |
|---|---|
| Sobe in snemalne verige | brez `--room` ni odbojev; brez `--snr` je SNR **neskončen**, torej SnrGate, AutoGain in ocenjevalnik šumnega praga niso preizkušeni |
| Aplavza | sinteza ga **ne more** dati: aplavz je gost stohastičen niz ostrih tranzientov z visoko varianco flux ovojnice, stacionarni šum je raven. Estimator, umerjen proti drugemu, bo prvega sprejel |
| Cene SuperFluxa | cena nastane na **vzdržani harmonski vsebini**, ki jo maksimumski filter čez bine poje. Sintetični klik je nima, zato korpus pokaže premik `norm p95` za 6–8 % namesto izmerjenih 48 % na terenu |

Prvi dve vrstici sta razlog, da je §16.9 (uteži clarity) **blokiran** do pravega posnetka
aplavza in govora. Tretja je razlog, da SuperFlux ostane izklopljen (§16.11).

`--room` in `--snr` odpravita prvo omejitev za vse razen aplavza. Isti vir se zavrti pri
SNR 30, 15 in 6 dB.

---

## 15. Implementacijske pasti

Konkretne stvari, ki bodo šle narobe, če jih ne zapišemo:

1. **`~/` v Dartu reže proti ničli, ne navzdol.** `(t − anchor) ~/ interval` pri `t < anchor`
   da napačen indeks in podvojen interval na meji. Uporabi `floorDiv`. Pokrito s testom 2.
2. **`%` v Dartu je evklidski** (`-1 % 2 == 1`), torej parnost je varna — ampak samo, če
   je indeks pravilen. Glej točko 1.
3. **Mešanje `ms` in `µs`.** En sam tip v celotni mreži: `int` mikrosekunde. Brez `double ms`.
4. **Predpomnjena barva.** Render mora klicati `colorAt(tRender)`, ne brati vrednosti,
   izračunane v `onAnalyzedAudio`. Sicer se vrne zamik enega avdio okvirja (do 33 ms).
5. **Popravek ure sredi tika.** Prepovedano okno ±100 ms (§7.1).
6. **Dva vira resnice za barvo.** Ko `GridEngine` pride v produkcijo, mora `_showingA`
   izginiti. Če ostane kot cache, se bo nekje razsinhroniziral.
7. **Remote flag brez kodnega dna.** Lekcija `se_beat_refractory = 0`. Glej §12.
8. **Manjkajoč stolpec v bazi tiho izklopi funkcijo.** Lekcija `basic_*`. Glej §12.
9. **Watchdog, ki "pomaga".** Vsak mehanizem, ki prisili menjavo, ker se dolgo nič ni
   zgodilo, uniči `ATTACK` način. V mreži drought ni mogoč, zato watchdog ni potreben.

   **Razrešitev spora z never-freeze mandatom (`CLAUDE.md` pravilo 7).** Mandat se ne
   ukine — **premakne se**. Danes meri napačno količino: *čas od zadnje menjave*. Zato ne
   loči dveh stanj, ki nimata nič skupnega:

   | Stanje | Kaj je | Kaj mora narediti |
   |---|---|---|
   | Avdio okvirji ne prihajajo | pipeline je crknil | **pravi never-freeze**, poseči je treba |
   | Okvirji prihajajo, napadov ni | glasba stoji | **slika stoji — to je pravilno** |

   Mandat seli v `pipeline_watchdog.dart`, kjer modul že obstaja. Merjena količina postane
   **čas od zadnjega avdio okvirja**, ne čas od zadnje menjave. `CLAUDE.md` pravilo 7 se
   preformulira v *"pipeline nikoli ne sme zamrzniti"*.

   **Vrstni red je zavezujoč: watchdoga ne brišeš pred `GridEngine`.** Danes pod
   `cm_min_conf = 0.5` `ColorMetronome` ni aktiven in sliko v tihih odsekih nosi prav
   watchdog — brisanje brez nadomestila pusti tihe odseke brez slike. `COAST` in brisanje
   watchdoga gresta v **isto spremembo, za istim flagom**.
10. **Dohitevanje po blokadi.** Nikoli. Glej §11.2.
11. **Baterijsko dušenje, ki spremeni časovnico.** Samo svetlost in fps. Glej §7.2.
12. **Test, ki uporablja pravi čas.** Vsi testi z vbrizganim `nowUs`, sicer so nestabilni.
13. **`deltaTimeMs`, ki ni resnična delta.** Izrisovalnik je do 2026-09-13 dobival delto
    **tikerja**, ne razmika med izrisi. Ker se ta žigosa nad throttle `return`, je bila
    enaka ne glede na to, ali je bil okvir narisan — animacijsko stanje je napredovalo na
    izris namesto na vsync in pri 4 fps teklo ~15× prepočasi. Meri razmik med **narisanima**
    okvirjema.
14. **Animacijsko stanje v `paint()`.** `paint` samo **bere**. Stanje, ki se v njem
    spreminja, ima hitrost vezano na hitrost izrisovanja — kar je ista napaka kot 13,
    samo z drugega konca.
15. **Vrstni red v tikerju.** Vzorčenje stanja mora biti **za** korakom, ki spremembo
    proizvede. Danes se `swapChanged` vzorči na `visualizer_screen.dart:711`, mrežni tik
    pa teče na `:726` / `:762` — sprememba iz mreže se zato opazi šele naslednji okvir,
    kar je 33 ms sistematične zamude in samo po sebi preseže cilj p95 < 30 ms.
16. **Indeks ni menjava.** Indeks je oštevilčen **znotraj** epohe in ga vsaka nova
    epoha preštevilči. Menjava je sprememba **barve**. Vsaka trditev, vsak števec in
    vsako dno, ki šteje menjave, mora brati `isColorBAt`, ne `swapIndexAt`.
    To je ujelo implementacijo pri prvem poskusu: property test iz §14 je javil
    **66 107 kršitev** absolutnega dna, ker je vsaka nova epoha registrirala fantomsko
    menjavo. Ista zmeda je bila v motorju, kjer bi zabeležil menjavo, ki je nihče ni
    videl, in nato zavrnil pravo 334 ms pozneje.
17. **Sledena kopija izpeljane količine → NAPAČNA VREDNOST.** Kar je mogoče
    izračunati iz `(epoha, t)`, se ne sme hraniti kot spremenljivo stanje. Kopija
    se od resnice razide na mejah vzorčenja — torej redko, nedeterministično in
    šele na terenu.
18. **Stanje, uveljavljeno prej, kot bi smelo → PRAVA VREDNOST OB NAPAČNEM
    TRENUTKU.** Epoha s sidrom v prihodnosti, ki se namesti takoj, poroča barvo za
    čas, ko še ni veljala. Zaslon preklopi ob namestitvi in nazaj ob sidru: dve
    menjavi, nič narazen, iz spremembe, ki bi morala biti nevidna.
    **Ni resničnost — je pravočasnost.**
19. **Merjenje količine tam, kjer ni definirana.** Fazna napaka obstaja samo
    **ob bitu**. Izmerjena ob poljubnem trenutku vrne razdaljo do najbližjega
    tika, kar je na pravilno poravnani mreži karkoli — in pravilno poravnano
    mrežo prijavi kot zamaknjeno. Stalo eno iteracijo testa 9a.
20. **Ime, ki zasenči globalni simbol, ne poroča napake — poroča NAPAČNO
    napako.** `const URL = ...` v `scripts/db.js` je zasenčil globalni razred
    `URL`, zato je vsaka povezava javila *"unparseable connection string"*,
    medtem ko se je povezovala brezhibno. Koda je delovala in poročala, da ne.
    Stalo eno izmeno.
21. **`floorDiv` odgovarja na vprašanje »v katerem intervalu sem«, ne »kateri tik
    sem«.** Za barvo je prvo vprašanje pravo. Za **dogodek** — »katera doba mreže
    je ta bit« — je pravo drugo, in odgovor mora biti **zaokrožen**, ne odrezan.
    Bit 27,00 dobe za sidrom in isti bit po 40 ms sunku, torej 26,94, sta ista
    doba; `floorDiv` jima reče 27 in 26. Pri stride 2 to obrne `posInStride` in
    poravnava javi celo dobo napake na mreži, ki se ni premaknila — §6.2 pa sunkne
    sidro vsakih nekaj sekund, tako da se meja prečka redno. Stalo testa 9b in
    9c hkrati.
22. **Meja, ki ščiti en primer, uniči drugega.** `tPendingTick` v §3.1 ščiti
    naročeno menjavo (test 4) in **istemu** faznemu popravku prepreči, da bi se
    sploh zgodil (test 9b). Odstranitev pripenjanja ni bila dovolj, ker je ista
    zaobljuba sedela še v maxu. Ko odpravljaš pravilo, ki se izniči samo, poišči
    **vse** poti do istega učinka, ne samo tiste z imenom.
23. **Test, ki bere za nazaj, ni zelen — je prazen.** Štirje testi so tekli zeleno
    in niso trdili ničesar, ker so po koncu teča spraševali motor brez zgodovine o
    preteklosti. Glej §14.0. Splošni znak: **test, ki ga nobena sprememba
    implementacije ne spravi v rdeče.**
24. **Dve pravili z istim učinkom po dveh poteh.** Odprava enega ne odpravi
    učinka. **Ko popravek ničesar ne spremeni, poišči drugo pot, preden
    skleneš, da je popravek nepopoln.** Stalo eno izmeno pri testu 5 in eno pri
    9b, kjer sta `tPendingTick` in pripenjanje oba postavljala novo sidro na
    star tik. Diagnostični znak: mutacija, ki mehanizem odstrani, ne ubije
    nobenega testa — ne zato, ker mehanizem ni pomemben, ampak zato, ker ga
    nekaj drugega še vedno opravlja.
25. **Ista aritmetika je pravilna za stanje in napačna za dogodek.** Stanje je
    interval — `floor`. Dogodek je najbližja točka — `round`. `floorDiv` je
    pravi za »v katerem intervalu je ta trenutek« in napačen za »katera doba
    mreže je ta bit«: 27,00 in 26,94 dobe za sidrom sta ista doba.
26. **Ista številka, dva pomena čez platformi — tiho, in leta.** To ni §15.20,
    kjer koda poroča napačno **napako**; tu poroča napačno **vrednost**, pod
    istim imenom, v isto polje. Najdeno sedemkrat med Androidom in iOS:

    | Polje | Android | iOS |
    |---|---|---|
    | `avgDspMs` | čakanje na hop + DSP (žig pred blokirajočim branjem) | samo DSP (tap callback) |
    | `audioDrops` | napaka `AudioRecord.read`, na okvir | **neuspel restart po prekinitvi** — in ta **odloča** o kakovostnem profilu |
    | `bufferSize` | `fftSize` | zahtevana velikost tap bufferja |
    | `t` | `now − captureLatencyMs`, ocena trenutka **zajema** | `now`, trenutek **oddaje** — in mreža se opira nanj |
    | `nativeOsf` | z beljenjem po binih | **brez** — `native_whitening_enabled` na iOS ni izveden |
    | `nativeTempoBpm` | z oktavno varovalko in izmenjavo | brez obojega |
    | `dspCaptureLatencyMs` | pošilja | ne pošilja ⇒ `leadUs` vedno 60 ms |

    **Posledica, ki ni očitna:** absolutno dno 0,25 iz §4.3 je izmerjeno na
    androidnem OSF. Na iOS je isto polje druga porazdelitev in dno ni umerjeno.

    Pravilo: **polje, ki ga pišeta dve platformi, mora meriti isto količino ali
    pa se mora drugače imenovati.** Pri vsakem novem skupnem skalarju preveri
    obe izvedbi, preden mu daš ime.
27. **Mrtev geter z napačnim pragom je PAST, ne mrtva koda.** Izgleda kot
    pripravljena funkcija. `hasPerformanceIssues` je preverjal `avgDspMs > 5.0`
    — klical ga ni nihče, in če bi ga kdo priklopil, bi **vsaka** androidna
    naprava trajno ustrezala pogoju, ker je izmerjena vrednost strukturno nad
    10 ms. Zbrisan, ne ponovno uglašen: prag bi bilo treba umeriti proti
    meritvi, ki še ne obstaja.
28. **Popravek POMENA meritve doda polje, ne popravi obstoječega.** Zgodovina ni
    napačna, je **nekaj drugega**. Popravek v istem polju naredi vsak zgodovinski
    graf lažniv natanko na eni točki v času in nobena poizvedba tega ne opazi —
    čez pol leta nekdo primerja september z marcem in dobi razliko, ki je ni
    bilo. Staro polje ostane s svojo zgodovino, novo dobi svoje ime.
    > Povod za to pravilo je bil **napačen**: trdil sem, da `avg_dsp_ms` teče v
    > bazo, in ne teče — `TelemetryEvent` gre samo v `PerformanceManager`.
    > Zgodovine ni in tu ni česa varovati. Pravilo vseeno velja; primera tukaj
    > ni imelo.
29. **Izpeljana številka, pravilna v ustaljenem primeru in napačna v robnem.**
    Hitrost čez prekratko okno; števec, ki šteje **poskuse** namesto sprememb;
    dejstvo, izpeljano iz razmika, ki ga še ni. **Robni primer je praviloma
    tisti, zaradi katerega si številko sploh meril** — zadnji flush seje,
    naprava, ki je že na dnu profila, prva menjava v seji.

    > **Zato: poleg vsake izpeljane številke hrani SUROVO ŠTEVILO.**
    > `grid_epoch_n` ob `grid_epoch_rate`, `shadow_epoch_n` ob
    > `shadow_epoch_rate`. Brez surovega števila se izpeljanke ne da ne
    > preveriti ne rekonstruirati, kadar okno ni tipično.

    Trikrat v eni izmeni: hitrost epoh čez okno pod sekundo (dve epohi berete
    kot 120 na minuto), števec znižanj profila (telefon že na `safe` kliče
    znižanje ob vsakem okvirju z izpadi in ne spremeni ničesar), in »ali se je
    barva zamenjala«, izpeljano iz razmika do prejšnje menjave — kar skrije
    **prvo** menjavo vsake seje. Isto velja za svetlost in latenco v fazi 5.
30. **Skupen ključ z dodatnim pogojem na eni platformi.** Najbolj zahrbtna
    oblika §15.26, ker se preseli s polja meritve na polje konfiguracije:
    `native_adaptive_osf_enabled` je na Androidu dovolj, na iOS pa velja
    `adaptiveOsfEnabled && adaptiveOsfIosEnabled`. Konfiguracijska tabela pokaže
    ključ kot prisoten in nastavljen, telemetrija ne pokaže ničesar.
    Preizkusiš na svoji napravi, deluje, odpošlješ — in polovica flote je brez.

    > **Skupen ključ ima ISTI UČINEK na obeh platformah, ali pa NI skupen.**
    > Če ena platforma rabi dodatni pogoj, gre ta v **ime** ključa ali se ključ
    > razdeli.

    Pregledano ob najdbi: to je edini tak primer v obeh vtičnikih.
31. **Prazna poverilnica ni napaka, je TIŠINA.** `supabase_service.dart` se ob
    praznem `SUPABASE_URL` vrne takoj. Nič ne pade, nič ne opozori, aplikacija
    dela brezhibno — in cela seja terenskega testa je izgubljena, skupaj z
    vsako remote nastavitvijo, ki bi tisto sejo vodila.

    ```
    static String get _url => const String.fromEnvironment('SUPABASE_URL');
    if (_url.isEmpty || _anonKey.isEmpty) { AppLogger...; return; }
    ```

    `String.fromEnvironment` vrne `""` — **ne vrže**. Gradnja brez
    `--dart-define-from-file` se prevede, podpiše, namesti in teče. Gradnja
    1.6.0+42 je bila natanko taka: 423 stolpcev v bazi, nobene vrstice
    telemetrije, `_pulseGain` na kodnem privzetku 0,30 in izrisana barva v
    kršitvi §18.6-a. Odsotnost opozorila `remote_cfg.miss` je bila brana kot
    dokaz, da je vse dostavljeno; bila je dokaz, da ni bilo poslano nič.

    > **Prazna poverilnica mora biti VIDNA.** Trije sloji, vsak zase premalo:
    >
    > | Sloj | Kaj | Zakaj sam ne zadošča |
    > |---|---|---|
    > | dnevnik | `AppLogger.e` | izdajna gradnja ga ne izpiše — zato je bil ta primer tih |
    > | aplikacija | rdeč trak na domačem zaslonu ob `!SupabaseService.isInitialized` | vidi ga šele tisti, ki telefon vzame v roke |
    > | **gradnja** | izdajna gradnja brez `SUPABASE_URL`/`SUPABASE_KEY` se **zavrne** | edini sloj, ki prepreči nastanek |
    >
    > Zavrnitev v gradnji bere **imena** ključev iz `dart-defines`, nikoli
    > vrednosti (`android/app/build.gradle.kts`).

    Pravilo je splošnejše od Supabase: **vsaka pot, ki se ob manjkajoči
    odvisnosti tiho vrne, mora imeti vidno posledico ali pa pasti.** Tiha vrnitev
    je §12.2 v drugi obliki — funkcija, ki nikoli ne teče — samo da tu ne teče
    cel podsistem.

    Vez na §12.6: dokler ta primer obstaja, je **privzetek v kodi edina
    zagotovljena vrednost**, in obe pravili sta brani skupaj ali pa nobeno.

32. **Čas v DSP je ŠTETJE VZORCEV, ne branje ure.** Resonatorska banka je na
    kliku 120,0 BPM poročala **115 BPM pri prepričanosti 1,000**, medtem ko je
    njen lastni PLL oddajal dobe na mediani 491 ms — perioda pravilna, ime
    napačno za 5,7 %.

    ```kotlin
    val frameMs = (nowMs - lastTempoUpdateMs)          // cele milisekunde
    val periodFrames = (60000f / bpm / frameMs).roundToInt()
    ```

    Obroč se prehodi v resničnih korakih `fftSize / sampleRate` = 10,667 ms pri
    48 kHz, `nowMs` pa je v celih milisekundah, zato ta razlika bere **11 v dveh
    klicih od treh in 10 v tretjem** (izmerjeno: 1333/666 na 2000 klicev,
    povprečje 10,6668). Pri `frameMs = 11` je kandidat, ki gleda na resnično
    periodo 500 ms, **115 BPM** (47 korakov = 501,3 ms); 120 BPM gleda 45 korakov
    = 480 ms in se ne korelira.

    > **Pravilo.** Vsak časovni korak v DSP se izpelje iz `HOP × 1000 / sampleRate`,
    > **nikoli** iz razlike dveh odčitkov ure.

    Merjenje je bilo **obrambno** — »če bi nas kdo klical po frekvenci značilk« —
    in klic je brezpogojno enkrat na medpomnilnik. Obramba ni bila nikoli
    potrebna in je stala 5,7 % vsake ocene tempa.

    Popravljeno: `frameMs = fftSize * 1000 / sampleRate`. Izmerjeno po popravku
    na kliku brez hi-hata: **mediana 120,00, p10 = p90 = 120,00, 98,9 % okvirjev
    v 120 ± 0,5.**

    Ista lekcija kot ura golden trase (§14.1a), **drugič** — in drugič je
    pravilo, ne naključje.

33. **Količina, odvisna od PODOKVIRNE FAZE, ni izmerjena količina.** OSF se
    računa enkrat na medpomnilnik DSP (93,75 Hz pri 48 kHz / 512) in poroča
    enkrat na okvir značilk (46,9 Hz) — vsak drugi medpomnilnik. Tranzient
    bobna živi v natanko enem medpomnilniku, zato je bilo od tega, v katerega
    od dveh je padel, odvisno, ali je sploh **poročan**.

    Izmerjeno na kliku, kjer je doba natanko 47 preskokov — **liho** število,
    zato kicki padajo izmenično na poročan in neporočan medpomnilnik: OSF je
    bral 1,000, 0,000, 1,000, 0,000 na **identičnih** udarcih, in detektor je
    potrdil 49 % od njih.

    Doba je bila že zadržana čez interval iz istega razloga (»sicer bi hitre
    dobe izgubile vse razen zadnje«). Moč, ki dobo upraviči, ni bila. To je
    bila nedoslednost.

    Popravljeno s **peak-hold** čez interval značilk. Izmerjeno po popravku:
    napadi **109 / 120 (91 %)** proti prej 59 (49 %), sprejemni test osmih
    podokvirnih zamikov pa da **59, 59, 60, 59, 59, 59, 59, 59** od 60 — enako
    čez vseh osem, kjer je prej nihalo za faktor dve.

34. **Magična vrednost v polju navadnega tipa bo prej ali slej uporabljena kot
    navadna vrednost. Stanje se izrazi s TIPOM, ne z rezervirano številko.**

    `_noTickIntervalUs = 1 << 40` je pomenil »ta epoha nikoli več ne tikne« in
    je živel v polju `int intervalUs`. Vsak bralec intervala je aritmetika, in
    aritmetika ne loči oznake od meritve:

    ```dart
    start = _epoch.nextSwapUs(start - 1);   // §3.1, pripni na tik stare epohe
    ```

    Odhajajoča epoha je bila enkratna epoha iz ATTACK, zato je vrnila
    `sidro + 2^40 µs` in mreža se je zasidrala **12,7 dneva** v prihodnost.
    Izmerjeno na zlati trasi: po vstopu v `gridLock` **0 menjav / pričakovano
    ~55**.

    > **Pravilo.** Varovalka na enem klicišču ni popravek. Popravek je, da
    > oznaka postane **nepredstavljiva kot vrednost** — `null`, ločeno polje,
    > lasten tip — da je noben izračun ne more zaužiti, **tudi tisti, ki še ni
    > napisan**.

    Koliko bi jih varovalka zgrešila: ko je `intervalUs` postal `int?`, je
    prevajalnik naštel **15 mest** v motorju in še **tri** zunaj njega
    (senca, orodje trase), ki so oznako brala kot razmik.

    Druga najdba istega popravka: dva testa `grid_hold_test` sta bila zelena
    **iz napačnega razloga.** Zamrznjena mreža je ostala zamrznjena zato, ker
    je periodično kovanje takoj za njo pristalo 12,7 dneva stran — ne zato,
    ker bi kdo kovanje ustavil. Z oznako kot tipom se je to takoj pokazalo:
    barva je začela tikati skozi tiho mesto, in šele takrat je bilo vidno, da
    v `HOLD` sploh ne sme biti periodičnega kovanja.

    Sorodniki, vsi štirje ista napaka na različnih ravneh — neštevilka,
    shranjena kot številka: §15.26 (isto ime, dve količini), §15.32 (čas iz ure
    namesto iz vzorcev), §15.33 (količina, odvisna od podokvirne faze).

35. **Količina, ODREZANA pri 1,0, ne more razvrščati ničesar nad tem pragom.**
    Četrti član iste družine (§15.26, §15.32, §15.33, §15.34): nekaj, kar ni
    številka, je shranjeno kot številka — tu je to **informacija, izgubljena,
    preden jo je kdo vprašal**.

    `computeMelWeightedOsf` vrne `(osf / osfRunningMax).coerceIn(0f, 1f)`.
    Vsak udarec na ali nad tekočim maksimumom prebere **točno 1,000**, ne glede
    na to, koliko močnejši je od naslednjega. Na tej vrednosti sem izmeril
    »uvrstitev po moči je šibka, ker hi-hat doseže p90 = 1,000 enako kot kick«
    in iz tega sklenil, da uvrstitev ne deluje.

    > **Sklep je bil napačen, in napačen na poučen način** (lastnikov popravek,
    > 14. 9. 2026): to ni ugotovitev o uvrstitvi, ampak o **merilu**. Uvrstitev
    > ni bila preizkušena — bila je **nemogoča**.

    Ponovljeno na vrednostih, ki niso odrezane, ob istih zaznanih napadih:

    | količina | kick | hi-hat | prekrivanje |
    |---|---|---|---|
    | `nativeOsf` (odrezan) | p50 0,833, **p90 1,000** | p50 0,498, **p90 1,000** | popolno na vrhu |
    | `onset` | p10 **0,571** | p90 **0,600** | komaj se dotakneta |
    | `peak` | p10 **0,429** | p90 **0,160** | **nobenega** |
    | `rms` | p10 0,232 | p90 0,050 | nobenega |
    | `bassRaw` (surov) | p50 130,6 | p50 1,13 | nobenega |

    Uvrstitev torej **deluje**; merilo je bilo pokvarjeno. Pravilo za naprej:
    preden se o razvrščanju karkoli sklene, se pogleda, ali je količina sploh
    ohranila red — nasičena, normalizirana ali kvantizirana vrednost odgovarja
    na drugo vprašanje.


36. **Diskretna mreža kandidatov je sama po sebi STALNA PRISTRANSKOST.** Peti
    član družine (§15.26, §15.32, §15.33, §15.34, §15.35).

    Mera pojasnjevalne moči išče po **128 log-enakomernih kandidatih** čez
    40–220 BPM. Korak je `(220/40)^(1/127) = 1,35 %`, torej je najbližji
    kandidat do **±0,67 %** od resnice — in tam **ostane**. Izmerjeno: 120 BPM
    bran kot **120,25** (+0,21 %), 140 kot **139,38** (−0,44 %).

    To je **ista velikost** napake, kot smo jo pravkar odstranili iz pasu
    tolerance (2 % → 0,5 %, §6.1-a) — vrnjena skozi druga vrata.

    > **Pravilo.** Diskretna mreža je **iskalni pripomoček, ne odgovor**. Ko
    > kandidat zmaga, se količina **določi znotraj njegovega koraka** — s
    > prilagoditvijo na podatke, ne z izbiro soseda.

    Izvedeno kot najmanjši kvadrati čez pojasnjene dogodke: vsak dogodek dobi
    indeks tika, premica skozi `(indeks, čas)` da periodo (naklon) in fazo
    (odsek). En prehod, brez iskanja, in za enakomerne dogodke **točno**.

    | | prej | zdaj |
    |---|---|---|
    | klik 120 (zlata trasa) | 120,25 | **120,008** |
    | klik + hi-hat | 120,25 | **120,022** |
    | DJ 140 | 139,38 | **140,05** |
    | 174 BPM sintetično | 172,78 | **174,0** |

    **Več kandidatov ni rešitev**: cena raste linearno, napaka pada prepočasi.
    Varovalka: manj kot trije pojasnjeni dogodki ali premik čez **en korak**
    pomenita, da obvelja kandidat — popravek, ki sme odgovor premakniti dlje od
    mreže, ki jo popravlja, ni popravek.

37. **Konfiguracija sme UGLAŠEVATI pravilo, ne UGASNITI ga.** Glej §12.6.

---

## 16. Odprte odločitve — kjer nisem prepričan

Poštena lista. To so mesta, kjer specifikacija ugiba in kjer pričakujem, da bo teren
povedal drugače.

1. **`kMinIntervalMs = 600` proti današnjemu `cm_target_ms = 1100`.** 600 daje tesnejši
   razpon (667–1200 ms) in večjo varnostno rezervo; 1100 je bil potrjen na terenu, a
   na drugačni arhitekturi. **To A/B testiraj, ne predpiši.** Predlagam 600, 800 in 1000.
2. **Prag `clarity < 0.35` za vstop v `COAST`.** Zdaj ima podlago, a ne še prevedbe.
   Izmerjeno: pravilo napadov drži priklic **nad 90 % do T/N 24 dB** (RMS SNR 6 dB), pod
   tem pade hitreje kot linearno — 88 % pri T/N 21 dB, 83 % pri 18 dB, s sobo 2–3 % manj.
   `COAST` naj torej vstopi tam, ne nižje. **Odprto ostaja, kako to razmerje prevesti v
   vrednost `clarity`** — to je naslednja stvar, ki jo je treba izmeriti.
3. **4 skladni IOI za vstop v `GRID_LOCK`.** Lahko je prepočasno za kratke skladbe in
   prehitro za rubato. Preveri na golden posnetkih.
4. **Veto iz pospeškomera pri napadih.** Teoretično pravilno, a ne vem, ali je šum
   pospeškomera v žepu dovolj majhen. Če ne deluje, izpusti — ni kritično.
5. **Ali sploh potrebujemo `ATTACK` način v v1 izdaji?** Če je 95 % dogodkov ritmičnih,
   je `ATTACK` veliko kode za redek primer. Možna poenostavitev prve izdaje:
   `ATTACK` = `HOLD` (barva stoji, dokler ni tempa). Manj pravilno, veliko manj kode.
   **Odloči pred fazo 3.**
6. **Pol/dvojni čas prek stride.** Predpostavljam, da je vizualno neopazno. Preveri z ljudmi.
7. **Mono paleta.** Priporočam odstranitev, a je morda nekomu všeč. Odločitev je izdelčna,
   ne tehnična — varnostno pa je najhujša od vseh.
8. **`TexturalNovelty` kot detektor preloma.** Modul je bil umerjen za drug namen.
   Morda bo potreboval drugačen prag ali pa ne bo uporaben.
9. **Uteži `clarity` iz §4.0 (0,45 / 0,25 / 0,30).** **BLOKIRANO** do pravega posnetka
   aplavza in govora MC-ja. Sintetični šum jih ne more umeriti (§14.2), in narobe
   umerjene uteži so slabše od predlaganih: predlagane vsaj vemo, da so ugib. Merilo, ko
   posnetki pridejo: aplavz in govor pod 0,35, tiha akustična skladba nad njim.
10. **Ali `MusicalSectionDetector` (§5.4) sploh vklopiti v prvi izdaji.** Modul obstaja in
    je zastonj, a edina dovoljena raba je podvojitev stride v breakdownu — kar je malo
    koristi za še eno stvar, ki lahko odpove. Predlagam dark launch in odločitev po
    terenu.
11. **SuperFlux — zavrnjen, ne odprt.** Predlagan je bil kot najcenejša rešitev
    zadržanega tona in je zasnovan natanko za ta pojav (Böck & Widmer, DAFx 2013).
    Izmerjeno: v realističnem primeru prepolovi problem (106 → 60 napadov v 30 s), torej
    **ne reši** — 2/s še vedno ni redek tok. Hkrati je to arma, ki je v tem projektu
    padla **trikrat** (`docs/ab_flags.md` → *Retired*): razpolovi porazdelitev
    normaliziranega OSF in razmaže `goff_sd` 100,7 → 161,6 ms. Sintetični korpus te cene
    **ne more izmeriti** (§14.2), zato je ni dovoljeno vklopiti na njegovi podlagi.
    Ostaja izklopljen.
> **Metodološka opomba: presečišča.** Ko specifikacija raste po delih, so
> **presečišča pravil najverjetnejši kraj luknje** — ker jih nihče ne piše.
> Vsako pravilo je napisano samo zase, njuno srečanje pa ni napisano nikjer.
>
> Napoved je bila izrečena pred implementacijo stanjskega avtomata in se je
> **v isti izmeni potrdila trikrat**: `HOLD` × epoha (dvakrat) in `ATTACK` ×
> dogodek. Nobene od treh ni v nobenem pravilu posebej.
>
> Enako je bilo pri §3.1 × §6.2: obe pravili pravilni vsaka zase, njuno
> presečišče pa je naredilo fazni popravek neizvedljiv (§6.2.0).
>
> Napoved se je potrdila še dvakrat. **Stanje × ura** je bila zadetek: odgovor je
> odvisen od stanja in nobeno pravilo tega ni povedalo (§7.2). Še ena pa je bila
> **meja × meja**: `tPendingTick` in pripenjanje sta dve različni pravili z istim
> učinkom, in odprava enega je pustila drugega, da je popravek še naprej izničil
> (§6.2.0, past §15.22). Razred je torej širši od prestičnih stanj: **dve pravili,
> ki se izključujeta na istem cilju, sta luknja tudi takrat, kadar sta obe pravilni.**
>
> Pri naslednjem kosu poglej najprej: **stanje × prelom, stanje × omrežje,
> meritev × zgodovina.**
>
> **In pri vsaki novi izpeljani številki: kaj vrne PRVIČ in kaj ZADNJIČ.** Oba
> robova sta tam, kjer se skriva (§15.29). Trikrat v eni izmeni: hitrost čez
> zadnje, prekratko okno seje; števec na napravi, ki je že na dnu profila;
> prva menjava seje, ki nima razmika do prejšnje.

12. **Poravnava brez dokazov (§6.2.1).** Pri neznanem taktu in prešibkem
    `beatStrength` ostane 50 % možnost backbeat poravnave pri stride 2.
    **Sprejeto zavestno:** za dvobarvno menjavo je enakomernost pomembnejša od
    tega, na kateri dobi pade. Mreža, ki ugiba, je slabša od mreže, ki je
    dosledno na napačni polovici — prva se vidi, druga ne.


---

## 17. Raznolikost naprav

Aplikacijo bo poganjalo na stotine različnih telefonov — od petletnega Androida do
letošnjega iPhona. Odgovor je protiintuitiven: **prav ta arhitektura naredi
raznolikost naprav skoraj nepomembno.**

### 17.1 Zakaj

| Lastnost arhitekture | Posledica za raznolikost |
|---|---|
| Iz zvoka se luščita **samo tempo in faza** | mikrofon, ki ujame 80 % bitov, zaklene tempo enako dobro kot odličen. Ne rabimo vsakega bita, rabimo periodo |
| Zaklep traja **sekunde**, `COAST` traja **minute** | slab mikrofon pomeni več coastanja, ne drugačne slike |
| V skupini posluša **samo gost** | najslabši mikrofon v dvorani ne vpliva na sliko. 299 telefonov samo riše |
| Barva je **čista funkcija časa** | ni stanja, ki bi se na počasni napravi razvilo drugače. Ni akumulacije, ki bi se razšla |

> **Naprava se prilagaja z enim samim številom: `leadUs`.**

Vse ostalo je za vse naprave identično. To je merilo, po katerem se presoja vsak
predlog prilagoditve napravi: če zahteva drugo številko, je verjetno napačen.

### 17.2 Kaj se per-napravo res meri

| Količina | Kje | Stanje |
|---|---|---|
| `leadUs` | loopback kalibracija, ponovno ob vsaki zamenjavi avdio poti (§7.2) | **manjka** — `se_lat_cal_enabled` je 0 |
| Razred naprave | `DeviceChecker` | obstaja |
| Zgornja meja svetlosti | auto-brightness | obstaja |
| Osveževanje zaslona | `refresh_rate` v telemetriji | obstaja |

Štiri stvari, tri od njih že delujejo.

### 17.3 Avdio vir — preveri, kaj si RES dobil

Največja neznanka ni občutljivost mikrofona, ampak **obdelava, ki jo telefon vsili
sam**. Šumno dušenje, akustični echo canceller in strojni AGC pobijejo prav
tranziente, iz katerih se lušči faza.

Android zahteva `UNPROCESSED`, naprava pa lahko **tiho** pade na `VOICE_RECOGNITION`
ali na `MIC` z obdelavo. iOS ima measurement mode. Nobeden od obeh ne javi
degradacije sam od sebe.

Zahteva:

1. **Po odprtju vira preveri, kaj si dobil.** Android: `getAudioSource()` po
   konstrukciji `AudioRecord`; preveri `NoiseSuppressor.isAvailable()` in
   `AutomaticGainControl.isAvailable()` in ju **izrecno izklopi**, če sta prisotna.
2. **V telemetrijo:** `audio_source_actual`, `audio_fx_disabled`.
3. **Pragov NE spreminjaj.**

Tretja točka je bistvena:

> **Obdelan vir ne dobi popuščenih pravil. Dobi več coastanja, ker bo `clarity`
> nižja. Slika ostane enaka.**

Naprava s slabim virom, ki bi dobila drugačne pragove, bi risala drugačno predstavo.
Takrat imamo toliko različnih predstav, kolikor je modelov telefonov — in v skupini
se to vidi takoj.

To je tudi razlog, zakaj je bila arma `native_mic_src = 1` (VOICE_RECOGNITION)
ubita 2026-08-06: Samsungov AGC je vhod stisnil na −7,7 dBFS, AutoGain in prag sta
se zabila v strop in slika je bila ~5 minut mrtva.

### 17.4 Izvolitev gosta po sluhu

> **iOS naprava ni kandidat za gosta, dokler ni paritete (§17.9).** Ne zaradi
> mikrofona — zaradi tega, kar manjka za njim: OSF brez beljenja, tempo brez
> oktavne varovalke, žig oddaje namesto zajema. Gost postavlja mrežo za vso
> dvorano; gost na oktavno napačnem tempu je **enakomerno in samozavestno
> napačen**, kar je najhujši način odpovedi, ki ga ta arhitektura pozna.
> Vsaka druga naprava mu pri tem sledi brezhibno.


Danes je gost tisti, ki **prvi odpre aplikacijo**. V dvorani s 300 telefoni jih ima
nekaj zagotovo odličen mikrofon in dobro lego — pred odrom, v roki, ne v žepu.

```
vsaka naprava periodično poroča clarity in tempoConfidence
gost = najvišja drseča mediana clarity čez zadnjih 30 s
ponovna izvolitev samo če kandidat prekaša gosta za > 0.15 čez 30 s,
                   in največ 1× na 2 minuti
```

**Histereza je obvezna.** Brez nje se gostovanje seli ob vsakem zamahu roke.

Prehod je **neviden**, ker novi gost **nadaljuje obstoječo epoho** (§8.2) — spremeni
se samo, kdo jo popravlja. To je isti mehanizem, ki pokriva izgubo gosta.

Ni nujno za fazo 3. Implementacija po fazi 4.

### 17.5 Kaj se NE sme prilagajati napravi

Pomembnejše od vsega zgoraj:

| Nikoli per-napravo |
|---|
| `intervalUs` |
| `strideBeats` |
| `anchorUs` |
| paleta |
| `kAbsMinIntervalMs` |
| `FlashLimiter` in njegovi pragovi |
| prag gostote 3/s (§4.3) |
| dedup 70 ms (§9.1) |

> **Dve napravi z različnima intervaloma nista ista predstava.**

Varnostne meje so na tem seznamu iz drugega razloga: prilagajanje navzdol je
sprejemljivo samo, če je enotno, prilagajanje navzgor pa nikoli.

### 17.6 Testna matrika

| Naprava | Kaj preverja |
|---|---|
| nizkocenovni Android, 60 Hz | zaklep pri slabem mikrofonu; `leadUs` na počasnem izrisu |
| srednji Android, 120 Hz | referenca |
| Android brez `UNPROCESSED` | §17.3 — tiha degradacija vira, več coastanja, **ista slika** |
| iPhone | measurement mode, drugačna pot zajema |
| ena naprava z bluetooth slušalkami | §7.2 — `captureLatency` skok 50–200 ms, nova epoha |
| dve napravi hkrati | `spread_pct` — edini test, ki meri, ali sta res ena luč |

Zadnja vrstica je edina, ki je z eno napravo ni mogoče opraviti.

### 17.7 Latentna razhajanja med platformama — zapisano, ne popravljeno

Nič od tega danes ne kvari slike. Vse je past za naslednjega, ki bo eno stran
uglasil in drugo podrl.

| Kaj | Stanje | Zakaj se pusti |
|---|---|---|
| `bufferSize` | Android pošilja `fftSize`, iOS zahtevano velikost tap bufferja. **Danes ista številka.** | Popravek zdaj spremeni polje, ki ga nihče ne bere; jutri nekdo uglasi eno in podre drugo |
| sub-bass FFT | Android vsak **tretji** okvir, iOS **vsak** | Ni razhajanje imena, je razhajanje hitrosti osveževanja `bands[0]` — in `bands[0]` gre v zaznavo preloma (energijska vrzel) in morda v `clarity` |
| `native_whitening_enabled` | Android ima, iOS nima izvedbe | Glej §15.26: dno 0,25 iz §4.3 je umerjeno na beljenem OSF |
| `native_octave_fix_enabled`, `native_alt_*` | Android ima, iOS nima | `nativeTempoBpm` je na iOS lahko oktavno napačen tam, kjer bi Android popravil |
| `native_ts_comp_enabled` | Android ima, iOS nima | Zato je `t` na iOS čas oddaje, ne čas zajema (G-19) |

### 17.7a Obseg mreže po VLOGI, ne po platformi

Vrzel iz §17.9 ne zadene vseh vlog enako. Preverjeno v kodi, ne sklepano:
klientski tik (`visualizer_screen.dart:2851-2885`) bere **samo** uro gosta,
sidro in interval iz gostove epohe ter parnost iz gostovega paketa. Nobenega
OSF, nobenega tempa, nobene zajemne latence, nobenega nativnega `t`.
`followerMode` se v `visualizer_effects.dart:1659` vrne **pred** vsemi lokalnimi
odločitvami.

| Vloga | Mreža na iOS | Zakaj |
|---|---|---|
| **klient, dokler sledi gostu** | **DA** | epoha je `(sidro, interval, parnost)`, `colorAt` je aritmetika. Rabi samo sinhronizirano uro |
| **klient po izteku coasta** | **stara reaktivna pot**, crossfade 1 takt | glej pridržek |
| **gost** | **NE** | postavlja mrežo za vso dvorano (§17.4) |
| **solo** | **NE** | ostane na stari poti |

> **Pridržek, ki pripada temu pravilu in ne sme biti zapisan ločeno.** Q-4
> predvideva, da klient po izteku coasta preide na **lokalni** `GridEngine` — in
> ta bere natanko vsa štiri manjkajoča polja. Pravilo »klient DA« brez tega
> dodatka bi vrata tiho odprlo nazaj, tri stopnje pozneje, ko ga nekdo uporabi.
>
> Na iOS gre po izteku coasta **stara reaktivna pot**, ne neskončno coastanje.
> Razlog: iOS ima tako **eno samo vedenje izven skupine** — isto v solo in po
> izgubi gosta. Coastanje na tempu, starem več minut, je slabše od ene vidne
> degradacije.

Brez tega pravila bi bila v mešani množici polovica dvorane na mreži in polovica
reaktivna, kar je **vidno slabše** od tega, kar imamo danes.

### 17.8 Prag, postavljen proti drugi količini, po redefiniciji ni več umerjen

Ko se **pomen** merjene količine spremeni, star prag ni »približno pravi« — je
neumerjen. Prenos starega praga na novo definicijo je **tiha regresija**.

```
1. redefiniraj količino
2. MERI jo nekaj sej
3. šele nato postavi prag
```

Primer, ki čaka: `audioDrops` (G-18). Pravilna definicija, ko pride na vrsto, je
**vrzel v časovnici vzorcev** — pričakovano proti dejanskemu številu okvirjev —
in ne »kar je vsaka platforma slučajno opazila«. Prag »dve zaporedni« je
postavljen proti stari količini in po redefiniciji ne velja.

Isto velja za `hasPerformanceIssues` in njegov prag 5,0 ms: zato je zbrisan in
ne ponovno uglašen (§15.27).

**Do takrat se motilec ZABELEŽI, ne popravi.** Sprememba tega, kateri profil
teče na kateri napravi, med zbiranjem A-roke pomeni dve konfiguraciji, poročani
kot ena. Zato `quality_profile` in `profile_downgrades` v `session_end` — isto
ravnanje kot pri stanju baterije (§7.2, QUERIES Q9).
---

### 17.9 Pariteta iOS — SEZNAM, ne delo

Ne lotevaj se je zdaj. Zapisano, da se ve, kaj manjka in koliko tega je.

**Dva mehanizma, ne dvanajst.** Devet pravih vrzeli, a sedem od njih so
podporni parametri ali posledice prvih dveh:

| Mehanizem | Ključi | Posledica, dokler manjka |
|---|---|---|
| **beljenje po binih** | `native_whitening_enabled` | `nativeOsf` je druga porazdelitev ⇒ dno 0,25 iz §4.3 ni umerjeno |
| **oktavna varovalka + izmenjava** | `native_octave_fix_enabled`, `native_octave_sticky_frames`, `native_alt_ratio`, `native_alt_beats`, `native_alt_min_bpm`, `native_alt_bass_ratio` | `nativeTempoBpm` je lahko oktavno napačen, in `dspOctaveHalves` na iOS ni, zato se to iz telemetrije **ne vidi** |
| latenčni popravek žiga | `native_ts_comp_enabled`, `dspCaptureLatencyMs` | `t` je čas oddaje, ne zajema; `leadUs` tega ne more nadomestiti |
| (upokojeno) | `native_superflux_enabled` | brez posledic — arm je mrtev |

**Legitimne izjeme, ki NISO vrzeli** — iOS teh možnosti nima:
`native_mic_src`, `native_mic_field_dim`, `native_pcm_float` (iOS je vedno float).

**iOS ima dva svoja:** `native_input_gain` (`AVAudioSession.setInputGain`) in
`native_adaptive_osf_ios` — slednji je past iz §15.30, ne funkcija.

Preostalih enajst skupnih ključev je na iOS ne le razčlenjenih, ampak tudi
uporabljenih. Preverjeno.

---

## 18. Svetlost

### 18.0 Popravek: kar je 3.10 trdila, ni držalo

3.10 je zahtevala **konstantno svetlost**. To je bilo napačno in napisano brez
poznavanja kode. Tri meritve iz faze 3:

| Trditev 3.10 | Dejansko |
|---|---|
| svetlost naj bo konstantna | dinamika **že obstaja** in je dobro zasnovana |
| `_deviceBrightnessFactor` duši šibke panele | je **baterijski cap** za starejše naprave |
| drsnik trajno omejen na 0,60 | je **začetna** vrednost, in samo kadar je auto izklopljen |

Ostane ena sama prvotna pripomba, in ta drži: **mesto odločanja.**

### 18.1 Dinamika je prava, mesto odločanja ni

Obstoječa izvedba (`visualizer_screen.dart:1420`) že dela, kar je želeno:

- nizkoprepustno povprečje energije, **τ ≈ 4 s** — ne utripa na dobo;
- ob `isDropEdge` dvigne strop za **+12 % capa**, 4 s linearni zaton, napad
  pospeši z α 0,05 na 0,25 — **ločen** mehanizem od τ in prav tako premišljen;
- ob tišini pade na **8 % capa**;
- razpon vezan na povprečno luminanco palete.

τ = 4 s je natanko prava raven: **sekcijska, ne dobna.** Sunek ob dropu je
svetlobna režija, ne utripanje. **Tega se ne dotikaj.**

Edina napaka: računa se **lokalno**, iz mikrofona vsake naprave. Vsak telefon ima
drug mikrofon, drugo lego, drug AGC. V množici to pomeni **pikčasto polje** — in
svetlost se na daljavo vidi bolj kot barva.

```
gost:     izračuna ciljno svetlost po OBSTOJEČI logiki
          in jo pošlje kot polje epohe:  brightnessTarget

naprava:  effective = min(brightnessTarget, deviceCap, userMax)
          rampa proti effective, τ >= 2 s
```

Lokalni izračun ostane kot **rezerva** za solo način in ob izgubi gosta — isto
kot `GridEngine` teče v senci pri klientu (§8.1).

S tem se dvorana dvigne in upade **skupaj** — učinek, ki ga posamezne naprave
same od sebe ne dosežejo.

### 18.1-a Svetlost v STOPNJAH, ne zvezno

Zvezni sledilnik iz §18.1 prešteje cilj vsakih 100 ms in ga vsakič tudi
**zapiše**. Panel s tem dobi premikajočo se tarčo, na katero polaga še svojo
rampo (§18.7). Dve glajenji vrh sebe: vrednost se ne ustali nikoli.

Stopenjski sledilnik ima nasproten privzetek: **vrednost stoji, dokler nima
razloga, da se premakne.**

| Kaj | Vrednost | Ključ | Kodni privzetek |
|---|---|---|---|
| število nivojev | 4–5 diskretnih vrednosti čez razpon | `brt_levels` | 4 |
| lega nivojev | kje leži **najnižji** nivo v razponu; ostali so enakomerno do vrha | `brt_level_low` | 0,35 → 0,35 / 0,567 / 0,783 / 1,0 |
| histereza | prehod navzgor in navzdol si **ne** delita meje | `brt_hysteresis` | 0,08 |
| zadrževanje | najmanj toliko na nivoju, preden je dovoljen nov premik | `brt_dwell_ms` | 12 000 |
| rampa | trajanje prehoda med sosednjima nivojema | `brt_ramp_ms` | 3 000 |
| prag zapisa | pod tem se `setApplicationScreenBrightness` **ne pokliče** | `brt_write_eps` | 0,005 |
| stikalo | 0 = zvezno (danes), 1 = stopenjsko | `brt_stepped` | 0 |

> **Zakaj `brt_level_low` in ne seznam odstotkov.** Stolpci
> `dsp_version_config` so `double precision`; seznam vanje ne gre. Dve številki
> (`brt_levels`, `brt_level_low`) opišeta isto lestvico in obe sta premakljivi
> v A/B. Predznak `brt_`, ne `br_`: `brand_enabled` že ima ta prefiks.

```
vsakih 100 ms:
  raven = nizkoprepustna energija (τ ≈ 4 s, nespremenjena iz §18.1)
  kandidat = nivo, v katerega raven pade PO histerezi
  če kandidat != trenutni nivo IN je od zadnjega premika minilo >= brt_dwell_ms:
      zacni rampo proti kandidatu, brt_ramp_ms
  sicer:
      NIC
```

**Vmes se ne zgodi nič.** Ne zapis, ne popravek, ne mikropremik. To ni
optimizacija, to je definicija stopenjskega načina — in edini način, da se
sistemska rampa nima na kaj obešati.

#### Prag zapisa in števec, ki pove, ali pravilo drži

```
if ((target - _lastWritten).abs() > brt_write_eps) {
  ScreenBrightness.instance.setApplicationScreenBrightness(target);
  _lastWritten = target;
  _brtWrites++;
}
```

Telemetrija, oboje v `beat_sample`:

| Polje | Kaj je | Zakaj |
|---|---|---|
| `brt_writes_min` | zapisi na minuto | **merilo pravila.** Zvezni način dela do 600/min; stopenjski mora biti za red velikosti nižje |
| `brt_dhist` | porazdelitev `\|delta\|` po razredih (`<0,01` / `0,01–0,05` / `0,05–0,15` / `>0,15`) | povprečje `\|delta\|` je majhno tudi takrat, ko sistem dela 600 mikropremikov — **natanko primer, ki ga pravilo prepoveduje.** Porazdelitev to loči, povprečje ne (§15.29) |

> **Kaj prag odreže, točno — in popravek prve različice tega odstavka.**
>
> Prva različica je računala prag **proti prejšnjemu tiku**: korak je
> `0,05 × razmik`, torej `korak > 0,005` šele pri razmiku > 0,1. Izvedba dela
> nekaj boljšega in ta številka za njo ne velja: `admit` primerja z **zadnjo
> ZAPISANO** vrednostjo, ne s prejšnjim tikom, zato se odstopanje preskočenih
> tikov **sešteva** in naslednji zapis pade, ko skupni premik preseže prag.
>
> ```
> zapisi na en premik  =  PREVOŽENA POT / brt_write_eps
> ```
>
> Hitrost vzorčenja in trajanje rampe v to **ne vstopata**. Izmerjeno v testu:
> približevanje 0,027 → 0,180 stane **24 zapisov** namesto 600; ista rampa,
> vzorčena trikrat pogosteje, stane enako.
>
> **Zato skrb iz prve različice odpade.** Bala se je, da bo rampa, izvedena kot
> zvezno glajenje, stala `brt_ramp_ms / 100` zapisov na prehod (30 pri 3 s) in
> stopenjski način spet spremenila v zveznega. Ne stane: stane
> `pot / eps`, in to je pri prehodu med sosednjima nivojema ~31 zapisov, kolikor
> koli gosto jo vzorčiš. **Rampe ni treba pisati v korakih** — kumulativni prag
> jo že kvantizira.
>
> Kar ostaja: **sunek ob dropu (`α = 0,25`) preživi prag petkrat lažje od
> navadnega sledenja**, ker prevozi več poti v manj časa. To je še en razlog, da
> se §18.1-b meri, ne ugiba.

#### §12.4 velja za vseh sedem ključev

Vsak od `brt_*` rabi **en test**, ki ga nastavi na **ne-privzeto** vrednost in
trdi o **opazljivi razliki**:

| Ključ | Opazljiva razlika |
|---|---|
| `brt_stepped` | 0 → zapis ob vsakem tiku; 1 → zapis samo ob prehodu |
| `brt_levels` | 4 → štiri različne zapisane vrednosti čez rampo energije; 5 → pet |
| `brt_level_low` | druga lega dna → druga najnižja zapisana vrednost |
| `brt_hysteresis` | 0 → raven na meji preklaplja; 0,08 → ne |
| `brt_dwell_ms` | dva prehoda v 5 s → pri 12 000 se drugi **ne** zgodi |
| `brt_ramp_ms` | število zapisov na prehod |
| `brt_write_eps` | 0 → zapis ob vsaki spremembi; 0,005 → mikropremiki izpadejo |

Če katere od teh trditev **ni mogoče napisati**, je ključ neuporabljen ali
neopazljiv — in oboje se **zapiše** (§14.-1a), ne domneva. Ključ, ki tega testa
nima, je četrta generacija `basic_*`: stolpec, ki obstaja, ga nekdo nastavlja in
ne naredi ničesar.

**Izvedeno 13. 9. 2026.** `lib/features/visualizer/brightness_steps.dart`,
`test/features/visualizer/brightness_steps_test.dart` (22 trditev, vseh sedem
ključev po §12.4), migracija
`supabase/dsp_config_2026_09_13_brightness_steps_migration.sql`. Pet mutacij
potrjenih rdečih iz pravega razloga in vrnjenih (§14.-1): brez zadrževanja, brez
histereze, brez praga zapisa, brez rampe, histogram na vrednosti namesto na
razliki.

Prag zapisa teče v **obeh** načinih, tudi pri `brt_stepped = 0`. Brez tega bi
A/B primerjal »novi način piše 70-krat na minuto« z ničimer.

### 18.1-b Sunek ob dropu — pod vprašajem, dokler ni meritve

V zveznem načinu je sunek ob dropu (§18.1: +12 % capa, 4 s zaton, α 0,05 → 0,25)
imel jasno vlogo: 4-sekundna nizkoprepustna ni mogla osvetliti dropa samega.

V stopenjskem načinu je njegov položaj drugačen, in v obe smeri:

| Za | Proti |
|---|---|
| redki veliki cilji namesto premikajoče se tarče — sistemska rampa ima manj škode | to je **druga pot**, ki premika vrednost mimo nivojev, mimo histereze in mimo zadrževanja |
| drop je natanko dogodek, za katerega stopnja obstaja | če nivoji sami dovolj hitro sledijo energiji, je sunek podvajanje istega učinka |

> **Ne odstrani ga po mnenju.** Dve poti, ki premikata isto vrednost, sta
> §15.24 v svetlobni obliki — in tam je pravilo, da se najprej poišče, katera
> od dveh res kaj naredi. Meritev, ki to razsodi:
>
> ```
> A: brt_stepped = 1, sunek ob dropu VKLOPLJEN
> B: brt_stepped = 1, sunek ob dropu IZKLOPLJEN
> ```
>
> Razsodi `brt_writes_min` in `brt_dhist`: če A doda razred `>0,15` z nekaj
> zapisi na minuto, sunek dela svoje delo. Če doda razred `<0,01` s stotinami,
> je samo še ena pot, ki premika vrednost, in gre ven.

### 18.2 `_deviceBrightnessFactor` ostane, a kot cap, ne kot množitelj cilja

Utemeljitev v kodi je legitimna: starejše naprave imajo manjše in bolj izrabljene
baterije. Danes se množi v `_maxBrightnessTarget`, torej stisne **tla in strop
hkrati**.

```
effective = min(brightnessTarget, deviceCap)      // cap, ne skaliranje
```

Razlika: pri skaliranju je starejša naprava **vedno** sorazmerno temnejša; pri
capu je **enaka kot vse druge**, dokler cilj ne preseže njenega stropa.

V telemetrijo `brightness_capped_pct` — delež naprav, ki so na svojem stropu.
Brez tega ne vemo, koliko množice ni na ciljni vrednosti.

### 18.3 Dve številki za A/B, ne za zdaj

| Količina | Danes | Predlog | Zakaj |
|---|---|---|---|
| tla v tišini | 8 % capa | **25–30 %** | pri 8 % telefon bere kot **ugasnjen** in uporabnik pomisli, da se je aplikacija ustavila. Isti razmislek kot črna v paleti (§11.3): telefon, ki ne sveti, je prazno mesto v polju |
| strop | 75 % capa, trd | **dvignljiv na ravni dogodka** (§18.5) | zunanji dogodek podnevi rabi vse, kar panel zmore |

Obe sta **predlog, ne meritev.** Ne spreminjaj ju zdaj.

### 18.4 Uporabnikov drsnik — pripomba umaknjena

0,60 je **začetna** vrednost ob vklopu zaslona in velja **samo**, kadar je
samodejna svetlost izklopljena. Ni tekoča omejitev. Pripomba iz 3.10 je bila
napačna.

Ko je auto vklopljen, velja razpon iz `_brightnessRange()`: tla **15–22 %** in
strop **40–75 %** capa, oboje odvisno od povprečne luminance palete. Ta vezava
na paleto je premišljena in ostane.

### 18.4-a Upadanje ob menjavi — NE v prvi izdaji

"Ob menjavi do konca svetlosti, nato upad" je legitimno in pri redkih dogodkih
(`ATTACK`) najlepše. Je pa **L2 sloj**, ki je v stari kodi jedel menjave — zaradi
napake v izvedbi, ne zaradi ideje.

Pride **ločeno, po dolgem loku**, da je ob težavi jasno, katero od dvojega je
krivo. Pogoji, ko pride:

- tla nikoli pod **60 % trenutnega stropa**;
- upadanje **50–70 % intervala**;
- globina **10 %** v tihem do **30 %** v vrhuncu.

### 18.5 Svetlost na ravni dogodka (skupinski način)

Organizator nastavi svetlost za vso množico prek **iste poti kot epoho**.

| Situacija | Ravnanje |
|---|---|
| temna dvorana, večer | nižja vrednost zadošča, baterija zdrži ves večer |
| zunanji dogodek podnevi | maksimum, sicer se ne vidi nič |
| snemanje / fotografije | **enotnost** čez naprave je pomembnejša od višine |

### 18.6-a Izrisana barva == PALETNA barva, bit za bitom

**Dve barvi, ki sta vedno enaki, in se izmenjujeta. Edino, kar se spreminja, je
svetlost zaslona.**

Prepovedano v izrisni poti, brez izjeme:

```
Color.lerp(base, white, x)
brightenPreservingSaturation(base, x)
kakršnokoli skaliranje RGB komponent
spreminjanje HSV V pred izrisom
```

Svetlost gre izključno prek panela (`ScreenBrightness`). Panel skalira vse
kanale enakomerno, zato barva ostane ista in je je le manj.

> **To ni estetična izbira.** Vsa varnostna presoja palet iz §11.3 — `ΔL <= 0,45`,
> `V >= 0,85`, prag nasičene rdeče — je izračunana na **paletnih** vrednostih.
> Če izris barvo spremeni, tiste številke ne veljajo za to, kar je na zaslonu, in
> test 27 jamči nekaj drugega, kot gledalec vidi.

**Stanje ob zapisu pravila (preverjeno, ne domnevano):**

| Pot | Stanje |
|---|---|
| solo / gost, `EffectStyle.basic` | **KRŠI — izmerjeno 13. 9. 2026 na napravi.** Glej spodaj |
| skupinska (`basicActive`) | **KRŠI.** `Color.lerp(a, b, frame.mix)` je zvezno prelivanje med paletnima barvama |

#### Popravek prve vrstice: bral sem kodo, ne zaslona

Prva različica te tabele je trdila, da je solo pot čista, in utemeljitev se je
glasila: pulzni boost je nedosegljiv, **ker je `se_pulse_gain = 0`**. Stolpec res
je 0, na vseh 16 verzijah.

Meritev pove drugo. 50 zajemov zaslona (`screencap`, ki bere površino **pred**
svetlostjo panela) med glasbo, sredinski slikovni element, naprava SM-G780G,
gradnja 1.6.0+42:

```
modra:  (68,138,229)   (91,152,232)   (116,168,235)
zelena: (27,228,178)   (68,233,192)   (89,235,199)
roza:   (246,58,122)   (247,70,130)   (247,78,136)   (248,98,149)
```

Vsaka trojka je ista barva pri treh različnih vrednostih `t` v
`Color.lerp(base, bela, t)`. Iz kanalov R in G, ki se ujemata na tri decimalke:
`t ∈ {0; 0,06; 0,10; 0,12; 0,20; 0,26}`, največ **0,27** — natanko
`_pulseGain = 0,30` × pulz.

**Zakaj je bila utemeljitev napačna.** `se_pulse_gain = 0` živi v bazi. Kodni
privzetek je `double _pulseGain = 0.30`. Med njima stoji dostava konfiguracije —
in ta v tej gradnji **ne obstaja**: `libapp.so` gradnje 1.6.0+42 ne vsebuje
nobenega niza `supabase.co` (edini vgrajeni gostitelji so `crowdapp.live` in trije
Flutterjevi). `SUPABASE_URL` / `SUPABASE_KEY` ob prevajanju nista bila podana,
`SupabaseService.init()` se vrne takoj, in **vsak** modul teče na kodnem
privzetku.

> **Pravilo, ki iz tega sledi — §12.4, tretja stran istega kovanca.**
> Vrednost v bazi ni dokaz, da ta vrednost velja v aplikaciji. `miss` dokazuje
> dostavo ključa, ne dostave **konfiguracije kot take**: gradnja brez poverilnic
> nima kaj pogrešati in ne prijavi ničesar. Trditev oblike »to je izklopljeno,
> ker je stolpec 0« je veljavna šele, ko je dokazano, da je vrstica sploh prispela.
> Isti zapis velja za `fl_enabled`, `grid_shadow`, `atk_enabled` in vse ostalo:
> na tej gradnji so izklopljeni zaradi **kodnega privzetka**, ne zaradi baze —
> in `_pulseGain` je edini, katerega kodni privzetek ni varen.

**Kar mora §18.6-a zahtevati, da tega ne ponovi:** kodni privzetek vsakega
ključa, ki vpliva na izrisano barvo, mora biti **enak** varni vrednosti iz
§18.6-a, ne tisti, ki jo hočemo v A/B. `_pulseGain` je edina izjema v celotnem
naboru in prav ta se je pokazala na zaslonu.

Skupinska pot je danes **nedosegljiva**: `basicLink.active` zahteva
`show.enabled`, ta pa bere `basic_show_enabled`, in tega stolpca v bazi **ni**
(preverjeno: noč en stolpec `basic%`). Poleg tega je `_gridActive` definiran kot
`!basicLink.active && …`, torej sta poti **strukturno izključujoči** — mreža in
BasicShow ne moreta hkrati voziti slike.

Zato se ta kršitev **ne popravlja posebej**: ko mreža prevzame skupinsko pot
(D-13), veja odpade. Do takrat je vezana na stikalo, ki ne obstaja, in to je
zapisano v `ab_flags.md`, da vklop tistega stikala ni tiha vrnitev kršitve.

### 18.7 Odprto vprašanje: koliko stopenj ima panel

Če so stopnice panela vidne, bo **celotni načrt §18** — svetlost, ki se
spreminja z glasbo — na nekaterih napravah izgledal stopničasto. To ni hrošč,
ampak omejitev, ki jo je treba poznati **preden** se gradi §18.1.

**Izmerjeno na SM-G780G (Android 14):**

| Kaj | Rezultat |
|---|---|
| stopnje, ki jih izpostavi Android | **256, linearno**: `Display Brightness == screen_brightness / 255` natanko, in vsak enotski korak da razločljivo vrednost (preverjeno 9→18, deset zaporednih, vseh deset različnih) |
| stopnje panela same | **ni bilo mogoče prebrati.** `/sys/class/backlight/panel0-backlight/{brightness,max_brightness}` je *Permission denied* brez roota |
| `dumpsys display → Display Brightness` | je **trenutna, rampana** vrednost, ne cilj. Vsako branje med skokom zaostaja |

**Kar iz tega že sledi za §18.1:** karkoli aplikacija zahteva, do panela pride
**rampano**, s sistemsko časovno konstanto **vrh** aplikacijine (τ ≈ 2 s). Dve
zaporedni glajenji nista bili načrtovani in ju je treba izmeriti, preden se
§18.1 uglašuje.

**Kar ostaja odprto in rabi roko na napravi:**

1. koliko stopenj je **perceptivno** razločljivih, posebej v **spodnji tretjini**
   obsega, kjer §18.3 predlaga tla 25–30 % — rabi fotometer ali kamero z
   ročno ekspozicijo, adb tega ne more;
2. kolikšna je sistemska hitrost rampe — meritev prek adb ni uspela, ker
   zahteva prižgan in odklenjen zaslon, ki ga ne morem zagotoviti na daljavo.

Če je razločljivih stopenj nekaj deset in ne 256, mora rampa iz §18.1 to
**upoštevati** namesto da računa zvezno in upa.

### 18.6 Kar mora ostati

- zaslon prižgan (wakelock) ves čas predstave;
- `FlashLimiter` teče **za** drsnikom in za vsemi omejitvami (§11.1);
- baterija in toplota vplivata **samo** na svetlost in fps, nikoli na časovnico
  (§7.2).


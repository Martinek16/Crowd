# Crowd — specifikacija: kakovost sinhronizacije (faza 1)

## 0. Cilj in glavno pravilo

**Kakovost pred številom.** 10 telefonov, ki so popolnoma usklajeni, je cilj. 100 telefonov, ki niso, je neuspeh. Število naprav povečujemo šele, ko trenutno število izpolni vsa merila kakovosti.

Vsaka sprememba gre za zastavico (dark launch) in se vklopi šele, ko meritev pokaže izboljšavo. Brez merjene izboljšave ni spremembe.

**Raje mirno kot narobe.** Ko telefon ni prepričan v uro ali beat, ne menja barv na pamet, ampak preide v mirnejši prikaz v barvah palete. Ko je spet prepričan, se gladko vrne.

---

## 1. Merila kakovosti

| Merilo | Cilj (začetni, prilagodimo po prvih meritvah) |
|---|---|
| Razlika med telefoni pri menjavi barve, p95 | ≤ 20 ms |
| Razlika med telefoni, največja | ≤ 40 ms |
| Čas od tapa "pridruži se" do usklajenega prikaza | ≤ 10 s |
| Delež časa v mirnem stanju zaradi slabe povezave/ure | ≤ 5 % |
| Napake FATAL / izgube seje med 30-min showom | 0 |
| Stabilno število telefonov | 2 → 5 → 10 (naslednji korak šele, ko prejšnji izpolni vse zgornje) |

### Kako merimo (brez kamere, brez dodatne opreme)

**Zvočni test (ground truth):** v debug načinu vsak telefon ob vsakem svojem beatu predvaja kratek klik z različno višino tona (vsak telefon svoj ton). Prenosnik z mikrofonom posname 60 s. Skripta poišče klike po tonu in izračuna razliko med telefoni za vsak beat. To je dejanska razlika, ki jo vidi publika, ne ocena iz kode.

**Telemetrija:** vsak telefon beleži, kdaj je po svoji oceni prikazal beat (v uri gostitelja), oceno odstopanja ure, zaupanje, kanal. Zvočni test preveri, ali se telemetrija ujema z resnico. Ko se ujema, zadostuje telemetrija.

---

## 2. Arhitektura

### 2.1 Ura + plan namesto tikov
- **Ura:** vsak gost pozna razliko med svojo uro in uro gostitelja (ali UTC).
- **Plan:** gostitelj pošlje mrežo beatov: tempo, čas sidrnega beata v skupni uri, paleta, efekt, stanje (normalno / mirno), zaporedna številka.
- Plan se pošlje ob vsaki spremembi + ponovitev na ~1 s.
- Vsak telefon sam izračuna naslednji beat in ga prikaže. Sporočila so samo popravki; izgubljeno sporočilo ni problem.
- Preveri obstoječi `grid_sync`: verjetno je del tega že narejen. Dopolni, ne prepisuj.

### 2.2 Viri ure po prednosti
1. **Internetni NTP** (javni strežnik), ko ga imata gostitelj in gost → plan v UTC.
2. **ts2 prek NAN** (dvosmerna izmenjava, upoštevaj le vzorce z najkrajšim povratnim časom).
3. **ts2 prek UDP** (ko sta na istem dosegljivem LAN).
4. **Brez ure** → lasten mikrofon, mirnejši prikaz.

Ponovna uskladitev ure v ozadju na ~10–30 s. Vsak vir ure ima oceno napake; telefon vedno uporablja vir z najmanjšo oceno napake.

### 2.3 Kanali za plan
- NAN sporočila (Android) — glavni kanal.
- UDP **unicast**, če je LAN dosegljiv; broadcast samo za odkrivanje.
- BLE minimalno, samo kjer ni drugega (naprave brez NAN, iPhone).
- Vsi kanali hkrati; telefon vzame plan z najvišjo zaporedno številko.

### 2.4 Zaupanje
Vsak telefon ves čas računa:
- **zaupanje v uro** (ocena napake + starost zadnje uskladitve),
- **zaupanje v beat** (od gostitelja: kako jasno je slišan).

Pod pragom → mirno stanje. Nad pragom → normalno. Prehodi so vedno gladki.

### 2.5 Uveljavitev sprememb
Vsaka sprememba (paleta, efekt, tempo, stanje, "trenutek") se uveljavi **na naslednjem beatu ali taktu**, nikoli "takoj". Trenutki se pošljejo kot "ob času X".

### 2.6 Vloge
- **Lastnik showa:** nastavitve, paleta, efekt.
- **Poslušalec:** telefon, ki posluša glasbo in določa beat. Privzeto lastnik; kasneje lahko gost ob zvočniku.
- **Most:** Android, ki odpre hotspot za iPhone (kasneje).
En telefon ima lahko več vlog.

---

## 3. Koraki (po vrsti)

Vsak korak: zastavica, meritev pred/po, sprejemni kriterij. Naslednji korak šele, ko je prejšnji izpolnjen.

### M0 — Osnova za merjenje
- [ ] `WAKE_LOCK` v manifest.
- [ ] Pridobi **oba** WiFi zaklepa (low-latency in high-perf); low-latency se vklopi le z internetom, prižganim zaslonom in v ospredju, zato high-perf kot rezerva.
- [ ] Zaslon ostane prižgan med showom, show teče v storitvi v ospredju.
- [ ] Telemetrija: model, Android verzija, podpora NAN, kanal plana, vir ure, ocena napake ure, zaupanje, čas prikaza vsakega beata v skupni uri, čas pridružitve, čas v mirnem stanju, razlog za mirno stanje.
- [ ] Debug način: zvočni klik ob vsakem beatu (različen ton na telefon).
- [ ] Skripta za analizo posnetka (Python): razlike med telefoni po beatih, p50/p95/max.
- **Kriterij:** zvočni test deluje na 2 telefonih in da številke.

### M1 — Izhodišče na terenu
- [ ] Terenski test 2 Android telefonov po runbooku: WiFi vklopljen, brez omrežja, brez interneta.
- [ ] Izmeri: kako pogosto in s kakšnim zamikom dejansko pridejo NAN sporočila (časi pošiljanja vs. prejema).
- [ ] Zvočni test trenutnega sistema.
- **Kriterij:** imamo izhodiščne številke. Nič se ne spreminja, samo meri.

### M2 — Ura
- [ ] Vklopi ts2 za zastavico, filter po najkrajšem povratnem času, ocena napake.
- [ ] Ponovna uskladitev v ozadju.
- **Kriterij:** zvočni test boljši od M1; ocena napake v telemetriji se ujema z zvočnim testom.

### M3 — Plan, uveljavitev, zaupanje
- [ ] Plan (2.1) namesto ali dopolnitev obstoječih tikov.
- [ ] Uveljavitev sprememb na naslednji beat/takt.
- [ ] Mirno stanje ob nizkem zaupanju v uro.
- [ ] Pozna pridružitev: začne na naslednjem taktu z mehkim prehodom.
- **Kriterij:** p95 ≤ 20 ms na 2 telefonih; ni vidnih skokov ob spremembah.

### M4 — Internetna ura
- [ ] NTP z javnega strežnika, ko je internet na voljo; plan v UTC.
- [ ] Samodejna izbira vira ure po oceni napake.
- **Kriterij:** z mobilnimi podatki vsaj tako dobro kot ts2; brez interneta nič slabše kot prej.

### M5 — Robustnost
- [ ] Gostitelj izgine → gostje po planu, po ~10 s na lasten mikrofon, nato mirno; ob vrnitvi takoj nazaj.
- [ ] Gost izven dosega → enako.
- [ ] Ozadje / zaklenjen zaslon / klic → hitra ponovna uskladitev ob vrnitvi.
- [ ] Toplotno stanje in baterija → nižja svetlost, svetilka izklop.
- [ ] Opozorilo pri varčevanju z energijo.
- [ ] Neuspela pridružitev → naslednji kanal brez tehničnih sporočil uporabniku.
- **Kriterij:** 30-min show na 2 telefonih z namernimi motnjami brez FATAL in z zgornjimi vedenji.

### M6 — Širjenje števila
- [ ] 5 telefonov (različni modeli). Vsa merila.
- [ ] 10 telefonov. Vsa merila.
- **Kriterij:** vsa merila iz poglavja 1 pri 10 telefonih. **Šele tukaj je faza 1 tehnično zaključena.**

### M7 — Po M6 (ne prej)
- [ ] Poslušalec ločen od lastnika (gost ob zvočniku).
- [ ] Mikrofon gosta kot fini popravek faze.
- [ ] iPhone: hotspot šele na zahtevo, prek mostu; telemetrija, ali NAN ob tem pade.
- [ ] Instant communication mode za hitrejšo pridružitev (Android 13+).
- [ ] NAN podatkovna pot, veriženje za doseg, optimizacija za 40+ — samo, če meritve pokažejo, da je to ozko grlo.

---

## 4. Situacije — referenca

### Okolje
| Situacija | Vedenje |
|---|---|
| Vsi Android z NAN, brez omrežja/interneta | NAN + ts2 (glavni primer) |
| Mobilni podatki na voljo | NTP ura, plan v UTC |
| Android brez NAN | BLE minimalno, ura iz interneta ali grobo |
| iPhone | BLE + hotspot na zahtevo (M7) |
| Isti WiFi, komunikacija dovoljena | UDP unicast kot dodaten kanal |
| Isti WiFi, izolacija klientov | Zaznaj (ni odgovora), kanal tiho opusti |
| Lasten router brez interneta | UDP unicast, oba zaklepa, socket vezan na omrežje |
| Gneča, poln 2,4 GHz | Več zaupanja v NTP in mikrofon |
| Dva showa v bližini | ID showa v imenu NAN storitve |

### Pridružitev
| Situacija | Vedenje |
|---|---|
| WiFi izklopljen | En gumb za vklop (povezava ni potrebna) |
| Bluetooth izklopljen | Ne prosi, če NAN deluje |
| Dovoljenja zavrnjena | Jasno sporočilo + nastavitve |
| Gost brez mikrofona | V redu, sledi gostitelju |
| Ura še ni usklajena | Mirno v barvah palete |

### Med showom
| Situacija | Vedenje |
|---|---|
| Sporočila zamujajo/izgubljena | Nič, teče po planu |
| Ura odteka | Ponovna uskladitev v ozadju |
| Menjava pesmi / tempo | Nov plan, uveljavi na naslednji beat |
| Glasba se umiri | Gostitelj pošlje mirno stanje |
| Gostitelj daleč od zvočnika | (M7) poslušalec ob zvočniku |

---

## 5. Česa zdaj ne delamo
- Optimizacije za 40+ telefonov.
- NAN podatkovne poti brez meritev, ki bi kazale potrebo.
- Novih efektov, dokler ni izpolnjen M6.
- Samodejne zamenjave gostitelja.

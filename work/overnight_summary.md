# Nočni zagon 25. 12. 2026: povzetek

Vse spodaj je preizkušeno na računalniku. Na telefonu še nič. Nočna koda ni v nobeni gradnji.

## 1. Narejeno in dokazano

**Faza 1 (191, brez nove gradnje)**
- Webapp: popravljene meritve (good_ratio ločen, pravo okno za zavrnitve, brez podvojenih zapisov, opozorilo pri 7200 udarcih, dve napaki v oceni). 303 testi in gradnja uspejo. Potisnjen na GitHub, ni združen.
  - Iste seje (188 / 190 / 191): ocena šova enaka 8,53 / 6,8 / 8,34. Stara ocena motorja 9,38→9,40 / 8,33→9,12 / 8,47→9,28. Zavrnitve na minuto 15,75→15,83 / 14,14→14,20 / 14,41→14,56.
- Pregled 12 šovov:
  - Dolg začetek (38, 23, 60 s): tempo se je ustalil pozno, luči pa so se premikale prej.
  - 31 s zastoj: aplikacija je tihi konec pesmi vzela za konec glasbe.
  - Samodejni konec: vsak kratek pok je znova začel šteti 120 s.
  - Dva različna tempa: druga številka je star, rezervni števec. Luči to ne moti.
- V živo je nastavitev za hitre pesmi 150–165 BPM (vrstica 59, velja za 191 in 192). Pot nazaj: `active=false` na vrstici 59.

**Faza 2 (koda za gradnjo po 192)**

| | prej | potem |
|---|---|---|
| make eval, 78 posnetkov | 74,31 | 75,26 |
| skladbe slabše za več kot 2 | | nobena (8 boljših) |
| flutter test | 3606 | 3670 (6 preskočenih) |
| klavir / pol tempa / pospešek | 85,4 / 88,5 / 78,2 | 100 / 96,6 / 98,2 |
| 14 šovov: nič se ne premakne 4 s ali več | 40-krat | 3-krat |
| spremembe brez razloga | 82 | 22 |

- Konec po tišini zdaj deluje, pok ga ne ustavi. Dodane so meritve zamika bliskavice.
- Bliskavica pri gostu ugasne, če gostitelj izgine ali zapusti šov.
- Povezovanje: popravljeno iskanje na iPhonu in tekma dveh poti, pridruževanje je mirnejše. Številke so iz **navideznega Wi-Fi na računalniku**: pri 30 gostih menjava barve v 95 % primerov 114→28 ms (najpočasnejša 311→178 ms), pri 40 hkratnih vstopih 237→44 odgovorov.
- Zasloni: »Bliskavica« v udobnem načinu, »Vklopi Wi-Fi za iskanje šovov«, skrita »Napredno« in »Ponastavi podatke«. »Izbriši moje podatke« ostane.
- Motor in povezovanje sta imela ločen pregled; oba sta po popravkih uspešna.

**Ni narejeno ali ni dokazano**
- Ena skladba (171 BPM) še začne na pol tempa in je 3,7 točke pod 188.
- Android: prevede se samo Kotlin koda, cela aplikacija (APK) ni zgrajena. Swift koda ni prevedena.
- Skupna ura in skupna mreža udarcev med telefoni ostajata izklopljeni.
- Webapp: novih strani nisem videl (potrebna prijava), nova polja so preizkušena na izmišljenih vrsticah. Primerjave po posameznih sejah v zapisu ni, samo po verzijah.

## 2. Zavržene ideje
- Drugačna meja za polovični tempo (0, 170, 172, 175): valček pade za 6 do 18 točk.
- Daljši varovalni interval za menjavo barve (6 ali 7 s): več zastojev v šovih (462→503/517 s).
- Hitrejši popravek dvojnega tempa: dve skladbi padeta za 19 in 21 točk.
- Ponovni začetek ob vsakem zanesljivem branju: dve skladbi slabši.
- Še nekaj manjših nastavitev: brez koristi.
- Tvojih prepovedanih poskusov nismo ponavljali.

## 3. Čaka na tvoj »da«
1. Nova gradnja z nočno kodo (po testu 192).
2. Združitev v main (aplikacija in webapp).
3. Odstranitev stikala »Svetlost sledi glasbi« (predlog: odstraniti, vedno vklopljeno).
4. Gost pri Bliskavici brez gostitelja: kratek napis na črnem zaslonu (zdaj samo črno).
5. Povezava med iPhoni brez Wi-Fi (večja sprememba).

## 4. Zjutraj na telefonu (192)
192 ima samo novo svetlost in dodatno beleženje (in zdaj živo vrstico 59). Nočnih popravkov zastoja, konca, povezovanja in zaslonov v njej **ni**.
1. Sam, brez gostov: glasba s tihimi in glasnimi deli. Ali se svetlost zaslona in svetilke jasno razlikuje, vrhunec je redek, telefon se ne greje preveč?
2. Hitra pesem (150–165 BPM) od začetka: ali so luči hitro v pravem tempu?
3. En šov z Bliskavico, nato Basic: udarci, klavir, govor čez glasbo, samo govor, tišina.

Na iPhonih za povezovanje test šele z naslednjo gradnjo.

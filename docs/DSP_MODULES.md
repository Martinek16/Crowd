# DSP moduli — kaj kateri dela in ali teče

Referenca pipeline-a. Stanje **2026-07-26**, preverjeno v kodi.
Konkretne nastavljene vrednosti so v [DSP_CONFIG.md](DSP_CONFIG.md), zgodovina v
[CHANGELOG.md](CHANGELOG.md).

Legenda stolpca **privzeto**:
- **vedno** — modul nima zastavice za vklop, teče zmeraj.
- **kill switch (ON)** — v Dartu privzeto vklopljen; konfiguracija ga lahko samo **ugasne** (`0.0`).
- **dark (OFF)** — v Dartu privzeto izklopljen; konfiguracija ga lahko **prižge** (`>= 0.5`).

---

## Jedro takta — vedno teče

| modul | prefiks | privzeto | kaj dela |
|---|---|---|---|
| `beat_detector.dart` | `bd_`, `hb_fold_` | vedno | IOI histogram tempa (250–2000 ms, ločljivost 5 ms). Hrani TempoOctaveArbiter in meša z native PLL. |
| `beat_clock.dart` | `bc_` | vedno | Vztrajnik faze 0–1 s tremi stanji (locked / drifting / searching). P-korekcija, TransientGuard, GridPhaseBias. |
| `transient_guard.dart` | `tg_` | vedno | Zahteva 2 predhodna dogodka z ujemajočo fazo, preden sprejme off-beat dogodek native PLL-a. Blokira ploskanje. |
| `pulse_detector.dart` | `pd_` | vedno | Tristopenjska detekcija: energijska razlika po pasovih, histogram prevladujočega intervala, tempo-fazni gate. |
| `unified_beat_chain.dart` | — | vedno | Ena sama veriga FIRE / COAST / RESET namesto osmih prekrivajočih se poti do menjave. |
| `adaptive_fire_lead.dart` | — | vedno | Zaprta zanka: `lead = targetTotalEarlyMs + emaGoff`, klampano. Kompenzira zamik zvok→vizual. |

## Prilagajanje na zvok in napravo — vedno teče

To je plast, ki dejansko dela »app se prilagodi na vsak zvok in napravo«.

| modul | prefiks | privzeto | kaj dela |
|---|---|---|---|
| `auto_gain.dart` | `ag_` | vedno | Normalizacija RMS z dvema oknoma (hitro / dolgo), O(1) ring buffer. Cilj ojačenja iz VenueCalibrator. |
| `venue_calibrator.dart` | — | vedno | Samodejni profil prostora (tih / srednji / glasen) iz prvih ~5 s RMS. Ponovna umeritev vsakih 60 s, če ambient odplava >2×. |
| `noise_floor_gate.dart` | — | vedno | Adaptivni RMS gate: počasen dvig (tau 10 s), hiter padec. Okno zadržanja prepreči plapolanje sredi dobe. |
| `device_threshold_normalizer.dart` | `dtn_` | vedno | Na napravo vezan EMA izhodišča OSF in sub-basa + tekoči maksimum → sprožilci, relativni na napravo. |
| `clarity_estimator.dart` | `clar_` | vedno | Jasnost 0–1 = glasno × tempo-zanesljivo. `gridTrust` razpada ob izgubi zaklepa. |
| `musical_section.dart` | — | vedno | Grobi klasifikator v 4 stanja (mirno / gradnja / drop / prelom) iz para energijskih EMA + opazovanja sub-basa. |
| `signal_memory.dart` | `sm_` | vedno | Drseče okno 90 okvirjev (~2 s) BPM in zaupanja. Zazna ustaljeno stanje in zaduši hevristično pulzno pot. Uporabljen v SwapEffect. |

## Varovala pred nikoli-temno / nikoli-statično

| modul | prefiks | privzeto | kaj dela |
|---|---|---|---|
| `pipeline_watchdog.dart` | — | vedno | Nadzornik, ki prepreči, da bi vizual obstal med glasbo. |
| `textural_novelty.dart` | — | vedno | Pretočna Foote novost iz 7 timbralnih značilk. Daje časovnico, ko dob ni — prevzem brez takta. |
| `visual_boredom_detector.dart` | — | vedno | Opazi »glasba se je spremenila, vizual pa ne«. Odda namig za mehko ali prisilno rotacijo. |
| `silence_detector.dart` | — | vedno | Samo ob zagonu: zazna tišino. Ko je zvok enkrat slišan, se prekrivka nikoli več ne pokaže. |

## Disciplina menjave barve

| modul | prefiks | privzeto | kaj dela |
|---|---|---|---|
| `swap_color_gate.dart` | — | vedno | Čista logika: absolutni minimalni razmik 250 ms + razmik, vezan na dobo. Prepreči strobo. |
| `beat_drift_monitor.dart` | `bdm_` | vedno | O(1) predznačeni odklon na dobo (dejansko proti napovedanemu) prek 4-vzorčnega ringa. |
| `beat_twin_detector.dart` | `btd_` | vedno | Loči profil glavne dobe od off-beat udarcev (snare, ploskanje). Dvojno menjavo dovoli le, če je stranska dovolj močna. |
| `latency_calibration.dart` | `se_lat_cal_` | kill switch (ON) | Samoumeritev prek loopbacka: 12 tonskih sunkov → zamik HAL. Hrani `SwapEffect.calibrationLatencyLeadMs`. |

## Skupinski način

| modul | prefiks | privzeto | kaj dela |
|---|---|---|---|
| `clock_sync.dart` | — | vedno | Enosmerna ocena zamika ure (gostitelj→odjemalec) prek min-RTT v drsečem oknu. |
| `grid_descriptor.dart` | — | vedno | Format za žico: čas gostitelja, sidro, korak menjave, seme palete, epoha. |
| `swap_scheduler.dart` | — | vedno | Gostitelj določa: naslednji čas menjave in indeks palete iz opisa mreže. Čista funkcija. |
| `time_sync.dart` | `ts2_` | **dark (OFF)** | Dvosmerna sinhronizacija v slogu NTP. Izbira min-RTT + omejena hitrost premika. Rezerva za ClockSync. |

## Kill switchi v `audio_analyzer.dart` — privzeto VKLOPLJENI

Pomembno: ti **niso** dark-launch. Tečejo, dokler jih izrecno ne ugasneš z `0.0`.

| ključ | privzeto | kaj dela |
|---|---|---|
| `aa_native_gate_enabled` | ON | Gate za native PLL (`aa_native_gate_conf`, `aa_native_gate_clarity`). |
| `aa_bpm_src_hyst_enabled` | ON | Histereza pri izbiri vira BPM (native proti IOI). |
| `aa_tempo_dwell_enabled` | ON | Varovalo zadrževanja tempa — blokira preskoke, brez mnenja o oktavi. |
| `aa_nf_adapt_enabled` | ON | Prilagajanje šumnega dna. |

## Dark-launch — v produkciji IZKLOPLJENO

| modul | ključ | kaj bi delal | zakaj še ni vklopljen |
|---|---|---|---|
| `grid_phase_bias.dart` | `bc_bias_enabled` | Integralni člen za trajni fazni odklon: EMA goff → sunek faze na dobo. Samo v zaklepu, zahteva minimalno število vzorcev, zamrzne ob zastarelih podatkih. | Bil je vklopljen v 1.3.0, izgubljen v 1.3.1, **povrnjen v 1.3.2**. |
| `grid_offset_probe.dart` | `ugoff_enabled` | Merjenje odklona mreža↔glasba, neodvisno od efekta — za vse efekte, ne le SwapEffect. | Enako: vklopljen v 1.3.0, izgubljen, **povrnjen v 1.3.2**. |
| `tempo_octave_arbiter.dart` | `toa_enabled` | Časovna histereza pri zvijanju oktave (1/3, 1/2, 2/3, 1.5, 2, 3). Izzivalec mora prevladovati 8 s, nato 30 s premora. | Ni bil nikoli izmerjen. |
| `tempo_floor_guard.dart` | `tfg_enabled` | Zaduši sesutje tempa proti spodnji meji med prelomi. Zadrži zavezani tempo skozi mehke odseke. | Ni bil nikoli izmerjen. |
| `swap_quality_monitor.dart` | `swq_enabled` | Telemetrija kakovosti menjav: odklon (prezgodaj / točno / prepozno v ms) in histogram razmikov v dobah. Samo merilnik, ne spreminja obnašanja. | **Naslednji kandidat za vklop** — nič ne tvega, da pa merilo. |
| `beat_detector` visokopasovni fold | `hb_fold_enabled` | Zvijanje oktave v histogramski poti detektorja. | Ni bil nikoli izmerjen. |
| `half_tempo_guard.dart` | `htg_enabled` | Zvije podvojeno mrežo (≥160 BPM) na polovico prek parnosti podpore onsetov. | **VKLOPLJEN 2026-07-29 za 1.4.0** z `htg_onset_min=0.25`. Prej izklopljen, ker je pri nizkem SNR prepolavljal pravilno mrežo — vzrok je bil `htg_onset_min=0.5` **nad** izmerjenim `osf_avg` 0.18–0.33, zato se pravi vmesni udarci niso šteli. Glej changelog. |

---

## Dodano v 1.4.0 / 1.4.1

| modul | ključ | privzeto | kaj dela |
|---|---|---|---|
| `degradation_index.dart` | `dgi_` | dark (OFF), **vklopljen za 1.4.0** | Zvezen indeks 0–1 (0 = blizu/ostro, 1 = daleč/razmazano) iz gateSnr + ostrine OSF (p95/median) + clarity. Omejena hitrost spremembe. Porabniki popuščajo pragove sorazmerno; pri indeksu 0 je vse bit-enako. |
| `regime_hysteresis.dart` | `rgm_` | dark (OFF), **vklopljen** | Časovna histereza na meji veriga↔textural, da conf okoli `kChainResetBpmConf` ne preklaplja režima vsakih nekaj okvirjev. |
| `no_sub_bass.dart` | `nsb_` | dark (OFF), **vklopljen** | Ko manjka sub-bas (mali zvočniki), kick dokaz in downbeat accent zvezno prelije na bands[1] + flux. Pri zdravi napravi je k = 0 in nič se ne spremeni. |
| `beat_anticipator.dart` | `ant_` | dark (OFF), **vklopljen** | Deli **samo časovni rob** s Pulse in Flash, ki sta prej sprožala reaktivno in bila zato celo pot mikrofon→piksel prepozna. Vsak efekt ima svojo instanco, svoje gate in svoj izgled. Flow namenoma ni vpet — teče po taktni mreži. |
| držan ton v `unified_beat_chain.dart` | `se_sustained_grace`, `se_wd_respect_hold` | dark (OFF), **vklopljena** | Glasnost ne šteje kot dokaz dobe, če ni bilo onseta N dob; namerno mirovanje verige izvzame watchdog. Rešuje "trobenta drži ton, barva pa se menja". |
| ocena učilnika | `learn_score_v2` | dark (OFF), **vklopljen** | `DspLearner` optimizira stabilnost tempa + dogodke na pravo dobo namesto ocene, ki je na terenu vedno 97–100. |

**Opazovalno, brez zastavice:** `src_nat` in `dart_bpm` v `beta_dsp_log` — pove, kateri
ocenjevalnik (native resonator ali Dart IOI) zagreši oktavo. Oba sta tudi v sprožilcu
`beta_dsp_log_append_arrays()`; polje, ki v njem manjka, se ob flushu prepiše namesto
doda in postane zamaknjeno.

---

## Kako se plasti nanašajo druga na drugo

Vrstni red je pomemben; vsaka plast predpostavlja, da spodnja deluje.

```
zvok
 └─ VenueCalibrator ─ profil prostora
     └─ AutoGain ─ normalizira raven
         └─ NoiseFloorGate ─ odloči, kaj sploh je signal
             └─ DeviceThresholdNormalizer ─ pragovi, relativni na napravo
                 └─ BeatDetector + native PLL ─ tempo
                     └─ (oktavna obramba: toa / hb_fold / htg / tfg)
                         └─ BeatClock ─ faza mreže
                             └─ (poravnava: bc_bias / ugoff / TransientGuard)
                                 └─ UnifiedBeatChain ─ FIRE / COAST / RESET
                                     └─ SwapColorGate + BeatTwin + BeatDrift
                                         └─ efekt
```

Vzporedno tečeta dve varovali, ki lahko prevzameta, kadar zgornja veriga nima takta:
**TexturalNovelty** (časovnica brez dob) in **VisualBoredomDetector** + **PipelineWatchdog**
(vizual se ne sme ustaviti).

Praktična posledica pri tihem ali oddaljenem zvoku: prva popusti plast onsetov, ne plast tempa.
Zato napake pri nizkem SNR **izgledajo** kot napačen tempo, čeprav je vzrok nižje — točno to se je
zgodilo s `half_tempo_guard`.

## Vrstni red vklapljanja — ena ročica naenkrat

1. **`swq_enabled`** — samo merilnik, ne spreminja obnašanja. Da nam številke, na katerih temelji vse naslednje.
2. Šele nato oktavna obramba (`toa_`, `tfg_`), ker je brez `swq` ne moremo oceniti.
3. `ts2_` samo, ko se lotimo skupinskega načina.

Pred vsakim korakom vnos v changelog: katera metrika, v katero smer, in vrstica za povrnitev.

## Vrzeli v testih

Brez lastne testne datoteke: `beat_drift_monitor`, `beat_twin_detector`, `signal_memory`,
`silence_detector`, `venue_calibrator`, `musical_section`, `pipeline_watchdog`.
`transient_guard` je pokrit posredno prek `beat_clock_test.dart`.

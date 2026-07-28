# DSP konfiguracija — stanje

Živi zapis o tem, **kaj je dejansko nastavljeno v produkciji**, ne kaj bi lahko bilo.
Dopolni ga vsakič, ko spremeniš vrstico v `dsp_version_config`.

Zgodovina sprememb je v [CHANGELOG.md](CHANGELOG.md). Seznam vseh A/B zastavic je v
[ab_flags.md](ab_flags.md).

---

## Kako sploh nastane vrednost

Štiri plasti, vsaka naslednja povozi prejšnjo, vse pa se **klampajo ob branju**:

1. **Dart privzeta vrednost** — prevedena v APK (`lib/core/dsp_params.dart`, ali polje v modulu).
2. **Fleet remote config** — vrstica v `dsp_version_config`, ključ = ime stolpca, izbrana po `app_version`.
3. **Naučen override na napravo** — iz telemetrije, per-device.
4. **Runtime seje** — kar se prilagodi med sejo.

Pomembna pravila:

- `applyMap()` uporabi samo vrednosti, ki pridejo kot `num`. **NULL stolpec = kot da ga ni** →
  velja Dart privzeta vrednost. Zato je dodajanje NULL stolpca vedno brez učinka.
- `fetchDspVersionConfig` namerno bere `.select()` (vsi stolpci). Eksplicitni seznam stolpcev je
  nekoč povzročil napako 42703, ki je 18 dni tiho ubila **vso** remote konfiguracijo. Ne vračaj tega.
- Zastavice za vklop so numerične: `>= 0.5` pomeni vklopljeno.
- **Ključ brez stolpca v `dsp_version_config` je v praksi trdo zaklenjen** na Dart privzeto vrednost —
  v terenu ga ni mogoče spremeniti.

## Baze

| | projekt | vloga |
|---|---|---|
| prod | `imnamasuyayjhpnujrdj` | živa; Supabase MCP je priklopljen sem |
| beta | `opgnspbhyatctxbtwpkx` | test; **pavziran, zagon blokiran zaradi omejitev plana** |

Mobilna app izbere bazo prek `dart_defines` (`prod.json` / `dev.json`).
Webapp ima runtime preklop v `lib/supabase.ts`.

---

## Kaj je nastavljeno v produkciji

Stanje na dan **2026-07-26**. Vsi ostali stolpci so NULL = velja Dart privzeta vrednost.

### 1.3.2 (ustvarjeno 2026-07-26) — 26 ključev — **aktualno izhodišče**

Vse iz 1.3.1 spodaj, **plus** šest vrednosti, povrnjenih iz 1.3.0:
`bc_bias_enabled=1`, `ugoff_enabled=1`, `se_ucm_pulse_only=1`, `se_weak_grace_beats=3`,
`se_lead_target_early_ms=75`, `se_color_fold_min_ms=0`; **plus** `htg_enabled=0`.

To je namensko **konzervativno izhodišče**: nič novega ni vklopljenega. Naprej gremo po eni
ročici naenkrat, vsakič z vnosom v changelog.

**Ročica št. 1 (2026-07-26):** `se_color_min_gap_frac = 0.85` (prej Dart privzeto 0.7).
Pri 177 BPM je doba 339 ms in 0,7 × 339 = 237 ms — **pod absolutnim dnom 250 ms**, zato je
tempo-relativna veja vrat sploh ni delovala. Pri 0,85 → 288 ms, naslednja legitimna doba pri
339 ms še vedno gre skozi. Povrnitev:
`update dsp_version_config set se_color_min_gap_frac = null where app_version = '1.3.2';`

Povrnitev cele verzije: `delete from dsp_version_config where app_version = '1.3.2';`
(naprave brez vrstice padejo na Dart privzete vrednosti — ne pusti tega stanja v produkciji).

### 1.3.1 (`first_seen_at` 2026-07-24) — 20 ključev

| ključ | vrednost | modul | kaj dela |
|---|---|---|---|
| `bpm_range_min` | 40.0 | BeatDetector | spodnja meja iskanja tempa |
| `bpm_range_max` | 192.0 | BeatDetector | zgornja meja iskanja tempa |
| `bpm_smoothing` | 0.8 | BeatDetector | glajenje BPM |
| `bpm_decay_default` | 0.94 | BeatDetector | razpad zaupanja v tempo |
| `bpm_max_missed` | 6 | BeatDetector | koliko zgrešenih dob pred resetom |
| `phase_correction` | 0.5 | BeatClock | moč P-korekcije faze |
| `phase_snap_win` | 0.15 | BeatClock | okno za pripenjanje faze |
| `thresh_base` | 0.45 | adaptivni prag | izhodiščni prag onseta |
| `thresh_min` | 0.3 | adaptivni prag | spodnja meja |
| `thresh_max` | 0.55 | adaptivni prag | zgornja meja |
| `thresh_nudge` | 0.03 | adaptivni prag | korak prilagajanja |
| `thresh_window_n` | 20 | adaptivni prag | dolžina okna |
| `thresh_bad_min_pct` | 0.08 | adaptivni prag | spodnji cilj deleža slabih |
| `thresh_bad_max_pct` | 0.45 | adaptivni prag | zgornji cilj deleža slabih |
| `native_silence_rms` | 0.002 | native | prag tišine (Kotlin/Swift) |
| `native_osf_beat_thresh` | 0.55 | native | prag OSF za dobo — **B-arm za nizek SNR** |
| `native_adaptive_osf_floor` | 0.28 | native | dno adaptivnega OSF — **B-arm** |
| `native_adaptive_osf_ios` | 1 | native | adaptivni OSF na iOS — **B-arm** |
| `aa_ng_knee` | 0.6 | AudioAnalyzer | koleno noise-gate — **B-arm** |

### 1.3.0 (`first_seen_at` 2026-07-17) — 17 ključev

Ista osnova kot 1.3.1 (brez `native_*` in `aa_ng_knee`), **plus šest, ki jih 1.3.1 ni podedovala**:

| ključ | 1.3.0 | 1.3.1 | modul |
|---|---|---|---|
| `bc_bias_enabled` | **1** | — | GridPhaseBias |
| `ugoff_enabled` | **1** | — | UnifiedBeatChain (goff) |
| `se_ucm_pulse_only` | **1** | — | SwapEffect |
| `se_weak_grace_beats` | **3** | — | SwapEffect |
| `se_lead_target_early_ms` | **75** | — | SwapEffect |
| `se_color_fold_min_ms` | **0** | — | SwapEffect |

> To je znana odprta regresija. Vrstica za 1.3.1 je nastala prazna in teh šest natuninganih
> vrednosti ni bilo prenesenih. Ker so `se_*` točno parametri menjave efektov, je to
> najverjetnejši razlog, da se efekti v 1.3.1 obnašajo drugače kot v 1.3.0.

---

### 1.3.1 — dodatno `htg_enabled=0` (2026-07-26)

Nastavljeno naknadno na živi verziji, ker je `half_tempo_guard` tekel privzeto vklopljen in
prepolavljal pravilno mrežo pri tišjem zvoku. Podrobnosti v changelogu.

## Vklopljeni moduli

**V 1.3.1 ni vklopljena nobena `*_enabled` zastavica.**

V produkcijski tabeli obstaja 21 `*_enabled` stolpcev. Vsi so NULL za 1.3.1, torej vsi
dark-launchani moduli tečejo na Dart privzeti vrednosti — kar je za skoraj vse **izklopljeno**.
To med drugim velja za: `half_tempo_guard`, `tempo_octave_arbiter`, `swap_quality`, `time_sync`,
`grid_phase_bias`, `textural_novelty`, `clarity` ikono.

Posledica: ti moduli v terenu **niso nikoli bili izmerjeni**.

---

## Stanje sheme

Prod `dsp_version_config` ima **304 stolpce** — ujema se z `supabase/bootstrap.sql`.

Ključi so **dveh vrst** in preveriti je treba obe:

1. **Register `DspParams`** — vseh 136 ključev ima svoj stolpec (preverjeno 2026-07-26).
   Preveritev: primerjaj `information_schema.columns` s ključi iz `lib/core/dsp_params.dart`.
2. **Modulski ključi, brani mimo registra** — modul jih vzame naravnost iz surovega cfg mapa v
   svojem `applyRemoteConfig()`. Generator, ki hodi po registru, jih **ne vidi**. Takih ključev je
   bilo 83 brez stolpca, torej trdo zaklenjenih; dodani 2026-07-26 (`toa_*`, `tg_*`, `bdm_*`,
   `bc_bias_*` ojačanja, `se_color_min_gap_*`, `se_stride_*`, `se_rms_gate_*`, `se_watchdog_*` …).
   Preveritev: `grep -rhoE "cfg\['[a-z0-9_]+'\]" lib` minus obstoječi stolpci.

**Prod (`imnamasuyayjhpnujrdj`) je popolnoma sinhroniziran** (preverjeno 2026-07-27): 304 stolpcev
v `dsp_version_config`, `beta_dsp_log.clarity` obstaja, `clar_icon_*` obstajajo, prožilec
`beta_dsp_log_append_arrays()` pokriva vseh 58 polj (0 manjkajočih). Za testiranje ni treba nič.

**Beta (`opgnspbhyatctxbtwpkx`) je pavziran in ga trenutno ni mogoče zagnati** — organizacija je
pod omejitvami brezplačnega plana (`"This organization is currently under service restrictions"`).
Zato pet migracij iz 2026-07-26 tam ni pognanih in tudi ne more biti. To ni ovira: vse testiranje
teče na prod (`dart_defines/prod.json`). Ko/če se beta odmrzne, je vrstni red:
`clarity_column` → `append_trigger_all_columns` → `clar_icon_columns` →
`unlock_remaining_registry` → `unlock_module_cfg_keys`.

**Migracij ni treba lepiti ročno.** Supabase MCP seže na prod; za katerikoli projekt v organizaciji
gre SQL skozi Management API z osebnim žetonom (`sbp_…` v `~/.claude.json`):
`POST https://api.supabase.com/v1/projects/{ref}/database/query` z `{"query": "…"}`.
Opomba za to okolje: `curl` tu pade z napako 43, če uporabiš zastavico `-w`.

---

## Posebni primeri

### Nov stolpec polja v `beta_dsp_log` mora v prožilec

Telemetrija se med sejo izpisuje po kosih. Prožilec `beta_dsp_log_append_arrays()` **doda** kos k
obstoječemu polju; stolpec, ki ga prožilec ne našteje, navaden UPDATE **prepiše**. Rezultat je
polje, ki vsebuje le zadnji kos in je zamaknjeno glede na `bpm`/`rms`/`swap_count`.

Tako je 27 stolpcev tiho beležilo napačne podatke do 2026-07-26. Ko dodaš stolpec, ga dodaj tudi
v prožilec — v `bootstrap.sql` in v migracijo. Pomočniki: `float_arr_take`, `int_arr_take`,
`text_arr_take`, `jsonb_take`. Ozki tipi (`real[]`, `smallint[]`) gredo skozi s pretvorbo.

### `clar_icon_*` ni v registru

`clar_icon_enabled`, `clar_icon_good`, `clar_icon_bad` se berejo **neposredno iz surovega cfg
mapa** v `visualizer_screen._applyQualityIconConfig()`, ne prek registra `DspParams`. Zato jih
generirana migracija za register ni zajela in ikona kakovosti zvoka ni bila nikoli vklopljiva.
Stolpci so od 2026-07-26 na produkciji (vsi NULL).

Če dodajaš podoben ključ, ki se bere mimo registra, ga **ročno** dopiši v `bootstrap.sql` —
generator ga ne bo videl.

### Umerjanje mikrofonskega merilnika

Pragovi v `_SignalMeter` in privzete vrednosti v `soundQuality()` so umerjeni na **izmerjeno**
koleno stradanja (54 302 telemetrijskih oken, 2026-07-26), ne na ročno izbrane vrednosti:

| rms | delež mrtvih oken |
|---|---|
| 0.0057 | 50 % |
| 0.0090 | 35 % |
| 0.0141 | 7 % |
| 0.0178 | 4 % |
| 0.0563 | 0.7 % |

Nad ~0.018 je gostota menjav ravna (2.4 → 3.1 na 2 s), zato tam saturiramo.
Aktualni pragovi: `_floor 0.009 / _mid 0.0127 / _strong 0.018`; `soundQuality` 0.009 / 0.018.

---

## Postopek za spremembo konfiguracije

1. Preveri, da stolpec sploh obstaja v ciljni bazi. Če ne → napiši migracijo v `supabase/`.
2. **Ena ročica naenkrat.** Vnaprej zapiši vrstico za povrnitev.
3. Zapiši vnos v [CHANGELOG.md](CHANGELOG.md): kaj, zakaj, katera metrika se mora premakniti in v katero smer.
4. Po meritvi: obdrži ali povrni — in to spet zapiši.

Vrstica za povrnitev je vedno oblike:

```sql
update dsp_version_config set <kljuc> = null where app_version = '<verzija>';
```

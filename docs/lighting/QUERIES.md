# Izhodiščne poizvedbe za osnovni efekt (faza 0 → faza 4)

Namen: iste poizvedbe pognati **znova po fazi 4** in primerjati z izhodiščem.
Brez tega izhodišča refaktorja ni mogoče dokazati.

Baza: prod `imnamasuyayjhpnujrdj`. Pognano prek `scripts/baseline.js` z vlogo
`crowd_agent` (session pooler, eu-west-1).

> **IZHODIŠČE ZAJETO IN PREVERJENO: 2026-09-13.** Verzije v podatkih: **1.5.1**
> (3 seje, 8 983 s) in **1.5.0** (1 seja, 1 371 s), vse `effect_style = 'basic'`.
> Ponovi z `node scripts/baseline.js` po fazi 4 in primerjaj.
>
> Preverba `fl_*`, ki je čakala deset izmen: stolpci `fl_enabled`, `fl_max_per_s`
> in `fl_delta_l` **obstajajo** (`double precision`), in na **vseh 16 verzijah**
> (1.3.0 … 1.5.2) so `0 / 3 / 0.1`. 16 vrstic vidnih, `bypassrls` deluje.
> `remote_cfg.miss` brez `fl_*` se preveri v naslednji seji z novim buildom.

**Obseg izhodišča:** `app_version like '1.5%'`, `ended_at is not null` — 4 seje,
10 354 s, vse `effect_style = 'basic'` (1.5.1 × 3, 1.5.0 × 1). Ozko. Pred fazo 4 je
smiselno nabrati še nekaj sej na isti kodi, da primerjava ne sloni na treh večerih.

## Senčne in mrežne metrike: **`platform = 'android'` v vsakem WHERE**

Velja za vse: `shadow_cv`, `shadow_mode_ratio`, `shadow_epoch_rate`,
`shadow_epoch_n`, `shadow_vs_actual`, `shadow_lock_time`, `grid_mode_ratio`,
`grid_epoch_rate`, `grid_epoch_n`, `grid_reanchor_count`, `grid_rupture_count`.

```sql
-- OBVEZNO v vsaki poizvedbi o senčnih/mrežnih metrikah, dokler G-19 ni popravljen.
where s.platform = 'android'
```

**Zakaj.** `GridInput.nowUs` je nativni žig `t`. Android pošilja
`now − captureLatencyMs` — oceno trenutka **zajema**; iOS pošilja `now` —
trenutek **oddaje**, ker `native_ts_comp_enabled` na iOS nima izvedbe. iOS tudi
ne pošilja `dspCaptureLatencyMs`, zato tega ne more nadomestiti prek `leadUs`.
Poleg tega `nativeOsf` na iOS ni beljen, zato je dno 0,25 iz §4.3 tam
neumerjeno. Mreža na iOS torej meri **drugo količino** (§15.26, §17.7).

Senčni način na iOS **teče** in podatki se zbirajo — uporabni bodo, ko bo G-19
popravljen. Iz meril sprejemljivosti pa so zunaj.

> Oznaka na polju ne zadošča. Prva agregatna poizvedba, ki jo bo kdo napisal čez
> tri tedne, bo imela en filter manj in iOS bo tiho nazaj noter. Zato je pravilo
> tukaj, in ko bo G-19 popravljen, se filter odstrani **na enem mestu**.

### Motilec, ki ga je treba segmentirati

`session_end.quality_profile` in `session_end.profile_downgrades`. Znižanje
profila spremeni `featureHz` in velikost bufferja, torej je isti telefon v dveh
profilih dva različna cevovoda. Prag za znižanje je na Androidu in iOS sprožen
z **različnim dogodkom** (G-18), zato se profil beleži in **ne popravlja**, dokler
A-roka ni zbrana.

```sql
-- primerjava mora biti znotraj profila, ne čez profile
group by (e.value ->> 'quality_profile')
```

---

## Q1 — Razdelitev menjav po poti

Meri: kolikšen delež slike je metronomski. Cilj po fazi 4: `grid` 100 %, `wd`/`tx`/`force` 0 %.

```sql
with ev as (
  select s.app_version, s.session_id, e
  from app_sessions s, lateral jsonb_array_elements(s.events) e
  where s.app_version like '1.5%' and s.ended_at is not null
), sw as (
  select app_version, k as path, sum((v)::text::numeric) n
  from ev, lateral jsonb_each(ev.e->'swaps') as x(k,v)
  where ev.e->>'e' = 'beat_sample'
  group by 1,2
)
select app_version, path, n,
       round(100*n/sum(n) over (partition by app_version),1) pct
from sw order by app_version desc, n desc;
```

**Izhodišče 1.5.1:** `uc` 5 329 (71,3 %) · `cm` 1 835 (24,6 %) · `ucm` 199 (2,7 %) ·
`wd` 101 (1,4 %) · `tx` 10 (0,1 %).
**Izhodišče 1.5.0:** `uc` 900 (76,1 %) · `cm` 257 (21,7 %) · `ucm` 11 (0,9 %) ·
`wd` 12 (1,0 %) · `tx` 2 (0,2 %).

---

## Q2 — Menjave, pulzi in anomalije po seji

Meri: hitrost menjav in razmerje menjava/pulz. Po fazi 4 mora `pulses` pri osnovnem
efektu iti na 0 (sloj pulza se odstrani), `swaps_per_s` pa se stisniti okoli
`1000/grid_min_interval_ms`.

```sql
with ev as (
  select s.session_id, s.app_version, s.duration_s, e
  from app_sessions s, lateral jsonb_array_elements(s.events) e
  where s.app_version like '1.5%' and s.ended_at is not null
)
select session_id, app_version, max(duration_s) dur_s,
  count(*) filter (where e->>'e'='beat_sample')  bs,
  count(*) filter (where e->>'e'='swap_drought') drought,
  count(*) filter (where e->>'e'='swap_burst')   burst,
  sum(coalesce((e->>'pulses')::numeric,0)) filter (where e->>'e'='beat_sample') pulses
from ev group by 1,2 order by 2 desc, 3 desc;
```

**Izhodišče:**

| Seja | Verzija | Trajanje | Menjav/s | Pulzov/s | `swap_drought` | `swap_burst` |
|---|---|---|---|---|---|---|
| `866c8859` | 1.5.1 | 5 643 s | 0,742 | 1,32 | 0 | 9 |
| `4e455394` | 1.5.1 | 2 643 s | 1,002 | 1,18 | 0 | 10 |
| `7c4e729b` | 1.5.1 | 697 s | 0,918 | 1,66 | 0 | 0 |
| `3dda6199` | 1.5.0 | 1 371 s | 0,862 | 1,36 | 0 | 23 |

Skupaj 1.5.1: 7 474 menjav / 8 983 s = **0,83 menjave/s**; 11 749 pulzov = **1,31 pulza/s**.

---

## Q3 — Menjave in razdelitev po seji v enem izpisu

```sql
with ev as (
  select s.session_id, s.app_version, s.duration_s, e
  from app_sessions s, lateral jsonb_array_elements(s.events) e
  where s.app_version like '1.5%' and s.ended_at is not null and e->>'e'='beat_sample'
), sw as (
  select session_id, app_version, duration_s, k path, sum(v::text::numeric) n
  from ev, lateral jsonb_each(ev.e->'swaps') x(k,v) group by 1,2,3,4
)
select session_id, app_version, duration_s,
  sum(n) swaps, round(sum(n)/duration_s,3) swaps_per_s,
  jsonb_object_agg(path, n) by_path
from sw group by 1,2,3 order by 2 desc, 3 desc;
```

**Izhodišče:** glej tabelo v Q2; razdelitve po seji so v
[FAZA0.md](FAZA0.md) §0.3.

---

## Q4 — Blokade odločitvene verige

Meri: koliko odločitev se parkira namesto izvede. **To je izhodišče za cilj
`blocks.pg = 0`** — v modelu epoh se ne parkira nič.

```sql
with ev as (
  select s.app_version, s.duration_s, e
  from app_sessions s, lateral jsonb_array_elements(s.events) e
  where s.app_version like '1.5%' and s.ended_at is not null and e->>'e'='beat_sample'
), b as (
  select app_version, k reason, sum(v::text::numeric) n
  from ev, lateral jsonb_each(ev.e->'blocks') x(k,v) group by 1,2
)
select app_version, jsonb_object_agg(reason, n) blocks, sum(n) total
from b group by 1 order by 1 desc;
```

**Izhodišče 1.5.1:** `pg` 4 855, `up` 53 (skupaj 4 908) proti 7 474 potrjenim menjavam
⇒ **39 % vseh odločitev parkiranih**.
**Izhodišče 1.5.0:** `pg` 802, `up` 2 (skupaj 804) proti 1 182 menjavam ⇒ 40 %.

---

## Q5 — Bas proti deležu reševalnih poti

Meri: ali nizek bas potiska sliko na watchdog/textural. Odgovor v fazi 0: ne.
Po fazi 4 mora biti delež reševalnih poti 0 v vseh koših — ker poti ni več.

```sql
with s as (
  select session_id, app_version, duration_s,
         (report->'audio_input'->>'bass_ratio')::numeric bass,
         (report->'audio_input'->>'clarity_score')::numeric clarity, events
  from app_sessions
  where ended_at is not null and duration_s > 300
    and report->'audio_input'->>'bass_ratio' is not null
    and effect_style='basic'
), ev as (
  select s.*, e from s, lateral jsonb_array_elements(s.events) e where e->>'e'='beat_sample'
), sw as (
  select session_id, app_version, duration_s, bass, clarity, k path, sum(v::text::numeric) n
  from ev, lateral jsonb_each(ev.e->'swaps') x(k,v) group by 1,2,3,4,5,6
)
select case when bass < 0.20 then 'a_bass<0.20'
            when bass < 0.28 then 'b_0.20-0.28'
            else 'c_bass>=0.28' end bucket,
  count(distinct session_id) sessions, round(avg(bass),3) avg_bass, sum(n) swaps,
  round(sum(n) filter (where path in ('wd','tx','txm'))*100.0/sum(n),2) pct_rescue,
  round(sum(n) filter (where path='cm')*100.0/sum(n),1) pct_cm,
  round(sum(n) filter (where path in ('uc','ucm'))*100.0/sum(n),1) pct_uc
from sw group by 1 order by 1;
```

**Izhodišče:** `bass < 0,20` — **0 sej**. `0,20–0,28` — 82 sej, reševalne poti 1,71 %.
`≥ 0,28` — 84 sej, reševalne poti 1,79 %.

---

## Q6 — Porazdelitev `bass_ratio` čez vse verzije

Meri: ali je akustično gradivo sploh kdaj bilo na terenu. Odgovor: ne.

```sql
select count(*) n,
 min((report->'audio_input'->>'bass_ratio')::numeric) min_bass,
 percentile_disc(0.05) within group (order by (report->'audio_input'->>'bass_ratio')::numeric) p05,
 percentile_disc(0.50) within group (order by (report->'audio_input'->>'bass_ratio')::numeric) p50,
 max((report->'audio_input'->>'bass_ratio')::numeric) max_bass
from app_sessions
where ended_at is not null and report->'audio_input'->>'bass_ratio' is not null
  and duration_s > 60;
```

**Izhodišče:** n = 188, min 0,218, p05 0,235, p50 0,279, max 0,371.

---

## Q7 — Žive vrednosti konfiguracije pulza

Meri: ali je sloj pulza sploh viden. Odgovor: ni — `se_pulse_gain = 0` na vseh
verzijah, torej je `_vsm` v `SwapEffect` vezan na izhod, ki se nikoli ne izriše.

```sql
select app_version, se_pulse_gain, se_hold_pulse, se_pulse_saturate,
       se_pulse_warmup_floor, se_pulse_conf_thresh, se_ucm_pulse_only
from dsp_version_config
where app_version in ('1.4.9','1.5.0','1.5.1','1.5.2')
order by app_version;
```

**Izhodišče:** `se_pulse_gain = 0` za 1.4.9, 1.5.0, 1.5.1 in 1.5.2.
`se_pulse_saturate = 0`, `se_pulse_warmup_floor = 0,4`, `se_ucm_pulse_only = 1`,
`se_hold_pulse` in `se_pulse_conf_thresh` sta `NULL` (velja Dart privzetek).

---

## Q8 — Seje po verziji in stilu (kontekst zajema)

Vedno pognati prvo — pove, katera vrstica `dsp_version_config` je sploh bila živa
(glej opozorilo o napačni vrstici v projektnem spominu).

```sql
select app_version, effect_style, count(*) n, sum(duration_s) dur_s, max(started_at) last_seen
from app_sessions
where app_version like '1.5%' and ended_at is not null
group by 1,2 order by 1 desc, 3 desc;
```

**Izhodišče:** 1.5.1 `basic` 3 seje / 8 983 s (zadnja 2026-09-12 18:12 UTC);
1.5.0 `basic` 1 seja / 1 371 s. Verzije 1.5.2 v bazi še ni, čeprav je to HEAD.

---

## Q9 — Razmiki menjav, segmentirani po stanju baterije

**Obvezno pred vsako izhodiščno meritvijo razmikov.** `setRuntimeQualityMultiplier`
([visualizer_effects.dart:1415-1419](../../lib/features/visualizer/visualizer_effects.dart#L1415-L1419))
raztegne `_gapFloorLockedMs`, `_gapFloorSearchingMs` in `_strongMinGapMs` z 1,0 / 1,5
/ 2,5 glede na baterijo in termalno stanje ob začetku seje. Seja pri 10 % baterije
teče v drugačnem ritmu kot ista skladba pri 90 %. Nesegmentirano povprečje meša dve
različni predstavi v eno številko (vrzel **G-17**; popravek je v fazi 4).

```sql
with ev as (
  select s.session_id, s.app_version, s.duration_s, s.battery_start,
         s.low_power_mode, s.thermal_peak, e
  from app_sessions s, lateral jsonb_array_elements(s.events) e
  where s.app_version like '1.5%' and s.ended_at is not null
    and e->>'e'='beat_sample' and s.effect_style='basic'
), sw as (
  select session_id, app_version, duration_s, battery_start, low_power_mode,
         thermal_peak, sum(v::text::numeric) n
  from ev, lateral jsonb_each(ev.e->'swaps') x(k,v)
  group by 1,2,3,4,5,6
)
select case
         when low_power_mode then 'x_low_power'
         when thermal_peak in ('critical','serious') then 'y_thermal'
         when battery_start < 0.05 then 'a_batt<5%'
         when battery_start < 0.15 then 'b_batt<15%'
         else 'c_normal' end bucket,
       count(*) sessions, round(avg(battery_start),1) avg_batt,
       sum(n) swaps, round(sum(n)/sum(duration_s),3) swaps_per_s
from sw group by 1 order by 1;
```

**Izhodišče:** vse štiri 1.5.x seje padejo v `c_normal` (multiplikator 1,0), zato je
izhodišče 0,83 menjave/s **nesegmentirano veljavno za ta zajem** — a samo zanj. Ko
bo sej več, ta poizvedba pokaže, ali se primerjava sploh sme sešteti.

**Pravilo za fazo 4:** `swap_interval_cv` primerjaj samo znotraj istega koša. Če je
koš `c_normal` premajhen, raje počakaj na več sej, kot da mešaš koše.

---

## Q10 — `swap_interval_cv` (glavna metrika faze 4)

Doda se v `beat_sample` 2026-09-13. **Na 1.5.x sej s to metriko še ni** — izhodišče
nastane šele s prvim buildom, ki jo nosi. Zato ta poizvedba danes vrne prazno; poženi
jo po prvem terenskem večeru na novem buildu, **preden** se `GridEngine` vklopi.

```sql
with ev as (
  select s.session_id, s.app_version, s.battery_start, s.low_power_mode,
         s.thermal_peak, e
  from app_sessions s, lateral jsonb_array_elements(s.events) e
  where s.ended_at is not null and s.effect_style='basic'
    and e->>'e'='beat_sample'
    and e ? 'swap_interval_cv'
)
select app_version,
       case when low_power_mode
              or thermal_peak in ('critical','serious')
              or battery_start < 15 then 'damped' else 'normal' end bucket,
       count(*) windows,
       round(avg((e->>'swap_interval_cv')::numeric), 3)  cv_mean,
       percentile_disc(0.5) within group (
         order by (e->>'swap_interval_cv')::numeric)     cv_p50,
       percentile_disc(0.95) within group (
         order by (e->>'swap_interval_cv')::numeric)     cv_p95,
       percentile_disc(0.95) within group (
         order by (e->>'grid_jitter_p95')::numeric)      jitter_p95,
       max((e->>'grid_jitter_max')::numeric)             jitter_max,
       sum(coalesce((e->>'grid_drought')::int, 0))       droughts,
       sum(coalesce((e->>'cad_chg')::int, 0))            cadence_changes,
       count(*) filter (where (e->>'swap_gap_n')::int >= 20) windows_n20,
       round(avg((e->>'swap_gap_n')::numeric), 1)        gaps_per_window
from ev group by 1,2 order by 1 desc, 2;
```

**Cilji po fazi 4** (v3 §13): `cv_p50 < 0.03`, `jitter_p95 < 25` ms, `droughts = 0`.

**Kako brati:**
- Metrika meri **enakomernost, ne hitrosti.** Enakomerno napačen tempo (vsak razmik 2×
  predolg, a enak) da `cv = 0`. Hitrost je `ev_s` in `sgap`.
- Bimodalno okno (pol razmikov 1 doba, pol 2) se pokaže kot **visok `cv` in `drought = 0`**
  — mediana pade med grbi. To je pravilno branje: neenakomernost, ne izpad.
- `swap_gap_n < 5` ⇒ metrike v tistem oknu ni (premalo vzorcev, da bi bila smiselna).
  Pri 0,83 menjave/s je v 10 s oknu ~7 razmikov, torej večina oken kvalificira.
- **Cilj `jitter_p95 < 25` ms velja SAMO za okna z `swap_gap_n >= 20`.** Nearest-rank
  p95 je pri n = 7 kar maksimum in se od njega loči šele okoli n = 20 — ista številka
  torej pomeni dve različni statistiki, odvisno od tega, koliko menjav je okno slučajno
  vsebovalo. Zato je poleg izpisan `grid_jitter_max`: kjer sta enaka, gledaš maksimum.
  Stolpec `windows_n20` pove, koliko oken sploh kvalificira. Pri današnjih ~7 razmikih
  na okno jih **ne bo nobeno** — dokler je tako, beri `jitter_max`, ne `jitter_p95`.
- **`cad_chg > 0` označuje okno s spremembo kadence (stride).** Tako okno je bimodalno
  po konstrukciji in ima visok `cv` iz pravilnega razloga. Označena so, ne izločena —
  filtriranje je odločitev bralca. Po `GridEngine` to postane sprememba `epoch_id`.
  Za primerjavo "čiste" enakomernosti dodaj `and coalesce((e->>'cad_chg')::int,0) = 0`.
- Povprečje CV-jev čez okna je namenoma boljše od CV-ja čez celo sejo: sejni CV bi
  zlil menjave tempa med skladbami v "neenakomernost", ki to ni.
- Stolpec `bucket` je obvezen — glej Q9 (G-17).

---

## Q11 — `fol_stale`: koliko časa klient visi brez gostovega paketa (Q-4)

Meri, ali je napaka Q-4 teoretična ali resnična. Klient po izteku `_gridCoastMs` (30 s)
ostane v `followerMode` brez vira menjav in lahko obstane na eni barvi
([visualizer_screen.dart:3272](../../lib/features/visualizer/visualizer_screen.dart#L3272)).
Popravek je namenoma odložen v fazo 4 — pod `GridEngine` pravilno vedenje ni prehod na
reaktivno pot, ki jo brišemo. Najprej meritev.

```sql
with ev as (
  select s.session_id, s.app_version, e
  from app_sessions s, lateral jsonb_array_elements(s.events) e
  where s.ended_at is not null and s.role = 'client'
    and e->>'e'='beat_sample' and e ? 'fol_stale'
)
select app_version, count(distinct session_id) sessions, count(*) windows,
       percentile_disc(0.95) within group (
         order by (e->>'fol_stale')::numeric) stale_p95_s,
       max((e->>'fol_stale')::numeric)        stale_max_s,
       count(*) filter (where (e->>'fol_stale')::numeric >= 30) over_coast,
       count(*) filter (where (e->>'fol_stale')::numeric >= 4)  over_fresh
from ev group by 1 order by 1 desc;
```

**Odločitveno pravilo:** `over_coast = 0` čez vse seje ⇒ napaka je teoretična, počakamo
na fazo 4. `over_coast > 0` ⇒ popravimo prej. `over_fresh` (nad `_gridStaleMs` = 4 s) je
zgodnji signal, da omrežje ni zdravo, tudi če coast nikoli ne poteče.

**Izhodišče:** ni ga — metrika pride s tem buildom, in v zajemu 1.5.x ni skupinskih sej.

---

## Q12 — Karta seje: vse, kar rabi večer A/B, v štirih poizvedbah

Napisano 13. 9. 2026 **pred** sejama A in B, in **preizkušeno** na
`4763923d`, `e19576de` in `2240e19d`, da naslednji dan ni presenečenj.

> **Dve tabeli, ne ena.** Naloga je govorila o `beta_dsp_log`, a polovice teh
> meritev tam ni in nikoli ni bilo: `swap_interval_cv`, razdelitev menjav po
> poti, `dl_flash_s`, `brt_dhist` in `bc_conf_*` živijo v `app_sessions.events`
> (dogodek `beat_sample`). `beta_dsp_log` ima stanja ure in RMS kot **polja na
> sejo**, eno vrednost na vedro. Ključ je `session_id` v obeh.

Vsi štirje bloki vzamejo isti seznam sej.

### Q12a — glasnost in čas v stanjih ure (`beta_dsp_log`)

```sql
with b as (
  select session_id,
         unnest(t_s) as t, unnest(locked_pct) as lk, unnest(drifting_pct) as dr,
         unnest(searching_pct) as se, unnest(rms) as rms
    from beta_dsp_log
   where session_id in ('<SEJA>')
)
select session_id,
       count(*) as buckets, max(t) as span_s,
       round(avg(lk)::numeric, 3)  as locked,
       round(avg(dr)::numeric, 3)  as drifting,
       round(avg(se)::numeric, 3)  as searching,
       round(avg(rms)::numeric, 4) as rms_avg,
       round(max(rms)::numeric, 4) as rms_max
  from b group by 1 order by 3 desc;
```

**Izmerjeno 13. 9. 2026:**

| seja | span | locked | drifting | searching | rms_avg |
|---|---|---|---|---|---|
| `4763923d` prava glasba | 1020 s | **0,964** | 0,030 | 0,006 | 0,0377 |
| `e19576de` prava glasba | 233 s | **0,838** | 0,070 | 0,092 | 0,0313 |
| `2240e19d` tih klik | 150 s | **0,182** | 0,126 | **0,692** | **0,0072** |

> `rms` je **po AutoGainu**. Za surovo raven je `raw_rms` v `beat_sample`, Q12b.

### Q12b — dobe, enakomernost menjav, nova števca ure (`app_sessions`)

```sql
select s.session_id, s.app_version, s.duration_s,
       count(*) filter (where e->>'e' = 'beat_sample')            as win,
       sum(coalesce((e->>'beats')::int, 0))                       as beats,
       round(avg((e->>'raw_rms')::numeric), 4)                    as raw_rms,
       count(*) filter (where e ? 'swap_interval_cv')             as cv_win,
       round(avg((e->>'swap_interval_cv')::numeric)
             filter (where e ? 'swap_interval_cv'), 3)            as cv_avg,
       min((e->>'swap_interval_cv')::numeric)                     as cv_min,
       -- od gradnje 1.6.1+45 naprej: kateri člen potrditve pada
       sum(coalesce((e->>'bc_conf_nat')::int, 0))                 as conf_native,
       sum(coalesce((e->>'bc_conf_osf')::int, 0))                 as conf_onset,
       sum(coalesce((e->>'bc_miss_n')::int, 0))                   as misses
  from app_sessions s, jsonb_array_elements(s.events) e
 where s.session_id in ('<SEJA>')
 group by 1, 2, 3;
```

**Izmerjeno:** `4763923d` cv **0,189** čez 105 oken, `e19576de` **0,227** čez 21,
`2240e19d` 0,347 čez 2. Cilj je **0,03**.

`bc_conf_*` je v teh treh **0** — števci so prišli z gradnjo **+45**, te seje so
iz **+44**. Jutri bodo polni, in razmerje `conf_native : conf_onset` je tisto,
kar pove, kateri člen potrditve pada.

### Q12c — razdelitev menjav po poti, posebej `wd`

```sql
with w as (
  select s.session_id, e
    from app_sessions s, jsonb_array_elements(s.events) e
   where s.session_id in ('<SEJA>') and e->>'e' = 'beat_sample'
)
select session_id,
       sum(case when k = 'uc'  then v::int else 0 end) as uc,
       sum(case when k = 'cm'  then v::int else 0 end) as cm,
       sum(case when k = 'ucm' then v::int else 0 end) as ucm,
       sum(case when k = 'wd'  then v::int else 0 end) as wd,
       sum(case when k = 'tx'  then v::int else 0 end) as tx,
       sum(v::int)                                     as total,
       round(100.0 * sum(case when k = 'wd' then v::int else 0 end)
             / nullif(sum(v::int), 0), 1)              as wd_pct
  from w, jsonb_each_text(w.e->'swaps') as kv(k, v)
 group by 1 order by 6 desc;
```

**Izmerjeno, in to popravlja prejšnje branje:**

| seja | uc | cm | wd | **wd %** |
|---|---|---|---|---|
| `4763923d` | 511 | 265 | 8 | **1,0 %** |
| `e19576de` | 40 | 167 | 6 | **2,8 %** |
| `2240e19d` tih klik | 12 | 2 | 27 | **62,8 %** |

> »Barvo premika samo watchdog« je bilo **dejstvo o tihem kliku, ne o kodi.**
> Na pravi glasbi je watchdog 1–3 %.

### Q12d — bliski in zapisi svetlosti (`dl_*`, `brt_*`, od 1.6.1+44)

```sql
with w as (
  select s.session_id, e
    from app_sessions s, jsonb_array_elements(s.events) e
   where s.session_id in ('<SEJA>') and e->>'e' = 'beat_sample'
)
select session_id,
       round(avg((e->>'dl_flash_s')::numeric), 2)                as dl_flash_s,
       max((e->>'dl_flash_s')::numeric)                          as dl_flash_s_max,
       count(*) filter (where (e->>'dl_flash_s')::numeric > 3)   as win_over_3,
       round(avg((e->>'dl_max')::numeric), 3)                    as dl_max,
       sum((e->>'brt_writes_n')::int)                            as brt_writes,
       round(avg((e->>'brt_writes_min')::numeric), 1)            as brt_per_min
  from w group by 1;
```

```sql
-- porazdelitev |delta| svetlosti; prvi razred je TOČNO pod brt_write_eps
with w as (
  select s.session_id, e
    from app_sessions s, jsonb_array_elements(s.events) e
   where s.session_id in ('<SEJA>')
     and e->>'e' = 'beat_sample' and e ? 'brt_dhist'
),
h as (
  select session_id, ord, val::int as n
    from w, lateral jsonb_array_elements_text(w.e->'brt_dhist')
         with ordinality as t(val, ord)
)
select session_id,
       sum(n) filter (where ord = 1) as lt_eps,
       sum(n) filter (where ord = 2) as eps_to_10x,
       sum(n) filter (where ord = 3) as x10_to_30,
       sum(n) filter (where ord = 4) as gt_30x,
       round(100.0 * sum(n) filter (where ord = 1) / nullif(sum(n), 0), 1)
         as pct_too_small
  from h group by 1;
```

**Izmerjeno:**

| seja | `dl_flash_s` | max | okna > 3/s | zapisi/min | delta pod pragom |
|---|---|---|---|---|---|
| `4763923d` | 0,76 | 1,7 | **0** | **25,1** | **96,2 %** |
| `e19576de` | 0,94 | 1,31 | **0** | **41,9** | **92,7 %** |

Tri stvari naenkrat:

1. **Nobenega okna čez 3 bliske/s na pravi glasbi.** §13.4 je odgovoril na
   vprašanje, ki ga števec dogodkov brez ΔL ni mogel.
2. **Prag zapisa že dela:** 600 zapisov/min → 25–42, brez stopenjskega načina.
3. **96 % ponujenih vrednosti je pod pragom**, in vsak zapis, ki pade skozi, je
   v razredu `eps..10·eps` — nobenega čez 0,05. Natanko »veliko majhnih delt«,
   in to je A roka, proti kateri se meri `brt_stepped = 1`.

## Česar te poizvedbe NE zmorejo

- **`swap_interval_cv`** — **rešeno 2026-09-13**, glej Q10. Prej je telemetrija imela
  samo `gap_p05`, ki meri razmike med *vizualnimi dogodki* (menjava **ali** pulz), ne med
  dvema menjavama ([session_event_logger.dart:738](../../lib/core/session_event_logger.dart#L738)).
  Metrika je zdaj v `beat_sample`, a **izhodišča iz starih sej ni** — nastane šele s
  prvim buildom, ki jo nosi, in mora nastati **pred** vklopom mreže.
- **`swap_burst` je tumbling, ne sliding** okno
  ([session_event_logger.dart:952](../../lib/core/session_event_logger.dart#L952)) —
  števila so spodnja meja.
- **Števca vetov basa ni**, zato Q5 ostane opazovalen, ne vzročen.

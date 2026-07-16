# A/B Flags & Dark-Launch Register

Enotni seznam vseh remote-config flagov (dark-launch / A/B). Vklop se nastavi
per `app_version` v Supabase tabeli `dsp_version_config`.

**Pravilo branja:** `null` v bazi = uporabi Dart privzeto vrednost. Nekateri
flagi so **obrnjeni** (Dart default ON), zato `null` NE pomeni "ugasnjeno".
Enable je numeričen: `>= 0.5` ⇒ ON.

**Status snapshot: 2026-07-13, živa verzija 1.3.0.** Za sveže stanje poženi
poizvedbo na dnu.

---

## Aktivni eksperimenti (na 1.3.0 eksplicitno vklopljeni v bazi)

| Flag | Dart default | 1.3.0 | Kaj naredi | A/B pričakovanje |
|------|--------------|-------|------------|------------------|
| `ts2_enabled` | OFF | **1 (ON)** | Dvosmerni (NTP) clock sync med napravami v skupini; ping/pong RTT namesto enosmernega offseta. `lib/audio/time_sync.dart` | Manjši cross-device razmik menjav (`--grid-spread` p50/p95) |
| `grid_sync_enabled` | ON (obrnjen) | **1 (ON)** | SP2 host-driven skupna beat-mreža — host vodi menjave za vse. `visualizer_screen.dart` | Sinhronost menjav med napravami |

## Telemetrija (brez spremembe delovanja)

| Flag | Dart default | 1.3.0 | Kaj naredi | Opomba |
|------|--------------|-------|------------|--------|
| `swq_enabled` | OFF | **1 (ON, staged)** | SwapQualityMonitor — meri timing menjav (zgodaj/pravočasno/pozno v ms) + pokritost (razmak v beatih). `lib/audio/swap_quality_monitor.dart` | **Koda še ni v zgrajenem APK-ju** — flag je vklopljen, aktivira se ob naslednjem buildu. Ključi: `swq_tol_ms`, `swq_min_conf` |

## Namerno ugasnjeno

| Flag | Dart default | 1.3.0 | Kaj naredi | Zakaj OFF |
|------|--------------|-------|------------|-----------|
| `hb_fold_enabled` | OFF | null (OFF) | Half-beat tempo folding v detektorju za hitre skladbe (>165 bpm). `beat_detector.dart` | EVERY-BEAT pravilo: testiran na 1.2.8 (=1), ni prestal → padel na 1.3.0 |
| `clar_icon_enabled` | OFF | — (nov) | Coaching ikona kvalitete zvoka v sessionu (3 stanja: dobro/vmes/slabo), snapshot ob tapu, na vseh vlogah (host/solo = `clarity`, client = hostov `bpmConfidence`). `visualizer_screen.dart` + `sound_quality.dart` | Nov dark-launch, koda še ni v APK. Dostavljiv prek `dsp_config` v2 JSONB (brez migracije). Pragova: `clar_icon_good`=0.6, `clar_icon_bad`=0.3 |

## Že vgrajeno (promovirano — NISO več aktivni A/B; default ON)

Ti flagi so A/B že prestali in ostali prižgani. Na 1.3.0 so `null` = ON. Obstajajo
kot kill-switchi, ne kot eksperimenti.

| Flag | Kaj naredi |
|------|------------|
| `native_band_norm_enabled` | Per-band running-max normalizacija v native computeBands + ring-buffer sub-bass |
| `aa_native_gate_enabled` | Native onset gate v analyzerju |
| `aa_tempo_dwell_enabled` | Tempo dwell/histereza (octave stabilnost) |
| `clar_enabled` | Clarity estimator — low-SNR obravnava, grid-trust |
| `dtn_enabled` | Device-normalized trigger thresholdi (namesto absolutnih konstant) |
| `se_groove_enabled` | Flywheel-only "groove" menjave, ko je OSF tih |
| `se_min_gap_enabled` | Rate-limit menjav (min ~330 ms razmik; noben beat ni izpuščen, le omejen) |
| `se_textural_novelty_enabled` | Beat-less timing (Foote novelty) za textural takeover |

## Ne-boolean parametri

| Ključ | 1.3.0 | Kaj |
|-------|-------|-----|
| `phase_correction` | 0.500 | Jakost P-korekcije beat grida (0–1), ne on/off |

---

## Sveže stanje iz baze

Poženi v Supabase (projekt `CrowdBackend`, `opgnspbhyatctxbtwpkx`):

```sql
SELECT app_version, ts2_enabled, grid_sync_enabled, swq_enabled,
       hb_fold_enabled, native_band_norm_enabled, aa_native_gate_enabled,
       aa_tempo_dwell_enabled, clar_enabled, dtn_enabled, se_groove_enabled,
       se_min_gap_enabled, se_textural_novelty_enabled, phase_correction
FROM dsp_version_config
ORDER BY app_version DESC
LIMIT 5;
```

Vse flag-stolpce naštej z:

```sql
SELECT column_name FROM information_schema.columns
WHERE table_name = 'dsp_version_config'
  AND (column_name LIKE '%_enabled' OR column_name LIKE 'enable_%')
ORDER BY column_name;
```

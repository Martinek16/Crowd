# issue-127 — Resolve PLL anti-phase (`bl_pr_pll`) & native-source lead bias (`shc_nat_lead_bias_ms`)

Status: implemented (dark-launched, 1.0.0+161).

## Field evidence (1.0.0+160, iPhone 12, ~4 h music)
- `e13a829f` (Pulse, 101.4 min, **9.0/10**, `bl_pr` A/B): `bl_pr=1` cut failed windows `32.2 % -> 21.0 %`, `off_beat` `22.7 % -> 16.4 %`, `irregular` `9.2 % -> 4.6 %`. Promoted `bl_pr=1` in live `dsp_config` row 35.
- Remaining #1 problem on the dashboard: **`On the beat` 73 % (-0.8 pts)** — webapp flags *"mostly when the native estimator was driving the tempo (64 % vs 44 %)"*.
- Deep analysis of `beat_sample.hoffr50` split by `src_nat`:
  1. **PLL anti-phase:** Even with `bl_pr=1`, `src_nat >= 0.5` windows still had **31.6 %** anti-phase (`|hoffr50| > 140 ms`) in both `e13a829f` (Pulse) and `15745d14` (Flash), because `PhaseResolver.applies('pll')` returned `false` (only `nb`/`osf` were resolved).
  2. **Systematic native early shift:** Across all 3 effects when `src_nat >= 0.5`, `hoffr50` median is **25–40 ms early** (`e13a829f` Pulse `-30 ms` vs `+9 ms`; `15745d14` Flash `-40 ms` vs `-21 ms`; `096d0dcd` Basic `-24 ms` vs `-6 ms`).

## Change (all dark-launched, default OFF)
1. `lib/audio/phase_resolver.dart`: add `includePll` (`bl_pr_pll`, default `false`, numeric `>= 0.5`) and `appliesTo(src)`. When `bl_pr=1` and `bl_pr_pll=1`, `PhaseResolver` also resolves 180° anti-phase on `liveSrc == 'pll'` using the existing broadband attack vote-hysteresis and `phaseOnly: true` snap (never touching `bass`/`b01`).
2. `lib/audio/show_clock.dart`: call `_phaseRes.appliesTo(liveSrc)` instead of `PhaseResolver.applies(liveSrc)`; add `shc_nat_lead_bias_ms` (default `0.0`, clamped `-60..60` ms) applied to `leadMs` in `tickBasic` and `tickStandalone` only when `a.bpmSourceIsNative` is true.
3. `lib/features/visualizer/visualizer_screen.dart`: log `bprp` (`bl_pr_pll`) and `shnl` (`shc_nat_lead_bias_ms`) in `remote_cfg`.

## A/B expectation
- Arm B1: `bl_pr_pll=1` → `|hoffr50| > 140 ms` drops on `src_nat >= 0.5` windows; `On the beat` rises from ~73 % toward **85 %+** across all 3 effects.
- Arm B2 (separate A/B): `shc_nat_lead_bias_ms=-25` → `hoffr50` median on `src_nat >= 0.5` centers near `0 ms`.

## Revert
Set `bl_pr_pll=0` and/or `shc_nat_lead_bias_ms=0` in `dsp_config` (or revert this branch).

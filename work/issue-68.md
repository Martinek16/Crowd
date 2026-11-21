# Issue 68 — UI Consistency, No-Swipe Visualizer & 1.7.2 Config Sync (`1.7.2+148`)

## Context & Problem
Before starting field verification of `1.7.2+148`, seven UI/visualizer refinements remained uncommitted in the working tree, while the local config snapshot (`tools/eval/config/1.7.2.json`) had drifted from live `dsp_config` row 10 (`11` keys out of sync from Issues 66–67) and `net_wifi_locks_enabled` was still `0` in prod.

## Changes
1. **Unified Warm Charcoal Dark Theme & Card Surface (`lib/common/app_colors.dart`, `lib/common/crowd_tokens.dart`, `lib/features/home/widgets/home_pages.dart`):**
   - Replaced navy-tinted dark tokens (`#111A24`, `#17222F`, `#273A4E`) with warm charcoal tones (`#161513`, `#1D1B18`, `#2B2824`) matching the warm sand light palette, and aligned `light.surface` / `AppColors.surfaceAlt` (`#EAE3CC`) and `cardFill => optionCard`.
   - Updated `AudioPage` / `_AudioFacts` to use `t.cardFill` and `SubpageDivider` without nested container borders.
2. **Setup & QR Invite Refinement (`lib/features/settings/setup_cards.dart`, `lib/features/settings/setup_screen.dart`):**
   - Simplified `EffectCard` to render static iconic previews (`_stillT`) without an `AnimationController` loop.
   - Cleaned up the invite QR modal (`side` up to `320.0`, `t.surface` background, `CrowdTokens.light.bg`/`text` for exported QR images, compact join code tap area).
3. **Accidental Swipe Prevention During Shows (`lib/features/visualizer/visualizer_screen.dart`, `lib/features/visualizer/visualizer_intro_overlay.dart`):**
   - Removed horizontal swipe effect cycling (`_onHorizontalDragStart`, `_handleHorizontalSwipe`, `_canSwipeEffect`) and its hint text from both the visualizer pill and `VisualizerIntroOverlay` so holding or moving a phone during a concert cannot accidentally switch effects.
4. **Live `dsp_config` Sync & Group Wi-Fi Locks (`tools/eval/config/1.7.2.json`):**
   - Set `net_wifi_locks_enabled=1` in live `dsp_config` row 10 so Android group mode acquires low-latency + high-perf Wi-Fi locks during active shows (`NetworkLockService`), eliminating DTIM power-save buffering lag.
   - Synced `tools/eval/config/1.7.2.json` from live `dsp_config` row 10 (`235` keys, `v2_only=true`) and removed accidental `tools/eval/config/--check.json`.

## Verification
- `flutter analyze --no-pub`: `No issues found!`.
- `flutter test --no-pub test/common/app_colors_test.dart test/common/crowd_avatar_test.dart test/common/show_card_test.dart test/features/home test/features/settings test/features/startup/onboarding_sheet_test.dart test/features/visualizer`: `589` tests passed.
- `flutter test --no-pub test/core/session_report_test.dart test/platform`: `45` tests passed.
- `tools/cfg_write.sh check`: `OK: dsp_config row 10 carries the complete config for 1.7.2 (235 keys)`.
- `python .claude/hooks/verify.py`: run before commit.

# 01 — Product Vision vs. Reality

## 1. Stated Product Vision

Across `C:\Crowd\CROWD.md`, `C:\Crowd\NACRT_LANSIRANJE.md`, `CLAUDE.md`, and `docs/SPEC.md`, Crowd's vision is clear and compelling:

- **Core concept:** Turn everyday smartphones in an audience into a synchronized, music-reactive light show—zero dedicated LED wristbands, DMX hardware, or internet connection required.
- **Target UX:** **Open → Connect → Enjoy.** Users should never see technical complexity or have to tune sensitivity, BPM ranges, or network settings.
- **Visual simplicity (`docs/SPEC.md` R1–R4):** Two palette colors with hard cuts (no muddying blends or random flashes), smooth energy-following brightness, and natural cadence aligned with musical rhythm (1, 2, or 4 main beats; calming down in drumless breakdowns; never freezing dark during music).
- **Operational philosophy:** Remote fleet tuning via config + telemetry so improvements ship without forcing app releases.

---

## 2. Where Reality Matches the Vision (Facts)

1. **Zero-tuning end-user experience:** The redesigned Home → Setup → Visualizer flow exposes only essential user controls (palette, effect style, Public/Private room toggle, Music Brightness, Torch toggle) and keeps all 235 DSP/network knobs server-controlled (`dsp_config`).
2. **Cohesive hardware-inspired UI:** `CrowdTokens` / `AppColors` implement a distinct tactile aesthetic (terracotta `#C4472F`, sage green `#4C875A`, warm amber `#C06F1E`, sand `#EFE9D3`, warm charcoal `#161513`), verified by anti-slop unit tests (`test/common/app_colors_test.dart`).
3. **Offline-first P2P foundation (Android):** UDP broadcast/unicast + Wi-Fi Aware (NAN) + BLE GATT + Local-Only Hotspot + BT/USB tethering allow phones to discover and join rooms without internet or external servers.
4. **Hard two-color visual discipline (SPEC R4):** Live config (`se_pulse_gain = 0`, `sl_jump` off) enforces clean two-color palette cuts (`0` or `1`) in `SwapEffect`.

---

## 3. Where Reality Diverges from "Open → Connect → Enjoy"

| Vision Promise | Actual Implementation Gap (Verified Fact) | User Impact |
|---|---|---|
| **Instant Solo or Group Start** | `SetupScreen.initState` (`setup_screen.dart:271, 395-396`) unconditionally forces `groupEnabled = true`, `role = host`, and requests Nearby/BLE/Location permissions. Solo mode is unreachable. | A user who just wants a solo phone light show at home/concert is forced through Android Nearby/Location permissions and radio hosting. |
| **Simple Onboarding** | First-time users hit **4–5 consecutive modal/permission gates** before seeing music react: `OnboardingSheet` (3–4 slides + mandatory checkbox + Mic prompt) → `_DemoPromptSheet` (telemetry opt-in) → Android Nearby/BLE permissions → `VisualizerIntroOverlay` → Android `BatteryOptimizationPrompt` + OS Doze dialog. | High first-run drop-off; feels cluttered and permission-heavy compared to "Open → Enjoy". |
| **Join via Nearby, QR, or 6-char Code** | Host shares an invite QR (`https://crowdapp.live/join/{CODE}`) and copies `{CODE}`, **but** `GroupModeScreen` (the only screen with a code input field) is unreachable dead code, and no Android App Links / iOS Universal Links exist. | Anyone receiving a 6-character code or tapping a shared link outside the app has **no way to join** unless they are physically near enough for discovery or scan a QR with the in-app camera. |
| **Seamless Multi-Phone Sync** | Works in architecture for small Android Wi-Fi/NAN groups, **but** iOS networking has a Swift compile error (`BlePlugin.swift:114`), missing multicast/hotspot entitlements, and broken `WifiAwareStub.swift` handlers; 0 multi-phone field measurements exist in `work/issue-24.md`. | Mixed Android+iOS groups—the normal real-world case at any party or concert—cannot reliably discover or stay synced today. |
| **Natural Live Music Reaction** | Offline eval (`eval/score.json`) shows **51/65 synthetic tracks fail** (`calm` mean 6.06/100, startup median 5.81s > 5s gate, stride locked to 2 across 94.4% of swaps regardless of onset density) and **0 real tracks scored**. | Real-world quiet rooms, vocals, drumless breakdowns, and transitions still trigger frequent DSP tuning cycles. |
| **Controlled, Safe Updates** | `showForceUpdateDialog` (`startup_screen.dart:131`) pops the dialog without opening Play Store/App Store and skips Home initialization (`home_screen.dart:85`). | Force-update mechanism cannot enforce safe minimum versions or fix broken fleet builds. |

---

## 4. Product Positioning Tension (Party Utility vs. Pro Concert Scale)

**Observation & Strategic Gap:**
- `CROWD.md`, `landing/index.html`, and `webapp` (`MeshCrowdTab.tsx:121` *"Max Cluster: Unlimited"*) frame Crowd as working at **festivals and concerts with unlimited phones without internet**.
- **Engineering fact:** As detailed in [06-networking-and-sync.md](file:///c:/Crowd/crowd/docs/product-audit/06-networking-and-sync.md), the current single-phone star topology (107 B UDP `syncTick` at 30 Hz + 1 Hz `roomAnnounce` + `255.255.255.255` + `/24` broadcasts + SoftAP 8–10 STA cap + NAN ~4–8 data-path cap) **cannot support 100–500+ devices**, and venue Wi-Fi APs typically enforce client isolation and block L2 broadcast.
- **Implication:** Positioning Crowd today for **small-to-medium gatherings (2–20 phones on local Wi-Fi/NAN/hotspot: house parties, small DJ sets, clubs, university events)** aligns the marketing promise with what the architecture can realistically deliver and validate first.

---

## 5. Summary Assessment

Crowd has the visual polish, low-level Android DSP core, and diagnostic tooling of a serious product, **but has not yet closed the "last mile" of simple, predictable user flows**:
1. Restore an unambiguous **Solo vs. Host vs. Join** path without hidden forced permissions.
2. Fix manual code join + deep links so every invite path works.
3. Collapse the first-launch modal gauntlet to essential mic permission + safety notice (deferring Nearby/Battery prompts until needed).
4. Align product claims strictly to verified scale (2–20 devices first).

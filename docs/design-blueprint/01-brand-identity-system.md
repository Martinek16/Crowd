# 01 — Brand Identity System v2 ("Warm Signal")

## 1. Current State Audit: Five Brand Identities in One Ecosystem (Facts)

| Surface | Primary Colors | Typography | Mark / Symbol Usage | Key Contradictions |
|---|---|---|---|---|
| **Brand Kit & Foundations** (`assets/Crowd Brand Kit.html`, `Crowd Brand Foundations.html`) | Cream `#F2EDE3`, Paper `#FBF7EC`, Ink `#0A2A2E`, **Teal `#0F7C85`**, Deep Teal `#0A5D66`, Mist `#B5D9DC`, Signal `#1A8745`, Alert `#C23B3B`, Aurora conic gradient | `Archivo Black` (display), `Geist` (body), `JetBrains Mono` (meta/codes) | Wordmark `Crowd` / `Crowd.` only — explicitly says *"Brez simbola"* (`Foundations:79`) | Completely unused in mobile app, landing page, and webapp. Claims *"Up to 100 phones"* (`Kit:136`). |
| **Mobile App** (`lib/common/crowd_tokens.dart`, `app_colors.dart`) | Light: Sand `#EFE9D3`, Surface `#EAE3CC`, Ink `#1C1B19`, **Terracotta `#C4472F`**, **Sage `#4C875A`**, **Amber `#C06F1E`**. Dark: Charcoal `#161513`, Hero `#1D1B18`, Card `#2B2824` | `Geist` only (`Oswald-VF.ttf` & `Roboto-VF.ttf` bundled in `pubspec.yaml` but unused = **660 KB dead bloat**) | Uses **both** `Crowd.` wordmark (`Geist` Bold) AND geometric 3-figure `crowd_mark` (`crowd_mark_1024.png` / `CrowdMarkPainter`) | Drops Teal entirely (except hidden `#0F7C85` hardcoded inside `AudioStatusBanner` & `_GuestPhaseOverlay`!). |
| **Landing Page** (`C:\Crowd\landing\`) | Pure Black `#0A0A0A`, Deep `#080D0C`, **Neon Cyan `#00E4C4`** | `Barlow Condensed` (display), `Barlow` (body) | Plain text `CROWD` | Looks like a generic rave template; `script.js:2` still reads `Surf & Turf - Landing Page JavaScript`. |
| **Webapp Control Center** (`C:\Crowd\webapp\`) | `#0C0C0C` / `#0A0A0A` black, Tailwind emerald/sky/amber | System sans + monospace | Text headers only | No shared visual tokens with Brand Kit or Mobile App. |
| **Privacy Policy** (`assets/privacy_policy.html`) | Beige `#F7F4EE`, Ink `#25282E`, Cyan `#1FA2AD` | System Sans / Roboto | Text only | Claims solo mode works without mic (`:36`) and diagnostics are disabled by default (`:51`, contradicted by `BetaTelemetryService`). |

---

## 2. Target Brand Identity: "Warm Signal"

**Strategic Direction (Proposed Blueprint):** Do **not** discard the warm tactile mobile direction or the Brand Kit's deep teal heritage. Unify them into **Warm Signal**—matte, physical, human, and unmistakable:

- **Warm Sand / Warm Charcoal canvases** carry 70%+ of every surface (never clinical white `#FFFFFF`, never generic neon-purple rave dark).
- **Deep Teal `#0F7C85`** serves as the overarching **Brand & Connection Anchor** (wordmark accents, website primary, Connect/Nearby/Synced states, Organizer Control Center).
- **Terracotta `#C4472F` & Amber `#C06F1E`** complete the tactile **Action Triad** in the mobile app (Start = Terracotta, Connect = Teal, Scan QR = Amber).

### 2.1 Unified Color Palette Tokens (App, Web, Brand, Marketing)

| Token Role | Light Mode Hex | Dark Mode Hex | Usage Rule |
|---|---|---|---|
| `bg.canvas` | **`#EFE9D3`** (Warm Sand) | **`#161513`** (Warm Charcoal) | Default screen/page background (70% ratio). |
| `bg.surface` | **`#FBF7EC`** (Warm Paper) | **`#211F1C`** (Raised Charcoal) | Sheets, dialogs, elevated cards (adds crisp lift over canvas). |
| `bg.cardSubtle` | **`#E0D8BE`** (Muted Sand) | **`#2B2824`** (Card Charcoal) | Secondary grid tiles, grouped rows, input backgrounds. |
| `bg.hero` | **`#161B1A`** (Deep Teal-Ink) | **`#1E2120`** (Raised Hero Slate) | Home Hero & immersive overlays—clearly separated from `dark.bg` `#161513`! |
| `ink.primary` | **`#161B1A`** (Warm Ink) | **`#EFE9D3`** (Warm Cream) | Primary typography and icons (`#161B1A` bridges mobile ink `#1C1B19` & Brand Kit `#0A2A2E`). |
| `ink.muted` | **`#5F635E`** | **`#A39D91`** | Subtitles, metadata, secondary icons (verify ≥4.5:1 AA on both canvases). |
| `brand.teal` | **`#0F7C85`** | **`#2399A3`** | **Core Brand Anchor:** Website primary CTA, wordmark accent, Nearby/Join/Sync state. |
| `brand.tealDeep` | **`#0A5D66`** | **`#0F7C85`** | Hover/pressed states, Aurora stop. |
| `brand.mist` | **`#B5D9DC`** | **`#25484C`** | Soft highlight pills, selected info fills. |
| `action.start` | **`#C4472F`** (Terracotta) | **`#C4472F`** | Primary "Start Light Show" CTA & live pulse energy (foreground `#EFE9D3`). |
| `action.join` | **`#0F7C85`** (Deep Teal) | **`#0F7C85`** | Active Nearby / Connect / Join card (idle state `#3B5F62` so cream text stays ≥5.5:1). |
| `action.qr` | **`#C06F1E`** (Warm Amber) | **`#C06F1E`** | Scan QR card & invite highlight (foreground `#EFE9D3`). |
| `status.ok` | **`#2E8555`** | **`#49B075`** | **One unified OK/good signal color** (replaces 3 clashing greens). |
| `status.warn` | **`#C88A24`** | **`#E3B341`** | **One unified Fair/degraded signal color.** |
| `status.error` | **`#B84239`** | **`#E07A64`** | **One unified Poor/error/destructive color.** |
| `aurora.live` | `conic(120deg, #0F7C85, #B5D9DC, #E89E5A, #0F7C85)` | Same (lower opacity) | **Spice only (max 1× per surface):** Home hero backdrop, splash, website hero, marketing posters. Never behind body text; never purple/magenta. |

---

## 3. Typography System (3 Roles, Zero Dead Assets)

| Role | Font Family | Weights | Tracking / Leading | Where Used |
|---|---|---|---|---|
| **Display / Hero** | **`Archivo Black`** *(Web/Marketing/Hero Wordmark)* or **`Geist` ExtraBold/Bold** *(if zero-extra-asset option preferred in APK)* | `900` (`Archivo Black`) / `700–800` (`Geist`) | `-3%` to `-5%`, LH `0.90–0.95` | `Crowd.` wordmark, hero display headlines (`>= 32 px`). Never italic, never all-caps. |
| **UI & Body** | **`Geist`** | `400`, `500`, `600`, `700` | Body `15/22`, Title `28/32`, Section `13/16` (`+0.8` tracking) | All mobile UI, buttons, web body, legal pages. Ban ad-hoc `12.5/13.5/14/16` font sizes. |
| **Mono / Telemetry / Codes** | **`JetBrains Mono`** | `400`, `500` | `10–13 px`, `+0.10em` tracking | 6-character Event Codes (`A0IG7J`), live peer counts, BPM/debug pills, Control Center metrics. |

**Asset Cleanup Rule:** Delete unused `Oswald-VF.ttf` (172 KB) and `Roboto-VF.ttf` (488 KB) from `crowd/assets/fonts/` and `pubspec.yaml`, and drop `Barlow` from `landing/`.

---

## 4. Logo & Mark Governance (Resolving the Wordmark vs. Symbol Split)

- **Wordmark (`Crowd.`):** Used in App Home header, About header, Website navbar, and marketing lockups. Never stretched, outlined, or filled with gradients. Clearspace = `0.5 × height of "C"`.
- **Brand Symbol (`crowd_mark`):** The three-figure synchronized-crowd mark (`crowd_mark_1024.png` / `CrowdMarkPainter`) is officially adopted as the **app icon, splash mark, QR center inlay, and browser favicon**. Update `Crowd Brand Foundations.html` so Brand Kit and App agree instead of contradicting each other.

---

## 5. Brand Voice, Photography & Honest Positioning

- **Voice (Keep Brand Kit v1's strength):** Confident, warm, understated, and specific. Short human verbs (*hold, scan, sync, light the room*). Zero corporate fluff (*"revolutionary ecosystem"*), zero emoji spam.
- **Honest Scale Copy (Update outdated claims):** Replace unverified `"Up to 100 phones"` in Brand Kit & Landing with honest, compelling copy for V1: *"Turn every phone in the room into one light show"* / *"Works offline. No accounts. Built for 2–20 phones today, scaling up."*
- **Photography & Video Standard:** Real low-light rooms, hands raised, faces lit warmly from below by phone screens, subtle 35 mm grain, warm highlights + deep teal shadows. Zero sterile studio mockups or daylight stock photos.

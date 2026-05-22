# Crowd — Splošni pregled aplikacije

**Verzija:** April 2026
**Pokriva:** celoten app flow, zaslone, vloge, audio pipeline, stanja

---

## 1. Kaj je Crowd

Crowd je light show aplikacija, ki telefonske zaslone pretvori v sinhroniziran svetlobni efekt. Barve in svetlost se odzivajo na glasbo v realnem času prek analize mikrofona.

**Tri načini delovanja:**

| Način      | Kdo ga uporablja               | Opis                                              |
|------------|-------------------------------|---------------------------------------------------|
| **Solo**   | Posameznik                    | En telefon, efekt na lastni glasbi                |
| **Host**   | Organizator prireditve        | Vodi skupino, pošilja sync vsem gostom            |
| **Client** | Gledalec / gost prireditve    | Prejema sync od hosta, sinhroniziran efekt        |

---

## 2. Zagon aplikacije (Startup Flow)

```
App se odpre
    │
    ├── main.dart
    │     ├── Nastavi FlutterError.onError + PlatformDispatcher.onError
    │     ├── AppInfo.init()                  ← verzija aplikacije
    │     ├── SharedPreferences.getInstance()
    │     ├── SupabaseService.init()          ← samo če so credentials
    │     ├── Analytics.init(optIn: ...)
    │     └── runApp(CrowdApp)
    │
    └── StartupScreen._runStartup()
          │
          ├── [1] Analytics: appFirstOpen (enkrat per install)
          │
          ├── [2] Permission.microphone.request()
          │
          ├── [3] requestGroupPermissions()
          │     ├── Permission.camera          (QR scanner)
          │     ├── Permission.nearbyWifiDevices  (NAN, Android 13+)
          │     ├── Permission.location           (NAN, Android < 13)
          │     ├── Permission.bluetoothAdvertise (BLE, Android 12+)
          │     ├── Permission.bluetoothConnect
          │     └── Permission.bluetoothScan
          │
          ├── [4] _maybeShowDemoPrompt()      ← ENKRAT ob prvem zagonu
          │     └── Prikaz bottom sheet z opt-in za beta/demo mode
          │           → DA: analytics_opt_in = true, upsertBetaTester()
          │           → NE: nadaljuje brez
          │
          ├── [5] DeviceChecker.fullDeviceProfile()  (samo prvi zagon)
          │     ├── CPU score (Fibonacci benchmark)
          │     ├── Max refresh rate
          │     ├── Min audio buffer size
          │     ├── Wi-Fi Aware podpora
          │     └── DeviceGrade: low / mid / high
          │           → določi featureHz in uiRefreshFps za vizualizacijo
          │
          ├── [6] DeviceChecker.quickCheck()  (vsak zagon)
          │     ├── Nivo baterije
          │     ├── Low power mode
          │     ├── Thermal state
          │     └── shouldReduceQuality / shouldForceMinimal
          │
          ├── [7] Remote config (Supabase)
          │     ├── force_update → _showForceUpdateDialog()
          │     ├── min_app_version → primerjava z AppInfo.version
          │     └── Cache 6h za offline delovanje
          │
          └── Navigate → HomeScreen
```

---

## 3. Domači zaslon (HomeScreen)

```
HomeScreen
    │
    ├── HomeHeader ("Crowd" napis)
    │     └── 5x tap → odklene Organizer Mode (org login dialog)
    │
    ├── StartButton ("Start Light Show")
    │     └── Tap → SettingsScreen (nastavitve pred solo modom)
    │           └── Potrdi → VisualizerScreen(role: solo)
    │
    └── "Join Group" območje (spodaj)
          └── Tap → GroupModeScreen
```

**Stanja naslovnega gumba:**
- Normalno: "Start Light Show" + "Turn music into color"
- Med solo modom: ni vidno (na VisualizerScreen)

---

## 4. Solo način (VisualizerRole.solo)

```
SettingsScreen
    ├── Izbira barvne palete
    ├── Izbira efekta
    └── Potrdi → VisualizerScreen(role: solo)
          │
          ├── AudioReactiveController.start()
          │     └── Mikrofon → AudioAnalyzer → AudioFeatures (vsak frame)
          │
          ├── Na vsak audio frame:
          │     ├── BPM detekcija
          │     ├── Beat phase (0.0–1.0 v taktu)
          │     ├── Beat confidence
          │     ├── Energy level
          │     ├── Spectral centroid
          │     └── Onset strength
          │
          ├── VisualizerPainter riše efekt glede na AudioFeatures
          │
          ├── Brightness = f(energy) — adaptive, throttled na 100 ms
          │     └── Omejena z nivojem baterije (max 1.0 pri polni)
          │
          └── Tap → VisualizerMenuModal (sprememba palete / efekta mid-show)
```

---

## 5. Barvne palete in efekti

### Palete (`ColorPalette`)

| Ime           | Barvi             | Vzdevek   |
|---------------|-------------------|-----------|
| monochrome    | Črna + bela       | —         |
| nature        | Modra + rdeča     | Barça     |
| opulence      | Oranžna + modra   | Surf      |
| prestige      | Roza + zlata      | Glam      |
| tenderness    | Zelena + vijolična| Volt      |
| energy        | Rdeča + zelena    | Rush      |
| custom        | Poljubni 2 barvi  | —         |

### Efekti (`EffectStyle`)

| Ime     | Opis                                                    |
|---------|---------------------------------------------------------|
| basic   | Polno polje barve, reaktivno na energijo                |
| pulse   | Pulzirajoči krog, širi se na udarcu                    |
| flow    | Valovanje po zaslonu                                    |
| flash   | Kratek razbliski ob vsakem potrjenem udaru (beat flash) |

---

## 6. Group Mode — Host (Organizator)

### 6a. Vstop v Host mode

```
HomeScreen → Header 5x tap → Org login (Supabase validateOrgUsername)
    │
    └── OrgDashScreen
          ├── Moji eventi (OrgEvent predloge)
          ├── Ustvari nov event ali odpri obstoječega
          └── [Klik Start] → _EnvCheckSheet (network test)
                └── Preveri: mic, NAN, WiFi, UDP port, kapaciteto
                      → DA → _startEvent()
```

### 6b. Faze eventa (`EventPhase`)

```
idle
  │
  [Start Event] → _startEvent()
  │     ├── UdpTransport.startHost(port: 4444)
  │     ├── WiFi Aware publish('crowd_lightshow')
  │     ├── BLE hotspot oglaševanje (Android)
  │     └── BLE peripheral oglaševanje (iOS)
  │
warmup  ← Gostje se lahko pridružijo, host vidi QR in kodo
  │     ← Prikazuje čakalni zaslon (holdingEffect: 0=temno, 1=branding)
  │
  [Start Show] → EventPhase.live
  │     ├── AudioReactiveController.start()
  │     ├── Pošilja syncTick pakete gostom (8–30 Hz glede na signal)
  │     └── Gostje preidejo na live vizualizacijo
  │
live    ← Host vidi vizualizacijo, gostje sinhronizirani
  │
  [Stop Show] → warmup  (event ostane aktiven, gostje ostanejo)
  │
  [Stop Event] → idle   (vse se zapre, gostje dobijo "ended")
```

### 6c. Nastavitve eventa (`GroupSession`)

| Nastavitev          | Pomen                                              |
|---------------------|----------------------------------------------------|
| `roomId`            | Unikaten ID sobe (`room_ABCD12`)                   |
| `eventCode`         | Kratka koda za ročni vnos (`ABCD12`)               |
| `eventName`         | Prikazno ime                                       |
| `isLocked`          | Zahteva PIN                                        |
| `lockPin`           | 4-mestni PIN                                       |
| `maxGuests`         | Max gostov (null = neomejeno)                      |
| `allowLateJoin`     | Pridružitev po začetku showa                       |
| `allowCodeJoin`     | Ročni vnos kode (false = samo QR)                  |
| `requireApproval`   | Host ročno odobri vsakega gosta                    |
| `flashWarning`      | Opozorilo za fotosenzitivnost                      |
| `holdingEffect`     | Čakalni zaslon: 0=temno, 1=branding slika          |
| `scheduledStartMs`  | Načrtovan začetek (Unix ms), null = ročni start    |

---

## 7. Group Mode — Client (Gost)

```
HomeScreen → "Join Group" → GroupModeScreen
    │
    ├── Odkrivanje sob (sočasno):
    │     ├── Wi-Fi Aware subscribe('crowd_lightshow')  → NAN peer
    │     ├── mDNS / NSD                                 → WiFi soba
    │     └── BLE scan za hotspot oglase                 → BLE soba
    │
    ├── Po 4 s spinner ugasne (odkrivanje teče v ozadju)
    │
    ├── Ročni vnos kode ali QR sken → EventInfoScreen
    │
    └── EventInfoScreen
          ├── Prikaže: ime sobe, kodo, število gostov, tip povezave
          ├── PIN polje (če je soba zaklenjena)
          ├── Info gumb → _ConnectionSheet (NAN / WiFi / Manual)
          │
          └── [Connect] → sendJoinRequest()
                ├── Čaka JOIN_ACK (timeout: 30 s)
                ├── JOIN_REJECT → sporoči razlog (PIN, full, late join, QR-only...)
                └── JOIN_ACK → VisualizerScreen(role: client)
                      ├── Prejema syncTick od hosta
                      ├── Interpolira beat phase med paketi
                      ├── Heartbeat → host vsake 3 s
                      └── Timeout 10 s brez heartbeat ACK → "Host not responding"
```

---

## 8. Org Event (predloge prireditev)

Organizatorji lahko ustvarijo **OrgEvent** — predlogo, ki jo lahko večkrat znova uporabijo.

```
OrgEvent
    ├── id, code, name, icon, deviceId
    ├── settings (access, flow, audience, controls) — persistirano per event
    └── screens (start, hold, end) — slike za posamezne faze
```

**Kategorije nastavitev:**

| Kategorija  | Vsebuje                                                         |
|-------------|-----------------------------------------------------------------|
| `access`    | isLocked, lockPin, maxGuests, allowLateJoin, allowCodeJoin, requireApproval, autoKickIdle, capacityWarning |
| `flow`      | holdingEffect, scheduledStartMs, allowGuestEffects              |
| `audience`  | flashWarning, audienceCmd (ankete, raffle, sporočila)           |
| `controls`  | showLiveStats, debugOverlay                                     |

---

## 9. Audio pipeline

```
Mikrofon (native Android/iOS)
    │
    AudioAnalyzer (Dart Isolate)
    │     ├── FFT analiza vzorca
    │     ├── BPM detekcija (BeatClock)
    │     ├── Beat phase (0.0–1.0)
    │     ├── Beat confidence
    │     ├── Energy level
    │     ├── Spectral centroid
    │     └── Onset detection
    │
    AudioFeatures (immutable snapshot)
    │
    AudioReactiveController
    │     ├── Pošilja features → VisualizerScreen
    │     ├── BeatClock za stabilno fazo med okviri
    │     ├── SilenceDetector → reducira oddajanje v tišini
    │     └── VenueCalibrator → kalibracija ozadnega hrupa
    │
    VisualizerPainter (CustomPainter)
          └── Riše efekt na CustomPaint canvas pri vsaki spremembi
```

**Adaptivna frekvenca syncTick (Host → Clients):**

| Stanje           | Frekvenca | Interval |
|------------------|-----------|----------|
| Udarec / onset   | 30 Hz     | 33 ms    |
| Normalni signal  | 20 Hz     | 50 ms    |
| Tišina           | 8 Hz      | 125 ms   |

---

## 10. Nastavitve in persistenca

### SharedPreferences ključi

| Ključ                        | Pomen                                          |
|------------------------------|------------------------------------------------|
| `analytics_opt_in`           | Ali je user privolil v beta analytics          |
| `analytics_first_open_done`  | Zastavica — appFirstOpen analytics poslan      |
| `demo_prompt_done`           | Zastavica — demo/beta prompt je bil prikazan   |
| `remote_config_cache`        | Zadnji remote config (fallback pri offline)    |
| `remote_config_cache_age`    | Timestamp zadnjega uspešnega fetcha (ms)       |
| `device_profile_*`           | Profil naprave (CPU, refresh rate, NAN…)       |

### Riverpod providers (di.dart)

| Provider                  | Tip      | Pomen                              |
|---------------------------|----------|------------------------------------|
| `analyticsOptInProvider`  | bool     | Beta analytics opt-in state        |
| `sharedPreferencesProvider` | SharedPreferences | SharedPreferences instanca |
| `groupControllerProvider` | GroupController | Stanje group seje         |
| `groupRepositoryProvider` | GroupRepository | Transport layer           |
| `audioControllerProvider` | AudioReactiveController | Audio analiza     |
| `appStateProvider`        | AppState | Globalno stanje (paleta, efekt…)   |
| `wifiAwareChannelProvider`| WifiAwareChannel | NAN platform channel   |

---

## 11. Analytics in telemetrija

| Sistem              | Kaj zbira                                           | Opt-in |
|---------------------|-----------------------------------------------------|--------|
| **PostHog**         | Vedenjski dogodki (appFirstOpen, groupJoin…)        | Da     |
| **Supabase**        | Crash stack trace, feedback, beta testerji          | Da     |
| **BetaTelemetry**   | DSP statistike, session ratings, performance        | Da     |

**Zahteva `_initialized = true`** v SupabaseService pred klicem katerekoli metode.

---

## 12. Zasloni — pregled

| Zaslon                    | Vloga          | Kdaj se prikaže                         |
|---------------------------|----------------|-----------------------------------------|
| `StartupScreen`           | —              | Ob zagonu app-a                         |
| `HomeScreen`              | —              | Po zagonu                               |
| `SettingsScreen`          | Solo/Host      | Pred solo modom                         |
| `VisualizerScreen`        | Solo/Host/Client | Med efektom                           |
| `GroupModeScreen`         | Client         | Iskanje sob                             |
| `EventInfoScreen`         | Client         | Pred joinanjem sobe                     |
| `QRScannerScreen`         | Client         | QR skeniranje                           |
| `OrgDashScreen`           | Host           | Upravljanje eventa                      |
| `MyEventsScreen`          | Host           | Seznam OrgEvent predlog                 |
| `GroupSettingsScreen`     | Host           | Nastavitve group eventa                 |
| `PrivacySheet`            | —              | Zasebnost + beta opt-in (settings)      |
| `FeedbackSheet`           | —              | Povratne informacije razvijalcem        |

---

## 13. Podrobna dokumentacija

Za podrobnosti o posameznih delih:

- **Omrežje / Group connect:** [`network-connection-flow.md`](./network-connection-flow.md)

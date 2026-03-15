# Crowd — Analytics & Backend Architecture

## Pregled sistema

```
┌─────────────────────────────────────────────────────────────┐
│                        CROWD APP                            │
│                                                             │
│  Analytics.capture() ──► PostHog  (vedenjska analitika)    │
│  Supabase client     ──► Supabase (strukturirani podatki)  │
└─────────────────────────────────────────────────────────────┘
```

**PostHog** = KAJ uporabniki delajo (eventi, funnel, retencija, crash-i)
**Supabase** = POSLOVNI podatki (oglasi, feedback, konfiguracija)

---

## 1. PostHog — analiza trenutnega stanja

### Kaj PostHog je

PostHog je open-source product analytics platforma. Crowd uporablja EU datacenter (`eu.i.posthog.com`).

**Free tier:** 1.000.000 eventov/mesec — dovolj za ~500 DAU s povprečno 2000 eventi/dan.

### Kritična napaka — `beatDetected` event

```
Analytics.beatDetected() kliče se v _onAnalyzedData() ~30–60x/sekundo
10 min seja × 60s × 30 klicev = 18.000 eventov samo za beat detection
```

**Ta event mora biti takoj odstranjen ali omejen.** Pri 100 uporabnikih bi porabili cel mesečni kvoti v ~3 dneh.

### Pregled vseh trenutnih eventov

| Event | Kje se proži | Problem |
|-------|-------------|---------|
| `app_first_open` | startup_screen, enkrat per install | ✅ OK |
| `device_profile` | visualizer ob zagonu | ✅ OK |
| `light_show_started` | settings_screen | ✅ OK |
| `light_show_stopped` | visualizer dispose | ✅ OK |
| `session_ended` | visualizer dispose | ✅ OK, bogat z podatki |
| `effect_selected` | settings_screen | ✅ OK |
| `palette_selected` | settings_screen | ✅ OK |
| `visualization_duration` | visualizer | ⚠️ podvaja `session_ended` |
| `beat_detected` | visualizer, 30–60x/s | ❌ KRITIČNO — preveč |
| `app_backgrounded` | visualizer lifecycle | ⚠️ nizka vrednost |
| `app_foregrounded` | visualizer lifecycle | ⚠️ nizka vrednost |
| `group_mode_toggled` | settings | ✅ OK |
| `group_join_attempted` | group flow | ✅ OK |
| `group_join_success` | group flow | ✅ OK |
| `group_join_failed` | group flow | ✅ OK |
| `device_joined_group` | visualizer | ⚠️ `joinMethod: 'unknown'` hardcoded |
| `device_left_group` | visualizer | ✅ OK |
| `group_sync_ended` | visualizer | ✅ OK |
| `app_crashed` | main.dart | ✅ OK |
| `start_tapped` | home_screen | ✅ OK |
| `join_group_tapped` | home_screen | ✅ OK |
| `qr_scan_opened` | - | ⚠️ ni implementirano |
| `group_host_setup_opened` | settings | ✅ OK |

### Manjkajoče: Session ID

Trenutno **ni session ID-ja**. Evente iste seje ne moremo med sabo povezati v PostHogu. Vsak event je izoliran.

```dart
// Potrebujemo:
static String _sessionId = '';
// Generiramo ob zagonu visualizerja in dodamo vsem eventom v tej seji
```

---

## 2. Kaj obdržimo, kaj spremenimo

### ODSTRANITI

```dart
// visualizer_screen.dart — takoj odstraniti:
Analytics.beatDetected(...)  // 18k eventov/sejo = bankrot free tiere

// Nizka vrednost — odstraniti:
Analytics.appBackgrounded(...)
Analytics.appForegrounded(...)
Analytics.visualizationDuration(...)  // podatki so že v session_ended
```

### POPRAVITI

```dart
// Hardcoded 'unknown' — popraviti:
Analytics.deviceJoinedGroup(deviceCountNow: count, joinMethod: 'unknown')
// → joinMethod: 'nan' | 'mdns' | 'udp'
```

### DODATI

```dart
// 1. Session ID — doda se vsem eventom v seji
// 2. onboarding_completed — ko user prvič zapre startup screen
// 3. permission_result — mic/camera/nearby result (granted/denied)
// 4. group_session_started — host začne hosting (ločeno od light_show_started)
```

---

## 3. PostHog Dashboard design

### Dashboard 1: App Health

```
┌─────────────────────────────────────────────────────────┐
│ APP HEALTH                                              │
│                                                         │
│ Crash Rate          [graph: app_crashed / day]          │
│ Audio Restarts avg  [session_ended.audio_restart_count] │
│ Frame Drop Rate     [session_ended.frame_drop_count]    │
│ Avg FPS             [session_ended.avg_fps]             │
└─────────────────────────────────────────────────────────┘
```

**PostHog query:** `session_ended` → breakdown by `avg_fps`, `frame_drop_count`

### Dashboard 2: Usage & Retencija

```
┌─────────────────────────────────────────────────────────┐
│ USAGE                                                   │
│                                                         │
│ DAU / WAU / MAU     [unique users per period]           │
│ Avg session length  [session_ended.duration_minutes]    │
│ Most used effects   [effect_selected breakdown]         │
│ Most used palettes  [palette_selected breakdown]        │
│ Solo vs Group       [session_ended.role breakdown]      │
└─────────────────────────────────────────────────────────┘
```

### Dashboard 3: Audio Responsiveness

```
┌─────────────────────────────────────────────────────────┐
│ AUDIO QUALITY                                           │
│                                                         │
│ BPM Detected Rate   [session_ended.bpm_ever_detected]   │
│ Avg BPM Confidence  [session_ended.avg_bpm_confidence]  │
│ Silence Ratio       [session_ended.silence_ratio_pct]   │
│ Audio Active Ratio  [session_ended.audio_active_ratio]  │
│ Onset Count avg     [session_ended.onset_count]         │
│ Beat Count avg      [session_ended.beat_count]          │
│ Avg Centroid        [0=bass, 1=treble]                  │
└─────────────────────────────────────────────────────────┘
```

**Kar iščemo:** Če `audio_active_ratio_pct` < 30% → app ne sliši glasbe
Če `onset_count` = 0 → efekti ne reagirajo na udarce

### Dashboard 4: Group Mode

```
┌─────────────────────────────────────────────────────────┐
│ GROUP MODE                                              │
│                                                         │
│ Join Success Rate   [join_success / join_attempted]     │
│ Avg Group Size      [group_sync_ended.peak_device_count]│
│ Packet Loss avg     [session_ended.packet_loss_count]   │
│ Join Method split   [nan vs mdns vs udp]                │
└─────────────────────────────────────────────────────────┘
```

### Dashboard 5: Device Matrix

```
┌─────────────────────────────────────────────────────────┐
│ DEVICE COMPATIBILITY                                    │
│                                                         │
│ Platform split      [device_profile.platform]           │
│ Refresh Rate dist   [device_profile.refresh_rate_hz]   │
│ NAN Support rate    [device_profile.nan_supported]      │
│ FPS by platform     [session_ended.avg_fps × platform]  │
└─────────────────────────────────────────────────────────┘
```

---

## 4. Supabase — kaj potrebujemo

PostHog ne more hraniti strukturiranih poslovnih podatkov. Supabase (PostgreSQL) pokriva vse kar PostHog ne more.

### Shema baze

```sql
-- Beta testerji (ki so opt-in)
CREATE TABLE beta_testers (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  device_id   TEXT UNIQUE NOT NULL,  -- anonimen, hash naprave
  opted_in_at TIMESTAMPTZ DEFAULT NOW(),
  platform    TEXT,                   -- 'android' | 'ios'
  app_version TEXT
);

-- Crashe z več konteksta (PostHog ima samo message, tukaj stack trace)
CREATE TABLE crash_reports (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  session_id  TEXT NOT NULL,
  device_id   TEXT,
  screen      TEXT,
  error       TEXT,
  stack_trace TEXT,
  app_version TEXT,
  platform    TEXT,
  created_at  TIMESTAMPTZ DEFAULT NOW()
);

-- Feedback / user reports
CREATE TABLE feedback (
  id         UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  device_id  TEXT,
  message    TEXT NOT NULL,
  category   TEXT,  -- 'bug' | 'feature' | 'audio' | 'group'
  app_version TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Oglasi (za prihodnost)
CREATE TABLE ads (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title       TEXT NOT NULL,
  body        TEXT,
  image_url   TEXT,
  target_city TEXT,
  active      BOOLEAN DEFAULT true,
  starts_at   TIMESTAMPTZ,
  ends_at     TIMESTAMPTZ
);

-- Konfiguracijske zastavice (remote config)
CREATE TABLE remote_config (
  key        TEXT PRIMARY KEY,
  value      JSONB NOT NULL,
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
-- Primeri: min_app_version, force_update, beta_features_enabled
```

### Kaj Supabase pokriva

| Funkcija | Opis |
|----------|------|
| **Crash stack traces** | PostHog ima le message, Supabase hrani cel stack trace |
| **User feedback** | Gumb "Prijavi napako" v app-u → Supabase |
| **Remote config** | Brez app update spremenimo parametre (BPM threshold, sync interval) |
| **Oglasni sistem** | Baza oglasov, targeting, rotacija |
| **Beta registracija** | Kdaj je kdo opt-in, katera verzija, platforma |

---

## 5. Kako vse skupaj deluje — celoten tok

### Ob zagonu aplikacije

```
main()
  │
  ├─ AppInfo.init()              → prebere verzijo iz pubspec.yaml
  ├─ SharedPreferences.getInstance()
  ├─ analyticsOptIn = prefs.getBool('analytics_opt_in') ?? false
  ├─ Analytics.init(optIn: analyticsOptIn)
  │     └─ PostHog.setup(optOut: !optIn)
  │
  └─ runApp(ProviderScope(
         analyticsOptInProvider = analyticsOptIn   ← reaktivni state
         sharedPreferencesProvider = prefs
     ))
```

### Startup screen (vsak zagon)

```
StartupScreen._runStartup()
  │
  ├─ [enkrat per install] Analytics.appFirstOpen()  ← samo če opted-in
  ├─ Permission.microphone.request()
  ├─ requestGroupPermissions()
  ├─ DeviceChecker.fullDeviceProfile()  ← first launch only
  └─ Navigator → HomeScreen
```

### Home screen

```
HomeScreen
  │
  ├─ HomeHeader watches analyticsOptInProvider
  │     └─ showBeta: true/false reaktivno
  │
  └─ "Privacy Policy" → PrivacyPolicyModal
         └─ toggle → analyticsOptInProvider.state = v
                   → SharedPreferences.setBool('analytics_opt_in', v)
                   → Analytics.setOptIn(v)
                   → HomeHeader se TAKOJ obnovi (Riverpod watch)
```

### Visualizer session

```
VisualizerScreen.initState()
  │
  ├─ _metrics = SessionMetricsCollector()
  ├─ _sessionId = UUID.v4()  ← TODO: dodati
  └─ Analytics.deviceProfile(...)

  [med sejo — vsakič ko pride audio packet ~30-60 Hz]
  _onAnalyzedData(AnalyzedAudio audio)
    ├─ _metrics.recordAudio(audio)
    │     ├─ onset_count++  (če onset > 0.3)
    │     ├─ beat_count++   (če isBeat)
    │     ├─ audio_active_frames++ (če rms > 0.05)
    │     └─ centroid_sum += spectralCentroid
    └─ UI rebuild (setState)

  [vsak render frame ~60 Hz]
  _renderTicker(Duration elapsed)
    └─ _metrics.recordFrame(frameMs)

  dispose()
    └─ _metrics.report()
          └─ Analytics.sessionEnded(
               duration_minutes, avg_fps, onset_count,
               beat_count, audio_active_ratio_pct, ...
             )
```

### Analytics.capture() — vsak event

```
Analytics.capture('event_name', properties: {...})
  │
  ├─ if (kDebugMode || !_optedIn) return;  ← nič se ne pošlje v debug ali brez consent
  └─ Posthog().capture(...)
        └─ HTTP POST → https://eu.i.posthog.com
```

---

## 6. Akcijski plan

### Takoj (kritično)

- [ ] **Odstrani `beatDetected` event** — 18k eventov/sejo, izčrpa free tier
- [ ] **Dodaj `session_id`** — UUID generiran ob zagonu visualizerja, dodan vsem eventom seje

### Kratkoročno

- [ ] Popravi `joinMethod: 'unknown'` → pravi transport
- [ ] Odstrani `visualization_duration` (podatki so v `session_ended`)
- [ ] Nastavi PostHog dashboards po zgornjem načrtu

### Srednjeročno

- [ ] Supabase projekt — ustvari bazo, nastavi RLS
- [ ] `crash_reports` tabela — pošlji stack trace ob crashu
- [ ] `feedback` tabela + gumb "Prijavi napako" v settings
- [ ] `remote_config` — vsaj `min_app_version` da lahko forsiramo update

### Dolgoročno

- [ ] Oglaševalski sistem (Supabase `ads` tabela)
- [ ] PostHog feature flags za beta funkcije
- [ ] Push notifikacije (Supabase + APNs/FCM)

---

## 7. Kje so datoteke

| Datoteka | Namen |
|----------|-------|
| `lib/core/analytics.dart` | Vse PostHog event metode |
| `lib/core/session_metrics.dart` | Per-session meritve (FPS, audio, beats) |
| `lib/app/di.dart` | `analyticsOptInProvider` — reaktivni state |
| `lib/main.dart` | Init analitike ob zagonu |
| `lib/features/home/widgets/privacy_policy_modal.dart` | Opt-in toggle |
| `lib/features/home/widgets/home_header.dart` | BETA badge (watches provider) |
| `lib/features/startup/startup_screen.dart` | `app_first_open` event |
| `lib/features/visualizer/visualizer_screen.dart` | Večina session eventov |
| `lib/features/settings/settings_screen.dart` | Effect/palette selection events |

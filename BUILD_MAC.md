# Build Crowd na Macu → iPhone (brezplačen Apple ID)

## Na kratko (obstoječ klon na Macu)

Miha agentu reče: *»Posodobi git in zaženi Crowd na iPhonu po BUILD_MAC.md.«* Agent naredi:

```bash
cd <mapa s klonom Crowd>
git stash -u            # stare lokalne spremembe (npr. ročni Podfile) na stran — vse je že v main
git checkout main && git pull
bash scripts/ios_mac_install.sh
```

Skripta vsakič začne čisto (`flutter clean`, nov Pods), zato stari buildi ne motijo.
Če javi napako, poglej tabelo *Če gre kaj narobe* spodaj.

Navodila za Clauda (ali človeka) na MacBooku. Vse, kar build potrebuje, je v repoju —
tudi `dart_defines/prod.json` (samo javna ključa za aplikacijo: Supabase URL + anon ključ
in PostHog ključ, ki sta v vsakem APK/IPA). **Nobenih dodatnih ključev ni treba pošiljati.**

## Enkratna priprava (če še ni)

1. **Xcode 26** ali novejši iz App Store, enkrat ga odpri in potrdi namestitev komponent.
2. Orodja: `xcode-select --install`, `brew install cocoapods`.
3. **Flutter 3.41.x** na PATH (`flutter --version`). Če ga ni: `brew install --cask flutter`
   ali https://docs.flutter.dev/get-started/install/macos.
4. **Apple ID v Xcode:** Xcode → Settings → Accounts → **+** → Apple ID → prijava.
   (To naredi Miha sam — gesla Claude ne vpisuje.)
5. **iPhone:** priklopi z USB, odkleni, tapni *Trust/Zaupaj*. Vklopi
   Nastavitve → Zasebnost in varnost → **Način za razvijalce** (telefon se ponovno zažene).

## Build in namestitev (vsakič)

```bash
git clone https://github.com/Martinek16/Crowd.git   # zasebni repo: gh auth login prej
cd Crowd
git checkout main && git pull
bash scripts/ios_mac_install.sh
```

Skripta sama: `flutter pub get` → nastavi podpisovanje za brezplačen račun
(`ios/Flutter/Signing.xcconfig`, ni v gitu) → `pod install` → release build →
namesti na priklopljen iPhone.

**Prvič na telefonu:** Nastavitve → Splošno → VPN in upravljanje naprav → tvoj Apple ID →
**Zaupaj**. Potem se Crowd odpre.

## Dobro vedeti

- **7 dni:** brezplačen podpis po 7 dneh poteče (app se ne odpre več). Samo ponovno zaženi
  `bash scripts/ios_mac_install.sh` s priklopljenim telefonom.
- **Skupinski način prek Wi-Fi Aware ne dela** z brezplačnim računom (Apple teh pravic ne da).
  Solo show dela v celoti.
- Bundle id je `com.crowd.lightshow.<team>` (brezplačen račun ne more uporabiti tujega id-ja).
  Plačljiv račun: `FULL=1 bash scripts/ios_mac_install.sh` (polne pravice, `com.crowd.lightshow`).
- Več iPhonov: `DEVICE=<udid> bash scripts/ios_mac_install.sh` (`flutter devices` pokaže udid).
- Iz Xcode: ko je skripta enkrat tekla, lahko odpreš `ios/Runner.xcworkspace`, izbereš iPhone
  in ▶ (ključi iz `prod.json` so že v `Generated.xcconfig`).

## Če gre kaj narobe

| Napaka | Rešitev |
|---|---|
| `no Apple ID in Xcode` | korak 4 zgoraj |
| `no iPhone found` | odkleni telefon, Trust, Način za razvijalce, drug kabel |
| `Xcode 26 or newer needed` | posodobi Xcode (potreben iOS 26 SDK) |
| `Failed to register bundle identifier` | `BUNDLE_ID=com.<nekaj-svojega>.crowd bash scripts/ios_mac_install.sh` |
| `maximum number of apps` / 3 aplikacije | brezplačen račun ima največ 3 lastne app na telefonu — izbriši staro |
| CocoaPods napaka | `cd ios && pod repo update && pod install`, nato skripto znova |
| Android APK | `bash scripts/build_apk.sh` (prav tako brez dodatnih datotek) |

## Brez Maca

GitHub Actions → **ios-ipa** → Run workflow → prenesi artefakt `crowd-ios-unsigned` →
Sideloadly na Windows (brezplačen Apple ID). Tudi to deluje brez dodatnih ključev.
Najprej stečejo preverjanje kode in vsi testi; če kaj ne uspe, builda ni.

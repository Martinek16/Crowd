# issue-110 — Group connection: free-Apple-ID iPhone, best-route plan, plain guidance

## Owner report (2026-12-12)
- Group mode over Wi-Fi is "off on iOS because the free account does not allow it" — is that true?
- iPhone with Wi-Fi on: no connection option is shown at all.
- Copy must be understandable to a layperson: people do not tell Wi-Fi, internet and "connected"
  apart. Wi-Fi only has to be ON (a joined network is fine too); do it automatically where possible.
- Same for Do Not Disturb: set it automatically, else ask with a popup.
- A system that checks which connection works on these phones and picks the best one.

## Findings
1. **Wi-Fi Aware on iOS needs a paid team.** iOS 26's WiFiAware framework requires the
   `com.apple.developer.wifi-aware` entitlement; Apple DTS expects it in the paid columns only
   (developer forums thread 788807). The app's iOS "NAN" path is DTLS Bonjour, not Wi-Fi Aware.
2. **Worse: a free-Apple-ID iPhone cannot broadcast.** Sending or receiving UDP broadcast/multicast
   needs `com.apple.developer.networking.multicast` (Local Network Privacy FAQ-3, enforced from
   iOS 16). `RunnerFree.entitlements` is empty, Sideloadly strips the rest. The room beacon, the
   broadcast JOIN and the broadcast JOIN_ACK all vanish, so the iPhone never found or joined a room
   even on a shared Wi-Fi. `NEHotspotConfiguration` (join an Android host's hotspot) needs a paid
   entitlement too.
3. **What works on a free account:** Bonjour for the declared `_crowd-sync._udp` type, and UDP
   unicast (after the Local Network prompt). BLE (CoreBluetooth) works but only leads to the hotspot
   join above.
4. **Android advertised Bonjour only after a NAN publish succeeded** (`startNsdRegistration` inside
   `onPublishStarted`), so an Android without Wi-Fi Aware was invisible to an iPhone; same for NSD
   discovery after subscribe.
5. **iOS Bonjour browser reports no address** (`hostIp: ""`), so the guest fell back to broadcast.
6. **"No option" on iPhone:** Setup counts Wi-Fi Aware as unavailable on iOS, so an iPhone not on a
   network is "offline" with the Android tip "turn on Wi-Fi, no network needed" (wrong for an
   iPhone). Home counts any IPv4 (cellular) as a network, so it sat on "searching" forever.
7. The iOS Bonjour instance name was the room JSON (> 63 bytes).
8. Do Not Disturb: native Android enables DND during the show when access is granted, but Dart never
   asked for the access.

## Change (all new behaviour default OFF)
- `net_lan_direct_enabled`: Bonjour/NSD bridge without Wi-Fi Aware (`startMdnsHost`,
  `startMdnsBrowse` on both platforms), host LAN IPv4 in TXT `ip` (private IPv4 only, accepted only
  when the resolve gave no IPv4), Bonjour-room cache with re-stamp (max 16, 20 s), guest→host
  unicast for heartbeats/pings/rejoins/code joins. Telemetry `room.mdns`.
- `ConnectionPlan` (pure Dart): routes best-first, tier, one fix. Setup uses it.
- `app_conn_guidance_enabled`: plain dialogs (one-tap Wi-Fi switch on Android; "same network"),
  Home "can't see other phones" on an iPhone without LAN, one-time DND prompt before the first show.
- Connection sheet copy rewritten in 9 locales (not gated: text only).
- iOS Bonjour instance name `CrowdSync` when a TXT record carries the room.

## A/B expectation
`net_lan_direct_enabled=1`: iPhone guests on a shared network get `room.seen = mdns` and JOIN_ACK
(before: never). Android sessions unchanged apart from one extra unicast per guest packet.
`app_conn_guidance_enabled=1`: fewer guest sessions abandoned on Home/Setup without joining.

## Field test (owner)
1. Live config: `net_lan_direct_enabled=1`, `app_conn_guidance_enabled=1`.
2. iPhone (free account IPA) + Android on the same Wi-Fi. Android hosts → iPhone sees the room on
   Home and joins. Then iPhone hosts → Android joins.
3. Same with an iPhone's personal hotspot as the network.
4. iPhone with Wi-Fi on, no network → Home says "can't see other phones", tap → plain help.
5. Android with Wi-Fi off → Setup asks, "Turn on" opens the switch.
6. First show → DND question once; Android "Allow" → switch Crowd on → next show is silent.

## Not done (next steps if needed)
- iPhone↔iPhone without any network (AWDL peer-to-peer) would need the show packets over
  Network.framework instead of Dart sockets; free account allows it, larger change.
- Free-account iPhone joining an Android host's hotspot: only by hand in Settings (no entitlement).

## Review round 1 (qa-specialist: FAIL, fixed)
- NAN publish replaced the LAN Bonjour TXT (no `ip`): Kotlin/Swift keep `mdnsHostInfo` from
  `startMdnsHost` and reuse it in a later publish.
- Bonjour rooms aged out because Home stops rescanning while a room is shown: the browse restarts
  every ~9 s on the 3 s refresh tick and on `refreshDiscovery`.
- iOS: a second `startWifiListener` re-bound TCP 4447 (can fail silently): a running listener now
  only updates its advertisement; `.failed` is logged and forgotten.
- iOS `disconnect` (stale-guest prune) tore down Bonjour too: now NAN links only.
- Minor: code join no longer adopts the TXT address as host before a JOIN_ACK; IPv6 and
  link-local addresses are not used.

Round 2: PASS. Notes: iOS flag-off now also differs slightly (a stale-guest `disconnect` keeps
Bonjour; a repeat `publish` updates the running listener) — bug fixes, not parity. Updating
`NWListener.service` on a running listener is to be confirmed on a device; if iOS ignored it the
first TXT (already the LAN one) stays.

## Verification
Tests: `connection_plan_test.dart`, `group_repository_lan_direct_test.dart`,
`connection_prompts_test.dart`, additions in `connectivity_checker_test.dart` and
`app_health_diagnostics_test.dart`. Kotlin/Swift: `ios-ipa` workflow builds Swift; Kotlin not
compiled here (two small `when` branches calling existing functions).
Revert: both keys to 0, or `git revert` the merge.

# Crowd — Dokumentacija omrežne povezave

**Verzija:** April 2026
**Pokriva:** `group_repository.dart`, `udp_transport.dart`, `binary_protocol.dart`, `visualizer_screen.dart`

---

## 1. Pregled arhitekture

Crowd uporablja večplastni transportni sistem, ki se samodejno prilagodi razpoložljivi infrastrukturi. Naprave se povežejo direktno, brez strežnika ali interneta.

```
┌──────────────────────────────────────────────────────────────────────────┐
│  Prioritetna lestvica transporta (best → fallback)                       │
│                                                                          │
│  1. Wi-Fi Aware (NAN) UDP  — brez routerja, ~2 ms latency               │
│                               Android 10+ / iOS 14.1+ iPhone 12+ (†)    │
│  2. Wi-Fi Aware (NAN) MSG  — brez routerja, za handshake + fallback      │
│  3. UDP unicast            — isti LAN/WiFi, potrebuje router             │
│  4. UDP broadcast          — isti LAN/WiFi, zadnji izhod                 │
│  5. BLE + Android Hotspot  — brez WiFi-ja, Android host / iOS+Android   │
│  6. BLE Peripheral         — brez WiFi-ja, iOS host / Android klient     │
│                                                                          │
│  † iOS NAN: iPhone 12+ (A14+), iOS 14.1+                                │
│    iOS 14.1–25: NAN samo iOS↔iOS (DTLS protokol)                        │
│    iOS 26+:     NAN cross-platform iOS↔Android (UDP protokol)           │
└──────────────────────────────────────────────────────────────────────────┘
```

**Vlogi naprav:**
- **Host** — naprava, ki prižge Group Mode in predvaja glasbo
- **Client (gost)** — naprava, ki se pridruži seji in sinhronizira s hostom

---

## 2. Binarni protokol (wire format)

Vsak paket je strukturiran tako:

```
┌────────┬──────────────┬────────────┬─────────────────┐
│ Type   │  Sequence    │  PayloadLen│  Payload        │
│ 1 byte │  4 bytes LE  │  2 bytes LE│  N bytes        │
└────────┴──────────────┴────────────┴─────────────────┘
  Skupaj: 7 + N bajtov
```

**Tipi paketov:**

| Hex  | Ime             | Smer              | Namen                                      |
|------|-----------------|-------------------|--------------------------------------------|
| 0x10 | `joinRequest`   | client → host     | Zahteva za pridružitev                     |
| 0x13 | `joinAck`       | host → client     | Potrditev (sprejeto)                       |
| 0x14 | `joinReject`    | host → client     | Zavrnitev (z razlogom)                     |
| 0x20 | `syncTick`      | host → clients    | Audio sinhronizacija (61 bajtov payload)   |
| 0x21 | `settingsSync`  | host → clients    | Posodobitev palete in efekta               |
| 0x22 | `showPhase`     | host → clients    | Sprememba faze (čakanje/live/konec)        |
| 0x30 | `heartbeat`     | client → host     | Dokaz, da je klient še živ                 |
| 0x40 | `audienceCmd`   | obe smeri         | Ankete, raffle, sporočila publiki          |

---

## 3. Faza 1 — Host prižge Group Mode

### Kaj se zgodi ko host pritisne "Start":

```
GroupController.startHosting(session)
  │
  ├── UdpTransport.startHost(port: 4444)
  │     └── Spawna Dart Isolate → bind UDP socket na 0.0.0.0:4444
  │
  ├── Posluša UDP pakete (_packetSubscription → _onHostPacket)
  │
  ├── Wi-Fi Aware publish('crowd_lightshow', serviceInfo: JSON)
  │     JSON vsebuje: roomId, name, isLocked, isPublic, maxGuests, members
  │     → NAN: drugi Android-i z NAN podporo jo vidijo v ~1-3 s
  │
  ├── [Android, vedno] _startBleHotspotIfNeeded()
  │     └── LocalOnlyHotspot + BLE oglaša SSID + passphrase + roomId
  │         → iOS in Android naprave v bližini vidijo oglas in se povežejo
  │         (NAN klienti nadaljujejo po NAN; BLE hotspot je za ostale)
  │
  └── [iOS, vedno] _startBlePeripheralIfNeeded()
        ├── iOS oglaša sebe kot BLE peripheral (name|roomId)
        │   → Android naprave jo zaznajo → ustvarijo hotspot relay
        └── iOS host prav tako skeniraj za Android relay hotspot
            → Ko Android ustvari hotspot in oglasi BLE, iOS host se samodejno
              pridruži (NEHotspotConfiguration sistemski dialog, enkrat)
```

### GroupSession — konfiguracijski objekt seje:

| Polje               | Pomen                                                        |
|---------------------|--------------------------------------------------------------|
| `roomId`            | Unikatni ID sobe (npr. `room_ABCD12`)                        |
| `eventCode`         | Kratka koda za ročni vnos (npr. `ABCD12`)                   |
| `eventName`         | Prikazno ime                                                 |
| `isLocked`          | Ali zahteva PIN                                              |
| `lockPin`           | PIN (če je zaklenjeno)                                       |
| `maxGuests`         | Max. število gostov (null = neomejeno)                       |
| `allowLateJoin`     | Ali se sme pridružiti po začetku showa                       |
| `allowCodeJoin`     | Ali se sme pridružiti z ročno kodo (false = samo QR)         |
| `requireApproval`   | Ali mora host ročno potrditi vsak join                       |
| `flashWarning`      | Ali prikaže opozorilo za fotosenzitivnost                    |
| `holdingEffect`     | Čakalni ekran: 0=Dark, 1=Branding                           |
| `scheduledStartMs`  | Načrtovani čas začetka (Unix ms), null = ročni start        |

---

## 4. Faza 2 — Klient odpre "Join Group"

### Potek odkrivanja:

```
GroupModeScreen.initState()
  │
  ├── ConnectivityChecker.hasLocalNetwork()
  │     → Prikaz "Searching nearby..." spinnerja (ugasne po 4 s, stream ostane aktiven)
  │
  └── GroupController.startDiscovery()
        │
        ├── UdpTransport.startClient(port: 4444)
        │     └── Spawna Dart Isolate → bind UDP socket na 0.0.0.0:4444
        │
        ├── Wi-Fi Aware subscribe('crowd_lightshow')
        │     → Ko najde NAN host, sprozi _handleWifiAwarePeer()
        │     → Doda DiscoveredRoom v _discoveryController stream
        │     → UI se posodobi takoj
        │
        ├── Posluša nanDataStream za mDNS eventi
        │     → 'mdnsRoom' event → _handleMdnsRoom()
        │     → Prav tako doda DiscoveredRoom v stream
        │     (NsdManager dovoli samo en hkraten resolve; retry do 3x z 500 ms zamiko)
        │
        ├── Posluša BLE za hotspot oglase (_bleSubscription)
        │     → Najde hotspot → _onBleHotspot()
        │     → iOS: NEHotspotConfiguration sistemski dialog + pridruži se WiFi
        │     → Android: WifiNetworkSpecifier (API 29+) sistemski dialog
        │     → Ustvari DiscoveredRoom in ga doda v stream
        │
        └── [Android] Posluša BLE za iOS Crowd hoste (_bleIosHostSubscription)
              → Najde iOS host → _onIosHostFound()
              → Ustvari LocalOnlyHotspot + BLE oglas (relay za iOS hosta)
              → iOS host se poveže na ta hotspot, UDP sync steče
```

### Časi odkrivanja po metodi:

| Metoda                   | Pogoj                                         | Tipičen čas  |
|--------------------------|-----------------------------------------------|--------------|
| NAN discovery            | Android 10+ / iOS 14.1+ iPhone 12+, NAN podprt| 1–3 sekunde  |
| mDNS (NSD/Bonjour)       | Isti WiFi router                              | 2–5 sekund   |
| BLE + Hotspot (Android)  | Brez WiFi-ja, Android host                    | 10–20 sekund |
| BLE Peripheral (iOS)     | Brez WiFi-ja, iOS host + Android klient       | 15–30 sekund |
| BLE Peripheral + Relay   | iOS host, Android relay → iOS klient se pridruži| 20–40 sekund|

### DiscoveredRoom — kaj vsebuje:

| Polje         | Pomen                                                       |
|---------------|-------------------------------------------------------------|
| `roomId`      | Unikatni ID sobe                                            |
| `name`        | Prikazno ime                                                |
| `hostAddress` | IP (mDNS) ali NAN peer ID (NAN) ali "" (broadcast)         |
| `port`        | UDP port (vedno 4444)                                       |
| `isLocked`    | Ali zahteva PIN                                             |
| `isNanPeer`   | `true` = NAN, `false` = mDNS/WiFi                          |
| `txtData`     | Dodatni metapodatki (members, capacity, organized)          |

---

## 5. Faza 3 — Join handshake

### 5a. Klient pošlje JOIN_REQUEST:

Klient pritisne na sobo v seznamu:

```
sendJoinRequest(room, pin?)
  │
  ├── [NAN peer] WifiAware.sendNanMessage(hostAddress, packet)
  │     → Direktno na NAN peer ID, brez routerja
  │
  ├── [mDNS peer, ima IP] UDP unicast → InternetAddress(hostAddress):4444
  │
  └── UDP broadcast → 255.255.255.255:4444  ← vedno se pošlje kot fallback
```

**Payload JOIN_REQUEST (JSON):**
```json
{
  "eventCode": "ABCD12",
  "method": "nearby",
  "pin": "1234"
}
```

`method` vrednosti: `"nearby"` (NAN/odkrit), `"qr"` (QR skeniranje), `"code"` (ročni vnos)

### 5b. Host obdela JOIN_REQUEST:

Host prejme paket v `_onHostPacket()` → `_handleJoinRequest()`:

```
_handleJoinRequest(packet)
  │
  ├── [1] Rate limiting
  │     → Max 5 poskusov / 60 s / vir (IP ali NAN peer ID)
  │     → Prekoračitev → tiha zavrnitev (brez paketa nazaj)
  │
  ├── [2] Preverba event kode
  │     → packet.eventCode != session.eventCode → REJECT 0x02
  │
  ├── [3] QR-only preverba
  │     → allowCodeJoin == false && method == "code" && ni v acceptedSources
  │     → REJECT 0x05
  │
  ├── [4] PIN preverba
  │     → session.isLocked && (pin == null || pin != lockPin)
  │     → REJECT 0x01
  │
  ├── [5] Kapaciteta
  │     → acceptedSources.length >= maxGuests → REJECT 0x03
  │
  ├── [6] Late join
  │     → !allowLateJoin && _showStarted → REJECT 0x04
  │
  ├── [7] Odobritvena vrsta (requireApproval)
  │     → Shrani v _pendingApprovals → čaka na host akcijo
  │     → Host vidi zahtevo v UI, klikne "Approve" ali "Reject"
  │
  └── [8] SPREJETO
        ├── _acceptedSources.add(source)  ← dedup key za ponovne povezave
        ├── _memberCount++
        ├── _clientLastSeen[source] = now  ← za heartbeat timeout
        └── Pošlje JOIN_ACK
```

**Razlogi zavrnitve (JOIN_REJECT payload byte):**

| Koda | Razlog                              |
|------|-------------------------------------|
| 0x00 | Splošna zavrnitev (host ročno)      |
| 0x01 | Napačen PIN                         |
| 0x02 | Napačna event koda                  |
| 0x03 | Soba je polna                       |
| 0x04 | Late join ni dovoljen               |
| 0x05 | Samo QR način                       |
| 0x06 | Odobritvena zahteva je potekla (5 min) |

### 5c. Host pošlje JOIN_ACK:

ACK gre po isti poti, po kateri je prišel JOIN_REQUEST:

```
[NAN] → WifiAware.sendNanMessage(packet.nanPeerId, ackPacket)
[UDP] → UDP unicast na packet.sourceAddress:sourcePort
        ali UDP broadcast če naslov ni znan
```

**Payload JOIN_ACK (JSON):**
```json
{
  "status": "accepted",
  "roomId": "room_ABCD12",
  "eventName": "Summer Party",
  "flashWarning": true,
  "phase": 0,
  "holdingEffect": 1,
  "allowGuestEffects": false,
  "scheduledStartMs": 1743500000000
}
```

`phase`: 0 = čakanje, 1 = live (klient se takoj sinhronizira)

### 5d. Klient obdela JOIN_ACK in vzpostavi NAN data path:

```
_onNanData(event) → packet.type == joinAck
  │
  ├── Shrani _hostNanPeerId = packet.nanPeerId
  ├── WifiAware.connect(peerId: _hostNanPeerId)
  │     → Zahteva NAN data path (P2P link brez routerja)
  │
  └── Timer(10s) — če data path ni vzpostavljen v 10 s:
        → _hostNanPeerId = null
        → Nadaljuje z UDP (brez NAN data path)
```

Klient preide v VisualizerScreen z `role = client`, `session.hostAddress` = IP ali NAN peer ID hosta.

---

## 6. Faza 4 — Live sinhronizacija

### 6a. Host pošilja syncTick pakete:

Klicano v `_onAnalyzedData()` na vsak audio frame:

**Adaptivna frekvenca (nova implementacija):**

```
beat ali strong onset (onset > 0.5) → 30 Hz (vsak 33 ms)  ← na udarcih
normalni signal                      → 20 Hz (vsak 50 ms)  ← osnova
tišina (energy < 0.08)              →  8 Hz (vsak 125 ms) ← varčevanje
```

**syncTick payload (61 bajtov, zero-alloc buffer):**

```
Bytes 0-3:   BPM (float32 LE)
Bytes 4-7:   Beat phase 0.0-1.0 (float32 LE)
Bytes 8-11:  Beat confidence (float32 LE)
Bytes 12-15: Energy level (float32 LE)
Bytes 16-...: Ostali audio parametri (spectral centroid, onset itd.)
```

**Routing syncTick (host → clients):**

```
sendSyncPacket(packet)
  │
  ├── [1] NAN UDP → vse NAN IPv6 naprave (_nanClientIpv6List)
  │     Najhitrejša pot, brez routerja, ~2 ms latency
  │
  ├── [2] UDP unicast → vse znane IP naprave (_clientAddresses)
  │     Za mDNS/WiFi naprave s poznanim IP-jem
  │
  ├── [3] NAN MSG fallback → naprave v _nanJoinedPeerIds brez data path
  │     Omejeno na 5 Hz (max 200 ms interval) — NAN MSG rate limit
  │
  └── [4] UDP broadcast → 255.255.255.255:4444
        Samo ko ni nobenih klientov (prazna soba) — last resort
```

### 6b. settingsSync — sinhronizacija nastavitev:

Pošiljano ko se spremenijo barve/efekt, **ali** vsakih 5 sekund (periodic resync):

```
Pogoji za pošiljanje:
  settings != _lastSentSettings          ← sprememba
  OR
  nowMs - _lastSettingsSyncMs >= 5000    ← vsake 5 sekund
```

Namen: naprave, ki se pridružijo med showen, dobijo pravilne barve/efekt brez ročnega handshaka.

### 6c. showPhase — sprememba faze showa:

| Faza | Pomen           | Klient vidi               |
|------|-----------------|---------------------------|
| 0    | Čakanje         | Holding screen (Dark/Branding) |
| 1    | Live            | Sinhroniziran vizualizator |
| 2    | Konec           | Konec animacija           |

### 6d. Klient interpolira beat phase:

Ker paketi prihajajo s 20-30 Hz zamudo, klient interpolira beat phase med paketi:

```dart
elapsed = now - _syncBeatPhaseReceivedAtMs
beatPhase = (_syncBeatPhase + elapsed / _syncBeatIntervalMs) % 1.0
```

To zagotavlja gladko animacijo pri 60 fps, čeprav sync ticki prihajajo samo 20-30x na sekundo.

---

## 7. Faza 5 — Heartbeat in odkrivanje odklopitve

### 7a. Klient pošilja heartbeat:

```
Timer(vsake 3 sekunde):
  → sendSyncPacket(BinaryPacket(type: heartbeat))

Routing:
  [NAN data path]     → sendNanData na host NAN IPv6
  [NAN peer, brez DP] → sendNanMessage na _hostNanPeerId
  [UDP]               → broadcast 255.255.255.255:4444
```

### 7b. Klient zaznava izgubo povezave:

```
Timer(10 sekund od zadnjega paketa hosta):
  → _isConnectionLost = true
  → UI prikaže "Connection lost" banner

Timer(2 minuti od zadnjega paketa hosta):
  → _isHostGone = true
  → UI prikaže "Host went offline" s opcijo za izhod
```

### 7c. Host zaznava mrtve kliente (pruning):

```
Timer(vsake 30 sekund):
  _pruneStaleClients()

Logika:
  Za vsak vir v _clientLastSeen:
    Če zadnji paket > 45 sekund nazaj:
      → Odstrani iz _acceptedSources
      → Odstrani iz _clientAddresses
      → _memberCount--
      → Posodobi UI s novim številom članov
```

### 7d. Odobritvena vrsta — auto-expire:

```
Timer(vsako minuto):
  _expireOldApprovals()

Logika:
  Za vsako čakajočo zahtevo:
    Če arrivedAt > 5 minut nazaj:
      → Pošlje REJECT 0x06
      → Odstrani iz vrste
```

---

## 8. Faza 6 — App lifecycle (ozadje/nadaljevanje)

### Ko gre app v ozadje (paused/inactive):

```
didChangeAppLifecycleState(paused)
  │
  ├── TorchService.off()           ← ugasni baterijo
  ├── _audioController.stop()      ← sprosti mikrofon
  ├── _analyzedSubscription.cancel()
  ├── _heartbeatTimeoutTimer.cancel() ← ozadje ≠ napaka povezave
  └── UdpTransport.stop()          ← zapre UDP socket
        (fire-and-forget ker didChangeAppLifecycleState ne more await)
```

### Ko se app vrne v ospredje (resumed):

```
didChangeAppLifecycleState(resumed)
  │
  ├── _startAudio()               ← znova začne mikrofon
  ├── _setupBrightness()
  │
  ├── [HOST] GroupRepository.restartHostTransport()
  │     ├── await _transport.stop()   ← čaka na čisti stop
  │     ├── await _transport.startHost(4444)
  │     └── Znova vzpostavi subscriptions
  │
  └── [CLIENT] Preverba stanja
        elapsed = now - _lastPacketReceivedMs

        Če elapsed > 10 s:          → _isConnectionLost = true
        Če elapsed > 120 s:         → _isHostGone = true
        Če je vse OK:               → _resetHeartbeatTimeout()
```

**iOS BLE v ozadju:**
`Info.plist` vsebuje `UIBackgroundModes: [bluetooth-peripheral, bluetooth-central]`. To omogoča, da iOS nadaljuje BLE oglaševanje (kot host) in skeniranje (kot klient) ko je app v ozadju. Brez tega bi iOS BLE takoj premoral ob prehodu v ozadje.

**Zakaj `await _transport.stop()` v restartHostTransport?**
`didChangeAppLifecycleState` ne more biti `async`, zato je `stop()` pri prehodu v ozadje fire-and-forget. Ko se app vrne, je UDP socket morda v nedoločenem stanju. `restartHostTransport()` vedno najprej počaka na čisti stop, šele potem odpre nov socket.

---

## 9. Varnostni mehanizmi

### Source allowlisting (klient):

```dart
_allowedHostAddress = session.hostAddress  // IP ali NAN peer ID iz JOIN_ACK

// V _onUdpData():
if (_allowedHostAddress != null &&
    packet.sourceAddress != _allowedHostAddress) {
  // Zavrzi — paket ne pride od pravega hosta
  return;
}
```

Ščiti pred lažnimi sync paketi od tretjih naprav na istem omrežju.

### NAN passphrase (per-session):

NAN data path je zaščiten s passphraso, izpeljano iz roomId:

```dart
nanPassphrase = "crowd_${roomId.take(12)}_nan"  // enako na host in klient strani
```

Obe strani (host ob `publish()`, klient ob `registerPeer()`) izpeljeta isto passhraso iz roomId v NAN serviceInfo. Preprečuje, da bi tuja naprava porabila redki NAN data path slot (~4–8 per device).

### Identifikacija vira (host):

JOIN_REQUEST mora vsebovati vsaj eno od: `sourceAddress` (IP) ali `nanPeerId`. Paketi brez obeh so takoj zavrženi — ni mogoče slediti storilcu in ni smiselno obdelati zahteve.

```dart
final source = packet.sourceAddress ?? packet.nanPeerId;
if (source == null) return;  // tiha zavrnitev
```

### Rate limiting (host):

- Max **5 join poskusov** na vir (IP ali NAN peer ID) v **60 sekundah**
- Prekoračitev → tiha zavrnitev (napadovalec ne ve ali ga blokira)
- Po uspešni sprejemu je vir v `_acceptedSources` → ponovne povezave niso rate-limitirane

### QR-only zaščita (host):

Ko je `allowCodeJoin = false`, je dovoljen samo QR ali pravi NAN peer. Preverja se **`packet.nanPeerId != null`** (fizični dokaz NAN poti), ne le polje `method` v JSON payloadu. Napadalec, ki pošlje `method='nearby'` po UDP, je zavrnjen.

```dart
final isNanPeer = packet.nanPeerId != null;
if (!session.allowCodeJoin && !isNanPeer && method != 'qr' &&
    !_acceptedSources.contains(source)) {
  _sendJoinReject(packet, 0x05);
}
```

### Odobritvena čakalna vrsta — kapacitetna omejitev:

`_pendingApprovals` je omejen na **50 vnosov**. Ko je vrsta polna, novi JOIN_REQUEST dobi REJECT 0x03 (soba polna). Preprečuje memory exhaustion napad z množičnimi zahtevami pri `requireApproval = true`.

### Dedup za member count:

`_acceptedSources` je `Set<String>` — isti klient (isti IP/NAN peer) ne more povečati `_memberCount` večkrat, ne glede na to koliko krat pošlje JOIN_REQUEST.

### BLE — zaupnost poverilnic:

- SSID se ne logira v produkcijskem kodu (le `roomId` v debug logu)
- Shranjeni WiFi profil (API < 29, `WifiManager.addNetwork`) se **odstrani** ob čiščenju seje (`removeNetwork(legacyNetId)`)
- NAN data path zaklenjen s per-session passphraso (glejte razdelek zgoraj)

### Android NAN UDP — validacija naslova:

`sendNanUdp()` sprejema le literalne IPv6 naslove (vsebujejo `:`, brez presledkov ali `/`). Preprečuje DNS resolution ki bi jo povzročila hostname vrednost v `targetIp`.

```kotlin
if (!targetIp.contains(':') || targetIp.contains(' ') || targetIp.contains('/')) {
    Log.w("WifiAware", "sendNanUdp: rejected non-IPv6 target")
    return
}
```

---

## 10. Tabela situacij

| Situacija | Kaj se zgodi |
|-----------|--------------|
| Host prižge Group Mode | NAN publish + mDNS registracija, po potrebi BLE hotspot |
| Klient odpre "Join Group" | NAN subscribe, posluša mDNS, posluša BLE — stream teče ves čas |
| Host vidno ni pod "Join Group" | NAN ni podprt ALI mDNS ni registriral → klient vnese kodo ročno |
| Klient vpiše napačno kodo | HOST pošlje REJECT 0x02, UI prikaže napako |
| Soba je zaklenjena, brez PIN | HOST pošlje REJECT 0x01, UI zahteva PIN |
| Soba je polna | HOST pošlje REJECT 0x03, UI javi "Soba je polna" |
| requireApproval = true | Zahteva gre v čakalno vrsto, klient čaka, host odobri/zavrne |
| Klient gre v ozadje med showem | UDP socket se zapre, heartbeat timeout se ne šteje, po vrnitvi se obnavlja |
| Host gre v ozadje med showem | UDP socket se zapre, po vrnitvi se restartar s `restartHostTransport()` |
| Klient izgubi WiFi med showem | Po 10 s → "Connection lost" banner, po 2 min → "Host went offline" |
| Host izgubi WiFi med showem | Klienti dobijo "Connection lost", host nadaljuje v solo načinu |
| Klient se odjavi in vrne | `_acceptedSources` ohrani vir → member count se ne podvoji, join je hitrejši |
| Klient ne pošlje heartbeat 45 s | HOST ga avtomatično odstrani iz `_memberCount` |
| Odobritvena zahteva čaka 5 min | HOST jo avtomatično zavrne z REJECT 0x06 |
| NAN data path ni vzpostavljen v 10 s | Klient nadaljuje z UDP unicast/broadcast fallback |
| App prejme memory pressure | Effect cache se delno sprosti (aktiven efekt ostane) |

---

## 11. Isolate arhitektura (UDP transport)

```
Main thread (Flutter)                  Dart Isolate (UDP socket)
─────────────────────────────────────────────────────────────────
_sendPort.send({cmd: startHost, ...})  → socket bind na 0.0.0.0:4444
_sendPort.send({cmd: send, bytes, ...})→ socket.send(bytes, address, port)
                                       ← send({event: packetReceived, bytes})
BinaryPacket.fromBytes(bytes)
_packetController.add(packet)
                                       ← send({event: stopped})
_stopCompleter.complete()
```

**Zakaj isolate?**
Flutter UI teče na main thread. UDP socket operacije (posebej `bind` in `receive`) morajo biti neblokirajoče. Isolate zagotavlja, da socket I/O ne zamrzne animacij (60 fps render loop).

**Timeout pri spawnu:**
Če isolate ne odgovori v 5 sekundah, se pokliče `_cleanup()` in vrže `TimeoutException`.

---

## 12. Sync payload struktura (61 bajtov)

Pre-allocated buffer (`_syncPayloadBuf`) se reciklira vsak frame — brez garbage collection.

Vsebina je definirana v `_buildSyncPayload()` v `visualizer_screen.dart` in vključuje vse audio parametre potrebne za verjetno rekonstrukcijo vizualizacije na strani klienta:
- BPM + beat phase + beat confidence + energy
- Spectral centroid, rolloff, flux
- Onset strength
- Silence flag

---

## 13. Pogoji delovanja po scenariju

### Kaj "deluje" pomeni
App deluje ko:
1. Gost se pojavi v "Join Group" brez ročnega vnosa kode
2. Gost se uspešno pridruži v < 30 sekund
3. Sync ticki prihajajo dovolj pogosto za gladek light show (≥ 5 Hz minimum, 20 Hz idealno)

---

### Scenarij A — Oba Android, NAN podpora (Android 10+)

**Pogoji:**
- Host: Android 10+ (2019+), Wi-Fi Aware podprt
- Klienti: Android 10+
- Infrastruktura: **ni potrebna** — brez routerja, brez interneta

**Potek:**
- Host objavi NAN service → klienti ga odkrijejo v 1–3 s
- Join handshake gre po NAN message (brez routerja)
- Sync po NAN UDP data path za prvih ~4–8 klientov (30 Hz, ~2 ms latency)
- Preostali klienti dobijo NAN message fallback (5 Hz)

**Kakovost:**
| Klientov | Sync za prve 4–8 | Sync za ostale |
|----------|-----------------|----------------|
| 1–8      | 30 Hz ✅        | —              |
| 9–50     | 30 Hz ✅        | 5 Hz ⚠️       |
| 51–100   | 30 Hz ✅        | 5 Hz ⚠️       |

> **Opomba:** 5 Hz sync s beat phase interpolacijo na klientu je funkcionalen za light show, ni pa enak 20–30 Hz.

---

### Scenarij B — Skupni WiFi router (kateri koli)

**Pogoji:**
- Host: katerikoli telefon (Android ali iOS)
- Klienti: katerikoli telefon
- Infrastruktura: **router ki NI client-isolated** — domač router, event router, mobilni hotspot organizatorja

**Router nastavitve — kaj je potrebno:**
| Nastavitev | Vrednost | Opomba |
|---|---|---|
| Client isolation / AP isolation | **IZKLOPLJENO** | Privzeto izklopljeno na domačih routerjih; privzeto VKLOPLJENO na venue/hotel/javnih omrežjih |
| mDNS / Multicast | **DOVOLJENO** | Privzeto dovoljeno na domačih routerjih |
| UDP broadcast | **DOVOLJENO** | Privzeto dovoljeno |
| Internet | **ni potreben** | App deluje brez interneta |

**Potek:**
- Host objavi mDNS service → klienti ga odkrijejo v 2–5 s
- Join handshake gre po UDP broadcast/unicast
- Sync po UDP unicast za vse kliente (20–30 Hz)

**Kakovost:**
| Klientov | Sync za vse |
|----------|-------------|
| 1–100+   | 20–30 Hz ✅ |

> Ni hardwareslimit kot pri NAN. Za 100 naprav: ~200 KB/s upload od hosta — trivialno za kateri koli router.

---

### Scenarij C — Brez routerja, mešane naprave (Android + iOS)

**Pogoji:**
- Host: Android telefon (potrebno za LocalOnlyHotspot)
- Klienti: Android (NAN) + iOS (BLE hotspot pot)
- Infrastruktura: **ni potrebna**

**Potek za Android kliente:**
- NAN odkrivanje → join → sync (enako kot Scenarij A)

**Potek za iOS kliente:**
1. Host ustvari Android LocalOnlyHotspot (izolirano WiFi omrežje, brez interneta)
2. Host oglašuje SSID + geslo via BLE
3. iOS klient zazna BLE oglas
4. **iOS prikaže sistemski dialog:** "Pridružiti se omrežju [SSID]?" → uporabnik tapne OK
5. iOS se poveže na hotspot
6. mDNS odkrivanje → join → sync (20–30 Hz)

**Kakovost:**
| Klienti | Sync |
|---------|------|
| Android (NAN) | 30 Hz ✅ |
| iOS (hotspot) | 20–30 Hz ✅ (po enem dialogu) |

> **Omejitev Android hotspota:** Različne naprave podpirajo različno število simultanih klientov na LocalOnlyHotspot (tipično 8–15). Za 100 iOS naprav ta pot ni dovolj — potreben je router.

---

### Scenarij D — Venue WiFi s client isolation (klubi, dvorane, hoteli)

**Pogoji:**
- Vsi na istem venue WiFi-ju
- Client isolation je vklopljen (naprave ne vidijo ena druge)

**Potek:**
- mDNS: ❌ multicast blokiran
- UDP unicast/broadcast: ❌ client isolation blokira
- Android NAN: ✅ NAN deluje neodvisno od WiFi routerja (Android 10+)
- iOS NAN (iPhone 12+, iOS 14.1+): ✅ iOS↔iOS NAN deluje brez routerja
- iOS NAN cross-platform (iOS 26+): ✅ iOS↔Android NAN deluje
- iOS klienti (starejši iPhone / iOS < 14.1): ❌ brez NAN — samo BLE hotspot pot

**Priporočilo:** Za mešano publiko (stari iOS + Android) organizator prinese lasten router.

---

### Scenarij E — Event z namenskim routerjem (priporočeno za 50+ ljudi)

**Pogoji:**
- Organizator prinese kateri koli router (domač, travel router ~15€, ali mobilni hotspot)
- Brez interneta na routerju je OK — samo lokalno omrežje
- Client isolation mora biti IZKLOPLJENO (privzeto na večini routerjev)

**Potek:** Enako kot Scenarij B — polna kakovost za vse naprave.

**Priporočena oprema:**
| Oprema | Cena | Kapaciteta |
|---|---|---|
| TP-Link TL-WR802N travel router | ~15€ | 32 naprav |
| TP-Link TL-MR100 | ~30€ | 64 naprav |
| Android mobilni hotspot (brez interneta) | 0€ | 10–15 naprav |

---

### Scenarij F — Brez routerja, iOS host + Android klient

**Pogoji:**
- Host: iPhone 12+, iOS 14.1+
- Klienti: Android (katerakoli verzija s BLE)
- Infrastruktura: **ni potrebna**

**Potek:**
1. iOS host prižge Group Mode → BLE peripheral oglas (name|roomId)
2. iOS host prav tako skeniraj za Android relay hotspot
3. Android klient zazna iOS BLE peripheral → ustvari LocalOnlyHotspot + BLE oglas (SSID|pass|roomId)
4. iOS host zazna BLE oglas hosta → prikaže se snackbar "Joining SSID..."
5. **iOS prikaže sistemski dialog:** "Pridružiti se omrežju [SSID]?" → enkrat tapneš OK
6. iOS host je zdaj na Android hotspot mreži → UDP sync steče (20–30 Hz)

**Kakovost:**
| Klienti | Sync |
|---------|------|
| Android (hotspot relay) | 20–30 Hz ✅ (po enem dialogu na iOS) |
| iOS klienti (iPhone 12+) | NAN iOS↔iOS ✅ |

> **Opomba:** Android postane "relay" med iOS hostom in UDP transportom. iOS host se poveže na Android hotspot — ne obratno.

---

### Pregledna tabela scenarijev

| Scenarij | Host | Klienti | Infrastruktura | Max kakovost | Opomba |
|---|---|---|---|---|---|
| A | Android NAN | Android NAN | Nič | 30 Hz za prvih 8, 5 Hz za ostale | Idealno za Android-only |
| B | Kdorkoli | Kdorkoli | Domač/event router | 20–30 Hz za vse | Najboljše za 50+ |
| C | Android | Android + iOS | Nič | Android: 30 Hz, iOS: 20 Hz | iOS klikne OK enkrat |
| D | Kdorkoli | Kdorkoli | Venue WiFi (client-isolated) | Android/iOS NAN deluje, stari iOS ne | NAN ignorira client isolation |
| E | Kdorkoli | Kdorkoli | Namenski router | 20–30 Hz za vse | Priporočeno za organizirane evente |
| F | iOS (iPhone 12+) | Android | Nič | Android: 20–30 Hz po relay | Android ustvari hotspot relay |

---

### Hitri vodič za organizatorja

```
Imaš Android telefon kot host?
  │
  ├── Ja → NAN samodejno pokrije Android goste
  │         Za iOS goste → BLE hotspot (en klik)
  │         Za 50+ ljudi ali iOS-heavy publiko → dodaj router
  │
  └── Ne (iOS host, iPhone 12+, iOS 14.1+)
        ├── iOS klienti (iPhone 12+): NAN deluje direktno ✅
        ├── Android klienti: BLE relay pot — Android ustvari hotspot,
        │   iOS host se poveže (en sistemski dialog) ✅
        └── Stari iOS klienti (< iPhone 12) ali 50+ naprav → dodaj router

Imaš router?
  │
  ├── Domač / event router → preveri da client isolation = OFF (privzeto OK)
  ├── Travel router (TP-Link itd.) → client isolation privzeto OFF ✅
  ├── Venue WiFi → verjetno client isolation ON → ne bo delovalo
  └── Mobilni hotspot organizatorja → do ~10–15 naprav, client isolation OFF ✅
```

---

## 14. Povzetek podatkovnega toka

```
[MIKROFON]
    │
    ▼
AudioReactiveController
    │  AnalyzedAudio stream (~120 Hz)
    ▼
_onAnalyzedData()
    │
    ├── SilenceDetector.process()
    │
    ├── Adaptivni sync tick (8/20/30 Hz glede na energijo/beat)
    │     └── _buildSyncPayload() → BinaryPacket(syncTick, 61 bajtov)
    │           └── GroupRepository.sendSyncPacket()
    │                 ├── NAN UDP → kliente z data path
    │                 ├── UDP unicast → WiFi kliente
    │                 └── NAN MSG → kliente brez data path (5 Hz)
    │
    ├── settingsSync (ob spremembi ALI vsake 5 s)
    │     └── sendSyncPacket(settingsSync)
    │
    ├── _updateActiveColors()
    └── VisualizerPainter.paint() — 60 fps via Ticker
```

```
[KLIENT: prejem syncTick]
    │
    ├── BinaryPacket.fromBytes()
    ├── Source allowlisting (zavrni od napačnega hosta)
    ├── Sequence tracking (packet loss counter)
    ├── _syncBeatPhase / _syncBeatIntervalMs posodabljanje
    ├── _lastPacketReceivedMs = now
    └── _resetHeartbeatTimeout()
```

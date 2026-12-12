/// issue-110: which ways this phone can reach other phones right now, the
/// best one first, and the one thing the person should do when none works.
///
/// Group mode starts every channel it has at once (UDP broadcast on the LAN,
/// Bonjour/NSD, Wi-Fi Aware, BLE + Android hotspot) and the first that
/// delivers wins, so this module does not switch transports. It answers the
/// question the screens could not: on THIS phone, which of those can work,
/// and what is the single step that would make it better. Before it, the
/// setup screen guessed from "on Wi-Fi?" and "Wi-Fi Aware up?" only, which
/// told a free-Apple-ID iPhone it was Excellent while it could not broadcast
/// at all, and told an iPhone with Wi-Fi on but no network "No connection"
/// with no way forward (owner report, 2026-12-12).
///
/// Pure Dart: the screen probes the device ([ConnectionProbe]) and renders
/// the [ConnectionPlan]. Tests cover every probe combination.
library;

/// One way to carry the show between phones.
enum ConnRoute {
  /// Same LAN, UDP broadcast: the strongest and largest room. Needs a phone
  /// that may broadcast (every Android; an iPhone only with the multicast
  /// entitlement, i.e. a paid-account build).
  lanBroadcast,

  /// Same LAN, Bonjour discovery + UDP unicast (`net_lan_direct_enabled`).
  /// Needs no entitlement, so it is the iPhone free-account path.
  lanDirect,

  /// Wi-Fi Aware data path: Android to Android, no router, Wi-Fi radio on.
  nanData,

  /// Wi-Fi Aware messages: Android to Android, no router, slow.
  nanMessage,

  /// Android host opens its own hotspot and advertises it over BLE, so a
  /// phone without a shared network can join it.
  hotspot,
}

/// The one step to show the person, in plain words, when it helps.
enum ConnFix {
  /// Nothing to do.
  none,

  /// Android with the Wi-Fi radio off: one tap opens the system switch. No
  /// network has to be chosen — Wi-Fi Aware only needs the radio.
  turnOnWifi,

  /// No shared network and nothing that works without one on this phone
  /// (every iPhone, or an Android without Wi-Fi Aware): put the phones on
  /// one network, or on one phone's personal hotspot.
  joinSameNetwork,
}

/// What the screen measured on the device.
class ConnectionProbe {
  final bool isIos;

  /// On a Wi-Fi / LAN network (a private IPv4 on wlan/en).
  final bool onLan;

  /// Android: the Wi-Fi radio is switched on, whether or not a network is
  /// joined. Null when unknown (iOS cannot tell an app).
  final bool? wifiRadioOn;

  /// Wi-Fi Aware is usable now (Android, radio on, hardware present).
  final bool nanAvailable;

  /// The NAN data-path arm is on (`nan_data_path_enabled`).
  final bool nanDataPath;

  /// This app may send UDP broadcast ([ConnectivityChecker.maySendBroadcast]).
  final bool canBroadcast;

  /// `net_lan_direct_enabled` is on.
  final bool lanDirect;

  const ConnectionProbe({
    required this.isIos,
    required this.onLan,
    this.wifiRadioOn,
    this.nanAvailable = false,
    this.nanDataPath = false,
    this.canBroadcast = true,
    this.lanDirect = false,
  });
}

/// How good the room is, as the setup card shows it. Same meaning as before
/// issue-110: excellent = a shared LAN that works; good = Wi-Fi Aware with a
/// data path; poor = Wi-Fi Aware messages only; offline = nothing reaches
/// this phone.
enum LinkTier { checking, excellent, good, poor, offline }

class ConnectionPlan {
  /// Every route that can work on this phone right now, best first.
  final List<ConnRoute> routes;
  final LinkTier tier;
  final ConnFix fix;

  const ConnectionPlan({
    required this.routes,
    required this.tier,
    required this.fix,
  });

  ConnRoute? get best => routes.isEmpty ? null : routes.first;

  static const checking = ConnectionPlan(
    routes: [],
    tier: LinkTier.checking,
    fix: ConnFix.none,
  );
}

/// Pick the routes, the tier and the one fix for [p].
ConnectionPlan planConnection(ConnectionProbe p) {
  final routes = <ConnRoute>[];
  if (p.onLan) {
    if (p.canBroadcast) routes.add(ConnRoute.lanBroadcast);
    if (p.lanDirect) routes.add(ConnRoute.lanDirect);
  }
  // Wi-Fi Aware is Android only in this app (the iOS framework needs a paid
  // account's entitlement and is not adopted).
  if (!p.isIos && p.nanAvailable) {
    if (p.nanDataPath) routes.add(ConnRoute.nanData);
    routes.add(ConnRoute.nanMessage);
  }
  // An Android host can always open a hotspot for phones without a network.
  if (!p.isIos) routes.add(ConnRoute.hotspot);

  final hasLan =
      routes.contains(ConnRoute.lanBroadcast) ||
      routes.contains(ConnRoute.lanDirect);
  final LinkTier tier;
  if (hasLan) {
    tier = LinkTier.excellent;
  } else if (routes.contains(ConnRoute.nanData)) {
    tier = LinkTier.good;
  } else if (routes.contains(ConnRoute.nanMessage)) {
    tier = LinkTier.poor;
  } else {
    tier = LinkTier.offline;
  }

  final ConnFix fix;
  if (hasLan || routes.contains(ConnRoute.nanData)) {
    fix = ConnFix.none;
  } else if (p.onLan) {
    // On a network but no LAN route: an iPhone build without broadcast and
    // with `net_lan_direct_enabled` off. Nothing the person can change.
    fix = ConnFix.none;
  } else if (!p.isIos && p.wifiRadioOn == false) {
    // Turning the radio on is one tap and unlocks Wi-Fi Aware, and it is
    // also the first step to any network.
    fix = ConnFix.turnOnWifi;
  } else if (routes.contains(ConnRoute.nanMessage)) {
    // Works, slowly; a shared network would make it Excellent, but that is a
    // tip in the sheet, not a step the person must take.
    fix = ConnFix.none;
  } else {
    fix = ConnFix.joinSameNetwork;
  }
  return ConnectionPlan(routes: routes, tier: tier, fix: fix);
}

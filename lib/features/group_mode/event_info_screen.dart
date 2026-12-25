import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../l10n/app_localizations.dart';
import '../../common/app_router.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';
import '../home/demo_shows.dart';
import '../home/widgets/hero_background.dart';
import '../home/widgets/home_palette.dart';
import '../home/widgets/show_look.dart';
import '../../core/binary_protocol.dart';
import '../../core/analytics.dart';
import '../visualizer/visualizer_screen.dart';
import '../../core/app_health_diagnostics.dart';
import '../../core/connectivity_checker.dart';
import '../../core/logger.dart';
import '../../core/supabase_service.dart';
import 'connection_prompts.dart';
import 'discovered_room.dart';
import 'group_controller.dart';
import 'group_repository.dart';
import 'group_session.dart';
import 'group_state.dart';
import 'guest_roster.dart';
import 'join_ack_codec.dart';
import 'recent_rooms.dart';

class EventInfoScreen extends ConsumerStatefulWidget {
  final DiscoveredRoom? room;
  final String? directCode;

  /// True when the code was obtained by scanning a QR code (not manually typed).
  final bool isQrScan;

  /// Optional hotspot credentials carried in an offline QR fragment (`#s=&p=`)
  /// or cached from BLE discovery for explicit Android 10+ hotspot joins.
  final String? hotspotSsid;
  final String? hotspotPassphrase;

  const EventInfoScreen({
    super.key,
    this.room,
    this.directCode,
    this.isQrScan = false,
    this.hotspotSsid,
    this.hotspotPassphrase,
  }) : assert(
         room != null || directCode != null,
         'Provide either room or directCode',
       );

  @override
  ConsumerState<EventInfoScreen> createState() => _EventInfoScreenState();
}

class _EventInfoScreenState extends ConsumerState<EventInfoScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _listenForHotspotJoin();
      // A scanned QR or a deep link goes straight in. A show picked from the
      // list is presented first: Connect is the guest's own tap. A demo show
      // has no host behind it and never dials.
      if (!_isDemo && _autoConnect) _connect();
    });
  }

  void _listenForHotspotJoin() {
    final repo = ref.read(groupRepositoryProvider);
    _groupRepo = repo;
    _hotspotJoinSub = repo.bleHotspotJoinPending.listen((ssid) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context).groupModeJoiningSsid(ssid),
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    });
  }

  bool _isConnecting = false;
  bool _flashWarning = true; // default true (safe); updated from JOIN_ACK
  // Persistent inline error shown above the Connect button (cleared on retry).
  String? _inlineError;

  StreamSubscription<String>? _hotspotJoinSub;
  StreamSubscription? _joinAckSubscription;
  GroupRepository? _groupRepo;
  GroupController? _group;
  int _connectGen = 0;
  Timer? _joinTimeoutTimer;
  // A join that went out before discovery had an address for the room.
  StreamSubscription<DiscoveredRoom>? _addressSub;
  // JOIN resends inside the 30 s wait ([joinResendAtMs]). The limiter lives
  // as long as the screen, so a retry tap counts against the same 5 / 60 s
  // budget the host enforces — a resend the host would drop is not sent.
  final List<Timer> _joinResendTimers = [];
  final JoinRateLimiter _joinLimiter = JoinRateLimiter();

  /// Ends the join wait: timeout and every pending resend.
  void _stopJoinTimers() {
    _joinTimeoutTimer?.cancel();
    _addressSub?.cancel();
    _addressSub = null;
    for (final t in _joinResendTimers) {
      t.cancel();
    }
    _joinResendTimers.clear();
  }

  bool _isThisRoom(DiscoveredRoom r) {
    final id = r.roomId.toUpperCase();
    final wanted = _eventCode.toUpperCase();
    return id == wanted || id == 'ROOM_$wanted';
  }

  /// The room as discovery knows it now, by its best way in; the one this page
  /// was opened with when discovery has no address for it.
  DiscoveredRoom? _roomToJoin() {
    DiscoveredRoom? best;
    for (final r in ref.read(groupControllerProvider).discoveredRooms) {
      if (!_isThisRoom(r)) continue;
      if (best == null || r.route.index > best.route.index) best = r;
    }
    if (best == null || best.route == RoomRoute.none) {
      return widget.room ?? best;
    }
    return best;
  }

  /// The show as it was last announced, so a new name or new colours reach
  /// this page. Joining goes by [_roomToJoin].
  DiscoveredRoom? _liveRoom;

  DiscoveredRoom? get _shown => _liveRoom ?? widget.room;

  String get _eventName {
    // Discovered rooms carry the host's real name (via the announce beacon).
    // A typed/scanned code is unverified — show the code itself rather than
    // inventing a name for a room we haven't confirmed exists. A discovered
    // room with a blank name also falls back to its code.
    final name = _shown?.name.trim();
    if (name != null && name.isNotEmpty) return name;
    return _eventCode;
  }

  String get _eventCode {
    if (widget.room != null) {
      final id = widget.room!.roomId;
      return id.startsWith('room_') ? id.substring(5) : id;
    }
    return widget.directCode!;
  }

  bool get _autoConnect => widget.room == null || widget.isQrScan;

  bool get _isDemo => widget.room != null && DemoShows.isDemo(widget.room!);

  bool get _isLocked => widget.room?.isLocked ?? false;

  @override
  void dispose() {
    _connectGen++;
    _hotspotJoinSub?.cancel();
    _joinAckSubscription?.cancel();
    _stopJoinTimers();
    _group?.joinEnded();
    final repo = _groupRepo;
    if (repo != null) {
      unawaited(repo.leaveHotspotNetwork());
    }
    super.dispose();
  }

  bool _askingDnd = false;

  Future<void> _connect() async {
    if (_isDemo) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).demoShowNoConnect)),
      );
      return;
    }
    if (!mounted || _isConnecting || _askingDnd) return;
    // issue-110: ask once for Do Not Disturb before the first show.
    if (AppHealthDiagnostics.instance.connGuidanceEnabled) {
      _askingDnd = true;
      try {
        await maybeAskDoNotDisturb(
          context,
          prefs: ref.read(sharedPreferencesProvider),
          channel: ref.read(deviceStateChannelProvider),
        );
      } finally {
        _askingDnd = false;
      }
    }
    if (!mounted || _isConnecting) return;

    final l10n = AppLocalizations.of(context);
    final myGen = ++_connectGen;

    // Guard set BEFORE any await to prevent double-tap race condition.
    setState(() {
      _isConnecting = true;
      _inlineError = null;
    });

    final joinMethod = widget.room != null
        ? 'nearby'
        : (widget.isQrScan ? 'qr' : 'code');
    final joinStartedAt = DateTime.now();

    final isNanJoin = widget.room?.isNanPeer ?? false;
    final groupController = ref.read(groupControllerProvider.notifier);
    final groupRepo = ref.read(groupRepositoryProvider);
    _groupRepo = groupRepo;
    _group = groupController;

    // A scanned link can open this page before Home ever looked for rooms, and
    // the background stops looking: the socket is closed then and the request
    // would go nowhere.
    if (!groupRepo.isClientDiscovering) {
      await groupController.startDiscovery().timeout(
        const Duration(seconds: 3),
        onTimeout: () {},
      );
      if (!mounted || !_isConnecting || myGen != _connectGen) return;
    }

    // Offline hotspot pre-connect: prefer explicit QR credentials when
    // `net_qr_hotspot_enabled`, else cached BLE credentials when
    // `net_android_hotspot_join_enabled`. Runs before ConnectivityChecker so
    // an isolated phone on cellular can bind to the host's LocalOnlyHotspot.
    if (!isNanJoin) {
      String? targetSsid =
          (widget.hotspotSsid != null &&
              widget.hotspotSsid!.isNotEmpty &&
              AppHealthDiagnostics.instance.qrHotspotEnabled)
          ? widget.hotspotSsid
          : null;
      String? targetPass = widget.hotspotPassphrase;
      if (targetSsid == null &&
          AppHealthDiagnostics.instance.androidHotspotJoinEnabled) {
        final cached = groupRepo.bleHotspotForRoom(_eventCode);
        if (cached != null) {
          targetSsid = cached.ssid;
          targetPass = cached.passphrase;
        }
      }
      if (targetSsid != null) {
        await groupRepo.joinHotspotNetwork(
          ssid: targetSsid,
          passphrase: targetPass ?? '',
        );
        if (!mounted || !_isConnecting || myGen != _connectGen) return;
      }
    }

    // Network check — skip for NAN peers (no WiFi needed)
    var hasNetwork = true;
    if (!isNanJoin) {
      hasNetwork = await ConnectivityChecker.hasLocalNetwork();
      if (!mounted || !_isConnecting || myGen != _connectGen) return;
      final room = _roomToJoin();
      final hasNan = room != null && (room.isNanPeer || room.nanPeer != null);
      if (!hasNetwork && !hasNan) {
        setState(() {
          _isConnecting = false;
          _inlineError = l10n.eventNoNetworkBody;
        });
        unawaited(
          SupabaseService.sendJoinAttempt(
            eventCode: _eventCode,
            method: joinMethod,
            result: 'no_network',
          ),
        );
        return;
      }
    }

    // Joining never asks for a PIN: a locked host is not listed, and a scan
    // carries no PIN, so a locked host simply rejects.
    const String? pin = null;
    unawaited(HapticFeedback.mediumImpact());
    Analytics.groupJoinAttempted(
      method: widget.room != null ? 'nearby' : 'code',
    );

    // Subscribe BEFORE sending the join request — a fast host (NAN message or
    // same-LAN unicast) can answer with JOIN_ACK before a subscription attached
    // after the send would be listening, and the ACK would be lost.
    // Cancel any previous subscription before creating a new one (retry path).
    await _joinAckSubscription?.cancel();
    if (!mounted || !_isConnecting || myGen != _connectGen) return;
    _joinAckSubscription = groupRepo.packets.listen((packet) {
      if (packet.type == PacketType.joinAck) {
        if (!mounted) return;

        final parsed = JoinAckCodec.decode(packet.payload);
        if (parsed == null) return;

        // ACKs are also broadcast, so every nearby guest receives them. Ignore
        // an ACK for a different room so a guest joining room A is never pulled
        // into room B. Keep listening (don't cancel) until our own ACK arrives.
        final ackRoomId = parsed.roomId;
        final ackCode = ackRoomId.startsWith('room_')
            ? ackRoomId.substring(5)
            : ackRoomId;
        if (ackCode.toUpperCase() != _eventCode.toUpperCase()) return;

        // This ACK is for us — stop listening and proceed.
        _joinAckSubscription?.cancel();
        _stopJoinTimers();

        Analytics.groupJoinSuccess();
        // Report transport mode from client side: NAN when peerId is present, UDP otherwise.
        Analytics.groupNetworkMode(
          mode: packet.nanPeerId != null ? 'nan' : 'udp',
        );
        unawaited(
          SupabaseService.sendJoinAttempt(
            eventCode: _eventCode,
            method: joinMethod,
            result: 'success',
            latencyMs: DateTime.now().difference(joinStartedAt).inMilliseconds,
            transport: packet.nanPeerId != null ? 'nan' : 'udp',
          ),
        );
        RecentRooms.add(_eventCode, _eventName);
        setState(() {
          _isConnecting = false;
          _flashWarning = true;
        });

        final ackSession = GroupSession(
          roomId: widget.room?.roomId ?? 'room_$_eventCode',
          role: VisualizerRole.client,
          eventCode: _eventCode,
          eventName: _eventName,
          isPublic: widget.room?.isListable ?? true,
          isLocked: _isLocked,
          lockPin: pin,
          flashWarning: true,
          holdingEffect: parsed.holdingEffect,
          initialGuestPhase: parsed.phase,
          scheduledStartMs: parsed.scheduledStartMs,
          allowGuestEffects: parsed.allowGuestEffects,
          groupSessionId: parsed.groupSessionId,
          // Record host's source address so VisualizerScreen can filter packets.
          hostAddress: packet.sourceAddress ?? packet.nanPeerId,
        );
        pushShow(
          Navigator.of(context),
          appRoute(
            VisualizerScreen(role: VisualizerRole.client, session: ackSession),
          ),
        );
      } else if (packet.type == PacketType.joinReject) {
        _joinAckSubscription?.cancel();
        _stopJoinTimers();
        groupController.joinEnded();
        if (!mounted) return;
        setState(() => _isConnecting = false);
        HapticFeedback.heavyImpact();
        final reason = packet.payload.isNotEmpty ? packet.payload[0] : 0x00;
        final reasonStr = switch (reason) {
          0x01 => 'wrong_pin',
          0x02 => 'not_found',
          0x03 => 'full',
          0x04 => 'late_join',
          0x05 => 'qr_only',
          _ => 'rejected',
        };
        Analytics.groupJoinFailed(reason: reasonStr);
        unawaited(
          SupabaseService.sendJoinAttempt(
            eventCode: _eventCode,
            method: joinMethod,
            result: reasonStr,
            latencyMs: DateTime.now().difference(joinStartedAt).inMilliseconds,
          ),
        );
        final String msg = switch (reason) {
          0x01 => l10n.eventErrRejected,
          0x02 => l10n.eventErrNotFound,
          0x03 => l10n.eventErrFull,
          0x04 => l10n.eventErrLateJoin,
          0x05 => l10n.eventErrQrOnly,
          _ => l10n.eventErrRejected,
        };
        // All join failures surface inline (red banner above Connect); the
        // Connect button itself doubles as Retry and clears the banner.
        setState(() => _inlineError = msg);
      }
    });

    // The request or its ACK can be lost on the radio; resend the same join
    // at 6 s and 15 s (plus a random moment) while still waiting.
    void sendJoin({required bool isResend}) {
      if (!_joinLimiter.tryAttempt(
        _eventCode,
        DateTime.now().millisecondsSinceEpoch,
      )) {
        return;
      }
      final room = _roomToJoin();
      if (room == null ||
          (widget.room == null && room.route == RoomRoute.none)) {
        groupController.joinByCode(
          _eventCode,
          pin: pin,
          method: widget.isQrScan ? 'qr' : 'code',
        );
        return;
      }
      // No answer over the LAN: the same host as a NAN peer, if there is one
      // (rescues AP client isolation on Android <-> Android).
      final viaNan = isResend || !hasNetwork;
      groupController.joinRoom(
        (viaNan ? room.nanPeer : null) ?? room,
        pin: pin,
      );
    }

    _stopJoinTimers();
    sendJoin(isResend: false);
    // An iPhone signed with a free Apple ID cannot broadcast: without the
    // host's address that request reached nobody. Ask again the moment
    // discovery has one instead of waiting for the resend.
    if ((_roomToJoin()?.route ?? RoomRoute.none) == RoomRoute.none) {
      _addressSub = groupRepo.discoveredRooms.listen((r) {
        if (r.route == RoomRoute.none || !_isThisRoom(r)) return;
        _addressSub?.cancel();
        if (!mounted || !_isConnecting) return;
        if (!_joinLimiter.tryAttempt(
          _eventCode,
          DateTime.now().millisecondsSinceEpoch,
        )) {
          return;
        }
        groupController.joinRoom(r, pin: pin);
      });
    }
    for (final atMs in joinResendAtMs.skip(1)) {
      final waitMs = atMs + Random().nextInt(joinResendSpreadMs);
      _joinResendTimers.add(
        Timer(Duration(milliseconds: waitMs), () {
          if (mounted && _isConnecting) sendJoin(isResend: true);
        }),
      );
    }

    _joinTimeoutTimer = Timer(const Duration(seconds: 30), () {
      _stopJoinTimers();
      groupController.joinEnded();
      _joinAckSubscription?.cancel();
      unawaited(
        SupabaseService.sendJoinAttempt(
          eventCode: _eventCode,
          method: joinMethod,
          result: 'timeout',
          latencyMs: DateTime.now().difference(joinStartedAt).inMilliseconds,
        ),
      );
      unawaited(() async {
        try {
          if (!isNanJoin &&
              groupRepo.udpRxCount == 0 &&
              await ConnectivityChecker.hasWifiNetwork()) {
            AppLogger.w(
              'EventInfo',
              'wifi_isolated_suspect: Wi-Fi connected but 0 UDP packets received before 30 s timeout',
            );
            Analytics.groupJoinFailed(reason: 'wifi_isolated_suspect');
          }
        } catch (_) {}
      }());
      if (!mounted) return;
      final timeoutMsg = isNanJoin
          ? l10n.eventHostNotRespondingNearby
          : l10n.eventHostNotRespondingWifi;
      setState(() {
        _isConnecting = false;
        _inlineError = timeoutMsg;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final settings = ref.watch(appStateProvider.select((s) => s.settings));
    final roomId = widget.room?.roomId;
    DiscoveredRoom? find(GroupState s) {
      for (final r in s.discoveredRooms) {
        if (r.roomId == roomId) return r;
      }
      return null;
    }

    ref.watch(
      groupControllerProvider.select((s) {
        final r = find(s);
        return r == null ? null : ShowLook.signature(r);
      }),
    );
    // A show that drops out of discovery keeps its last look on this page.
    _liveRoom = find(ref.read(groupControllerProvider)) ?? _liveRoom;
    // The page wears the show's colours, not the guest's own.
    final look = ShowLook.of(_shown, settings);
    final palette = look.palette;
    final media = MediaQuery.of(context);

    final members = int.tryParse(_shown?.txtData['members'] ?? '') ?? 0;
    final description = _shown?.txtData['description'];
    final photo = (widget.room?.roomId ?? _eventCode).codeUnits.fold<int>(
      0,
      (a, b) => a + b,
    );

    // The show, presented the way Home is: the photo melting into the ground
    // behind, the show's own name and avatar over it, Connect at the bottom.
    return Scaffold(
      backgroundColor: palette.bg,
      body: Stack(
        children: [
          Positioned.fill(
            child: HeroBackground(
              color: palette.bg,
              heroHeight: media.size.height * 0.6,
              topInset: media.padding.top,
              photoIndex: HeroBackground.photoIndexFor(
                look.photoPalette,
                photo,
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: CrowdTokens.maxContentWidth,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: CrowdTokens.gutter,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).backButtonTooltip,
                          onPressed: () => Navigator.maybePop(context),
                          icon: Icon(Icons.arrow_back_rounded, color: t.text),
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          reverse: true,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: media.size.height * 0.45,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    // The same tile as on the list card.
                                    if (widget.room != null) ...[
                                      ShowIcon(
                                        look: look,
                                        seed: _shown?.txtData['avatar'],
                                        size: 56,
                                      ),
                                      const SizedBox(width: 14),
                                    ],
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _eventName,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: CrowdTokens.tileTitle
                                                .copyWith(
                                                  fontSize: 28,
                                                  height: 32 / 28,
                                                  fontWeight: FontWeight.w500,
                                                  letterSpacing: -0.8,
                                                  color: HomePalette.ink,
                                                ),
                                          ),
                                          if (members > 0) ...[
                                            const SizedBox(
                                              height: CrowdTokens.s4,
                                            ),
                                            DeviceCount(
                                              count: members,
                                              label: l10n.homeNearbyPhones(
                                                members,
                                              ),
                                              color: t.textMuted,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                if (description != null) ...[
                                  const SizedBox(height: CrowdTokens.s16),
                                  Text(
                                    description,
                                    style: CrowdTokens.body.copyWith(
                                      color: t.text,
                                    ),
                                  ),
                                ],
                                if (_inlineError != null) ...[
                                  const SizedBox(height: CrowdTokens.s16),
                                  Text(
                                    _inlineError!,
                                    style: CrowdTokens.body.copyWith(
                                      color: t.statusError,
                                    ),
                                  ),
                                ],
                                if (_flashWarning) ...[
                                  const SizedBox(height: CrowdTokens.s24),
                                  // Kept: a health warning, not a detail.
                                  Text(
                                    l10n.eventFlashWarning,
                                    style: CrowdTokens.tileMeta.copyWith(
                                      color: t.textMuted,
                                      height: 18 / 13,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: CrowdTokens.s24),
                              ],
                            ),
                          ),
                        ),
                      ),
                      // Connect in the show's colour, not the guest's.
                      Theme(
                        data: Theme.of(context).copyWith(
                          extensions: <ThemeExtension<dynamic>>[
                            palette.tokens().copyWith(
                              accentJoin: look.palette.start,
                              onAccentJoin: HomePalette.ink,
                            ),
                          ],
                        ),
                        child: CrowdButton(
                          label: l10n.actionConnect,
                          variant: CrowdButtonVariant.connect,
                          busy: _isConnecting,
                          onTap: _connect,
                        ),
                      ),
                      if (_isConnecting)
                        Padding(
                          padding: const EdgeInsets.only(top: CrowdTokens.gap),
                          child: CrowdButton(
                            label: l10n.actionCancel,
                            variant: CrowdButtonVariant.soft,
                            onTap: () {
                              _connectGen++;
                              _joinAckSubscription?.cancel();
                              _stopJoinTimers();
                              _group?.joinEnded();
                              final repo = _groupRepo;
                              if (repo != null) {
                                unawaited(repo.leaveHotspotNetwork());
                              }
                              if (mounted) {
                                setState(() => _isConnecting = false);
                              }
                            },
                          ),
                        ),
                      SizedBox(
                        height: CrowdTokens.smartBottomPadding(
                          media.viewPadding.bottom,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../l10n/app_localizations.dart';
import '../../common/app_router.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';
import '../../common/show_card.dart';
import '../home/demo_shows.dart';
import '../home/widgets/home_pages.dart';
import '../../core/binary_protocol.dart';
import '../../core/analytics.dart';
import '../visualizer/visualizer_screen.dart';
import '../../core/app_health_diagnostics.dart';
import '../../core/connectivity_checker.dart';
import '../../core/logger.dart';
import '../../core/supabase_service.dart';
import 'connection_prompts.dart';
import 'discovered_room.dart';
import 'group_repository.dart';
import 'group_session.dart';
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
      // A demo show has no host behind it: show the page, never dial.
      if (!_isDemo && !_isLocked) _connect();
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

  final _pinController = TextEditingController();
  bool _isConnecting = false;
  bool _pinError = false;
  bool _flashWarning = true; // default true (safe); updated from JOIN_ACK
  // True after host rejects with 0x01 on a direct-code join — shows PIN field
  // even though _isLocked is false (we don't know lock state before joining).
  bool _requiresPin = false;
  // Persistent inline error shown above the Connect button (cleared on retry).
  String? _inlineError;

  StreamSubscription<String>? _hotspotJoinSub;
  StreamSubscription? _joinAckSubscription;
  GroupRepository? _groupRepo;
  int _connectGen = 0;
  Timer? _joinTimeoutTimer;
  // JOIN resends inside the 30 s wait ([joinResendAtMs]). The limiter lives
  // as long as the screen, so a retry tap counts against the same 5 / 60 s
  // budget the host enforces — a resend the host would drop is not sent.
  final List<Timer> _joinResendTimers = [];
  final JoinRateLimiter _joinLimiter = JoinRateLimiter();

  /// Ends the join wait: timeout and every pending resend.
  void _stopJoinTimers() {
    _joinTimeoutTimer?.cancel();
    for (final t in _joinResendTimers) {
      t.cancel();
    }
    _joinResendTimers.clear();
  }

  String get _eventName {
    // Discovered rooms carry the host's real name (via the announce beacon).
    // A typed/scanned code is unverified — show the code itself rather than
    // inventing a name for a room we haven't confirmed exists. A discovered
    // room with a blank name also falls back to its code.
    final name = widget.room?.name.trim();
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

  bool get _isDemo => widget.room != null && DemoShows.isDemo(widget.room!);

  bool get _isLocked => widget.room?.isLocked ?? false;

  @override
  void dispose() {
    _connectGen++;
    _pinController.dispose();
    _hotspotJoinSub?.cancel();
    _joinAckSubscription?.cancel();
    _stopJoinTimers();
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
    final needsPin = _isLocked || _requiresPin;
    if (needsPin && _pinController.text.length != 4) {
      setState(() => _pinError = true);
      unawaited(HapticFeedback.lightImpact());
      return;
    }
    setState(() {
      _isConnecting = true;
      _pinError = false;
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
    if (!isNanJoin) {
      final hasNetwork = await ConnectivityChecker.hasLocalNetwork();
      if (!mounted || !_isConnecting || myGen != _connectGen) return;
      if (!hasNetwork) {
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

    final pin = needsPin ? _pinController.text : null;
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
        Navigator.push(
          context,
          appRoute(
            VisualizerScreen(role: VisualizerRole.client, session: ackSession),
          ),
        );
      } else if (packet.type == PacketType.joinReject) {
        _joinAckSubscription?.cancel();
        _stopJoinTimers();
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
          0x01 => l10n.eventErrWrongPin,
          0x02 => l10n.eventErrNotFound,
          0x03 => l10n.eventErrFull,
          0x04 => l10n.eventErrLateJoin,
          0x05 => l10n.eventErrQrOnly,
          _ => l10n.eventErrRejected,
        };
        if (reason == 0x01) {
          // Show PIN field even on direct-code joins — we now know the room
          // is locked even though we didn't discover it via NAN/mDNS.
          setState(() {
            _pinError = true;
            _requiresPin = true;
          });
          _pinController.clear();
        }
        // All join failures surface inline (red banner above Connect); the
        // Connect button itself doubles as Retry and clears the banner.
        setState(() => _inlineError = msg);
      }
    });

    // The request or its ACK can be lost on the radio; resend the same join
    // at 6 s and 15 s while still waiting.
    DiscoveredRoom? findDiscoveredMatch({bool nanOnly = false}) {
      final rooms = ref.read(groupControllerProvider).discoveredRooms;
      final wanted = _eventCode.toUpperCase();
      DiscoveredRoom? fallback;
      for (final r in rooms) {
        final id = r.roomId.toUpperCase();
        if (id == wanted || id == 'ROOM_$wanted') {
          if (r.isNanPeer) return r;
          if (!nanOnly) fallback ??= r;
        }
      }
      return fallback;
    }

    void sendJoin({required bool isResend}) {
      if (!_joinLimiter.tryAttempt(
        _eventCode,
        DateTime.now().millisecondsSinceEpoch,
      )) {
        return;
      }
      if (widget.room != null) {
        // On resend, promote to a matching NAN peer if one appeared since the
        // first attempt (rescues AP client isolation on Android <-> Android).
        if (isResend && !widget.room!.isNanPeer) {
          final nanMatch = findDiscoveredMatch(nanOnly: true);
          if (nanMatch != null) {
            groupController.joinRoom(nanMatch, pin: pin);
            return;
          }
        }
        groupController.joinRoom(widget.room!, pin: pin);
      } else {
        // Direct-code / QR join: if discovery now holds this room (especially
        // as a NAN peer), promote from UDP broadcast to direct room join.
        final promoted = findDiscoveredMatch();
        if (promoted != null) {
          groupController.joinRoom(promoted, pin: pin);
        } else {
          groupController.joinByCode(
            _eventCode,
            pin: pin,
            method: widget.isQrScan ? 'qr' : 'code',
          );
        }
      }
    }

    _stopJoinTimers();
    sendJoin(isResend: false);
    for (final atMs in joinResendAtMs.skip(1)) {
      _joinResendTimers.add(
        Timer(Duration(milliseconds: atMs), () {
          if (mounted && _isConnecting) sendJoin(isResend: true);
        }),
      );
    }

    _joinTimeoutTimer = Timer(const Duration(seconds: 30), () {
      _stopJoinTimers();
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

    final members = int.tryParse(widget.room?.txtData['members'] ?? '') ?? 0;
    final description = widget.room?.txtData['description'];
    final needsPin = _isLocked || _requiresPin;

    // As in 1.6 (owner, 2026-12-20): the show's own name on top, not a generic
    // "Shows nearby" over a boxed copy of it.
    return CrowdSubpage(
      title: _eventName,
      bottomAction: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CrowdButton(
            label: l10n.actionConnect,
            variant: CrowdButtonVariant.connect,
            busy: _isConnecting,
            onTap: _connect,
          ),
          if (_isConnecting)
            Padding(
              padding: const EdgeInsets.only(top: CrowdTokens.gap),
              child: CrowdButton(
                label: l10n.actionCancel,
                fillColor: t.optionCard,
                onFillColor: t.text,
                onTap: () {
                  _connectGen++;
                  _joinAckSubscription?.cancel();
                  _stopJoinTimers();
                  final repo = _groupRepo;
                  if (repo != null) {
                    unawaited(repo.leaveHotspotNetwork());
                  }
                  if (mounted) setState(() => _isConnecting = false);
                },
              ),
            ),
        ],
      ),
      children: [
        // The host, as the guest saw them in the list (single identity block,
        // avoiding duplicate room name & member count header chrome).
        // A typed code has no host to show yet: the title already says it.
        if (widget.room != null) ...[
          ShowCard(
            name: _eventName,
            avatarSeed: widget.room?.txtData['avatar'],
            style: ShowCardStyle.expanded,
            phonesLabel: members > 0 ? l10n.homeNearbyPhones(members) : null,
            phonesLocked: needsPin,
            chevron: false,
          ),
          const SizedBox(height: CrowdTokens.s16),
        ],
        if (description != null)
          Text(description, style: CrowdTokens.body.copyWith(color: t.text)),
        if (needsPin) ...[
          if (description != null) const SizedBox(height: CrowdTokens.s24),
          _PinField(
            controller: _pinController,
            hasError: _pinError,
            onChanged: (_) {
              if (_pinError) setState(() => _pinError = false);
            },
          ),
        ],
        if (_inlineError != null) ...[
          const SizedBox(height: CrowdTokens.s16),
          Text(
            _inlineError!,
            style: CrowdTokens.body.copyWith(color: t.statusError),
          ),
        ],
        if (_flashWarning) ...[
          const SizedBox(height: CrowdTokens.s24),
          // Kept when nothing else is: it is a health warning, not a detail.
          Text(
            l10n.eventFlashWarning,
            style: CrowdTokens.tileMeta.copyWith(
              color: t.textMuted,
              height: 18 / 13,
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// PIN entry
// ---------------------------------------------------------------------------

class _PinField extends StatefulWidget {
  final TextEditingController controller;
  final bool hasError;
  final ValueChanged<String> onChanged;

  const _PinField({
    required this.controller,
    required this.hasError,
    required this.onChanged,
  });

  @override
  State<_PinField> createState() => _PinFieldState();
}

class _PinFieldState extends State<_PinField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(CrowdTokens.r8),
      borderSide: BorderSide(color: widget.hasError ? t.error : t.optionCard),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.eventPinRequired,
          style: CrowdTokens.body.copyWith(
            color: t.text,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: CrowdTokens.s8),
        Focus(
          // Intercept vertical arrow keys to prevent Flutter assertion:
          // 'VerticalCaretMovementRun.moveNext': isValid is not true.
          // Triggered by large letterSpacing on physical keyboard navigation.
          onKeyEvent: (_, event) {
            if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
                event.logicalKey == LogicalKeyboardKey.arrowDown) {
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: TextField(
            controller: widget.controller,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            obscureText: _obscure,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            textAlign: TextAlign.center,
            onChanged: widget.onChanged,
            cursorColor: t.text,
            style: CrowdTokens.tileTitle.copyWith(
              color: t.text,
              // Less tracking when obscured so the bullets cannot overflow.
              letterSpacing: _obscure ? 6 : 10,
            ),
            decoration: InputDecoration(
              hintText: '• • • •',
              hintStyle: CrowdTokens.tileTitle.copyWith(
                color: t.textMuted,
                letterSpacing: 6,
              ),
              filled: true,
              fillColor: Color.lerp(t.bg, t.surface, 0.5),
              // Reserve left padding so the digits stay centred under the
              // reveal icon.
              contentPadding: const EdgeInsets.only(
                top: CrowdTokens.s12,
                bottom: CrowdTokens.s12,
                left: CrowdTokens.minTarget,
                right: CrowdTokens.s4,
              ),
              border: border,
              enabledBorder: border,
              focusedBorder: border,
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                  size: 20,
                  color: t.textMuted,
                ),
              ),
            ),
          ),
        ),
        if (widget.hasError)
          Padding(
            padding: const EdgeInsets.only(top: CrowdTokens.s4),
            child: Text(
              l10n.eventEnterPin,
              style: CrowdTokens.tileMeta.copyWith(color: t.error),
            ),
          ),
      ],
    );
  }
}

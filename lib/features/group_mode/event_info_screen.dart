import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../l10n/app_localizations.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../core/binary_protocol.dart';
import '../../core/analytics.dart';
import '../visualizer/visualizer_screen.dart';
import '../../core/connectivity_checker.dart';
import '../../core/supabase_service.dart';
import 'discovered_room.dart';
import 'group_session.dart';
import 'recent_rooms.dart';

class EventInfoScreen extends ConsumerStatefulWidget {
  final DiscoveredRoom? room;
  final String? directCode;
  /// True when the code was obtained by scanning a QR code (not manually typed).
  final bool isQrScan;

  const EventInfoScreen({
    super.key,
    this.room,
    this.directCode,
    this.isQrScan = false,
  }) : assert(
          room != null || directCode != null,
          'Provide either room or directCode',
        );

  @override
  ConsumerState<EventInfoScreen> createState() => _EventInfoScreenState();
}

class _EventInfoScreenState extends ConsumerState<EventInfoScreen> {
  final _pinController = TextEditingController();
  bool _isConnecting = false;
  bool _pinError = false;
  bool _flashWarning = true; // default true (safe); updated from JOIN_ACK
  // True after host rejects with 0x01 on a direct-code join — shows PIN field
  // even though _isLocked is false (we don't know lock state before joining).
  bool _requiresPin = false;
  // Persistent inline error shown above the Connect button (cleared on retry).
  String? _inlineError;

  StreamSubscription? _joinAckSubscription;
  Timer? _joinTimeoutTimer;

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

  bool get _isLocked => widget.room?.isLocked ?? false;

  bool get _isOrganized =>
      widget.room?.txtData['organized'] == 'true';

  @override
  void dispose() {
    _pinController.dispose();
    _joinAckSubscription?.cancel();
    _joinTimeoutTimer?.cancel();
    super.dispose();
  }

  Future<void> _connect() async {
    if (!mounted || _isConnecting) return;

    final l10n = AppLocalizations.of(context);

    // Guard set BEFORE any await to prevent double-tap race condition.
    final needsPin = _isLocked || _requiresPin;
    if (needsPin && _pinController.text.length != 4) {
      setState(() => _pinError = true);
      unawaited(HapticFeedback.lightImpact());
      return;
    }
    setState(() { _isConnecting = true; _pinError = false; _inlineError = null; });

    final joinMethod =
        widget.room != null ? 'nearby' : (widget.isQrScan ? 'qr' : 'code');
    final joinStartedAt = DateTime.now();

    // Network check — skip for NAN peers (no WiFi needed)
    final isNanJoin = widget.room?.isNanPeer ?? false;
    if (!isNanJoin) {
      final hasNetwork = await ConnectivityChecker.hasLocalNetwork();
      if (!mounted) return;
      if (!hasNetwork) {
        setState(() {
          _isConnecting = false;
          _inlineError = l10n.eventNoNetworkBody;
        });
        unawaited(SupabaseService.sendJoinAttempt(
          eventCode: _eventCode,
          method: joinMethod,
          result: 'no_network',
        ));
        return;
      }
    }

    final pin = needsPin ? _pinController.text : null;
    unawaited(HapticFeedback.mediumImpact());
    Analytics.groupJoinAttempted(
      method: widget.room != null ? 'nearby' : 'code',
    );

    final groupController = ref.read(groupControllerProvider.notifier);
    final groupRepo = ref.read(groupRepositoryProvider);

    // Subscribe BEFORE sending the join request — a fast host (NAN message or
    // same-LAN unicast) can answer with JOIN_ACK before a subscription attached
    // after the send would be listening, and the ACK would be lost.
    // Cancel any previous subscription before creating a new one (retry path).
    await _joinAckSubscription?.cancel();
    _joinAckSubscription = groupRepo.packets.listen((packet) {
      if (packet.type == PacketType.joinAck) {
        if (!mounted) return;

        // Parse host settings from ack payload
        bool flashWarning      = true;
        int  initialPhase      = 0;
        int  holdingEffect     = 1;
        int? scheduledStartMs;
        bool allowGuestEffects = false;
        String? ackRoomId;
        try {
          final ackData = jsonDecode(utf8.decode(packet.payload)) as Map<String, dynamic>;
          // Safety: never let a network packet suppress the photosensitivity
          // warning — an attacker could send flashWarning:false via a fake joinAck.
          // flashWarning = ackData['flashWarning'] as bool? ?? true; // intentionally ignored
          ackRoomId         = ackData['roomId']             as String?;
          initialPhase      = ackData['phase']              as int?  ?? 0;
          holdingEffect     = ackData['holdingEffect']      as int?  ?? 1;
          scheduledStartMs  = ackData['scheduledStartMs']   as int?;
          allowGuestEffects = ackData['allowGuestEffects']  as bool? ?? false;
        } catch (_) {}

        // ACKs are also broadcast, so every nearby guest receives them. Ignore
        // an ACK for a different room so a guest joining room A is never pulled
        // into room B. Keep listening (don't cancel) until our own ACK arrives.
        if (ackRoomId != null) {
          final ackCode = ackRoomId.startsWith('room_')
              ? ackRoomId.substring(5)
              : ackRoomId;
          if (ackCode.toUpperCase() != _eventCode.toUpperCase()) return;
        }

        // This ACK is for us — stop listening and proceed.
        _joinAckSubscription?.cancel();
        _joinTimeoutTimer?.cancel();

        Analytics.groupJoinSuccess();
        // Report transport mode from client side: NAN when peerId is present, UDP otherwise.
        Analytics.groupNetworkMode(
          mode: packet.nanPeerId != null ? 'nan' : 'udp',
        );
        unawaited(SupabaseService.sendJoinAttempt(
          eventCode: _eventCode,
          method: joinMethod,
          result: 'success',
          latencyMs: DateTime.now().difference(joinStartedAt).inMilliseconds,
          transport: packet.nanPeerId != null ? 'nan' : 'udp',
        ));
        RecentRooms.add(_eventCode, _eventName);
        setState(() {
          _isConnecting = false;
          _flashWarning = flashWarning;
        });

        final ackSession = GroupSession(
          roomId:            widget.room?.roomId ?? 'room_$_eventCode',
          role:              VisualizerRole.client,
          eventCode:         _eventCode,
          eventName:         _eventName,
          isPublic:          widget.room?.isListable ?? true,
          isLocked:          _isLocked,
          lockPin:           pin,
          flashWarning:      flashWarning,
          holdingEffect:     holdingEffect,
          initialGuestPhase: initialPhase,
          scheduledStartMs:  scheduledStartMs,
          allowGuestEffects: allowGuestEffects,
          // Record host's source address so VisualizerScreen can filter packets.
          hostAddress:       packet.sourceAddress ?? packet.nanPeerId,
        );
        Navigator.push(
          context,
          appRoute(VisualizerScreen(role: VisualizerRole.client, session: ackSession)),
        );
      } else if (packet.type == PacketType.joinReject) {
        _joinAckSubscription?.cancel();
        _joinTimeoutTimer?.cancel();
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
        unawaited(SupabaseService.sendJoinAttempt(
          eventCode: _eventCode,
          method: joinMethod,
          result: reasonStr,
          latencyMs: DateTime.now().difference(joinStartedAt).inMilliseconds,
        ));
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
          setState(() { _pinError = true; _requiresPin = true; });
          _pinController.clear();
        }
        // All join failures surface inline (red banner above Connect); the
        // Connect button itself doubles as Retry and clears the banner.
        setState(() => _inlineError = msg);
      }
    });

    if (widget.room != null) {
      groupController.joinRoom(widget.room!, pin: pin);
    } else {
      groupController.joinByCode(
        _eventCode,
        pin: pin,
        method: widget.isQrScan ? 'qr' : 'code',
      );
    }

    _joinTimeoutTimer = Timer(const Duration(seconds: 30), () {
      _joinAckSubscription?.cancel();
      unawaited(SupabaseService.sendJoinAttempt(
        eventCode: _eventCode,
        method: joinMethod,
        result: 'timeout',
        latencyMs: DateTime.now().difference(joinStartedAt).inMilliseconds,
      ));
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
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    final members = widget.room?.txtData['members'];
    final capacity = widget.room?.txtData['capacity'];
    final description = widget.room?.txtData['description'];

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            // Header: back button only
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back_ios_new_rounded),
                  color: AppColors.textBody,
                ),
              ),
            ),

            // Main content
            Expanded(
              child: _isOrganized
                  ? _buildOrganizedContent(colorScheme, members, description)
                  : _buildLiveContent(context, colorScheme, members, capacity, description),
            ),

            // Flash warning
            if (_flashWarning)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.warning.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded,
                          size: 16, color: AppColors.warning),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.eventFlashWarning,
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.warning.withValues(alpha: 0.85),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // Inline error banner
            if (_inlineError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.error.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded,
                          size: 16, color: AppColors.error),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _inlineError!,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.error,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // Connect button
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _isConnecting ? null : _connect,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                      ),
                      child: _isConnecting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2.5,
                              ),
                            )
                          : Text(
                              l10n.actionConnect,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                  if (_isConnecting) ...[
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () {
                        _joinAckSubscription?.cancel();
                        _joinTimeoutTimer?.cancel();
                        if (mounted) setState(() => _isConnecting = false);
                      },
                      child: Text(l10n.actionCancel),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Live event layout ──────────────────────────────────────────────────────
  Widget _buildLiveContent(BuildContext context, colorScheme, String? members, String? capacity, String? description) {
    final l10n = AppLocalizations.of(context);
    final membersLabel = members != null
        ? (capacity != null ? '$members / $capacity' : members)
        : null;
    final isPrivate = widget.room != null && widget.room!.isListable == false;
    final conn = _connectionInfo(l10n);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Hero icon
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: colorScheme.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Icon(
              isPrivate ? Icons.lock_rounded : Icons.groups_rounded,
              color: colorScheme.primary,
              size: 34,
            ),
          ),
          const SizedBox(height: 14),

          // Status pills (LIVE / PRIVATE)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // LIVE only for a room actually discovered on the network. A
              // typed/scanned code is unverified until the host replies.
              if (widget.room != null)
                _statusPill(AppColors.success, AppColors.successDark,
                    l10n.commonLive,
                    dot: true),
              if (isPrivate) ...[
                const SizedBox(width: 6),
                _statusPill(AppColors.textSecondary, AppColors.textSecondary,
                    l10n.groupCardPrivate,
                    icon: Icons.lock_rounded),
              ],
            ],
          ),
          const SizedBox(height: 12),

          // Event name — the title, the host's custom name (never the code)
          Text(
            _eventName,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 8),

          // Code — shown as a subtle pill, secondary to the name
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.border),
            ),
            child: Text(
              _eventCode,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
                letterSpacing: 2.5,
              ),
            ),
          ),
          const SizedBox(height: 22),

          // Details card — surfaces all room data directly (no hidden info icon)
          Container(
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                // Connection / signal — tap for full details
                InkWell(
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(16)),
                  onTap: () => showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.white,
                    shape: const RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.vertical(top: Radius.circular(20)),
                    ),
                    builder: (_) => _ConnectionSheet(room: widget.room),
                  ),
                  child: _detailRow(
                    icon: conn.icon,
                    iconColor: colorScheme.primary,
                    label: l10n.eventDetailConnection,
                    value: conn.label,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _statusPill(conn.statusColor, conn.statusColor,
                            conn.statusLabel,
                            dot: true),
                        const SizedBox(width: 6),
                        const Icon(Icons.chevron_right_rounded,
                            size: 18, color: AppColors.textHint),
                      ],
                    ),
                  ),
                ),
                if (membersLabel != null) ...[
                  _rowDivider(),
                  _detailRow(
                    icon: Icons.people_rounded,
                    iconColor: colorScheme.primary,
                    label: l10n.eventDetailGuests,
                    value: membersLabel,
                  ),
                ],
                if (_isLocked || _requiresPin) ...[
                  _rowDivider(),
                  _detailRow(
                    icon: Icons.lock_rounded,
                    iconColor: colorScheme.primary,
                    label: l10n.eventDetailAccess,
                    value: l10n.eventPinRequired,
                  ),
                ],
              ],
            ),
          ),

          // Description
          if (description != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                description,
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                  height: 1.55,
                ),
              ),
            ),
          ],

          // PIN
          if (_isLocked || _requiresPin) ...[
            const SizedBox(height: 18),
            _PinField(
              controller: _pinController,
              hasError: _pinError,
              onChanged: (_) {
                if (_pinError) setState(() => _pinError = false);
              },
            ),
          ],
        ],
      ),
    );
  }

  // Connection descriptor used by the always-visible details card. Mirrors the
  // categories in _ConnectionSheet so the headline status is shown up front.
  ({IconData icon, String label, Color statusColor, String statusLabel})
      _connectionInfo(AppLocalizations l10n) {
    final isNan = widget.room?.isNanPeer ?? false;
    final isDirect = widget.room == null;
    if (isDirect) {
      return (
        icon: Icons.keyboard_rounded,
        label: l10n.eventConnManualCode,
        statusColor: AppColors.warning,
        statusLabel: l10n.eventConnUnknown,
      );
    }
    if (isNan) {
      return (
        icon: Icons.sensors_rounded,
        label: l10n.eventConnNearbyShort,
        statusColor: AppColors.warning,
        statusLabel: l10n.eventConnLimitedShort,
      );
    }
    return (
      icon: Icons.wifi_rounded,
      label: l10n.eventConnWifiNetwork,
      statusColor: AppColors.success,
      statusLabel: l10n.eventConnOptimal,
    );
  }

  Widget _statusPill(Color color, Color textColor, String label,
      {bool dot = false, IconData? icon}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot)
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          if (icon != null) Icon(icon, size: 9, color: textColor),
          if (dot || icon != null) const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _detailRow({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: iconColor),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label.toUpperCase(),
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: AppColors.textHint,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }

  Widget _rowDivider() => const Divider(
        height: 1,
        thickness: 1,
        indent: 14,
        endIndent: 14,
        color: AppColors.borderLight,
      );

  // ── Organized event layout ─────────────────────────────────────────────────
  Widget _buildOrganizedContent(ColorScheme colorScheme, String? members, String? description) {
    final l10n = AppLocalizations.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Column(
              children: [
                const SizedBox(height: 16),
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: colorScheme.primary.withValues(alpha: 0.3),
                      width: 1.5,
                    ),
                  ),
                  child: Icon(Icons.confirmation_number_rounded,
                      color: colorScheme.primary, size: 32),
                ),
                const SizedBox(height: 14),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    l10n.eventOrganizedBadge,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _eventName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _eventCode,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textHint,
                    letterSpacing: 2.5,
                  ),
                ),
                if (members != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.people_rounded,
                          size: 13, color: colorScheme.primary),
                      const SizedBox(width: 5),
                      Text(l10n.eventMembersListening(members),
                          style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary)),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (description != null) ...[
            Container(
              width: double.infinity,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Text(
                description,
                style: const TextStyle(
                  fontSize: 14,
                  color: AppColors.textSecondary,
                  height: 1.55,
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (_isLocked || _requiresPin) ...[
            _PinField(
              controller: _pinController,
              hasError: _pinError,
              onChanged: (_) {
                if (_pinError) setState(() => _pinError = false);
              },
            ),
            const SizedBox(height: 16),
          ],
        ],
      ),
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
    final borderColor = widget.hasError ? AppColors.error : AppColors.border;
    final focusColor =
        widget.hasError ? AppColors.error : Theme.of(context).colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.lock_rounded, size: 13, color: AppColors.textSecondary),
            const SizedBox(width: 6),
            Text(
              l10n.eventPinRequired,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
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
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              // Reduce letterSpacing when obscured so bullets don't overflow
              letterSpacing: _obscure ? 6 : 10,
              color: AppColors.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: '• • • •',
              hintStyle: const TextStyle(
                fontSize: 18,
                letterSpacing: 8,
                color: AppColors.textHint,
              ),
              filled: true,
              fillColor: Colors.white,
              // Reserve left padding so text stays centred with the suffix icon
              contentPadding: const EdgeInsets.only(
                top: 14, bottom: 14, left: 48, right: 4,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: borderColor),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: borderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: focusColor, width: 2),
              ),
              suffixIcon: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                  size: 20,
                  color: AppColors.textHint,
                ),
              ),
            ),
          ),
        ),
        if (widget.hasError)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 2),
            child: Text(
              l10n.eventEnterPin,
              style: const TextStyle(fontSize: 12, color: AppColors.error),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Connection info bottom sheet
// ---------------------------------------------------------------------------

class _ConnectionSheet extends StatelessWidget {
  final DiscoveredRoom? room;
  const _ConnectionSheet({required this.room});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isNan = room?.isNanPeer == true;
    final isDirect = room == null;

    // ── Per-type config ────────────────────────────────────────────────────
    final (
      IconData icon,
      Color color,
      String title,
      // status: (statusColor, statusLabel) — green = optimal
      Color statusColor,
      String statusLabel,
      List<(IconData, String)> current,
      // null tips = everything optimal, show "all good" banner instead
      List<(IconData, String)>? tips,
    ) = isDirect
        ? (
            Icons.keyboard_rounded,
            AppColors.textHint,
            l10n.eventConnManualCode,
            AppColors.warning,
            l10n.eventConnUnknown,
            <(IconData, String)>[
              (Icons.help_outline_rounded, l10n.eventConnTypeOnJoin),
              (Icons.auto_awesome_rounded, l10n.eventConnTriesWifi),
            ],
            <(IconData, String)>[
              (Icons.search_rounded, l10n.eventConnUseJoinScreen),
            ],
          )
        : isNan
            ? (
                Icons.sensors_rounded,
                AppColors.brand,
                l10n.eventConnNearby,
                AppColors.warning,
                l10n.eventConnLimitedCapacity,
                <(IconData, String)>[
                  (Icons.sensors_rounded, l10n.eventConnDirectDevice),
                  (Icons.straighten_rounded, l10n.eventConnRange30),
                  (Icons.groups_rounded, l10n.eventConnBestGroups30),
                ],
                <(IconData, String)>[
                  (Icons.wifi_rounded, l10n.eventConnJoinSameWifi),
                  (Icons.phone_android_rounded, l10n.eventConnKeepForeground),
                ],
              )
            : (
                Icons.wifi_rounded,
                AppColors.brand,
                l10n.eventConnWifiNetwork,
                AppColors.success,
                l10n.eventConnOptimal,
                <(IconData, String)>[
                  (Icons.wifi_rounded, l10n.eventConnSameLocalNet),
                  (Icons.groups_rounded, l10n.eventConnSupports100),
                  (Icons.speed_rounded, l10n.eventConnBestSync),
                ],
                // WiFi is optimal — no improvements needed
                null,
              );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Handle
          Center(
            child: Container(
              width: 36, height: 4,
              decoration: BoxDecoration(
                color: Colors.black12,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Header: icon + title + status pill
          Row(
            children: [
              Container(
                width: 40, height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6, height: 6,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Current status
          _sheetSection(l10n.eventConnCurrent, current, AppColors.textSecondary, AppColors.textBody),
          const SizedBox(height: 16),

          // Improve — or "all good" banner if optimal
          if (tips == null) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.success.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: AppColors.success.withValues(alpha: 0.2)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_outline_rounded,
                      size: 16, color: AppColors.successDark),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.eventConnBestType,
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.successDark.withValues(alpha: 0.9),
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else ...[
            _sheetSection(l10n.eventConnHowToImprove, tips, color, AppColors.textBody),
          ],
        ],
      ),
    );
  }

  Widget _sheetSection(String label, List<(IconData, String)> rows,
      Color iconColor, Color textColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: AppColors.textHint,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 10),
        ...rows.map((row) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(row.$1, size: 14, color: iconColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  row.$2,
                  style: TextStyle(
                    fontSize: 13,
                    color: textColor,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        )),
      ],
    );
  }
}

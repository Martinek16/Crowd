import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../core/binary_protocol.dart';
import '../../core/analytics.dart';
import '../visualizer/visualizer_screen.dart';
import '../../core/connectivity_checker.dart';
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
    if (widget.room != null) return widget.room!.name;
    return 'Room ${widget.directCode}';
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

    // Guard set BEFORE any await to prevent double-tap race condition.
    final needsPin = _isLocked || _requiresPin;
    if (needsPin && _pinController.text.length != 4) {
      setState(() => _pinError = true);
      unawaited(HapticFeedback.lightImpact());
      return;
    }
    setState(() { _isConnecting = true; _pinError = false; _inlineError = null; });

    // Network check — skip for NAN peers (no WiFi needed)
    final isNanJoin = widget.room?.isNanPeer ?? false;
    if (!isNanJoin) {
      final hasNetwork = await ConnectivityChecker.hasLocalNetwork();
      if (!mounted) return;
      if (!hasNetwork) {
        setState(() => _isConnecting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No Wi-Fi — connect to a network to join'),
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

    final groupController = ref.read(groupControllerProvider.notifier);
    final groupRepo = ref.read(groupRepositoryProvider);

    if (widget.room != null) {
      groupController.joinRoom(widget.room!, pin: pin);
    } else {
      groupController.joinByCode(
        _eventCode,
        pin: pin,
        method: widget.isQrScan ? 'qr' : 'code',
      );
    }

    // Cancel any previous subscription before creating a new one (retry path).
    await _joinAckSubscription?.cancel();
    _joinAckSubscription = groupRepo.packets.listen((packet) {
      if (packet.type == PacketType.joinAck) {
        _joinAckSubscription?.cancel();
        _joinTimeoutTimer?.cancel();
        if (!mounted) return;

        // Parse host settings from ack payload
        bool flashWarning      = true;
        int  initialPhase      = 0;
        int  holdingEffect     = 1;
        int? scheduledStartMs;
        bool allowGuestEffects = false;
        try {
          final ackData = jsonDecode(utf8.decode(packet.payload)) as Map<String, dynamic>;
          // Safety: never let a network packet suppress the photosensitivity
          // warning — an attacker could send flashWarning:false via a fake joinAck.
          // flashWarning = ackData['flashWarning'] as bool? ?? true; // intentionally ignored
          initialPhase      = ackData['phase']              as int?  ?? 0;
          holdingEffect     = ackData['holdingEffect']      as int?  ?? 1;
          scheduledStartMs  = ackData['scheduledStartMs']   as int?;
          allowGuestEffects = ackData['allowGuestEffects']  as bool? ?? false;
        } catch (_) {}

        Analytics.groupJoinSuccess();
        // Report transport mode from client side: NAN when peerId is present, UDP otherwise.
        Analytics.groupNetworkMode(
          mode: packet.nanPeerId != null ? 'nan' : 'udp',
        );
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
        Analytics.groupJoinFailed(reason: switch (reason) {
          0x01 => 'wrong_pin',
          0x02 => 'not_found',
          0x03 => 'full',
          0x04 => 'late_join',
          0x05 => 'qr_only',
          _ => 'rejected',
        });
        final (String msg, bool showRetry, bool inline) = switch (reason) {
          0x01 => ('Incorrect PIN — try again', false, false),
          0x02 => ('Group not found — check the code', true, true),
          0x03 => ('This group is full', true, true),
          0x04 => ('Show already started — late join is disabled', false, true),
          0x05 => ('QR code required — scan the code at the venue', false, true),
          _ => ('Could not join — please try again', true, false),
        };
        if (reason == 0x01) {
          // Show PIN field even on direct-code joins — we now know the room
          // is locked even though we didn't discover it via NAN/mDNS.
          setState(() { _pinError = true; _requiresPin = true; });
          _pinController.clear();
        }
        if (inline) {
          setState(() => _inlineError = msg);
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              action: showRetry
                  ? SnackBarAction(label: 'Retry', onPressed: _connect)
                  : null,
            ),
          );
        }
      }
    });

    _joinTimeoutTimer = Timer(const Duration(seconds: 30), () {
      _joinAckSubscription?.cancel();
      if (!mounted) return;
      setState(() => _isConnecting = false);
      final timeoutMsg = isNanJoin
          ? 'Host not responding — move closer to the host\'s device'
          : 'Host not responding — make sure you\'re on the same Wi-Fi as the host';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(timeoutMsg),
          action: SnackBarAction(label: 'Retry', onPressed: _connect),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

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
                          'This show may include flashing lights. Not suitable for photosensitive epilepsy.',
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
                          : const Text(
                              'Connect',
                              style: TextStyle(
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
                      child: const Text('Cancel'),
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
    final membersLabel = members != null
        ? (capacity != null ? '$members/$capacity' : members)
        : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: icon left, info right
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Icon
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: colorScheme.primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(
                  Icons.groups_rounded,
                  color: colorScheme.primary,
                  size: 30,
                ),
              ),
              const SizedBox(width: 14),
              // Info column
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Name row + right column (LIVE + i icon)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            _eventName,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textPrimary,
                              height: 1.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // LIVE badge only
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.success
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 5,
                                height: 5,
                                decoration: const BoxDecoration(
                                  color: AppColors.success,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Text(
                                'LIVE',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                  color: AppColors.successDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    // Code + members + i icon
                    Row(
                      children: [
                        Text(
                          _eventCode,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textHint,
                            letterSpacing: 2.5,
                          ),
                        ),
                        if (membersLabel != null) ...[
                          const SizedBox(width: 10),
                          const Text('·',
                              style: TextStyle(color: AppColors.textHint)),
                          const SizedBox(width: 10),
                          Icon(Icons.people_rounded,
                              size: 12, color: colorScheme.primary),
                          const SizedBox(width: 4),
                          Text(
                            membersLabel,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: GestureDetector(
                            onTap: () => showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.white,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(20)),
                              ),
                              builder: (_) =>
                                  _ConnectionSheet(room: widget.room),
                            ),
                            child: Icon(
                              Icons.info_rounded,
                              size: 18,
                              color: colorScheme.primary.withValues(alpha: 0.5),
                            ),
                          ),
                        ),
                      ],
                    ),
                    // PIN required
                    if (_isLocked || _requiresPin) ...[
                      const SizedBox(height: 5),
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.lock_rounded,
                              size: 11, color: AppColors.textHint),
                          SizedBox(width: 4),
                          Text(
                            'PIN required',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textHint,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),

          // Description
          if (description != null) ...[
            const SizedBox(height: 20),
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
            const SizedBox(height: 20),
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

  // ── Organized event layout ─────────────────────────────────────────────────
  Widget _buildOrganizedContent(ColorScheme colorScheme, String? members, String? description) {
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
                    'ORGANIZED EVENT',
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
                      Text('$members listening',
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
    final borderColor = widget.hasError ? AppColors.error : AppColors.border;
    final focusColor =
        widget.hasError ? AppColors.error : Theme.of(context).colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.lock_rounded, size: 13, color: AppColors.textSecondary),
            SizedBox(width: 6),
            Text(
              'PIN required',
              style: TextStyle(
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
          const Padding(
            padding: EdgeInsets.only(top: 6, left: 2),
            child: Text(
              'Enter the 4-digit PIN',
              style: TextStyle(fontSize: 12, color: AppColors.error),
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
            'Manual code',
            AppColors.warning,
            'Unknown',
            <(IconData, String)>[
              (Icons.help_outline_rounded, 'Connection type determined on join'),
              (Icons.auto_awesome_rounded, 'App tries Wi-Fi first, then nearby'),
            ],
            <(IconData, String)>[
              (Icons.search_rounded, 'Use the Join screen to auto-discover the room for a smoother connection'),
            ],
          )
        : isNan
            ? (
                Icons.sensors_rounded,
                AppColors.brand,
                'Nearby (Wi-Fi Aware)',
                AppColors.warning,
                'Limited capacity',
                <(IconData, String)>[
                  (Icons.sensors_rounded, 'Direct device-to-device · no router needed'),
                  (Icons.straighten_rounded, 'Range up to ~30 m · same as Wi-Fi'),
                  (Icons.groups_rounded, 'Best for groups up to ~30 devices'),
                ],
                <(IconData, String)>[
                  (Icons.wifi_rounded, 'Join the same Wi-Fi network for up to ~100 guests'),
                  (Icons.phone_android_rounded, 'Keep app in foreground during the show'),
                ],
              )
            : (
                Icons.wifi_rounded,
                AppColors.brand,
                'Wi-Fi network',
                AppColors.success,
                'Optimal',
                <(IconData, String)>[
                  (Icons.wifi_rounded, 'Same local network as the host'),
                  (Icons.groups_rounded, 'Supports up to ~100 guests'),
                  (Icons.speed_rounded, 'Best sync quality and range'),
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
          _sheetSection('Current', current, AppColors.textSecondary, AppColors.textBody),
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
                      'You\'re on the best connection type. Keep the app in the foreground during the show.',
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
            _sheetSection('How to improve', tips, color, AppColors.textBody),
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

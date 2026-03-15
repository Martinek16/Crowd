import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/models.dart';
import '../../core/binary_protocol.dart';
import '../../core/analytics.dart';
import '../../common/color_palettes.dart';
import '../settings/settings_screen.dart';
import '../visualizer/visualizer_screen.dart';
import '../../core/connectivity_checker.dart';
import 'discovered_room.dart';
import 'group_session.dart';
import 'recent_rooms.dart';

class EventInfoScreen extends ConsumerStatefulWidget {
  final DiscoveredRoom? room;
  final String? directCode;

  const EventInfoScreen({super.key, this.room, this.directCode})
      : assert(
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

  @override
  void dispose() {
    _pinController.dispose();
    _joinAckSubscription?.cancel();
    _joinTimeoutTimer?.cancel();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_isConnecting) return;

    if (_isLocked && _pinController.text.length != 4) {
      setState(() => _pinError = true);
      unawaited(HapticFeedback.lightImpact());
      return;
    }

    // Network check — skip for NAN peers (no WiFi needed)
    final isNanJoin = widget.room?.isNanPeer ?? false;
    if (!isNanJoin) {
      final hasNetwork = await ConnectivityChecker.hasLocalNetwork();
      if (!mounted) return;
      if (!hasNetwork) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No Wi-Fi — connect to a network to join'),
          ),
        );
        return;
      }
    }

    final pin = _isLocked ? _pinController.text : null;
    setState(() {
      _isConnecting = true;
      _pinError = false;
    });
    unawaited(HapticFeedback.mediumImpact());
    Analytics.groupJoinAttempted(
      method: widget.room != null ? 'nearby' : 'code',
    );

    final groupController = ref.read(groupControllerProvider.notifier);
    final groupRepo = ref.read(groupRepositoryProvider);

    if (widget.room != null) {
      groupController.joinRoom(widget.room!, pin: pin);
    } else {
      groupController.joinByCode(_eventCode, pin: pin);
    }

    _joinAckSubscription = groupRepo.packets.listen((packet) {
      if (packet.type == PacketType.joinAck) {
        _joinAckSubscription?.cancel();
        _joinTimeoutTimer?.cancel();
        if (!mounted) return;

        // Parse host settings from ack payload
        bool flashWarning = true;
        int initialPhase   = 0;
        int holdingEffect  = 1;
        try {
          final ackData = jsonDecode(utf8.decode(packet.payload)) as Map<String, dynamic>;
          flashWarning   = ackData['flashWarning']  as bool? ?? true;
          initialPhase   = ackData['phase']         as int?  ?? 0;
          holdingEffect  = ackData['holdingEffect'] as int?  ?? 1;
        } catch (_) {}

        Analytics.groupJoinSuccess();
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
          _ => 'rejected',
        });
        final (String msg, bool showRetry) = switch (reason) {
          0x01 => ('Incorrect PIN — try again', false),
          0x02 => ('Group not found — check the code', true),
          0x03 => ('Group is full', true),
          0x04 => ('Show already started — late join is disabled', false),
          _ => ('Could not join — please try again', true),
        };
        if (reason == 0x01) {
          setState(() => _pinError = true);
          _pinController.clear();
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(msg),
            action: showRetry
                ? SnackBarAction(label: 'Retry', onPressed: _connect)
                : null,
          ),
        );
      }
    });

    _joinTimeoutTimer = Timer(const Duration(seconds: 5), () {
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
    final settings = ref.watch(appStateProvider).settings;

    final members = widget.room?.txtData['members'];
    final description = widget.room?.txtData['description'];

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                    color: AppColors.textBody,
                  ),
                  const Expanded(
                    child: Text(
                      'Event',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textBody,
                      ),
                    ),
                  ),
                  const SizedBox(width: 40),
                ],
              ),
            ),

            // Scrollable content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(height: 24),

                    // Icon
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: colorScheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(
                        Icons.spatial_audio_off_rounded,
                        color: colorScheme.primary,
                        size: 30,
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Event name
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

                    // Event code — prominent under title
                    Text(
                      _eventCode,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textHint,
                        letterSpacing: 2.5,
                      ),
                    ),

                    // Member count (no capacity/spots)
                    if (members != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.people_rounded,
                              size: 13, color: colorScheme.primary),
                          const SizedBox(width: 5),
                          Text(
                            '$members listening',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ],

                    // Description
                    if (description != null) ...[
                      const SizedBox(height: 20),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Text(
                          description,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.textSecondary,
                            height: 1.55,
                          ),
                        ),
                      ),
                    ],

                    // PIN field for locked rooms
                    if (_isLocked) ...[
                      const SizedBox(height: 24),
                      _PinField(
                        controller: _pinController,
                        hasError: _pinError,
                        onChanged: (_) {
                          if (_pinError) setState(() => _pinError = false);
                        },
                      ),
                    ],

                    // Your settings — always shown
                    const SizedBox(height: 28),
                    _SettingsCard(settings: settings),

                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),

            // Flash warning — shown by default (safe), hidden if host disabled it
            if (_flashWarning) Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        size: 16, color: Colors.orange.shade700),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'This show may include flashing lights. Not suitable for photosensitive epilepsy.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.orange.shade800,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Connect button + cancel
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
}

// ---------------------------------------------------------------------------
// Settings card — always shown, with per-effect description
// ---------------------------------------------------------------------------

class _SettingsCard extends ConsumerWidget {
  final VisualizerSettings settings;

  const _SettingsCard({required this.settings});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;

    final (IconData effectIcon, String effectName, String effectDesc) =
        switch (settings.style) {
      EffectStyle.basic => (
          Icons.auto_awesome_rounded,
          'Basic',
          'Screen color syncs to the beat',
        ),
      EffectStyle.pulse => (
          Icons.radio_button_on_rounded,
          'Pulse',
          'Color waves ripple from the center',
        ),
      EffectStyle.flow => (
          Icons.equalizer_rounded,
          'Flow',
          'Frequency bands flow across the screen',
        ),
      EffectStyle.flash => (
          Icons.flash_on_rounded,
          'Flash',
          'Camera torch fires with every beat',
        ),
    };

    final List<Color> paletteColors;
    if (settings.palette == ColorPalette.custom) {
      paletteColors = [
        settings.customColor1 ?? const Color(0xFFFFFFFF),
        settings.customColor2 ?? const Color(0xFFFFFFFF),
      ];
    } else {
      paletteColors = ColorPalettes.all[settings.palette.index].colors;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'YOUR SETTINGS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.4,
                color: AppColors.textHint,
              ),
            ),
            GestureDetector(
              onTap: () => Navigator.push(
                context,
                appRoute(const SettingsScreen(returnToVisualizer: true)),
              ),
              child: Text(
                'Change',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colorScheme.primary,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Icon(effectIcon, size: 18, color: colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          effectName,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          effectDesc,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Row(
                    children: paletteColors.take(5).map((c) => Container(
                          margin: const EdgeInsets.only(left: 3),
                          width: 13,
                          height: 13,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border:
                                Border.all(color: Colors.black12, width: 0.5),
                          ),
                        )).toList(),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// PIN entry
// ---------------------------------------------------------------------------

class _PinField extends StatelessWidget {
  final TextEditingController controller;
  final bool hasError;
  final ValueChanged<String> onChanged;

  const _PinField({
    required this.controller,
    required this.hasError,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final borderColor = hasError ? AppColors.error : AppColors.border;
    final focusColor =
        hasError ? AppColors.error : Theme.of(context).colorScheme.primary;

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
        TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          textAlign: TextAlign.center,
          onChanged: onChanged,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: 10,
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
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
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
          ),
        ),
        if (hasError)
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

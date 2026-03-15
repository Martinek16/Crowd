import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:share_plus/share_plus.dart';
import '../../app/di.dart';
import '../../common/app_router.dart';
import '../visualizer/visualizer_screen.dart';
import '../group_mode/group_session.dart';

enum _ConnectionTier { wifi, nan, offline }

class GroupSettingsScreen extends ConsumerStatefulWidget {
  final bool returnToVisualizer;
  final bool returnToSettings;
  /// Event code for this session. Provided by SettingsScreen on first open;
  /// null when opened from VisualizerMenuModal (reuses last known code).
  final String? eventCode;

  /// Pending session config written here before navigating to VisualizerScreen,
  /// cleared in main() on cold start.
  static GroupSession? pendingSession;

  const GroupSettingsScreen({
    super.key,
    this.returnToVisualizer = false,
    this.returnToSettings = false,
    this.eventCode,
  });

  @override
  ConsumerState<GroupSettingsScreen> createState() => _GroupSettingsScreenState();
}

class _GroupSettingsScreenState extends ConsumerState<GroupSettingsScreen>
    with WidgetsBindingObserver {
  late TextEditingController _eventNameController;
  late TextEditingController _pinController;
  final FocusNode _nameFocusNode = FocusNode();
  final FocusNode _pinFocusNode = FocusNode();
  String _savedEventName = '';
  String _savedPin = '';
  late String _eventCode;
  bool _isLocked = false;
  bool _pinError = false;
  bool _isPublic = true;
  bool _allowGuestEffects = false;
  bool _advancedExpanded = false;
  _ConnectionTier _connectionTier = _ConnectionTier.wifi;
  bool _connectionLoading = true;
  int? _maxGuests; // null = unlimited

  // Event icon color — starts teal, cycles on tap.
  Color _eventColor = const Color(0xFF1FA2AD);
  static const List<Color> _eventColors = [
    Color(0xFF1FA2AD), // teal (brand)
    Color(0xFF6C5CE7), // purple
    Color(0xFFE84393), // pink
    Color(0xFF2EAD6E), // green
    Color(0xFFE07B2A), // orange
    Color(0xFF3B82F6), // blue
    Color(0xFF8B5CF6), // violet
    Color(0xFFD94040), // red
  ];

  // Instance-only — no persistence across opens.
  bool _isNameEdited = false;
  bool _isPinEdited = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    // Always fresh — no persistence across opens.
    final code = widget.eventCode ?? _generateFallbackCode();
    _eventCode = code;
    _eventNameController = TextEditingController(text: _generateEventName());
    _pinController = TextEditingController();

    _analyzeConnection();

    _nameFocusNode.addListener(() {
      if (_nameFocusNode.hasFocus) {
        _savedEventName = _eventNameController.text;
        _eventNameController.clear();
      } else {
        if (_eventNameController.text.isEmpty) {
          _eventNameController.text = _savedEventName;
        }
      }
    });

    _pinFocusNode.addListener(() {
      if (_pinFocusNode.hasFocus) {
        _savedPin = _pinController.text;
        _pinController.clear();
      } else {
        if (_pinController.text.isEmpty) {
          _pinController.text = _savedPin;
        }
      }
    });

  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-check connection tier when user returns to the app
    if (state == AppLifecycleState.resumed) {
      _checkAndSetTier();
    }
  }

  /// Emergency fallback — should never be reached in normal flow since
  /// SettingsScreen always provides the event code.
  String _generateFallbackCode() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random();
    return String.fromCharCodes(
      Iterable.generate(6, (_) => chars.codeUnitAt(random.nextInt(chars.length))),
    );
  }

  String _generateEventName() {
    final now = DateTime.now();
    final hour = now.hour;
    final random = Random();

    const days = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    final day = days[now.weekday - 1];

    // Universal modifiers — suitable for any event type (corporate, school, family, party, etc.)
    // Describe light/atmosphere quality, no party/nightlife connotations.
    const nightMods = ['Bright', 'Vivid', 'Clear', 'Warm', 'Open', 'Live', 'Pure', 'Fresh'];
    const dayMods   = ['Bright', 'Vivid', 'Clear', 'Warm', 'Open', 'Live', 'Pure', 'Fresh'];

    if (hour >= 20 || hour < 4) {
      final mod = nightMods[random.nextInt(nightMods.length)];
      return '$mod $day Night';        // e.g. "Late Friday Night"
    } else if (hour >= 16) {
      final mod = dayMods[random.nextInt(dayMods.length)];
      return '$mod $day Evening';      // e.g. "Big Saturday Evening"
    } else if (hour >= 12) {
      final mod = dayMods[random.nextInt(dayMods.length)];
      return '$mod $day Afternoon';    // e.g. "Good Friday Afternoon"
    } else {
      final mod = dayMods[random.nextInt(dayMods.length)];
      return '$mod $day Morning';      // e.g. "Live Monday Morning"
    }
  }

  /// Generates a random 4-digit PIN, avoiding trivially simple combinations.
  String _generatePin() {
    const trivial = {
      '0000', '1111', '2222', '3333', '4444', '5555', '6666', '7777', '8888', '9999',
      '1234', '2345', '3456', '4567', '5678', '6789', '0123',
      '9876', '8765', '7654', '6543', '5432', '4321', '3210',
    };
    final random = Random();
    String pin;
    do {
      pin = List.generate(4, (_) => random.nextInt(10)).join();
    } while (trivial.contains(pin));
    return pin;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _eventNameController.dispose();
    _pinController.dispose();
    _nameFocusNode.dispose();
    _pinFocusNode.dispose();
    super.dispose();
  }

  /// Checks connection state once on open — no prompts, no dialogs.
  Future<void> _analyzeConnection() => _checkAndSetTier();

  /// Checks current network state and updates the badge tier.
  Future<void> _checkAndSetTier() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final hasNetwork = interfaces.any(
        (i) => i.addresses.any((a) => !a.isLoopback),
      );
      if (!mounted) return;
      setState(() {
        _connectionTier = hasNetwork
            ? _ConnectionTier.wifi
            : Platform.isAndroid
                ? _ConnectionTier.nan
                : _ConnectionTier.offline;
        _connectionLoading = false;
        // Clamp max guests to the allowed range
        if (_connectionTier != _ConnectionTier.offline) {
          _maxGuests = (_maxGuests ?? _maxGuestsLimit).clamp(_minGuests, _maxGuestsLimit);
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _connectionLoading = false);
    }
  }

  static const int _minGuests = 2;
  static const int _maxGuestsLimit = 30;

  void _stepMaxGuests(int dir) {
    if (_connectionTier == _ConnectionTier.offline) return;
    HapticFeedback.selectionClick();
    final cur = _maxGuests ?? _maxGuestsLimit;
    final next = (cur + dir).clamp(_minGuests, _maxGuestsLimit);
    setState(() => _maxGuests = next);
  }

  void _showConnectionInfo() {
    IconData icon;
    Color iconColor;
    String title;
    String capacity;
    String body;
    bool canRetry;

    switch (_connectionTier) {
      case _ConnectionTier.wifi:
        icon = Icons.wifi_rounded;
        iconColor = const Color(0xFF2EAD6E);
        title = 'Wi-Fi';
        capacity = 'Up to 30 people';
        body = 'Connected to Wi-Fi. Guests can join with or without the same network.';
        canRetry = false;
      case _ConnectionTier.nan:
        icon = Icons.wifi_tethering_rounded;
        iconColor = const Color(0xFFE07B2A);
        title = 'No router — offline sync';
        capacity = 'Up to 30 people';
        body =
            'No Wi-Fi found — works without a router.\n\n'
            '• Android phones sync directly within ~10 m.\n'
            '• iPhones connect via Bluetooth automatically.\n\n'
            'Connect to Wi-Fi for more guests.';
        canRetry = true;
      case _ConnectionTier.offline:
        icon = Icons.wifi_off_rounded;
        iconColor = const Color(0xFFD94040);
        title = 'No network';
        capacity = 'Solo only';
        body = 'Connect to Wi-Fi to host with guests.';
        canRetry = true;
    }

    final bottomPadding = MediaQuery.of(context).padding.bottom;

    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFF7F4EE),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(24, 12, 24, 24 + bottomPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Handle bar
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black12,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // Icon + title + capacity
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(icon, size: 22, color: iconColor),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF25282E),
                      ),
                    ),
                    Text(
                      capacity,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: iconColor,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              body,
              style: const TextStyle(
                fontSize: 14,
                color: Color(0xFF5E6B73),
                height: 1.55,
              ),
            ),
            const SizedBox(height: 24),
            if (canRetry) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    setState(() => _connectionLoading = true);
                    _analyzeConnection();
                  },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 50),
                  ),
                  child: const Text('Try Again'),
                ),
              ),
              const SizedBox(height: 8),
            ],
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                child: const Text('Got it'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConnectionCapacity() {
    if (_connectionLoading) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Capacity',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: Color(0xFF5E6B73),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.black12),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            child: const Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 12),
                Text(
                  'Connecting to best network…',
                  style: TextStyle(
                    fontSize: 14,
                    color: Color(0xFF5E6B73),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    IconData icon;
    Color iconColor;
    String label;
    String capacity;

    switch (_connectionTier) {
      case _ConnectionTier.wifi:
        icon = Icons.wifi_rounded;
        iconColor = const Color(0xFF2EAD6E);
        label = 'Wi-Fi connected';
        capacity = 'Up to 30 people';
      case _ConnectionTier.nan:
        icon = Icons.wifi_tethering_rounded;
        iconColor = const Color(0xFFE07B2A);
        label = 'No router — offline sync';
        capacity = 'Up to 30 people';
      case _ConnectionTier.offline:
        icon = Icons.wifi_off_rounded;
        iconColor = const Color(0xFFD94040);
        label = 'No network detected';
        capacity = 'Solo only';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Capacity',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
            color: Color(0xFF5E6B73),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.black12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Connection info row
              GestureDetector(
                onTap: _showConnectionInfo,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Icon(icon, size: 18, color: iconColor),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              capacity,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF121717),
                              ),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              label,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF5E6B73),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.info_outline_rounded, size: 16, color: Color(0xFF5E6B73)),
                    ],
                  ),
                ),
              ),
              // Max guests stepper (hidden when offline)
              if (_connectionTier != _ConnectionTier.offline) ...[
                const Divider(height: 1, color: Colors.black12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      const Icon(Icons.people_outline_rounded, size: 18, color: Color(0xFF1FA2AD)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Builder(builder: (ctx) {
                          final groupState = ref.watch(groupControllerProvider);
                          final isHosting = groupState.hostingStartedAt != null;
                          final guests = groupState.memberCount > 0
                              ? groupState.memberCount - 1
                              : 0;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Max guests',
                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF121717)),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                isHosting && guests > 0 ? '$guests connected' : 'Limit how many can join',
                                style: const TextStyle(fontSize: 12, color: Color(0xFF5E6B73)),
                              ),
                            ],
                          );
                        }),
                      ),
                      // − value + stepper
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GestureDetector(
                            onTap: () => _stepMaxGuests(-1),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0F4F6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.remove_rounded, size: 14, color: Color(0xFF52646B)),
                            ),
                          ),
                          SizedBox(
                            width: 36,
                            child: Text(
                              '${_maxGuests ?? _maxGuestsLimit}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF121717),
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => _stepMaxGuests(1),
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: const Color(0xFFF0F4F6),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.add_rounded, size: 14, color: Color(0xFF52646B)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSecuritySection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Security',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.4,
            color: Color(0xFF5E6B73),
          ),
        ),
        const SizedBox(height: 10),
        _buildSecurityCard(context),
      ],
    );
  }

  Widget _buildSecurityCard(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.black12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Visibility / Private toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  !_isPublic ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                  size: 18,
                  color: const Color(0xFF1FA2AD),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Private event',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF121717)),
                      ),
                      Text(
                        !_isPublic
                            ? 'Join only via QR code or manual code entry'
                            : 'Visible to everyone nearby without a code',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF8A9BA5)),
                      ),
                    ],
                  ),
                ),
                Transform.scale(
                  scale: 0.80,
                  alignment: Alignment.centerRight,
                  child: Switch.adaptive(
                    value: !_isPublic,
                    activeTrackColor: Theme.of(context).colorScheme.primary,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() => _isPublic = !v);
                    },
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Colors.black12),
          // Lock with PIN toggle
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(
                  _isLocked ? Icons.lock_rounded : Icons.lock_open_rounded,
                  size: 18,
                  color: const Color(0xFF1FA2AD),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Lock with PIN',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF121717)),
                      ),
                      Text(
                        _isLocked ? 'Guests need a 4-digit PIN' : 'Anyone with the code can join',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF8A9BA5)),
                      ),
                    ],
                  ),
                ),
                Transform.scale(
                  scale: 0.80,
                  alignment: Alignment.centerRight,
                  child: Switch.adaptive(
                    value: _isLocked,
                    activeTrackColor: Theme.of(context).colorScheme.primary,
                    onChanged: (v) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _isLocked = v;
                        _pinError = false;
                        if (v) {
                          if (_pinController.text.isEmpty) {
                            _pinController.text = _generatePin();
                            _isPinEdited = false;
                          }
                        } else {
                          _pinController.clear();
                        }
                      });
                    },
                  ),
                ),
              ],
            ),
          ),

          // Animated PIN field
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            child: _isLocked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Divider(height: 1, color: Colors.black12),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                        child: TextField(
                          controller: _pinController,
                          focusNode: _pinFocusNode,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(4),
                          ],
                          textAlign: TextAlign.center,
                          autofocus: !_isPinEdited,
                          onChanged: (v) {
                            setState(() {
                              if (_pinError) _pinError = false;
                              _isPinEdited = true;
                            });
                          },
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: _isPinEdited ? FontWeight.w500 : FontWeight.w400,
                            letterSpacing: 8,
                            color: _pinError
                                ? const Color(0xFFD94040)
                                : (_isPinEdited
                                    ? const Color(0xFF121717)
                                    : const Color(0xFF9EADB5)),
                          ),
                          decoration: InputDecoration(
                            hintText: '• • • •',
                            hintStyle: const TextStyle(
                              fontSize: 14,
                              letterSpacing: 6,
                              color: Color(0xFFCED4DA),
                            ),
                            filled: true,
                            fillColor: const Color(0xFFF7F9FA),
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            errorText: _pinError ? 'Enter a 4-digit PIN' : null,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: _pinError ? const Color(0xFFD94040) : Colors.black12,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: _pinError ? const Color(0xFFD94040) : Colors.black12,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(
                                color: _pinError
                                    ? const Color(0xFFD94040)
                                    : Theme.of(context).colorScheme.primary,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildAdvancedSection(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // Collapsible header
        GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            setState(() => _advancedExpanded = !_advancedExpanded);
          },
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Text(
                  'Advanced',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.3,
                    color: Color(0xFFB0BEC5),
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _advancedExpanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 16,
                    color: Color(0xFFB0BEC5),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Expandable content
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeInOut,
          child: _advancedExpanded
              ? Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── SETTINGS ─────────────────────────────
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.black12),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildAdvancedToggle(
                              context,
                              icon: Icons.tune_rounded,
                              title: 'Guests can change effects',
                              subtitle: 'Each phone picks their own style and colours',
                              value: _allowGuestEffects,
                              onChanged: (v) =>
                                  setState(() => _allowGuestEffects = v),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }

  Widget _buildAdvancedToggle(
    BuildContext context, {
    required IconData icon,
    Color? iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: iconColor ?? const Color(0xFFB0BEC5)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF121717),
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF8A9BA5),
                  ),
                ),
              ],
            ),
          ),
          Transform.scale(
            scale: 0.80,
            alignment: Alignment.centerRight,
            child: Switch.adaptive(
              value: value,
              activeTrackColor: Theme.of(context).colorScheme.primary,
              onChanged: (v) {
                HapticFeedback.selectionClick();
                onChanged(v);
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _showQrDialog() async {
    final url = 'https://crowdapp.live/join/$_eventCode';
    final subject = _eventNameController.text.trim().isEmpty
        ? 'Crowd light show'
        : _eventNameController.text.trim();

    // Boost brightness for easy scanning
    try { await ScreenBrightness().setApplicationScreenBrightness(1.0); } catch (_) {}
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: const Color(0xFFF7F4EE),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final bottomPadding = MediaQuery.of(ctx).padding.bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Handle bar
              Container(
                margin: const EdgeInsets.only(top: 12),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
              // Header row
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 16, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Invite friends',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF121717),
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Scan to join · tap to share',
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xFF8A9BA5),
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded),
                      iconSize: 20,
                      color: const Color(0xFF9EADB5),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              // QR code — larger, centered
              GestureDetector(
                onTap: () {
                  Navigator.pop(ctx);
                  SharePlus.instance.share(ShareParams(
                    text: 'Join my Crowd light show!\n$url',
                    subject: subject,
                  ));
                },
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.07),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: SizedBox(
                    width: 300,
                    height: 300,
                    child: PrettyQrView.data(
                      data: url,
                      errorCorrectLevel: QrErrorCorrectLevel.H,
                      decoration: const PrettyQrDecoration(
                        shape: PrettyQrSmoothSymbol(
                          color: Color(0xFF1FA2AD),
                          roundFactor: 0.5,
                        ),
                        image: PrettyQrDecorationImage(
                          image: AssetImage(
                            'assets/icons/transparent/android_launcher_round_96x96.png',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Event code — tap to copy
              GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  Clipboard.setData(ClipboardData(text: _eventCode));
                },
                child: Text(
                  _eventCode,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 2.5,
                    color: Color(0xFF8A9BA5),
                  ),
                ),
              ),
              const SizedBox(height: 28),
            ],
          ),
        );
      },
    );

    // Restore brightness after sheet dismissed
    try { await ScreenBrightness().resetApplicationScreenBrightness(); } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: const Color(0xFFF7F4EE),
      body: Stack(
        children: [
          // Content Area
          SafeArea(
            bottom: false, // Handle bottom padding manually for the button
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
                        color: const Color(0xFF25282E),
                      ),
                      const Expanded(
                        child: Text(
                          'Group Setup',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF25282E),
                          ),
                        ),
                      ),
                      const SizedBox(width: 40),
                    ],
                  ),
                ),
                
                // Content
                Expanded(
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 160),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Event name input
                        const Text(
                          'Event name',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: Color(0xFF5E6B73),
                          ),
                        ),
                        const SizedBox(height: 4),
                        IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // Event icon — tap to cycle color
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  final colors = _eventColors;
                                  final next = (colors.indexOf(_eventColor) + 1) % colors.length;
                                  setState(() {
                                    _eventColor = colors[next];
                                  });
                                },
                                child: Container(
                                  width: 52,
                                  decoration: BoxDecoration(
                                    color: _eventColor.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: Colors.black12),
                                  ),
                                  padding: const EdgeInsets.all(9),
                                  child: ColorFiltered(
                                    colorFilter: ColorFilter.mode(
                                      _eventColor,
                                      BlendMode.srcIn,
                                    ),
                                    child: Image.asset(
                                      'assets/icons/transparent/android_launcher_round_96x96.png',
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: TextField(
                                  controller: _eventNameController,
                                  focusNode: _nameFocusNode,
                                  onChanged: (v) {
                                    if (!_isNameEdited) setState(() => _isNameEdited = true);
                                  },
                                  decoration: InputDecoration(
                                    hintText: 'e.g. Late Friday Night',
                                    hintStyle: const TextStyle(
                                      color: Colors.black26,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w400,
                                    ),
                                    filled: true,
                                    fillColor: Colors.white,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide.none,
                                    ),
                                    enabledBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: const BorderSide(color: Colors.black12),
                                    ),
                                    focusedBorder: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(14),
                                      borderSide: BorderSide(
                                        color: Theme.of(context).colorScheme.primary,
                                        width: 1.5,
                                      ),
                                    ),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 13,
                                    ),
                                  ),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: _isNameEdited ? FontWeight.w500 : FontWeight.w400,
                                    color: _isNameEdited
                                        ? const Color(0xFF121717)
                                        : const Color(0xFF9EADB5),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Capacity (includes max guests stepper)
                        _buildConnectionCapacity(),
                        const SizedBox(height: 20),

                        // Security (lock + visibility)
                        _buildSecuritySection(context),
                        const SizedBox(height: 20),

                        // Invite section
                        const Text(
                          'Invite',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: Color(0xFF5E6B73),
                          ),
                        ),
                        const SizedBox(height: 10),
                        GestureDetector(
                          onTap: _showQrDialog,
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.black12),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            child: const Row(
                              children: [
                                Icon(Icons.qr_code_rounded, size: 18, color: Color(0xFF1FA2AD)),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text('Show QR code', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF121717))),
                                      SizedBox(height: 1),
                                      Text('Tap to open — scan to join instantly', style: TextStyle(fontSize: 12, color: Color(0xFF8A9BA5))),
                                    ],
                                  ),
                                ),
                                Icon(Icons.chevron_right_rounded, size: 18, color: Color(0xFFB0BEC5)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        _buildAdvancedSection(context),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),


          // Fixed Bottom Button
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: Theme.of(context)
                    .scaffoldBackgroundColor
                    .withValues(alpha: 0.95),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, -5),
                  ),
                ],
                border: const Border(
                  top: BorderSide(color: Colors.black12),
                ),
              ),
              child: Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomPadding),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () async {
                      if (widget.returnToVisualizer) {
                        Navigator.pop(context);
                      } else if (widget.returnToSettings) {
                        // Validate PIN when locked
                        if (_isLocked && _pinController.text.length != 4) {
                          setState(() => _pinError = true);
                          unawaited(HapticFeedback.lightImpact());
                          return;
                        }
                        final session = GroupSession(
                          roomId: 'room_$_eventCode',
                          role: VisualizerRole.host,
                          eventCode: _eventCode,
                          eventName: _eventNameController.text.isEmpty
                              ? 'Party $_eventCode'
                              : _eventNameController.text,
                          isPublic: _isPublic,
                          isLocked: _isLocked,
                          lockPin: _isLocked ? _pinController.text : null,
                          maxGuests: _maxGuests,
                          allowGuestEffects: _allowGuestEffects,
                        );
                        GroupSettingsScreen.pendingSession = session;
                        // Restart hosting with updated session config
                        final nav = Navigator.of(context);
                        await ref.read(groupControllerProvider.notifier).startHosting(session);
                        nav.pop();
                      } else {
                        final navigator = Navigator.of(context);

                        // Validate PIN when locked
                        if (_isLocked && _pinController.text.length != 4) {
                          setState(() => _pinError = true);
                          unawaited(HapticFeedback.lightImpact());
                          return;
                        }

                        // Create session
                        final session = GroupSession(
                          roomId: 'room_$_eventCode',
                          role: VisualizerRole.host,
                          eventCode: _eventCode,
                          eventName: _eventNameController.text.isEmpty
                              ? 'Party $_eventCode'
                              : _eventNameController.text,
                          isPublic: _isPublic,
                          isLocked: _isLocked,
                          lockPin: _isLocked ? _pinController.text : null,
                          maxGuests: _maxGuests,
                          allowGuestEffects: _allowGuestEffects,
                        );

                        // Start hosting via controller
                        await ref.read(groupControllerProvider.notifier).startHosting(session);

                        // Navigate to visualizer screen as host
                        unawaited(navigator.push(
                          appRoute(VisualizerScreen(role: VisualizerRole.host, session: session)),
                        ));
                      }
                    },
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 54),
                    ),
                    child: Text(
                      widget.returnToVisualizer
                          ? 'Apply'
                          : widget.returnToSettings
                              ? 'Done'
                              : 'Start Light Show',
                    ),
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

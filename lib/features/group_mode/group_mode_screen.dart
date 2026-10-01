import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/models.dart';
import '../../common/app_input_decoration.dart';
import '../../core/connectivity_checker.dart';
import 'group_card.dart';
import 'group_controller.dart';
import 'group_permissions.dart';
import 'discovered_room.dart';
import 'event_info_screen.dart';
import 'qr_scanner_screen.dart';
import 'recent_rooms.dart';
import '../../core/analytics.dart';
import 'package:permission_handler/permission_handler.dart';

class GroupModeScreen extends ConsumerStatefulWidget {
  const GroupModeScreen({super.key});

  @override
  ConsumerState<GroupModeScreen> createState() => _GroupModeScreenState();
}

class _GroupModeScreenState extends ConsumerState<GroupModeScreen> {
  final TextEditingController _groupCodeController = TextEditingController();
  late final GroupController _groupController;
  bool _hasNetwork = true;

  @override
  void initState() {
    super.initState();
    _groupController = ref.read(groupControllerProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkConnectivityAndDiscover();
    });
  }

  Future<void> _checkConnectivityAndDiscover() async {
    // Request NAN/BLE permissions on first entry — needed for peer discovery
    // on Android. Deferred from app startup so the prompt only appears the
    // first time the user actually opens Group Mode.
    await requestNanBlePermissions();
    Analytics.permissionsRequested(
      permission: 'nearby_devices',
      granted: await Permission.nearbyWifiDevices.isGranted,
    );

    final hasNetwork = await ConnectivityChecker.hasLocalNetwork();
    if (!mounted) return;
    setState(() => _hasNetwork = hasNetwork);
    await _groupController.startDiscovery();
  }

  @override
  void dispose() {
    _groupController.stop();
    _groupCodeController.dispose();
    super.dispose();
  }

  Future<void> _handleQRCodeScan() async {
    // Request camera permission right before the scanner opens — the user
    // immediately understands why the prompt appears.
    final granted = await requestCameraPermission();
    Analytics.permissionsRequested(permission: 'camera', granted: granted);
    if (!granted || !mounted) return;

    final code = await Navigator.push<String>(
      context,
      appRoute(const QRScannerScreen()),
    );
    if (code != null && code.isNotEmpty && mounted) {
      _openEventInfo(code, isQrScan: true);
    }
  }

  void _handleJoinGroup(DiscoveredRoom room) {
    Navigator.push(context, appRoute(EventInfoScreen(room: room)));
  }

  void _openEventInfo(String code, {bool isQrScan = false}) {
    if (code.isEmpty) return;
    final searchCode = code.toUpperCase();

    final rooms = ref.read(groupControllerProvider).discoveredRooms;
    try {
      final match = rooms.firstWhere(
        (r) => r.roomId.toUpperCase().contains(searchCode),
      );
      Navigator.push(context, appRoute(EventInfoScreen(room: match)));
      return;
    } catch (_) {}

    Navigator.push(
      context,
      appRoute(EventInfoScreen(directCode: searchCode, isQrScan: isQrScan)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                    color: AppColors.textBody,
                  ),
                  const Expanded(
                    child: Text(
                      'Join Group',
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

            // Code input + QR scan
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _groupCodeController,
                      onSubmitted: _openEventInfo,
                      textCapitalization: TextCapitalization.characters,
                      decoration: appInputDecoration(
                        hintText: 'Enter group code',
                        focusColor: colorScheme.primary,
                      ),
                      style: const TextStyle(
                        fontSize: 14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _handleQRCodeScan,
                        borderRadius: BorderRadius.circular(14),
                        child: const Icon(
                          Icons.qr_code_scanner_rounded,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // No WiFi — NAN direct mode info
            if (!_hasNetwork)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.blue.shade100),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.sensors_rounded,
                          color: Colors.blue.shade600, size: 18),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'No Wi-Fi — searching nearby devices directly',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.blue.shade800,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: _checkConnectivityAndDiscover,
                        child: Icon(Icons.refresh_rounded,
                            color: Colors.blue.shade600, size: 20),
                      ),
                    ],
                  ),
                ),
              ),

            Expanded(
              child: _DiscoveredRoomsList(
                onJoinGroup: _handleJoinGroup,
                onCodeJoin: _openEventInfo,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DiscoveredRoomsList extends ConsumerStatefulWidget {
  final Function(DiscoveredRoom) onJoinGroup;
  final Function(String) onCodeJoin;

  const _DiscoveredRoomsList({
    required this.onJoinGroup,
    required this.onCodeJoin,
  });

  @override
  ConsumerState<_DiscoveredRoomsList> createState() =>
      _DiscoveredRoomsListState();
}

class _DiscoveredRoomsListState extends ConsumerState<_DiscoveredRoomsList> {
  final List<DiscoveredRoom> _rooms = [];
  List<({String code, String name})> _recentRooms = [];
  StreamSubscription<DiscoveredRoom>? _subscription;
  bool _isSearching = true;

  @override
  void initState() {
    super.initState();
    _loadRecent();
    if (kDebugMode) {
      _rooms.addAll(_mockRooms);
      _isSearching = false;
    }
    _subscription =
        ref.read(groupRepositoryProvider).discoveredRooms.listen((room) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        final index = _rooms.indexWhere((r) => r.roomId == room.roomId);
        if (index >= 0) {
          _rooms[index] = room;
        } else {
          _rooms.add(room);
        }
      });
    });

    // Stop the "searching" spinner after 4s even if nothing found
    if (!kDebugMode) {
      Future.delayed(const Duration(seconds: 4), () {
        if (mounted) setState(() => _isSearching = false);
      });
    }
  }

  // Called on every hot reload — refreshes mock data without restarting
  @override
  void reassemble() {
    super.reassemble();
    if (kDebugMode) {
      setState(() {
        _rooms.clear();
        _rooms.addAll(_mockRooms);
        _isSearching = false;
      });
    }
  }

  Future<void> _loadRecent() async {
    final recent = await RecentRooms.load();
    if (mounted) setState(() => _recentRooms = recent);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final liveIds = _rooms.map((r) => r.roomId).toSet();
    final filteredRecent =
        _recentRooms.where((r) => !liveIds.contains(r.code)).toList();

    final organizedRooms =
        _rooms.where((r) => r.txtData['organized'] == 'true').toList();
    final nearbyRooms =
        _rooms.where((r) => r.txtData['organized'] != 'true').toList();

    return RefreshIndicator(
      onRefresh: () async {
        setState(() => _isSearching = true);
        await ref.read(groupControllerProvider.notifier).startDiscovery();
        await Future.delayed(const Duration(seconds: 2));
        if (mounted) setState(() => _isSearching = false);
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── ORGANIZED EVENTS ────────────────────────────────────────────
            if (organizedRooms.isNotEmpty) ...[
              const _SectionLabel('Organized events'),
              const SizedBox(height: 8),
              ...organizedRooms.map((room) => Padding(
                    key: ValueKey(room.roomId),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GroupCard(
                      group: Group(
                        id: room.roomId,
                        name: room.name,
                        memberCount:
                            int.tryParse(room.txtData['members'] ?? '') ?? 0,
                        isActive: true,
                        isLocked: room.isLocked,
                      ),
                      isOrganized: true,
                      onTap: () => widget.onJoinGroup(room),
                    ),
                  )),
              const SizedBox(height: 6),
              const Divider(height: 1, color: AppColors.border),
              const SizedBox(height: 10),
            ],

            // ── RECENTLY ────────────────────────────────────────────────────
            if (filteredRecent.isNotEmpty) ...[
              const _SectionLabel('Recently'),
              const SizedBox(height: 8),
              ...filteredRecent.map((r) => Padding(
                    key: ValueKey('recent_${r.code}'),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GroupCard(
                      group: Group(
                        id: r.code,
                        name: r.name,
                        memberCount: 0,
                        isActive: false,
                      ),
                      isRecent: true,
                      onTap: () => widget.onCodeJoin(r.code),
                    ),
                  )),
              const SizedBox(height: 24),
            ],

            // ── LIVE EVENTS NEARBY ──────────────────────────────────────────
            const _SectionLabel('Live events'),
            const SizedBox(height: 8),

            if (_isSearching && nearbyRooms.isEmpty)
              _SearchingIndicator()
            else if (nearbyRooms.isEmpty && _rooms.isEmpty && filteredRecent.isEmpty)
              _EmptyState()
            else if (nearbyRooms.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 4, bottom: 4),
                child: Text(
                  'No live events nearby right now',
                  style: TextStyle(fontSize: 13, color: AppColors.textHint),
                ),
              )
            else
              ...nearbyRooms.map((room) => Padding(
                    key: ValueKey(room.roomId),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: GroupCard(
                      group: Group(
                        id: room.roomId,
                        name: room.name,
                        memberCount:
                            int.tryParse(room.txtData['members'] ?? '') ?? 0,
                        isActive: true,
                        isLocked: room.isLocked,
                      ),
                      onTap: () => widget.onJoinGroup(room),
                    ),
                  )),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.6,
        color: AppColors.textSecondary,
      ),
    );
  }
}

class _SearchingIndicator extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colorScheme.primary.withValues(alpha: 0.5),
            ),
          ),
          const SizedBox(width: 12),
          const Text(
            'Searching nearby...',
            style: TextStyle(fontSize: 14, color: AppColors.textHint),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Mock events — debug only
// ---------------------------------------------------------------------------

final _mockNow = DateTime(2026, 3, 15);

final List<DiscoveredRoom> _mockRooms = [
  // Organized events (shown at top)
  DiscoveredRoom(
    roomId: 'room_DEMO02',
    name: 'Techno Night @ Club K4',
    hostAddress: '192.168.1.101',
    port: 4444,
    isLocked: false,
    isListable: true,
    lastSeen: _mockNow,
    isNanPeer: false,
    txtData: const {
      'organized': 'true',
      'members': '156',
      'description':
          'Official light show for Techno Night. Turn on your screen and become part of the experience.',
    },
  ),
  DiscoveredRoom(
    roomId: 'room_DEMO04',
    name: 'Opening Night — Circus',
    hostAddress: '192.168.1.103',
    port: 4444,
    isLocked: true,
    isListable: true,
    lastSeen: _mockNow,
    isNanPeer: false,
    txtData: const {
      'organized': 'true',
      'members': '42',
      'description': 'Exclusive opening night. PIN is printed on your ticket.',
    },
  ),
  // Nearby public events (shown below)
  DiscoveredRoom(
    roomId: 'room_DEMO01',
    name: 'Summer Party',
    hostAddress: '192.168.1.100',
    port: 4444,
    isLocked: false,
    isListable: true,
    lastSeen: _mockNow,
    isNanPeer: false,
    txtData: const {'members': '24'},
  ),
  DiscoveredRoom(
    roomId: 'room_DEMO03',
    name: 'VIP After Party',
    hostAddress: '192.168.1.102',
    port: 4444,
    isLocked: true,
    isListable: true,
    lastSeen: _mockNow,
    isNanPeer: false,
    txtData: const {'members': '18'},
  ),
];

class _EmptyState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 32),
      child: Center(
        child: Column(
          children: [
            Icon(Icons.search_off_rounded,
                size: 40,
                color: AppColors.textHint.withValues(alpha: 0.5)),
            const SizedBox(height: 12),
            const Text(
              'No groups found',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textHint,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Pull down to refresh or enter a code above',
              style: TextStyle(fontSize: 13, color: AppColors.textHint),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

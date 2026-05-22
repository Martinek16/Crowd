import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/models.dart';
import '../../common/app_input_decoration.dart';
import '../../core/connectivity_checker.dart';
import '../../core/permissions_service.dart';
import 'group_card.dart';
import 'group_controller.dart';
import 'discovered_room.dart';
import 'event_info_screen.dart';
import 'qr_scanner_screen.dart';

class GroupModeScreen extends ConsumerStatefulWidget {
  const GroupModeScreen({super.key});

  @override
  ConsumerState<GroupModeScreen> createState() => _GroupModeScreenState();
}

class _GroupModeScreenState extends ConsumerState<GroupModeScreen> {
  final TextEditingController _groupCodeController = TextEditingController();
  late final GroupController _groupController;
  bool _hasNetwork = true;
  StreamSubscription<String>? _hotspotJoinSub;
  String _filterQuery = '';

  @override
  void initState() {
    super.initState();
    _groupController = ref.read(groupControllerProvider.notifier);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _checkConnectivityAndDiscover();
        _listenForHotspotJoin();
      }
    });
  }

  void _listenForHotspotJoin() {
    final repo = ref.read(groupRepositoryProvider);
    _hotspotJoinSub = repo.bleHotspotJoinPending.listen((ssid) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Joining "$ssid" — tap Join on the system prompt'),
          duration: const Duration(seconds: 5),
          backgroundColor: AppColors.brandDeep,
        ),
      );
    });
  }

  Future<void> _checkConnectivityAndDiscover() async {
    // Request NAN/BLE on first Group Mode entry. Deferred from startup so
    // users who never touch group mode never see the prompt.
    await PermissionsService.ensureNanBle();
    if (!mounted) return;

    final hasNetwork = await ConnectivityChecker.hasLocalNetwork();
    if (!mounted) return;
    setState(() => _hasNetwork = hasNetwork);
    await _groupController.startDiscovery();
  }

  @override
  void dispose() {
    _hotspotJoinSub?.cancel();
    _groupController.stop();
    _groupCodeController.dispose();
    super.dispose();
  }

  Future<void> _handleQRCodeScan() async {
    // Camera permission is requested here so the system prompt only appears
    // when the user explicitly chooses to scan a QR code.
    final granted = await PermissionsService.ensureCamera();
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
      // Prefer exact suffix match (user typed "DEMO01" → matches "room_DEMO01")
      // before falling back to substring to avoid picking the wrong room.
      final match = rooms.firstWhere(
        (r) {
          final id = r.roomId.toUpperCase();
          return id == searchCode || id.endsWith(searchCode);
        },
        orElse: () => rooms.firstWhere(
          (r) => r.roomId.toUpperCase().contains(searchCode),
        ),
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
                      onChanged: (v) => setState(() => _filterQuery = v.trim()),
                      decoration: appInputDecoration(
                        hintText: 'Enter group name or code',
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
                    color: AppColors.infoSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.infoBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.sensors_rounded,
                          color: AppColors.info, size: 18),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'No Wi-Fi — searching nearby devices directly',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.infoText,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: _checkConnectivityAndDiscover,
                        child: const Icon(Icons.refresh_rounded,
                            color: AppColors.info, size: 20),
                      ),
                    ],
                  ),
                ),
              ),

            Expanded(
              child: _DiscoveredRoomsList(
                onJoinGroup: _handleJoinGroup,
                onCodeJoin: _openEventInfo,
                filterQuery: _filterQuery,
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
  final String filterQuery;

  const _DiscoveredRoomsList({
    required this.onJoinGroup,
    required this.onCodeJoin,
    required this.filterQuery,
  });

  @override
  ConsumerState<_DiscoveredRoomsList> createState() =>
      _DiscoveredRoomsListState();
}

class _DiscoveredRoomsListState extends ConsumerState<_DiscoveredRoomsList> {
  final List<DiscoveredRoom> _rooms = [];
  StreamSubscription<DiscoveredRoom>? _subscription;
  bool _isSearching = true;

  @override
  void initState() {
    super.initState();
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
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) setState(() => _isSearching = false);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = widget.filterQuery.toLowerCase();
    final visible = q.isEmpty
        ? _rooms
        : _rooms.where((r) {
            return r.name.toLowerCase().contains(q) ||
                r.roomId.toLowerCase().contains(q);
          }).toList();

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
            const _SectionLabel('Live events'),
            const SizedBox(height: 8),

            if (_isSearching && _rooms.isEmpty)
              const _RoomSkeletonList()
            else if (visible.isEmpty)
              _EmptyState(isFiltered: q.isNotEmpty)
            else
              ...List.generate(visible.length, (i) {
                const cardColors = [
                  Color(0xFF1FA2AD),
                  Color(0xFFE06B3A),
                  Color(0xFF7B5EA7),
                ];
                final room = visible[i];
                return Padding(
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
                    accentColor: cardColors[i % cardColors.length],
                    onTap: () => widget.onJoinGroup(room),
                  ),
                );
              }),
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

// ─── Skeleton loader ────────────────────────────────────────────────────────
// Shimmering placeholder cards shown while discovery is in progress and no
// rooms have arrived yet. Three rows match the typical screen density of the
// real list so the layout doesn't jump when the first real room lands.

class _RoomSkeletonList extends StatelessWidget {
  const _RoomSkeletonList();

  @override
  Widget build(BuildContext context) {
    return const Column(
      children: [
        SizedBox(height: 4),
        _SkeletonCard(),
        SizedBox(height: 8),
        _SkeletonCard(),
        SizedBox(height: 8),
        _SkeletonCard(),
      ],
    );
  }
}

class _SkeletonCard extends StatefulWidget {
  const _SkeletonCard();

  @override
  State<_SkeletonCard> createState() => _SkeletonCardState();
}

class _SkeletonCardState extends State<_SkeletonCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border, width: 1.0),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            children: [
              _ShimmerBox(
                width: 44,
                height: 44,
                radius: 12,
                t: _controller.value,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ShimmerBox(
                      width: 160,
                      height: 14,
                      radius: 4,
                      t: _controller.value,
                    ),
                    const SizedBox(height: 10),
                    _ShimmerBox(
                      width: 90,
                      height: 11,
                      radius: 4,
                      t: _controller.value,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              _ShimmerBox(
                width: 22,
                height: 22,
                radius: 11,
                t: _controller.value,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ShimmerBox extends StatelessWidget {
  final double width;
  final double height;
  final double radius;
  // Animation phase 0..1
  final double t;
  const _ShimmerBox({
    required this.width,
    required this.height,
    required this.radius,
    required this.t,
  });

  @override
  Widget build(BuildContext context) {
    // Sliding gradient: brand-tinted highlight sweeps across a soft base.
    // Stops are clamped so the highlight stays inside [0, 1].
    final mid = (t * 1.6) - 0.3; // -0.3 .. 1.3
    final left = (mid - 0.25).clamp(0.0, 1.0);
    final right = (mid + 0.25).clamp(0.0, 1.0);
    final stops = <double>[0.0, left, mid.clamp(0.0, 1.0), right, 1.0];
    // Ensure strictly increasing stops for the gradient.
    for (var i = 1; i < stops.length; i++) {
      if (stops[i] <= stops[i - 1]) stops[i] = stops[i - 1] + 0.0001;
    }
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          stops: stops,
          colors: [
            AppColors.border.withValues(alpha: 0.55),
            AppColors.border.withValues(alpha: 0.55),
            AppColors.brand.withValues(alpha: 0.18),
            AppColors.border.withValues(alpha: 0.55),
            AppColors.border.withValues(alpha: 0.55),
          ],
        ),
      ),
    );
  }
}


class _EmptyState extends StatelessWidget {
  final bool isFiltered;
  const _EmptyState({this.isFiltered = false});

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
            Text(
              isFiltered ? 'No matching groups' : 'No groups found',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textHint,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isFiltered
                  ? 'Try a different name or enter a code'
                  : 'Pull down to refresh or enter a code above',
              style: const TextStyle(fontSize: 13, color: AppColors.textHint),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../l10n/app_localizations.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/models.dart';
import '../../common/app_input_decoration.dart';
import '../../core/connectivity_checker.dart';
import '../../core/permissions_service.dart';
import '../../platform/network_lock_service.dart';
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
  StreamSubscription<String>? _networkWarningSub;
  String _filterQuery = '';

  /// Search + QR row is collapsed by default: the screen is built for small,
  /// co-located events where nearby rooms surface automatically. The tools row
  /// is for the exceptions — locked/private rooms joined by code, or manual
  /// code entry — and is revealed via the "…" button in the title bar.
  bool _showTools = false;

  @override
  void initState() {
    super.initState();
    _groupController = ref.read(groupControllerProvider.notifier);
    // Acquire the multicast/Wi-Fi lock for the whole browse phase: the host's
    // UDP roomAnnounce beacons are broadcast frames, which Android drops unless
    // a MulticastLock is held. Without this the discovered-rooms list stays
    // empty. Released in dispose; the visualizer holds its own reference too.
    NetworkLockService.acquire();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _checkConnectivityAndDiscover();
        _listenForHotspotJoin();
        _listenForNetworkWarnings();
      }
    });
  }

  void _listenForHotspotJoin() {
    final repo = ref.read(groupRepositoryProvider);
    _hotspotJoinSub = repo.bleHotspotJoinPending.listen((ssid) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).groupModeJoiningSsid(ssid)),
          duration: const Duration(seconds: 5),
          backgroundColor: AppColors.brandDeep,
        ),
      );
    });
  }

  void _listenForNetworkWarnings() {
    final repo = ref.read(groupRepositoryProvider);
    _networkWarningSub = repo.networkWarnings.listen((message) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 6),
          backgroundColor: Colors.orange.shade900,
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
    _networkWarningSub?.cancel();
    _groupController.stop();
    _groupCodeController.dispose();
    NetworkLockService.release();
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
    final searchCode = code.trim().toUpperCase();
    if (searchCode.isEmpty) return;

    // Require an EXACT full-code match against the rooms currently broadcasting
    // (the controller's list includes private join-by-code rooms). Partial input
    // no longer resolves a room, so typing a non-existent code can't jump to a
    // dead event, and a private room only opens when its whole code is entered
    // or scanned.
    final rooms = ref.read(groupControllerProvider).discoveredRooms;
    DiscoveredRoom? match;
    for (final r in rooms) {
      final id = r.roomId.toUpperCase();
      if (id == searchCode || id == 'ROOM_$searchCode') {
        match = r;
        break;
      }
    }

    if (match != null) {
      Navigator.push(
        context,
        appRoute(EventInfoScreen(room: match, isQrScan: isQrScan)),
      );
      return;
    }

    // A scanned QR code is always a real, full code — it may just not have been
    // discovered yet (beacon timing) or be a room whose mDNS record lacks TXT
    // data. Trust the scan and open the connect screen with the direct code.
    if (isQrScan) {
      Navigator.push(
        context,
        appRoute(EventInfoScreen(directCode: searchCode, isQrScan: true)),
      );
      return;
    }

    // No live room with that exact code. We don't show a separate "not found"
    // message: the list area below already updates to "No matching groups" as
    // the code is typed, so there's no need to navigate or pop up an error.
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            // ── Title bar (fixed) ──────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.arrow_back_ios_new_rounded),
                    color: AppColors.textBody,
                  ),
                  Expanded(
                    child: Text(
                      l10n.groupModeJoinTitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textBody,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: _toggleTools,
                    icon: Icon(
                      _showTools ? Icons.close_rounded : Icons.search_rounded,
                    ),
                    color: AppColors.textBody,
                    tooltip: _showTools
                        ? l10n.groupModeHideSearch
                        : l10n.groupModeSearchScan,
                  ),
                ],
              ),
            ),

            // ── Collapsible tools: search + QR scan (fixed, animated) ───────
            ClipRect(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeInOut,
                alignment: Alignment.topCenter,
                child: _showTools
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _groupCodeController,
                                onSubmitted: _openEventInfo,
                                textCapitalization:
                                    TextCapitalization.characters,
                                onChanged: (v) =>
                                    setState(() => _filterQuery = v.trim()),
                                decoration: appInputDecoration(
                                  hintText: l10n.groupModeSearchHint,
                                  focusColor: colorScheme.primary,
                                ).copyWith(
                                  // Clear affordance only while there's text, so
                                  // an active filter can be dismissed in one tap.
                                  suffixIcon: _filterQuery.isEmpty
                                      ? null
                                      : IconButton(
                                          icon: const Icon(
                                            Icons.close_rounded,
                                            size: 18,
                                          ),
                                          color: AppColors.textHint,
                                          onPressed: () {
                                            _groupCodeController.clear();
                                            setState(() => _filterQuery = '');
                                          },
                                        ),
                                ),
                                style: const TextStyle(
                                  fontSize: 14,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: colorScheme.primary,
                                borderRadius:
                                    BorderRadius.circular(AppRadius.large),
                              ),
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: _handleQRCodeScan,
                                  borderRadius:
                                      BorderRadius.circular(AppRadius.large),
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
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ),

            // ── No-Wi-Fi banner (fixed, only when offline) ──────────────────
            if (!_hasNetwork)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.infoSurface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.infoBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.sensors_rounded,
                        color: AppColors.info,
                        size: 18,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.groupModeNoWifiSearching,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.infoText,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: _checkConnectivityAndDiscover,
                        child: const Icon(
                          Icons.refresh_rounded,
                          color: AppColors.info,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // ── Section label (fixed: stays put while the list refreshes) ───
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _SectionLabel(l10n.groupModeLiveEvents),
              ),
            ),

            // ── Room list (the only scrollable / pull-to-refresh area) ──────
            Expanded(
              child: _DiscoveredRoomsList(
                onJoinGroup: _handleJoinGroup,
                filterQuery: _filterQuery,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _toggleTools() {
    setState(() {
      _showTools = !_showTools;
      // Clearing on close avoids a hidden filter silently narrowing the list.
      if (!_showTools) {
        _groupCodeController.clear();
        _filterQuery = '';
      }
    });
  }
}

/// A row in the discovered list, tagging whether it's a revealed private room
/// so the card can be styled distinctly.
class _RoomEntry {
  final DiscoveredRoom room;
  final bool isPrivate;
  const _RoomEntry(this.room, {required this.isPrivate});
}

class _DiscoveredRoomsList extends ConsumerStatefulWidget {
  final Function(DiscoveredRoom) onJoinGroup;
  final String filterQuery;

  const _DiscoveredRoomsList({
    required this.onJoinGroup,
    required this.filterQuery,
  });

  @override
  ConsumerState<_DiscoveredRoomsList> createState() =>
      _DiscoveredRoomsListState();
}

class _DiscoveredRoomsListState extends ConsumerState<_DiscoveredRoomsList> {
  /// A room is dropped from the list if no presence beacon refreshes it within
  /// this window. The UDP host beacon re-announces every 2s, so 8s (4 missed
  /// beacons) reliably distinguishes "host stopped" from a transient packet drop.
  static const Duration _roomTtl = Duration(seconds: 8);

  final List<DiscoveredRoom> _rooms = [];
  // Private (join-by-code) rooms are kept aside, never browsed. They surface as
  // a card only when the guest types the FULL exact code (see build()).
  final List<DiscoveredRoom> _privateRooms = [];
  StreamSubscription<DiscoveredRoom>? _subscription;
  Timer? _pruneTimer;
  bool _isSearching = true;

  /// True for the duration of a pull-to-refresh. Kept separate from
  /// [_isSearching] so the skeleton covers the whole refresh and isn't cut
  /// short by an incoming beacon — and so it overlays existing cards too.
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _subscription = ref.read(groupRepositoryProvider).discoveredRooms.listen((
      room,
    ) {
      if (!mounted) return;
      // Private rooms (isListable == false) are join-by-code only — they never
      // surface in the public "Live events" list. We still keep them in a
      // separate bucket so a guest who types the room's full exact code can have
      // it revealed and join it.
      setState(() {
        _isSearching = false;
        final list = room.isListable ? _rooms : _privateRooms;
        final index = list.indexWhere((r) => r.roomId == room.roomId);
        if (index >= 0) {
          list[index] = room;
        } else {
          list.add(room);
        }
      });
    });

    // Drop rooms whose host stopped broadcasting (see _roomTtl). Without this
    // the list is append-only, so a host that goes offline lingers as "live".
    _pruneTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) return;
      final cutoff = DateTime.now().subtract(_roomTtl);
      final before = _rooms.length + _privateRooms.length;
      _rooms.removeWhere((r) => r.lastSeen.isBefore(cutoff));
      _privateRooms.removeWhere((r) => r.lastSeen.isBefore(cutoff));
      if (_rooms.length + _privateRooms.length != before) setState(() {});
    });

    // Stop the "searching" skeleton quickly even if nothing found — the
    // pull-to-refresh still re-runs discovery for a fuller second pass.
    Future.delayed(const Duration(milliseconds: 800), () {
      if (mounted) setState(() => _isSearching = false);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _pruneTimer?.cancel();
    super.dispose();
  }

  /// Normalizes text for search: lowercases and strips diacritics so a query
  /// matches regardless of case OR accents (e.g. "zabava" finds "Žabava",
  /// "cafe" finds "café"). Covers common Latin accents plus Slovenian/Croatian
  /// č/š/ž/ć/đ.
  static String _fold(String input) {
    final lower = input.trim().toLowerCase();
    final buf = StringBuffer();
    for (final ch in lower.split('')) {
      buf.write(_diacritics[ch] ?? ch);
    }
    return buf.toString();
  }

  static const Map<String, String> _diacritics = {
    'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', 'ā': 'a',
    'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e',
    'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i',
    'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ø': 'o', 'ō': 'o',
    'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u',
    'ç': 'c', 'č': 'c', 'ć': 'c',
    'š': 's', 'ž': 'z', 'đ': 'd', 'ñ': 'n',
  };

  @override
  Widget build(BuildContext context) {
    final q = _fold(widget.filterQuery);
    final visible = q.isEmpty
        ? _rooms
        : _rooms.where((r) {
            return _fold(r.name).contains(q) || _fold(r.roomId).contains(q);
          }).toList();

    // A private room is revealed only on a FULL exact code match — never by
    // partial/substring browsing — so guests can't discover private rooms by
    // typing a few characters.
    final revealedPrivate = q.isEmpty
        ? const <DiscoveredRoom>[]
        : _privateRooms.where((r) {
            final id = _fold(r.roomId);
            return id == q || id == 'room_$q';
          }).toList();

    // Private cards lead the list so a matched code stands out immediately.
    final entries = <_RoomEntry>[
      ...revealedPrivate.map((r) => _RoomEntry(r, isPrivate: true)),
      ...visible.map((r) => _RoomEntry(r, isPrivate: false)),
    ];

    final showSkeleton = _refreshing || (_isSearching && _rooms.isEmpty);

    // Skeleton lives OUTSIDE the scroll view, pinned to the top where the real
    // cards render. Keeping it out of the slivers stops it sliding around during
    // pull-to-refresh overscroll — it stays put where the event cards belong.
    if (showSkeleton) {
      // Scroll view (not a bare Padding) so the fixed-height skeleton can't
      // overflow when the keyboard shrinks the available height — pulling down
      // to refresh with the keyboard open otherwise triggered a bottom overflow.
      return const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 32),
          child: Align(
            alignment: Alignment.topCenter,
            child: _RoomSkeletonList(),
          ),
        ),
      );
    }

    // Bouncing physics so the Cupertino refresh control gets the overscroll it
    // needs to fire on Android too (Material's clamping physics never overscroll).
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        // Pull-to-refresh with NO visible indicator (empty builder): the only
        // loading animation is the skeleton, and the list content slides down
        // naturally while pulling — no spinning circle.
        CupertinoSliverRefreshControl(
          onRefresh: () async {
            if (mounted) setState(() => _refreshing = true);
            await ref.read(groupControllerProvider.notifier).startDiscovery();
            await Future.delayed(const Duration(milliseconds: 900));
            if (mounted) setState(() => _refreshing = false);
          },
          builder: (context, mode, pulled, total, indicatorExtent) =>
              const SizedBox.shrink(),
        ),
        if (entries.isEmpty)
          // Centre the empty message in the viewport. The Center gives the inner
          // SingleChildScrollView loose (bounded) constraints, so the message
          // shrink-wraps and centres when there's room, and scrolls instead of
          // overflowing when the keyboard shrinks the available height.
          SliverFillRemaining(
            hasScrollBody: false,
            child: Align(
              alignment: const Alignment(0, -0.35),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 20, vertical: 24),
                  child: _EmptyState(isFiltered: q.isNotEmpty),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            sliver: SliverList.builder(
              itemCount: entries.length,
              itemBuilder: (context, i) {
                const cardColors = [
                  Color(0xFF1FA2AD),
                  Color(0xFFE06B3A),
                  Color(0xFF7B5EA7),
                ];
                // Private rooms get a steady distinct accent so they read as
                // "private" rather than blending into the rotating palette.
                const privateAccent = Color(0xFF6B7280);
                final entry = entries[i];
                final room = entry.room;
                return _AnimatedRoomCard(
                  key: ValueKey(room.roomId),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: GroupCard(
                      group: Group(
                        id: room.roomId,
                        name: room.name,
                        memberCount:
                            int.tryParse(room.txtData['members'] ?? '') ?? 0,
                        isActive: true,
                        isLocked: room.isLocked,
                      ),
                      isPrivate: entry.isPrivate,
                      accentColor: entry.isPrivate
                          ? privateAccent
                          : cardColors[i % cardColors.length],
                      onTap: () => widget.onJoinGroup(room),
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

/// Fades and slides a newly discovered room card into place so the list grows
/// gracefully instead of snapping in. Keyed by roomId, so the animation runs
/// once per room the first time it appears.
class _AnimatedRoomCard extends StatefulWidget {
  final Widget child;
  const _AnimatedRoomCard({super.key, required this.child});

  @override
  State<_AnimatedRoomCard> createState() => _AnimatedRoomCardState();
}

class _AnimatedRoomCardState extends State<_AnimatedRoomCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..forward();

  late final Animation<double> _fade = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.08),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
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
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.search_off_rounded,
          size: 40,
          color: AppColors.textHint.withValues(alpha: 0.5),
        ),
        const SizedBox(height: 12),
        Text(
          isFiltered ? l10n.groupModeNoMatching : l10n.groupModeNoGroups,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: AppColors.textHint,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          isFiltered
              ? l10n.groupModeTryDifferent
              : l10n.groupModePullRefresh,
          style: const TextStyle(fontSize: 13, color: AppColors.textHint),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

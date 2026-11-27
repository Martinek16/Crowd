import 'dart:async';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/di.dart';
import '../../l10n/app_localizations.dart';
import '../home/widgets/home_tiles.dart';
import '../home/widgets/home_pages.dart';
import '../../common/app_router.dart';
import '../../common/crowd_avatar.dart';
import '../../common/crowd_tokens.dart';
import '../../core/connectivity_checker.dart';
import '../../core/permissions_service.dart';
import '../../platform/network_lock_service.dart';
import 'group_controller.dart';
import 'discovered_room.dart';
import 'event_info_screen.dart';
import 'qr_scanner_screen.dart';
import 'room_search.dart';

/// Shows a fake room in the list so the join flow can be walked — and its
/// screens restyled — with no host phone in the room.
///
/// Defaults to [kDebugMode] so it never ships in a release APK by accident, and
/// can be forced on for a release build with
/// `--dart-define=crowd_demo_room=true` when the design work has to be checked
/// on a real device.
const bool kDemoRoom = bool.fromEnvironment(
  'crowd_demo_room',
  defaultValue: kDebugMode,
);

/// The demo room itself. Port 0 and the loopback host mean a tapped Connect
/// fails the way an unreachable room does, which is the correct behaviour for
/// a room that does not exist — the point is the screens on the way there.
DiscoveredRoom demoRoom() => DiscoveredRoom(
  roomId: 'room_DEMO01',
  name: 'Demo Event',
  hostAddress: '127.0.0.1',
  port: 0,
  isLocked: false,
  isListable: true,
  isNanPeer: false,
  lastSeen: DateTime.now(),
  txtData: const {'members': '12', 'organized': 'true'},
);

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
  bool _searchOpen = false;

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
          content: Text(
            AppLocalizations.of(context).groupModeJoiningSsid(ssid),
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    });
  }

  void _listenForNetworkWarnings() {
    final repo = ref.read(groupRepositoryProvider);
    _networkWarningSub = repo.networkWarnings.listen((message) {
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      final locMsg = message == 'eventErrNanWifiOff' 
          ? l10n.eventErrNanWifiOff 
          : message == 'eventErrHotspotUnavailable' 
              ? l10n.eventErrHotspotUnavailable 
              : message;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(locMsg),
          duration: const Duration(seconds: 6),
          backgroundColor: CrowdTokens.of(context).error,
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
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final media = MediaQuery.of(context);

    return MediaQuery(
      data: media.copyWith(
        textScaler: media.textScaler.clamp(
          maxScaleFactor: CrowdTokens.maxTextScale,
        ),
      ),
      child: Scaffold(
        backgroundColor: t.bg,
        resizeToAvoidBottomInset: false,
        // The list keeps its own bottom inset padding, so the safe area stops
        // at the top: a room tile may scroll under the gesture bar.
        body: SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: CrowdTokens.maxPageWidth,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: CrowdTokens.gutter,
                ),
                child: CrowdPageHeader(
                  title: l10n.groupModeJoinTitle,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _HeaderIcon(
                        icon: _searchOpen
                            ? Icons.close_rounded
                            : Icons.search_rounded,
                        semanticLabel: _searchOpen
                            ? l10n.groupModeHideSearch
                            : l10n.groupModeSearchScan,
                        onTap: _toggleSearch,
                      ),
                      _HeaderIcon(
                        icon: Icons.qr_code_scanner_rounded,
                        semanticLabel: l10n.qrScanTitle,
                        onTap: _handleQRCodeScan,
                      ),
                    ],
                  ),
                ),
              ),
              if (_searchOpen)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    CrowdTokens.gutter,
                    CrowdTokens.s12,
                    CrowdTokens.gutter,
                    0,
                  ),
                  child: _searchField(t, l10n),
                ),
              // The one line of state this screen has room for.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  CrowdTokens.gutter,
                  CrowdTokens.s12,
                  CrowdTokens.gutter,
                  0,
                ),
                child: Text(
                  _hasNetwork
                      ? l10n.groupModeLiveEvents
                      : l10n.groupModeNoWifiSearching,
                  style: CrowdTokens.body.copyWith(color: t.textMuted),
                ),
              ),
              const SizedBox(height: CrowdTokens.s16),
              Expanded(
                child: _DiscoveredRoomsList(
                  onJoinGroup: _handleJoinGroup,
                  filterQuery: _filterQuery,
                ),
              ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The field is chrome the page only needs when a guest is looking for
  /// something: hidden by default, opened by the glyph, and closing it clears
  /// the filter so the list is never left narrowed by an invisible query.
  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) {
        _groupCodeController.clear();
        _filterQuery = '';
      }
    });
  }

  /// Type a name to filter, or a full code to reveal a private room.
  Widget _searchField(CrowdTokens t, AppLocalizations l10n) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(CrowdTokens.r8),
      borderSide: BorderSide(color: t.optionCard),
    );
    return TextField(
      controller: _groupCodeController,
      autofocus: true,
      onSubmitted: _openEventInfo,
      textCapitalization: TextCapitalization.characters,
      onChanged: (v) => setState(() => _filterQuery = v.trim()),
      cursorColor: t.text,
      style: CrowdTokens.body.copyWith(color: t.text),
      decoration: InputDecoration(
        hintText: l10n.groupModeSearchHint,
        hintStyle: CrowdTokens.body.copyWith(color: t.textMuted),
        filled: true,
        fillColor: Color.lerp(t.bg, t.surface, 0.5),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: CrowdTokens.s16,
          vertical: CrowdTokens.s12,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: border,
        suffixIcon: _filterQuery.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                color: t.textMuted,
                onPressed: () {
                  _groupCodeController.clear();
                  setState(() => _filterQuery = '');
                },
              ),
      ),
    );
  }
}

/// A glyph on the page header, in the page ink. Narrower than tall: two of
/// these sit side by side, and a full 48 dp of width each pushes them apart
/// far enough to read as two separate controls. The target stays 48 dp high.
class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon({
    required this.icon,
    required this.semanticLabel,
    required this.onTap,
  });

  final IconData icon;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    return Semantics(
      button: true,
      label: semanticLabel,
      child: InkResponse(
        onTap: onTap,
        radius: CrowdTokens.minTarget / 2,
        child: SizedBox(
          width: 38,
          height: CrowdTokens.minTarget,
          child: Icon(icon, size: 24, color: t.text),
        ),
      ),
    );
  }
}

/// A row in the discovered list, tagging whether it's a revealed private room
/// so the tile can say so.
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
  // a tile only when the guest types the FULL exact code (see build()).
  final List<DiscoveredRoom> _privateRooms = [];
  StreamSubscription<DiscoveredRoom>? _subscription;
  Timer? _pruneTimer;

  @override
  void initState() {
    super.initState();
    _subscription = ref.read(groupRepositoryProvider).discoveredRooms.listen((
      room,
    ) {
      if (!mounted) return;
      // Private rooms (isListable == false) are join-by-code only — they never
      // surface in the public list. We still keep them in a separate bucket so a
      // guest who types the room's full exact code can have it revealed.
      setState(() {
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
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _pruneTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final q = foldForSearch(widget.filterQuery);
    // Typo-tolerant, live on every keystroke: a mistyped name still shows the
    // room it was aiming at. The code is matched strictly (contains) — a code
    // is copied, not remembered, so a near miss there is a different room.
    final visible = q.isEmpty
        ? _rooms
        : _rooms.where((r) {
            return roomMatchesQuery(r.name, q) ||
                foldForSearch(r.roomId).contains(q);
          }).toList();

    // A private room is revealed only on a FULL exact code match — never by
    // partial/substring browsing — so guests can't discover private rooms by
    // typing a few characters.
    final revealedPrivate = q.isEmpty
        ? const <DiscoveredRoom>[]
        : _privateRooms.where((r) {
            final id = foldForSearch(r.roomId);
            return id == q || id == 'room_$q';
          }).toList();

    // Private tiles lead the list so a matched code stands out immediately. The
    // demo room is built here rather than pushed into [_rooms] so the TTL prune
    // can never drop it and no beacon can move it.
    final entries = <_RoomEntry>[
      ...revealedPrivate.map((r) => _RoomEntry(r, isPrivate: true)),
      if (kDemoRoom) _RoomEntry(demoRoom(), isPrivate: false),
      ...visible.map((r) => _RoomEntry(r, isPrivate: false)),
    ];

    // Bouncing physics so the Cupertino refresh control gets the overscroll it
    // needs to fire on Android too (Material's clamping physics never overscroll).
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        // Pull-to-refresh with no indicator of its own: the list slides down
        // while pulling, which is the whole feedback. Nothing spins, nothing
        // shimmers — a room either is on the air or is not.
        CupertinoSliverRefreshControl(
          onRefresh: () =>
              ref.read(groupControllerProvider.notifier).startDiscovery(),
          builder: (context, mode, pulled, total, indicatorExtent) =>
              const SizedBox.shrink(),
        ),
        if (entries.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Align(
              alignment: const Alignment(0, -0.5),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: CrowdTokens.gutter,
                ),
                child: Text(
                  q.isNotEmpty
                      ? l10n.groupModeNoMatching
                      : l10n.groupModeNoGroups,
                  textAlign: TextAlign.center,
                  style: CrowdTokens.body.copyWith(color: t.textMuted),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              CrowdTokens.gutter,
              0,
              CrowdTokens.gutter,
              MediaQuery.viewPaddingOf(context).bottom + CrowdTokens.s24,
            ),
            sliver: SliverList.separated(
              itemCount: entries.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: CrowdTokens.gap),
              itemBuilder: (context, i) => _RoomTile(
                entry: entries[i],
                onTap: () => widget.onJoinGroup(entries[i].room),
              ),
            ),
          ),
      ],
    );
  }
}

/// One room, in the language Home's option cards speak: the canvas card fill
/// and the page ink, never the join accent — the accent belongs to the one
/// tile that starts a join, not to every row in a list of candidates.
///
/// The name is the smallest thing that can still lead the card (tileLabel, not
/// tileTitle): a list of events is read by scanning names, and 24 pt names in
/// a column read as headings instead of rows. Under it, the facts as
/// icon+text pairs; on the right, one glyph that says the row opens.
class _RoomTile extends StatelessWidget {
  const _RoomTile({required this.entry, required this.onTap});

  final _RoomEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final room = entry.room;
    final members = int.tryParse(room.txtData['members'] ?? '') ?? 0;
    final locked = entry.isPrivate || room.isLocked;
    final facts = <(IconData, String)>[
      if (members > 0)
        (Icons.people_outline_rounded, l10n.homeNearbyPhones(members)),
      if (locked) (Icons.lock_outline_rounded, l10n.groupPrivateEvent),
    ];

    return CrowdTile(
      color: t.optionCard,
      minHeight: 76,
      semanticLabel: [room.name, for (final (_, f) in facts) f].join('. '),
      onTap: onTap,
      child: Row(
        children: [
          // The host's avatar, drawn from the seed in its beacon. The same
          // picture the guest meets again on the detail screen.
          CrowdAvatar(seed: room.txtData['avatar'], size: 40),
          const SizedBox(width: CrowdTokens.s12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  room.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CrowdTokens.tileLabel.copyWith(color: t.text),
                ),
                if (facts.isNotEmpty) ...[
                  const SizedBox(height: CrowdTokens.s4),
                  Row(
                    children: [
                      for (final (i, (icon, label)) in facts.indexed) ...[
                        if (i > 0) const SizedBox(width: CrowdTokens.s12),
                        Icon(icon, size: 14, color: t.textMuted),
                        const SizedBox(width: CrowdTokens.s4),
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: CrowdTokens.tileMeta.copyWith(
                              color: t.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: CrowdTokens.s12),
          Icon(Icons.chevron_right_rounded, size: 24, color: t.textMuted),
        ],
      ),
    );
  }
}

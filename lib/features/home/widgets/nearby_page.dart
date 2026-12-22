import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../app/di.dart';
import '../../../common/app_router.dart';
import '../../../common/crowd_tokens.dart';
import '../../group_mode/discovered_room.dart';
import '../../group_mode/event_info_screen.dart';
import '../../group_mode/group_state.dart';
import '../demo_shows.dart';
import '../home_screen.dart' show homeGap;
import '../home_nearby_controller.dart';
import 'home_palette.dart';
import 'home_tiles.dart';
import 'home_pages.dart';
import 'show_look.dart';

/// Room picker for discovered Crowd shows on the shared [CrowdSubpage] shell.
///
/// Live from discovery: a new show is added at the end, a change (name,
/// colours, guests) redraws the list, and a show that is gone stays in its
/// place, dimmed and not tappable, until the page is left or it returns. Rows
/// never move under a finger and the page never empties itself. [rooms] is what
/// Home saw when it opened the page.
class NearbyPage extends ConsumerStatefulWidget {
  const NearbyPage({super.key, required this.rooms});

  final List<DiscoveredRoom> rooms;

  @override
  ConsumerState<NearbyPage> createState() => _NearbyPageState();
}

class _NearbyPageState extends ConsumerState<NearbyPage> {
  /// Every show seen while the page is open, in the order first seen.
  final Map<String, DiscoveredRoom> _seen = {};

  static List<DiscoveredRoom> _listable(List<DiscoveredRoom> rooms) =>
      DemoShows.merge(
        rooms,
        now: DateTime.now(),
      ).where((r) => r.isListable && !r.isLocked).toList(growable: false);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ref.watch(
      groupControllerProvider.select(
        (s) =>
            '${s.status}|${_listable(s.discoveredRooms).map(ShowLook.signature).join()}',
      ),
    );
    final groupState = ref.read(groupControllerProvider);
    final settings = ref.watch(appStateProvider.select((s) => s.settings));
    final live = _listable(groupState.discoveredRooms);
    final present =
        groupState.status == GroupConnectionStatus.discovering ||
            live.isNotEmpty
        ? live
        : _listable(widget.rooms);
    if (_seen.isEmpty) {
      for (final room in _listable(widget.rooms)) {
        _seen[room.roomId] = room;
      }
    }
    for (final room in present) {
      _seen[room.roomId] = room;
    }
    final here = {for (final room in present) room.roomId};

    return CrowdSubpage(
      title: l10n.nearbySheetTitle,
      children: [
        for (final room in _seen.values)
          Padding(
            key: ValueKey(room.roomId),
            padding: const EdgeInsets.only(bottom: homeGap),
            child: AnimatedOpacity(
              opacity: here.contains(room.roomId) ? 1 : 0.35,
              duration: CrowdTokens.medium,
              // Builder: the card's own context, so the show opens out of it.
              child: Builder(
                builder: (card) => NearbyShowCard(
                  palette: ShowLook.of(room, settings).palette,
                  name: room.name,
                  avatarSeed: room.txtData['avatar'],
                  count: HomeNearbyController.phonesIn(room),
                  countLabel: l10n.homeNearbyPhones(
                    HomeNearbyController.phonesIn(room),
                  ),
                  onTap: here.contains(room.roomId)
                      ? () => Navigator.push(
                          context,
                          appRoute(EventInfoScreen(room: room), from: card),
                        )
                      : null,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// One show on the list page, in the show's own colours: its icon, name, the
/// number of devices, and an arrow that says "open".
class NearbyShowCard extends StatelessWidget {
  const NearbyShowCard({
    super.key,
    required this.palette,
    required this.name,
    required this.avatarSeed,
    required this.count,
    required this.countLabel,
    required this.onTap,
  });

  final HomePalette palette;
  final String name;
  final String? avatarSeed;
  final int count;
  final String countLabel;

  /// Null while the show is out of reach.
  final VoidCallback? onTap;

  static const double height = 84;

  @override
  Widget build(BuildContext context) {
    final ink = palette.onStart;
    // Large text grows the card instead of clipping it.
    final grow = math.max(1.0, MediaQuery.textScalerOf(context).scale(1));
    return CrowdTile(
      color: palette.start,
      height: height * grow,
      semanticLabel: '$name. $countLabel',
      onTap: onTap,
      padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
      child: Row(
        children: [
          ShowIcon(palette: palette, seed: avatarSeed, size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: CrowdTokens.tileLabel.copyWith(
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 2),
                DeviceCount(
                  count: count,
                  label: countLabel,
                  color: ink.withValues(alpha: 0.75),
                ),
              ],
            ),
          ),
          const SizedBox(width: CrowdTokens.s8),
          Icon(Icons.chevron_right_rounded, size: 30, color: ink),
        ],
      ),
    );
  }
}

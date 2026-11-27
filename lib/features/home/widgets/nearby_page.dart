import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../app/di.dart';
import '../../../common/app_router.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/show_card.dart';
import '../../group_mode/discovered_room.dart';
import '../../group_mode/event_info_screen.dart';
import '../../group_mode/group_state.dart';
import '../home_nearby_controller.dart';
import 'home_pages.dart';

/// Room picker for discovered Crowd shows on the shared [CrowdSubpage] shell.
///
/// Watches live discovery state via [groupControllerProvider] (filtering to
/// public listable rooms), falling back to [rooms] only before discovery starts
/// or before any rooms arrive outside active discovery.
class NearbyPage extends ConsumerWidget {
  const NearbyPage({super.key, required this.rooms});

  final List<DiscoveredRoom> rooms;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);
    final groupState = ref.watch(groupControllerProvider);
    final liveRooms = groupState.discoveredRooms
        .where((r) => r.isListable)
        .toList(growable: false);
    final activeRooms =
        groupState.status == GroupConnectionStatus.discovering ||
            liveRooms.isNotEmpty
        ? liveRooms
        : rooms.where((r) => r.isListable).toList(growable: false);

    return CrowdSubpage(
      title: l10n.nearbySheetTitle,
      children: [
        if (activeRooms.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: CrowdTokens.s24),
            child: Center(
              child: Text(
                l10n.homeNearbyNone,
                textAlign: TextAlign.center,
                style: CrowdTokens.body.copyWith(color: t.textMuted),
              ),
            ),
          )
        else
          for (final room in activeRooms)
            // Builder: the row's own context, so the show opens out of its card.
            Builder(
              builder: (card) => ShowCard(
                name: room.name,
                avatarSeed: room.txtData['avatar'],
                phonesLabel: l10n.homeNearbyPhones(
                  HomeNearbyController.phonesIn(room),
                ),
                onTap: () => Navigator.push(
                  context,
                  appRoute(EventInfoScreen(room: room), from: card),
                ),
              ),
            ),
      ],
    );
  }
}

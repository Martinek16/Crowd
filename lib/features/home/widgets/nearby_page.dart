import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../common/app_router.dart';
import '../../../common/show_card.dart';
import '../../group_mode/discovered_room.dart';
import '../../group_mode/event_info_screen.dart';
import '../home_nearby_controller.dart';
import 'home_pages.dart';

/// Room picker for the "two or more shows" case: a sub-page like every other
/// card's destination, not a bottom sheet.
///
/// Rows are never re-sorted while the page is open: the caller feeds rooms in
/// discovery order and the page keeps that snapshot, so a beacon arriving cannot
/// move a row under the user's finger. Rooms that vanish stay listed — a stale
/// row that fails to join is better than a list that reshuffles mid-tap.
class NearbyPage extends StatelessWidget {
  const NearbyPage({super.key, required this.rooms});

  final List<DiscoveredRoom> rooms;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CrowdSubpage(
      title: l10n.nearbySheetTitle,
      children: [
        for (final room in rooms)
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

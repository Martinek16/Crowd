import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/show_card.dart';
import '../../group_mode/discovered_room.dart';
import '../home_nearby_controller.dart';

/// Room picker for the "two or more shows" case.
///
/// Rows are never re-sorted while the sheet is open: the caller feeds rooms in
/// discovery order and the sheet keeps it, so a beacon arriving cannot move a
/// row under the user's finger. Rooms that vanish stay listed — a stale row that
/// fails to join is better than a list that reshuffles mid-tap.
class NearbySheet extends StatelessWidget {
  const NearbySheet({super.key, required this.rooms, required this.onJoin});

  final List<DiscoveredRoom> rooms;
  final ValueChanged<DiscoveredRoom> onJoin;

  static Future<void> show(
    BuildContext context, {
    required List<DiscoveredRoom> rooms,
    required ValueChanged<DiscoveredRoom> onJoin,
  }) {
    final t = CrowdTokens.of(context);
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r24),
        ),
      ),
      builder: (_) => NearbySheet(rooms: rooms, onJoin: onJoin),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.6,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                CrowdTokens.s24,
                CrowdTokens.s24,
                CrowdTokens.s24,
                CrowdTokens.s8,
              ),
              child: Text(
                l10n.nearbySheetTitle,
                style: CrowdTokens.tileTitle.copyWith(color: t.text),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: CrowdTokens.s16),
                itemCount: rooms.length,
                itemBuilder: (context, i) {
                  final room = rooms[i];
                  final phones = HomeNearbyController.phonesIn(room);
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: CrowdTokens.s24,
                    ),
                    // The same card the host sees on Setup and the guest sees
                    // on the detail screen: one show, one picture of it.
                    child: ShowCard(
                      name: room.name,
                      avatarSeed: room.txtData['avatar'],
                      phonesLabel: l10n.homeNearbyPhones(phones),
                      onTap: () => onJoin(room),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../app/di.dart';
import '../../../common/app_router.dart';
import '../../../common/crowd_button.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/show_card.dart';
import '../../group_mode/discovered_room.dart';
import '../../group_mode/enter_code_sheet.dart';
import '../../group_mode/event_info_screen.dart';
import '../../group_mode/group_state.dart';
import '../../group_mode/pre_join_sheet.dart';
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
      bottomAction: CrowdButton(
        label: l10n.enterCodeTitle,
        variant: CrowdButtonVariant.connect,
        icon: Icons.dialpad_rounded,
        onTap: () => EnterCodeSheet.show(
          context,
          onJoin: (code, room) async {
            if (!context.mounted) return;
            await Navigator.push(
              context,
              appRoute(
                room != null
                    ? EventInfoScreen(room: room)
                    : EventInfoScreen(directCode: code),
              ),
            );
          },
        ),
      ),
      children: [
        if (activeRooms.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: CrowdTokens.s24),
            child: Center(
              child: Text(
                l10n.homeNearbyNone,
                textAlign: TextAlign.center,
                style: CrowdTokens.intro.copyWith(color: t.textMuted),
              ),
            ),
          )
        else
          // Plain rows with a hairline between them, like Settings.
          SubpageGroup(
            children: [
              for (final room in activeRooms)
                // Builder: the row's own context, so the show opens out of
                // its row.
                Builder(
                  builder: (card) => ShowCard(
                    name: room.name,
                    avatarSeed: room.txtData['avatar'],
                    phonesLabel: l10n.homeNearbyPhones(
                      HomeNearbyController.phonesIn(room),
                    ),
                    onTap: () async {
                      final confirmed = await PreJoinSheet.show(
                        context,
                        room: room,
                      );
                      if (!confirmed || !context.mounted) return;
                      await Navigator.push(
                        context,
                        appRoute(EventInfoScreen(room: room), from: card),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

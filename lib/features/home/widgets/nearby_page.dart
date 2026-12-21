import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../app/di.dart';
import '../../../common/app_router.dart';
import '../../../common/crowd_button.dart';
import '../../../common/crowd_tokens.dart';
import '../../../common/crowd_avatar.dart';
import '../../../common/models.dart';
import '../../group_mode/discovered_room.dart';
import '../../group_mode/enter_code_sheet.dart';
import '../../group_mode/event_info_screen.dart';
import '../../group_mode/group_state.dart';
import '../../group_mode/pre_join_sheet.dart';
import '../demo_shows.dart';
import '../home_screen.dart' show homeGap, homeSidePad;
import '../home_nearby_controller.dart';
import 'home_palette.dart';
import 'home_tiles.dart';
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
    final settings = ref.watch(appStateProvider.select((s) => s.settings));
    final palette = HomePalette.of(
      resolveUiColors(settings),
      accentOverride: curatedPaletteSpecs[settings.palette]?.uiAccentStart,
    );
    // Half of Home's Start card: Start is two rows and a gap tall.
    final width = math.min(
      MediaQuery.sizeOf(context).width,
      CrowdTokens.maxContentWidth,
    );
    final row = (width - 2 * homeSidePad - 2 * homeGap) / 3.0;
    final cardHeight = (row + homeGap / 2).clamp(72.0, 120.0);
    final liveRooms = DemoShows.merge(
      groupState.discoveredRooms,
      now: DateTime.now(),
    ).where((r) => r.isListable).toList(growable: false);
    final activeRooms =
        groupState.status == GroupConnectionStatus.discovering ||
            liveRooms.isNotEmpty
        ? liveRooms
        : DemoShows.merge(
            rooms,
            now: DateTime.now(),
          ).where((r) => r.isListable).toList(growable: false);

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
                l10n.homeNearbyWaiting,
                textAlign: TextAlign.center,
                style: CrowdTokens.intro.copyWith(color: t.textMuted),
              ),
            ),
          )
        else
          for (final room in activeRooms)
            Padding(
              padding: const EdgeInsets.only(bottom: homeGap),
              // Builder: the card's own context, so the show opens out of it.
              child: Builder(
                builder: (card) => NearbyShowCard(
                  palette: palette,
                  height: cardHeight,
                  name: room.name,
                  avatarSeed: room.txtData['avatar'],
                  phonesLabel: l10n.homeNearbyPhones(
                    HomeNearbyController.phonesIn(room),
                  ),
                  locked: room.isLocked,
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
            ),
      ],
    );
  }
}

/// One show on the list page: full width, half the height of Home's Start card,
/// drawn like Home's cards — avatar, name, phone count, and a disc on the right
/// that says "tap me".
class NearbyShowCard extends StatelessWidget {
  const NearbyShowCard({
    super.key,
    required this.palette,
    required this.height,
    required this.name,
    required this.avatarSeed,
    required this.phonesLabel,
    required this.locked,
    required this.onTap,
  });

  final HomePalette palette;
  final double height;
  final String name;
  final String? avatarSeed;
  final String phonesLabel;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final avatar = math.min(52.0, height - 28);
    final disc = math.min(44.0, height * 0.45);
    return CrowdTile(
      color: palette.near,
      height: height,
      semanticLabel: '$name. $phonesLabel',
      onTap: onTap,
      padding: EdgeInsets.fromLTRB(14, 0, (height - disc) / 2, 0),
      child: Row(
        children: [
          CrowdAvatar(seed: avatarSeed, size: avatar),
          const SizedBox(width: CrowdTokens.s12),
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
                    fontSize: 18,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.3,
                    color: HomePalette.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(
                      Icons.people_alt_rounded,
                      size: 14,
                      color: HomePalette.ink.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: CrowdTokens.s4),
                    Flexible(
                      child: Text(
                        phonesLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: CrowdTokens.tileMeta.copyWith(
                          color: HomePalette.ink.withValues(alpha: 0.7),
                        ),
                      ),
                    ),
                    if (locked) ...[
                      const SizedBox(width: CrowdTokens.s4),
                      Icon(
                        Icons.lock_rounded,
                        size: 13,
                        color: HomePalette.ink.withValues(alpha: 0.7),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: CrowdTokens.s8),
          Container(
            width: disc,
            height: disc,
            decoration: const BoxDecoration(
              color: HomePalette.ink,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.chevron_right_rounded,
              size: disc * 0.7,
              color: palette.near,
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../common/crowd_avatar.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';
import '../home/home_nearby_controller.dart';
import 'discovered_room.dart';

/// Unified compact Pre-Join bottom sheet used by both Nearby and QR flows.
///
/// Shows the show icon + name, connected phone count (tabular figures),
/// flashing-lights safety warning, and a single "Join show" CTA without an
/// extra full-screen interstitial.
class PreJoinSheet extends StatelessWidget {
  const PreJoinSheet({
    super.key,
    required this.name,
    this.avatarSeed,
    this.phonesCount,
  });

  final String name;
  final String? avatarSeed;
  final int? phonesCount;

  /// Opens the sheet and resolves to `true` when the user taps Join show.
  static Future<bool> show(
    BuildContext context, {
    DiscoveredRoom? room,
    String? fallbackName,
  }) async {
    final t = CrowdTokens.of(context);
    final displayName = (room?.name.trim().isNotEmpty ?? false)
        ? room!.name.trim()
        : (fallbackName?.trim().isNotEmpty ?? false)
        ? fallbackName!.trim()
        : (room?.roomId ?? '');
    final phones = room != null ? HomeNearbyController.phonesIn(room) : null;
    final joined = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (_) => PreJoinSheet(
        name: displayName,
        avatarSeed: room?.txtData['avatar'],
        phonesCount: phones,
      ),
    );
    return joined == true;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final t = CrowdTokens.of(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          CrowdTokens.s24,
          CrowdTokens.s16,
          CrowdTokens.s24,
          CrowdTokens.s24,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CrowdAvatar(seed: avatarSeed, size: 48),
                const SizedBox(width: CrowdTokens.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: CrowdTokens.tileLabel.copyWith(
                          color: t.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (phonesCount != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          l10n.homeNearbyPhones(phonesCount!),
                          style: CrowdTokens.tileMeta.copyWith(
                            color: t.textMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: CrowdTokens.s16),
            Container(
              padding: const EdgeInsets.all(CrowdTokens.s12),
              decoration: BoxDecoration(
                color: t.cardFill,
                borderRadius: BorderRadius.circular(CrowdTokens.r12),
                border: Border.all(color: t.text.withValues(alpha: 0.08)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.flash_on_rounded,
                    size: 18,
                    color: t.statusWarn,
                  ),
                  const SizedBox(width: CrowdTokens.s8),
                  Expanded(
                    child: Text(
                      l10n.introFlashNotice,
                      style: CrowdTokens.tileMeta.copyWith(
                        color: t.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: CrowdTokens.s24),
            CrowdButton(
              label: l10n.preJoinCta,
              variant: CrowdButtonVariant.connect,
              onTap: () => Navigator.pop(context, true),
            ),
          ],
        ),
      ),
    );
  }
}

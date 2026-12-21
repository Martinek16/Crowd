import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';

import '../../common/crowd_tokens.dart';

/// A few seconds of plain text at the top of the show when careful mode comes
/// on in a show for a phone that did not ask for it. Static, never animated:
/// nothing in it flashes.
class CarefulBanner extends StatelessWidget {
  const CarefulBanner({super.key});

  @override
  Widget build(BuildContext context) => Positioned(
    left: 16,
    right: 16,
    top: MediaQuery.paddingOf(context).top + 12,
    child: IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
        decoration: BoxDecoration(
          color: const Color(0xCC000000),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          AppLocalizations.of(context).carefulBanner,
          textAlign: TextAlign.center,
          style: CrowdTokens.body.copyWith(
            color: CrowdTokens.dark.onHero,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
  );
}

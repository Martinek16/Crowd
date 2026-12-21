import 'package:flutter/material.dart';

import 'crowd_tokens.dart';

/// Single Dark Matte bottom-sheet helper used across the entire app so every
/// confirmation, info sheet, picker, and modal shares identical surface,
/// corner radius (`CrowdTokens.r16`), width constraints, and safe-area insets.
Future<T?> showCrowdSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Color? backgroundColor,
  bool isDismissible = true,
  bool enableDrag = true,
}) {
  final t = CrowdTokens.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
    backgroundColor: backgroundColor ?? t.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(CrowdTokens.r16),
      ),
    ),
    builder: builder,
  );
}

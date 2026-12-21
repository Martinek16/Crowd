import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../app/di.dart';
import '../../common/crowd_button.dart';
import '../../common/crowd_tokens.dart';
import '../../common/show_card.dart';
import '../home/home_nearby_controller.dart';
import '../home/widgets/home_pages.dart';
import 'discovered_room.dart';
import 'join_code.dart';
import 'room_search.dart';

/// Focused modal sheet for joining a Crowd show by its 6-character code, with
/// live filtering over already-discovered nearby rooms.
class EnterCodeSheet extends ConsumerStatefulWidget {
  const EnterCodeSheet({super.key, required this.onJoin});

  final Future<void> Function(String code, DiscoveredRoom? matchedRoom) onJoin;

  static Future<void> show(
    BuildContext context, {
    required Future<void> Function(String code, DiscoveredRoom? matchedRoom)
    onJoin,
  }) {
    final t = CrowdTokens.of(context);
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: CrowdTokens.maxSheetWidth),
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(CrowdTokens.r16),
        ),
      ),
      builder: (_) => EnterCodeSheet(onJoin: onJoin),
    );
  }

  @override
  ConsumerState<EnterCodeSheet> createState() => _EnterCodeSheetState();
}

class _EnterCodeSheetState extends ConsumerState<EnterCodeSheet> {
  final _controller = TextEditingController();
  String _query = '';
  String? _errorText;
  bool _submitting = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  DiscoveredRoom? _exactMatch(String code, List<DiscoveredRoom> rooms) {
    for (final r in rooms) {
      final id = r.roomId.toUpperCase();
      if (id == code || id == 'ROOM_$code') return r;
    }
    return null;
  }

  List<DiscoveredRoom> _filteredRooms(List<DiscoveredRoom> rooms) {
    final q = _query.trim();
    if (q.length < 2) return const [];
    final normalizedCode = normalizeJoinCode(q);
    return rooms
        .where(
          (r) =>
              r.isListable &&
              (roomMatchesQuery(r.name, q) ||
                  (normalizedCode.isNotEmpty &&
                      r.roomId.toUpperCase().contains(normalizedCode))),
        )
        .take(3)
        .toList(growable: false);
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final l10n = AppLocalizations.of(context);
    final code = normalizeJoinCode(_controller.text);
    if (!isValidJoinCode(code)) {
      setState(() => _errorText = l10n.enterCodeInvalid);
      return;
    }

    setState(() => _submitting = true);
    final rooms = ref.read(groupControllerProvider).discoveredRooms;
    final match = _exactMatch(code, rooms);
    Navigator.pop(context);
    await widget.onJoin(code, match);
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final discovered = ref.watch(groupControllerProvider).discoveredRooms;
    final suggestions = _filteredRooms(discovered);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          CrowdTokens.gutter,
          CrowdTokens.s16,
          CrowdTokens.gutter,
          CrowdTokens.s24 + viewInsets,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.enterCodeTitle,
                    style: CrowdTokens.pageTitle.copyWith(color: t.text),
                  ),
                ),
                Semantics(
                  button: true,
                  label: MaterialLocalizations.of(context).closeButtonTooltip,
                  child: InkResponse(
                    onTap: () => Navigator.pop(context),
                    radius: CrowdTokens.minTarget / 2,
                    child: SizedBox(
                      width: CrowdTokens.minTarget,
                      height: CrowdTokens.minTarget,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Icon(
                          Icons.close_rounded,
                          size: 24,
                          color: t.text,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: CrowdTokens.s12),
            Builder(
              builder: (context) {
                final radius = BorderRadius.circular(CrowdTokens.r12);
                final borderColor = _errorText != null
                    ? t.statusError
                    : t.optionCard;
                final border = OutlineInputBorder(
                  borderRadius: radius,
                  borderSide: BorderSide(color: borderColor),
                );
                return TextField(
                  controller: _controller,
                  autofocus: true,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.go,
                  cursorColor: t.text,
                  style: CrowdTokens.monoCode.copyWith(color: t.text),
                  decoration: InputDecoration(
                    hintText: l10n.enterCodeHint,
                    hintStyle: CrowdTokens.monoCode.copyWith(
                      color: t.textMuted,
                    ),
                    counterText: '',
                    filled: true,
                    fillColor: Color.lerp(t.bg, t.surface, 0.5),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: CrowdTokens.s16,
                      vertical: CrowdTokens.s12,
                    ),
                    border: border,
                    enabledBorder: border,
                    focusedBorder: border,
                  ),
                  onChanged: (value) {
                    final upper = value.toUpperCase();
                    if (upper != value) {
                      final sel = _controller.selection;
                      _controller.value = _controller.value.copyWith(
                        text: upper,
                        selection: sel.isValid
                            ? TextSelection(
                                baseOffset: sel.baseOffset.clamp(
                                  0,
                                  upper.length,
                                ),
                                extentOffset: sel.extentOffset.clamp(
                                  0,
                                  upper.length,
                                ),
                              )
                            : TextSelection.collapsed(offset: upper.length),
                      );
                    }
                    setState(() {
                      _query = upper;
                      _errorText = null;
                    });
                  },
                  onSubmitted: (_) => _submit(),
                );
              },
            ),
            if (_errorText != null) ...[
              const SizedBox(height: CrowdTokens.s8),
              Text(
                _errorText!,
                style: CrowdTokens.tileMeta.copyWith(color: t.statusError),
              ),
            ],
            if (suggestions.isNotEmpty) ...[
              const SizedBox(height: CrowdTokens.s12),
              SubpageGroup(
                children: [
                  for (final room in suggestions)
                    ShowCard(
                      name: room.name,
                      avatarSeed: room.txtData['avatar'],
                      phonesLabel: l10n.homeNearbyPhones(
                        HomeNearbyController.phonesIn(room),
                      ),
                      onTap: () {
                        final raw = room.roomId.toUpperCase();
                        final code = raw.startsWith('ROOM_')
                            ? raw.substring(5)
                            : raw;
                        Navigator.pop(context);
                        widget.onJoin(code, room);
                      },
                    ),
                ],
              ),
            ],
            const SizedBox(height: CrowdTokens.s16),
            CrowdButton(
              label: l10n.enterCodeJoinCta,
              variant: CrowdButtonVariant.connect,
              busy: _submitting,
              onTap: _submit,
            ),
          ],
        ),
      ),
    );
  }
}

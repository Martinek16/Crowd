import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../l10n/app_localizations.dart';
import '../../common/app_colors.dart';
import '../../common/responsive.dart';
import 'org_event.dart';
import 'org_event_repository.dart';

/// Bottom sheet for editing an existing event's name.
/// Returns the updated [OrgEvent] on success, or null if dismissed.
class EditEventSheet extends StatefulWidget {
  final OrgEvent event;

  const EditEventSheet({super.key, required this.event});

  /// Convenience helper — shows the sheet and returns the result.
  static Future<OrgEvent?> show(BuildContext context, OrgEvent event) {
    return showModalBottomSheet<OrgEvent>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => EditEventSheet(event: event),
    );
  }

  @override
  State<EditEventSheet> createState() => _EditEventSheetState();
}

class _EditEventSheetState extends State<EditEventSheet> {
  late final TextEditingController _nameController;
  final _nameFocusNode = FocusNode();
  bool _saving = false;
  bool _nameError = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.event.name);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nameFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocusNode.dispose();
    super.dispose();
  }

  bool get _hasChanges => _nameController.text.trim() != widget.event.name;

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = true);
      unawaited(HapticFeedback.lightImpact());
      return;
    }
    if (!_hasChanges) {
      Navigator.pop(context);
      return;
    }

    setState(() { _saving = true; _nameError = false; });
    try {
      final updated = await OrgEventRepository.updateEvent(
        widget.event.id,
        name: name,
        icon: widget.event.icon,
      );
      if (mounted) Navigator.pop(context, updated);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).orgSaveFailed),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(
            child: Container(
              margin: EdgeInsets.only(top: context.dp(12)),
              width: context.dp(36),
              height: context.dp(4),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          // Title row
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(24), context.dp(20), context.dp(24), 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.orgRenameEvent,
                    style: TextStyle(
                      fontSize: context.sp(20),
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                  iconSize: context.dp(20),
                  color: AppColors.textHint,
                  padding: EdgeInsets.zero,
                  constraints: BoxConstraints(
                      minWidth: context.dp(36), minHeight: context.dp(36)),
                ),
              ],
            ),
          ),
          SizedBox(height: context.dp(20)),
          // Name field
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.dp(24)),
            child: TextField(
              controller: _nameController,
              focusNode: _nameFocusNode,
              onChanged: (_) {
                if (_nameError) setState(() => _nameError = false);
                setState(() {});
              },
              decoration: InputDecoration(
                labelText: l10n.groupEventName,
                errorText: _nameError ? l10n.orgEnterEventName : null,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(context.dp(12)),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(context.dp(12)),
                  borderSide: const BorderSide(color: AppColors.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(context.dp(12)),
                  borderSide:
                      const BorderSide(color: AppColors.accent, width: 1.5),
                ),
              ),
              textCapitalization: TextCapitalization.words,
              maxLength: 40,
              buildCounter: (_, {required currentLength,
                  required isFocused, maxLength}) => null,
            ),
          ),
          SizedBox(height: context.dp(24)),
          // Save button
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(24), 0,
                context.dp(24), context.dp(16) + bottomPad),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  disabledBackgroundColor:
                      AppColors.accent.withValues(alpha: 0.4),
                  padding: EdgeInsets.symmetric(vertical: context.dp(16)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(context.dp(14)),
                  ),
                ),
                child: _saving
                    ? SizedBox(
                        width: context.dp(20),
                        height: context.dp(20),
                        child: const CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.5,
                        ),
                      )
                    : Text(
                        l10n.orgSave,
                        style: TextStyle(
                          fontSize: context.sp(16),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

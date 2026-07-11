import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../l10n/app_localizations.dart';
import '../../common/app_colors.dart';
import '../../common/app_router.dart';
import '../../common/responsive.dart';
import '../group_mode/org_dash_screen.dart';
import 'edit_event_sheet.dart';
import 'org_event.dart';
import 'org_event_repository.dart';

class MyEventsScreen extends StatefulWidget {
  const MyEventsScreen({super.key});

  @override
  State<MyEventsScreen> createState() => _MyEventsScreenState();
}

class _MyEventsScreenState extends State<MyEventsScreen> {
  List<OrgEvent>? _events;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadEvents();
  }

  Future<void> _loadEvents() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final events = await OrgEventRepository.loadMyEvents();
      if (mounted) setState(() { _events = events; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = AppLocalizations.of(context).orgLoadFailed; });
    }
  }

  Future<void> _openEvent(OrgEvent event) async {
    unawaited(HapticFeedback.selectionClick());
    unawaited(OrgEventRepository.touchEvent(event.id));
    if (!mounted) return;
    await Navigator.of(context).push(appRoute(OrgDashScreen(orgEvent: event)));
    unawaited(_loadEvents());
  }

  Future<void> _createEvent() async {
    final result = await showModalBottomSheet<OrgEvent>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => const _CreateEventSheet(),
    );
    if (result != null && mounted) {
      await _openEvent(result);
    }
  }

@override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildHeader(),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(context.dp(4), context.dp(4), context.dp(16), context.dp(8)),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            color: AppColors.textPrimary,
            iconSize: context.dp(22),
            onPressed: () => Navigator.pop(context),
          ),
          Expanded(
            child: Text(
              l10n.orgMyEvents,
              style: TextStyle(
                fontSize: context.sp(22),
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
                letterSpacing: -0.3,
              ),
            ),
          ),
          GestureDetector(
            onTap: _createEvent,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: context.dp(14),
                vertical: context.dp(8),
              ),
              decoration: BoxDecoration(
                color: AppColors.accent,
                borderRadius: BorderRadius.circular(context.dp(20)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: context.dp(16), color: Colors.white),
                  SizedBox(width: context.dp(4)),
                  Text(
                    l10n.orgNew,
                    style: TextStyle(
                      fontSize: context.sp(13),
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
          color: AppColors.accent,
          strokeWidth: 2,
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: EdgeInsets.all(context.dp(32)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, size: context.dp(44), color: AppColors.textHint),
              SizedBox(height: context.dp(16)),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: context.sp(15), color: AppColors.textSecondary),
              ),
              SizedBox(height: context.dp(20)),
              FilledButton(
                onPressed: _loadEvents,
                style: FilledButton.styleFrom(backgroundColor: AppColors.accent),
                child: Text(AppLocalizations.of(context).actionTryAgain),
              ),
            ],
          ),
        ),
      );
    }

    final events = _events ?? [];
    if (events.isEmpty) return _buildEmptyState();

    return RefreshIndicator(
      onRefresh: _loadEvents,
      color: AppColors.accent,
      backgroundColor: Colors.white,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(
            context.dp(16), context.dp(8), context.dp(16), context.dp(40)),
        itemCount: events.length,
        itemBuilder: (ctx, i) => Padding(
          padding: EdgeInsets.only(bottom: context.dp(10)),
          child: _EventCard(
            event: events[i],
            onTap: () => _openEvent(events[i]),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.dp(40)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: context.dp(72),
              height: context.dp(72),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.08),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.celebration_rounded, size: context.dp(36), color: AppColors.accent),
            ),
            SizedBox(height: context.dp(20)),
            Text(
              l10n.orgNoEventsTitle,
              style: TextStyle(
                fontSize: context.sp(18),
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
                letterSpacing: -0.2,
              ),
            ),
            SizedBox(height: context.dp(8)),
            Text(
              l10n.orgNoEventsBody,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: context.sp(14),
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
            SizedBox(height: context.dp(28)),
            GestureDetector(
              onTap: _createEvent,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: context.dp(24),
                  vertical: context.dp(14),
                ),
                decoration: BoxDecoration(
                  color: AppColors.accent,
                  borderRadius: BorderRadius.circular(context.dp(16)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: context.dp(20), color: Colors.white),
                    SizedBox(width: context.dp(6)),
                    Text(
                      l10n.orgCreateEvent,
                      style: TextStyle(
                        fontSize: context.sp(15),
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// Event Card
// =============================================================================

class _EventCard extends StatefulWidget {
  final OrgEvent event;
  final VoidCallback onTap;

  const _EventCard({
    required this.event,
    required this.onTap,
  });

  @override
  State<_EventCard> createState() => _EventCardState();
}

class _EventCardState extends State<_EventCard> {
  double _scale = 1.0;

  String _formatLastUsed(DateTime? dt, AppLocalizations l10n) {
    if (dt == null) return l10n.orgNeverOpened;
    final diff = DateTime.now().difference(dt);
    if (diff.inDays == 0) return l10n.orgToday;
    if (diff.inDays == 1) return l10n.orgYesterday;
    if (diff.inDays < 7) return l10n.orgDaysAgo(diff.inDays);
    if (diff.inDays < 30) return l10n.orgWeeksAgo((diff.inDays / 7).floor());
    return l10n.orgMonthsAgo((diff.inDays / 30).floor());
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _scale = 0.97),
      onTapCancel: () => setState(() => _scale = 1.0),
      onTap: () {
        setState(() => _scale = 1.0);
        widget.onTap();
      },
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(context.dp(14)),
            border: Border.all(color: AppColors.border),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: context.dp(14),
              vertical: context.dp(11),
            ),
            child: Row(
              children: [
                // Emoji icon
                Container(
                  width: context.dp(40),
                  height: context.dp(40),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.07),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      widget.event.icon,
                      style: TextStyle(fontSize: context.sp(20)),
                    ),
                  ),
                ),
                SizedBox(width: context.dp(12)),
                // Name + meta
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.event.name,
                        style: TextStyle(
                          fontSize: context.sp(16),
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                          letterSpacing: -0.1,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      SizedBox(height: context.dp(4)),
                      Row(
                        children: [
                          Text(
                            widget.event.code,
                            style: TextStyle(
                              fontSize: context.sp(11),
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.6,
                              color: AppColors.accent,
                            ),
                          ),
                          SizedBox(width: context.dp(8)),
                          Container(
                            width: 3,
                            height: 3,
                            decoration: const BoxDecoration(
                              color: AppColors.textHint,
                              shape: BoxShape.circle,
                            ),
                          ),
                          SizedBox(width: context.dp(8)),
                          Text(
                            _formatLastUsed(widget.event.lastOpenedAt,
                                AppLocalizations.of(context)),
                            style: TextStyle(
                              fontSize: context.sp(12),
                              color: AppColors.textHint,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: context.dp(18),
                  color: AppColors.textHint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// Create Event Sheet
// =============================================================================

class _CreateEventSheet extends StatefulWidget {
  const _CreateEventSheet();

  @override
  State<_CreateEventSheet> createState() => _CreateEventSheetState();
}

class _CreateEventSheetState extends State<_CreateEventSheet> {
  final _nameController = TextEditingController();
  final _nameFocusNode = FocusNode();
  bool _creating = false;
  bool _nameError = false;

  @override
  void initState() {
    super.initState();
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

  Future<void> _create() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = true);
      unawaited(HapticFeedback.lightImpact());
      return;
    }

    setState(() { _creating = true; _nameError = false; });

    try {
      final event = await OrgEventRepository.createEvent(
        name: name,
        icon: '🎉',
      );
      if (mounted) Navigator.pop(context, event);
    } catch (e) {
      if (mounted) {
        setState(() => _creating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).orgCreateFailed),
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
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(24), context.dp(20), context.dp(24), 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.orgNewEvent,
                    style: TextStyle(
                      fontSize: context.sp(20),
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.2,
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
          Padding(
            padding: EdgeInsets.symmetric(horizontal: context.dp(24)),
            child: TextField(
              controller: _nameController,
              focusNode: _nameFocusNode,
              onChanged: (_) {
                if (_nameError) setState(() => _nameError = false);
              },
              onSubmitted: (_) => _create(),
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
                  borderSide: const BorderSide(color: AppColors.accent, width: 1.5),
                ),
              ),
              textCapitalization: TextCapitalization.words,
              maxLength: 40,
              buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
            ),
          ),
          SizedBox(height: context.dp(24)),
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(24), 0,
                context.dp(24), context.dp(16) + bottomPad),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _creating ? null : _create,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  disabledBackgroundColor: AppColors.accent.withValues(alpha: 0.4),
                  padding: EdgeInsets.symmetric(vertical: context.dp(16)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(context.dp(14)),
                  ),
                ),
                child: _creating
                    ? SizedBox(
                        width: context.dp(20),
                        height: context.dp(20),
                        child: const CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2.5,
                        ),
                      )
                    : Text(
                        l10n.orgCreateEvent,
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

// =============================================================================
// Event Options Sheet
// =============================================================================

class _EventOptionsSheet extends StatefulWidget {
  final OrgEvent event;
  final VoidCallback onRefresh;

  const _EventOptionsSheet({required this.event, required this.onRefresh});

  @override
  State<_EventOptionsSheet> createState() => _EventOptionsSheetState();
}

class _EventOptionsSheetState extends State<_EventOptionsSheet> {
  bool _deleting = false;
  bool _confirmDelete = false;

  Future<void> _delete() async {
    setState(() => _deleting = true);
    try {
      await OrgEventRepository.deleteEvent(widget.event.id);
      widget.onRefresh();
    } catch (e) {
      if (mounted) {
        setState(() { _deleting = false; _confirmDelete = false; });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).orgDeleteFailed),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(16),
          context.dp(16), context.dp(16) + bottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              margin: EdgeInsets.only(bottom: context.dp(16)),
              width: context.dp(36),
              height: context.dp(4),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          // Event info header
          Padding(
            padding: EdgeInsets.fromLTRB(context.dp(4), 0, context.dp(4), context.dp(16)),
            child: Row(
              children: [
                Container(
                  width: context.dp(44),
                  height: context.dp(44),
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.07),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      widget.event.icon,
                      style: TextStyle(fontSize: context.sp(22)),
                    ),
                  ),
                ),
                SizedBox(width: context.dp(12)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.event.name,
                        style: TextStyle(
                          fontSize: context.sp(16),
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      Text(
                        widget.event.code,
                        style: TextStyle(
                          fontSize: context.sp(11),
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.6,
                          color: AppColors.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          SizedBox(height: context.dp(4)),
          ListTile(
            leading: Icon(
              Icons.edit_outlined,
              color: AppColors.textPrimary,
              size: context.dp(22),
            ),
            title: Text(
              l10n.orgEditEvent,
              style: TextStyle(
                fontSize: context.sp(15),
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w500,
              ),
            ),
            subtitle: Text(
              l10n.orgEditEventDesc,
              style: TextStyle(fontSize: context.sp(12), color: AppColors.textHint),
            ),
            onTap: () async {
              Navigator.pop(context);
              final updated = await EditEventSheet.show(context, widget.event);
              if (updated != null) widget.onRefresh();
            },
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(context.dp(10)),
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          SizedBox(height: context.dp(4)),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 200),
            crossFadeState: _confirmDelete
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: ListTile(
              leading: Icon(
                Icons.delete_outline_rounded,
                color: AppColors.error,
                size: context.dp(22),
              ),
              title: Text(
                l10n.orgDeleteEvent,
                style: TextStyle(
                  fontSize: context.sp(15),
                  color: AppColors.error,
                  fontWeight: FontWeight.w500,
                ),
              ),
              subtitle: Text(
                l10n.orgDeleteEventDesc,
                style: TextStyle(fontSize: context.sp(12), color: AppColors.textHint),
              ),
              onTap: () {
                unawaited(HapticFeedback.mediumImpact());
                setState(() => _confirmDelete = true);
              },
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(context.dp(10)),
              ),
            ),
            secondChild: Padding(
              padding: EdgeInsets.symmetric(
                  vertical: context.dp(8), horizontal: context.dp(4)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.orgDeleteConfirm(widget.event.name),
                    style: TextStyle(
                      fontSize: context.sp(14),
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: context.dp(12)),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _deleting
                              ? null
                              : () => setState(() => _confirmDelete = false),
                          style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.symmetric(vertical: context.dp(13)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(context.dp(12)),
                            ),
                            side: const BorderSide(color: AppColors.border),
                          ),
                          child: Text(
                            l10n.actionCancel,
                            style: TextStyle(
                              fontSize: context.sp(14),
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: context.dp(10)),
                      Expanded(
                        child: FilledButton(
                          onPressed: _deleting ? null : _delete,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.error,
                            disabledBackgroundColor:
                                AppColors.error.withValues(alpha: 0.5),
                            padding: EdgeInsets.symmetric(vertical: context.dp(13)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(context.dp(12)),
                            ),
                          ),
                          child: _deleting
                              ? SizedBox(
                                  width: context.dp(18),
                                  height: context.dp(18),
                                  child: const CircularProgressIndicator(
                                    color: Colors.white,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  l10n.orgDelete,
                                  style: TextStyle(
                                    fontSize: context.sp(14),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

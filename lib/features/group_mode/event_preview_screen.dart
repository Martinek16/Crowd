import 'package:flutter/material.dart';
import '../../common/responsive.dart';
import 'org_dash_screen.dart';

class EventPreviewScreen extends StatelessWidget {
  final Map<String, dynamic> event;

  const EventPreviewScreen({super.key, required this.event});

  static String _fmt(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    const m = ['Jan','Feb','Mar','Apr','May','Jun',
                'Jul','Aug','Sep','Oct','Nov','Dec'];
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}. ${m[dt.month - 1]} · $hh:$mm';
  }

  static List<Map<String, dynamic>> _notices(dynamic raw) {
    if (raw is! List) return [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final name        = (event['name']        as String?) ?? 'Event';
    final icon        = (event['icon']        as String?) ?? '🎉';
    final description = (event['description'] as String?);
    final venue       = (event['venue']       as String?);
    final city        = (event['city']        as String?);
    final genre       = (event['genre']       as String?);
    final startsAt    = (event['starts_at']   as String?);
    final endsAt      = (event['ends_at']     as String?);
    final lineupRaw   = event['lineup'];
    final lineup      = lineupRaw is List
        ? lineupRaw.whereType<String>().toList()
        : <String>[];
    final notices = _notices(event['notices']);

    const bg         = Color(0xFFF7F4EE);
    const titleColor = Color(0xFF121717);
    const subColor   = Color(0xFF5E6B73);

    final timeStr = startsAt != null
        ? endsAt != null
            ? '${_fmt(startsAt)} – ${_fmt(endsAt).split('·').last.trim()}'
            : _fmt(startsAt)
        : null;

    final hasInfoCard = venue != null || city != null ||
        timeStr != null || (genre != null && genre.isNotEmpty);

    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: Column(
          children: [
            // ── Back button ───────────────────────────────────────────────
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back_ios_new_rounded),
                iconSize: context.dp(20),
                color: titleColor,
              ),
            ),

            // ── Scrollable content ────────────────────────────────────────
            Expanded(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                    context.dp(24), context.dp(4),
                    context.dp(24), context.dp(8)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Icon
                    Text(icon, style: TextStyle(fontSize: context.sp(56))),
                    SizedBox(height: context.dp(12)),

                    // Name
                    Text(
                      name,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: context.sp(26),
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                        height: 1.2,
                      ),
                    ),

                    // Description directly below name
                    if (description != null && description.isNotEmpty) ...[
                      SizedBox(height: context.dp(10)),
                      Text(
                        description,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: context.sp(14),
                          color: subColor,
                          height: 1.45,
                        ),
                      ),
                    ],

                    SizedBox(height: context.dp(24)),

                    // Info rows — plain, no card
                    if (hasInfoCard)
                      Column(
                        children: [
                          if (venue != null || city != null)
                            _MetaRow(
                              icon: Icons.location_on_outlined,
                              text: [venue, city]
                                  .where((s) => s != null && s.isNotEmpty)
                                  .join(', '),
                            ),
                          if (timeStr != null)
                            _MetaRow(
                              icon: Icons.access_time_rounded,
                              text: timeStr,
                            ),
                          if (genre != null && genre.isNotEmpty)
                            _MetaRow(
                              icon: Icons.music_note_rounded,
                              text: genre,
                            ),
                        ],
                      ),

                    // Lineup
                    if (lineup.isNotEmpty) ...[
                      SizedBox(height: context.dp(12)),
                      _InfoCard(
                        children: lineup.asMap().entries.expand((e) => [
                          if (e.key > 0)
                            const Divider(height: 1, indent: 42,
                                color: Color(0x14000000)),
                          _InfoRow(
                            icon: Icons.person_outline_rounded,
                            text: e.value,
                          ),
                        ]).toList(),
                      ),
                    ],

                    // Notices — no label, just pills
                    if (notices.isNotEmpty) ...[
                      SizedBox(height: context.dp(16)),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: context.dp(8),
                          runSpacing: context.dp(8),
                          children: notices.map((n) {
                            final type = (n['type'] as String?) ?? 'info';
                            final text = (n['text'] as String?) ?? '';
                            return _NoticePill(text: text, type: type);
                          }).toList(),
                        ),
                      ),
                    ],

                    SizedBox(height: context.dp(20)),
                  ],
                ),
              ),
            ),

            // ── Bottom button ─────────────────────────────────────────────
            Padding(
              padding: EdgeInsets.fromLTRB(
                  context.dp(20), context.dp(8),
                  context.dp(20), context.dp(20)),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (ctx) => OrgDashScreen(event: event),
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: Size(0, context.dp(54)),
                  ),
                  child: const Text('Open Dashboard'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Sub-widgets ───────────────────────────────────────────────────────────────

class _InfoCard extends StatelessWidget {
  final List<Widget> children;
  const _InfoCard({required this.children});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE5E0D8)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
}

/// Plain meta row — no card, just icon + text
class _MetaRow extends StatelessWidget {
  final IconData icon;
  final String text;
  const _MetaRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(vertical: context.dp(5)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: context.dp(14), color: const Color(0xFF9EABB2)),
            SizedBox(width: context.dp(6)),
            Text(
              text,
              style: TextStyle(
                fontSize: context.sp(13),
                color: const Color(0xFF5E6B73),
              ),
            ),
          ],
        ),
      );
}

/// Card row — used only for lineup
class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String text;
  const _InfoRow({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(
            horizontal: context.dp(16), vertical: context.dp(13)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: context.dp(15), color: const Color(0xFF9EABB2)),
            SizedBox(width: context.dp(10)),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontSize: context.sp(13),
                  color: const Color(0xFF121717),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      );
}

class _NoticePill extends StatelessWidget {
  final String text;
  final String type;

  const _NoticePill({required this.text, required this.type});

  static const _styles = {
    'info':    (bg: Color(0xFFE6F7F0), fg: Color(0xFF1A7A52),
                icon: Icons.info_outline_rounded),
    'warning': (bg: Color(0xFFFFF3E0), fg: Color(0xFFB25E00),
                icon: Icons.warning_amber_rounded),
    'alert':   (bg: Color(0xFFFFEBEB), fg: Color(0xFFB22222),
                icon: Icons.error_outline_rounded),
  };

  @override
  Widget build(BuildContext context) {
    final s = _styles[type] ?? _styles['info']!;
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: context.dp(12), vertical: context.dp(8)),
      decoration: BoxDecoration(
        color: s.bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(s.icon, size: context.dp(13), color: s.fg),
          SizedBox(width: context.dp(6)),
          Text(
            text,
            style: TextStyle(
              fontSize: context.sp(12),
              color: s.fg,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

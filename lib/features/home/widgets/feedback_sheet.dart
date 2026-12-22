import 'dart:async';

import 'package:flutter/material.dart';
import 'package:crowd/l10n/app_localizations.dart';
import '../../../common/crowd_button.dart';
import '../../../common/crowd_tokens.dart';
import '../../../core/supabase_service.dart';
import 'home_pages.dart';

typedef FeedbackSend =
    Future<bool> Function({
      required String message,
      required String appVersion,
      String? sessionId,
      String? contact,
    });

/// The Report page: two fields on the bare canvas and one pinned Send.
///
/// It is the whole page rather than a form some host embeds, because the Send
/// button is pinned to the bottom of the screen and has to live outside the
/// scroll view — a widget that only returns its fields cannot place it there.
///
/// Error feedback is inline (not a SnackBar) so it stays visible above the
/// keyboard. On success the form is replaced by a confirmation and a Done
/// button: [onSent] if provided, otherwise the route is popped.
///
/// [onSend] is injectable for testing; defaults to [SupabaseService.sendFeedback].
class FeedbackForm extends StatefulWidget {
  final String appVersion;
  final String? sessionId;
  final FeedbackSend? onSend;
  final VoidCallback? onSent;
  final bool autofocus;

  const FeedbackForm({
    super.key,
    required this.appVersion,
    this.sessionId,
    this.onSend,
    this.onSent,
    this.autofocus = true,
  });

  @override
  State<FeedbackForm> createState() => _FeedbackFormState();
}

class _FeedbackFormState extends State<FeedbackForm> {
  final _messageController = TextEditingController();
  final _contactController = TextEditingController();
  bool _sending = false;
  bool _sent = false;
  bool _closed = false;
  Timer? _closeTimer;

  /// How long the "sent" confirmation stays before the page closes itself.
  static const _confirmationTime = Duration(milliseconds: 1000);

  /// Null until a send fails, then the reason to show under the fields.
  String? _errorText;

  @override
  void dispose() {
    _closeTimer?.cancel();
    _messageController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  /// Lightweight client-side spam gate so junk never reaches the backend.
  /// Rejects empty-ish, single-character-repeat, and link-stuffed messages.
  bool _looksLikeSpam(String msg) {
    final letters = msg.replaceAll(RegExp(r'[^\p{L}]', unicode: true), '');
    if (letters.length < 4) return true; // needs some real words
    final compact = msg.replaceAll(RegExp(r'\s'), '');
    if (RegExp(r'^(.)\1+$').hasMatch(compact)) return true; // "aaaaaa"
    final links = RegExp(
      r'https?://|www\.',
      caseSensitive: false,
    ).allMatches(msg).length;
    if (links >= 3) return true; // link spam
    return false;
  }

  Future<void> _send() async {
    final l10n = AppLocalizations.of(context);
    final msg = _messageController.text.trim();
    if (msg.isEmpty) return;
    if (_looksLikeSpam(msg)) {
      setState(() => _errorText = l10n.feedbackErrorDetail);
      return;
    }
    // issue-135: optimistic — the thank-you shows at once; a rejected send
    // (not an offline one, which the outbox keeps) brings the form back with
    // the text still in it and the error under it.
    // The keyboard goes away with the form, so the confirmation has the room.
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _sending = true;
      _sent = true;
      _errorText = null;
    });
    final shownAt = DateTime.now();

    final sendFn = widget.onSend ?? SupabaseService.sendFeedback;
    final success = await sendFn(
      message: msg,
      appVersion: widget.appVersion,
      sessionId: widget.sessionId,
      contact: _contactController.text.trim().isEmpty
          ? null
          : _contactController.text.trim(),
    );

    if (!mounted) return;
    setState(() {
      _sending = false;
      _sent = success;
      _errorText = success ? null : l10n.feedbackErrorNetwork;
    });
    if (success) {
      // Back to Home by itself once the confirmation has been readable for
      // a moment (counted from when it appeared, not from the server answer).
      final left = _confirmationTime - DateTime.now().difference(shownAt);
      _closeTimer = Timer(left.isNegative ? Duration.zero : left, _done);
    }
  }

  void _done() {
    if (_closed || !mounted) return;
    _closed = true;
    if (widget.onSent != null) {
      widget.onSent!();
    } else {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = CrowdTokens.of(context);
    final l10n = AppLocalizations.of(context);

    if (_sent) {
      // Same page, the fields replaced by the confirmation. No button: the
      // page closes itself once the send has succeeded.
      return CrowdSubpage(
        title: l10n.homeTileFeedback,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: CrowdTokens.s32),
            child: Center(
              child: Column(
                children: [
                  _DrawnTick(color: t.text),
                  const SizedBox(height: CrowdTokens.s16),
                  Text(
                    l10n.reportSentTitle,
                    style: CrowdTokens.pageTitle.copyWith(color: t.text),
                  ),
                  const SizedBox(height: CrowdTokens.s8),
                  Text(
                    l10n.reportSentBody,
                    textAlign: TextAlign.center,
                    style: CrowdTokens.body.copyWith(color: t.textMuted),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final empty = _messageController.text.trim().isEmpty;
    return CrowdSubpage(
      title: l10n.homeTileFeedback,
      intro: l10n.reportIntro,
      bottomAction: CrowdButton(
        label: l10n.feedbackSend,
        variant: CrowdButtonVariant.primary,
        busy: _sending,
        onTap: empty ? null : _send,
      ),
      children: [
        _field(
          controller: _messageController,
          hint: l10n.feedbackHint,
          minLines: 6,
          maxLines: null,
          autofocus: widget.autofocus,
          keyboardType: TextInputType.multiline,
        ),
        const SizedBox(height: CrowdTokens.s12),
        _field(
          controller: _contactController,
          hint: l10n.feedbackContactHint,
          keyboardType: TextInputType.emailAddress,
        ),
        if (_errorText != null)
          Padding(
            padding: const EdgeInsets.only(top: CrowdTokens.s12),
            child: Text(
              _errorText!,
              style: CrowdTokens.tileMeta.copyWith(color: t.error),
            ),
          ),
      ],
    );
  }

  /// A text box on a quiet raised-neutral surface. Its thin border matches the
  /// Report action and stays identical in both focus states.
  Widget _field({
    required TextEditingController controller,
    required String hint,
    int? maxLines = 1,
    int? minLines,
    bool autofocus = false,
    TextInputType? keyboardType,
  }) {
    final t = CrowdTokens.of(context);
    final radius = BorderRadius.circular(CrowdTokens.r12);
    final border = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: t.optionCard),
    );
    return TextField(
      controller: controller,
      maxLines: maxLines,
      minLines: minLines,
      textAlignVertical: TextAlignVertical.top,
      autofocus: autofocus,
      keyboardType: keyboardType,
      autocorrect: keyboardType != TextInputType.emailAddress,
      // Both fields already clear the keyboard. Flutter's default 20 px
      // scroll padding otherwise nudges the whole form upward when focus moves
      // from the message to the contact field.
      scrollPadding: EdgeInsets.zero,
      textInputAction: maxLines == 1
          ? TextInputAction.done
          : TextInputAction.newline,
      cursorColor: t.text,
      style: CrowdTokens.body.copyWith(color: t.text),
      // The Send button is enabled by the message box being non-empty, and the
      // error clears as soon as the user starts editing again.
      onChanged: (_) => setState(() => _errorText = null),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: CrowdTokens.body.copyWith(color: t.textMuted),
        filled: true,
        fillColor: t.surface,
        contentPadding: const EdgeInsets.all(CrowdTokens.s16),
        border: border,
        enabledBorder: border,
        focusedBorder: border,
      ),
    );
  }
}

/// A circle and a tick that draw themselves once, well inside the second the
/// confirmation stays up. Drawn complete at once when the system asks for
/// reduced motion.
class _DrawnTick extends StatefulWidget {
  const _DrawnTick({required this.color});

  final Color color;

  @override
  State<_DrawnTick> createState() => _DrawnTickState();
}

class _DrawnTickState extends State<_DrawnTick>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 550),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size.square(56),
      painter: _TickPainter(_c, widget.color),
    );
  }
}

class _TickPainter extends CustomPainter {
  _TickPainter(this.progress, this.color) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final v = Curves.easeOutCubic.transform(progress.value);
    // First 60 % of the motion draws the ring, the rest the tick.
    final ring = (v / 0.6).clamp(0.0, 1.0);
    final tick = ((v - 0.6) / 0.4).clamp(0.0, 1.0);
    final r = size.width / 2 - paint.strokeWidth / 2;
    final ringPath = Path()
      ..addArc(
        Rect.fromCircle(center: size.center(Offset.zero), radius: r),
        -1.5708,
        6.28319 * ring,
      );
    canvas.drawPath(ringPath, paint);
    if (tick > 0) {
      final w = size.width;
      final path = Path()
        ..moveTo(w * 0.30, w * 0.52)
        ..lineTo(w * 0.45, w * 0.67)
        ..lineTo(w * 0.72, w * 0.37);
      for (final m in path.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * tick), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) => old.color != color;
}

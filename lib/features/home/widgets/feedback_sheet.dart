import 'package:flutter/material.dart';
import '../../../common/responsive.dart';
import '../../../core/supabase_service.dart';

typedef FeedbackSend = Future<bool> Function({
  required String message,
  required String appVersion,
  String? sessionId,
  String? contact,
});

/// Feedback bottom sheet — standalone modal wrapper around [FeedbackForm].
///
/// [onSend] is injectable for testing; defaults to [SupabaseService.sendFeedback].
class FeedbackSheet extends StatelessWidget {
  final String appVersion;
  final String? sessionId;
  final FeedbackSend? onSend;

  const FeedbackSheet({
    super.key,
    required this.appVersion,
    this.sessionId,
    this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.dp(20), context.dp(20), context.dp(20), context.dp(20) + bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: context.dp(36),
              height: context.dp(4),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          SizedBox(height: context.dp(16)),
          Text(
            'Send feedback',
            style: TextStyle(
              fontSize: context.sp(17),
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: context.dp(12)),
          FeedbackForm(
            appVersion: appVersion,
            sessionId: sessionId,
            onSend: onSend,
          ),
        ],
      ),
    );
  }
}

/// Embeddable feedback form (no handle/title) — reused inside [SettingsSheet].
///
/// Error feedback is shown inline (not via SnackBar) so it works when nested
/// without a local Scaffold ancestor. On success, [onSent] is invoked if
/// provided; otherwise the enclosing route is popped.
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
  bool _hasError = false;
  String _errorText = 'Could not send — check your connection';

  @override
  void dispose() {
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
    final links = RegExp(r'https?://|www\.', caseSensitive: false)
        .allMatches(msg)
        .length;
    if (links >= 3) return true; // link spam
    return false;
  }

  Future<void> _send() async {
    final msg = _messageController.text.trim();
    if (msg.isEmpty) return;
    if (_looksLikeSpam(msg)) {
      setState(() {
        _hasError = true;
        _errorText = 'Please add a little more detail so we can help.';
      });
      return;
    }
    setState(() {
      _sending = true;
      _hasError = false;
      _errorText = 'Could not send — check your connection';
    });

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

    if (success) {
      setState(() { _sending = false; _sent = true; });
      await Future.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      if (widget.onSent != null) {
        widget.onSent!();
      } else {
        Navigator.pop(context);
      }
    } else {
      setState(() { _sending = false; _hasError = true; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _messageController,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          textInputAction: TextInputAction.newline,
          autofocus: widget.autofocus,
          onChanged: (_) => setState(() => _hasError = false),
          style: TextStyle(fontSize: context.sp(14)),
          decoration: InputDecoration(
            labelText: 'Feedback',
            hintText: 'Tell us what happened or what to improve',
            // Pin the label/hint to the top of the tall multiline box instead of
            // vertically centering it while empty and unfocused.
            alignLabelWithHint: true,
            labelStyle: TextStyle(fontSize: context.sp(13)),
            hintStyle: TextStyle(fontSize: context.sp(13)),
            border: const OutlineInputBorder(),
            errorText: _hasError ? _errorText : null,
          ),
        ),
        SizedBox(height: context.dp(10)),
        TextField(
          controller: _contactController,
          keyboardType: TextInputType.emailAddress,
          textCapitalization: TextCapitalization.none,
          autocorrect: false,
          style: TextStyle(fontSize: context.sp(14)),
          decoration: InputDecoration(
            labelText: 'Email or contact',
            labelStyle: TextStyle(fontSize: context.sp(13)),
            border: const OutlineInputBorder(),
          ),
        ),
        SizedBox(height: context.dp(12)),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: (_sending || _messageController.text.trim().isEmpty)
                ? null
                : _send,
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 50),
            ),
            child: _sending
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : Text(_sent ? 'Sent!' : 'Send'),
          ),
        ),
      ],
    );
  }
}

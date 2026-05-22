import 'package:flutter/material.dart';
import '../../../common/responsive.dart';
import '../../../core/supabase_service.dart';

/// Feedback bottom sheet — opened from PrivacySheet.
///
/// [onSend] is injectable for testing; defaults to [SupabaseService.sendFeedback].
/// Error feedback is shown inline (not via SnackBar) so the sheet works correctly
/// when opened as a nested modal bottom sheet without a local Scaffold ancestor.
class FeedbackSheet extends StatefulWidget {
  final String appVersion;
  final String? sessionId;

  final Future<bool> Function({
    required String message,
    required String appVersion,
    String? sessionId,
    String? contact,
  })? onSend;

  const FeedbackSheet({
    super.key,
    required this.appVersion,
    this.sessionId,
    this.onSend,
  });

  @override
  State<FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<FeedbackSheet> {
  final _messageController = TextEditingController();
  final _contactController = TextEditingController();
  bool _sending = false;
  bool _sent = false;
  bool _hasError = false;

  @override
  void dispose() {
    _messageController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final msg = _messageController.text.trim();
    if (msg.isEmpty) return;
    setState(() { _sending = true; _hasError = false; });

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
      if (mounted) Navigator.pop(context);
    } else {
      setState(() { _sending = false; _hasError = true; });
    }
  }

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
          TextField(
            controller: _messageController,
            maxLines: 4,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            autofocus: true,
            onChanged: (_) => setState(() => _hasError = false),
            decoration: InputDecoration(
              hintText: 'Feedback...',
              border: const OutlineInputBorder(),
              errorText: _hasError ? 'Could not send — check your connection' : null,
            ),
          ),
          SizedBox(height: context.dp(10)),
          TextField(
            controller: _contactController,
            keyboardType: TextInputType.emailAddress,
            textCapitalization: TextCapitalization.none,
            autocorrect: false,
            decoration: const InputDecoration(
              hintText: 'Email or contact (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          SizedBox(height: context.dp(12)),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _sending ? null : _send,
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
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../common/responsive.dart';

/// Minimal view shown when microphone permission is missing.
class MicrophonePermissionView extends StatelessWidget {
  final VoidCallback? onRetry;

  const MicrophonePermissionView({super.key, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black,
      child: SafeArea(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.mic_off_rounded, size: context.dp(48), color: Colors.white38),
            SizedBox(height: context.dp(20)),
            Text(
              'Microphone access needed',
              style: TextStyle(
                color: Colors.white,
                fontSize: context.sp(18),
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: context.dp(32)),
            FilledButton(
              onPressed: () async {
                final status = await Permission.microphone.request();
                if (status.isGranted) {
                  onRetry?.call();
                } else if (status.isPermanentlyDenied) {
                  await openAppSettings();
                }
              },
              style: FilledButton.styleFrom(
                padding: EdgeInsets.symmetric(
                  horizontal: context.dp(32),
                  vertical: context.dp(14),
                ),
              ),
              child: const Text('Allow microphone'),
            ),
            SizedBox(height: context.dp(16)),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                'Back',
                style: TextStyle(color: Colors.white38),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

# issue-179: reliability faults for 193

Found by a persona bug hunt on 192; no phone proof for any of them.

- Start right after leaving a show: the old show's dispose switched keep-awake off under the new one. `pushShow` ignores a start while the last show is closing.
- iPhone + Bluetooth speaker: the show's audio session allowed hands-free only, not A2DP. Now `.allowBluetoothA2DP`; the mic stays the phone's own.
- Android: ring and notification volume were kept in memory; a killed app left them at 0. Now in preferences; given back on stop (re-muted on return), destroy and next start.
- Android mic/camera: "permanently denied" is no longer taken on trust, the request is always made.
- Feedback: 10 s timeout on the insert.
- Notification permission: asked only once the phone has been through a show.
- Delete my data: also clears rooms, event names, avatar, learned audio and trace files. The text no longer claims crash reports are deleted.

Left open (needs owner): deleting PostHog statistics and Sentry reports on their servers.

To check on a phone: Bluetooth speaker, Android volumes, Android mic re-prompt.

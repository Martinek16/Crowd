// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get homeStartTitle => 'Start the Show';

  @override
  String get homeStartSubtitle => 'Turn music into color';

  @override
  String get betaSkip => 'Skip for now';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionApply => 'Apply';

  @override
  String get actionDone => 'Done';

  @override
  String get actionExit => 'Exit';

  @override
  String get actionGotIt => 'Got it';

  @override
  String get actionStartShow => 'Start Light Show';

  @override
  String get actionReconnect => 'Reconnect';

  @override
  String get actionConnect => 'Connect';

  @override
  String get actionGoBack => 'Go back';

  @override
  String get actionDismiss => 'Dismiss';

  @override
  String get micAccessNeeded => 'Microphone access needed';

  @override
  String get micAllow => 'Allow microphone';

  @override
  String get startupUpdateTitle => 'Update required';

  @override
  String get startupUpdateBody =>
      'Please update Crowd to the latest version to continue.';

  @override
  String get introMicNote =>
      'We only use your microphone to detect the beat. We never record or share your audio.';

  @override
  String get introFlashNotice =>
      'Bright flashing lights — take care if you are sensitive to light.';

  @override
  String get privacyResetTitle => 'Reset audio learning?';

  @override
  String get privacyResetDone => 'Audio learning reset to defaults.';

  @override
  String get audioLearningTitle => 'Tuned to this phone';

  @override
  String get audioLearningResetWarn =>
      'This permanently clears the tuning learned on this phone. Your next few shows will re-learn from scratch.';

  @override
  String get audioLearningResetCta => 'Reset audio data';

  @override
  String get audioLearningResetConfirm => 'Yes, reset tuning';

  @override
  String get audioLearningCancel => 'Cancel';

  @override
  String get latencyCalTitle => 'Speaker delay';

  @override
  String get latencyCalCta => 'Measure';

  @override
  String get latencyCalRunning => 'Listening… stay quiet for a few seconds.';

  @override
  String get latencyCalNoisy => 'Too much background noise — not saved.';

  @override
  String get latencyCalFailed => 'Measurement failed — try again.';

  @override
  String get settingsSetup => 'Your show';

  @override
  String get settingsColorPalette => 'Color palette';

  @override
  String get settingsFlashNote => 'Uses the flashlight, no colors';

  @override
  String get settingsEffectStyle => 'Effect style';

  @override
  String get settingsOnline => 'Live';

  @override
  String get settingsInviteGuests => 'Invite guests';

  @override
  String get settingsGroupMode => 'Guests';

  @override
  String groupPhonesJoined(int count) {
    return '$count joined';
  }

  @override
  String get paletteCustom => 'Custom';

  @override
  String get settingsEditShow => 'Edit show';

  @override
  String get settingsShowIcon => 'Icon';

  @override
  String get settingsShowIconHint => 'Tap the icon for a new one';

  @override
  String get settingsCustomColors => 'Custom palette';

  @override
  String get settingsColor1 => 'Color 1';

  @override
  String get settingsColor2 => 'Color 2';

  @override
  String get settingsSwapColors => 'Swap colors';

  @override
  String get settingsLightness => 'Lightness';

  @override
  String get settingsAutoContrast => 'Auto contrast';

  @override
  String get settingsCvdWarning => 'Low contrast for color blindness';

  @override
  String get settingsCvdFix => 'Adjust';

  @override
  String get effectBasic => 'Basic';

  @override
  String get effectPulse => 'Pulse';

  @override
  String get effectFlow => 'Flow';

  @override
  String get effectFlash => 'Flash';

  @override
  String get netConnectingBest => 'Connecting to best network…';

  @override
  String get groupPrivateDescOn => 'Join via QR only';

  @override
  String get groupEventName => 'Show name';

  @override
  String get groupInvite => 'Invite';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Joining \"$ssid\" — tap Join on the system prompt';
  }

  @override
  String get qrScanTitle => 'Scan QR Code';

  @override
  String get qrScanHint => 'Point at a group QR code';

  @override
  String get invalidQrTitle => 'Invalid QR code';

  @override
  String get invalidQrBody =>
      'This code doesn\'t belong to a Crowd event.\nScan the QR code provided at the event.';

  @override
  String get eventNoNetworkBody =>
      'No network — connect to the same Wi-Fi as the host, or keep the phones close for offline mode';

  @override
  String get eventErrNotFound => 'Group not found — scan the QR again';

  @override
  String get eventErrFull => 'This group is full';

  @override
  String get eventErrLateJoin => 'Show already started — late join is disabled';

  @override
  String get eventErrQrOnly => 'QR code required — scan the code at the venue';

  @override
  String get eventErrRejected => 'Could not join — tap Connect to try again';

  @override
  String get eventHostNotRespondingNearby =>
      'Host not responding — move closer to the host\'s device';

  @override
  String get eventHostNotRespondingWifi =>
      'Host not responding — make sure both phones are on the same Wi-Fi, or keep them close for offline mode';

  @override
  String get eventFlashWarning =>
      'This show may include flashing lights. Not suitable for photosensitive epilepsy.';

  @override
  String get visSessionAutoClose =>
      'Session will close automatically in 5 minutes (4 h limit).';

  @override
  String get visHostNotFound => 'Host not found';

  @override
  String get visHostDisconnected => 'Host disconnected';

  @override
  String get visTapToExit => 'Tap again to exit';

  @override
  String get visLightTooWarm =>
      'Phone too warm. The light comes back by itself.';

  @override
  String get visTapForStatus => 'Tap 2× for status and exit';

  @override
  String get visHoldToExit => 'Hold to exit';

  @override
  String get visPaused => 'Paused';

  @override
  String get visUntilShowStarts => 'until show starts';

  @override
  String get visHostAdjusting => 'The host is adjusting settings';

  @override
  String get visShowEnded => 'Show ended';

  @override
  String get visStartingSoon => 'Starting soon';

  @override
  String get visHostMayHaveLeft => 'The host may have left the session.';

  @override
  String get visHostOffline => 'They went offline or moved out of range.';

  @override
  String get visNoAudio => 'No audio detected';

  @override
  String get visNoAudioBlocked =>
      'Microphone is blocked. Enable it in Settings.';

  @override
  String get visNoAudioPermission => 'Microphone permission is needed.';

  @override
  String get visNoAudioMicBusy => 'Microphone is being used by another app.';

  @override
  String get visNoAudioPlayMusic =>
      'Play music nearby or move closer to the speaker.';

  @override
  String get visNoAudioTapHide => 'Tap to hide for this session';

  @override
  String get visNoAudioTapRetry => 'Tap to try again';

  @override
  String get visNoAudioTapAllow => 'Tap to allow the microphone';

  @override
  String get visNoAudioTapSettings => 'Tap to open Settings';

  @override
  String get betaConfirmEnableTitle => 'Help improve Crowd?';

  @override
  String get betaConfirmDisableTitle => 'Stop sharing?';

  @override
  String get betaConfirmDisableBody =>
      'Your phone will no longer send anything. That\'s completely fine — you can turn it back on whenever you like.';

  @override
  String get betaConfirmEnableCta => 'Yes, help';

  @override
  String get betaConfirmDisableCta => 'Turn off';

  @override
  String get betaPointData => 'Usage stats sharpen beat detection';

  @override
  String get betaPointPrivate => 'Never your audio, name or location';

  @override
  String get introHostTitle => 'You\'re the host';

  @override
  String get introGuestTitle => 'You\'re in';

  @override
  String get introTapExit => 'Tap the screen twice for status and exit';

  @override
  String get introTapToStart => 'Tap anywhere to start';

  @override
  String get buildUnidentifiedBanner =>
      'Build not identified — telemetry is OFF';

  @override
  String get audioAdvanced => 'Advanced';

  @override
  String audioFactAccuracyMs(int ms) {
    return '±$ms ms';
  }

  @override
  String audioFactTweaksN(int count) {
    return '$count settings tuned';
  }

  @override
  String get audioFactLock => 'Lights on the beat';

  @override
  String get audioLockGood => 'Great';

  @override
  String get audioLockFair => 'OK';

  @override
  String get audioLockWeak => 'Unsteady';

  @override
  String get audioFactsDetail => 'Measurement details';

  @override
  String get audioDetailTones => 'Test tones heard';

  @override
  String get audioDetailRoom => 'Room while measuring';

  @override
  String get audioDetailReported => 'Phone reported';

  @override
  String get audioDetailMeasured => 'Actually measured';

  @override
  String get audioLockNone => 'No show yet';

  @override
  String get audioLockHintNone => 'Shows how your last show went.';

  @override
  String get audioLockHintWeak =>
      'Move closer to the speaker or turn the music up.';

  @override
  String get audioTimingDone => 'Corrected';

  @override
  String get audioTimingHintNone => 'Tap Measure if the lights feel late.';

  @override
  String get audioTimingHintDone =>
      'The lights are shifted to land on the beat.';

  @override
  String get audioLearningHint =>
      'Crowd adjusts itself a little after every show.';

  @override
  String get audioDetailCorrection => 'Delay correction';

  @override
  String get audioDetailScore => 'Beat score, last show';

  @override
  String get audioDetailQuiet => 'quiet enough';

  @override
  String get audioDetailLoud => 'too loud';

  @override
  String get audioWhatMeasure =>
      'Measure plays a few test tones to fix speaker delay.';

  @override
  String get latencyCalOk => 'Measurement successful.';

  @override
  String get latencyCalFailHeadset =>
      'Unplug headphones — the phone’s own speaker is needed.';

  @override
  String get latencyCalFailMusic => 'Stop the music playing on this phone.';

  @override
  String get latencyCalFailVolume => 'Turn the media volume up.';

  @override
  String get latencyCalFailNoise => 'Too loud here — measure somewhere quiet.';

  @override
  String get latencyCalFailNoSignal =>
      'The mic did not hear the speaker — unmute or uncover the phone.';

  @override
  String get latencyCalFailMic => 'Another app is using the microphone.';

  @override
  String get latencyCalFailShow => 'Stop the light show first.';

  @override
  String get feedbackSend => 'Send';

  @override
  String get feedbackHint => 'Describe the problem or your idea…';

  @override
  String get feedbackContactHint => 'Email (optional)';

  @override
  String get homeHeadline => 'One beat.\nEvery light.';

  @override
  String get homeNearbyFind => 'Find shows nearby';

  @override
  String get homeNearbyFindMeta => 'Tap to search';

  @override
  String get homeNearbyNone => 'No shows nearby';

  @override
  String get homeNearbyChoose => 'Tap to choose';

  @override
  String get homeNearbyOffline => 'No network';

  @override
  String get homeNearbyOfflineMeta => 'Turn on Wi-Fi to find shows';

  @override
  String get nearbySheetTitle => 'Shows nearby';

  @override
  String get homeTileFeedback => 'Feedback';

  @override
  String get homeTileAudio => 'Audio';

  @override
  String get homeTileSettings => 'Settings';

  @override
  String get homeTileFollow => 'Follow us';

  @override
  String get settingsDeleteData => 'Delete my data';

  @override
  String get settingsBetaTitle => 'Help make Crowd better';

  @override
  String get settingsBetaBody =>
      'Anonymous data from your shows helps us improve Crowd.';

  @override
  String get settingsBetaNote =>
      'Sound is never recorded. The data is stored under a random ID, not your name. You can turn this off at any time.';

  @override
  String get settingsSectionShow => 'Light show';

  @override
  String get settingsSectionGeneral => 'General';

  @override
  String get settingsDeleteBody =>
      'Deletes the session logs tied to this phone and what the app remembers about your shows, and turns sharing off. Usage statistics and crash reports already sent to our providers stay.';

  @override
  String get settingsDeleteConfirmCta => 'Delete permanently';

  @override
  String get settingsDeleteSuccess => 'Your data has been deleted.';

  @override
  String get settingsDeleteFailed =>
      'Could not delete right now. Check your connection and try again.';

  @override
  String get homeTileWebsite => 'Website';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get settingsTerms => 'Terms of use';

  @override
  String get settingsLicenses => 'Licences';

  @override
  String get settingsAbout => 'About';

  @override
  String get aboutTagline => 'Turns every phone into part of the light show.';

  @override
  String get aboutPrivacy => 'Privacy policy';

  @override
  String get aboutLicences => 'Open-source licences';

  @override
  String get aboutContact => 'Contact';

  @override
  String get aboutEmail => 'E-mail';

  @override
  String get aboutEmailCopied => 'Email address copied';

  @override
  String get feedbackErrorNetwork =>
      'Could not send — check your connection and try again.';

  @override
  String get feedbackErrorDetail => 'Please add a bit more detail.';

  @override
  String get betaPointFix => 'Crash reports help us fix bugs faster';

  @override
  String get betaPointOff => 'Switch it off whenever you like';

  @override
  String get reportIntro => 'Found a bug or have an idea? Tell us.';

  @override
  String get reportSentBody => 'Your feedback is on its way. Thank you!';

  @override
  String get reportSentTitle => 'Sent';

  @override
  String get reportDone => 'Done';

  @override
  String get audioIntro =>
      'How well the lights follow the music on this phone.';

  @override
  String get audioPageTitle => 'Phone audio';

  @override
  String get audioResetTitle => 'Reset audio data?';

  @override
  String get audioResetConfirm => 'Reset';

  @override
  String get audioShowsTitle => 'Shows so far';

  @override
  String get audioShowsHint =>
      'Crowd adjusts itself a little after every show.';

  @override
  String get audioResetBody =>
      'Clears what this phone learned. Data already sent to us stays; delete it in Settings.';

  @override
  String get audioMeasureTitle => 'Measure speaker delay';

  @override
  String get audioMeasureBody =>
      'Plays a few clicks to find your speaker\'s delay. Needs a quiet room, no headphones, no music.';

  @override
  String get audioMeasureStart => 'Start';

  @override
  String get audioAdvPhone => 'Phone';

  @override
  String get audioAdvModel => 'Model';

  @override
  String get audioAdvMic => 'Microphone';

  @override
  String get audioAdvScreen => 'Screen';

  @override
  String get audioAdvClass => 'Performance';

  @override
  String get audioStatusNone => 'Not yet';

  @override
  String get audioTimingNone => 'Not measured';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count devices',
      one: '1 device',
    );
    return '$_temp0';
  }

  @override
  String audioStatusLearned(int count) {
    return 'After $count shows';
  }

  @override
  String audioTimingMs(int ms) {
    return '$ms ms';
  }

  @override
  String get groupPublicLabel => 'Group show';

  @override
  String get groupPublicOnSub => 'Phones nearby see it and can join';

  @override
  String get groupInvertLabel => 'Half opposite';

  @override
  String get groupInvertOffSub => 'All phones shine the same';

  @override
  String get groupInvertOnSub => 'Half the phones shine the other colour';

  @override
  String groupPhonesJoinedOf(int count, int max) {
    return '$count/$max joined';
  }

  @override
  String get netConnectionTitle => 'Connection';

  @override
  String get netTierChecking => 'Checking…';

  @override
  String get netTierExcellent => 'Excellent';

  @override
  String get netTierGood => 'Good';

  @override
  String get netTierPoor => 'Weak';

  @override
  String get netTierOffline => 'No connection';

  @override
  String netTierCapacity(int max) {
    return 'Up to $max guests';
  }

  @override
  String netExplainExcellent(int max) {
    return 'The connection is excellent: phones on the same network find each other, so up to $max guests can join.';
  }

  @override
  String get netDoExcellent =>
      'Put everyone on the same network and as close to the router as you can. The closer the phones, the steadier it is.';

  @override
  String netExplainGood(int max) {
    return 'The connection is good: nearby Android phones link up directly, without a network. A phone holds only so many direct links, so up to $max guests can join.';
  }

  @override
  String netExplainPoor(int max) {
    return 'The connection is weak: nearby Android phones link up directly, but slowly, and every extra phone slows it more. So up to $max guests can join.';
  }

  @override
  String get netDoLink =>
      'For more guests, put all phones on the same network. Keep the phones as close together as you can.';

  @override
  String get netExplainOfflineIos =>
      'This iPhone can\'t find other phones right now, so nobody can join. The show on this phone still works.';

  @override
  String get netDoOfflineIos =>
      'Put all phones on the same network: at home, at the venue or on one phone\'s hotspot.';

  @override
  String get netExplainOfflineAndroid =>
      'This phone can\'t find other phones right now, so nobody can join. The show on this phone still works.';

  @override
  String get netDoOfflineAndroid =>
      'If you see a Turn on button, tap it and flip the switch; you don\'t need to connect to anything. Otherwise put all phones on the same network.';

  @override
  String get netImproveTitle => 'Make it better';

  @override
  String get netHeadChecking => 'Checking connection…';

  @override
  String get netHeadExcellent => 'Excellent connection';

  @override
  String get netHeadGood => 'Good connection';

  @override
  String get netHeadPoor => 'Weak connection';

  @override
  String get netHeadOffline => 'No connection';

  @override
  String get eventErrNanWifiOff =>
      'Turn on Wi-Fi for direct sync (no router needed).';

  @override
  String get eventErrHotspotUnavailable =>
      'Cannot create a hotspot for guests without Wi-Fi. Turn on Wi-Fi (no router needed) and try again.';

  @override
  String get startupUpdateOpenStore => 'Update now';

  @override
  String get permissionCameraTitle => 'Camera access needed';

  @override
  String get permissionCameraBody =>
      'Crowd needs camera access to scan event QR codes. Enable it in Settings.';

  @override
  String get permissionNearbyTitle => 'Nearby devices needed';

  @override
  String get permissionNearbyBody =>
      'Crowd uses Nearby devices and Bluetooth to find and sync with phones around you. Enable it in Settings.';

  @override
  String get actionOpenSettings => 'Open Settings';

  @override
  String get settingsFlashComfort =>
      'Comfort mode: the flashlight blinks slowly.';

  @override
  String get settingsFlashNoHardware => 'No flashlight on this device';

  @override
  String get errorSurfaceTitle => 'Something stopped';

  @override
  String get errorSurfaceBody => 'Return or reopen Crowd to continue.';

  @override
  String get connFixRadioTitle => 'Let other phones find you';

  @override
  String get connFixRadioBody =>
      'Tap Turn on, then flip the switch in the window that opens. You don\'t need to choose anything else.';

  @override
  String get connFixRadioAction => 'Turn on';

  @override
  String get actionNotNow => 'Not now';

  @override
  String get connFixSameTitle => 'Phones can\'t see each other yet';

  @override
  String get connFixSameBody =>
      'Put every phone on the same network: at home, at the venue, or turn on the hotspot on one phone and join it from the others.';

  @override
  String get connFixSameBodyIos =>
      'An iPhone finds other phones only through a shared network. Open Settings on every phone and pick the same one: at home, at the venue, or one phone\'s hotspot.';

  @override
  String get dndPromptTitle => 'No interruptions during the show';

  @override
  String get dndPromptBody =>
      'Crowd can silence calls and notifications while the lights run, and turn them back on afterwards. Tap Allow, then switch Crowd on in the list.';

  @override
  String get dndPromptAllow => 'Allow';

  @override
  String get homeNearbyNoPhones => 'Can\'t see other phones';

  @override
  String get homeNearbyHowTo => 'Tap to see what to do';

  @override
  String get betaConfirmEnableBody =>
      'Your phone will send us anonymous info when something goes wrong and which features you use — so we can fix problems and make the lights follow the music better. We never hear your audio and never know who you are.';

  @override
  String get notifReminderTitle => 'Crowd.';

  @override
  String get notifReminderBody1 => 'Tonight’s crowd needs a light.';

  @override
  String get notifReminderBody2 => 'One beat. Every light.';

  @override
  String get notifReminderBody3 => 'Going out tonight? Bring the lights.';

  @override
  String get notifChannelName => 'Daily reminder';

  @override
  String get notifChannelDesc =>
      'Short evening reminder before tonight’s show.';

  @override
  String get iosShowDndTip =>
      'Turn on **Do Not Disturb** or **Airplane Mode** so notifications don\'t interrupt the show.';

  @override
  String get preJoinCta => 'Join show';

  @override
  String get hostLeaveTitle => 'Show is still live';

  @override
  String hostLeaveBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count guests are connected.',
      one: '1 guest is connected.',
    );
    return '$_temp0';
  }

  @override
  String get hostLeaveKeepLive => 'Keep live in background';

  @override
  String get hostLeaveEndShow => 'End show';

  @override
  String get guestLimitTitle => 'Guest limit';

  @override
  String guestLimitSub(int max) {
    return 'Safe limit for this connection: up to $max guests.';
  }

  @override
  String get homeReturnToShow => 'Return to your show';

  @override
  String get homeNearbyNoneCalm => 'No shows yet';

  @override
  String homeNearbyRejoin(String name) {
    return 'Back to $name';
  }

  @override
  String get homeNearbyRejoinMeta => 'Tap to rejoin';

  @override
  String homeNearbyManyCount(int count) {
    return '$count shows nearby';
  }

  @override
  String get shareLink => 'Share link';

  @override
  String defaultEventName(String code) {
    return 'Party $code';
  }

  @override
  String get settingsSafety => 'Comfort mode';

  @override
  String get settingsTorch => 'Allow flashlight';

  @override
  String get settingsBetaPoint1 => 'Better beat detection';

  @override
  String get settingsBetaPoint2 => 'Smoother lights on every phone';

  @override
  String get settingsBetaPoint3 => 'Fewer crashes';

  @override
  String get settingsBetaNever =>
      '* Never sent: sound, personal data or location.';

  @override
  String get safetyIntro => 'Adapt the show to how you feel.';

  @override
  String get carefulTitle => 'Turn on comfort mode';

  @override
  String get carefulBody => 'Calmer colour changes; Flash blinks slowly.';

  @override
  String get safetyNotSafe =>
      'Flashing light can trigger seizures in some people, even in this mode.';

  @override
  String get safetyUnwell =>
      'If you have ever had one, ask a doctor before using Crowd. If you feel dizzy or unwell, stop and look away.';

  @override
  String get homeNearbyWaiting => 'Waiting for a show';

  @override
  String get homeNearbyWaitingMeta => 'It shows up here by itself';

  @override
  String get demoShowNoConnect =>
      'This is a demo show, there is nothing to connect to.';

  @override
  String get homeNearbyTitle => 'Join a show';

  @override
  String get homeNearbyNoneYet => 'None nearby yet';

  @override
  String homeNearbyManyShort(int count) {
    return '$count nearby';
  }

  @override
  String get comfortLightTitle => 'Softer light';

  @override
  String get comfortLightBody => 'The screen is dimmer and warmer';

  @override
  String get comfortMotionTitle => 'No moving patterns';

  @override
  String get comfortMotionBody => 'Calm colour instead of rings and waves';

  @override
  String get comfortColoursTitle => 'Clearer colours';

  @override
  String get comfortColoursBody => 'Colours that look clearly different';
}

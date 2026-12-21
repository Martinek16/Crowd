// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get homeTaglinePrefix => 'Turn your phone into a ';

  @override
  String get homeTaglineHighlight => 'light show';

  @override
  String get homeWorksOffline => 'WORKS OFFLINE';

  @override
  String get homeNoLogin => 'NO LOGIN';

  @override
  String get settingsAndPrivacy => 'Options';

  @override
  String get joinGroupTitle => 'Join Group';

  @override
  String get joinGroupSubtitle => 'Sync to a friend\'s show';

  @override
  String get homeStartTitle => 'Start the Show';

  @override
  String get homeStartSubtitle => 'Turn music into color';

  @override
  String get usernameChooseTitle => 'Choose a username';

  @override
  String get usernameChooseSubtitle =>
      'Use the same username on any device to access your events.';

  @override
  String get usernameErrMin => 'Min 3 characters';

  @override
  String get usernameErrMax => 'Max 20 characters';

  @override
  String get usernameErrChars => 'Letters, numbers and _ only';

  @override
  String get usernameErrNotFound =>
      'Username not found. Contact support to get access.';

  @override
  String get actionContinue => 'Continue';

  @override
  String get betaTitle => 'Join the Beta Programme';

  @override
  String get betaInfoDevice => 'Device model and OS version';

  @override
  String get betaInfoNetwork => 'Network type (Wi-Fi / NAN / BLE)';

  @override
  String get betaInfoPerformance => 'App performance and sync quality';

  @override
  String get betaInfoNoPersonal =>
      'No contacts, personal identifiers, or usage history';

  @override
  String get betaJoin => 'Join Beta';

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
  String get actionTryAgain => 'Try Again';

  @override
  String get actionStartShow => 'Start Light Show';

  @override
  String get actionReconnect => 'Reconnect';

  @override
  String get actionConnect => 'Connect';

  @override
  String get actionSkip => 'Skip';

  @override
  String get actionSend => 'Send';

  @override
  String get actionGoBack => 'Go back';

  @override
  String get actionDismiss => 'Dismiss';

  @override
  String get actionCopy => 'Copy';

  @override
  String get micAccessNeeded => 'Microphone access needed';

  @override
  String get micAllow => 'Allow microphone';

  @override
  String get orgMyEvents => 'My Events';

  @override
  String get orgNew => 'New';

  @override
  String get orgNoEventsTitle => 'No events yet';

  @override
  String get orgNoEventsBody =>
      'Create your first event and take control of your light show.';

  @override
  String get orgCreateEvent => 'Create event';

  @override
  String get orgNewEvent => 'New event';

  @override
  String get orgRenameEvent => 'Rename event';

  @override
  String get orgEnterEventName => 'Enter an event name';

  @override
  String get orgEditEvent => 'Edit event';

  @override
  String get orgEditEventDesc => 'Change name or icon';

  @override
  String get orgDeleteEvent => 'Delete event';

  @override
  String get orgDeleteEventDesc =>
      'Permanently removes the event and all its data';

  @override
  String orgDeleteConfirm(String name) {
    return 'Delete \"$name\"?';
  }

  @override
  String get orgDelete => 'Delete';

  @override
  String get orgSave => 'Save';

  @override
  String get orgLoadFailed => 'Failed to load events.';

  @override
  String get orgCreateFailed =>
      'Failed to create event. Check your internet connection.';

  @override
  String get orgSaveFailed => 'Failed to save changes. Check your connection.';

  @override
  String get orgDeleteFailed => 'Failed to delete event.';

  @override
  String get orgNeverOpened => 'Never opened';

  @override
  String get orgToday => 'Today';

  @override
  String get orgYesterday => 'Yesterday';

  @override
  String orgDaysAgo(int n) {
    return '${n}d ago';
  }

  @override
  String orgWeeksAgo(int n) {
    return '${n}w ago';
  }

  @override
  String orgMonthsAgo(int n) {
    return '${n}mo ago';
  }

  @override
  String get commonLive => 'LIVE';

  @override
  String get commonDemo => 'DEMO';

  @override
  String get startupUpdateTitle => 'Update required';

  @override
  String get startupUpdateBody =>
      'Please update Crowd to the latest version to continue.';

  @override
  String get startupUpdateAction => 'I updated, continue';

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
  String get audioLearningWhatTitle => 'What it is';

  @override
  String get audioLearningWhatBody =>
      'Every phone\'s microphone hears music a little differently. Crowd learns how yours responds and adapts its beat detection to match — so the show feels tighter on your device specifically.';

  @override
  String get audioLearningHowTitle => 'How it works';

  @override
  String get audioLearningHowBody =>
      'After each show, Crowd reviews how well the lights tracked the music and gently nudges its own audio settings. This happens entirely on your phone — no audio is recorded or kept, and nothing is ever uploaded.';

  @override
  String get audioLearningWhenTitle => 'When to reset';

  @override
  String get audioLearningWhenBody =>
      'If the lights ever feel off-beat — for example after using the app in a very different room or with a new sound system — reset the tuning to clear what was learned and start fresh.';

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
  String get settingsVersionDate => 'June 2026';

  @override
  String get settingsSetup => 'Your show';

  @override
  String get settingsColorPalette => 'Color palette';

  @override
  String get settingsFlashNote => 'Uses the flashlight, no colors';

  @override
  String get settingsEffectStyle => 'Effect style';

  @override
  String get settingsStarting => 'Starting…';

  @override
  String get settingsOnline => 'Live';

  @override
  String get settingsInviteGuests => 'Invite guests';

  @override
  String get settingsGroupMode => 'Guests';

  @override
  String get settingsHostGroup => 'Let others join';

  @override
  String get settingsJoinCode => 'Join code';

  @override
  String get groupVisibleNearby => 'Visible nearby';

  @override
  String get groupQrOnly => 'QR only';

  @override
  String get groupSharingOff => 'Off';

  @override
  String get groupLetOthersJoinSub => 'Other phones can join this show';

  @override
  String groupPhonesJoined(int count) {
    return '$count joined';
  }

  @override
  String get groupOnlyYourPhone => 'Only your phone';

  @override
  String get paletteCustom => 'Custom';

  @override
  String get settingsEditShow => 'Edit show';

  @override
  String get settingsShowIcon => 'Icon';

  @override
  String get settingsShowIconHint => 'Tap the icon for a new one';

  @override
  String get groupVisibleNearbyLabel => 'Visible to people nearby';

  @override
  String get groupVisibleNearbySub => 'Anyone nearby can join';

  @override
  String get groupQrOnlySub => 'Only via QR code';

  @override
  String get groupStatusStarting => 'Starting…';

  @override
  String get groupStatusLiveWifi => 'Live · On Wi-Fi';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'Live · On Wi-Fi: $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'Live · Direct Wi-Fi';

  @override
  String get groupStatusLiveNoNetwork => 'Live · No network';

  @override
  String get groupPrivateShort => 'Private';

  @override
  String get groupPrivateHiddenDesc => 'Hidden from nearby · join by QR only';

  @override
  String groupJoinedOf(int joined, int max) {
    return '$joined/$max joined';
  }

  @override
  String groupUpToOnWifi(int count) {
    return 'Up to $count on Wi-Fi';
  }

  @override
  String get groupCodeCopied => 'Code copied';

  @override
  String get actionShare => 'Share';

  @override
  String get settingsConfigureNameGuest => 'Configure name and guest settings';

  @override
  String get settingsCustomColors => 'Custom palette';

  @override
  String get settingsColor1 => 'Color 1';

  @override
  String get settingsColor2 => 'Color 2';

  @override
  String get settingsSwapColors => 'Swap colors';

  @override
  String get settingsColorsMustDiffer => 'Pick two clearly different colors';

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
  String get shareBody => 'Join my Crowd light show!';

  @override
  String get shareSubject => 'Crowd light show';

  @override
  String get netWifi => 'Wi-Fi';

  @override
  String get netWifiBody =>
      'Every phone syncs over your Wi-Fi, so the whole light show stays perfectly in time. Guests can join from anywhere on the same network — no internet required.';

  @override
  String get netNanTitle => 'No router — direct sync';

  @override
  String get netNanBody =>
      'No Wi-Fi router needed — phones link directly to one another. It works anywhere, though range and the number of guests are more limited.';

  @override
  String get netOfflineTitle => 'No network';

  @override
  String get netOfflineBody =>
      'No network was found, so nearby phones can\'t see this one yet. You can still run a solo light show on this device.';

  @override
  String get netHowLabel => 'How it works';

  @override
  String get netImproveLabel => 'Connect more';

  @override
  String get netNanImprove =>
      'Put every phone on the same Wi-Fi — even one without internet — to reach the whole room and welcome more guests.';

  @override
  String get netOfflineImprove =>
      'Turn on Wi-Fi and join a network so phones can find each other. On Android, you can also host nearby phones with Wi-Fi off.';

  @override
  String get capUpTo20 => 'Up to 20 guests';

  @override
  String get capUpTo8 => 'Up to 8 guests';

  @override
  String capUpToGuests(int count) {
    return 'Up to $count guests';
  }

  @override
  String get capSoloOnly => 'Solo only';

  @override
  String get groupCapacity => 'Capacity';

  @override
  String get netConnectingBest => 'Connecting to best network…';

  @override
  String get netWifiConnected => 'Wi-Fi connected';

  @override
  String get netNoRouterP2p => 'No router — direct sync';

  @override
  String get netNoNetworkDetected => 'No network detected';

  @override
  String get groupMaxGuests => 'Max guests';

  @override
  String groupConnected(int count) {
    return '$count connected';
  }

  @override
  String get groupLimitJoin => 'Limit how many can join';

  @override
  String get groupSecurity => 'Security';

  @override
  String get groupPrivateEvent => 'Private show';

  @override
  String get groupPrivateDescOn => 'Join via QR or code only';

  @override
  String get groupPrivateDescOff => 'Visible to everyone nearby';

  @override
  String get groupLockPin => 'Lock with PIN';

  @override
  String get groupLockPinDescOn => 'Guests need a 4-digit PIN';

  @override
  String get groupLockPinDescOff => 'Anyone with the code can join';

  @override
  String get groupEnterPinError => 'Enter a 4-digit PIN';

  @override
  String get groupSetup => 'Group Setup';

  @override
  String get groupEventName => 'Show name';

  @override
  String get groupInvite => 'Invite';

  @override
  String get groupShowQr => 'Show QR code';

  @override
  String get groupShowQrDesc => 'Tap to open — scan to join instantly';

  @override
  String get groupInviteFriends => 'Invite friends';

  @override
  String get groupInviteFriendsDesc => 'Scan to join · tap to share';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Joining \"$ssid\" — tap Join on the system prompt';
  }

  @override
  String get groupModeJoinTitle => 'Join Group';

  @override
  String get groupModeSearchHint => 'Enter group name or code';

  @override
  String get groupModeNoWifiSearching =>
      'No Wi-Fi — searching nearby devices directly';

  @override
  String get groupModeLiveEvents => 'Live events';

  @override
  String get groupModeNoMatching => 'No matching groups';

  @override
  String get groupModeNoGroups => 'No groups found';

  @override
  String get groupModeTryDifferent => 'Try a different name or enter a code';

  @override
  String get groupModePullRefresh =>
      'Pull down to refresh or enter a code above';

  @override
  String get groupModeHideSearch => 'Hide search';

  @override
  String get groupModeSearchScan => 'Search or scan code';

  @override
  String get qrScanTitle => 'Scan QR Code';

  @override
  String get qrScanHint => 'Point at a group QR code';

  @override
  String get qrScanChecking => 'Checking…';

  @override
  String get qrScanNotFound =>
      'This group isn\'t live — check the code or try again';

  @override
  String get qrScanTryAnyway => 'Try anyway';

  @override
  String get invalidQrTitle => 'Invalid QR code';

  @override
  String get invalidQrBody =>
      'This code doesn\'t belong to a Crowd event.\nScan the QR code provided at the event.';

  @override
  String get groupCardRecent => 'RECENT';

  @override
  String get groupCardPrivate => 'PRIVATE';

  @override
  String get eventNoNetworkBody =>
      'No network — connect to the same Wi-Fi as the host, or keep the phones close for offline mode';

  @override
  String get eventErrWrongPin => 'Incorrect PIN — try again';

  @override
  String get eventErrNotFound => 'Group not found — check the code';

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
  String get eventJoiningByCode => 'Joining by code';

  @override
  String get eventPinRequired => 'PIN required';

  @override
  String get eventEnterPin => 'Enter the 4-digit PIN';

  @override
  String get eventOrganizedBadge => 'ORGANIZED EVENT';

  @override
  String eventMembersListening(String count) {
    return '$count listening';
  }

  @override
  String get eventDetailConnection => 'Connection';

  @override
  String get eventDetailGuests => 'Guests';

  @override
  String get eventDetailAccess => 'Access';

  @override
  String get eventConnManualCode => 'Manual code';

  @override
  String get eventConnUnknown => 'Unknown';

  @override
  String get eventConnNearbyShort => 'Nearby';

  @override
  String get eventConnLimitedShort => 'Limited';

  @override
  String get eventConnTypeOnJoin => 'Connection type determined on join';

  @override
  String get eventConnTriesWifi => 'App tries Wi-Fi first, then nearby';

  @override
  String get eventConnUseJoinScreen =>
      'Use the Join screen to auto-discover the room for a smoother connection';

  @override
  String get eventConnNearby => 'Nearby (Wi-Fi Aware)';

  @override
  String get eventConnLimitedCapacity => 'Limited capacity';

  @override
  String get eventConnDirectDevice =>
      'Direct device-to-device · no router needed';

  @override
  String get eventConnRange30 => 'Range up to ~30 m · same as Wi-Fi';

  @override
  String get eventConnBestGroups30 => 'Best for groups up to ~30 devices';

  @override
  String get eventConnJoinSameWifi =>
      'Join the same Wi-Fi network for up to ~100 guests';

  @override
  String get eventConnKeepForeground =>
      'Keep app in foreground during the show';

  @override
  String get eventConnWifiNetwork => 'Wi-Fi network';

  @override
  String get eventConnOptimal => 'Optimal';

  @override
  String get eventConnSameLocalNet => 'Same local network as the host';

  @override
  String get eventConnSupports100 => 'Supports up to ~100 guests';

  @override
  String get eventConnBestSync => 'Best sync quality and range';

  @override
  String get eventConnCurrent => 'Current';

  @override
  String get eventConnBestType =>
      'You\'re on the best connection type. Keep the app in the foreground during the show.';

  @override
  String get eventConnHowToImprove => 'How to improve';

  @override
  String get visSessionAutoClose =>
      'Session will close automatically in 5 minutes (4 h limit).';

  @override
  String get visHostNotFound => 'Host not found';

  @override
  String get visHostDisconnected => 'Host disconnected';

  @override
  String get visSwipeToChange => 'Swipe to change';

  @override
  String get visTapToExit => 'Tap 3× to exit';

  @override
  String get visHoldToExit => 'Hold to exit';

  @override
  String get visBeatSyncQuestion => 'How well did the beat sync?';

  @override
  String get visBeatSyncHelp => 'Helps us improve BPM detection';

  @override
  String get visFeedbackHint => 'Anything else? (optional)';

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
  String get visRaffleWinner => 'Winner';

  @override
  String get visIsWinner => 'is the winner!';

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
  String get betaPointHelp =>
      'You\'re testing an early version — and helping shape it';

  @override
  String get betaPointData => 'Usage stats sharpen beat detection';

  @override
  String get betaPointPrivate => 'Never your audio, name or location';

  @override
  String get netWifiImprove =>
      'Keep every phone on the same Wi-Fi and close to the router — that\'s how the most guests stay perfectly in sync.';

  @override
  String get netKeepStrongLabel => 'Keep it strong';

  @override
  String get introHostTitle => 'You\'re the host';

  @override
  String get introGuestTitle => 'You\'re in';

  @override
  String get introSwipeEffect => 'Swipe left or right to change the effect';

  @override
  String get introTapExit => 'Tap the screen 3 times to exit';

  @override
  String get introTapToStart => 'Tap anywhere to start';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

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
  String get audioWhatReset =>
      'Reset clears what this phone learned about hearing music. Use it only if the lights got worse.';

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
  String get feedbackHint => 'What happened? The more detail, the better.';

  @override
  String get feedbackContactHint => 'Email (optional, if you want a reply)';

  @override
  String get homeHeadline => 'One beat.\nEvery light.';

  @override
  String get homeNearbyFind => 'Find shows nearby';

  @override
  String get homeNearbyFindMeta => 'Tap to search';

  @override
  String get homeNearbyNone => 'No shows nearby';

  @override
  String get homeNearbyNoneMeta => 'Tap to search again';

  @override
  String get homeNearbySearching => 'Searching…';

  @override
  String get homeNearbyJoin => 'Tap to join';

  @override
  String get homeNearbyMany => 'Shows nearby';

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
  String get homeTilePrivacy => 'Privacy';

  @override
  String get homeTileSettings => 'Settings';

  @override
  String get homeTileFollow => 'Follow us';

  @override
  String get settingsDarkMode => 'Dark mode';

  @override
  String get settingsDeleteData => 'Delete my data';

  @override
  String get settingsBetaTitle => 'Help make Crowd better';

  @override
  String get settingsBetaBody =>
      'After each show your phone sends us a short, anonymous report on how the lights worked.';

  @override
  String get settingsBetaNote =>
      'Sound is never recorded. The data is stored under a random ID, not your name. You can turn this off at any time.';

  @override
  String get settingsSectionShow => 'Light show';

  @override
  String get settingsSectionGeneral => 'General';

  @override
  String get settingsDeleteBody =>
      'Permanently deletes anonymous session and crash logs linked to this phone and turns off sharing.';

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
  String get settingsPermissions => 'Permissions';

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
  String get settingsMusicBrightness => 'Brightness follows the music';

  @override
  String get settingsTorch => 'Allow flashlight';

  @override
  String get settingsLanguagePhone => 'Phone language';

  @override
  String get homeTileImprove => 'Improve';

  @override
  String get audioLearningLastToday => 'today';

  @override
  String get audioLearningLastYesterday => '1d ago';

  @override
  String get latencyCalGood => 'Measurement complete and saved automatically.';

  @override
  String get feedbackSent => 'Sent';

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
  String get reportIntro => 'Tell us what happened or what to improve.';

  @override
  String get reportSentBody => 'Your feedback is on its way. Thank you!';

  @override
  String get reportDone => 'Done';

  @override
  String get audioIntro =>
      'Crowd tunes itself to your phone. Check beat sync, or measure delay if lights feel late.';

  @override
  String get audioStatusNone => 'Not yet';

  @override
  String get audioTimingNone => 'Not measured';

  @override
  String get latencyCalChecking => 'Getting the phone ready…';

  @override
  String get latencyCalReady => 'Speaker, volume and room all checked.';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count phones',
      one: '1 phone',
    );
    return '$_temp0';
  }

  @override
  String audioLearningLastDaysAgo(Object count) {
    return '${count}d ago';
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
  String audioDetailLine(
    Object db,
    Object kept,
    Object played,
    Object verdict,
  ) {
    return 'Tones heard $kept of $played · room $db dB, $verdict';
  }

  @override
  String audioDetailDelay(Object measured, Object reported) {
    return 'Phone reports $reported ms, really $measured ms';
  }

  @override
  String get groupPublicLabel => 'Public show';

  @override
  String get groupPublicOnSub => 'Phones nearby see it and can join';

  @override
  String get groupInvertLabel => 'Half opposite';

  @override
  String get groupInvertOffSub => 'All phones shine the same';

  @override
  String get groupInvertOnSub => 'Half the phones shine the other colour';

  @override
  String get groupGuestEffectsOffSub => 'Guests show your effect';

  @override
  String get showBrightnessMusicSub => 'Brighter when the music gets louder';

  @override
  String get showBrightnessSteadySub => 'One steady brightness';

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
  String get netExcellentBody =>
      'Phones on the same network as this one find the show by themselves. Some guest networks block this.';

  @override
  String get netGoodBody =>
      'No network needed: phones talk to this one directly. The first few get the fastest link. Android phones nearby only.';

  @override
  String get netPoorBody =>
      'No network needed: phones talk to this one directly, but slowly. Only a few Android phones nearby.';

  @override
  String get netOfflineBody2 =>
      'Other phones can\'t find this one yet. The show still runs on this phone.';

  @override
  String get netImproveTitle => 'Make it better';

  @override
  String get netTipsExcellent => 'Guests use the same network as you.';

  @override
  String get netTipsLink =>
      'For more guests, put every phone on one network: at home, at the venue, or one phone\'s hotspot.\nKeep the phones close to yours.\nAllow “Nearby devices” for Crowd.';

  @override
  String get netTipsOffline =>
      'Put every phone on one network: at home, at the venue, or one phone\'s hotspot.';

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
  String get enterCodeTitle => 'Enter code';

  @override
  String get enterCodeHint => '6-character code';

  @override
  String get enterCodeInvalid => 'Enter a valid 6-character code (A–Z, 2–9).';

  @override
  String get enterCodeJoinCta => 'Join';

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
  String get settingsFlashDisabled => 'Flashlight is turned off in Settings';

  @override
  String get settingsFlashEnable => 'Turn on';

  @override
  String get settingsFlashNoHardware => 'No flashlight on this device';

  @override
  String get errorSurfaceTitle => 'Something stopped';

  @override
  String get errorSurfaceBody => 'Return or reopen Crowd to continue.';

  @override
  String get settingsBrightnessLabel => 'Brightness';

  @override
  String get inviteCodePrefix => 'Code';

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
  String get dndPromptBodyIos =>
      'So nothing pops up over the lights, swipe down from the top-right corner and tap the moon (Do Not Disturb) before the show.';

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
  String get settingsBetaGetBeat => 'Whether the lights followed the beat';

  @override
  String get settingsBetaGetCrash => 'Whether the app froze or closed';

  @override
  String get settingsBetaGetPhone => 'Your phone model and system version';

  @override
  String get settingsBetaNever => 'Never your sound, name or location';

  @override
  String get settingsBetaDeleteAsk => 'Want it deleted? ';

  @override
  String get homeEventName => 'Event name';

  @override
  String get homeEventYours => 'Your event here';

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
  String get settingsTestNotification => 'Test notification (10 s)';

  @override
  String get settingsTestNotificationScheduled =>
      'Notification scheduled in 10 s. Lock your phone to preview.';

  @override
  String get settingsHideNotifications => 'Hide notifications during show';

  @override
  String get iosShowDndTip =>
      'For a clean screen, swipe from top-right and tap Do Not Disturb.';

  @override
  String get settingsIosStageSilence => 'Auto Do Not Disturb (Shortcuts)';

  @override
  String get settingsIosStageSilenceHint =>
      'If alerts still appear, set Settings → Focus → Do Not Disturb → Options → Silence Notifications to Always.';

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
}

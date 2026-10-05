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
  String get betaBody =>
      'Help us improve Crowd by sharing anonymous device and performance data. No personal info — just the stats we need to make the app better for everyone.';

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
  String get orgDashStopBeforeReset =>
      'Stop the event before resetting the join code.';

  @override
  String get orgDashResetTitle => 'Reset join code?';

  @override
  String get orgDashResetBody =>
      'This generates a new 6-character code and QR.\n\nGuests with the old code or QR will no longer be able to join.';

  @override
  String get orgDashResetConfirm => 'Reset code';

  @override
  String get orgDashResetFailed =>
      'Failed to reset code. Check your connection.';

  @override
  String get orgDashSaveNameFailed =>
      'Failed to save name. Check your connection.';

  @override
  String get orgDashMaxPinned => 'Maximum 8 pinned presets. Unpin one first.';

  @override
  String get orgDashPresetRemoved => 'This preset will be removed.';

  @override
  String get orgDashStopShowTitle => 'Stop show?';

  @override
  String orgDashStopShowBody(int guests) {
    return 'The light show will pause for all $guests connected guests. They stay connected.';
  }

  @override
  String get orgDashStopShowHold => 'Hold to stop show';

  @override
  String get orgDashKeepRunning => 'Keep running';

  @override
  String get orgDashLeaveTitle => 'Leave dashboard?';

  @override
  String get orgDashLeaveBody =>
      'You will need to restart the event from the beginning.';

  @override
  String get orgDashLeaveHold => 'Hold to exit';

  @override
  String get orgDashStay => 'Stay';

  @override
  String get orgDashStopEventTitle => 'Stop event?';

  @override
  String orgDashStopEventBodyActive(int guests) {
    return 'This will disconnect all $guests guests immediately.';
  }

  @override
  String get orgDashStopEventBodyIdle =>
      'This will end the event and close the lobby.';

  @override
  String get orgDashStopEventHold => 'Hold to stop event';

  @override
  String get orgDashSettings => 'SETTINGS';

  @override
  String get orgDashShowSettings => 'Show settings';

  @override
  String get orgDashPhaseOffline => 'Offline';

  @override
  String orgDashOnline(int guests) {
    return 'Online · $guests';
  }

  @override
  String get orgDashTabEvent => 'Event';

  @override
  String get orgDashTabShow => 'Show';

  @override
  String get orgDashTabFlow => 'Flow';

  @override
  String get orgDashTabControls => 'Controls';

  @override
  String get orgDashTabAudience => 'Audience';

  @override
  String get orgDashTabAccess => 'Access';

  @override
  String get orgDashTabStatus => 'Status';

  @override
  String get orgDashSettingsTitle => 'Settings';

  @override
  String get orgDashStartingScreen => 'Starting screen';

  @override
  String get orgDashEndingScreen => 'Ending screen';

  @override
  String get orgDashIntermission => 'Intermission';

  @override
  String get orgDashStarting => 'Starting';

  @override
  String get orgDashEndShort => 'End';

  @override
  String get orgDashBlackoutActive => 'Blackout active — tap to restore';

  @override
  String get orgDashBlackout => 'Blackout';

  @override
  String get orgDashBarPresets => 'Presets';

  @override
  String get orgDashBarInteractions => 'Interactions';

  @override
  String get orgDashBarBeat => 'Beat';

  @override
  String get orgDashMessageFallback => 'Message';

  @override
  String get orgDashMicRequired => 'Microphone permission required';

  @override
  String orgDashWaitingToJoin(int count) {
    return 'Waiting to join ($count)';
  }

  @override
  String get orgDashGuest => 'Guest';

  @override
  String get orgDashDeny => 'Deny';

  @override
  String get orgDashAllow => 'Allow';

  @override
  String get orgDashTabEventSub => 'Name, icon & general info';

  @override
  String get orgDashTabShowSub => 'Saved light effect presets';

  @override
  String get orgDashTabFlowSub => 'Event timing & screens';

  @override
  String get orgDashTabControlsSub => 'Show mode & audience interactions';

  @override
  String get orgDashTabAudienceSub => 'Guest permissions & warnings';

  @override
  String get orgDashTabAccessSub => 'Visibility & entry rules';

  @override
  String get orgDashTabStatusSub => 'Live event diagnostics';

  @override
  String get orgDashSaveName => 'Save name';

  @override
  String get orgDashSectionDescription => 'DESCRIPTION';

  @override
  String get orgDashDescriptionHint =>
      'Short tagline shown to guests when they join';

  @override
  String get orgDashSaveDescription => 'Save description';

  @override
  String get orgDashSectionInfo => 'INFO';

  @override
  String get orgDashCodeCopied => 'Code copied to clipboard';

  @override
  String get orgDashJoinCode => 'Join code';

  @override
  String get orgDashTapToCopy => 'Tap to copy';

  @override
  String get orgDashResetJoinCode => 'Reset join code';

  @override
  String get orgDashGeneratesNewCode => 'Generates a new code and QR';

  @override
  String get orgDashSectionVisibility => 'VISIBILITY';

  @override
  String get orgDashPublicEvent => 'Public event';

  @override
  String get orgDashPublicEventSub => 'Visible in public event list';

  @override
  String get orgDashSectionEntry => 'ENTRY';

  @override
  String get orgDashLockEvent => 'Lock event';

  @override
  String get orgDashLockEventSub => 'Require PIN to join';

  @override
  String get orgDashQrOnly => 'QR code only';

  @override
  String get orgDashQrOnlySub => 'Disable text-code join — QR scan required';

  @override
  String get orgDashSectionRules => 'RULES';

  @override
  String get orgDashAllowRejoin => 'Allow re-join';

  @override
  String get orgDashAllowRejoinSub => 'Guests can rejoin after leaving';

  @override
  String get orgDashAutoKick => 'Auto-kick idle';

  @override
  String orgDashAutoKickSub(int minutes) {
    return 'Remove guests inactive for $minutes min';
  }

  @override
  String get orgDashIdleTimeout => 'Idle timeout';

  @override
  String get orgDashIdleTimeoutSub =>
      'Minutes before an inactive guest is removed';

  @override
  String get orgDashSectionJoining => 'JOINING';

  @override
  String get orgDashApproveGuests => 'Approve guests';

  @override
  String get orgDashApproveGuestsSub =>
      'Manually confirm every join request before they enter';

  @override
  String get orgDashLateJoin => 'Late join';

  @override
  String get orgDashLateJoinSub =>
      'Allow guests to join after the show has started';

  @override
  String get orgDashSectionPermissions => 'PERMISSIONS';

  @override
  String get orgDashGuestReactions => 'Guest reactions';

  @override
  String get orgDashGuestReactionsSub =>
      'Guests can send emoji reactions visible to the host';

  @override
  String get orgDashGuestEffects => 'Guest effects';

  @override
  String get orgDashGuestEffectsSub =>
      'Guests can choose their own light effect';

  @override
  String get orgDashSectionCapacity => 'CAPACITY';

  @override
  String get orgDashMaxGuests => 'Max guests';

  @override
  String orgDashMaxGuestsRecommended(int n) {
    return 'Recommended for current network: $n';
  }

  @override
  String get orgDashMaxGuestsSub => 'Limit how many guests can join';

  @override
  String orgDashSuggest(int n) {
    return 'Suggest $n';
  }

  @override
  String get orgDashCapacityWarning => 'Capacity warning';

  @override
  String get orgDashCapacityWarningSub =>
      'Notify when the room is getting full';

  @override
  String get orgDashSectionSafety => 'SAFETY';

  @override
  String get orgDashFlashWarning => 'Flash warning';

  @override
  String get orgDashFlashWarningSub =>
      'Show photosensitivity notice to guests on join';

  @override
  String get orgDashLive => 'Live';

  @override
  String get orgDashEdit => 'Edit';

  @override
  String get orgDashSectionMode => 'MODE';

  @override
  String get orgDashManualBeat => 'Manual beat';

  @override
  String get orgDashManualBeatSub => 'Tap screen to trigger beats';

  @override
  String get orgDashManualBeatTitle => 'Manual beat mode';

  @override
  String get orgDashManualBeatBody =>
      'In manual mode, the phone stops listening to music. Effects change only when you tap the Beat button on the dashboard.\n\nUse this for full manual control over the light show.';

  @override
  String get orgDashEnable => 'Enable';

  @override
  String get orgDashOpenBeatPad => 'Open Beat Pad';

  @override
  String get orgDashAutomaticBeat => 'Automatic – beat detected from mic';

  @override
  String get orgDashStrobeMode => 'Strobe mode';

  @override
  String get orgDashStrobeModeSub => 'Flash at fixed rate — ignores music';

  @override
  String get orgDashStrobeBody =>
      'Strobe flashes at a fixed rate. This can trigger photosensitive epilepsy.\n\nOnly use if guests have been warned.';

  @override
  String get orgDashEnableStrobe => 'Enable strobe';

  @override
  String get orgDashStrobeRate => 'Strobe rate';

  @override
  String get orgDashSectionInteractions => 'INTERACTIONS';

  @override
  String get orgDashSectionStart => 'START';

  @override
  String get orgDashScheduledStart => 'Scheduled start';

  @override
  String get orgDashStartsImmediately => 'Starts immediately on tap';

  @override
  String get orgDashStartsScheduled => 'Starts at scheduled time';

  @override
  String get orgDashScheduled => 'Scheduled';

  @override
  String get orgDashKeepAppOpen => 'Keep app open · Be at the venue';

  @override
  String get orgDashSectionScreens => 'SCREENS';

  @override
  String get orgDashStartingScreenSub => 'Shown when the show begins';

  @override
  String get orgDashIntermissionSub => 'Shown while guests wait';

  @override
  String get orgDashEndingScreenSub => 'Shown when the event ends';

  @override
  String get orgDashChoose => 'Choose';

  @override
  String get orgDashImageImportSoon => 'Image import coming soon';

  @override
  String get orgDashChooseImage => 'Choose image';

  @override
  String get orgDashLogoHint =>
      'Your logo or graphic — branded screen shown to guests';

  @override
  String get orgDashSectionEvent => 'EVENT';

  @override
  String get orgDashPhase => 'Phase';

  @override
  String get orgDashGuests => 'Guests';

  @override
  String get orgDashDuration => 'Duration';

  @override
  String get orgDashEffect => 'Effect';

  @override
  String get orgDashPalette => 'Palette';

  @override
  String get orgDashSectionAudio => 'AUDIO';

  @override
  String get orgDashEnergy => 'Energy';

  @override
  String get orgDashBpmConfidence => 'BPM confidence';

  @override
  String get orgDashBrightness => 'Brightness';

  @override
  String get orgDashIoiBuffer => 'IOI buffer';

  @override
  String get orgDashSectionSignal => 'SIGNAL';

  @override
  String get orgDashTransport => 'Transport';

  @override
  String get orgDashNotChecked => 'Not checked';

  @override
  String get orgDashSyncAge => 'Sync age';

  @override
  String get orgDashAudioLag => 'Audio lag';

  @override
  String get orgDashLatency => 'Latency';

  @override
  String get orgDashRunSignalCheck => 'Run signal check';

  @override
  String get orgDashSectionDisplay => 'DISPLAY';

  @override
  String get orgDashLiveStatsBar => 'Live stats bar';

  @override
  String get orgDashLiveStatsBarSub =>
      'Show BPM, sync & audio metrics above preview';

  @override
  String get orgDashSectionPresets => 'PRESETS';

  @override
  String get orgDashNoPresets =>
      'No presets yet — tap New to save the current look.';

  @override
  String orgDashStartsIn(String time) {
    return 'Starts in $time';
  }

  @override
  String get orgDashScheduleEvent => 'Schedule event';

  @override
  String get orgDashStartEvent => 'Start event';

  @override
  String get orgDashStopEvent => 'Stop event';

  @override
  String get orgDashStartShow => 'Start show';

  @override
  String get orgDashStopShow => 'Stop show';

  @override
  String get orgDashNew => 'New';

  @override
  String get orgDashSave => 'Save';

  @override
  String get orgDashTypeMessage => 'Message';

  @override
  String orgDashStrobeRateSub(int hz) {
    return '$hz flashes per second';
  }

  @override
  String get orgDashTypeRaffle => 'Raffle';

  @override
  String get orgDashTypePoll => 'Poll';

  @override
  String get orgDashEditInteraction => 'Edit interaction';

  @override
  String get orgDashNewInteraction => 'New interaction';

  @override
  String get orgDashName => 'Name';

  @override
  String get orgDashRaffleName => 'Raffle name';

  @override
  String get orgDashHowManyWinners => 'How many winners';

  @override
  String get orgDashWriteMessage => 'Write your message here';

  @override
  String get orgDashQuestion => 'Question';

  @override
  String get orgDashPollQuestion => 'Poll question';

  @override
  String get orgDashAnswers => 'Answers';

  @override
  String orgDashOptionN(int n) {
    return 'Option $n';
  }

  @override
  String get orgDashAddOption => 'Add option';

  @override
  String get orgDashNoGuestsConnected => 'No guests connected';

  @override
  String get orgDashReroll => 'Re-roll';

  @override
  String get orgDashPickWinner => 'Pick winner';

  @override
  String get orgDashSendToGuests => 'Send to guests';

  @override
  String get orgDashResendPoll => 'Re-send poll';

  @override
  String get orgDashSendPoll => 'Send poll';

  @override
  String get orgDashStartingSoon => 'Starting soon';

  @override
  String get orgDashApplyNow => 'Apply now';

  @override
  String get orgDashTapBeat => 'TAP BEAT';

  @override
  String get orgDashInviteGuests => 'Invite guests';

  @override
  String get orgDashInviteGuestsBody =>
      'Ask guests to scan the QR code in the Crowd app.';

  @override
  String get orgDashChoose2Colors => 'Choose 2 colors';

  @override
  String get orgDashColorPickHint =>
      'Tap a slot, then pick a color from the scale below.';

  @override
  String orgDashColorN(int n) {
    return 'Color $n';
  }

  @override
  String get orgDashNoNetwork => 'No network available – cannot start event';

  @override
  String orgDashReadyCapacity(int devices, String transport) {
    return 'Ready · up to ~$devices devices · $transport';
  }

  @override
  String get orgDashEnvCheck => 'Environment check';

  @override
  String get orgDashEnvCheckBody => 'Checking if your device is ready to host';

  @override
  String get orgDashCannotStart => 'Cannot start';

  @override
  String get orgDashEffectBasic => 'Basic';

  @override
  String get orgDashEffectPulse => 'Pulse';

  @override
  String get orgDashEffectFlow => 'Flow';

  @override
  String get orgDashEffectFlash => 'Flash';

  @override
  String get orgDashEditPreset => 'Edit preset';

  @override
  String get orgDashNewPreset => 'New preset';

  @override
  String get orgDashSaveChanges => 'Save changes';

  @override
  String get orgDashSavePreset => 'Save preset';

  @override
  String get orgDashBeatPad => 'Beat Pad';

  @override
  String get orgDashBeat => 'BEAT';

  @override
  String get orgDashBeatPadHint => 'Tap to send a beat pulse to all guests';

  @override
  String get startupUpdateTitle => 'Update required';

  @override
  String get startupUpdateBody =>
      'Please update Crowd to the latest version to continue.';

  @override
  String get startupUpdateAction => 'I updated, continue';

  @override
  String get onboardingSlide1Title => 'Your phone,\na light.';

  @override
  String get onboardingSlide1Tagline =>
      'Hold it up. It hears the music and lights up on the beat.';

  @override
  String get onboardingSlide2Title => 'Many phones,\none show.';

  @override
  String get onboardingSlide2Tagline =>
      'Start a show and phones nearby join in. Wi-Fi on, no internet needed.';

  @override
  String get onboardingSlide3Title => 'Ready.';

  @override
  String get onboardingSlide3Tagline =>
      'Crowd uses the mic only to hear the beat. Sound is never recorded or sent.';

  @override
  String get onboardingPhotoAck =>
      'Bright flashing lights. I’m okay with that.';

  @override
  String get onboardingGrantMic => 'Allow microphone';

  @override
  String get privacyResetTitle => 'Reset audio learning?';

  @override
  String get privacyResetDone => 'Audio learning reset to defaults.';

  @override
  String get audioLearningTitle => 'Audio learning';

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
  String get latencyCalTitle => 'Speaker timing';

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
  String get betaConfirmEnableBody =>
      'Your phone will send us anonymous info when something goes wrong and which features you use — so we can fix problems and make the lights follow the music better. We never hear your audio and never know who you are.';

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
  String get audioFactLock => 'Beat lock last show';

  @override
  String get audioLockGood => 'good';

  @override
  String get audioLockFair => 'fair';

  @override
  String get audioLockWeak => 'weak';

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
  String get audioDetailQuiet => 'quiet enough';

  @override
  String get audioDetailLoud => 'too loud';

  @override
  String get audioWhatMeasure =>
      'Measure plays a few test tones and times how long the microphone takes to hear them. That delay is subtracted, so the lights land on the beat.';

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
  String get settingsDeleteBody =>
      'Send us a short message and we\'ll delete everything your phone has sent us.';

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
      'Crowd learns how your phone picks up the beat so the lights can follow it more closely.';

  @override
  String get audioStatusNone => 'No tuning yet';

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
    return '$count shows learned';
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
  String get groupGuestEffectsOffSub => 'Guests show your effect';

  @override
  String get showBrightnessMusicSub => 'Brighter when the music gets louder';

  @override
  String get showBrightnessSteadySub => 'One steady brightness';

  @override
  String get batteryTitle => 'Keep the show running';

  @override
  String get batteryBody =>
      'Android may pause Crowd in the background to save battery and cut the light show short. Allow background activity so it keeps running for the whole event.';

  @override
  String get batteryAllow => 'Allow background activity';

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
      'You are on a Wi-Fi network. Phones on the same network join through it. Some guest Wi-Fis block this.';

  @override
  String get netGoodBody =>
      'Wi-Fi is on, no network needed. The first few phones get a fast direct link, the rest a slower one. Android phones only, close by.';

  @override
  String get netPoorBody =>
      'Wi-Fi is on, no network needed. Phones talk to yours directly, but slowly. Only a few Android phones, close by.';

  @override
  String get netOfflineBody2 =>
      'No Wi-Fi and no direct link, so most phones cannot reach yours. The show still runs on this phone.';

  @override
  String get netImproveTitle => 'Make it better';

  @override
  String get netTipsExcellent =>
      'Ask guests to join the same Wi-Fi.\nStay close to the router.';

  @override
  String get netTipsLink =>
      'Join a Wi-Fi with your guests — it works without internet too. That makes it Excellent.\nKeep the phones close to yours.\nAllow “Nearby devices” for Crowd.';

  @override
  String get netTipsOffline =>
      'Turn on Wi-Fi — you don’t have to join a network.\nOr join a Wi-Fi with your guests.';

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
  String get onboardingSoundTitle => 'Set up\nsound?';

  @override
  String get onboardingSoundTagline =>
      'Your phone plays a few clicks and measures its own delay, so the lights hit the beat. A few seconds, somewhere quiet.';
}

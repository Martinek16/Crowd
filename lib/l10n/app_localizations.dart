import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_hr.dart';
import 'app_localizations_id.dart';
import 'app_localizations_it.dart';
import 'app_localizations_pt.dart';
import 'app_localizations_sl.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('hr'),
    Locale('id'),
    Locale('it'),
    Locale('pt'),
    Locale('sl'),
  ];

  /// Home main CTA button title
  ///
  /// In en, this message translates to:
  /// **'Start the Show'**
  String get homeStartTitle;

  /// Home main CTA button subtitle
  ///
  /// In en, this message translates to:
  /// **'Turn music into color'**
  String get homeStartSubtitle;

  /// No description provided for @betaSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip for now'**
  String get betaSkip;

  /// No description provided for @actionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// No description provided for @actionApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get actionApply;

  /// No description provided for @actionDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get actionDone;

  /// No description provided for @actionExit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get actionExit;

  /// No description provided for @actionGotIt.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get actionGotIt;

  /// No description provided for @actionStartShow.
  ///
  /// In en, this message translates to:
  /// **'Start Light Show'**
  String get actionStartShow;

  /// No description provided for @actionReconnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnect'**
  String get actionReconnect;

  /// No description provided for @actionConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get actionConnect;

  /// No description provided for @actionGoBack.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get actionGoBack;

  /// No description provided for @actionDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get actionDismiss;

  /// No description provided for @micAccessNeeded.
  ///
  /// In en, this message translates to:
  /// **'Microphone access needed'**
  String get micAccessNeeded;

  /// No description provided for @micAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow microphone'**
  String get micAllow;

  /// No description provided for @startupUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Update required'**
  String get startupUpdateTitle;

  /// No description provided for @startupUpdateBody.
  ///
  /// In en, this message translates to:
  /// **'Please update Crowd to the latest version to continue.'**
  String get startupUpdateBody;

  /// No description provided for @introMicNote.
  ///
  /// In en, this message translates to:
  /// **'We only use your microphone to detect the beat. We never record or share your audio.'**
  String get introMicNote;

  /// No description provided for @introFlashNotice.
  ///
  /// In en, this message translates to:
  /// **'Bright flashing lights — take care if you are sensitive to light.'**
  String get introFlashNotice;

  /// No description provided for @privacyResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset audio learning?'**
  String get privacyResetTitle;

  /// No description provided for @privacyResetDone.
  ///
  /// In en, this message translates to:
  /// **'Audio learning reset to defaults.'**
  String get privacyResetDone;

  /// No description provided for @audioLearningTitle.
  ///
  /// In en, this message translates to:
  /// **'Tuned to this phone'**
  String get audioLearningTitle;

  /// No description provided for @audioLearningResetWarn.
  ///
  /// In en, this message translates to:
  /// **'This permanently clears the tuning learned on this phone. Your next few shows will re-learn from scratch.'**
  String get audioLearningResetWarn;

  /// No description provided for @audioLearningResetCta.
  ///
  /// In en, this message translates to:
  /// **'Reset audio data'**
  String get audioLearningResetCta;

  /// No description provided for @audioLearningResetConfirm.
  ///
  /// In en, this message translates to:
  /// **'Yes, reset tuning'**
  String get audioLearningResetConfirm;

  /// No description provided for @audioLearningCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get audioLearningCancel;

  /// No description provided for @latencyCalTitle.
  ///
  /// In en, this message translates to:
  /// **'Speaker delay'**
  String get latencyCalTitle;

  /// No description provided for @latencyCalCta.
  ///
  /// In en, this message translates to:
  /// **'Measure'**
  String get latencyCalCta;

  /// No description provided for @latencyCalRunning.
  ///
  /// In en, this message translates to:
  /// **'Listening… stay quiet for a few seconds.'**
  String get latencyCalRunning;

  /// No description provided for @latencyCalNoisy.
  ///
  /// In en, this message translates to:
  /// **'Too much background noise — not saved.'**
  String get latencyCalNoisy;

  /// No description provided for @latencyCalFailed.
  ///
  /// In en, this message translates to:
  /// **'Measurement failed — try again.'**
  String get latencyCalFailed;

  /// No description provided for @settingsSetup.
  ///
  /// In en, this message translates to:
  /// **'Your show'**
  String get settingsSetup;

  /// No description provided for @settingsColorPalette.
  ///
  /// In en, this message translates to:
  /// **'Color palette'**
  String get settingsColorPalette;

  /// No description provided for @settingsFlashNote.
  ///
  /// In en, this message translates to:
  /// **'Uses the flashlight, no colors'**
  String get settingsFlashNote;

  /// No description provided for @settingsEffectStyle.
  ///
  /// In en, this message translates to:
  /// **'Effect style'**
  String get settingsEffectStyle;

  /// No description provided for @settingsOnline.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get settingsOnline;

  /// No description provided for @settingsInviteGuests.
  ///
  /// In en, this message translates to:
  /// **'Invite guests'**
  String get settingsInviteGuests;

  /// No description provided for @settingsGroupMode.
  ///
  /// In en, this message translates to:
  /// **'Guests'**
  String get settingsGroupMode;

  /// No description provided for @groupPhonesJoined.
  ///
  /// In en, this message translates to:
  /// **'{count} joined'**
  String groupPhonesJoined(int count);

  /// No description provided for @paletteCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get paletteCustom;

  /// No description provided for @settingsEditShow.
  ///
  /// In en, this message translates to:
  /// **'Edit show'**
  String get settingsEditShow;

  /// No description provided for @settingsShowIcon.
  ///
  /// In en, this message translates to:
  /// **'Icon'**
  String get settingsShowIcon;

  /// No description provided for @settingsShowIconHint.
  ///
  /// In en, this message translates to:
  /// **'Tap the icon for a new one'**
  String get settingsShowIconHint;

  /// No description provided for @settingsCustomColors.
  ///
  /// In en, this message translates to:
  /// **'Custom palette'**
  String get settingsCustomColors;

  /// No description provided for @settingsColor1.
  ///
  /// In en, this message translates to:
  /// **'Color 1'**
  String get settingsColor1;

  /// No description provided for @settingsColor2.
  ///
  /// In en, this message translates to:
  /// **'Color 2'**
  String get settingsColor2;

  /// No description provided for @settingsSwapColors.
  ///
  /// In en, this message translates to:
  /// **'Swap colors'**
  String get settingsSwapColors;

  /// No description provided for @settingsLightness.
  ///
  /// In en, this message translates to:
  /// **'Lightness'**
  String get settingsLightness;

  /// No description provided for @settingsAutoContrast.
  ///
  /// In en, this message translates to:
  /// **'Auto contrast'**
  String get settingsAutoContrast;

  /// No description provided for @settingsCvdWarning.
  ///
  /// In en, this message translates to:
  /// **'Low contrast for color blindness'**
  String get settingsCvdWarning;

  /// No description provided for @settingsCvdFix.
  ///
  /// In en, this message translates to:
  /// **'Adjust'**
  String get settingsCvdFix;

  /// No description provided for @effectBasic.
  ///
  /// In en, this message translates to:
  /// **'Basic'**
  String get effectBasic;

  /// No description provided for @effectPulse.
  ///
  /// In en, this message translates to:
  /// **'Pulse'**
  String get effectPulse;

  /// No description provided for @effectFlow.
  ///
  /// In en, this message translates to:
  /// **'Flow'**
  String get effectFlow;

  /// No description provided for @effectFlash.
  ///
  /// In en, this message translates to:
  /// **'Flash'**
  String get effectFlash;

  /// No description provided for @netConnectingBest.
  ///
  /// In en, this message translates to:
  /// **'Connecting to best network…'**
  String get netConnectingBest;

  /// No description provided for @groupPrivateDescOn.
  ///
  /// In en, this message translates to:
  /// **'Join via QR only'**
  String get groupPrivateDescOn;

  /// No description provided for @groupEventName.
  ///
  /// In en, this message translates to:
  /// **'Show name'**
  String get groupEventName;

  /// No description provided for @groupInvite.
  ///
  /// In en, this message translates to:
  /// **'Invite'**
  String get groupInvite;

  /// No description provided for @groupModeJoiningSsid.
  ///
  /// In en, this message translates to:
  /// **'Joining \"{ssid}\" — tap Join on the system prompt'**
  String groupModeJoiningSsid(String ssid);

  /// No description provided for @qrScanTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan QR Code'**
  String get qrScanTitle;

  /// No description provided for @qrScanHint.
  ///
  /// In en, this message translates to:
  /// **'Point at a group QR code'**
  String get qrScanHint;

  /// No description provided for @invalidQrTitle.
  ///
  /// In en, this message translates to:
  /// **'Invalid QR code'**
  String get invalidQrTitle;

  /// No description provided for @invalidQrBody.
  ///
  /// In en, this message translates to:
  /// **'This code doesn\'t belong to a Crowd event.\nScan the QR code provided at the event.'**
  String get invalidQrBody;

  /// No description provided for @eventNoNetworkBody.
  ///
  /// In en, this message translates to:
  /// **'No network — connect to the same Wi-Fi as the host, or keep the phones close for offline mode'**
  String get eventNoNetworkBody;

  /// No description provided for @eventErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'Group not found — scan the QR again'**
  String get eventErrNotFound;

  /// No description provided for @eventErrFull.
  ///
  /// In en, this message translates to:
  /// **'This group is full'**
  String get eventErrFull;

  /// No description provided for @eventErrLateJoin.
  ///
  /// In en, this message translates to:
  /// **'Show already started — late join is disabled'**
  String get eventErrLateJoin;

  /// No description provided for @eventErrQrOnly.
  ///
  /// In en, this message translates to:
  /// **'QR code required — scan the code at the venue'**
  String get eventErrQrOnly;

  /// No description provided for @eventErrRejected.
  ///
  /// In en, this message translates to:
  /// **'Could not join — tap Connect to try again'**
  String get eventErrRejected;

  /// No description provided for @eventHostNotRespondingNearby.
  ///
  /// In en, this message translates to:
  /// **'Host not responding — move closer to the host\'s device'**
  String get eventHostNotRespondingNearby;

  /// No description provided for @eventHostNotRespondingWifi.
  ///
  /// In en, this message translates to:
  /// **'Host not responding — make sure both phones are on the same Wi-Fi, or keep them close for offline mode'**
  String get eventHostNotRespondingWifi;

  /// No description provided for @eventFlashWarning.
  ///
  /// In en, this message translates to:
  /// **'This show may include flashing lights. Not suitable for photosensitive epilepsy.'**
  String get eventFlashWarning;

  /// No description provided for @visSessionAutoClose.
  ///
  /// In en, this message translates to:
  /// **'Session will close automatically in 5 minutes (4 h limit).'**
  String get visSessionAutoClose;

  /// No description provided for @visHostNotFound.
  ///
  /// In en, this message translates to:
  /// **'Host not found'**
  String get visHostNotFound;

  /// No description provided for @visHostDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Host disconnected'**
  String get visHostDisconnected;

  /// No description provided for @visTapToExit.
  ///
  /// In en, this message translates to:
  /// **'Tap 3× to exit'**
  String get visTapToExit;

  /// No description provided for @visExitAgain.
  ///
  /// In en, this message translates to:
  /// **'Tap again to exit'**
  String get visExitAgain;

  /// No description provided for @visExitWait.
  ///
  /// In en, this message translates to:
  /// **'Or wait to stay'**
  String get visExitWait;

  /// No description provided for @visHoldToExit.
  ///
  /// In en, this message translates to:
  /// **'Hold to exit'**
  String get visHoldToExit;

  /// No description provided for @visPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get visPaused;

  /// No description provided for @visUntilShowStarts.
  ///
  /// In en, this message translates to:
  /// **'until show starts'**
  String get visUntilShowStarts;

  /// No description provided for @visHostAdjusting.
  ///
  /// In en, this message translates to:
  /// **'The host is adjusting settings'**
  String get visHostAdjusting;

  /// No description provided for @visShowEnded.
  ///
  /// In en, this message translates to:
  /// **'Show ended'**
  String get visShowEnded;

  /// No description provided for @visStartingSoon.
  ///
  /// In en, this message translates to:
  /// **'Starting soon'**
  String get visStartingSoon;

  /// No description provided for @visHostMayHaveLeft.
  ///
  /// In en, this message translates to:
  /// **'The host may have left the session.'**
  String get visHostMayHaveLeft;

  /// No description provided for @visHostOffline.
  ///
  /// In en, this message translates to:
  /// **'They went offline or moved out of range.'**
  String get visHostOffline;

  /// No description provided for @visNoAudio.
  ///
  /// In en, this message translates to:
  /// **'No audio detected'**
  String get visNoAudio;

  /// No description provided for @visNoAudioBlocked.
  ///
  /// In en, this message translates to:
  /// **'Microphone is blocked. Enable it in Settings.'**
  String get visNoAudioBlocked;

  /// No description provided for @visNoAudioPermission.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission is needed.'**
  String get visNoAudioPermission;

  /// No description provided for @visNoAudioMicBusy.
  ///
  /// In en, this message translates to:
  /// **'Microphone is being used by another app.'**
  String get visNoAudioMicBusy;

  /// No description provided for @visNoAudioPlayMusic.
  ///
  /// In en, this message translates to:
  /// **'Play music nearby or move closer to the speaker.'**
  String get visNoAudioPlayMusic;

  /// No description provided for @visNoAudioTapHide.
  ///
  /// In en, this message translates to:
  /// **'Tap to hide for this session'**
  String get visNoAudioTapHide;

  /// No description provided for @visNoAudioTapRetry.
  ///
  /// In en, this message translates to:
  /// **'Tap to try again'**
  String get visNoAudioTapRetry;

  /// No description provided for @visNoAudioTapAllow.
  ///
  /// In en, this message translates to:
  /// **'Tap to allow the microphone'**
  String get visNoAudioTapAllow;

  /// No description provided for @visNoAudioTapSettings.
  ///
  /// In en, this message translates to:
  /// **'Tap to open Settings'**
  String get visNoAudioTapSettings;

  /// No description provided for @betaConfirmEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Help improve Crowd?'**
  String get betaConfirmEnableTitle;

  /// No description provided for @betaConfirmDisableTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop sharing?'**
  String get betaConfirmDisableTitle;

  /// No description provided for @betaConfirmDisableBody.
  ///
  /// In en, this message translates to:
  /// **'Your phone will no longer send anything. That\'s completely fine — you can turn it back on whenever you like.'**
  String get betaConfirmDisableBody;

  /// No description provided for @betaConfirmEnableCta.
  ///
  /// In en, this message translates to:
  /// **'Yes, help'**
  String get betaConfirmEnableCta;

  /// No description provided for @betaConfirmDisableCta.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get betaConfirmDisableCta;

  /// Beta explainer bullet: what beta stores (anonymous crash and usage data).
  ///
  /// In en, this message translates to:
  /// **'Usage stats sharpen beat detection'**
  String get betaPointData;

  /// Beta explainer bullet: what beta never collects (your audio or identity).
  ///
  /// In en, this message translates to:
  /// **'Never your audio, name or location'**
  String get betaPointPrivate;

  /// Intro overlay title shown to host on first visualizer launch
  ///
  /// In en, this message translates to:
  /// **'You\'re the host'**
  String get introHostTitle;

  /// Intro overlay title shown to a joining guest on first visualizer launch
  ///
  /// In en, this message translates to:
  /// **'You\'re in'**
  String get introGuestTitle;

  /// Intro overlay: gesture hint for exiting the room
  ///
  /// In en, this message translates to:
  /// **'Tap the screen 3 times to exit'**
  String get introTapExit;

  /// Intro overlay: dismiss hint at the bottom
  ///
  /// In en, this message translates to:
  /// **'Tap anywhere to start'**
  String get introTapToStart;

  /// Shown when GIT_SHA is absent so no session is recorded.
  ///
  /// In en, this message translates to:
  /// **'Build not identified — telemetry is OFF'**
  String get buildUnidentifiedBanner;

  /// No description provided for @audioAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced'**
  String get audioAdvanced;

  /// No description provided for @audioFactAccuracyMs.
  ///
  /// In en, this message translates to:
  /// **'±{ms} ms'**
  String audioFactAccuracyMs(int ms);

  /// No description provided for @audioFactTweaksN.
  ///
  /// In en, this message translates to:
  /// **'{count} settings tuned'**
  String audioFactTweaksN(int count);

  /// No description provided for @audioFactLock.
  ///
  /// In en, this message translates to:
  /// **'Lights on the beat'**
  String get audioFactLock;

  /// No description provided for @audioLockGood.
  ///
  /// In en, this message translates to:
  /// **'Great'**
  String get audioLockGood;

  /// No description provided for @audioLockFair.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get audioLockFair;

  /// No description provided for @audioLockWeak.
  ///
  /// In en, this message translates to:
  /// **'Unsteady'**
  String get audioLockWeak;

  /// No description provided for @audioFactsDetail.
  ///
  /// In en, this message translates to:
  /// **'Measurement details'**
  String get audioFactsDetail;

  /// No description provided for @audioDetailTones.
  ///
  /// In en, this message translates to:
  /// **'Test tones heard'**
  String get audioDetailTones;

  /// No description provided for @audioDetailRoom.
  ///
  /// In en, this message translates to:
  /// **'Room while measuring'**
  String get audioDetailRoom;

  /// No description provided for @audioDetailReported.
  ///
  /// In en, this message translates to:
  /// **'Phone reported'**
  String get audioDetailReported;

  /// No description provided for @audioDetailMeasured.
  ///
  /// In en, this message translates to:
  /// **'Actually measured'**
  String get audioDetailMeasured;

  /// No description provided for @audioLockNone.
  ///
  /// In en, this message translates to:
  /// **'No show yet'**
  String get audioLockNone;

  /// No description provided for @audioLockHintNone.
  ///
  /// In en, this message translates to:
  /// **'Shows how your last show went.'**
  String get audioLockHintNone;

  /// No description provided for @audioLockHintWeak.
  ///
  /// In en, this message translates to:
  /// **'Move closer to the speaker or turn the music up.'**
  String get audioLockHintWeak;

  /// No description provided for @audioTimingDone.
  ///
  /// In en, this message translates to:
  /// **'Corrected'**
  String get audioTimingDone;

  /// No description provided for @audioTimingHintNone.
  ///
  /// In en, this message translates to:
  /// **'Tap Measure if the lights feel late.'**
  String get audioTimingHintNone;

  /// No description provided for @audioTimingHintDone.
  ///
  /// In en, this message translates to:
  /// **'The lights are shifted to land on the beat.'**
  String get audioTimingHintDone;

  /// No description provided for @audioLearningHint.
  ///
  /// In en, this message translates to:
  /// **'Crowd adjusts itself a little after every show.'**
  String get audioLearningHint;

  /// No description provided for @audioDetailCorrection.
  ///
  /// In en, this message translates to:
  /// **'Delay correction'**
  String get audioDetailCorrection;

  /// No description provided for @audioDetailScore.
  ///
  /// In en, this message translates to:
  /// **'Beat score, last show'**
  String get audioDetailScore;

  /// No description provided for @audioDetailQuiet.
  ///
  /// In en, this message translates to:
  /// **'quiet enough'**
  String get audioDetailQuiet;

  /// No description provided for @audioDetailLoud.
  ///
  /// In en, this message translates to:
  /// **'too loud'**
  String get audioDetailLoud;

  /// No description provided for @audioWhatMeasure.
  ///
  /// In en, this message translates to:
  /// **'Measure plays a few test tones to fix speaker delay.'**
  String get audioWhatMeasure;

  /// No description provided for @latencyCalOk.
  ///
  /// In en, this message translates to:
  /// **'Measurement successful.'**
  String get latencyCalOk;

  /// No description provided for @latencyCalFailHeadset.
  ///
  /// In en, this message translates to:
  /// **'Unplug headphones — the phone’s own speaker is needed.'**
  String get latencyCalFailHeadset;

  /// No description provided for @latencyCalFailMusic.
  ///
  /// In en, this message translates to:
  /// **'Stop the music playing on this phone.'**
  String get latencyCalFailMusic;

  /// No description provided for @latencyCalFailVolume.
  ///
  /// In en, this message translates to:
  /// **'Turn the media volume up.'**
  String get latencyCalFailVolume;

  /// No description provided for @latencyCalFailNoise.
  ///
  /// In en, this message translates to:
  /// **'Too loud here — measure somewhere quiet.'**
  String get latencyCalFailNoise;

  /// No description provided for @latencyCalFailNoSignal.
  ///
  /// In en, this message translates to:
  /// **'The mic did not hear the speaker — unmute or uncover the phone.'**
  String get latencyCalFailNoSignal;

  /// No description provided for @latencyCalFailMic.
  ///
  /// In en, this message translates to:
  /// **'Another app is using the microphone.'**
  String get latencyCalFailMic;

  /// No description provided for @latencyCalFailShow.
  ///
  /// In en, this message translates to:
  /// **'Stop the light show first.'**
  String get latencyCalFailShow;

  /// Feedback/privacy copy
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get feedbackSend;

  /// Feedback/privacy copy
  ///
  /// In en, this message translates to:
  /// **'Describe the problem or your idea…'**
  String get feedbackHint;

  /// Feedback/privacy copy
  ///
  /// In en, this message translates to:
  /// **'Email (optional)'**
  String get feedbackContactHint;

  /// No description provided for @homeHeadline.
  ///
  /// In en, this message translates to:
  /// **'One beat.\nEvery light.'**
  String get homeHeadline;

  /// No description provided for @homeNearbyFind.
  ///
  /// In en, this message translates to:
  /// **'Find shows nearby'**
  String get homeNearbyFind;

  /// No description provided for @homeNearbyFindMeta.
  ///
  /// In en, this message translates to:
  /// **'Tap to search'**
  String get homeNearbyFindMeta;

  /// No description provided for @homeNearbyNone.
  ///
  /// In en, this message translates to:
  /// **'No shows nearby'**
  String get homeNearbyNone;

  /// No description provided for @homeNearbyChoose.
  ///
  /// In en, this message translates to:
  /// **'Tap to choose'**
  String get homeNearbyChoose;

  /// No description provided for @homeNearbyOffline.
  ///
  /// In en, this message translates to:
  /// **'No network'**
  String get homeNearbyOffline;

  /// No description provided for @homeNearbyOfflineMeta.
  ///
  /// In en, this message translates to:
  /// **'Turn on Wi-Fi to find shows'**
  String get homeNearbyOfflineMeta;

  /// No description provided for @nearbySheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Shows nearby'**
  String get nearbySheetTitle;

  /// No description provided for @homeTileFeedback.
  ///
  /// In en, this message translates to:
  /// **'Feedback'**
  String get homeTileFeedback;

  /// No description provided for @homeTileAudio.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get homeTileAudio;

  /// No description provided for @homeTileSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get homeTileSettings;

  /// No description provided for @homeTileFollow.
  ///
  /// In en, this message translates to:
  /// **'Follow us'**
  String get homeTileFollow;

  /// No description provided for @settingsDeleteData.
  ///
  /// In en, this message translates to:
  /// **'Delete my data'**
  String get settingsDeleteData;

  /// No description provided for @settingsBetaTitle.
  ///
  /// In en, this message translates to:
  /// **'Help make Crowd better'**
  String get settingsBetaTitle;

  /// No description provided for @settingsBetaBody.
  ///
  /// In en, this message translates to:
  /// **'Anonymous data from your shows helps us improve Crowd.'**
  String get settingsBetaBody;

  /// No description provided for @settingsBetaNote.
  ///
  /// In en, this message translates to:
  /// **'Sound is never recorded. The data is stored under a random ID, not your name. You can turn this off at any time.'**
  String get settingsBetaNote;

  /// No description provided for @settingsSectionShow.
  ///
  /// In en, this message translates to:
  /// **'Light show'**
  String get settingsSectionShow;

  /// No description provided for @settingsSectionGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsSectionGeneral;

  /// No description provided for @settingsDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Permanently deletes anonymous session and crash logs linked to this phone and turns off sharing.'**
  String get settingsDeleteBody;

  /// No description provided for @settingsDeleteConfirmCta.
  ///
  /// In en, this message translates to:
  /// **'Delete permanently'**
  String get settingsDeleteConfirmCta;

  /// No description provided for @settingsDeleteSuccess.
  ///
  /// In en, this message translates to:
  /// **'Your data has been deleted.'**
  String get settingsDeleteSuccess;

  /// No description provided for @settingsDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not delete right now. Check your connection and try again.'**
  String get settingsDeleteFailed;

  /// No description provided for @homeTileWebsite.
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get homeTileWebsite;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsTerms.
  ///
  /// In en, this message translates to:
  /// **'Terms of use'**
  String get settingsTerms;

  /// No description provided for @settingsLicenses.
  ///
  /// In en, this message translates to:
  /// **'Licences'**
  String get settingsLicenses;

  /// No description provided for @settingsAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// One line under the app name on the About page: what Crowd does.
  ///
  /// In en, this message translates to:
  /// **'Turns every phone into part of the light show.'**
  String get aboutTagline;

  /// No description provided for @aboutPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get aboutPrivacy;

  /// No description provided for @aboutLicences.
  ///
  /// In en, this message translates to:
  /// **'Open-source licences'**
  String get aboutLicences;

  /// No description provided for @aboutContact.
  ///
  /// In en, this message translates to:
  /// **'Contact'**
  String get aboutContact;

  /// Detail on the About contact row, in place of the address itself.
  ///
  /// In en, this message translates to:
  /// **'E-mail'**
  String get aboutEmail;

  /// No description provided for @aboutEmailCopied.
  ///
  /// In en, this message translates to:
  /// **'Email address copied'**
  String get aboutEmailCopied;

  /// No description provided for @settingsMusicBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness follows the music'**
  String get settingsMusicBrightness;

  /// No description provided for @feedbackErrorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Could not send — check your connection and try again.'**
  String get feedbackErrorNetwork;

  /// No description provided for @feedbackErrorDetail.
  ///
  /// In en, this message translates to:
  /// **'Please add a bit more detail.'**
  String get feedbackErrorDetail;

  /// No description provided for @betaPointFix.
  ///
  /// In en, this message translates to:
  /// **'Crash reports help us fix bugs faster'**
  String get betaPointFix;

  /// No description provided for @betaPointOff.
  ///
  /// In en, this message translates to:
  /// **'Switch it off whenever you like'**
  String get betaPointOff;

  /// No description provided for @reportIntro.
  ///
  /// In en, this message translates to:
  /// **'Found a bug or have an idea? Tell us.'**
  String get reportIntro;

  /// No description provided for @reportSentBody.
  ///
  /// In en, this message translates to:
  /// **'Your feedback is on its way. Thank you!'**
  String get reportSentBody;

  /// No description provided for @reportSentTitle.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get reportSentTitle;

  /// No description provided for @reportDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get reportDone;

  /// No description provided for @audioIntro.
  ///
  /// In en, this message translates to:
  /// **'How well the lights follow the music on this phone.'**
  String get audioIntro;

  /// No description provided for @audioPageTitle.
  ///
  /// In en, this message translates to:
  /// **'Phone audio'**
  String get audioPageTitle;

  /// No description provided for @audioResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset audio data?'**
  String get audioResetTitle;

  /// No description provided for @audioResetConfirm.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get audioResetConfirm;

  /// No description provided for @audioShowsTitle.
  ///
  /// In en, this message translates to:
  /// **'Shows so far'**
  String get audioShowsTitle;

  /// No description provided for @audioShowsHint.
  ///
  /// In en, this message translates to:
  /// **'Crowd adjusts itself a little after every show.'**
  String get audioShowsHint;

  /// No description provided for @audioResetBody.
  ///
  /// In en, this message translates to:
  /// **'Clears what this phone learned. Data already sent to us stays; delete it in Settings.'**
  String get audioResetBody;

  /// No description provided for @audioMeasureTitle.
  ///
  /// In en, this message translates to:
  /// **'Measure speaker delay'**
  String get audioMeasureTitle;

  /// No description provided for @audioMeasureBody.
  ///
  /// In en, this message translates to:
  /// **'Plays a few clicks to find your speaker\'s delay. Needs a quiet room, no headphones, no music.'**
  String get audioMeasureBody;

  /// No description provided for @audioMeasureStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get audioMeasureStart;

  /// No description provided for @audioAdvPhone.
  ///
  /// In en, this message translates to:
  /// **'Phone'**
  String get audioAdvPhone;

  /// No description provided for @audioAdvModel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get audioAdvModel;

  /// No description provided for @audioAdvMic.
  ///
  /// In en, this message translates to:
  /// **'Microphone'**
  String get audioAdvMic;

  /// No description provided for @audioAdvScreen.
  ///
  /// In en, this message translates to:
  /// **'Screen'**
  String get audioAdvScreen;

  /// No description provided for @audioAdvClass.
  ///
  /// In en, this message translates to:
  /// **'Performance'**
  String get audioAdvClass;

  /// No description provided for @audioStatusNone.
  ///
  /// In en, this message translates to:
  /// **'Not yet'**
  String get audioStatusNone;

  /// No description provided for @audioTimingNone.
  ///
  /// In en, this message translates to:
  /// **'Not measured'**
  String get audioTimingNone;

  /// No description provided for @homeNearbyPhones.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 device} other{{count} devices}}'**
  String homeNearbyPhones(int count);

  /// No description provided for @audioStatusLearned.
  ///
  /// In en, this message translates to:
  /// **'After {count} shows'**
  String audioStatusLearned(int count);

  /// No description provided for @audioTimingMs.
  ///
  /// In en, this message translates to:
  /// **'{ms} ms'**
  String audioTimingMs(int ms);

  /// No description provided for @groupPublicLabel.
  ///
  /// In en, this message translates to:
  /// **'Group show'**
  String get groupPublicLabel;

  /// No description provided for @groupPublicOnSub.
  ///
  /// In en, this message translates to:
  /// **'Phones nearby see it and can join'**
  String get groupPublicOnSub;

  /// No description provided for @groupInvertLabel.
  ///
  /// In en, this message translates to:
  /// **'Half opposite'**
  String get groupInvertLabel;

  /// No description provided for @groupInvertOffSub.
  ///
  /// In en, this message translates to:
  /// **'All phones shine the same'**
  String get groupInvertOffSub;

  /// No description provided for @groupInvertOnSub.
  ///
  /// In en, this message translates to:
  /// **'Half the phones shine the other colour'**
  String get groupInvertOnSub;

  /// No description provided for @groupPhonesJoinedOf.
  ///
  /// In en, this message translates to:
  /// **'{count}/{max} joined'**
  String groupPhonesJoinedOf(int count, int max);

  /// No description provided for @netConnectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get netConnectionTitle;

  /// No description provided for @netTierChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get netTierChecking;

  /// No description provided for @netTierExcellent.
  ///
  /// In en, this message translates to:
  /// **'Excellent'**
  String get netTierExcellent;

  /// No description provided for @netTierGood.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get netTierGood;

  /// No description provided for @netTierPoor.
  ///
  /// In en, this message translates to:
  /// **'Weak'**
  String get netTierPoor;

  /// No description provided for @netTierOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection'**
  String get netTierOffline;

  /// No description provided for @netTierCapacity.
  ///
  /// In en, this message translates to:
  /// **'Up to {max} guests'**
  String netTierCapacity(int max);

  /// No description provided for @netExplainExcellent.
  ///
  /// In en, this message translates to:
  /// **'The connection is excellent: phones on the same network find each other, so up to {max} guests can join.'**
  String netExplainExcellent(int max);

  /// No description provided for @netDoExcellent.
  ///
  /// In en, this message translates to:
  /// **'Put everyone on the same network and as close to the router as you can. The closer the phones, the steadier it is.'**
  String get netDoExcellent;

  /// No description provided for @netExplainGood.
  ///
  /// In en, this message translates to:
  /// **'The connection is good: nearby Android phones link up directly, without a network. A phone holds only so many direct links, so up to {max} guests can join.'**
  String netExplainGood(int max);

  /// No description provided for @netExplainPoor.
  ///
  /// In en, this message translates to:
  /// **'The connection is weak: nearby Android phones link up directly, but slowly, and every extra phone slows it more. So up to {max} guests can join.'**
  String netExplainPoor(int max);

  /// No description provided for @netDoLink.
  ///
  /// In en, this message translates to:
  /// **'For more guests, put all phones on the same network. Keep the phones as close together as you can.'**
  String get netDoLink;

  /// No description provided for @netExplainOfflineIos.
  ///
  /// In en, this message translates to:
  /// **'This iPhone can\'t find other phones right now, so nobody can join. The show on this phone still works.'**
  String get netExplainOfflineIos;

  /// No description provided for @netDoOfflineIos.
  ///
  /// In en, this message translates to:
  /// **'Put all phones on the same network: at home, at the venue or on one phone\'s hotspot.'**
  String get netDoOfflineIos;

  /// No description provided for @netExplainOfflineAndroid.
  ///
  /// In en, this message translates to:
  /// **'This phone can\'t find other phones right now, so nobody can join. The show on this phone still works.'**
  String get netExplainOfflineAndroid;

  /// No description provided for @netDoOfflineAndroid.
  ///
  /// In en, this message translates to:
  /// **'If you see a Turn on button, tap it and flip the switch; you don\'t need to connect to anything. Otherwise put all phones on the same network.'**
  String get netDoOfflineAndroid;

  /// No description provided for @netImproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Make it better'**
  String get netImproveTitle;

  /// No description provided for @netHeadChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking connection…'**
  String get netHeadChecking;

  /// No description provided for @netHeadExcellent.
  ///
  /// In en, this message translates to:
  /// **'Excellent connection'**
  String get netHeadExcellent;

  /// No description provided for @netHeadGood.
  ///
  /// In en, this message translates to:
  /// **'Good connection'**
  String get netHeadGood;

  /// No description provided for @netHeadPoor.
  ///
  /// In en, this message translates to:
  /// **'Weak connection'**
  String get netHeadPoor;

  /// No description provided for @netHeadOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection'**
  String get netHeadOffline;

  /// No description provided for @eventErrNanWifiOff.
  ///
  /// In en, this message translates to:
  /// **'Turn on Wi-Fi for direct sync (no router needed).'**
  String get eventErrNanWifiOff;

  /// No description provided for @eventErrHotspotUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Cannot create a hotspot for guests without Wi-Fi. Turn on Wi-Fi (no router needed) and try again.'**
  String get eventErrHotspotUnavailable;

  /// No description provided for @startupUpdateOpenStore.
  ///
  /// In en, this message translates to:
  /// **'Update now'**
  String get startupUpdateOpenStore;

  /// No description provided for @permissionCameraTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera access needed'**
  String get permissionCameraTitle;

  /// No description provided for @permissionCameraBody.
  ///
  /// In en, this message translates to:
  /// **'Crowd needs camera access to scan event QR codes. Enable it in Settings.'**
  String get permissionCameraBody;

  /// No description provided for @permissionNearbyTitle.
  ///
  /// In en, this message translates to:
  /// **'Nearby devices needed'**
  String get permissionNearbyTitle;

  /// No description provided for @permissionNearbyBody.
  ///
  /// In en, this message translates to:
  /// **'Crowd uses Nearby devices and Bluetooth to find and sync with phones around you. Enable it in Settings.'**
  String get permissionNearbyBody;

  /// No description provided for @actionOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get actionOpenSettings;

  /// Inline Setup notice shown when Flash effect is selected on a device without camera flash hardware
  ///
  /// In en, this message translates to:
  /// **'No flashlight on this device'**
  String get settingsFlashNoHardware;

  /// Calm matte error fallback card title when a widget fails to render
  ///
  /// In en, this message translates to:
  /// **'Something stopped'**
  String get errorSurfaceTitle;

  /// Calm matte error fallback card body when a widget fails to render
  ///
  /// In en, this message translates to:
  /// **'Return or reopen Crowd to continue.'**
  String get errorSurfaceBody;

  /// Dialog title (issue-110): Android Wi-Fi radio is off; avoid the words Wi-Fi/internet
  ///
  /// In en, this message translates to:
  /// **'Let other phones find you'**
  String get connFixRadioTitle;

  /// Dialog body: tapping the button opens the system Wi-Fi panel with one switch
  ///
  /// In en, this message translates to:
  /// **'Tap Turn on, then flip the switch in the window that opens. You don\'t need to choose anything else.'**
  String get connFixRadioBody;

  /// Button that opens the system Wi-Fi switch
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get connFixRadioAction;

  /// Dismiss button for an optional prompt
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get actionNotNow;

  /// Dialog title: phones are not on a shared network
  ///
  /// In en, this message translates to:
  /// **'Phones can\'t see each other yet'**
  String get connFixSameTitle;

  /// Android/default body: put phones on one network
  ///
  /// In en, this message translates to:
  /// **'Put every phone on the same network: at home, at the venue, or turn on the hotspot on one phone and join it from the others.'**
  String get connFixSameBody;

  /// iPhone body: an iPhone needs a shared network
  ///
  /// In en, this message translates to:
  /// **'An iPhone finds other phones only through a shared network. Open Settings on every phone and pick the same one: at home, at the venue, or one phone\'s hotspot.'**
  String get connFixSameBodyIos;

  /// Do Not Disturb prompt title before the first show
  ///
  /// In en, this message translates to:
  /// **'No interruptions during the show'**
  String get dndPromptTitle;

  /// Android: grant Do Not Disturb access in the system list
  ///
  /// In en, this message translates to:
  /// **'Crowd can silence calls and notifications while the lights run, and turn them back on afterwards. Tap Allow, then switch Crowd on in the list.'**
  String get dndPromptBody;

  /// Button that opens the Do Not Disturb access list
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get dndPromptAllow;

  /// Home nearby card label when no phones can be found
  ///
  /// In en, this message translates to:
  /// **'Can\'t see other phones'**
  String get homeNearbyNoPhones;

  /// Home nearby card subtitle: tap opens a how-to dialog
  ///
  /// In en, this message translates to:
  /// **'Tap to see what to do'**
  String get homeNearbyHowTo;

  /// No description provided for @betaConfirmEnableBody.
  ///
  /// In en, this message translates to:
  /// **'Your phone will send us anonymous info when something goes wrong and which features you use — so we can fix problems and make the lights follow the music better. We never hear your audio and never know who you are.'**
  String get betaConfirmEnableBody;

  /// No description provided for @notifReminderTitle.
  ///
  /// In en, this message translates to:
  /// **'Crowd.'**
  String get notifReminderTitle;

  /// No description provided for @notifReminderBody1.
  ///
  /// In en, this message translates to:
  /// **'Tonight’s crowd needs a light.'**
  String get notifReminderBody1;

  /// No description provided for @notifReminderBody2.
  ///
  /// In en, this message translates to:
  /// **'One beat. Every light.'**
  String get notifReminderBody2;

  /// No description provided for @notifReminderBody3.
  ///
  /// In en, this message translates to:
  /// **'Going out tonight? Bring the lights.'**
  String get notifReminderBody3;

  /// No description provided for @notifChannelName.
  ///
  /// In en, this message translates to:
  /// **'Daily reminder'**
  String get notifChannelName;

  /// No description provided for @notifChannelDesc.
  ///
  /// In en, this message translates to:
  /// **'Short evening reminder before tonight’s show.'**
  String get notifChannelDesc;

  /// No description provided for @iosShowDndTip.
  ///
  /// In en, this message translates to:
  /// **'Turn on **Do Not Disturb** or **Airplane Mode** so notifications don\'t interrupt the show.'**
  String get iosShowDndTip;

  /// No description provided for @preJoinCta.
  ///
  /// In en, this message translates to:
  /// **'Join show'**
  String get preJoinCta;

  /// No description provided for @hostLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Show is still live'**
  String get hostLeaveTitle;

  /// No description provided for @hostLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 guest is connected.} other{{count} guests are connected.}}'**
  String hostLeaveBody(int count);

  /// No description provided for @hostLeaveKeepLive.
  ///
  /// In en, this message translates to:
  /// **'Keep live in background'**
  String get hostLeaveKeepLive;

  /// No description provided for @hostLeaveEndShow.
  ///
  /// In en, this message translates to:
  /// **'End show'**
  String get hostLeaveEndShow;

  /// No description provided for @guestLimitTitle.
  ///
  /// In en, this message translates to:
  /// **'Guest limit'**
  String get guestLimitTitle;

  /// No description provided for @guestLimitSub.
  ///
  /// In en, this message translates to:
  /// **'Safe limit for this connection: up to {max} guests.'**
  String guestLimitSub(int max);

  /// No description provided for @homeReturnToShow.
  ///
  /// In en, this message translates to:
  /// **'Return to your show'**
  String get homeReturnToShow;

  /// No description provided for @homeNearbyNoneCalm.
  ///
  /// In en, this message translates to:
  /// **'No shows yet'**
  String get homeNearbyNoneCalm;

  /// No description provided for @homeNearbyRejoin.
  ///
  /// In en, this message translates to:
  /// **'Back to {name}'**
  String homeNearbyRejoin(String name);

  /// No description provided for @homeNearbyRejoinMeta.
  ///
  /// In en, this message translates to:
  /// **'Tap to rejoin'**
  String get homeNearbyRejoinMeta;

  /// No description provided for @homeNearbyManyCount.
  ///
  /// In en, this message translates to:
  /// **'{count} shows nearby'**
  String homeNearbyManyCount(int count);

  /// No description provided for @shareLink.
  ///
  /// In en, this message translates to:
  /// **'Share link'**
  String get shareLink;

  /// Fallback event name when the host leaves the name empty
  ///
  /// In en, this message translates to:
  /// **'Party {code}'**
  String defaultEventName(String code);

  /// No description provided for @settingsSafety.
  ///
  /// In en, this message translates to:
  /// **'Comfort mode'**
  String get settingsSafety;

  /// No description provided for @settingsTorch.
  ///
  /// In en, this message translates to:
  /// **'Allow flashlight'**
  String get settingsTorch;

  /// No description provided for @settingsBetaPoint1.
  ///
  /// In en, this message translates to:
  /// **'Better beat detection'**
  String get settingsBetaPoint1;

  /// No description provided for @settingsBetaPoint2.
  ///
  /// In en, this message translates to:
  /// **'Smoother lights on every phone'**
  String get settingsBetaPoint2;

  /// No description provided for @settingsBetaPoint3.
  ///
  /// In en, this message translates to:
  /// **'Fewer crashes'**
  String get settingsBetaPoint3;

  /// No description provided for @settingsBetaNever.
  ///
  /// In en, this message translates to:
  /// **'* Never sent: sound, personal data or location.'**
  String get settingsBetaNever;

  /// No description provided for @safetyIntro.
  ///
  /// In en, this message translates to:
  /// **'Adapt the show to how you feel.'**
  String get safetyIntro;

  /// No description provided for @carefulTitle.
  ///
  /// In en, this message translates to:
  /// **'Comfort mode'**
  String get carefulTitle;

  /// No description provided for @carefulBody.
  ///
  /// In en, this message translates to:
  /// **'No Flash or flashlight, calmer colour changes.'**
  String get carefulBody;

  /// No description provided for @safetyNotSafe.
  ///
  /// In en, this message translates to:
  /// **'It does not remove all risk and does not control other lights at the venue.'**
  String get safetyNotSafe;

  /// No description provided for @safetyUnwell.
  ///
  /// In en, this message translates to:
  /// **'If you feel unwell, stop and see a doctor.'**
  String get safetyUnwell;

  /// No description provided for @homeNearbyWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for a show'**
  String get homeNearbyWaiting;

  /// No description provided for @homeNearbyWaitingMeta.
  ///
  /// In en, this message translates to:
  /// **'It shows up here by itself'**
  String get homeNearbyWaitingMeta;

  /// No description provided for @demoShowNoConnect.
  ///
  /// In en, this message translates to:
  /// **'This is a demo show, there is nothing to connect to.'**
  String get demoShowNoConnect;

  /// No description provided for @homeNearbyTitle.
  ///
  /// In en, this message translates to:
  /// **'Join a show'**
  String get homeNearbyTitle;

  /// No description provided for @homeNearbyNoneYet.
  ///
  /// In en, this message translates to:
  /// **'None nearby yet'**
  String get homeNearbyNoneYet;

  /// No description provided for @homeNearbyManyShort.
  ///
  /// In en, this message translates to:
  /// **'{count} nearby'**
  String homeNearbyManyShort(int count);

  /// No description provided for @comfortFlashesTitle.
  ///
  /// In en, this message translates to:
  /// **'Fewer flashes'**
  String get comfortFlashesTitle;

  /// No description provided for @comfortFlashesBody.
  ///
  /// In en, this message translates to:
  /// **'Softer, slower changes'**
  String get comfortFlashesBody;

  /// No description provided for @comfortLightTitle.
  ///
  /// In en, this message translates to:
  /// **'Softer light'**
  String get comfortLightTitle;

  /// No description provided for @comfortLightBody.
  ///
  /// In en, this message translates to:
  /// **'Less bright, less blue'**
  String get comfortLightBody;

  /// No description provided for @comfortMotionTitle.
  ///
  /// In en, this message translates to:
  /// **'Less motion'**
  String get comfortMotionTitle;

  /// No description provided for @comfortMotionBody.
  ///
  /// In en, this message translates to:
  /// **'No moving rings or waves'**
  String get comfortMotionBody;

  /// No description provided for @comfortColoursTitle.
  ///
  /// In en, this message translates to:
  /// **'Clearer colours'**
  String get comfortColoursTitle;

  /// No description provided for @comfortColoursBody.
  ///
  /// In en, this message translates to:
  /// **'Pairs that are easy to tell apart'**
  String get comfortColoursBody;

  /// No description provided for @comfortPreviewNote.
  ///
  /// In en, this message translates to:
  /// **'Test build: the four settings below do not work yet.'**
  String get comfortPreviewNote;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'de',
    'en',
    'es',
    'fr',
    'hr',
    'id',
    'it',
    'pt',
    'sl',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'fr':
      return AppLocalizationsFr();
    case 'hr':
      return AppLocalizationsHr();
    case 'id':
      return AppLocalizationsId();
    case 'it':
      return AppLocalizationsIt();
    case 'pt':
      return AppLocalizationsPt();
    case 'sl':
      return AppLocalizationsSl();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}

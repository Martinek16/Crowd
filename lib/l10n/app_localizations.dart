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

  /// Home tagline, plain part before the highlighted words
  ///
  /// In en, this message translates to:
  /// **'Turn your phone into a '**
  String get homeTaglinePrefix;

  /// Home tagline, highlighted/colored part
  ///
  /// In en, this message translates to:
  /// **'light show'**
  String get homeTaglineHighlight;

  /// No description provided for @homeWorksOffline.
  ///
  /// In en, this message translates to:
  /// **'WORKS OFFLINE'**
  String get homeWorksOffline;

  /// No description provided for @homeNoLogin.
  ///
  /// In en, this message translates to:
  /// **'NO LOGIN'**
  String get homeNoLogin;

  /// Home bottom link + settings sheet title
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get settingsAndPrivacy;

  /// No description provided for @joinGroupTitle.
  ///
  /// In en, this message translates to:
  /// **'Join Group'**
  String get joinGroupTitle;

  /// No description provided for @joinGroupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Sync to a friend\'s show'**
  String get joinGroupSubtitle;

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

  /// No description provided for @usernameChooseTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose a username'**
  String get usernameChooseTitle;

  /// No description provided for @usernameChooseSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Use the same username on any device to access your events.'**
  String get usernameChooseSubtitle;

  /// No description provided for @usernameErrMin.
  ///
  /// In en, this message translates to:
  /// **'Min 3 characters'**
  String get usernameErrMin;

  /// No description provided for @usernameErrMax.
  ///
  /// In en, this message translates to:
  /// **'Max 20 characters'**
  String get usernameErrMax;

  /// No description provided for @usernameErrChars.
  ///
  /// In en, this message translates to:
  /// **'Letters, numbers and _ only'**
  String get usernameErrChars;

  /// No description provided for @usernameErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'Username not found. Contact support to get access.'**
  String get usernameErrNotFound;

  /// No description provided for @actionContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get actionContinue;

  /// No description provided for @betaTitle.
  ///
  /// In en, this message translates to:
  /// **'Join the Beta Programme'**
  String get betaTitle;

  /// No description provided for @betaBody.
  ///
  /// In en, this message translates to:
  /// **'Help us improve Crowd by sharing anonymous device and performance data. No personal info — just the stats we need to make the app better for everyone.'**
  String get betaBody;

  /// No description provided for @betaInfoDevice.
  ///
  /// In en, this message translates to:
  /// **'Device model and OS version'**
  String get betaInfoDevice;

  /// No description provided for @betaInfoNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network type (Wi-Fi / NAN / BLE)'**
  String get betaInfoNetwork;

  /// No description provided for @betaInfoPerformance.
  ///
  /// In en, this message translates to:
  /// **'App performance and sync quality'**
  String get betaInfoPerformance;

  /// No description provided for @betaInfoNoPersonal.
  ///
  /// In en, this message translates to:
  /// **'No contacts, personal identifiers, or usage history'**
  String get betaInfoNoPersonal;

  /// No description provided for @betaJoin.
  ///
  /// In en, this message translates to:
  /// **'Join Beta'**
  String get betaJoin;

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

  /// No description provided for @actionTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get actionTryAgain;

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

  /// No description provided for @actionSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get actionSkip;

  /// No description provided for @actionSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get actionSend;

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

  /// No description provided for @orgMyEvents.
  ///
  /// In en, this message translates to:
  /// **'My Events'**
  String get orgMyEvents;

  /// No description provided for @orgNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get orgNew;

  /// No description provided for @orgNoEventsTitle.
  ///
  /// In en, this message translates to:
  /// **'No events yet'**
  String get orgNoEventsTitle;

  /// No description provided for @orgNoEventsBody.
  ///
  /// In en, this message translates to:
  /// **'Create your first event and take control of your light show.'**
  String get orgNoEventsBody;

  /// No description provided for @orgCreateEvent.
  ///
  /// In en, this message translates to:
  /// **'Create event'**
  String get orgCreateEvent;

  /// No description provided for @orgNewEvent.
  ///
  /// In en, this message translates to:
  /// **'New event'**
  String get orgNewEvent;

  /// No description provided for @orgRenameEvent.
  ///
  /// In en, this message translates to:
  /// **'Rename event'**
  String get orgRenameEvent;

  /// No description provided for @orgEnterEventName.
  ///
  /// In en, this message translates to:
  /// **'Enter an event name'**
  String get orgEnterEventName;

  /// No description provided for @orgEditEvent.
  ///
  /// In en, this message translates to:
  /// **'Edit event'**
  String get orgEditEvent;

  /// No description provided for @orgEditEventDesc.
  ///
  /// In en, this message translates to:
  /// **'Change name or icon'**
  String get orgEditEventDesc;

  /// No description provided for @orgDeleteEvent.
  ///
  /// In en, this message translates to:
  /// **'Delete event'**
  String get orgDeleteEvent;

  /// No description provided for @orgDeleteEventDesc.
  ///
  /// In en, this message translates to:
  /// **'Permanently removes the event and all its data'**
  String get orgDeleteEventDesc;

  /// No description provided for @orgDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"?'**
  String orgDeleteConfirm(String name);

  /// No description provided for @orgDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get orgDelete;

  /// No description provided for @orgSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get orgSave;

  /// No description provided for @orgLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load events.'**
  String get orgLoadFailed;

  /// No description provided for @orgCreateFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to create event. Check your internet connection.'**
  String get orgCreateFailed;

  /// No description provided for @orgSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save changes. Check your connection.'**
  String get orgSaveFailed;

  /// No description provided for @orgDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to delete event.'**
  String get orgDeleteFailed;

  /// No description provided for @orgNeverOpened.
  ///
  /// In en, this message translates to:
  /// **'Never opened'**
  String get orgNeverOpened;

  /// No description provided for @orgToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get orgToday;

  /// No description provided for @orgYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get orgYesterday;

  /// No description provided for @orgDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{n}d ago'**
  String orgDaysAgo(int n);

  /// No description provided for @orgWeeksAgo.
  ///
  /// In en, this message translates to:
  /// **'{n}w ago'**
  String orgWeeksAgo(int n);

  /// No description provided for @orgMonthsAgo.
  ///
  /// In en, this message translates to:
  /// **'{n}mo ago'**
  String orgMonthsAgo(int n);

  /// No description provided for @commonLive.
  ///
  /// In en, this message translates to:
  /// **'LIVE'**
  String get commonLive;

  /// No description provided for @commonDemo.
  ///
  /// In en, this message translates to:
  /// **'DEMO'**
  String get commonDemo;

  /// No description provided for @orgDashStopBeforeReset.
  ///
  /// In en, this message translates to:
  /// **'Stop the event before resetting the join code.'**
  String get orgDashStopBeforeReset;

  /// No description provided for @orgDashResetTitle.
  ///
  /// In en, this message translates to:
  /// **'Reset join code?'**
  String get orgDashResetTitle;

  /// No description provided for @orgDashResetBody.
  ///
  /// In en, this message translates to:
  /// **'This generates a new 6-character code and QR.\n\nGuests with the old code or QR will no longer be able to join.'**
  String get orgDashResetBody;

  /// No description provided for @orgDashResetConfirm.
  ///
  /// In en, this message translates to:
  /// **'Reset code'**
  String get orgDashResetConfirm;

  /// No description provided for @orgDashResetFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to reset code. Check your connection.'**
  String get orgDashResetFailed;

  /// No description provided for @orgDashSaveNameFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to save name. Check your connection.'**
  String get orgDashSaveNameFailed;

  /// No description provided for @orgDashMaxPinned.
  ///
  /// In en, this message translates to:
  /// **'Maximum 8 pinned presets. Unpin one first.'**
  String get orgDashMaxPinned;

  /// No description provided for @orgDashPresetRemoved.
  ///
  /// In en, this message translates to:
  /// **'This preset will be removed.'**
  String get orgDashPresetRemoved;

  /// No description provided for @orgDashStopShowTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop show?'**
  String get orgDashStopShowTitle;

  /// No description provided for @orgDashStopShowBody.
  ///
  /// In en, this message translates to:
  /// **'The light show will pause for all {guests} connected guests. They stay connected.'**
  String orgDashStopShowBody(int guests);

  /// No description provided for @orgDashStopShowHold.
  ///
  /// In en, this message translates to:
  /// **'Hold to stop show'**
  String get orgDashStopShowHold;

  /// No description provided for @orgDashKeepRunning.
  ///
  /// In en, this message translates to:
  /// **'Keep running'**
  String get orgDashKeepRunning;

  /// No description provided for @orgDashLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave dashboard?'**
  String get orgDashLeaveTitle;

  /// No description provided for @orgDashLeaveBody.
  ///
  /// In en, this message translates to:
  /// **'You will need to restart the event from the beginning.'**
  String get orgDashLeaveBody;

  /// No description provided for @orgDashLeaveHold.
  ///
  /// In en, this message translates to:
  /// **'Hold to exit'**
  String get orgDashLeaveHold;

  /// No description provided for @orgDashStay.
  ///
  /// In en, this message translates to:
  /// **'Stay'**
  String get orgDashStay;

  /// No description provided for @orgDashStopEventTitle.
  ///
  /// In en, this message translates to:
  /// **'Stop event?'**
  String get orgDashStopEventTitle;

  /// No description provided for @orgDashStopEventBodyActive.
  ///
  /// In en, this message translates to:
  /// **'This will disconnect all {guests} guests immediately.'**
  String orgDashStopEventBodyActive(int guests);

  /// No description provided for @orgDashStopEventBodyIdle.
  ///
  /// In en, this message translates to:
  /// **'This will end the event and close the lobby.'**
  String get orgDashStopEventBodyIdle;

  /// No description provided for @orgDashStopEventHold.
  ///
  /// In en, this message translates to:
  /// **'Hold to stop event'**
  String get orgDashStopEventHold;

  /// No description provided for @orgDashSettings.
  ///
  /// In en, this message translates to:
  /// **'SETTINGS'**
  String get orgDashSettings;

  /// No description provided for @orgDashShowSettings.
  ///
  /// In en, this message translates to:
  /// **'Show settings'**
  String get orgDashShowSettings;

  /// No description provided for @orgDashPhaseOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get orgDashPhaseOffline;

  /// No description provided for @orgDashOnline.
  ///
  /// In en, this message translates to:
  /// **'Online · {guests}'**
  String orgDashOnline(int guests);

  /// No description provided for @orgDashTabEvent.
  ///
  /// In en, this message translates to:
  /// **'Event'**
  String get orgDashTabEvent;

  /// No description provided for @orgDashTabShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get orgDashTabShow;

  /// No description provided for @orgDashTabFlow.
  ///
  /// In en, this message translates to:
  /// **'Flow'**
  String get orgDashTabFlow;

  /// No description provided for @orgDashTabControls.
  ///
  /// In en, this message translates to:
  /// **'Controls'**
  String get orgDashTabControls;

  /// No description provided for @orgDashTabAudience.
  ///
  /// In en, this message translates to:
  /// **'Audience'**
  String get orgDashTabAudience;

  /// No description provided for @orgDashTabAccess.
  ///
  /// In en, this message translates to:
  /// **'Access'**
  String get orgDashTabAccess;

  /// No description provided for @orgDashTabStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get orgDashTabStatus;

  /// No description provided for @orgDashSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get orgDashSettingsTitle;

  /// No description provided for @orgDashStartingScreen.
  ///
  /// In en, this message translates to:
  /// **'Starting screen'**
  String get orgDashStartingScreen;

  /// No description provided for @orgDashEndingScreen.
  ///
  /// In en, this message translates to:
  /// **'Ending screen'**
  String get orgDashEndingScreen;

  /// No description provided for @orgDashIntermission.
  ///
  /// In en, this message translates to:
  /// **'Intermission'**
  String get orgDashIntermission;

  /// No description provided for @orgDashStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting'**
  String get orgDashStarting;

  /// No description provided for @orgDashEndShort.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get orgDashEndShort;

  /// No description provided for @orgDashBlackoutActive.
  ///
  /// In en, this message translates to:
  /// **'Blackout active — tap to restore'**
  String get orgDashBlackoutActive;

  /// No description provided for @orgDashBlackout.
  ///
  /// In en, this message translates to:
  /// **'Blackout'**
  String get orgDashBlackout;

  /// No description provided for @orgDashBarPresets.
  ///
  /// In en, this message translates to:
  /// **'Presets'**
  String get orgDashBarPresets;

  /// No description provided for @orgDashBarInteractions.
  ///
  /// In en, this message translates to:
  /// **'Interactions'**
  String get orgDashBarInteractions;

  /// No description provided for @orgDashBarBeat.
  ///
  /// In en, this message translates to:
  /// **'Beat'**
  String get orgDashBarBeat;

  /// No description provided for @orgDashMessageFallback.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get orgDashMessageFallback;

  /// No description provided for @orgDashMicRequired.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission required'**
  String get orgDashMicRequired;

  /// No description provided for @orgDashWaitingToJoin.
  ///
  /// In en, this message translates to:
  /// **'Waiting to join ({count})'**
  String orgDashWaitingToJoin(int count);

  /// No description provided for @orgDashGuest.
  ///
  /// In en, this message translates to:
  /// **'Guest'**
  String get orgDashGuest;

  /// No description provided for @orgDashDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get orgDashDeny;

  /// No description provided for @orgDashAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get orgDashAllow;

  /// No description provided for @orgDashTabEventSub.
  ///
  /// In en, this message translates to:
  /// **'Name, icon & general info'**
  String get orgDashTabEventSub;

  /// No description provided for @orgDashTabShowSub.
  ///
  /// In en, this message translates to:
  /// **'Saved light effect presets'**
  String get orgDashTabShowSub;

  /// No description provided for @orgDashTabFlowSub.
  ///
  /// In en, this message translates to:
  /// **'Event timing & screens'**
  String get orgDashTabFlowSub;

  /// No description provided for @orgDashTabControlsSub.
  ///
  /// In en, this message translates to:
  /// **'Show mode & audience interactions'**
  String get orgDashTabControlsSub;

  /// No description provided for @orgDashTabAudienceSub.
  ///
  /// In en, this message translates to:
  /// **'Guest permissions & warnings'**
  String get orgDashTabAudienceSub;

  /// No description provided for @orgDashTabAccessSub.
  ///
  /// In en, this message translates to:
  /// **'Visibility & entry rules'**
  String get orgDashTabAccessSub;

  /// No description provided for @orgDashTabStatusSub.
  ///
  /// In en, this message translates to:
  /// **'Live event diagnostics'**
  String get orgDashTabStatusSub;

  /// No description provided for @orgDashSaveName.
  ///
  /// In en, this message translates to:
  /// **'Save name'**
  String get orgDashSaveName;

  /// No description provided for @orgDashSectionDescription.
  ///
  /// In en, this message translates to:
  /// **'DESCRIPTION'**
  String get orgDashSectionDescription;

  /// No description provided for @orgDashDescriptionHint.
  ///
  /// In en, this message translates to:
  /// **'Short tagline shown to guests when they join'**
  String get orgDashDescriptionHint;

  /// No description provided for @orgDashSaveDescription.
  ///
  /// In en, this message translates to:
  /// **'Save description'**
  String get orgDashSaveDescription;

  /// No description provided for @orgDashSectionInfo.
  ///
  /// In en, this message translates to:
  /// **'INFO'**
  String get orgDashSectionInfo;

  /// No description provided for @orgDashCodeCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied to clipboard'**
  String get orgDashCodeCopied;

  /// No description provided for @orgDashJoinCode.
  ///
  /// In en, this message translates to:
  /// **'Join code'**
  String get orgDashJoinCode;

  /// No description provided for @orgDashTapToCopy.
  ///
  /// In en, this message translates to:
  /// **'Tap to copy'**
  String get orgDashTapToCopy;

  /// No description provided for @orgDashResetJoinCode.
  ///
  /// In en, this message translates to:
  /// **'Reset join code'**
  String get orgDashResetJoinCode;

  /// No description provided for @orgDashGeneratesNewCode.
  ///
  /// In en, this message translates to:
  /// **'Generates a new code and QR'**
  String get orgDashGeneratesNewCode;

  /// No description provided for @orgDashSectionVisibility.
  ///
  /// In en, this message translates to:
  /// **'VISIBILITY'**
  String get orgDashSectionVisibility;

  /// No description provided for @orgDashPublicEvent.
  ///
  /// In en, this message translates to:
  /// **'Public event'**
  String get orgDashPublicEvent;

  /// No description provided for @orgDashPublicEventSub.
  ///
  /// In en, this message translates to:
  /// **'Visible in public event list'**
  String get orgDashPublicEventSub;

  /// No description provided for @orgDashSectionEntry.
  ///
  /// In en, this message translates to:
  /// **'ENTRY'**
  String get orgDashSectionEntry;

  /// No description provided for @orgDashLockEvent.
  ///
  /// In en, this message translates to:
  /// **'Lock event'**
  String get orgDashLockEvent;

  /// No description provided for @orgDashLockEventSub.
  ///
  /// In en, this message translates to:
  /// **'Require PIN to join'**
  String get orgDashLockEventSub;

  /// No description provided for @orgDashQrOnly.
  ///
  /// In en, this message translates to:
  /// **'QR code only'**
  String get orgDashQrOnly;

  /// No description provided for @orgDashQrOnlySub.
  ///
  /// In en, this message translates to:
  /// **'Disable text-code join — QR scan required'**
  String get orgDashQrOnlySub;

  /// No description provided for @orgDashSectionRules.
  ///
  /// In en, this message translates to:
  /// **'RULES'**
  String get orgDashSectionRules;

  /// No description provided for @orgDashAllowRejoin.
  ///
  /// In en, this message translates to:
  /// **'Allow re-join'**
  String get orgDashAllowRejoin;

  /// No description provided for @orgDashAllowRejoinSub.
  ///
  /// In en, this message translates to:
  /// **'Guests can rejoin after leaving'**
  String get orgDashAllowRejoinSub;

  /// No description provided for @orgDashAutoKick.
  ///
  /// In en, this message translates to:
  /// **'Auto-kick idle'**
  String get orgDashAutoKick;

  /// No description provided for @orgDashAutoKickSub.
  ///
  /// In en, this message translates to:
  /// **'Remove guests inactive for {minutes} min'**
  String orgDashAutoKickSub(int minutes);

  /// No description provided for @orgDashIdleTimeout.
  ///
  /// In en, this message translates to:
  /// **'Idle timeout'**
  String get orgDashIdleTimeout;

  /// No description provided for @orgDashIdleTimeoutSub.
  ///
  /// In en, this message translates to:
  /// **'Minutes before an inactive guest is removed'**
  String get orgDashIdleTimeoutSub;

  /// No description provided for @orgDashSectionJoining.
  ///
  /// In en, this message translates to:
  /// **'JOINING'**
  String get orgDashSectionJoining;

  /// No description provided for @orgDashApproveGuests.
  ///
  /// In en, this message translates to:
  /// **'Approve guests'**
  String get orgDashApproveGuests;

  /// No description provided for @orgDashApproveGuestsSub.
  ///
  /// In en, this message translates to:
  /// **'Manually confirm every join request before they enter'**
  String get orgDashApproveGuestsSub;

  /// No description provided for @orgDashLateJoin.
  ///
  /// In en, this message translates to:
  /// **'Late join'**
  String get orgDashLateJoin;

  /// No description provided for @orgDashLateJoinSub.
  ///
  /// In en, this message translates to:
  /// **'Allow guests to join after the show has started'**
  String get orgDashLateJoinSub;

  /// No description provided for @orgDashSectionPermissions.
  ///
  /// In en, this message translates to:
  /// **'PERMISSIONS'**
  String get orgDashSectionPermissions;

  /// No description provided for @orgDashGuestReactions.
  ///
  /// In en, this message translates to:
  /// **'Guest reactions'**
  String get orgDashGuestReactions;

  /// No description provided for @orgDashGuestReactionsSub.
  ///
  /// In en, this message translates to:
  /// **'Guests can send emoji reactions visible to the host'**
  String get orgDashGuestReactionsSub;

  /// No description provided for @orgDashGuestEffects.
  ///
  /// In en, this message translates to:
  /// **'Guest effects'**
  String get orgDashGuestEffects;

  /// No description provided for @orgDashGuestEffectsSub.
  ///
  /// In en, this message translates to:
  /// **'Guests can choose their own light effect'**
  String get orgDashGuestEffectsSub;

  /// No description provided for @orgDashSectionCapacity.
  ///
  /// In en, this message translates to:
  /// **'CAPACITY'**
  String get orgDashSectionCapacity;

  /// No description provided for @orgDashMaxGuests.
  ///
  /// In en, this message translates to:
  /// **'Max guests'**
  String get orgDashMaxGuests;

  /// No description provided for @orgDashMaxGuestsRecommended.
  ///
  /// In en, this message translates to:
  /// **'Recommended for current network: {n}'**
  String orgDashMaxGuestsRecommended(int n);

  /// No description provided for @orgDashMaxGuestsSub.
  ///
  /// In en, this message translates to:
  /// **'Limit how many guests can join'**
  String get orgDashMaxGuestsSub;

  /// No description provided for @orgDashSuggest.
  ///
  /// In en, this message translates to:
  /// **'Suggest {n}'**
  String orgDashSuggest(int n);

  /// No description provided for @orgDashCapacityWarning.
  ///
  /// In en, this message translates to:
  /// **'Capacity warning'**
  String get orgDashCapacityWarning;

  /// No description provided for @orgDashCapacityWarningSub.
  ///
  /// In en, this message translates to:
  /// **'Notify when the room is getting full'**
  String get orgDashCapacityWarningSub;

  /// No description provided for @orgDashSectionSafety.
  ///
  /// In en, this message translates to:
  /// **'SAFETY'**
  String get orgDashSectionSafety;

  /// No description provided for @orgDashFlashWarning.
  ///
  /// In en, this message translates to:
  /// **'Flash warning'**
  String get orgDashFlashWarning;

  /// No description provided for @orgDashFlashWarningSub.
  ///
  /// In en, this message translates to:
  /// **'Show photosensitivity notice to guests on join'**
  String get orgDashFlashWarningSub;

  /// No description provided for @orgDashLive.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get orgDashLive;

  /// No description provided for @orgDashEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get orgDashEdit;

  /// No description provided for @orgDashSectionMode.
  ///
  /// In en, this message translates to:
  /// **'MODE'**
  String get orgDashSectionMode;

  /// No description provided for @orgDashManualBeat.
  ///
  /// In en, this message translates to:
  /// **'Manual beat'**
  String get orgDashManualBeat;

  /// No description provided for @orgDashManualBeatSub.
  ///
  /// In en, this message translates to:
  /// **'Tap screen to trigger beats'**
  String get orgDashManualBeatSub;

  /// No description provided for @orgDashManualBeatTitle.
  ///
  /// In en, this message translates to:
  /// **'Manual beat mode'**
  String get orgDashManualBeatTitle;

  /// No description provided for @orgDashManualBeatBody.
  ///
  /// In en, this message translates to:
  /// **'In manual mode, the phone stops listening to music. Effects change only when you tap the Beat button on the dashboard.\n\nUse this for full manual control over the light show.'**
  String get orgDashManualBeatBody;

  /// No description provided for @orgDashEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable'**
  String get orgDashEnable;

  /// No description provided for @orgDashOpenBeatPad.
  ///
  /// In en, this message translates to:
  /// **'Open Beat Pad'**
  String get orgDashOpenBeatPad;

  /// No description provided for @orgDashAutomaticBeat.
  ///
  /// In en, this message translates to:
  /// **'Automatic – beat detected from mic'**
  String get orgDashAutomaticBeat;

  /// No description provided for @orgDashStrobeMode.
  ///
  /// In en, this message translates to:
  /// **'Strobe mode'**
  String get orgDashStrobeMode;

  /// No description provided for @orgDashStrobeModeSub.
  ///
  /// In en, this message translates to:
  /// **'Flash at fixed rate — ignores music'**
  String get orgDashStrobeModeSub;

  /// No description provided for @orgDashStrobeBody.
  ///
  /// In en, this message translates to:
  /// **'Strobe flashes at a fixed rate. This can trigger photosensitive epilepsy.\n\nOnly use if guests have been warned.'**
  String get orgDashStrobeBody;

  /// No description provided for @orgDashEnableStrobe.
  ///
  /// In en, this message translates to:
  /// **'Enable strobe'**
  String get orgDashEnableStrobe;

  /// No description provided for @orgDashStrobeRate.
  ///
  /// In en, this message translates to:
  /// **'Strobe rate'**
  String get orgDashStrobeRate;

  /// No description provided for @orgDashSectionInteractions.
  ///
  /// In en, this message translates to:
  /// **'INTERACTIONS'**
  String get orgDashSectionInteractions;

  /// No description provided for @orgDashSectionStart.
  ///
  /// In en, this message translates to:
  /// **'START'**
  String get orgDashSectionStart;

  /// No description provided for @orgDashScheduledStart.
  ///
  /// In en, this message translates to:
  /// **'Scheduled start'**
  String get orgDashScheduledStart;

  /// No description provided for @orgDashStartsImmediately.
  ///
  /// In en, this message translates to:
  /// **'Starts immediately on tap'**
  String get orgDashStartsImmediately;

  /// No description provided for @orgDashStartsScheduled.
  ///
  /// In en, this message translates to:
  /// **'Starts at scheduled time'**
  String get orgDashStartsScheduled;

  /// No description provided for @orgDashScheduled.
  ///
  /// In en, this message translates to:
  /// **'Scheduled'**
  String get orgDashScheduled;

  /// No description provided for @orgDashKeepAppOpen.
  ///
  /// In en, this message translates to:
  /// **'Keep app open · Be at the venue'**
  String get orgDashKeepAppOpen;

  /// No description provided for @orgDashSectionScreens.
  ///
  /// In en, this message translates to:
  /// **'SCREENS'**
  String get orgDashSectionScreens;

  /// No description provided for @orgDashStartingScreenSub.
  ///
  /// In en, this message translates to:
  /// **'Shown when the show begins'**
  String get orgDashStartingScreenSub;

  /// No description provided for @orgDashIntermissionSub.
  ///
  /// In en, this message translates to:
  /// **'Shown while guests wait'**
  String get orgDashIntermissionSub;

  /// No description provided for @orgDashEndingScreenSub.
  ///
  /// In en, this message translates to:
  /// **'Shown when the event ends'**
  String get orgDashEndingScreenSub;

  /// No description provided for @orgDashChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get orgDashChoose;

  /// No description provided for @orgDashImageImportSoon.
  ///
  /// In en, this message translates to:
  /// **'Image import coming soon'**
  String get orgDashImageImportSoon;

  /// No description provided for @orgDashChooseImage.
  ///
  /// In en, this message translates to:
  /// **'Choose image'**
  String get orgDashChooseImage;

  /// No description provided for @orgDashLogoHint.
  ///
  /// In en, this message translates to:
  /// **'Your logo or graphic — branded screen shown to guests'**
  String get orgDashLogoHint;

  /// No description provided for @orgDashSectionEvent.
  ///
  /// In en, this message translates to:
  /// **'EVENT'**
  String get orgDashSectionEvent;

  /// No description provided for @orgDashPhase.
  ///
  /// In en, this message translates to:
  /// **'Phase'**
  String get orgDashPhase;

  /// No description provided for @orgDashGuests.
  ///
  /// In en, this message translates to:
  /// **'Guests'**
  String get orgDashGuests;

  /// No description provided for @orgDashDuration.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get orgDashDuration;

  /// No description provided for @orgDashEffect.
  ///
  /// In en, this message translates to:
  /// **'Effect'**
  String get orgDashEffect;

  /// No description provided for @orgDashPalette.
  ///
  /// In en, this message translates to:
  /// **'Palette'**
  String get orgDashPalette;

  /// No description provided for @orgDashSectionAudio.
  ///
  /// In en, this message translates to:
  /// **'AUDIO'**
  String get orgDashSectionAudio;

  /// No description provided for @orgDashEnergy.
  ///
  /// In en, this message translates to:
  /// **'Energy'**
  String get orgDashEnergy;

  /// No description provided for @orgDashBpmConfidence.
  ///
  /// In en, this message translates to:
  /// **'BPM confidence'**
  String get orgDashBpmConfidence;

  /// No description provided for @orgDashBrightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get orgDashBrightness;

  /// No description provided for @orgDashIoiBuffer.
  ///
  /// In en, this message translates to:
  /// **'IOI buffer'**
  String get orgDashIoiBuffer;

  /// No description provided for @orgDashSectionSignal.
  ///
  /// In en, this message translates to:
  /// **'SIGNAL'**
  String get orgDashSectionSignal;

  /// No description provided for @orgDashTransport.
  ///
  /// In en, this message translates to:
  /// **'Transport'**
  String get orgDashTransport;

  /// No description provided for @orgDashNotChecked.
  ///
  /// In en, this message translates to:
  /// **'Not checked'**
  String get orgDashNotChecked;

  /// No description provided for @orgDashSyncAge.
  ///
  /// In en, this message translates to:
  /// **'Sync age'**
  String get orgDashSyncAge;

  /// No description provided for @orgDashAudioLag.
  ///
  /// In en, this message translates to:
  /// **'Audio lag'**
  String get orgDashAudioLag;

  /// No description provided for @orgDashLatency.
  ///
  /// In en, this message translates to:
  /// **'Latency'**
  String get orgDashLatency;

  /// No description provided for @orgDashRunSignalCheck.
  ///
  /// In en, this message translates to:
  /// **'Run signal check'**
  String get orgDashRunSignalCheck;

  /// No description provided for @orgDashSectionDisplay.
  ///
  /// In en, this message translates to:
  /// **'DISPLAY'**
  String get orgDashSectionDisplay;

  /// No description provided for @orgDashLiveStatsBar.
  ///
  /// In en, this message translates to:
  /// **'Live stats bar'**
  String get orgDashLiveStatsBar;

  /// No description provided for @orgDashLiveStatsBarSub.
  ///
  /// In en, this message translates to:
  /// **'Show BPM, sync & audio metrics above preview'**
  String get orgDashLiveStatsBarSub;

  /// No description provided for @orgDashSectionPresets.
  ///
  /// In en, this message translates to:
  /// **'PRESETS'**
  String get orgDashSectionPresets;

  /// No description provided for @orgDashNoPresets.
  ///
  /// In en, this message translates to:
  /// **'No presets yet — tap New to save the current look.'**
  String get orgDashNoPresets;

  /// No description provided for @orgDashStartsIn.
  ///
  /// In en, this message translates to:
  /// **'Starts in {time}'**
  String orgDashStartsIn(String time);

  /// No description provided for @orgDashScheduleEvent.
  ///
  /// In en, this message translates to:
  /// **'Schedule event'**
  String get orgDashScheduleEvent;

  /// No description provided for @orgDashStartEvent.
  ///
  /// In en, this message translates to:
  /// **'Start event'**
  String get orgDashStartEvent;

  /// No description provided for @orgDashStopEvent.
  ///
  /// In en, this message translates to:
  /// **'Stop event'**
  String get orgDashStopEvent;

  /// No description provided for @orgDashStartShow.
  ///
  /// In en, this message translates to:
  /// **'Start show'**
  String get orgDashStartShow;

  /// No description provided for @orgDashStopShow.
  ///
  /// In en, this message translates to:
  /// **'Stop show'**
  String get orgDashStopShow;

  /// No description provided for @orgDashNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get orgDashNew;

  /// No description provided for @orgDashSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get orgDashSave;

  /// No description provided for @orgDashTypeMessage.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get orgDashTypeMessage;

  /// No description provided for @orgDashStrobeRateSub.
  ///
  /// In en, this message translates to:
  /// **'{hz} flashes per second'**
  String orgDashStrobeRateSub(int hz);

  /// No description provided for @orgDashTypeRaffle.
  ///
  /// In en, this message translates to:
  /// **'Raffle'**
  String get orgDashTypeRaffle;

  /// No description provided for @orgDashTypePoll.
  ///
  /// In en, this message translates to:
  /// **'Poll'**
  String get orgDashTypePoll;

  /// No description provided for @orgDashEditInteraction.
  ///
  /// In en, this message translates to:
  /// **'Edit interaction'**
  String get orgDashEditInteraction;

  /// No description provided for @orgDashNewInteraction.
  ///
  /// In en, this message translates to:
  /// **'New interaction'**
  String get orgDashNewInteraction;

  /// No description provided for @orgDashName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get orgDashName;

  /// No description provided for @orgDashRaffleName.
  ///
  /// In en, this message translates to:
  /// **'Raffle name'**
  String get orgDashRaffleName;

  /// No description provided for @orgDashHowManyWinners.
  ///
  /// In en, this message translates to:
  /// **'How many winners'**
  String get orgDashHowManyWinners;

  /// No description provided for @orgDashWriteMessage.
  ///
  /// In en, this message translates to:
  /// **'Write your message here'**
  String get orgDashWriteMessage;

  /// No description provided for @orgDashQuestion.
  ///
  /// In en, this message translates to:
  /// **'Question'**
  String get orgDashQuestion;

  /// No description provided for @orgDashPollQuestion.
  ///
  /// In en, this message translates to:
  /// **'Poll question'**
  String get orgDashPollQuestion;

  /// No description provided for @orgDashAnswers.
  ///
  /// In en, this message translates to:
  /// **'Answers'**
  String get orgDashAnswers;

  /// No description provided for @orgDashOptionN.
  ///
  /// In en, this message translates to:
  /// **'Option {n}'**
  String orgDashOptionN(int n);

  /// No description provided for @orgDashAddOption.
  ///
  /// In en, this message translates to:
  /// **'Add option'**
  String get orgDashAddOption;

  /// No description provided for @orgDashNoGuestsConnected.
  ///
  /// In en, this message translates to:
  /// **'No guests connected'**
  String get orgDashNoGuestsConnected;

  /// No description provided for @orgDashReroll.
  ///
  /// In en, this message translates to:
  /// **'Re-roll'**
  String get orgDashReroll;

  /// No description provided for @orgDashPickWinner.
  ///
  /// In en, this message translates to:
  /// **'Pick winner'**
  String get orgDashPickWinner;

  /// No description provided for @orgDashSendToGuests.
  ///
  /// In en, this message translates to:
  /// **'Send to guests'**
  String get orgDashSendToGuests;

  /// No description provided for @orgDashResendPoll.
  ///
  /// In en, this message translates to:
  /// **'Re-send poll'**
  String get orgDashResendPoll;

  /// No description provided for @orgDashSendPoll.
  ///
  /// In en, this message translates to:
  /// **'Send poll'**
  String get orgDashSendPoll;

  /// No description provided for @orgDashStartingSoon.
  ///
  /// In en, this message translates to:
  /// **'Starting soon'**
  String get orgDashStartingSoon;

  /// No description provided for @orgDashApplyNow.
  ///
  /// In en, this message translates to:
  /// **'Apply now'**
  String get orgDashApplyNow;

  /// No description provided for @orgDashTapBeat.
  ///
  /// In en, this message translates to:
  /// **'TAP BEAT'**
  String get orgDashTapBeat;

  /// No description provided for @orgDashInviteGuests.
  ///
  /// In en, this message translates to:
  /// **'Invite guests'**
  String get orgDashInviteGuests;

  /// No description provided for @orgDashInviteGuestsBody.
  ///
  /// In en, this message translates to:
  /// **'Ask guests to scan the QR code in the Crowd app.'**
  String get orgDashInviteGuestsBody;

  /// No description provided for @orgDashChoose2Colors.
  ///
  /// In en, this message translates to:
  /// **'Choose 2 colors'**
  String get orgDashChoose2Colors;

  /// No description provided for @orgDashColorPickHint.
  ///
  /// In en, this message translates to:
  /// **'Tap a slot, then pick a color from the scale below.'**
  String get orgDashColorPickHint;

  /// No description provided for @orgDashColorN.
  ///
  /// In en, this message translates to:
  /// **'Color {n}'**
  String orgDashColorN(int n);

  /// No description provided for @orgDashNoNetwork.
  ///
  /// In en, this message translates to:
  /// **'No network available – cannot start event'**
  String get orgDashNoNetwork;

  /// No description provided for @orgDashReadyCapacity.
  ///
  /// In en, this message translates to:
  /// **'Ready · up to ~{devices} devices · {transport}'**
  String orgDashReadyCapacity(int devices, String transport);

  /// No description provided for @orgDashEnvCheck.
  ///
  /// In en, this message translates to:
  /// **'Environment check'**
  String get orgDashEnvCheck;

  /// No description provided for @orgDashEnvCheckBody.
  ///
  /// In en, this message translates to:
  /// **'Checking if your device is ready to host'**
  String get orgDashEnvCheckBody;

  /// No description provided for @orgDashCannotStart.
  ///
  /// In en, this message translates to:
  /// **'Cannot start'**
  String get orgDashCannotStart;

  /// No description provided for @orgDashEffectBasic.
  ///
  /// In en, this message translates to:
  /// **'Basic'**
  String get orgDashEffectBasic;

  /// No description provided for @orgDashEffectPulse.
  ///
  /// In en, this message translates to:
  /// **'Pulse'**
  String get orgDashEffectPulse;

  /// No description provided for @orgDashEffectFlow.
  ///
  /// In en, this message translates to:
  /// **'Flow'**
  String get orgDashEffectFlow;

  /// No description provided for @orgDashEffectFlash.
  ///
  /// In en, this message translates to:
  /// **'Flash'**
  String get orgDashEffectFlash;

  /// No description provided for @orgDashEditPreset.
  ///
  /// In en, this message translates to:
  /// **'Edit preset'**
  String get orgDashEditPreset;

  /// No description provided for @orgDashNewPreset.
  ///
  /// In en, this message translates to:
  /// **'New preset'**
  String get orgDashNewPreset;

  /// No description provided for @orgDashSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get orgDashSaveChanges;

  /// No description provided for @orgDashSavePreset.
  ///
  /// In en, this message translates to:
  /// **'Save preset'**
  String get orgDashSavePreset;

  /// No description provided for @orgDashBeatPad.
  ///
  /// In en, this message translates to:
  /// **'Beat Pad'**
  String get orgDashBeatPad;

  /// No description provided for @orgDashBeat.
  ///
  /// In en, this message translates to:
  /// **'BEAT'**
  String get orgDashBeat;

  /// No description provided for @orgDashBeatPadHint.
  ///
  /// In en, this message translates to:
  /// **'Tap to send a beat pulse to all guests'**
  String get orgDashBeatPadHint;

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

  /// No description provided for @startupUpdateAction.
  ///
  /// In en, this message translates to:
  /// **'I updated, continue'**
  String get startupUpdateAction;

  /// No description provided for @onboardingSlide1Title.
  ///
  /// In en, this message translates to:
  /// **'Your phone,\na light.'**
  String get onboardingSlide1Title;

  /// No description provided for @onboardingSlide1Tagline.
  ///
  /// In en, this message translates to:
  /// **'Hold it up. It hears the music and lights up on the beat.'**
  String get onboardingSlide1Tagline;

  /// No description provided for @onboardingSlide2Title.
  ///
  /// In en, this message translates to:
  /// **'Many phones,\none show.'**
  String get onboardingSlide2Title;

  /// No description provided for @onboardingSlide2Tagline.
  ///
  /// In en, this message translates to:
  /// **'Start a show and phones nearby join in. Wi-Fi on, no internet needed.'**
  String get onboardingSlide2Tagline;

  /// No description provided for @onboardingSlide3Title.
  ///
  /// In en, this message translates to:
  /// **'Ready.'**
  String get onboardingSlide3Title;

  /// No description provided for @onboardingSlide3Tagline.
  ///
  /// In en, this message translates to:
  /// **'Crowd uses the mic only to hear the beat. Sound is never recorded or sent.'**
  String get onboardingSlide3Tagline;

  /// No description provided for @onboardingPhotoAck.
  ///
  /// In en, this message translates to:
  /// **'Bright flashing lights. I’m okay with that.'**
  String get onboardingPhotoAck;

  /// No description provided for @onboardingGrantMic.
  ///
  /// In en, this message translates to:
  /// **'Allow microphone'**
  String get onboardingGrantMic;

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
  /// **'Audio learning'**
  String get audioLearningTitle;

  /// No description provided for @audioLearningWhatTitle.
  ///
  /// In en, this message translates to:
  /// **'What it is'**
  String get audioLearningWhatTitle;

  /// No description provided for @audioLearningWhatBody.
  ///
  /// In en, this message translates to:
  /// **'Every phone\'s microphone hears music a little differently. Crowd learns how yours responds and adapts its beat detection to match — so the show feels tighter on your device specifically.'**
  String get audioLearningWhatBody;

  /// No description provided for @audioLearningHowTitle.
  ///
  /// In en, this message translates to:
  /// **'How it works'**
  String get audioLearningHowTitle;

  /// No description provided for @audioLearningHowBody.
  ///
  /// In en, this message translates to:
  /// **'After each show, Crowd reviews how well the lights tracked the music and gently nudges its own audio settings. This happens entirely on your phone — no audio is recorded or kept, and nothing is ever uploaded.'**
  String get audioLearningHowBody;

  /// No description provided for @audioLearningWhenTitle.
  ///
  /// In en, this message translates to:
  /// **'When to reset'**
  String get audioLearningWhenTitle;

  /// No description provided for @audioLearningWhenBody.
  ///
  /// In en, this message translates to:
  /// **'If the lights ever feel off-beat — for example after using the app in a very different room or with a new sound system — reset the tuning to clear what was learned and start fresh.'**
  String get audioLearningWhenBody;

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
  /// **'Speaker timing'**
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

  /// No description provided for @settingsVersionDate.
  ///
  /// In en, this message translates to:
  /// **'June 2026'**
  String get settingsVersionDate;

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

  /// No description provided for @settingsStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting…'**
  String get settingsStarting;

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

  /// No description provided for @settingsHostGroup.
  ///
  /// In en, this message translates to:
  /// **'Let others join'**
  String get settingsHostGroup;

  /// No description provided for @settingsJoinCode.
  ///
  /// In en, this message translates to:
  /// **'Join code'**
  String get settingsJoinCode;

  /// No description provided for @groupVisibleNearby.
  ///
  /// In en, this message translates to:
  /// **'Visible nearby'**
  String get groupVisibleNearby;

  /// No description provided for @groupQrOnly.
  ///
  /// In en, this message translates to:
  /// **'QR only'**
  String get groupQrOnly;

  /// No description provided for @groupSharingOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get groupSharingOff;

  /// No description provided for @groupLetOthersJoinSub.
  ///
  /// In en, this message translates to:
  /// **'Other phones can join this show'**
  String get groupLetOthersJoinSub;

  /// No description provided for @groupPhonesJoined.
  ///
  /// In en, this message translates to:
  /// **'{count} joined'**
  String groupPhonesJoined(int count);

  /// No description provided for @groupOnlyYourPhone.
  ///
  /// In en, this message translates to:
  /// **'Only your phone'**
  String get groupOnlyYourPhone;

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

  /// No description provided for @groupVisibleNearbyLabel.
  ///
  /// In en, this message translates to:
  /// **'Visible to people nearby'**
  String get groupVisibleNearbyLabel;

  /// No description provided for @groupVisibleNearbySub.
  ///
  /// In en, this message translates to:
  /// **'Anyone nearby can join'**
  String get groupVisibleNearbySub;

  /// No description provided for @groupQrOnlySub.
  ///
  /// In en, this message translates to:
  /// **'Only via QR code'**
  String get groupQrOnlySub;

  /// No description provided for @groupStatusStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting…'**
  String get groupStatusStarting;

  /// No description provided for @groupStatusLiveWifi.
  ///
  /// In en, this message translates to:
  /// **'Live · On Wi-Fi'**
  String get groupStatusLiveWifi;

  /// No description provided for @groupStatusLiveWifiNamed.
  ///
  /// In en, this message translates to:
  /// **'Live · On Wi-Fi: {ssid}'**
  String groupStatusLiveWifiNamed(String ssid);

  /// No description provided for @groupStatusLiveDirect.
  ///
  /// In en, this message translates to:
  /// **'Live · Direct Wi-Fi'**
  String get groupStatusLiveDirect;

  /// No description provided for @groupStatusLiveNoNetwork.
  ///
  /// In en, this message translates to:
  /// **'Live · No network'**
  String get groupStatusLiveNoNetwork;

  /// No description provided for @groupPrivateShort.
  ///
  /// In en, this message translates to:
  /// **'Private'**
  String get groupPrivateShort;

  /// No description provided for @groupPrivateHiddenDesc.
  ///
  /// In en, this message translates to:
  /// **'Hidden from nearby · join by QR only'**
  String get groupPrivateHiddenDesc;

  /// No description provided for @groupJoinedOf.
  ///
  /// In en, this message translates to:
  /// **'{joined}/{max} joined'**
  String groupJoinedOf(int joined, int max);

  /// No description provided for @groupUpToOnWifi.
  ///
  /// In en, this message translates to:
  /// **'Up to {count} on Wi-Fi'**
  String groupUpToOnWifi(int count);

  /// No description provided for @groupCodeCopied.
  ///
  /// In en, this message translates to:
  /// **'Code copied'**
  String get groupCodeCopied;

  /// No description provided for @actionShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get actionShare;

  /// No description provided for @settingsConfigureNameGuest.
  ///
  /// In en, this message translates to:
  /// **'Configure name and guest settings'**
  String get settingsConfigureNameGuest;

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

  /// No description provided for @settingsColorsMustDiffer.
  ///
  /// In en, this message translates to:
  /// **'Pick two clearly different colors'**
  String get settingsColorsMustDiffer;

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

  /// No description provided for @shareBody.
  ///
  /// In en, this message translates to:
  /// **'Join my Crowd light show!'**
  String get shareBody;

  /// No description provided for @shareSubject.
  ///
  /// In en, this message translates to:
  /// **'Crowd light show'**
  String get shareSubject;

  /// No description provided for @netWifi.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi'**
  String get netWifi;

  /// No description provided for @netWifiBody.
  ///
  /// In en, this message translates to:
  /// **'Every phone syncs over your Wi-Fi, so the whole light show stays perfectly in time. Guests can join from anywhere on the same network — no internet required.'**
  String get netWifiBody;

  /// No description provided for @netNanTitle.
  ///
  /// In en, this message translates to:
  /// **'No router — direct sync'**
  String get netNanTitle;

  /// No description provided for @netNanBody.
  ///
  /// In en, this message translates to:
  /// **'No Wi-Fi router needed — phones link directly to one another. It works anywhere, though range and the number of guests are more limited.'**
  String get netNanBody;

  /// No description provided for @netOfflineTitle.
  ///
  /// In en, this message translates to:
  /// **'No network'**
  String get netOfflineTitle;

  /// No description provided for @netOfflineBody.
  ///
  /// In en, this message translates to:
  /// **'No network was found, so nearby phones can\'t see this one yet. You can still run a solo light show on this device.'**
  String get netOfflineBody;

  /// No description provided for @netHowLabel.
  ///
  /// In en, this message translates to:
  /// **'How it works'**
  String get netHowLabel;

  /// No description provided for @netImproveLabel.
  ///
  /// In en, this message translates to:
  /// **'Connect more'**
  String get netImproveLabel;

  /// No description provided for @netNanImprove.
  ///
  /// In en, this message translates to:
  /// **'Put every phone on the same Wi-Fi — even one without internet — to reach the whole room and welcome more guests.'**
  String get netNanImprove;

  /// No description provided for @netOfflineImprove.
  ///
  /// In en, this message translates to:
  /// **'Turn on Wi-Fi and join a network so phones can find each other. On Android, you can also host nearby phones with Wi-Fi off.'**
  String get netOfflineImprove;

  /// No description provided for @capUpTo20.
  ///
  /// In en, this message translates to:
  /// **'Up to 20 guests'**
  String get capUpTo20;

  /// No description provided for @capUpTo8.
  ///
  /// In en, this message translates to:
  /// **'Up to 8 guests'**
  String get capUpTo8;

  /// No description provided for @capUpToGuests.
  ///
  /// In en, this message translates to:
  /// **'Up to {count} guests'**
  String capUpToGuests(int count);

  /// No description provided for @capSoloOnly.
  ///
  /// In en, this message translates to:
  /// **'Solo only'**
  String get capSoloOnly;

  /// No description provided for @groupCapacity.
  ///
  /// In en, this message translates to:
  /// **'Capacity'**
  String get groupCapacity;

  /// No description provided for @netConnectingBest.
  ///
  /// In en, this message translates to:
  /// **'Connecting to best network…'**
  String get netConnectingBest;

  /// No description provided for @netWifiConnected.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi connected'**
  String get netWifiConnected;

  /// No description provided for @netNoRouterP2p.
  ///
  /// In en, this message translates to:
  /// **'No router — direct sync'**
  String get netNoRouterP2p;

  /// No description provided for @netNoNetworkDetected.
  ///
  /// In en, this message translates to:
  /// **'No network detected'**
  String get netNoNetworkDetected;

  /// No description provided for @groupMaxGuests.
  ///
  /// In en, this message translates to:
  /// **'Max guests'**
  String get groupMaxGuests;

  /// No description provided for @groupConnected.
  ///
  /// In en, this message translates to:
  /// **'{count} connected'**
  String groupConnected(int count);

  /// No description provided for @groupLimitJoin.
  ///
  /// In en, this message translates to:
  /// **'Limit how many can join'**
  String get groupLimitJoin;

  /// No description provided for @groupSecurity.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get groupSecurity;

  /// No description provided for @groupPrivateEvent.
  ///
  /// In en, this message translates to:
  /// **'Private show'**
  String get groupPrivateEvent;

  /// No description provided for @groupPrivateDescOn.
  ///
  /// In en, this message translates to:
  /// **'Join via QR or code only'**
  String get groupPrivateDescOn;

  /// No description provided for @groupPrivateDescOff.
  ///
  /// In en, this message translates to:
  /// **'Visible to everyone nearby'**
  String get groupPrivateDescOff;

  /// No description provided for @groupLockPin.
  ///
  /// In en, this message translates to:
  /// **'Lock with PIN'**
  String get groupLockPin;

  /// No description provided for @groupLockPinDescOn.
  ///
  /// In en, this message translates to:
  /// **'Guests need a 4-digit PIN'**
  String get groupLockPinDescOn;

  /// No description provided for @groupLockPinDescOff.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the code can join'**
  String get groupLockPinDescOff;

  /// No description provided for @groupEnterPinError.
  ///
  /// In en, this message translates to:
  /// **'Enter a 4-digit PIN'**
  String get groupEnterPinError;

  /// No description provided for @groupSetup.
  ///
  /// In en, this message translates to:
  /// **'Group Setup'**
  String get groupSetup;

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

  /// No description provided for @groupShowQr.
  ///
  /// In en, this message translates to:
  /// **'Show QR code'**
  String get groupShowQr;

  /// No description provided for @groupShowQrDesc.
  ///
  /// In en, this message translates to:
  /// **'Tap to open — scan to join instantly'**
  String get groupShowQrDesc;

  /// No description provided for @groupInviteFriends.
  ///
  /// In en, this message translates to:
  /// **'Invite friends'**
  String get groupInviteFriends;

  /// No description provided for @groupInviteFriendsDesc.
  ///
  /// In en, this message translates to:
  /// **'Scan to join · tap to share'**
  String get groupInviteFriendsDesc;

  /// No description provided for @groupModeJoiningSsid.
  ///
  /// In en, this message translates to:
  /// **'Joining \"{ssid}\" — tap Join on the system prompt'**
  String groupModeJoiningSsid(String ssid);

  /// No description provided for @groupModeJoinTitle.
  ///
  /// In en, this message translates to:
  /// **'Join Group'**
  String get groupModeJoinTitle;

  /// No description provided for @groupModeSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Enter group name or code'**
  String get groupModeSearchHint;

  /// No description provided for @groupModeNoWifiSearching.
  ///
  /// In en, this message translates to:
  /// **'No Wi-Fi — searching nearby devices directly'**
  String get groupModeNoWifiSearching;

  /// No description provided for @groupModeLiveEvents.
  ///
  /// In en, this message translates to:
  /// **'Live events'**
  String get groupModeLiveEvents;

  /// No description provided for @groupModeNoMatching.
  ///
  /// In en, this message translates to:
  /// **'No matching groups'**
  String get groupModeNoMatching;

  /// No description provided for @groupModeNoGroups.
  ///
  /// In en, this message translates to:
  /// **'No groups found'**
  String get groupModeNoGroups;

  /// No description provided for @groupModeTryDifferent.
  ///
  /// In en, this message translates to:
  /// **'Try a different name or enter a code'**
  String get groupModeTryDifferent;

  /// No description provided for @groupModePullRefresh.
  ///
  /// In en, this message translates to:
  /// **'Pull down to refresh or enter a code above'**
  String get groupModePullRefresh;

  /// No description provided for @groupModeHideSearch.
  ///
  /// In en, this message translates to:
  /// **'Hide search'**
  String get groupModeHideSearch;

  /// No description provided for @groupModeSearchScan.
  ///
  /// In en, this message translates to:
  /// **'Search or scan code'**
  String get groupModeSearchScan;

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

  /// No description provided for @qrScanChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get qrScanChecking;

  /// No description provided for @qrScanNotFound.
  ///
  /// In en, this message translates to:
  /// **'This group isn\'t live — check the code or try again'**
  String get qrScanNotFound;

  /// No description provided for @qrScanTryAnyway.
  ///
  /// In en, this message translates to:
  /// **'Try anyway'**
  String get qrScanTryAnyway;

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

  /// No description provided for @groupCardRecent.
  ///
  /// In en, this message translates to:
  /// **'RECENT'**
  String get groupCardRecent;

  /// No description provided for @groupCardPrivate.
  ///
  /// In en, this message translates to:
  /// **'PRIVATE'**
  String get groupCardPrivate;

  /// No description provided for @eventNoNetworkBody.
  ///
  /// In en, this message translates to:
  /// **'No network — connect to the same Wi-Fi as the host, or keep the phones close for offline mode'**
  String get eventNoNetworkBody;

  /// No description provided for @eventErrWrongPin.
  ///
  /// In en, this message translates to:
  /// **'Incorrect PIN — try again'**
  String get eventErrWrongPin;

  /// No description provided for @eventErrNotFound.
  ///
  /// In en, this message translates to:
  /// **'Group not found — check the code'**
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

  /// No description provided for @eventJoiningByCode.
  ///
  /// In en, this message translates to:
  /// **'Joining by code'**
  String get eventJoiningByCode;

  /// No description provided for @eventPinRequired.
  ///
  /// In en, this message translates to:
  /// **'PIN required'**
  String get eventPinRequired;

  /// No description provided for @eventEnterPin.
  ///
  /// In en, this message translates to:
  /// **'Enter the 4-digit PIN'**
  String get eventEnterPin;

  /// No description provided for @eventOrganizedBadge.
  ///
  /// In en, this message translates to:
  /// **'ORGANIZED EVENT'**
  String get eventOrganizedBadge;

  /// No description provided for @eventMembersListening.
  ///
  /// In en, this message translates to:
  /// **'{count} listening'**
  String eventMembersListening(String count);

  /// No description provided for @eventDetailConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get eventDetailConnection;

  /// No description provided for @eventDetailGuests.
  ///
  /// In en, this message translates to:
  /// **'Guests'**
  String get eventDetailGuests;

  /// No description provided for @eventDetailAccess.
  ///
  /// In en, this message translates to:
  /// **'Access'**
  String get eventDetailAccess;

  /// No description provided for @eventConnManualCode.
  ///
  /// In en, this message translates to:
  /// **'Manual code'**
  String get eventConnManualCode;

  /// No description provided for @eventConnUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get eventConnUnknown;

  /// No description provided for @eventConnNearbyShort.
  ///
  /// In en, this message translates to:
  /// **'Nearby'**
  String get eventConnNearbyShort;

  /// No description provided for @eventConnLimitedShort.
  ///
  /// In en, this message translates to:
  /// **'Limited'**
  String get eventConnLimitedShort;

  /// No description provided for @eventConnTypeOnJoin.
  ///
  /// In en, this message translates to:
  /// **'Connection type determined on join'**
  String get eventConnTypeOnJoin;

  /// No description provided for @eventConnTriesWifi.
  ///
  /// In en, this message translates to:
  /// **'App tries Wi-Fi first, then nearby'**
  String get eventConnTriesWifi;

  /// No description provided for @eventConnUseJoinScreen.
  ///
  /// In en, this message translates to:
  /// **'Use the Join screen to auto-discover the room for a smoother connection'**
  String get eventConnUseJoinScreen;

  /// No description provided for @eventConnNearby.
  ///
  /// In en, this message translates to:
  /// **'Nearby (Wi-Fi Aware)'**
  String get eventConnNearby;

  /// No description provided for @eventConnLimitedCapacity.
  ///
  /// In en, this message translates to:
  /// **'Limited capacity'**
  String get eventConnLimitedCapacity;

  /// No description provided for @eventConnDirectDevice.
  ///
  /// In en, this message translates to:
  /// **'Direct device-to-device · no router needed'**
  String get eventConnDirectDevice;

  /// No description provided for @eventConnRange30.
  ///
  /// In en, this message translates to:
  /// **'Range up to ~30 m · same as Wi-Fi'**
  String get eventConnRange30;

  /// No description provided for @eventConnBestGroups30.
  ///
  /// In en, this message translates to:
  /// **'Best for groups up to ~30 devices'**
  String get eventConnBestGroups30;

  /// No description provided for @eventConnJoinSameWifi.
  ///
  /// In en, this message translates to:
  /// **'Join the same Wi-Fi network for up to ~100 guests'**
  String get eventConnJoinSameWifi;

  /// No description provided for @eventConnKeepForeground.
  ///
  /// In en, this message translates to:
  /// **'Keep app in foreground during the show'**
  String get eventConnKeepForeground;

  /// No description provided for @eventConnWifiNetwork.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi network'**
  String get eventConnWifiNetwork;

  /// No description provided for @eventConnOptimal.
  ///
  /// In en, this message translates to:
  /// **'Optimal'**
  String get eventConnOptimal;

  /// No description provided for @eventConnSameLocalNet.
  ///
  /// In en, this message translates to:
  /// **'Same local network as the host'**
  String get eventConnSameLocalNet;

  /// No description provided for @eventConnSupports100.
  ///
  /// In en, this message translates to:
  /// **'Supports up to ~100 guests'**
  String get eventConnSupports100;

  /// No description provided for @eventConnBestSync.
  ///
  /// In en, this message translates to:
  /// **'Best sync quality and range'**
  String get eventConnBestSync;

  /// No description provided for @eventConnCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current'**
  String get eventConnCurrent;

  /// No description provided for @eventConnBestType.
  ///
  /// In en, this message translates to:
  /// **'You\'re on the best connection type. Keep the app in the foreground during the show.'**
  String get eventConnBestType;

  /// No description provided for @eventConnHowToImprove.
  ///
  /// In en, this message translates to:
  /// **'How to improve'**
  String get eventConnHowToImprove;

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

  /// No description provided for @visSwipeToChange.
  ///
  /// In en, this message translates to:
  /// **'Swipe to change'**
  String get visSwipeToChange;

  /// No description provided for @visTapToExit.
  ///
  /// In en, this message translates to:
  /// **'Tap 3× to exit'**
  String get visTapToExit;

  /// No description provided for @visBeatSyncQuestion.
  ///
  /// In en, this message translates to:
  /// **'How well did the beat sync?'**
  String get visBeatSyncQuestion;

  /// No description provided for @visBeatSyncHelp.
  ///
  /// In en, this message translates to:
  /// **'Helps us improve BPM detection'**
  String get visBeatSyncHelp;

  /// No description provided for @visFeedbackHint.
  ///
  /// In en, this message translates to:
  /// **'Anything else? (optional)'**
  String get visFeedbackHint;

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

  /// No description provided for @visRaffleWinner.
  ///
  /// In en, this message translates to:
  /// **'Winner'**
  String get visRaffleWinner;

  /// No description provided for @visIsWinner.
  ///
  /// In en, this message translates to:
  /// **'is the winner!'**
  String get visIsWinner;

  /// No description provided for @betaConfirmEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Help improve Crowd?'**
  String get betaConfirmEnableTitle;

  /// No description provided for @betaConfirmEnableBody.
  ///
  /// In en, this message translates to:
  /// **'Your phone will send us anonymous info when something goes wrong and which features you use — so we can fix problems and make the lights follow the music better. We never hear your audio and never know who you are.'**
  String get betaConfirmEnableBody;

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

  /// Beta explainer bullet: what joining beta means (you help improve the app).
  ///
  /// In en, this message translates to:
  /// **'You\'re testing an early version — and helping shape it'**
  String get betaPointHelp;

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

  /// Tip shown for the Wi-Fi tier in the connection info sheet
  ///
  /// In en, this message translates to:
  /// **'Keep every phone on the same Wi-Fi and close to the router — that\'s how the most guests stay perfectly in sync.'**
  String get netWifiImprove;

  /// Heading for the connection tip box on the Wi-Fi tier (best conditions).
  ///
  /// In en, this message translates to:
  /// **'Keep it strong'**
  String get netKeepStrongLabel;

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

  /// Intro overlay: host gesture hint for changing effects
  ///
  /// In en, this message translates to:
  /// **'Swipe left or right to change the effect'**
  String get introSwipeEffect;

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

  /// Shown only when the APK was compiled without SUPABASE_URL/SUPABASE_KEY. Unreachable in a correctly built app; see spec osnovni-efekt.md §15.31.
  ///
  /// In en, this message translates to:
  /// **'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.'**
  String get homeMisbuildNoBackend;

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
  /// **'Beat lock last show'**
  String get audioFactLock;

  /// No description provided for @audioLockGood.
  ///
  /// In en, this message translates to:
  /// **'good'**
  String get audioLockGood;

  /// No description provided for @audioLockFair.
  ///
  /// In en, this message translates to:
  /// **'fair'**
  String get audioLockFair;

  /// No description provided for @audioLockWeak.
  ///
  /// In en, this message translates to:
  /// **'weak'**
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
  /// **'Measure plays a few test tones and times how long the microphone takes to hear them. That delay is subtracted, so the lights land on the beat.'**
  String get audioWhatMeasure;

  /// No description provided for @audioWhatReset.
  ///
  /// In en, this message translates to:
  /// **'Reset clears what this phone learned about hearing music. Use it only if the lights got worse.'**
  String get audioWhatReset;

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
  /// **'What happened? The more detail, the better.'**
  String get feedbackHint;

  /// Feedback/privacy copy
  ///
  /// In en, this message translates to:
  /// **'Email (optional, if you want a reply)'**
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

  /// No description provided for @homeNearbyNoneMeta.
  ///
  /// In en, this message translates to:
  /// **'Tap to search again'**
  String get homeNearbyNoneMeta;

  /// No description provided for @homeNearbySearching.
  ///
  /// In en, this message translates to:
  /// **'Searching…'**
  String get homeNearbySearching;

  /// No description provided for @homeNearbyJoin.
  ///
  /// In en, this message translates to:
  /// **'Tap to join'**
  String get homeNearbyJoin;

  /// No description provided for @homeNearbyMany.
  ///
  /// In en, this message translates to:
  /// **'Shows nearby'**
  String get homeNearbyMany;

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

  /// No description provided for @homeTilePrivacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get homeTilePrivacy;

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

  /// No description provided for @settingsDarkMode.
  ///
  /// In en, this message translates to:
  /// **'Dark mode'**
  String get settingsDarkMode;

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
  /// **'After each show your phone sends us a short, anonymous report on how the lights worked.'**
  String get settingsBetaBody;

  /// No description provided for @settingsBetaGetBeat.
  ///
  /// In en, this message translates to:
  /// **'Whether the lights followed the beat'**
  String get settingsBetaGetBeat;

  /// No description provided for @settingsBetaGetCrash.
  ///
  /// In en, this message translates to:
  /// **'Whether the app froze or closed'**
  String get settingsBetaGetCrash;

  /// No description provided for @settingsBetaGetPhone.
  ///
  /// In en, this message translates to:
  /// **'Your phone model and system version'**
  String get settingsBetaGetPhone;

  /// No description provided for @settingsBetaNever.
  ///
  /// In en, this message translates to:
  /// **'Never your sound, name or location'**
  String get settingsBetaNever;

  /// No description provided for @settingsBetaDeleteAsk.
  ///
  /// In en, this message translates to:
  /// **'Want it deleted? '**
  String get settingsBetaDeleteAsk;

  /// No description provided for @settingsDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'Send us a short message and we\'ll delete everything your phone has sent us.'**
  String get settingsDeleteBody;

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

  /// No description provided for @settingsPermissions.
  ///
  /// In en, this message translates to:
  /// **'Permissions'**
  String get settingsPermissions;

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

  /// No description provided for @settingsTorch.
  ///
  /// In en, this message translates to:
  /// **'Allow flashlight'**
  String get settingsTorch;

  /// No description provided for @settingsLanguagePhone.
  ///
  /// In en, this message translates to:
  /// **'Phone language'**
  String get settingsLanguagePhone;

  /// No description provided for @homeTileImprove.
  ///
  /// In en, this message translates to:
  /// **'Improve'**
  String get homeTileImprove;

  /// No description provided for @audioLearningLastToday.
  ///
  /// In en, this message translates to:
  /// **'today'**
  String get audioLearningLastToday;

  /// No description provided for @audioLearningLastYesterday.
  ///
  /// In en, this message translates to:
  /// **'1d ago'**
  String get audioLearningLastYesterday;

  /// No description provided for @latencyCalGood.
  ///
  /// In en, this message translates to:
  /// **'Measurement complete and saved automatically.'**
  String get latencyCalGood;

  /// No description provided for @feedbackSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get feedbackSent;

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
  /// **'Tell us what happened or what to improve.'**
  String get reportIntro;

  /// No description provided for @reportSentBody.
  ///
  /// In en, this message translates to:
  /// **'Your feedback is on its way. Thank you!'**
  String get reportSentBody;

  /// No description provided for @reportDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get reportDone;

  /// No description provided for @audioIntro.
  ///
  /// In en, this message translates to:
  /// **'Crowd learns how your phone picks up the beat so the lights can follow it more closely.'**
  String get audioIntro;

  /// No description provided for @audioStatusNone.
  ///
  /// In en, this message translates to:
  /// **'No tuning yet'**
  String get audioStatusNone;

  /// No description provided for @audioTimingNone.
  ///
  /// In en, this message translates to:
  /// **'Not measured'**
  String get audioTimingNone;

  /// No description provided for @latencyCalChecking.
  ///
  /// In en, this message translates to:
  /// **'Getting the phone ready…'**
  String get latencyCalChecking;

  /// No description provided for @latencyCalReady.
  ///
  /// In en, this message translates to:
  /// **'Speaker, volume and room all checked.'**
  String get latencyCalReady;

  /// No description provided for @homeNearbyPhones.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 phone} other{{count} phones}}'**
  String homeNearbyPhones(int count);

  /// No description provided for @audioLearningLastDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count}d ago'**
  String audioLearningLastDaysAgo(Object count);

  /// No description provided for @audioStatusLearned.
  ///
  /// In en, this message translates to:
  /// **'{count} shows learned'**
  String audioStatusLearned(int count);

  /// No description provided for @audioTimingMs.
  ///
  /// In en, this message translates to:
  /// **'{ms} ms'**
  String audioTimingMs(int ms);

  /// No description provided for @audioDetailLine.
  ///
  /// In en, this message translates to:
  /// **'Tones heard {kept} of {played} · room {db} dB, {verdict}'**
  String audioDetailLine(Object db, Object kept, Object played, Object verdict);

  /// No description provided for @audioDetailDelay.
  ///
  /// In en, this message translates to:
  /// **'Phone reports {reported} ms, really {measured} ms'**
  String audioDetailDelay(Object measured, Object reported);

  /// No description provided for @groupPublicLabel.
  ///
  /// In en, this message translates to:
  /// **'Public show'**
  String get groupPublicLabel;

  /// No description provided for @groupPublicOnSub.
  ///
  /// In en, this message translates to:
  /// **'Phones nearby see it and can join'**
  String get groupPublicOnSub;

  /// No description provided for @groupGuestEffectsOffSub.
  ///
  /// In en, this message translates to:
  /// **'Guests show your effect'**
  String get groupGuestEffectsOffSub;

  /// No description provided for @showBrightnessMusicSub.
  ///
  /// In en, this message translates to:
  /// **'Brighter when the music gets louder'**
  String get showBrightnessMusicSub;

  /// No description provided for @showBrightnessSteadySub.
  ///
  /// In en, this message translates to:
  /// **'One steady brightness'**
  String get showBrightnessSteadySub;

  /// No description provided for @batteryTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep the show running'**
  String get batteryTitle;

  /// No description provided for @batteryBody.
  ///
  /// In en, this message translates to:
  /// **'Android may pause Crowd in the background to save battery and cut the light show short. Allow background activity so it keeps running for the whole event.'**
  String get batteryBody;

  /// No description provided for @batteryAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow background activity'**
  String get batteryAllow;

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

  /// No description provided for @netExcellentBody.
  ///
  /// In en, this message translates to:
  /// **'You are on a Wi-Fi network. Phones on the same network join through it. Some guest Wi-Fis block this.'**
  String get netExcellentBody;

  /// No description provided for @netGoodBody.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi is on, no network needed. The first few phones get a fast direct link, the rest a slower one. Android phones only, close by.'**
  String get netGoodBody;

  /// No description provided for @netPoorBody.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi is on, no network needed. Phones talk to yours directly, but slowly. Only a few Android phones, close by.'**
  String get netPoorBody;

  /// No description provided for @netOfflineBody2.
  ///
  /// In en, this message translates to:
  /// **'No Wi-Fi and no direct link, so most phones cannot reach yours. The show still runs on this phone.'**
  String get netOfflineBody2;

  /// No description provided for @netImproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Make it better'**
  String get netImproveTitle;

  /// No description provided for @netTipsExcellent.
  ///
  /// In en, this message translates to:
  /// **'Ask guests to join the same Wi-Fi.\nStay close to the router.'**
  String get netTipsExcellent;

  /// No description provided for @netTipsLink.
  ///
  /// In en, this message translates to:
  /// **'Join a Wi-Fi with your guests — it works without internet too. That makes it Excellent.\nKeep the phones close to yours.\nAllow “Nearby devices” for Crowd.'**
  String get netTipsLink;

  /// No description provided for @netTipsOffline.
  ///
  /// In en, this message translates to:
  /// **'Turn on Wi-Fi — you don’t have to join a network.\nOr join a Wi-Fi with your guests.'**
  String get netTipsOffline;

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

  /// No description provided for @onboardingSoundTitle.
  ///
  /// In en, this message translates to:
  /// **'Set up\nsound?'**
  String get onboardingSoundTitle;

  /// No description provided for @onboardingSoundTagline.
  ///
  /// In en, this message translates to:
  /// **'Your phone plays a few clicks and measures its own delay, so the lights hit the beat. A few seconds, somewhere quiet.'**
  String get onboardingSoundTagline;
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

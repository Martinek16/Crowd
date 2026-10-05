// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get homeTaglinePrefix => 'Verwandle dein Telefon in eine ';

  @override
  String get homeTaglineHighlight => 'Lichtshow';

  @override
  String get homeWorksOffline => 'FUNKTIONIERT OFFLINE';

  @override
  String get homeNoLogin => 'OHNE ANMELDUNG';

  @override
  String get settingsAndPrivacy => 'Optionen';

  @override
  String get joinGroupTitle => 'Gruppe beitreten';

  @override
  String get joinGroupSubtitle => 'Zur Show eines Freundes verbinden';

  @override
  String get homeStartTitle => 'Show starten';

  @override
  String get homeStartSubtitle => 'Verwandle Musik in Farbe';

  @override
  String get usernameChooseTitle => 'Benutzernamen wählen';

  @override
  String get usernameChooseSubtitle =>
      'Verwende denselben Benutzernamen auf jedem Gerät, um auf deine Events zuzugreifen.';

  @override
  String get usernameErrMin => 'Mindestens 3 Zeichen';

  @override
  String get usernameErrMax => 'Höchstens 20 Zeichen';

  @override
  String get usernameErrChars => 'Nur Buchstaben, Zahlen und _';

  @override
  String get usernameErrNotFound =>
      'Benutzername nicht gefunden. Kontaktiere den Support, um Zugang zu erhalten.';

  @override
  String get actionContinue => 'Weiter';

  @override
  String get betaTitle => 'Am Beta-Programm teilnehmen';

  @override
  String get betaBody =>
      'Hilf uns, Crowd zu verbessern, indem du anonyme Geräte- und Leistungsdaten teilst. Keine persönlichen Daten — nur die Statistiken, die wir brauchen, um die App für alle besser zu machen.';

  @override
  String get betaInfoDevice => 'Gerätemodell und OS-Version';

  @override
  String get betaInfoNetwork => 'Netzwerktyp (Wi-Fi / NAN / BLE)';

  @override
  String get betaInfoPerformance => 'App-Leistung und Synchronisationsqualität';

  @override
  String get betaInfoNoPersonal =>
      'Keine Kontakte, persönlichen Kennungen oder Nutzungsverlauf';

  @override
  String get betaJoin => 'An Beta teilnehmen';

  @override
  String get betaSkip => 'Später';

  @override
  String get actionCancel => 'Abbrechen';

  @override
  String get actionApply => 'Anwenden';

  @override
  String get actionDone => 'Fertig';

  @override
  String get actionExit => 'Beenden';

  @override
  String get actionGotIt => 'Verstanden';

  @override
  String get actionTryAgain => 'Erneut versuchen';

  @override
  String get actionStartShow => 'Lichtshow starten';

  @override
  String get actionReconnect => 'Erneut verbinden';

  @override
  String get actionConnect => 'Verbinden';

  @override
  String get actionSkip => 'Überspringen';

  @override
  String get actionSend => 'Senden';

  @override
  String get actionGoBack => 'Zurück';

  @override
  String get actionDismiss => 'Schließen';

  @override
  String get micAccessNeeded => 'Mikrofonzugriff erforderlich';

  @override
  String get micAllow => 'Mikrofon zulassen';

  @override
  String get orgMyEvents => 'Meine Events';

  @override
  String get orgNew => 'Neu';

  @override
  String get orgNoEventsTitle => 'Noch keine Events';

  @override
  String get orgNoEventsBody =>
      'Erstelle dein erstes Event und übernimm die Kontrolle über deine Lichtshow.';

  @override
  String get orgCreateEvent => 'Event erstellen';

  @override
  String get orgNewEvent => 'Neues Event';

  @override
  String get orgRenameEvent => 'Event umbenennen';

  @override
  String get orgEnterEventName => 'Event-Namen eingeben';

  @override
  String get orgEditEvent => 'Event bearbeiten';

  @override
  String get orgEditEventDesc => 'Name oder Symbol ändern';

  @override
  String get orgDeleteEvent => 'Event löschen';

  @override
  String get orgDeleteEventDesc =>
      'Entfernt das Event und alle seine Daten dauerhaft';

  @override
  String orgDeleteConfirm(String name) {
    return '„$name“ löschen?';
  }

  @override
  String get orgDelete => 'Löschen';

  @override
  String get orgSave => 'Speichern';

  @override
  String get orgLoadFailed => 'Events konnten nicht geladen werden.';

  @override
  String get orgCreateFailed =>
      'Event konnte nicht erstellt werden. Prüfe deine Internetverbindung.';

  @override
  String get orgSaveFailed =>
      'Änderungen konnten nicht gespeichert werden. Prüfe deine Verbindung.';

  @override
  String get orgDeleteFailed => 'Event konnte nicht gelöscht werden.';

  @override
  String get orgNeverOpened => 'Nie geöffnet';

  @override
  String get orgToday => 'Heute';

  @override
  String get orgYesterday => 'Gestern';

  @override
  String orgDaysAgo(int n) {
    return 'vor $n T';
  }

  @override
  String orgWeeksAgo(int n) {
    return 'vor $n W';
  }

  @override
  String orgMonthsAgo(int n) {
    return 'vor $n Mon';
  }

  @override
  String get commonLive => 'LIVE';

  @override
  String get commonDemo => 'DEMO';

  @override
  String get orgDashStopBeforeReset =>
      'Stoppe das Event, bevor du den Beitrittscode zurücksetzt.';

  @override
  String get orgDashResetTitle => 'Beitrittscode zurücksetzen?';

  @override
  String get orgDashResetBody =>
      'Dadurch werden ein neuer 6-stelliger Code und QR erstellt.\n\nGäste mit dem alten Code oder QR können nicht mehr beitreten.';

  @override
  String get orgDashResetConfirm => 'Code zurücksetzen';

  @override
  String get orgDashResetFailed =>
      'Code konnte nicht zurückgesetzt werden. Prüfe deine Verbindung.';

  @override
  String get orgDashSaveNameFailed =>
      'Name konnte nicht gespeichert werden. Prüfe deine Verbindung.';

  @override
  String get orgDashMaxPinned =>
      'Maximal 8 angeheftete Presets. Löse zuerst eines.';

  @override
  String get orgDashPresetRemoved => 'Dieses Preset wird entfernt.';

  @override
  String get orgDashStopShowTitle => 'Show stoppen?';

  @override
  String orgDashStopShowBody(int guests) {
    return 'Die Lichtshow pausiert für alle $guests verbundenen Gäste. Sie bleiben verbunden.';
  }

  @override
  String get orgDashStopShowHold => 'Halten, um Show zu stoppen';

  @override
  String get orgDashKeepRunning => 'Weiterlaufen lassen';

  @override
  String get orgDashLeaveTitle => 'Dashboard verlassen?';

  @override
  String get orgDashLeaveBody => 'Du musst das Event von vorne starten.';

  @override
  String get orgDashLeaveHold => 'Halten zum Beenden';

  @override
  String get orgDashStay => 'Bleiben';

  @override
  String get orgDashStopEventTitle => 'Event stoppen?';

  @override
  String orgDashStopEventBodyActive(int guests) {
    return 'Dies trennt sofort alle $guests Gäste.';
  }

  @override
  String get orgDashStopEventBodyIdle =>
      'Dies beendet das Event und schließt die Lobby.';

  @override
  String get orgDashStopEventHold => 'Halten, um Event zu stoppen';

  @override
  String get orgDashSettings => 'EINSTELLUNGEN';

  @override
  String get orgDashShowSettings => 'Einstellungen anzeigen';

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
  String get orgDashTabFlow => 'Ablauf';

  @override
  String get orgDashTabControls => 'Steuerung';

  @override
  String get orgDashTabAudience => 'Publikum';

  @override
  String get orgDashTabAccess => 'Zugang';

  @override
  String get orgDashTabStatus => 'Status';

  @override
  String get orgDashSettingsTitle => 'Einstellungen';

  @override
  String get orgDashStartingScreen => 'Startbildschirm';

  @override
  String get orgDashEndingScreen => 'Endbildschirm';

  @override
  String get orgDashIntermission => 'Pause';

  @override
  String get orgDashStarting => 'Startet';

  @override
  String get orgDashEndShort => 'Ende';

  @override
  String get orgDashBlackoutActive =>
      'Blackout aktiv — tippen zum Wiederherstellen';

  @override
  String get orgDashBlackout => 'Blackout';

  @override
  String get orgDashBarPresets => 'Presets';

  @override
  String get orgDashBarInteractions => 'Interaktionen';

  @override
  String get orgDashBarBeat => 'Beat';

  @override
  String get orgDashMessageFallback => 'Nachricht';

  @override
  String get orgDashMicRequired => 'Mikrofonberechtigung erforderlich';

  @override
  String orgDashWaitingToJoin(int count) {
    return 'Wartet auf Beitritt ($count)';
  }

  @override
  String get orgDashGuest => 'Gast';

  @override
  String get orgDashDeny => 'Ablehnen';

  @override
  String get orgDashAllow => 'Zulassen';

  @override
  String get orgDashTabEventSub => 'Name, Symbol & allgemeine Infos';

  @override
  String get orgDashTabShowSub => 'Gespeicherte Lichteffekt-Presets';

  @override
  String get orgDashTabFlowSub => 'Event-Timing & Bildschirme';

  @override
  String get orgDashTabControlsSub => 'Show-Modus & Publikumsinteraktionen';

  @override
  String get orgDashTabAudienceSub => 'Gastberechtigungen & Warnungen';

  @override
  String get orgDashTabAccessSub => 'Sichtbarkeit & Zutrittsregeln';

  @override
  String get orgDashTabStatusSub => 'Live-Event-Diagnose';

  @override
  String get orgDashSaveName => 'Name speichern';

  @override
  String get orgDashSectionDescription => 'BESCHREIBUNG';

  @override
  String get orgDashDescriptionHint =>
      'Kurzer Slogan, der Gästen beim Beitritt angezeigt wird';

  @override
  String get orgDashSaveDescription => 'Beschreibung speichern';

  @override
  String get orgDashSectionInfo => 'INFO';

  @override
  String get orgDashCodeCopied => 'Code in die Zwischenablage kopiert';

  @override
  String get orgDashJoinCode => 'Beitrittscode';

  @override
  String get orgDashTapToCopy => 'Zum Kopieren tippen';

  @override
  String get orgDashResetJoinCode => 'Beitrittscode zurücksetzen';

  @override
  String get orgDashGeneratesNewCode => 'Erstellt einen neuen Code und QR';

  @override
  String get orgDashSectionVisibility => 'SICHTBARKEIT';

  @override
  String get orgDashPublicEvent => 'Öffentliches Event';

  @override
  String get orgDashPublicEventSub =>
      'Sichtbar in der öffentlichen Event-Liste';

  @override
  String get orgDashSectionEntry => 'ZUTRITT';

  @override
  String get orgDashLockEvent => 'Event sperren';

  @override
  String get orgDashLockEventSub => 'PIN zum Beitritt erforderlich';

  @override
  String get orgDashQrOnly => 'Nur QR-Code';

  @override
  String get orgDashQrOnlySub =>
      'Beitritt per Textcode deaktivieren — QR-Scan erforderlich';

  @override
  String get orgDashSectionRules => 'REGELN';

  @override
  String get orgDashAllowRejoin => 'Wiederbeitritt erlauben';

  @override
  String get orgDashAllowRejoinSub =>
      'Gäste können nach dem Verlassen wieder beitreten';

  @override
  String get orgDashAutoKick => 'Inaktive automatisch entfernen';

  @override
  String orgDashAutoKickSub(int minutes) {
    return 'Gäste entfernen, die $minutes Min inaktiv sind';
  }

  @override
  String get orgDashIdleTimeout => 'Inaktivitäts-Timeout';

  @override
  String get orgDashIdleTimeoutSub =>
      'Minuten, bevor ein inaktiver Gast entfernt wird';

  @override
  String get orgDashSectionJoining => 'BEITRITT';

  @override
  String get orgDashApproveGuests => 'Gäste bestätigen';

  @override
  String get orgDashApproveGuestsSub =>
      'Jede Beitrittsanfrage manuell bestätigen, bevor sie eintreten';

  @override
  String get orgDashLateJoin => 'Später Beitritt';

  @override
  String get orgDashLateJoinSub =>
      'Gästen erlauben, nach Showbeginn beizutreten';

  @override
  String get orgDashSectionPermissions => 'BERECHTIGUNGEN';

  @override
  String get orgDashGuestReactions => 'Gast-Reaktionen';

  @override
  String get orgDashGuestReactionsSub =>
      'Gäste können Emoji-Reaktionen senden, die der Host sieht';

  @override
  String get orgDashGuestEffects => 'Gast-Effekte';

  @override
  String get orgDashGuestEffectsSub =>
      'Gäste können ihren eigenen Lichteffekt wählen';

  @override
  String get orgDashSectionCapacity => 'KAPAZITÄT';

  @override
  String get orgDashMaxGuests => 'Max. Gäste';

  @override
  String orgDashMaxGuestsRecommended(int n) {
    return 'Empfohlen für aktuelles Netzwerk: $n';
  }

  @override
  String get orgDashMaxGuestsSub =>
      'Begrenze, wie viele Gäste beitreten können';

  @override
  String orgDashSuggest(int n) {
    return '$n vorschlagen';
  }

  @override
  String get orgDashCapacityWarning => 'Kapazitätswarnung';

  @override
  String get orgDashCapacityWarningSub =>
      'Benachrichtigen, wenn der Raum voll wird';

  @override
  String get orgDashSectionSafety => 'SICHERHEIT';

  @override
  String get orgDashFlashWarning => 'Blitzwarnung';

  @override
  String get orgDashFlashWarningSub =>
      'Gästen beim Beitritt einen Fotosensibilitäts-Hinweis zeigen';

  @override
  String get orgDashLive => 'Live';

  @override
  String get orgDashEdit => 'Bearbeiten';

  @override
  String get orgDashSectionMode => 'MODUS';

  @override
  String get orgDashManualBeat => 'Manueller Beat';

  @override
  String get orgDashManualBeatSub => 'Bildschirm tippen, um Beats auszulösen';

  @override
  String get orgDashManualBeatTitle => 'Manueller Beat-Modus';

  @override
  String get orgDashManualBeatBody =>
      'Im manuellen Modus hört das Telefon nicht mehr auf Musik. Effekte ändern sich nur, wenn du im Dashboard die Beat-Taste tippst.\n\nNutze dies für volle manuelle Kontrolle über die Lichtshow.';

  @override
  String get orgDashEnable => 'Aktivieren';

  @override
  String get orgDashOpenBeatPad => 'Beat Pad öffnen';

  @override
  String get orgDashAutomaticBeat => 'Automatisch – Beat über Mikrofon erkannt';

  @override
  String get orgDashStrobeMode => 'Stroboskop-Modus';

  @override
  String get orgDashStrobeModeSub => 'Blitzt mit fester Rate — ignoriert Musik';

  @override
  String get orgDashStrobeBody =>
      'Das Stroboskop blitzt mit fester Rate. Dies kann fotosensible Epilepsie auslösen.\n\nNur nutzen, wenn Gäste gewarnt wurden.';

  @override
  String get orgDashEnableStrobe => 'Stroboskop aktivieren';

  @override
  String get orgDashStrobeRate => 'Stroboskop-Rate';

  @override
  String get orgDashSectionInteractions => 'INTERAKTIONEN';

  @override
  String get orgDashSectionStart => 'START';

  @override
  String get orgDashScheduledStart => 'Geplanter Start';

  @override
  String get orgDashStartsImmediately => 'Startet sofort bei Tippen';

  @override
  String get orgDashStartsScheduled => 'Startet zur geplanten Zeit';

  @override
  String get orgDashScheduled => 'Geplant';

  @override
  String get orgDashKeepAppOpen => 'App offen lassen · Sei vor Ort';

  @override
  String get orgDashSectionScreens => 'BILDSCHIRME';

  @override
  String get orgDashStartingScreenSub => 'Wird zu Showbeginn gezeigt';

  @override
  String get orgDashIntermissionSub => 'Wird gezeigt, während Gäste warten';

  @override
  String get orgDashEndingScreenSub => 'Wird beim Event-Ende gezeigt';

  @override
  String get orgDashChoose => 'Wählen';

  @override
  String get orgDashImageImportSoon => 'Bildimport kommt bald';

  @override
  String get orgDashChooseImage => 'Bild wählen';

  @override
  String get orgDashLogoHint =>
      'Dein Logo oder Bild — Marken-Bildschirm für Gäste';

  @override
  String get orgDashSectionEvent => 'EVENT';

  @override
  String get orgDashPhase => 'Phase';

  @override
  String get orgDashGuests => 'Gäste';

  @override
  String get orgDashDuration => 'Dauer';

  @override
  String get orgDashEffect => 'Effekt';

  @override
  String get orgDashPalette => 'Palette';

  @override
  String get orgDashSectionAudio => 'AUDIO';

  @override
  String get orgDashEnergy => 'Energie';

  @override
  String get orgDashBpmConfidence => 'BPM-Konfidenz';

  @override
  String get orgDashBrightness => 'Helligkeit';

  @override
  String get orgDashIoiBuffer => 'IOI-Puffer';

  @override
  String get orgDashSectionSignal => 'SIGNAL';

  @override
  String get orgDashTransport => 'Transport';

  @override
  String get orgDashNotChecked => 'Nicht geprüft';

  @override
  String get orgDashSyncAge => 'Sync-Alter';

  @override
  String get orgDashAudioLag => 'Audio-Verzögerung';

  @override
  String get orgDashLatency => 'Latenz';

  @override
  String get orgDashRunSignalCheck => 'Signalprüfung starten';

  @override
  String get orgDashSectionDisplay => 'ANZEIGE';

  @override
  String get orgDashLiveStatsBar => 'Live-Statistikleiste';

  @override
  String get orgDashLiveStatsBarSub =>
      'BPM, Sync & Audio-Werte über der Vorschau anzeigen';

  @override
  String get orgDashSectionPresets => 'PRESETS';

  @override
  String get orgDashNoPresets =>
      'Noch keine Presets — tippe Neu, um den aktuellen Look zu speichern.';

  @override
  String orgDashStartsIn(String time) {
    return 'Startet in $time';
  }

  @override
  String get orgDashScheduleEvent => 'Event planen';

  @override
  String get orgDashStartEvent => 'Event starten';

  @override
  String get orgDashStopEvent => 'Event stoppen';

  @override
  String get orgDashStartShow => 'Show starten';

  @override
  String get orgDashStopShow => 'Show stoppen';

  @override
  String get orgDashNew => 'Neu';

  @override
  String get orgDashSave => 'Speichern';

  @override
  String get orgDashTypeMessage => 'Nachricht';

  @override
  String orgDashStrobeRateSub(int hz) {
    return '$hz Blitze pro Sekunde';
  }

  @override
  String get orgDashTypeRaffle => 'Verlosung';

  @override
  String get orgDashTypePoll => 'Umfrage';

  @override
  String get orgDashEditInteraction => 'Interaktion bearbeiten';

  @override
  String get orgDashNewInteraction => 'Neue Interaktion';

  @override
  String get orgDashName => 'Name';

  @override
  String get orgDashRaffleName => 'Name der Verlosung';

  @override
  String get orgDashHowManyWinners => 'Wie viele Gewinner';

  @override
  String get orgDashWriteMessage => 'Schreibe hier deine Nachricht';

  @override
  String get orgDashQuestion => 'Frage';

  @override
  String get orgDashPollQuestion => 'Umfragefrage';

  @override
  String get orgDashAnswers => 'Antworten';

  @override
  String orgDashOptionN(int n) {
    return 'Option $n';
  }

  @override
  String get orgDashAddOption => 'Option hinzufügen';

  @override
  String get orgDashNoGuestsConnected => 'Keine Gäste verbunden';

  @override
  String get orgDashReroll => 'Neu auslosen';

  @override
  String get orgDashPickWinner => 'Gewinner ziehen';

  @override
  String get orgDashSendToGuests => 'An Gäste senden';

  @override
  String get orgDashResendPoll => 'Umfrage erneut senden';

  @override
  String get orgDashSendPoll => 'Umfrage senden';

  @override
  String get orgDashStartingSoon => 'Beginnt bald';

  @override
  String get orgDashApplyNow => 'Jetzt anwenden';

  @override
  String get orgDashTapBeat => 'BEAT TIPPEN';

  @override
  String get orgDashInviteGuests => 'Gäste einladen';

  @override
  String get orgDashInviteGuestsBody =>
      'Bitte Gäste, den QR-Code in der Crowd-App zu scannen.';

  @override
  String get orgDashChoose2Colors => '2 Farben wählen';

  @override
  String get orgDashColorPickHint =>
      'Tippe ein Feld an und wähle dann eine Farbe aus der Skala unten.';

  @override
  String orgDashColorN(int n) {
    return 'Farbe $n';
  }

  @override
  String get orgDashNoNetwork =>
      'Kein Netzwerk verfügbar – Event kann nicht gestartet werden';

  @override
  String orgDashReadyCapacity(int devices, String transport) {
    return 'Bereit · bis zu ~$devices Geräte · $transport';
  }

  @override
  String get orgDashEnvCheck => 'Umgebungsprüfung';

  @override
  String get orgDashEnvCheckBody =>
      'Prüft, ob dein Gerät bereit zum Hosten ist';

  @override
  String get orgDashCannotStart => 'Kann nicht starten';

  @override
  String get orgDashEffectBasic => 'Basis';

  @override
  String get orgDashEffectPulse => 'Puls';

  @override
  String get orgDashEffectFlow => 'Fluss';

  @override
  String get orgDashEffectFlash => 'Blitz';

  @override
  String get orgDashEditPreset => 'Preset bearbeiten';

  @override
  String get orgDashNewPreset => 'Neues Preset';

  @override
  String get orgDashSaveChanges => 'Änderungen speichern';

  @override
  String get orgDashSavePreset => 'Preset speichern';

  @override
  String get orgDashBeatPad => 'Beat Pad';

  @override
  String get orgDashBeat => 'BEAT';

  @override
  String get orgDashBeatPadHint =>
      'Tippen, um allen Gästen einen Beat-Impuls zu senden';

  @override
  String get startupUpdateTitle => 'Update erforderlich';

  @override
  String get startupUpdateBody =>
      'Bitte aktualisiere Crowd auf die neueste Version, um fortzufahren.';

  @override
  String get startupUpdateAction => 'Ich habe aktualisiert, weiter';

  @override
  String get onboardingSlide1Title => 'Dein Handy,\nein Licht.';

  @override
  String get onboardingSlide1Tagline =>
      'Halt es hoch. Es hört die Musik und leuchtet im Takt.';

  @override
  String get onboardingSlide2Title => 'Viele Handys,\neine Show.';

  @override
  String get onboardingSlide2Tagline =>
      'Starte eine Show, Handys in der Nähe machen mit. WLAN an, kein Internet nötig.';

  @override
  String get onboardingSlide3Title => 'Bereit.';

  @override
  String get onboardingSlide3Tagline =>
      'Crowd nutzt das Mikrofon nur, um den Takt zu hören. Ton wird nie aufgenommen oder gesendet.';

  @override
  String get onboardingPhotoAck =>
      'Helle, blinkende Lichter. Damit bin ich einverstanden.';

  @override
  String get onboardingGrantMic => 'Mikrofon erlauben';

  @override
  String get privacyResetTitle => 'Audio-Lernen zurücksetzen?';

  @override
  String get privacyResetDone =>
      'Audio-Lernen auf Standardwerte zurückgesetzt.';

  @override
  String get audioLearningTitle => 'Audio-Lernen';

  @override
  String get audioLearningWhatTitle => 'Was es ist';

  @override
  String get audioLearningWhatBody =>
      'Jedes Telefonmikrofon hört Musik ein wenig anders. Crowd lernt, wie deins reagiert, und passt seine Beat-Erkennung entsprechend an — damit sich die Show speziell auf deinem Gerät präziser anfühlt.';

  @override
  String get audioLearningHowTitle => 'Wie es funktioniert';

  @override
  String get audioLearningHowBody =>
      'Nach jeder Show prüft Crowd, wie gut die Lichter der Musik gefolgt sind, und passt seine eigenen Audio-Einstellungen behutsam an. Das geschieht vollständig auf deinem Telefon — es wird kein Audio aufgezeichnet oder gespeichert und nichts wird jemals hochgeladen.';

  @override
  String get audioLearningWhenTitle => 'Wann zurücksetzen';

  @override
  String get audioLearningWhenBody =>
      'Wenn sich die Lichter jemals neben dem Beat anfühlen — zum Beispiel nachdem du die App in einem ganz anderen Raum oder mit einer neuen Soundanlage benutzt hast — setze die Abstimmung zurück, um das Gelernte zu löschen und neu zu beginnen.';

  @override
  String get audioLearningResetWarn =>
      'Dies löscht dauerhaft die auf diesem Telefon gelernte Abstimmung. Deine nächsten Shows lernen von Grund auf neu.';

  @override
  String get audioLearningResetCta => 'Daten zurücksetzen';

  @override
  String get audioLearningResetConfirm => 'Ja, Abstimmung zurücksetzen';

  @override
  String get audioLearningCancel => 'Abbrechen';

  @override
  String get latencyCalTitle => 'Lautsprecher-Timing';

  @override
  String get latencyCalCta => 'Messen';

  @override
  String get latencyCalRunning =>
      'Höre zu … bitte ein paar Sekunden leise sein.';

  @override
  String get latencyCalNoisy =>
      'Zu viele Hintergrundgeräusche — nicht gespeichert.';

  @override
  String get latencyCalFailed => 'Messung fehlgeschlagen — erneut versuchen.';

  @override
  String get settingsVersionDate => 'Juni 2026';

  @override
  String get settingsSetup => 'Deine Show';

  @override
  String get settingsColorPalette => 'Farbpalette';

  @override
  String get settingsFlashNote => 'Nutzt die Taschenlampe, keine Farben';

  @override
  String get settingsEffectStyle => 'Effektstil';

  @override
  String get settingsStarting => 'Wird gestartet…';

  @override
  String get settingsOnline => 'Live';

  @override
  String get settingsInviteGuests => 'Gäste einladen';

  @override
  String get settingsGroupMode => 'Gäste';

  @override
  String get settingsHostGroup => 'Andere mitmachen lassen';

  @override
  String get settingsJoinCode => 'Beitrittscode';

  @override
  String get groupVisibleNearby => 'In der Nähe sichtbar';

  @override
  String get groupQrOnly => 'Nur QR';

  @override
  String get groupSharingOff => 'Aus';

  @override
  String get groupLetOthersJoinSub => 'Other phones can join this show';

  @override
  String groupPhonesJoined(int count) {
    return '$count dabei';
  }

  @override
  String get groupOnlyYourPhone => 'Nur dein Handy';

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
  String get groupPrivateShort => 'Privat';

  @override
  String get groupPrivateHiddenDesc =>
      'Nicht in der Nähe sichtbar · Beitritt nur per QR';

  @override
  String groupJoinedOf(int joined, int max) {
    return '$joined/$max dabei';
  }

  @override
  String groupUpToOnWifi(int count) {
    return 'Bis zu $count über WLAN';
  }

  @override
  String get groupCodeCopied => 'Code kopiert';

  @override
  String get actionShare => 'Teilen';

  @override
  String get settingsConfigureNameGuest =>
      'Name und Gästeeinstellungen konfigurieren';

  @override
  String get settingsCustomColors => 'Eigene Palette';

  @override
  String get settingsColor1 => 'Farbe 1';

  @override
  String get settingsColor2 => 'Farbe 2';

  @override
  String get settingsSwapColors => 'Farben tauschen';

  @override
  String get settingsColorsMustDiffer =>
      'Wähle zwei deutlich unterschiedliche Farben';

  @override
  String get effectBasic => 'Basis';

  @override
  String get effectPulse => 'Puls';

  @override
  String get effectFlow => 'Fluss';

  @override
  String get effectFlash => 'Blitz';

  @override
  String get shareBody => 'Tritt meiner Crowd-Lichtshow bei!';

  @override
  String get shareSubject => 'Crowd-Lichtshow';

  @override
  String get netWifi => 'Wi-Fi';

  @override
  String get netWifiBody =>
      'Jedes Handy synchronisiert sich über dein WLAN, sodass die gesamte Lichtshow perfekt im Takt bleibt. Gäste können von überall im selben Netzwerk beitreten — ganz ohne Internet.';

  @override
  String get netNanTitle => 'Kein Router — direkte Synchronisierung';

  @override
  String get netNanBody =>
      'Kein WLAN-Router nötig — die Handys verbinden sich direkt miteinander. Das funktioniert überall, doch Reichweite und Gästezahl sind stärker begrenzt.';

  @override
  String get netOfflineTitle => 'Kein Netzwerk';

  @override
  String get netOfflineBody =>
      'Es wurde kein Netzwerk gefunden, daher sehen andere Handys dieses noch nicht. Du kannst auf diesem Gerät trotzdem eine Solo-Lichtshow starten.';

  @override
  String get netHowLabel => 'Wie es funktioniert';

  @override
  String get netImproveLabel => 'Mehr verbinden';

  @override
  String get netNanImprove =>
      'Bring alle Handys ins selbe WLAN — auch eines ohne Internet — um den ganzen Raum zu erreichen und mehr Gäste einzuladen.';

  @override
  String get netOfflineImprove =>
      'Schalte WLAN ein und tritt einem Netzwerk bei, damit sich die Handys finden. Unter Android kannst du auch ohne WLAN Handys in der Nähe hosten.';

  @override
  String get capUpTo20 => 'Bis zu 20 Gäste';

  @override
  String get capUpTo8 => 'Bis zu 8 Gäste';

  @override
  String capUpToGuests(int count) {
    return 'Bis zu $count Gäste';
  }

  @override
  String get capSoloOnly => 'Nur Solo';

  @override
  String get groupCapacity => 'Kapazität';

  @override
  String get netConnectingBest => 'Verbindung mit bestem Netzwerk…';

  @override
  String get netWifiConnected => 'Wi-Fi verbunden';

  @override
  String get netNoRouterP2p => 'Kein Router — direkte Synchronisierung';

  @override
  String get netNoNetworkDetected => 'Kein Netzwerk erkannt';

  @override
  String get groupMaxGuests => 'Max. Gäste';

  @override
  String groupConnected(int count) {
    return '$count verbunden';
  }

  @override
  String get groupLimitJoin => 'Begrenzen, wie viele beitreten können';

  @override
  String get groupSecurity => 'Sicherheit';

  @override
  String get groupPrivateEvent => 'Private Show';

  @override
  String get groupPrivateDescOn =>
      'Beitritt nur per QR-Code oder manueller Codeeingabe';

  @override
  String get groupPrivateDescOff => 'Für alle in der Nähe ohne Code sichtbar';

  @override
  String get groupLockPin => 'Mit PIN sperren';

  @override
  String get groupLockPinDescOn => 'Gäste benötigen eine 4-stellige PIN';

  @override
  String get groupLockPinDescOff => 'Jeder mit dem Code kann beitreten';

  @override
  String get groupEnterPinError => 'Gib eine 4-stellige PIN ein';

  @override
  String get groupSetup => 'Gruppen-Einrichtung';

  @override
  String get groupEventName => 'Name der Show';

  @override
  String get groupInvite => 'Einladen';

  @override
  String get groupShowQr => 'QR-Code anzeigen';

  @override
  String get groupShowQrDesc =>
      'Tippe zum Öffnen — scannen, um sofort beizutreten';

  @override
  String get groupInviteFriends => 'Freunde einladen';

  @override
  String get groupInviteFriendsDesc =>
      'Scannen zum Beitreten · tippen zum Teilen';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Tritt \"$ssid\" bei — tippe in der Systemaufforderung auf Beitreten';
  }

  @override
  String get groupModeJoinTitle => 'Gruppe beitreten';

  @override
  String get groupModeSearchHint => 'Gruppennamen oder Code eingeben';

  @override
  String get groupModeNoWifiSearching =>
      'Kein Wi-Fi — suche direkt nach Geräten in der Nähe';

  @override
  String get groupModeLiveEvents => 'Live-Events';

  @override
  String get groupModeNoMatching => 'Keine passenden Gruppen';

  @override
  String get groupModeNoGroups => 'Keine Gruppen gefunden';

  @override
  String get groupModeTryDifferent =>
      'Probiere einen anderen Namen oder gib einen Code ein';

  @override
  String get groupModePullRefresh =>
      'Zum Aktualisieren nach unten ziehen oder oben einen Code eingeben';

  @override
  String get groupModeHideSearch => 'Suche ausblenden';

  @override
  String get groupModeSearchScan => 'Code suchen oder scannen';

  @override
  String get qrScanTitle => 'QR-Code scannen';

  @override
  String get qrScanHint => 'Auf einen Gruppen-QR-Code richten';

  @override
  String get qrScanChecking => 'Wird geprüft…';

  @override
  String get qrScanNotFound =>
      'Diese Gruppe ist nicht aktiv — Code prüfen oder erneut versuchen';

  @override
  String get qrScanTryAnyway => 'Trotzdem versuchen';

  @override
  String get invalidQrTitle => 'Ungültiger QR-Code';

  @override
  String get invalidQrBody =>
      'Dieser Code gehört nicht zu einem Crowd-Event.\nScanne den QR-Code, der beim Event bereitgestellt wird.';

  @override
  String get groupCardRecent => 'KÜRZLICH';

  @override
  String get groupCardPrivate => 'PRIVAT';

  @override
  String get eventNoNetworkBody =>
      'Kein Netzwerk — verbinde dich mit demselben Wi-Fi wie der Host oder halte die Telefone für den Offline-Modus nah beieinander';

  @override
  String get eventErrWrongPin => 'Falsche PIN — versuche es erneut';

  @override
  String get eventErrNotFound => 'Gruppe nicht gefunden — überprüfe den Code';

  @override
  String get eventErrFull => 'Diese Gruppe ist voll';

  @override
  String get eventErrLateJoin =>
      'Show hat bereits begonnen — späterer Beitritt ist deaktiviert';

  @override
  String get eventErrQrOnly =>
      'QR-Code erforderlich — scanne den Code am Veranstaltungsort';

  @override
  String get eventErrRejected =>
      'Beitritt nicht möglich — tippe auf Verbinden, um es erneut zu versuchen';

  @override
  String get eventHostNotRespondingNearby =>
      'Host antwortet nicht — gehe näher zum Gerät des Hosts';

  @override
  String get eventHostNotRespondingWifi =>
      'Host antwortet nicht — stelle sicher, dass beide Telefone im selben Wi-Fi sind, oder halte sie für den Offline-Modus nah beieinander';

  @override
  String get eventFlashWarning =>
      'Diese Show kann blinkende Lichter enthalten. Nicht geeignet bei photosensibler Epilepsie.';

  @override
  String get eventJoiningByCode => 'Beitritt per Code';

  @override
  String get eventPinRequired => 'PIN erforderlich';

  @override
  String get eventEnterPin => 'Gib die 4-stellige PIN ein';

  @override
  String get eventOrganizedBadge => 'ORGANISIERTES EVENT';

  @override
  String eventMembersListening(String count) {
    return '$count hören zu';
  }

  @override
  String get eventDetailConnection => 'Verbindung';

  @override
  String get eventDetailGuests => 'Gäste';

  @override
  String get eventDetailAccess => 'Zugang';

  @override
  String get eventConnManualCode => 'Manueller Code';

  @override
  String get eventConnUnknown => 'Unbekannt';

  @override
  String get eventConnNearbyShort => 'In der Nähe';

  @override
  String get eventConnLimitedShort => 'Begrenzt';

  @override
  String get eventConnTypeOnJoin =>
      'Verbindungstyp wird beim Beitritt bestimmt';

  @override
  String get eventConnTriesWifi =>
      'Die App versucht zuerst Wi-Fi, dann Geräte in der Nähe';

  @override
  String get eventConnUseJoinScreen =>
      'Nutze den Beitritts-Bildschirm, um den Raum automatisch für eine reibungslosere Verbindung zu finden';

  @override
  String get eventConnNearby => 'In der Nähe (Wi-Fi Aware)';

  @override
  String get eventConnLimitedCapacity => 'Begrenzte Kapazität';

  @override
  String get eventConnDirectDevice =>
      'Direkt von Gerät zu Gerät · kein Router nötig';

  @override
  String get eventConnRange30 => 'Reichweite bis zu ~30 m · wie Wi-Fi';

  @override
  String get eventConnBestGroups30 =>
      'Am besten für Gruppen bis zu ~30 Geräten';

  @override
  String get eventConnJoinSameWifi =>
      'Tritt demselben Wi-Fi-Netzwerk bei für bis zu ~100 Gäste';

  @override
  String get eventConnKeepForeground =>
      'Halte die App während der Show im Vordergrund';

  @override
  String get eventConnWifiNetwork => 'Wi-Fi-Netzwerk';

  @override
  String get eventConnOptimal => 'Optimal';

  @override
  String get eventConnSameLocalNet => 'Selbes lokales Netzwerk wie der Host';

  @override
  String get eventConnSupports100 => 'Unterstützt bis zu ~100 Gäste';

  @override
  String get eventConnBestSync =>
      'Beste Synchronisationsqualität und Reichweite';

  @override
  String get eventConnCurrent => 'Aktuell';

  @override
  String get eventConnBestType =>
      'Du nutzt den besten Verbindungstyp. Halte die App während der Show im Vordergrund.';

  @override
  String get eventConnHowToImprove => 'So verbesserst du es';

  @override
  String get visSessionAutoClose =>
      'Die Session wird in 5 Minuten automatisch geschlossen (4-Std-Limit).';

  @override
  String get visHostNotFound => 'Host nicht gefunden';

  @override
  String get visHostDisconnected => 'Host getrennt';

  @override
  String get visSwipeToChange => 'Wischen zum Ändern';

  @override
  String get visTapToExit => '3× tippen zum Beenden';

  @override
  String get visBeatSyncQuestion => 'Wie gut war die Beat-Synchronisation?';

  @override
  String get visBeatSyncHelp => 'Hilft uns, die BPM-Erkennung zu verbessern';

  @override
  String get visFeedbackHint => 'Noch etwas? (optional)';

  @override
  String get visPaused => 'Pausiert';

  @override
  String get visUntilShowStarts => 'bis die Show beginnt';

  @override
  String get visHostAdjusting => 'Der Host passt die Einstellungen an';

  @override
  String get visShowEnded => 'Show beendet';

  @override
  String get visStartingSoon => 'Beginnt in Kürze';

  @override
  String get visHostMayHaveLeft =>
      'Der Host hat die Sitzung möglicherweise verlassen.';

  @override
  String get visHostOffline => 'Sie sind offline oder außer Reichweite.';

  @override
  String get visNoAudio => 'Kein Ton erkannt';

  @override
  String get visNoAudioBlocked =>
      'Das Mikrofon ist blockiert. Aktiviere es in den Einstellungen.';

  @override
  String get visNoAudioPermission => 'Die Mikrofonberechtigung wird benötigt.';

  @override
  String get visNoAudioMicBusy => 'Eine andere App benutzt das Mikrofon.';

  @override
  String get visNoAudioPlayMusic =>
      'Spiel Musik in der Nähe ab oder geh näher an den Lautsprecher.';

  @override
  String get visNoAudioTapHide => 'Tippe, um es für diese Show auszublenden';

  @override
  String get visNoAudioTapRetry => 'Tippe, um es erneut zu versuchen';

  @override
  String get visNoAudioTapAllow => 'Tippe, um das Mikrofon zu erlauben';

  @override
  String get visNoAudioTapSettings => 'Tippe, um die Einstellungen zu öffnen';

  @override
  String get visRaffleWinner => 'Gewinner';

  @override
  String get visIsWinner => 'ist der Gewinner!';

  @override
  String get betaConfirmEnableTitle => 'Crowd verbessern helfen?';

  @override
  String get betaConfirmEnableBody =>
      'Dein Telefon sendet uns anonyme Infos, wenn etwas schiefgeht, und welche Funktionen du nutzt — damit wir Probleme beheben und die Lichter besser zur Musik passen. Wir hören nie dein Audio und wissen nie, wer du bist.';

  @override
  String get betaConfirmDisableTitle => 'Teilen beenden?';

  @override
  String get betaConfirmDisableBody =>
      'Dein Telefon sendet nichts mehr. Das ist völlig in Ordnung — du kannst es jederzeit wieder aktivieren.';

  @override
  String get betaConfirmEnableCta => 'Ja, helfen';

  @override
  String get betaConfirmDisableCta => 'Deaktivieren';

  @override
  String get betaPointHelp =>
      'Du testest eine frühe Version — und hilfst, sie zu gestalten';

  @override
  String get betaPointData => 'Nutzungsdaten verbessern die Erkennung';

  @override
  String get betaPointPrivate => 'Nie dein Audio, Name oder Standort';

  @override
  String get netWifiImprove =>
      'Halte alle Handys im selben WLAN und nah am Router — so bleiben die meisten Gäste perfekt synchron.';

  @override
  String get netKeepStrongLabel => 'Stark halten';

  @override
  String get introHostTitle => 'Du bist der Host';

  @override
  String get introGuestTitle => 'Du bist dabei';

  @override
  String get introSwipeEffect =>
      'Wische nach links oder rechts, um den Effekt zu wechseln';

  @override
  String get introTapExit => 'Tippe 3-mal auf den Bildschirm zum Beenden';

  @override
  String get introTapToStart => 'Tippe irgendwo, um zu starten';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

  @override
  String get buildUnidentifiedBanner =>
      'Build not identified — telemetry is OFF';

  @override
  String get audioAdvanced => 'Mehr dazu';

  @override
  String audioFactAccuracyMs(int ms) {
    return '±$ms ms';
  }

  @override
  String audioFactTweaksN(int count) {
    return '$count Einstellungen angepasst';
  }

  @override
  String get audioFactLock => 'Beat-Treffer letzte Show';

  @override
  String get audioLockGood => 'gut';

  @override
  String get audioLockFair => 'okay';

  @override
  String get audioLockWeak => 'schwach';

  @override
  String get audioFactsDetail => 'Messdetails';

  @override
  String get audioDetailTones => 'Gehörte Testtöne';

  @override
  String get audioDetailRoom => 'Raum bei der Messung';

  @override
  String get audioDetailReported => 'Handy meldete';

  @override
  String get audioDetailMeasured => 'Tatsächlich gemessen';

  @override
  String get audioDetailQuiet => 'leise genug';

  @override
  String get audioDetailLoud => 'zu laut';

  @override
  String get audioWhatMeasure =>
      '„Messen“ spielt ein paar Testtöne und misst, wann das Mikrofon sie hört. Diese Verzögerung wird abgezogen, damit die Lichter auf dem Beat landen.';

  @override
  String get audioWhatReset =>
      '„Zurücksetzen“ löscht, was dieses Handy über das Hören von Musik gelernt hat. Nur nutzen, wenn die Lichter schlechter wurden.';

  @override
  String get latencyCalOk => 'Messung erfolgreich.';

  @override
  String get latencyCalFailHeadset =>
      'Kopfhörer abziehen — der eigene Lautsprecher wird gebraucht.';

  @override
  String get latencyCalFailMusic => 'Musik auf diesem Handy stoppen.';

  @override
  String get latencyCalFailVolume => 'Medienlautstärke erhöhen.';

  @override
  String get latencyCalFailNoise => 'Hier ist es zu laut — in Ruhe messen.';

  @override
  String get latencyCalFailNoSignal =>
      'Das Mikrofon hörte den Lautsprecher nicht — stumm oder verdeckt?';

  @override
  String get latencyCalFailMic => 'Eine andere App benutzt das Mikrofon.';

  @override
  String get latencyCalFailShow => 'Zuerst die Lichtshow beenden.';

  @override
  String get feedbackSend => 'Senden';

  @override
  String get feedbackHint => 'Was ist passiert? Je mehr Details, desto besser.';

  @override
  String get feedbackContactHint =>
      'E-Mail (optional, falls du eine Antwort willst)';

  @override
  String get homeHeadline => 'Ein Beat.\nAlle Lichter.';

  @override
  String get homeNearbyFind => 'Shows in der Nähe finden';

  @override
  String get homeNearbyFindMeta => 'Zum Suchen tippen';

  @override
  String get homeNearbyNone => 'Keine Shows in der Nähe';

  @override
  String get homeNearbyNoneMeta => 'Zum erneuten Suchen tippen';

  @override
  String get homeNearbySearching => 'Suche läuft…';

  @override
  String get homeNearbyJoin => 'Zum Beitreten tippen';

  @override
  String get homeNearbyMany => 'Shows in der Nähe';

  @override
  String get homeNearbyChoose => 'Zum Auswählen tippen';

  @override
  String get homeNearbyOffline => 'Kein Netzwerk';

  @override
  String get homeNearbyOfflineMeta => 'WLAN einschalten, um Shows zu finden';

  @override
  String get nearbySheetTitle => 'Shows in der Nähe';

  @override
  String get homeTileFeedback => 'Feedback';

  @override
  String get homeTileAudio => 'Audio';

  @override
  String get homeTilePrivacy => 'Datenschutz';

  @override
  String get homeTileSettings => 'Einstellungen';

  @override
  String get homeTileFollow => 'Folge uns';

  @override
  String get settingsDarkMode => 'Dunkelmodus';

  @override
  String get settingsDeleteData => 'Meine Daten löschen';

  @override
  String get settingsBetaTitle => 'Hilf mit, Crowd besser zu machen';

  @override
  String get settingsBetaBody =>
      'Nach jeder Show schickt uns dein Handy einen kurzen, anonymen Bericht, wie die Lichter liefen.';

  @override
  String get settingsBetaGetBeat => 'Ob die Lichter dem Beat gefolgt sind';

  @override
  String get settingsBetaGetCrash =>
      'Ob die App hängen blieb oder sich geschlossen hat';

  @override
  String get settingsBetaGetPhone => 'Dein Handymodell und die Systemversion';

  @override
  String get settingsBetaNever => 'Nie dein Ton, Name oder Standort';

  @override
  String get settingsBetaDeleteAsk => 'Sollen wir sie löschen? ';

  @override
  String get settingsDeleteBody =>
      'Schick uns eine kurze Nachricht und wir löschen alles, was dein Handy uns gesendet hat.';

  @override
  String get homeTileWebsite => 'Website';

  @override
  String get settingsLanguage => 'Sprache';

  @override
  String get settingsPermissions => 'Berechtigungen';

  @override
  String get settingsTerms => 'Nutzungsbedingungen';

  @override
  String get settingsLicenses => 'Lizenzen';

  @override
  String get settingsAbout => 'Über';

  @override
  String get aboutTagline => 'Macht jedes Handy zum Teil der Lichtshow.';

  @override
  String get aboutPrivacy => 'Datenschutzerklärung';

  @override
  String get aboutLicences => 'Open-Source-Lizenzen';

  @override
  String get aboutContact => 'Kontakt';

  @override
  String get aboutEmail => 'E-Mail';

  @override
  String get aboutEmailCopied => 'E-Mail-Adresse kopiert';

  @override
  String get settingsMusicBrightness => 'Helligkeit folgt der Musik';

  @override
  String get settingsTorch => 'Taschenlampe erlauben';

  @override
  String get settingsLanguagePhone => 'Handysprache';

  @override
  String get homeTileImprove => 'Verbessern';

  @override
  String get audioLearningLastToday => 'heute';

  @override
  String get audioLearningLastYesterday => 'vor 1 T';

  @override
  String get latencyCalGood =>
      'Gute Messung. Speichern, damit das Timing sitzt.';

  @override
  String get feedbackSent => 'Gesendet';

  @override
  String get feedbackErrorNetwork =>
      'Senden fehlgeschlagen — Verbindung prüfen und erneut versuchen.';

  @override
  String get feedbackErrorDetail => 'Bitte etwas mehr Details hinzufügen.';

  @override
  String get betaPointFix => 'Absturzberichte beschleunigen Fixes';

  @override
  String get betaPointOff => 'Jederzeit abschaltbar';

  @override
  String get reportIntro =>
      'Erzähl uns, was passiert ist oder was besser werden soll.';

  @override
  String get reportSentBody => 'Dein Feedback ist unterwegs. Danke!';

  @override
  String get reportDone => 'Fertig';

  @override
  String get audioIntro =>
      'Crowd lernt, wie dein Handy den Beat hört, damit die Lichter ihm genauer folgen.';

  @override
  String get audioStatusNone => 'Noch keine Abstimmung';

  @override
  String get audioTimingNone => 'Nicht gemessen';

  @override
  String get latencyCalChecking => 'Handy wird vorbereitet…';

  @override
  String get latencyCalReady =>
      'Lautsprecher, Lautstärke und Raum sind geprüft.';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Handys',
      one: '1 Handy',
    );
    return '$_temp0';
  }

  @override
  String audioLearningLastDaysAgo(Object count) {
    return 'vor $count T';
  }

  @override
  String audioStatusLearned(int count) {
    return '$count Shows gelernt';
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
    return 'Töne gehört $kept von $played · Raum $db dB, $verdict';
  }

  @override
  String audioDetailDelay(Object measured, Object reported) {
    return 'Handy meldet $reported ms, wirklich $measured ms';
  }

  @override
  String get groupPublicLabel => 'Öffentliche Show';

  @override
  String get groupPublicOnSub =>
      'Handys in der Nähe sehen sie und können beitreten';

  @override
  String get groupGuestEffectsOffSub => 'Gäste zeigen deinen Effekt';

  @override
  String get showBrightnessMusicSub => 'Heller, wenn die Musik lauter wird';

  @override
  String get showBrightnessSteadySub => 'Eine gleichbleibende Helligkeit';

  @override
  String get batteryTitle => 'Lass die Show weiterlaufen';

  @override
  String get batteryBody =>
      'Android kann Crowd im Hintergrund anhalten, um Akku zu sparen, und die Lichtshow abbrechen. Erlaube Hintergrundaktivität, damit sie das ganze Event läuft.';

  @override
  String get batteryAllow => 'Hintergrundaktivität erlauben';

  @override
  String groupPhonesJoinedOf(int count, int max) {
    return '$count/$max dabei';
  }

  @override
  String get netConnectionTitle => 'Verbindung';

  @override
  String get netTierChecking => 'Wird geprüft …';

  @override
  String get netTierExcellent => 'Sehr gut';

  @override
  String get netTierGood => 'Gut';

  @override
  String get netTierPoor => 'Schwach';

  @override
  String get netTierOffline => 'Keine Verbindung';

  @override
  String netTierCapacity(int max) {
    return 'Bis zu $max Gäste';
  }

  @override
  String get netExcellentBody =>
      'Du bist in einem WLAN. Handys im selben Netz treten darüber bei. Manche Gäste-WLANs blockieren das.';

  @override
  String get netGoodBody =>
      'WLAN ist an, kein Netz nötig. Die ersten Handys bekommen eine schnelle Direktverbindung, die übrigen eine langsamere. Nur Android-Handys, in der Nähe.';

  @override
  String get netPoorBody =>
      'WLAN ist an, kein Netz nötig. Handys sprechen direkt mit deinem, aber langsam. Nur wenige Android-Handys, in der Nähe.';

  @override
  String get netOfflineBody2 =>
      'Kein WLAN und keine Direktverbindung, die meisten Handys erreichen deins nicht. Die Show läuft trotzdem auf diesem Handy.';

  @override
  String get netImproveTitle => 'So wird es besser';

  @override
  String get netTipsExcellent =>
      'Gäste ins selbe WLAN holen.\nIn der Nähe des Routers bleiben.';

  @override
  String get netTipsLink =>
      'Geh mit deinen Gästen ins selbe WLAN — auch ohne Internet. Dann ist sie sehr gut.\nHandys nah an deinem halten.\nCrowd „Geräte in der Nähe“ erlauben.';

  @override
  String get netTipsOffline =>
      'WLAN einschalten — du musst keinem Netz beitreten.\nOder mit den Gästen ins selbe WLAN gehen.';

  @override
  String get netHeadChecking => 'Verbindung wird geprüft …';

  @override
  String get netHeadExcellent => 'Sehr gute Verbindung';

  @override
  String get netHeadGood => 'Gute Verbindung';

  @override
  String get netHeadPoor => 'Schwache Verbindung';

  @override
  String get netHeadOffline => 'Keine Verbindung';

  @override
  String get onboardingSoundTitle => 'Ton\neinrichten?';

  @override
  String get onboardingSoundTagline =>
      'Dein Handy spielt ein paar Klicks und misst seine Verzögerung, damit das Licht den Takt trifft. Ein paar Sekunden, an einem ruhigen Ort.';
}

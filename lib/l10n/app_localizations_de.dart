// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get homeStartTitle => 'Show starten';

  @override
  String get homeStartSubtitle => 'Verwandle Musik in Farbe';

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
  String get actionStartShow => 'Lichtshow starten';

  @override
  String get actionReconnect => 'Erneut verbinden';

  @override
  String get actionConnect => 'Verbinden';

  @override
  String get actionGoBack => 'Zurück';

  @override
  String get actionDismiss => 'Schließen';

  @override
  String get micAccessNeeded => 'Mikrofonzugriff erforderlich';

  @override
  String get micAllow => 'Mikrofon zulassen';

  @override
  String get startupUpdateTitle => 'Update erforderlich';

  @override
  String get startupUpdateBody =>
      'Bitte aktualisiere Crowd auf die neueste Version, um fortzufahren.';

  @override
  String get introMicNote =>
      'Crowd nutzt das Mikrofon nur, um den Takt zu hören. Ton wird nie aufgenommen oder gesendet.';

  @override
  String get introFlashNotice =>
      'Helle, blinkende Lichter — bei Lichtempfindlichkeit bitte vorsichtig sein.';

  @override
  String get privacyResetTitle => 'Audio-Lernen zurücksetzen?';

  @override
  String get privacyResetDone =>
      'Audio-Lernen auf Standardwerte zurückgesetzt.';

  @override
  String get audioLearningTitle => 'Auf dieses Handy abgestimmt';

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
  String get latencyCalTitle => 'Lautsprecher-Verzögerung';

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
  String get settingsSetup => 'Deine Show';

  @override
  String get settingsColorPalette => 'Farbpalette';

  @override
  String get settingsFlashNote => 'Nutzt die Taschenlampe, keine Farben';

  @override
  String get settingsEffectStyle => 'Effektstil';

  @override
  String get settingsOnline => 'Live';

  @override
  String get settingsInviteGuests => 'Gäste einladen';

  @override
  String get settingsGroupMode => 'Gäste';

  @override
  String groupPhonesJoined(int count) {
    return '$count dabei';
  }

  @override
  String get paletteCustom => 'Eigene';

  @override
  String get settingsEditShow => 'Show bearbeiten';

  @override
  String get settingsShowIcon => 'Symbol';

  @override
  String get settingsShowIconHint => 'Tippe auf das Symbol für ein neues';

  @override
  String get settingsCustomColors => 'Eigene Palette';

  @override
  String get settingsColor1 => 'Farbe 1';

  @override
  String get settingsColor2 => 'Farbe 2';

  @override
  String get settingsSwapColors => 'Farben tauschen';

  @override
  String get settingsLightness => 'Helligkeit';

  @override
  String get settingsAutoContrast => 'Auto-Kontrast';

  @override
  String get settingsCvdWarning => 'Geringer Kontrast bei Farbenblindheit';

  @override
  String get settingsCvdFix => 'Anpassen';

  @override
  String get effectBasic => 'Basis';

  @override
  String get effectPulse => 'Puls';

  @override
  String get effectFlow => 'Fluss';

  @override
  String get effectFlash => 'Blitz';

  @override
  String get netConnectingBest => 'Verbindung mit bestem Netzwerk…';

  @override
  String get groupPrivateDescOn => 'Beitritt nur per QR-Code';

  @override
  String get groupEventName => 'Name der Show';

  @override
  String get groupInvite => 'Einladen';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Tritt \"$ssid\" bei — tippe in der Systemaufforderung auf Beitreten';
  }

  @override
  String get qrScanTitle => 'QR-Code scannen';

  @override
  String get qrScanHint => 'Auf einen Gruppen-QR-Code richten';

  @override
  String get invalidQrTitle => 'Ungültiger QR-Code';

  @override
  String get invalidQrBody =>
      'Dieser Code gehört nicht zu einem Crowd-Event.\nScanne den QR-Code, der beim Event bereitgestellt wird.';

  @override
  String get eventNoNetworkBody =>
      'Kein Netzwerk — verbinde dich mit demselben Wi-Fi wie der Host oder halte die Telefone für den Offline-Modus nah beieinander';

  @override
  String get eventErrNotFound =>
      'Gruppe nicht gefunden — scanne den QR-Code erneut';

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
  String get visSessionAutoClose =>
      'Die Session wird in 5 Minuten automatisch geschlossen (4-Std-Limit).';

  @override
  String get visHostNotFound => 'Host nicht gefunden';

  @override
  String get visHostDisconnected => 'Host getrennt';

  @override
  String get visTapToExit => 'Nochmal tippen zum Beenden';

  @override
  String get visLightTooWarm =>
      'Handy zu warm. Das Licht kommt von selbst zurück.';

  @override
  String get visTapForStatus => '2× tippen: Status und Beenden';

  @override
  String get visHoldToExit => 'Halten zum Beenden';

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
  String get visHostOffline => 'Der Host ist offline oder außer Reichweite.';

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
  String get visNoAudioTapRetry => 'Tippen für neuen Versuch';

  @override
  String get visNoAudioTapAllow => 'Tippe, um das Mikrofon zu erlauben';

  @override
  String get visNoAudioTapSettings => 'Tippen für Einstellungen';

  @override
  String get betaConfirmEnableTitle => 'Crowd verbessern helfen?';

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
  String get betaPointData => 'Nutzungsdaten verbessern die Erkennung';

  @override
  String get betaPointPrivate => 'Nie dein Audio, Name oder Standort';

  @override
  String get introHostTitle => 'Du bist der Host';

  @override
  String get introGuestTitle => 'Du bist dabei';

  @override
  String get introTapExit =>
      'Tippe 2-mal auf den Bildschirm für Status und Beenden';

  @override
  String get introTapToStart => 'Tippe irgendwo, um zu starten';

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
  String get audioFactLock => 'Licht im Takt';

  @override
  String get audioLockGood => 'Super';

  @override
  String get audioLockFair => 'OK';

  @override
  String get audioLockWeak => 'Unruhig';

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
  String get audioLockNone => 'Noch keine Show';

  @override
  String get audioLockHintNone => 'Zeigt, wie deine letzte Show lief.';

  @override
  String get audioLockHintWeak => 'Näher zum Lautsprecher oder Musik lauter.';

  @override
  String get audioTimingDone => 'Korrigiert';

  @override
  String get audioTimingHintNone =>
      'Tippe auf Messen, falls das Licht zu spät kommt.';

  @override
  String get audioTimingHintDone =>
      'Das Licht ist verschoben, damit es genau auf den Takt fällt.';

  @override
  String get audioLearningHint =>
      'Crowd passt sich nach jeder Show ein wenig an.';

  @override
  String get audioDetailCorrection => 'Verzögerungskorrektur';

  @override
  String get audioDetailScore => 'Taktwert, letzte Show';

  @override
  String get audioDetailQuiet => 'leise genug';

  @override
  String get audioDetailLoud => 'zu laut';

  @override
  String get audioWhatMeasure =>
      '„Messen“ spielt ein paar Testtöne und misst, wann das Mikrofon sie hört. Diese Verzögerung wird abgezogen, damit die Lichter auf dem Beat landen.';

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
  String get feedbackHint => 'Beschreibe das Problem oder deine Idee …';

  @override
  String get feedbackContactHint => 'E-Mail (optional)';

  @override
  String get homeHeadline => 'Ein Beat.\nAlle Lichter.';

  @override
  String get homeNearbyFind => 'Shows in der Nähe finden';

  @override
  String get homeNearbyFindMeta => 'Zum Suchen tippen';

  @override
  String get homeNearbyNone => 'Keine Shows in der Nähe';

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
  String get homeTileSettings => 'Einstellungen';

  @override
  String get homeTileFollow => 'Folge uns';

  @override
  String get settingsDeleteData => 'Meine Daten löschen';

  @override
  String get settingsBetaTitle => 'Hilf mit, Crowd besser zu machen';

  @override
  String get settingsBetaBody =>
      'Anonyme Daten aus deinen Shows helfen uns, Crowd zu verbessern.';

  @override
  String get settingsBetaNote =>
      'Ton wird nie aufgenommen. Die Daten werden unter einer zufälligen ID gespeichert, nicht unter deinem Namen. Du kannst das jederzeit ausschalten.';

  @override
  String get settingsSectionShow => 'Lichtshow';

  @override
  String get settingsSectionGeneral => 'Allgemein';

  @override
  String get settingsDeleteBody =>
      'Löscht die Sitzungsprotokolle dieses Handys und was die App über deine Shows gespeichert hat, und schaltet das Teilen aus. Bereits an unsere Anbieter gesendete Nutzungsstatistiken und Absturzberichte bleiben.';

  @override
  String get settingsDeleteConfirmCta => 'Endgültig löschen';

  @override
  String get settingsDeleteSuccess => 'Deine Daten wurden gelöscht.';

  @override
  String get settingsDeleteFailed =>
      'Löschen derzeit nicht möglich. Prüfe deine Verbindung und versuche es erneut.';

  @override
  String get homeTileWebsite => 'Website';

  @override
  String get settingsLanguage => 'Sprache';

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
  String get feedbackErrorNetwork =>
      'Senden fehlgeschlagen — Verbindung prüfen und erneut versuchen.';

  @override
  String get feedbackErrorDetail => 'Bitte etwas mehr Details hinzufügen.';

  @override
  String get betaPointFix => 'Absturzberichte beschleunigen Fixes';

  @override
  String get betaPointOff => 'Jederzeit abschaltbar';

  @override
  String get reportIntro => 'Fehler gefunden oder eine Idee? Sag es uns.';

  @override
  String get reportSentBody => 'Dein Feedback ist unterwegs. Danke!';

  @override
  String get reportSentTitle => 'Gesendet';

  @override
  String get reportDone => 'Fertig';

  @override
  String get audioIntro =>
      'Wie gut das Licht auf diesem Handy der Musik folgt.';

  @override
  String get audioPageTitle => 'Handy-Audio';

  @override
  String get audioResetTitle => 'Audio-Daten zurücksetzen?';

  @override
  String get audioResetConfirm => 'Zurücksetzen';

  @override
  String get audioShowsTitle => 'Bisherige Shows';

  @override
  String get audioShowsHint => 'Crowd passt sich nach jeder Show ein wenig an.';

  @override
  String get audioResetBody =>
      'Löscht, was dieses Handy gelernt hat. Bereits gesendete Daten bleiben; lösche sie in den Einstellungen.';

  @override
  String get audioMeasureTitle => 'Lautsprecher-Verzögerung messen';

  @override
  String get audioMeasureBody =>
      'Spielt ein paar Klicks ab und misst die Verzögerung des Lautsprechers. Nötig: ruhiger Raum, keine Kopfhörer, keine Musik.';

  @override
  String get audioMeasureStart => 'Starten';

  @override
  String get audioAdvPhone => 'Handy';

  @override
  String get audioAdvModel => 'Modell';

  @override
  String get audioAdvMic => 'Mikrofon';

  @override
  String get audioAdvScreen => 'Display';

  @override
  String get audioAdvClass => 'Leistung';

  @override
  String get audioStatusNone => 'Noch nicht';

  @override
  String get audioTimingNone => 'Nicht gemessen';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Geräte',
      one: '1 Gerät',
    );
    return '$_temp0';
  }

  @override
  String audioStatusLearned(int count) {
    return 'Nach $count Shows';
  }

  @override
  String audioTimingMs(int ms) {
    return '$ms ms';
  }

  @override
  String get groupPublicLabel => 'Gruppenshow';

  @override
  String get groupPublicOnSub =>
      'Handys in der Nähe sehen sie und können beitreten';

  @override
  String get groupInvertLabel => 'Hälfte umgekehrt';

  @override
  String get groupInvertOffSub => 'Alle Handys leuchten gleich';

  @override
  String get groupInvertOnSub =>
      'Die Hälfte der Handys leuchtet in der anderen Farbe';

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
  String netExplainExcellent(int max) {
    return 'Die Verbindung ist sehr gut: Handys im selben Netzwerk finden sich von selbst, daher können bis zu $max Gäste beitreten.';
  }

  @override
  String get netDoExcellent =>
      'Alle ins selbe Netzwerk und so nah am Router wie möglich. Je näher die Handys, desto stabiler.';

  @override
  String netExplainGood(int max) {
    return 'Die Verbindung ist gut: Android-Handys in der Nähe verbinden sich direkt, ohne Netzwerk. Ein Handy hält nur begrenzt viele direkte Verbindungen, daher können bis zu $max Gäste beitreten.';
  }

  @override
  String netExplainPoor(int max) {
    return 'Die Verbindung ist schwach: Android-Handys in der Nähe verbinden sich direkt, aber langsam, und jedes weitere bremst mehr. Daher können bis zu $max Gäste beitreten.';
  }

  @override
  String get netDoLink =>
      'Für mehr Gäste alle Handys ins selbe Netzwerk bringen. Die Handys so nah beieinander halten wie möglich.';

  @override
  String get netExplainOfflineIos =>
      'Dieses iPhone findet gerade keine anderen Handys, daher kann niemand beitreten. Die Show auf diesem Handy läuft trotzdem.';

  @override
  String get netDoOfflineIos =>
      'Alle Handys ins selbe Netzwerk: zu Hause, im Lokal oder am Hotspot eines Handys.';

  @override
  String get netExplainOfflineAndroid =>
      'Dieses Handy findet gerade keine anderen Handys, daher kann niemand beitreten. Die Show auf diesem Handy läuft trotzdem.';

  @override
  String get netDoOfflineAndroid =>
      'Siehst du die Schaltfläche Einschalten, tippe darauf und lege den Schalter um; du musst dich mit nichts verbinden. Sonst alle Handys ins selbe Netzwerk.';

  @override
  String get netImproveTitle => 'So wird es besser';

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
  String get eventErrNanWifiOff =>
      'Schalte Wi-Fi für die direkte Synchronisierung ein (kein Router nötig).';

  @override
  String get eventErrHotspotUnavailable =>
      'Hotspot für Gäste ohne Wi-Fi kann nicht erstellt werden. Schalte Wi-Fi ein (kein Router nötig) und versuche es erneut.';

  @override
  String get startupUpdateOpenStore => 'Jetzt aktualisieren';

  @override
  String get permissionCameraTitle => 'Kamerazugriff nötig';

  @override
  String get permissionCameraBody =>
      'Crowd benötigt Kamerazugriff zum Scannen von Event-QR-Codes. Aktiviere ihn in den Einstellungen.';

  @override
  String get permissionNearbyTitle => 'Geräte in der Nähe nötig';

  @override
  String get permissionNearbyBody =>
      'Crowd nutzt Geräte in der Nähe und Bluetooth, um Handys um dich herum zu finden und zu synchronisieren. Aktiviere dies in den Einstellungen.';

  @override
  String get actionOpenSettings => 'Einstellungen öffnen';

  @override
  String get settingsFlashComfort =>
      'Komfortmodus: Die Taschenlampe blinkt langsam.';

  @override
  String get settingsFlashNoHardware => 'Dieses Gerät hat keine Taschenlampe';

  @override
  String get errorSurfaceTitle => 'Etwas hat gestoppt';

  @override
  String get errorSurfaceBody =>
      'Geh zurück oder öffne Crowd neu, um fortzufahren.';

  @override
  String get connFixRadioTitle => 'Lass andere Handys dich finden';

  @override
  String get connFixRadioBody =>
      'Tippe auf Einschalten und lege im Fenster, das sich öffnet, den Schalter um. Sonst musst du nichts auswählen.';

  @override
  String get connFixRadioAction => 'Einschalten';

  @override
  String get actionNotNow => 'Nicht jetzt';

  @override
  String get connFixSameTitle => 'Die Handys sehen sich noch nicht';

  @override
  String get connFixSameBody =>
      'Bring alle Handys ins selbe Netzwerk: zu Hause, vor Ort, oder schalte auf einem Handy den Hotspot ein und verbinde die anderen damit.';

  @override
  String get connFixSameBodyIos =>
      'Ein iPhone findet andere Handys nur über ein gemeinsames Netzwerk. Öffne auf jedem Handy die Einstellungen und wähle dasselbe: zu Hause, vor Ort oder den Hotspot eines Handys.';

  @override
  String get dndPromptTitle => 'Keine Störungen während der Show';

  @override
  String get dndPromptBody =>
      'Crowd kann Anrufe und Mitteilungen stummschalten, solange die Lichter laufen, und danach wieder einschalten. Tippe auf Erlauben und schalte Crowd in der Liste ein.';

  @override
  String get dndPromptAllow => 'Erlauben';

  @override
  String get homeNearbyNoPhones => 'Keine anderen Handys zu sehen';

  @override
  String get homeNearbyHowTo => 'Tippen, um zu sehen, was zu tun ist';

  @override
  String get betaConfirmEnableBody =>
      'Dein Telefon sendet uns anonyme Infos, wenn etwas schiefgeht, und welche Funktionen du nutzt — damit wir Probleme beheben und die Lichter besser zur Musik passen. Wir hören nie dein Audio und wissen nie, wer du bist.';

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
      'Aktiviere **Nicht stören** oder den **Flugmodus**, damit keine Mitteilungen die Show stören.';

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
  String get settingsSafety => 'Komfortmodus';

  @override
  String get settingsTorch => 'Taschenlampe erlauben';

  @override
  String get settingsBetaPoint1 => 'Bessere Beat-Erkennung';

  @override
  String get settingsBetaPoint2 => 'Flüssigere Lichter auf jedem Handy';

  @override
  String get settingsBetaPoint3 => 'Weniger Abstürze';

  @override
  String get settingsBetaNever =>
      '* Nie gesendet: Ton, persönliche Daten oder Standort.';

  @override
  String get safetyIntro => 'Passe die Show an dein Befinden an.';

  @override
  String get carefulTitle => 'Komfortmodus einschalten';

  @override
  String get carefulBody => 'Ruhigere Farbwechsel, Blitz blinkt langsam.';

  @override
  String get safetyNotSafe =>
      'Blinkendes Licht kann bei manchen Menschen Anfälle auslösen, auch in diesem Modus.';

  @override
  String get safetyUnwell =>
      'Hattest du schon einmal einen, frag vorher einen Arzt. Wird dir schwindlig oder unwohl, hör auf und schau weg.';

  @override
  String get homeNearbyWaiting => 'Warte auf eine Show';

  @override
  String get homeNearbyWaitingMeta => 'Erscheint hier automatisch';

  @override
  String get demoShowNoConnect =>
      'Das ist eine Demo-Show, es gibt nichts zu verbinden.';

  @override
  String get homeNearbyTitle => 'Show beitreten';

  @override
  String get homeNearbyNoneYet => 'Noch keine in der Nähe';

  @override
  String homeNearbyManyShort(int count) {
    return '$count in der Nähe';
  }

  @override
  String get comfortLightTitle => 'Weicheres Licht';

  @override
  String get comfortLightBody => 'Der Bildschirm ist dunkler und wärmer';

  @override
  String get comfortMotionTitle => 'Keine bewegten Muster';

  @override
  String get comfortMotionBody => 'Ruhige Farbe statt Ringen und Wellen';

  @override
  String get comfortColoursTitle => 'Klarere Farben';

  @override
  String get comfortColoursBody => 'Farben, die sich deutlich unterscheiden';
}

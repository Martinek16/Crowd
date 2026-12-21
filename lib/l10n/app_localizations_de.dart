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
  String get actionCopy => 'Kopieren';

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
  String get startupUpdateTitle => 'Update erforderlich';

  @override
  String get startupUpdateBody =>
      'Bitte aktualisiere Crowd auf die neueste Version, um fortzufahren.';

  @override
  String get startupUpdateAction => 'Ich habe aktualisiert, weiter';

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
  String get groupLetOthersJoinSub =>
      'Andere Handys können dieser Show beitreten';

  @override
  String groupPhonesJoined(int count) {
    return '$count dabei';
  }

  @override
  String get groupOnlyYourPhone => 'Nur dein Handy';

  @override
  String get paletteCustom => 'Eigene';

  @override
  String get settingsEditShow => 'Show bearbeiten';

  @override
  String get settingsShowIcon => 'Symbol';

  @override
  String get settingsShowIconHint => 'Tippe auf das Symbol für ein neues';

  @override
  String get groupVisibleNearbyLabel => 'Für Personen in der Nähe sichtbar';

  @override
  String get groupVisibleNearbySub => 'Jeder in der Nähe kann beitreten';

  @override
  String get groupQrOnlySub => 'Nur per QR-Code';

  @override
  String get groupStatusStarting => 'Wird gestartet…';

  @override
  String get groupStatusLiveWifi => 'Live · Im Wi-Fi';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'Live · Im Wi-Fi: $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'Live · Direkt-Wi-Fi';

  @override
  String get groupStatusLiveNoNetwork => 'Live · Kein Netzwerk';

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
  String get visHoldToExit => 'Halten zum Beenden';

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
  String get visRaffleWinner => 'Gewinner';

  @override
  String get visIsWinner => 'ist der Gewinner!';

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
  String get audioLockHintWeak =>
      'Geh näher zum Lautsprecher oder mach die Musik lauter.';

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
  String get settingsBetaNote =>
      'Ton wird nie aufgenommen. Die Daten werden unter einer zufälligen ID gespeichert, nicht unter deinem Namen. Du kannst das jederzeit ausschalten.';

  @override
  String get settingsSectionShow => 'Lichtshow';

  @override
  String get settingsSectionGeneral => 'Allgemein';

  @override
  String get settingsDeleteBody =>
      'Löscht dauerhaft anonyme Sitzungs- und Absturzberichte dieses Geräts und beendet das Teilen.';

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
      'Crowd stellt sich selbst auf dein Handy ein. Hier siehst du, wie gut das Licht zur Musik gepasst hat, und kannst es korrigieren, falls es nachhängt.';

  @override
  String get audioStatusNone => 'Noch nicht';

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
    return 'Nach $count Shows';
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
  String get groupInvertLabel => 'Hälfte umgekehrt';

  @override
  String get groupInvertOffSub => 'Alle Handys leuchten gleich';

  @override
  String get groupInvertOnSub =>
      'Die Hälfte der Handys leuchtet in der anderen Farbe';

  @override
  String get groupGuestEffectsOffSub => 'Gäste zeigen deinen Effekt';

  @override
  String get showBrightnessMusicSub => 'Heller, wenn die Musik lauter wird';

  @override
  String get showBrightnessSteadySub => 'Eine gleichbleibende Helligkeit';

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
      'Handys im selben Netzwerk wie dieses finden die Show von selbst. Manche Gästenetzwerke blockieren das.';

  @override
  String get netGoodBody =>
      'Kein Netzwerk nötig: Handys sprechen direkt mit diesem. Die ersten paar sind am schnellsten. Nur Android-Handys in der Nähe.';

  @override
  String get netPoorBody =>
      'Kein Netzwerk nötig: Handys sprechen direkt mit diesem, aber langsam. Nur wenige Android-Handys in der Nähe.';

  @override
  String get netOfflineBody2 =>
      'Andere Handys finden dieses noch nicht. Die Show läuft auf diesem Handy trotzdem.';

  @override
  String get netImproveTitle => 'So wird es besser';

  @override
  String get netTipsExcellent => 'Gäste nutzen dasselbe Netzwerk wie du.';

  @override
  String get netTipsLink =>
      'Für mehr Gäste alle Handys in ein Netzwerk: zu Hause, vor Ort oder der Hotspot eines Handys.\nHandys nah an deinem halten.\nCrowd „Geräte in der Nähe“ erlauben.';

  @override
  String get netTipsOffline =>
      'Alle Handys in ein Netzwerk: zu Hause, vor Ort oder der Hotspot eines Handys.';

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
  String get enterCodeTitle => 'Code eingeben';

  @override
  String get enterCodeHint => '6-stelliger Code';

  @override
  String get enterCodeInvalid =>
      'Gib einen gültigen 6-stelligen Code ein (A–Z, 2–9).';

  @override
  String get enterCodeJoinCta => 'Beitreten';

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
  String get settingsFlashDisabled =>
      'Taschenlampe ist in den Einstellungen deaktiviert';

  @override
  String get settingsFlashEnable => 'Einschalten';

  @override
  String get settingsFlashNoHardware => 'Dieses Gerät hat keine Taschenlampe';

  @override
  String get errorSurfaceTitle => 'Etwas hat gestoppt';

  @override
  String get errorSurfaceBody =>
      'Geh zurück oder öffne Crowd neu, um fortzufahren.';

  @override
  String get settingsBrightnessLabel => 'Helligkeit';

  @override
  String get inviteCodePrefix => 'Code';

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
  String get dndPromptBodyIos =>
      'Damit nichts über die Lichter springt: vor der Show von oben rechts nach unten wischen und auf den Mond (Nicht stören) tippen.';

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
  String get homeEventName => 'Name des Events';

  @override
  String get homeEventYours => 'Dein Event hier';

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

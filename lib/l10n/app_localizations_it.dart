// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class AppLocalizationsIt extends AppLocalizations {
  AppLocalizationsIt([String locale = 'it']) : super(locale);

  @override
  String get homeTaglinePrefix => 'Trasforma il tuo telefono in uno ';

  @override
  String get homeTaglineHighlight => 'spettacolo di luci';

  @override
  String get homeWorksOffline => 'FUNZIONA OFFLINE';

  @override
  String get homeNoLogin => 'SENZA ACCESSO';

  @override
  String get settingsAndPrivacy => 'Opzioni';

  @override
  String get joinGroupTitle => 'Unisciti al gruppo';

  @override
  String get joinGroupSubtitle => 'Unisciti allo show di un amico';

  @override
  String get homeStartTitle => 'Avvia lo show';

  @override
  String get homeStartSubtitle => 'Trasforma la musica in colore';

  @override
  String get usernameChooseTitle => 'Scegli un nome utente';

  @override
  String get usernameChooseSubtitle =>
      'Usa lo stesso nome utente su qualsiasi dispositivo per accedere ai tuoi eventi.';

  @override
  String get usernameErrMin => 'Minimo 3 caratteri';

  @override
  String get usernameErrMax => 'Massimo 20 caratteri';

  @override
  String get usernameErrChars => 'Solo lettere, numeri e _';

  @override
  String get usernameErrNotFound =>
      'Nome utente non trovato. Contatta l\'assistenza per ottenere l\'accesso.';

  @override
  String get actionContinue => 'Continua';

  @override
  String get betaTitle => 'Partecipa al programma beta';

  @override
  String get betaInfoDevice =>
      'Modello del dispositivo e versione del sistema operativo';

  @override
  String get betaInfoNetwork => 'Tipo di rete (Wi-Fi / NAN / BLE)';

  @override
  String get betaInfoPerformance =>
      'Prestazioni dell\'app e qualità della sincronizzazione';

  @override
  String get betaInfoNoPersonal =>
      'Nessun contatto, identificatore personale o cronologia d\'uso';

  @override
  String get betaJoin => 'Partecipa alla beta';

  @override
  String get betaSkip => 'Più tardi';

  @override
  String get actionCancel => 'Annulla';

  @override
  String get actionApply => 'Applica';

  @override
  String get actionDone => 'Fatto';

  @override
  String get actionExit => 'Esci';

  @override
  String get actionGotIt => 'Capito';

  @override
  String get actionTryAgain => 'Riprova';

  @override
  String get actionStartShow => 'Avvia spettacolo di luci';

  @override
  String get actionReconnect => 'Riconnetti';

  @override
  String get actionConnect => 'Connetti';

  @override
  String get actionSkip => 'Salta';

  @override
  String get actionSend => 'Invia';

  @override
  String get actionGoBack => 'Torna indietro';

  @override
  String get actionDismiss => 'Chiudi';

  @override
  String get actionCopy => 'Copia';

  @override
  String get micAccessNeeded => 'Serve l\'accesso al microfono';

  @override
  String get micAllow => 'Consenti microfono';

  @override
  String get orgMyEvents => 'I miei eventi';

  @override
  String get orgNew => 'Nuovo';

  @override
  String get orgNoEventsTitle => 'Ancora nessun evento';

  @override
  String get orgNoEventsBody =>
      'Crea il tuo primo evento e prendi il controllo del tuo spettacolo di luci.';

  @override
  String get orgCreateEvent => 'Crea evento';

  @override
  String get orgNewEvent => 'Nuovo evento';

  @override
  String get orgRenameEvent => 'Rinomina evento';

  @override
  String get orgEnterEventName => 'Inserisci un nome per l\'evento';

  @override
  String get orgEditEvent => 'Modifica evento';

  @override
  String get orgEditEventDesc => 'Cambia nome o icona';

  @override
  String get orgDeleteEvent => 'Elimina evento';

  @override
  String get orgDeleteEventDesc =>
      'Rimuove definitivamente l\'evento e tutti i suoi dati';

  @override
  String orgDeleteConfirm(String name) {
    return 'Eliminare «$name»?';
  }

  @override
  String get orgDelete => 'Elimina';

  @override
  String get orgSave => 'Salva';

  @override
  String get orgLoadFailed => 'Impossibile caricare gli eventi.';

  @override
  String get orgCreateFailed =>
      'Impossibile creare l\'evento. Controlla la connessione a internet.';

  @override
  String get orgSaveFailed =>
      'Impossibile salvare le modifiche. Controlla la connessione.';

  @override
  String get orgDeleteFailed => 'Impossibile eliminare l\'evento.';

  @override
  String get orgNeverOpened => 'Mai aperto';

  @override
  String get orgToday => 'Oggi';

  @override
  String get orgYesterday => 'Ieri';

  @override
  String orgDaysAgo(int n) {
    return '$n g fa';
  }

  @override
  String orgWeeksAgo(int n) {
    return '$n sett fa';
  }

  @override
  String orgMonthsAgo(int n) {
    return '$n mesi fa';
  }

  @override
  String get commonLive => 'LIVE';

  @override
  String get commonDemo => 'DEMO';

  @override
  String get startupUpdateTitle => 'Aggiornamento richiesto';

  @override
  String get startupUpdateBody =>
      'Aggiorna Crowd all\'ultima versione per continuare.';

  @override
  String get startupUpdateAction => 'Ho aggiornato, continua';

  @override
  String get introMicNote =>
      'Crowd usa il microfono solo per sentire il ritmo. Il suono non viene mai registrato né inviato.';

  @override
  String get introFlashNotice =>
      'Luci intense e lampeggianti — fai attenzione se sei sensibile alla luce.';

  @override
  String get privacyResetTitle => 'Reimpostare l\'apprendimento audio?';

  @override
  String get privacyResetDone =>
      'Apprendimento audio reimpostato ai valori predefiniti.';

  @override
  String get audioLearningTitle => 'Adattato a questo telefono';

  @override
  String get audioLearningWhatTitle => 'Cos\'è';

  @override
  String get audioLearningWhatBody =>
      'Il microfono di ogni telefono sente la musica in modo un po\' diverso. Crowd impara come risponde il tuo e adatta di conseguenza il suo rilevamento del ritmo — così lo show risulta più preciso proprio sul tuo dispositivo.';

  @override
  String get audioLearningHowTitle => 'Come funziona';

  @override
  String get audioLearningHowBody =>
      'Dopo ogni show, Crowd valuta quanto bene le luci hanno seguito la musica e regola con delicatezza le proprie impostazioni audio. Tutto avviene interamente sul tuo telefono — nessun audio viene registrato o conservato, e nulla viene mai caricato.';

  @override
  String get audioLearningWhenTitle => 'Quando reimpostare';

  @override
  String get audioLearningWhenBody =>
      'Se le luci dovessero mai sembrare fuori ritmo — ad esempio dopo aver usato l\'app in una stanza molto diversa o con un nuovo impianto audio — reimposta la taratura per cancellare ciò che è stato appreso e ripartire da zero.';

  @override
  String get audioLearningResetWarn =>
      'Questo cancella in modo permanente la taratura appresa su questo telefono. I tuoi prossimi show impareranno di nuovo da zero.';

  @override
  String get audioLearningResetCta => 'Azzera dati audio';

  @override
  String get audioLearningResetConfirm => 'Sì, reimposta taratura';

  @override
  String get audioLearningCancel => 'Annulla';

  @override
  String get latencyCalTitle => 'Ritardo altoparlante';

  @override
  String get latencyCalCta => 'Misura';

  @override
  String get latencyCalRunning =>
      'In ascolto… resta in silenzio per qualche secondo.';

  @override
  String get latencyCalNoisy => 'Troppo rumore di fondo — non salvata.';

  @override
  String get latencyCalFailed => 'Misura non riuscita — riprova.';

  @override
  String get settingsVersionDate => 'Giugno 2026';

  @override
  String get settingsSetup => 'Il tuo show';

  @override
  String get settingsColorPalette => 'Palette di colori';

  @override
  String get settingsFlashNote => 'Usa la torcia, senza colori';

  @override
  String get settingsEffectStyle => 'Stile dell\'effetto';

  @override
  String get settingsStarting => 'Avvio in corso…';

  @override
  String get settingsOnline => 'Dal vivo';

  @override
  String get settingsInviteGuests => 'Invita ospiti';

  @override
  String get settingsGroupMode => 'Ospiti';

  @override
  String get settingsHostGroup => 'Fai entrare gli altri';

  @override
  String get settingsJoinCode => 'Codice di accesso';

  @override
  String get groupVisibleNearby => 'Visibile nei dintorni';

  @override
  String get groupQrOnly => 'Solo QR';

  @override
  String get groupSharingOff => 'Disattivo';

  @override
  String get groupLetOthersJoinSub =>
      'Altri telefoni possono unirsi a questo show';

  @override
  String groupPhonesJoined(int count) {
    return '$count collegati';
  }

  @override
  String get groupOnlyYourPhone => 'Solo il tuo telefono';

  @override
  String get paletteCustom => 'Personalizzata';

  @override
  String get settingsEditShow => 'Modifica show';

  @override
  String get settingsShowIcon => 'Icona';

  @override
  String get settingsShowIconHint => 'Tocca l\'icona per cambiarla';

  @override
  String get groupVisibleNearbyLabel => 'Visibile alle persone nelle vicinanze';

  @override
  String get groupVisibleNearbySub => 'Chiunque nelle vicinanze può unirsi';

  @override
  String get groupQrOnlySub => 'Solo tramite codice QR';

  @override
  String get groupStatusStarting => 'Avvio…';

  @override
  String get groupStatusLiveWifi => 'Live · Su Wi-Fi';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'Live · Su Wi-Fi: $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'Live · Wi-Fi diretto';

  @override
  String get groupStatusLiveNoNetwork => 'Live · Nessuna rete';

  @override
  String get groupPrivateShort => 'Privato';

  @override
  String get groupPrivateHiddenDesc =>
      'Nascosto nelle vicinanze · si entra solo con QR';

  @override
  String groupJoinedOf(int joined, int max) {
    return '$joined/$max collegati';
  }

  @override
  String groupUpToOnWifi(int count) {
    return 'Fino a $count in Wi-Fi';
  }

  @override
  String get groupCodeCopied => 'Codice copiato';

  @override
  String get actionShare => 'Condividi';

  @override
  String get settingsConfigureNameGuest =>
      'Configura nome e impostazioni ospiti';

  @override
  String get settingsCustomColors => 'Palette personalizzata';

  @override
  String get settingsColor1 => 'Colore 1';

  @override
  String get settingsColor2 => 'Colore 2';

  @override
  String get settingsSwapColors => 'Scambia colori';

  @override
  String get settingsColorsMustDiffer =>
      'Scegli due colori chiaramente diversi';

  @override
  String get settingsLightness => 'Luminosità';

  @override
  String get settingsAutoContrast => 'Contrasto auto';

  @override
  String get settingsCvdWarning => 'Contrasto basso per daltonismo';

  @override
  String get settingsCvdFix => 'Adatta';

  @override
  String get effectBasic => 'Base';

  @override
  String get effectPulse => 'Pulsazione';

  @override
  String get effectFlow => 'Flusso';

  @override
  String get effectFlash => 'Flash';

  @override
  String get shareBody => 'Unisciti al mio spettacolo di luci Crowd!';

  @override
  String get shareSubject => 'Spettacolo di luci Crowd';

  @override
  String get netWifi => 'Wi-Fi';

  @override
  String get netWifiBody =>
      'Ogni telefono si sincronizza tramite il tuo Wi-Fi, così tutto lo spettacolo di luci resta perfettamente a tempo. Gli ospiti possono unirsi da qualsiasi punto della stessa rete, senza internet.';

  @override
  String get netNanTitle => 'Senza router — sincronizzazione diretta';

  @override
  String get netNanBody =>
      'Nessun router Wi-Fi necessario: i telefoni si collegano direttamente tra loro. Funziona ovunque, ma portata e numero di ospiti sono più limitati.';

  @override
  String get netOfflineTitle => 'Nessuna rete';

  @override
  String get netOfflineBody =>
      'Nessuna rete trovata, quindi gli altri telefoni non vedono ancora questo. Puoi comunque avviare uno spettacolo di luci in solitaria su questo dispositivo.';

  @override
  String get netHowLabel => 'Come funziona';

  @override
  String get netImproveLabel => 'Connetti di più';

  @override
  String get netNanImprove =>
      'Metti tutti i telefoni sulla stessa rete Wi-Fi — anche una senza internet — per coprire tutta la sala e accogliere più ospiti.';

  @override
  String get netOfflineImprove =>
      'Attiva il Wi-Fi e unisciti a una rete così i telefoni si trovano. Su Android puoi anche ospitare i telefoni vicini con il Wi-Fi spento.';

  @override
  String get capUpTo20 => 'Fino a 20 ospiti';

  @override
  String get capUpTo8 => 'Fino a 8 ospiti';

  @override
  String capUpToGuests(int count) {
    return 'Fino a $count ospiti';
  }

  @override
  String get capSoloOnly => 'Solo da solo';

  @override
  String get groupCapacity => 'Capacità';

  @override
  String get netConnectingBest => 'Connessione alla rete migliore…';

  @override
  String get netWifiConnected => 'Wi-Fi connesso';

  @override
  String get netNoRouterP2p => 'Senza router — sincronizzazione diretta';

  @override
  String get netNoNetworkDetected => 'Nessuna rete rilevata';

  @override
  String get groupMaxGuests => 'Numero massimo di ospiti';

  @override
  String groupConnected(int count) {
    return '$count connessi';
  }

  @override
  String get groupLimitJoin => 'Limita quanti possono unirsi';

  @override
  String get groupSecurity => 'Sicurezza';

  @override
  String get groupPrivateEvent => 'Show privato';

  @override
  String get groupPrivateDescOn =>
      'Accesso solo tramite codice QR o inserimento manuale del codice';

  @override
  String get groupPrivateDescOff =>
      'Visibile a tutti nelle vicinanze senza codice';

  @override
  String get groupLockPin => 'Blocca con PIN';

  @override
  String get groupLockPinDescOn =>
      'Gli ospiti hanno bisogno di un PIN a 4 cifre';

  @override
  String get groupLockPinDescOff => 'Chiunque abbia il codice può unirsi';

  @override
  String get groupEnterPinError => 'Inserisci un PIN a 4 cifre';

  @override
  String get groupSetup => 'Configurazione gruppo';

  @override
  String get groupEventName => 'Nome dello show';

  @override
  String get groupInvite => 'Invita';

  @override
  String get groupShowQr => 'Mostra codice QR';

  @override
  String get groupShowQrDesc =>
      'Tocca per aprire — scansiona per unirti subito';

  @override
  String get groupInviteFriends => 'Invita amici';

  @override
  String get groupInviteFriendsDesc =>
      'Scansiona per unirti · tocca per condividere';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Connessione a \"$ssid\" — tocca Unisciti nella richiesta di sistema';
  }

  @override
  String get groupModeJoinTitle => 'Unisciti al gruppo';

  @override
  String get groupModeSearchHint => 'Inserisci il nome o il codice del gruppo';

  @override
  String get groupModeNoWifiSearching =>
      'Nessun Wi-Fi — ricerca diretta dei dispositivi vicini';

  @override
  String get groupModeLiveEvents => 'Eventi dal vivo';

  @override
  String get groupModeNoMatching => 'Nessun gruppo corrispondente';

  @override
  String get groupModeNoGroups => 'Nessun gruppo trovato';

  @override
  String get groupModeTryDifferent =>
      'Prova un nome diverso o inserisci un codice';

  @override
  String get groupModePullRefresh =>
      'Trascina verso il basso per aggiornare o inserisci un codice sopra';

  @override
  String get groupModeHideSearch => 'Nascondi ricerca';

  @override
  String get groupModeSearchScan => 'Cerca o scansiona codice';

  @override
  String get qrScanTitle => 'Scansiona codice QR';

  @override
  String get qrScanHint => 'Punta verso un codice QR di gruppo';

  @override
  String get qrScanChecking => 'Verifica in corso…';

  @override
  String get qrScanNotFound =>
      'Questo gruppo non è attivo — controlla il codice o riprova';

  @override
  String get qrScanTryAnyway => 'Prova comunque';

  @override
  String get invalidQrTitle => 'Codice QR non valido';

  @override
  String get invalidQrBody =>
      'Questo codice non appartiene a un evento Crowd.\nScansiona il codice QR fornito all\'evento.';

  @override
  String get groupCardRecent => 'RECENTI';

  @override
  String get groupCardPrivate => 'PRIVATO';

  @override
  String get eventNoNetworkBody =>
      'Nessuna rete — connettiti allo stesso Wi-Fi dell\'host, oppure tieni i telefoni vicini per la modalità offline';

  @override
  String get eventErrWrongPin => 'PIN errato — riprova';

  @override
  String get eventErrNotFound => 'Gruppo non trovato — controlla il codice';

  @override
  String get eventErrFull => 'Questo gruppo è pieno';

  @override
  String get eventErrLateJoin =>
      'Spettacolo già iniziato — l\'accesso in ritardo è disabilitato';

  @override
  String get eventErrQrOnly =>
      'Codice QR richiesto — scansiona il codice presso il locale';

  @override
  String get eventErrRejected =>
      'Impossibile unirsi — tocca Connetti per riprovare';

  @override
  String get eventHostNotRespondingNearby =>
      'L\'host non risponde — avvicinati al dispositivo dell\'host';

  @override
  String get eventHostNotRespondingWifi =>
      'L\'host non risponde — assicurati che entrambi i telefoni siano sullo stesso Wi-Fi, oppure tienili vicini per la modalità offline';

  @override
  String get eventFlashWarning =>
      'Questo spettacolo può includere luci lampeggianti. Non adatto a chi soffre di epilessia fotosensibile.';

  @override
  String get eventJoiningByCode => 'Accesso tramite codice';

  @override
  String get eventPinRequired => 'PIN richiesto';

  @override
  String get eventEnterPin => 'Inserisci il PIN a 4 cifre';

  @override
  String get eventOrganizedBadge => 'EVENTO ORGANIZZATO';

  @override
  String eventMembersListening(String count) {
    return '$count in ascolto';
  }

  @override
  String get eventDetailConnection => 'Connessione';

  @override
  String get eventDetailGuests => 'Ospiti';

  @override
  String get eventDetailAccess => 'Accesso';

  @override
  String get eventConnManualCode => 'Codice manuale';

  @override
  String get eventConnUnknown => 'Sconosciuto';

  @override
  String get eventConnNearbyShort => 'Nelle vicinanze';

  @override
  String get eventConnLimitedShort => 'Limitato';

  @override
  String get eventConnTypeOnJoin =>
      'Tipo di connessione determinato all\'accesso';

  @override
  String get eventConnTriesWifi =>
      'L\'app prova prima il Wi-Fi, poi i dispositivi vicini';

  @override
  String get eventConnUseJoinScreen =>
      'Usa la schermata Unisciti per scoprire automaticamente la stanza e ottenere una connessione più fluida';

  @override
  String get eventConnNearby => 'Vicini (Wi-Fi Aware)';

  @override
  String get eventConnLimitedCapacity => 'Capacità limitata';

  @override
  String get eventConnDirectDevice =>
      'Diretto da dispositivo a dispositivo · nessun router necessario';

  @override
  String get eventConnRange30 => 'Portata fino a ~30 m · come il Wi-Fi';

  @override
  String get eventConnBestGroups30 =>
      'Ideale per gruppi fino a ~30 dispositivi';

  @override
  String get eventConnJoinSameWifi =>
      'Unisciti alla stessa rete Wi-Fi per un massimo di ~100 ospiti';

  @override
  String get eventConnKeepForeground =>
      'Mantieni l\'app in primo piano durante lo spettacolo';

  @override
  String get eventConnWifiNetwork => 'Rete Wi-Fi';

  @override
  String get eventConnOptimal => 'Ottimale';

  @override
  String get eventConnSameLocalNet => 'Stessa rete locale dell\'host';

  @override
  String get eventConnSupports100 => 'Supporta fino a ~100 ospiti';

  @override
  String get eventConnBestSync =>
      'Migliore qualità di sincronizzazione e portata';

  @override
  String get eventConnCurrent => 'Attuale';

  @override
  String get eventConnBestType =>
      'Sei sul miglior tipo di connessione. Mantieni l\'app in primo piano durante lo spettacolo.';

  @override
  String get eventConnHowToImprove => 'Come migliorare';

  @override
  String get visSessionAutoClose =>
      'La sessione si chiuderà automaticamente tra 5 minuti (limite di 4 h).';

  @override
  String get visHostNotFound => 'Host non trovato';

  @override
  String get visHostDisconnected => 'Host disconnesso';

  @override
  String get visSwipeToChange => 'Scorri per cambiare';

  @override
  String get visTapToExit => 'Tocca 3× per uscire';

  @override
  String get visHoldToExit => 'Tieni premuto per uscire';

  @override
  String get visBeatSyncQuestion =>
      'Quanto è stata buona la sincronizzazione del ritmo?';

  @override
  String get visBeatSyncHelp => 'Ci aiuta a migliorare il rilevamento dei BPM';

  @override
  String get visFeedbackHint => 'Altro? (facoltativo)';

  @override
  String get visPaused => 'In pausa';

  @override
  String get visUntilShowStarts => 'all\'inizio dello spettacolo';

  @override
  String get visHostAdjusting => 'L\'host sta regolando le impostazioni';

  @override
  String get visShowEnded => 'Spettacolo terminato';

  @override
  String get visStartingSoon => 'Inizia a breve';

  @override
  String get visHostMayHaveLeft =>
      'L\'host potrebbe aver lasciato la sessione.';

  @override
  String get visHostOffline => 'È offline o fuori portata.';

  @override
  String get visNoAudio => 'Nessun audio rilevato';

  @override
  String get visNoAudioBlocked =>
      'Il microfono è bloccato. Attivalo nelle Impostazioni.';

  @override
  String get visNoAudioPermission => 'Serve l\'autorizzazione al microfono.';

  @override
  String get visNoAudioMicBusy => 'Un’altra app sta usando il microfono.';

  @override
  String get visNoAudioPlayMusic =>
      'Metti musica vicino o avvicinati all\'altoparlante.';

  @override
  String get visNoAudioTapHide => 'Tocca per nasconderlo durante questo show';

  @override
  String get visNoAudioTapRetry => 'Tocca per riprovare';

  @override
  String get visNoAudioTapAllow => 'Tocca per consentire il microfono';

  @override
  String get visNoAudioTapSettings => 'Tocca per aprire le Impostazioni';

  @override
  String get visRaffleWinner => 'Vincitore';

  @override
  String get visIsWinner => 'è il vincitore!';

  @override
  String get betaConfirmEnableTitle => 'Aiutare a migliorare Crowd?';

  @override
  String get betaConfirmDisableTitle => 'Smettere di condividere?';

  @override
  String get betaConfirmDisableBody =>
      'Il tuo telefono non invierà più nulla. Va benissimo — puoi riattivarlo quando vuoi.';

  @override
  String get betaConfirmEnableCta => 'Sì, aiuta';

  @override
  String get betaConfirmDisableCta => 'Disattiva';

  @override
  String get betaPointHelp =>
      'Stai provando una versione iniziale — e aiuti a darle forma';

  @override
  String get betaPointData => 'L\'uso migliora il rilevamento del ritmo';

  @override
  String get betaPointPrivate => 'Mai il tuo audio, nome o posizione';

  @override
  String get netWifiImprove =>
      'Tieni tutti i telefoni sulla stessa rete Wi-Fi e vicino al router: così il maggior numero di ospiti resta perfettamente sincronizzato.';

  @override
  String get netKeepStrongLabel => 'Mantienilo forte';

  @override
  String get introHostTitle => 'Sei l\'host';

  @override
  String get introGuestTitle => 'Sei dentro';

  @override
  String get introSwipeEffect =>
      'Scorri a sinistra o destra per cambiare effetto';

  @override
  String get introTapExit => 'Tocca lo schermo 3 volte per uscire';

  @override
  String get introTapToStart => 'Tocca ovunque per iniziare';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

  @override
  String get buildUnidentifiedBanner =>
      'Build not identified — telemetry is OFF';

  @override
  String get audioAdvanced => 'Altri dettagli';

  @override
  String audioFactAccuracyMs(int ms) {
    return '±$ms ms';
  }

  @override
  String audioFactTweaksN(int count) {
    return '$count impostazioni regolate';
  }

  @override
  String get audioFactLock => 'Luci a tempo';

  @override
  String get audioLockGood => 'Ottimo';

  @override
  String get audioLockFair => 'OK';

  @override
  String get audioLockWeak => 'Instabile';

  @override
  String get audioFactsDetail => 'Dettagli della misura';

  @override
  String get audioDetailTones => 'Toni di prova sentiti';

  @override
  String get audioDetailRoom => 'Stanza durante la misura';

  @override
  String get audioDetailReported => 'Il telefono dichiarava';

  @override
  String get audioDetailMeasured => 'Misurato davvero';

  @override
  String get audioLockNone => 'Nessuno show';

  @override
  String get audioLockHintNone => 'Mostra com\'è andato l\'ultimo show.';

  @override
  String get audioLockHintWeak => 'Avvicinati alla cassa o alza il volume.';

  @override
  String get audioTimingDone => 'Corretto';

  @override
  String get audioTimingHintNone =>
      'Tocca Misura se le luci sembrano in ritardo.';

  @override
  String get audioTimingHintDone =>
      'Le luci sono anticipate per cadere sul battito.';

  @override
  String get audioLearningHint => 'Crowd si regola un po\' dopo ogni show.';

  @override
  String get audioDetailCorrection => 'Correzione ritardo';

  @override
  String get audioDetailScore => 'Punteggio ritmo, ultimo show';

  @override
  String get audioDetailQuiet => 'abbastanza silenzioso';

  @override
  String get audioDetailLoud => 'troppo rumore';

  @override
  String get audioWhatMeasure =>
      '«Misura» riproduce alcuni toni di prova e misura quando il microfono li sente. Quel ritardo viene sottratto, così le luci cadono sul beat.';

  @override
  String get audioWhatReset =>
      '«Azzera» cancella ciò che questo telefono ha imparato ascoltando la musica. Usalo solo se le luci sono peggiorate.';

  @override
  String get latencyCalOk => 'Misura riuscita.';

  @override
  String get latencyCalFailHeadset =>
      'Scollega le cuffie — serve l’altoparlante del telefono.';

  @override
  String get latencyCalFailMusic => 'Ferma la musica su questo telefono.';

  @override
  String get latencyCalFailVolume => 'Alza il volume multimediale.';

  @override
  String get latencyCalFailNoise =>
      'Qui c’è troppo rumore — misura in silenzio.';

  @override
  String get latencyCalFailNoSignal =>
      'Il microfono non ha sentito l’altoparlante — silenziato o coperto?';

  @override
  String get latencyCalFailMic => 'Un’altra app sta usando il microfono.';

  @override
  String get latencyCalFailShow => 'Ferma prima lo spettacolo di luci.';

  @override
  String get feedbackSend => 'Invia';

  @override
  String get feedbackHint => 'Cosa è successo? Più dettagli, meglio è.';

  @override
  String get feedbackContactHint => 'Email (facoltativa, se vuoi una risposta)';

  @override
  String get homeHeadline => 'Un battito.\nTutte le luci.';

  @override
  String get homeNearbyFind => 'Trova show vicini';

  @override
  String get homeNearbyFindMeta => 'Tocca per cercare';

  @override
  String get homeNearbyNone => 'Nessuno show vicino';

  @override
  String get homeNearbyNoneMeta => 'Tocca per cercare di nuovo';

  @override
  String get homeNearbySearching => 'Ricerca…';

  @override
  String get homeNearbyJoin => 'Tocca per unirti';

  @override
  String get homeNearbyMany => 'Show vicini';

  @override
  String get homeNearbyChoose => 'Tocca per scegliere';

  @override
  String get homeNearbyOffline => 'Nessuna rete';

  @override
  String get homeNearbyOfflineMeta => 'Attiva il Wi-Fi per trovare show';

  @override
  String get nearbySheetTitle => 'Show vicini';

  @override
  String get homeTileFeedback => 'Feedback';

  @override
  String get homeTileAudio => 'Audio';

  @override
  String get homeTilePrivacy => 'Privacy';

  @override
  String get homeTileSettings => 'Impostazioni';

  @override
  String get homeTileFollow => 'Seguici';

  @override
  String get settingsDarkMode => 'Modalità scura';

  @override
  String get settingsDeleteData => 'Elimina i miei dati';

  @override
  String get settingsBetaTitle => 'Aiutaci a migliorare Crowd';

  @override
  String get settingsBetaBody =>
      'Dopo ogni show il tuo telefono ci invia un breve rapporto anonimo su come hanno funzionato le luci.';

  @override
  String get settingsBetaNote =>
      'L\'audio non viene mai registrato. I dati sono salvati con un ID casuale, non con il tuo nome. Puoi disattivare tutto in qualsiasi momento.';

  @override
  String get settingsSectionShow => 'Show di luci';

  @override
  String get settingsSectionGeneral => 'Generali';

  @override
  String get settingsDeleteBody =>
      'Elimina definitivamente i log anonimi di sessione e crash collegati a questo telefono e disattiva la condivisione.';

  @override
  String get settingsDeleteConfirmCta => 'Elimina definitivamente';

  @override
  String get settingsDeleteSuccess => 'I tuoi dati sono stati eliminati.';

  @override
  String get settingsDeleteFailed =>
      'Impossibile eliminare ora. Controlla la connessione e riprova.';

  @override
  String get homeTileWebsite => 'Sito web';

  @override
  String get settingsLanguage => 'Lingua';

  @override
  String get settingsPermissions => 'Autorizzazioni';

  @override
  String get settingsTerms => 'Termini d\'uso';

  @override
  String get settingsLicenses => 'Licenze';

  @override
  String get settingsAbout => 'Informazioni';

  @override
  String get aboutTagline =>
      'Rende ogni telefono parte dello spettacolo di luci.';

  @override
  String get aboutPrivacy => 'Informativa sulla privacy';

  @override
  String get aboutLicences => 'Licenze open source';

  @override
  String get aboutContact => 'Contatti';

  @override
  String get aboutEmail => 'E-mail';

  @override
  String get aboutEmailCopied => 'Indirizzo email copiato';

  @override
  String get settingsMusicBrightness => 'La luminosità segue la musica';

  @override
  String get settingsTorch => 'Consenti la torcia';

  @override
  String get settingsLanguagePhone => 'Lingua del telefono';

  @override
  String get homeTileImprove => 'Migliora';

  @override
  String get audioLearningLastToday => 'oggi';

  @override
  String get audioLearningLastYesterday => '1 g fa';

  @override
  String get latencyCalGood =>
      'Buona misurazione. Salvala per un timing più preciso.';

  @override
  String get feedbackSent => 'Inviato';

  @override
  String get feedbackErrorNetwork =>
      'Invio non riuscito — controlla la connessione e riprova.';

  @override
  String get feedbackErrorDetail => 'Aggiungi qualche dettaglio in più.';

  @override
  String get betaPointFix => 'I report dei crash velocizzano i fix';

  @override
  String get betaPointOff => 'Disattivalo quando vuoi';

  @override
  String get reportIntro => 'Dicci cosa è successo o cosa migliorare.';

  @override
  String get reportSentBody => 'Il tuo feedback è in viaggio. Grazie!';

  @override
  String get reportDone => 'Fatto';

  @override
  String get audioIntro =>
      'Crowd si adatta da solo al tuo telefono. Qui vedi quanto bene le luci hanno seguito la musica e puoi correggerle se sembrano in ritardo.';

  @override
  String get audioStatusNone => 'Non ancora';

  @override
  String get audioTimingNone => 'Non misurato';

  @override
  String get latencyCalChecking => 'Preparazione del telefono…';

  @override
  String get latencyCalReady => 'Altoparlante, volume e stanza verificati.';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count telefoni',
      one: '1 telefono',
    );
    return '$_temp0';
  }

  @override
  String audioLearningLastDaysAgo(Object count) {
    return '$count g fa';
  }

  @override
  String audioStatusLearned(int count) {
    return 'Dopo $count show';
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
    return 'Toni sentiti $kept su $played · stanza $db dB, $verdict';
  }

  @override
  String audioDetailDelay(Object measured, Object reported) {
    return 'Il telefono dichiara $reported ms, in realtà $measured ms';
  }

  @override
  String get groupPublicLabel => 'Show pubblico';

  @override
  String get groupPublicOnSub => 'I telefoni vicini lo vedono e possono unirsi';

  @override
  String get groupInvertLabel => 'Metà invertita';

  @override
  String get groupInvertOffSub => 'Tutti i telefoni brillano uguale';

  @override
  String get groupInvertOnSub => 'Metà dei telefoni brilla nell\'altro colore';

  @override
  String get groupGuestEffectsOffSub => 'Gli ospiti mostrano il tuo effetto';

  @override
  String get showBrightnessMusicSub => 'Più luminoso quando la musica sale';

  @override
  String get showBrightnessSteadySub => 'Una luminosità costante';

  @override
  String groupPhonesJoinedOf(int count, int max) {
    return '$count/$max collegati';
  }

  @override
  String get netConnectionTitle => 'Connessione';

  @override
  String get netTierChecking => 'Verifica…';

  @override
  String get netTierExcellent => 'Ottima';

  @override
  String get netTierGood => 'Buona';

  @override
  String get netTierPoor => 'Debole';

  @override
  String get netTierOffline => 'Nessuna connessione';

  @override
  String netTierCapacity(int max) {
    return 'Fino a $max ospiti';
  }

  @override
  String get netExcellentBody =>
      'I telefoni sulla stessa rete di questo trovano lo show da soli. Alcune reti ospiti lo bloccano.';

  @override
  String get netGoodBody =>
      'Nessuna rete necessaria: i telefoni parlano direttamente con questo. I primi sono i più veloci. Solo telefoni Android vicini.';

  @override
  String get netPoorBody =>
      'Nessuna rete necessaria: i telefoni parlano direttamente con questo, ma lentamente. Solo pochi telefoni Android vicini.';

  @override
  String get netOfflineBody2 =>
      'Gli altri telefoni non trovano ancora questo. Lo show funziona comunque su questo telefono.';

  @override
  String get netImproveTitle => 'Come migliorarla';

  @override
  String get netTipsExcellent => 'Gli ospiti usano la tua stessa rete.';

  @override
  String get netTipsLink =>
      'Per più ospiti, metti tutti i telefoni su una rete: a casa, nel locale o l\'hotspot di un telefono.\nTieni i telefoni vicini al tuo.\nConsenti “Dispositivi nelle vicinanze” a Crowd.';

  @override
  String get netTipsOffline =>
      'Metti tutti i telefoni su una rete: a casa, nel locale o l\'hotspot di un telefono.';

  @override
  String get netHeadChecking => 'Verifica connessione…';

  @override
  String get netHeadExcellent => 'Connessione ottima';

  @override
  String get netHeadGood => 'Connessione buona';

  @override
  String get netHeadPoor => 'Connessione debole';

  @override
  String get netHeadOffline => 'Nessuna connessione';

  @override
  String get eventErrNanWifiOff =>
      'Attiva il Wi-Fi per la sincronizzazione diretta (non serve un router).';

  @override
  String get eventErrHotspotUnavailable =>
      'Impossibile creare un hotspot per gli ospiti senza Wi-Fi. Attiva il Wi-Fi (non serve un router) e riprova.';

  @override
  String get enterCodeTitle => 'Inserisci codice';

  @override
  String get enterCodeHint => 'Codice di 6 caratteri';

  @override
  String get enterCodeInvalid =>
      'Inserisci un codice valido di 6 caratteri (A–Z, 2–9).';

  @override
  String get enterCodeJoinCta => 'Unisciti';

  @override
  String get startupUpdateOpenStore => 'Aggiorna ora';

  @override
  String get permissionCameraTitle => 'Accesso alla fotocamera necessario';

  @override
  String get permissionCameraBody =>
      'Crowd ha bisogno della fotocamera per scansionare i codici QR degli eventi. Attivala nelle Impostazioni.';

  @override
  String get permissionNearbyTitle => 'Dispositivi vicini necessari';

  @override
  String get permissionNearbyBody =>
      'Crowd usa i dispositivi vicini e il Bluetooth per trovare e sincronizzare i telefoni intorno a te. Attivali nelle Impostazioni.';

  @override
  String get actionOpenSettings => 'Apri impostazioni';

  @override
  String get settingsFlashDisabled =>
      'La torcia è disattivata nelle impostazioni';

  @override
  String get settingsFlashEnable => 'Attiva';

  @override
  String get settingsFlashNoHardware => 'Nessuna torcia su questo dispositivo';

  @override
  String get errorSurfaceTitle => 'Qualcosa si è fermato';

  @override
  String get errorSurfaceBody =>
      'Torna indietro o riapri Crowd per continuare.';

  @override
  String get settingsBrightnessLabel => 'Luminosità';

  @override
  String get inviteCodePrefix => 'Codice';

  @override
  String get connFixRadioTitle => 'Fatti trovare dagli altri telefoni';

  @override
  String get connFixRadioBody =>
      'Tocca Attiva, poi accendi l\'interruttore nella finestra che si apre. Non serve scegliere altro.';

  @override
  String get connFixRadioAction => 'Attiva';

  @override
  String get actionNotNow => 'Non ora';

  @override
  String get connFixSameTitle => 'I telefoni non si vedono ancora';

  @override
  String get connFixSameBody =>
      'Metti tutti i telefoni sulla stessa rete: a casa, nel locale, oppure attiva l\'hotspot su un telefono e collega gli altri.';

  @override
  String get connFixSameBodyIos =>
      'Un iPhone trova altri telefoni solo tramite una rete condivisa. Apri Impostazioni su ogni telefono e scegli la stessa: a casa, nel locale o l\'hotspot di un telefono.';

  @override
  String get dndPromptTitle => 'Nessuna interruzione durante lo show';

  @override
  String get dndPromptBody =>
      'Crowd può silenziare chiamate e notifiche mentre le luci sono accese e riattivarle dopo. Tocca Consenti, poi attiva Crowd nell\'elenco.';

  @override
  String get dndPromptBodyIos =>
      'Perché nulla compaia sopra le luci, prima dello show scorri in basso dall\'angolo in alto a destra e tocca la luna (Non disturbare).';

  @override
  String get dndPromptAllow => 'Consenti';

  @override
  String get homeNearbyNoPhones => 'Nessun altro telefono visibile';

  @override
  String get homeNearbyHowTo => 'Tocca per sapere cosa fare';

  @override
  String get betaConfirmEnableBody =>
      'Il tuo telefono ci invierà informazioni anonime quando qualcosa non va e quali funzioni usi — così possiamo correggere i problemi e far seguire meglio la musica alle luci. Non sentiamo mai il tuo audio e non sappiamo chi sei.';

  @override
  String get settingsBetaGetBeat => 'Se le luci hanno seguito il ritmo';

  @override
  String get settingsBetaGetCrash => 'Se l\'app si è bloccata o chiusa';

  @override
  String get settingsBetaGetPhone =>
      'Il modello del telefono e la versione del sistema';

  @override
  String get settingsBetaNever => 'Mai il tuo audio, nome o posizione';

  @override
  String get settingsBetaDeleteAsk => 'Vuoi che li cancelliamo? ';

  @override
  String get homeEventName => 'Nome dell’evento';

  @override
  String get homeEventYours => 'Il tuo evento qui';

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

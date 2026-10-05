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
  String get betaBody =>
      'Aiutaci a migliorare Crowd condividendo dati anonimi sul dispositivo e sulle prestazioni. Nessuna informazione personale — solo le statistiche necessarie per migliorare l\'app per tutti.';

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
  String get orgDashStopBeforeReset =>
      'Ferma l\'evento prima di reimpostare il codice di accesso.';

  @override
  String get orgDashResetTitle => 'Reimpostare il codice di accesso?';

  @override
  String get orgDashResetBody =>
      'Questo genera un nuovo codice di 6 caratteri e un QR.\n\nGli ospiti con il vecchio codice o QR non potranno più unirsi.';

  @override
  String get orgDashResetConfirm => 'Reimposta codice';

  @override
  String get orgDashResetFailed =>
      'Reimpostazione del codice non riuscita. Controlla la connessione.';

  @override
  String get orgDashSaveNameFailed =>
      'Salvataggio del nome non riuscito. Controlla la connessione.';

  @override
  String get orgDashMaxPinned => 'Massimo 8 preset fissati. Sblocca prima uno.';

  @override
  String get orgDashPresetRemoved => 'Questo preset verrà rimosso.';

  @override
  String get orgDashStopShowTitle => 'Fermare lo show?';

  @override
  String orgDashStopShowBody(int guests) {
    return 'Lo show di luci sarà messo in pausa per tutti i $guests ospiti connessi. Restano connessi.';
  }

  @override
  String get orgDashStopShowHold => 'Tieni premuto per fermare lo show';

  @override
  String get orgDashKeepRunning => 'Continua';

  @override
  String get orgDashLeaveTitle => 'Uscire dalla dashboard?';

  @override
  String get orgDashLeaveBody => 'Dovrai riavviare l\'evento dall\'inizio.';

  @override
  String get orgDashLeaveHold => 'Tieni premuto per uscire';

  @override
  String get orgDashStay => 'Resta';

  @override
  String get orgDashStopEventTitle => 'Fermare l\'evento?';

  @override
  String orgDashStopEventBodyActive(int guests) {
    return 'Questo disconnetterà subito tutti i $guests ospiti.';
  }

  @override
  String get orgDashStopEventBodyIdle =>
      'Questo terminerà l\'evento e chiuderà la lobby.';

  @override
  String get orgDashStopEventHold => 'Tieni premuto per fermare l\'evento';

  @override
  String get orgDashSettings => 'IMPOSTAZIONI';

  @override
  String get orgDashShowSettings => 'Mostra impostazioni';

  @override
  String get orgDashPhaseOffline => 'Offline';

  @override
  String orgDashOnline(int guests) {
    return 'Online · $guests';
  }

  @override
  String get orgDashTabEvent => 'Evento';

  @override
  String get orgDashTabShow => 'Show';

  @override
  String get orgDashTabFlow => 'Flusso';

  @override
  String get orgDashTabControls => 'Controlli';

  @override
  String get orgDashTabAudience => 'Pubblico';

  @override
  String get orgDashTabAccess => 'Accesso';

  @override
  String get orgDashTabStatus => 'Stato';

  @override
  String get orgDashSettingsTitle => 'Impostazioni';

  @override
  String get orgDashStartingScreen => 'Schermata iniziale';

  @override
  String get orgDashEndingScreen => 'Schermata finale';

  @override
  String get orgDashIntermission => 'Intervallo';

  @override
  String get orgDashStarting => 'Avvio';

  @override
  String get orgDashEndShort => 'Fine';

  @override
  String get orgDashBlackoutActive =>
      'Blackout attivo — tocca per ripristinare';

  @override
  String get orgDashBlackout => 'Blackout';

  @override
  String get orgDashBarPresets => 'Preset';

  @override
  String get orgDashBarInteractions => 'Interazioni';

  @override
  String get orgDashBarBeat => 'Beat';

  @override
  String get orgDashMessageFallback => 'Messaggio';

  @override
  String get orgDashMicRequired => 'Autorizzazione al microfono richiesta';

  @override
  String orgDashWaitingToJoin(int count) {
    return 'In attesa di unirsi ($count)';
  }

  @override
  String get orgDashGuest => 'Ospite';

  @override
  String get orgDashDeny => 'Rifiuta';

  @override
  String get orgDashAllow => 'Consenti';

  @override
  String get orgDashTabEventSub => 'Nome, icona e info generali';

  @override
  String get orgDashTabShowSub => 'Preset di effetti luce salvati';

  @override
  String get orgDashTabFlowSub => 'Tempi e schermate dell\'evento';

  @override
  String get orgDashTabControlsSub =>
      'Modalità show e interazioni del pubblico';

  @override
  String get orgDashTabAudienceSub => 'Permessi degli ospiti e avvisi';

  @override
  String get orgDashTabAccessSub => 'Visibilità e regole di ingresso';

  @override
  String get orgDashTabStatusSub => 'Diagnostica dell\'evento dal vivo';

  @override
  String get orgDashSaveName => 'Salva nome';

  @override
  String get orgDashSectionDescription => 'DESCRIZIONE';

  @override
  String get orgDashDescriptionHint =>
      'Breve slogan mostrato agli ospiti quando si uniscono';

  @override
  String get orgDashSaveDescription => 'Salva descrizione';

  @override
  String get orgDashSectionInfo => 'INFO';

  @override
  String get orgDashCodeCopied => 'Codice copiato negli appunti';

  @override
  String get orgDashJoinCode => 'Codice di accesso';

  @override
  String get orgDashTapToCopy => 'Tocca per copiare';

  @override
  String get orgDashResetJoinCode => 'Reimposta codice di accesso';

  @override
  String get orgDashGeneratesNewCode => 'Genera un nuovo codice e QR';

  @override
  String get orgDashSectionVisibility => 'VISIBILITÀ';

  @override
  String get orgDashPublicEvent => 'Evento pubblico';

  @override
  String get orgDashPublicEventSub =>
      'Visibile nell\'elenco degli eventi pubblici';

  @override
  String get orgDashSectionEntry => 'INGRESSO';

  @override
  String get orgDashLockEvent => 'Blocca evento';

  @override
  String get orgDashLockEventSub => 'Richiedi PIN per unirsi';

  @override
  String get orgDashQrOnly => 'Solo codice QR';

  @override
  String get orgDashQrOnlySub =>
      'Disabilita l\'accesso con codice testuale — richiesta scansione QR';

  @override
  String get orgDashSectionRules => 'REGOLE';

  @override
  String get orgDashAllowRejoin => 'Consenti rientro';

  @override
  String get orgDashAllowRejoinSub =>
      'Gli ospiti possono rientrare dopo essere usciti';

  @override
  String get orgDashAutoKick => 'Espelli inattivi auto.';

  @override
  String orgDashAutoKickSub(int minutes) {
    return 'Rimuovi gli ospiti inattivi da $minutes min';
  }

  @override
  String get orgDashIdleTimeout => 'Timeout inattività';

  @override
  String get orgDashIdleTimeoutSub =>
      'Minuti prima di rimuovere un ospite inattivo';

  @override
  String get orgDashSectionJoining => 'INGRESSO';

  @override
  String get orgDashApproveGuests => 'Approva ospiti';

  @override
  String get orgDashApproveGuestsSub =>
      'Conferma manualmente ogni richiesta prima dell\'ingresso';

  @override
  String get orgDashLateJoin => 'Ingresso tardivo';

  @override
  String get orgDashLateJoinSub =>
      'Consenti agli ospiti di unirsi dopo l\'inizio dello show';

  @override
  String get orgDashSectionPermissions => 'PERMESSI';

  @override
  String get orgDashGuestReactions => 'Reazioni degli ospiti';

  @override
  String get orgDashGuestReactionsSub =>
      'Gli ospiti possono inviare emoji visibili all\'host';

  @override
  String get orgDashGuestEffects => 'Effetti degli ospiti';

  @override
  String get orgDashGuestEffectsSub =>
      'Gli ospiti possono scegliere il proprio effetto luce';

  @override
  String get orgDashSectionCapacity => 'CAPACITÀ';

  @override
  String get orgDashMaxGuests => 'Ospiti max';

  @override
  String orgDashMaxGuestsRecommended(int n) {
    return 'Consigliato per la rete attuale: $n';
  }

  @override
  String get orgDashMaxGuestsSub => 'Limita quanti ospiti possono unirsi';

  @override
  String orgDashSuggest(int n) {
    return 'Suggerisci $n';
  }

  @override
  String get orgDashCapacityWarning => 'Avviso di capacità';

  @override
  String get orgDashCapacityWarningSub =>
      'Avvisa quando la sala si sta riempiendo';

  @override
  String get orgDashSectionSafety => 'SICUREZZA';

  @override
  String get orgDashFlashWarning => 'Avviso flash';

  @override
  String get orgDashFlashWarningSub =>
      'Mostra l\'avviso di fotosensibilità agli ospiti all\'ingresso';

  @override
  String get orgDashLive => 'Dal vivo';

  @override
  String get orgDashEdit => 'Modifica';

  @override
  String get orgDashSectionMode => 'MODALITÀ';

  @override
  String get orgDashManualBeat => 'Beat manuale';

  @override
  String get orgDashManualBeatSub => 'Tocca lo schermo per attivare i beat';

  @override
  String get orgDashManualBeatTitle => 'Modalità beat manuale';

  @override
  String get orgDashManualBeatBody =>
      'In modalità manuale, il telefono smette di ascoltare la musica. Gli effetti cambiano solo quando tocchi il pulsante Beat sulla dashboard.\n\nUsa questa modalità per il controllo manuale completo dello show di luci.';

  @override
  String get orgDashEnable => 'Attiva';

  @override
  String get orgDashOpenBeatPad => 'Apri Beat Pad';

  @override
  String get orgDashAutomaticBeat => 'Automatico – beat rilevato dal microfono';

  @override
  String get orgDashStrobeMode => 'Modalità strobo';

  @override
  String get orgDashStrobeModeSub =>
      'Lampeggia a ritmo fisso — ignora la musica';

  @override
  String get orgDashStrobeBody =>
      'Lo strobo lampeggia a ritmo fisso. Questo può scatenare l\'epilessia fotosensibile.\n\nUsa solo se gli ospiti sono stati avvisati.';

  @override
  String get orgDashEnableStrobe => 'Attiva strobo';

  @override
  String get orgDashStrobeRate => 'Frequenza strobo';

  @override
  String get orgDashSectionInteractions => 'INTERAZIONI';

  @override
  String get orgDashSectionStart => 'INIZIO';

  @override
  String get orgDashScheduledStart => 'Inizio programmato';

  @override
  String get orgDashStartsImmediately => 'Inizia subito al tocco';

  @override
  String get orgDashStartsScheduled => 'Inizia all\'orario programmato';

  @override
  String get orgDashScheduled => 'Programmato';

  @override
  String get orgDashKeepAppOpen => 'Tieni l\'app aperta · Sii sul posto';

  @override
  String get orgDashSectionScreens => 'SCHERMATE';

  @override
  String get orgDashStartingScreenSub => 'Mostrata all\'inizio dello show';

  @override
  String get orgDashIntermissionSub => 'Mostrata mentre gli ospiti aspettano';

  @override
  String get orgDashEndingScreenSub => 'Mostrata alla fine dell\'evento';

  @override
  String get orgDashChoose => 'Scegli';

  @override
  String get orgDashImageImportSoon => 'Importazione immagini in arrivo';

  @override
  String get orgDashChooseImage => 'Scegli immagine';

  @override
  String get orgDashLogoHint =>
      'Il tuo logo o grafica — schermata personalizzata mostrata agli ospiti';

  @override
  String get orgDashSectionEvent => 'EVENTO';

  @override
  String get orgDashPhase => 'Fase';

  @override
  String get orgDashGuests => 'Ospiti';

  @override
  String get orgDashDuration => 'Durata';

  @override
  String get orgDashEffect => 'Effetto';

  @override
  String get orgDashPalette => 'Palette';

  @override
  String get orgDashSectionAudio => 'AUDIO';

  @override
  String get orgDashEnergy => 'Energia';

  @override
  String get orgDashBpmConfidence => 'Affidabilità BPM';

  @override
  String get orgDashBrightness => 'Luminosità';

  @override
  String get orgDashIoiBuffer => 'Buffer IOI';

  @override
  String get orgDashSectionSignal => 'SIGNAL';

  @override
  String get orgDashTransport => 'Trasporto';

  @override
  String get orgDashNotChecked => 'Non controllato';

  @override
  String get orgDashSyncAge => 'Età sync';

  @override
  String get orgDashAudioLag => 'Ritardo audio';

  @override
  String get orgDashLatency => 'Latenza';

  @override
  String get orgDashRunSignalCheck => 'Esegui controllo segnale';

  @override
  String get orgDashSectionDisplay => 'DISPLAY';

  @override
  String get orgDashLiveStatsBar => 'Barra statistiche dal vivo';

  @override
  String get orgDashLiveStatsBarSub =>
      'Mostra BPM, sync e metriche audio sopra l\'anteprima';

  @override
  String get orgDashSectionPresets => 'PRESET';

  @override
  String get orgDashNoPresets =>
      'Ancora nessun preset — tocca Nuovo per salvare il look attuale.';

  @override
  String orgDashStartsIn(String time) {
    return 'Inizia tra $time';
  }

  @override
  String get orgDashScheduleEvent => 'Programma evento';

  @override
  String get orgDashStartEvent => 'Avvia evento';

  @override
  String get orgDashStopEvent => 'Ferma evento';

  @override
  String get orgDashStartShow => 'Avvia show';

  @override
  String get orgDashStopShow => 'Ferma show';

  @override
  String get orgDashNew => 'Nuovo';

  @override
  String get orgDashSave => 'Salva';

  @override
  String get orgDashTypeMessage => 'Messaggio';

  @override
  String orgDashStrobeRateSub(int hz) {
    return '$hz lampi al secondo';
  }

  @override
  String get orgDashTypeRaffle => 'Estrazione';

  @override
  String get orgDashTypePoll => 'Sondaggio';

  @override
  String get orgDashEditInteraction => 'Modifica interazione';

  @override
  String get orgDashNewInteraction => 'Nuova interazione';

  @override
  String get orgDashName => 'Nome';

  @override
  String get orgDashRaffleName => 'Nome dell\'estrazione';

  @override
  String get orgDashHowManyWinners => 'Quanti vincitori';

  @override
  String get orgDashWriteMessage => 'Scrivi qui il tuo messaggio';

  @override
  String get orgDashQuestion => 'Domanda';

  @override
  String get orgDashPollQuestion => 'Domanda del sondaggio';

  @override
  String get orgDashAnswers => 'Risposte';

  @override
  String orgDashOptionN(int n) {
    return 'Opzione $n';
  }

  @override
  String get orgDashAddOption => 'Aggiungi opzione';

  @override
  String get orgDashNoGuestsConnected => 'Nessun ospite connesso';

  @override
  String get orgDashReroll => 'Riestrai';

  @override
  String get orgDashPickWinner => 'Scegli vincitore';

  @override
  String get orgDashSendToGuests => 'Invia agli ospiti';

  @override
  String get orgDashResendPoll => 'Reinvia sondaggio';

  @override
  String get orgDashSendPoll => 'Invia sondaggio';

  @override
  String get orgDashStartingSoon => 'Inizia a breve';

  @override
  String get orgDashApplyNow => 'Applica ora';

  @override
  String get orgDashTapBeat => 'TOCCA BEAT';

  @override
  String get orgDashInviteGuests => 'Invita ospiti';

  @override
  String get orgDashInviteGuestsBody =>
      'Chiedi agli ospiti di scansionare il codice QR nell\'app Crowd.';

  @override
  String get orgDashChoose2Colors => 'Scegli 2 colori';

  @override
  String get orgDashColorPickHint =>
      'Tocca uno slot, poi scegli un colore dalla scala qui sotto.';

  @override
  String orgDashColorN(int n) {
    return 'Colore $n';
  }

  @override
  String get orgDashNoNetwork =>
      'Nessuna rete disponibile – impossibile avviare l\'evento';

  @override
  String orgDashReadyCapacity(int devices, String transport) {
    return 'Pronto · fino a ~$devices dispositivi · $transport';
  }

  @override
  String get orgDashEnvCheck => 'Controllo ambiente';

  @override
  String get orgDashEnvCheckBody =>
      'Verifica se il tuo dispositivo è pronto per l\'hosting';

  @override
  String get orgDashCannotStart => 'Impossibile avviare';

  @override
  String get orgDashEffectBasic => 'Base';

  @override
  String get orgDashEffectPulse => 'Pulsazione';

  @override
  String get orgDashEffectFlow => 'Flusso';

  @override
  String get orgDashEffectFlash => 'Flash';

  @override
  String get orgDashEditPreset => 'Modifica preset';

  @override
  String get orgDashNewPreset => 'Nuovo preset';

  @override
  String get orgDashSaveChanges => 'Salva modifiche';

  @override
  String get orgDashSavePreset => 'Salva preset';

  @override
  String get orgDashBeatPad => 'Beat Pad';

  @override
  String get orgDashBeat => 'BEAT';

  @override
  String get orgDashBeatPadHint =>
      'Tocca per inviare un impulso beat a tutti gli ospiti';

  @override
  String get startupUpdateTitle => 'Aggiornamento richiesto';

  @override
  String get startupUpdateBody =>
      'Aggiorna Crowd all\'ultima versione per continuare.';

  @override
  String get startupUpdateAction => 'Ho aggiornato, continua';

  @override
  String get onboardingSlide1Title => 'Il tuo telefono,\nuna luce.';

  @override
  String get onboardingSlide1Tagline =>
      'Alzalo. Sente la musica e si accende a tempo.';

  @override
  String get onboardingSlide2Title => 'Tanti telefoni,\nuno show.';

  @override
  String get onboardingSlide2Tagline =>
      'Avvia uno show e i telefoni vicini si uniscono. Wi-Fi attivo, niente internet.';

  @override
  String get onboardingSlide3Title => 'Pronto.';

  @override
  String get onboardingSlide3Tagline =>
      'Crowd usa il microfono solo per sentire il ritmo. Il suono non viene mai registrato né inviato.';

  @override
  String get onboardingPhotoAck =>
      'Luci intense e lampeggianti. Per me va bene.';

  @override
  String get onboardingGrantMic => 'Consenti microfono';

  @override
  String get privacyResetTitle => 'Reimpostare l\'apprendimento audio?';

  @override
  String get privacyResetDone =>
      'Apprendimento audio reimpostato ai valori predefiniti.';

  @override
  String get audioLearningTitle => 'Apprendimento audio';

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
  String get latencyCalTitle => 'Sincronizzazione dell\'altoparlante';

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
  String get groupLetOthersJoinSub => 'Other phones can join this show';

  @override
  String groupPhonesJoined(int count) {
    return '$count collegati';
  }

  @override
  String get groupOnlyYourPhone => 'Solo il tuo telefono';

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
  String get visHostOffline => 'Sono offline o fuori portata.';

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
  String get betaConfirmEnableBody =>
      'Il tuo telefono ci invierà informazioni anonime quando qualcosa non va e quali funzioni usi — così possiamo correggere i problemi e far seguire meglio la musica alle luci. Non sentiamo mai il tuo audio e non sappiamo chi sei.';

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
  String get audioFactLock => 'Aggancio al beat (ultimo show)';

  @override
  String get audioLockGood => 'buono';

  @override
  String get audioLockFair => 'discreto';

  @override
  String get audioLockWeak => 'debole';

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
  String get settingsDeleteBody =>
      'Mandaci un breve messaggio e cancelleremo tutto ciò che il tuo telefono ci ha inviato.';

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
      'Crowd impara come il tuo telefono sente il beat, così le luci lo seguono più da vicino.';

  @override
  String get audioStatusNone => 'Nessuna taratura';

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
    return '$count show appresi';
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
  String get groupGuestEffectsOffSub => 'Gli ospiti mostrano il tuo effetto';

  @override
  String get showBrightnessMusicSub => 'Più luminoso quando la musica sale';

  @override
  String get showBrightnessSteadySub => 'Una luminosità costante';

  @override
  String get batteryTitle => 'Tieni acceso lo show';

  @override
  String get batteryBody =>
      'Android può mettere in pausa Crowd in background per risparmiare batteria e interrompere lo show. Consenti l’attività in background perché duri tutto l’evento.';

  @override
  String get batteryAllow => 'Consenti attività in background';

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
      'Sei su una rete Wi-Fi. I telefoni sulla stessa rete si collegano tramite essa. Alcune Wi-Fi per ospiti lo bloccano.';

  @override
  String get netGoodBody =>
      'Wi-Fi attivo, nessuna rete necessaria. I primi telefoni hanno un link diretto veloce, gli altri uno più lento. Solo Android, vicini.';

  @override
  String get netPoorBody =>
      'Wi-Fi attivo, nessuna rete necessaria. I telefoni parlano direttamente con il tuo, ma lentamente. Solo pochi Android, vicini.';

  @override
  String get netOfflineBody2 =>
      'Niente Wi-Fi né link diretto: la maggior parte dei telefoni non raggiunge il tuo. Lo show funziona comunque su questo telefono.';

  @override
  String get netImproveTitle => 'Come migliorarla';

  @override
  String get netTipsExcellent =>
      'Chiedi agli ospiti di usare la stessa Wi-Fi.\nRestate vicini al router.';

  @override
  String get netTipsLink =>
      'Collegati a una Wi-Fi con gli ospiti, anche senza internet. Così diventa Ottima.\nTieni i telefoni vicini al tuo.\nConsenti “Dispositivi nelle vicinanze” a Crowd.';

  @override
  String get netTipsOffline =>
      'Attiva il Wi-Fi, non serve collegarsi a una rete.\nOppure collegati a una Wi-Fi con gli ospiti.';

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
  String get onboardingSoundTitle => 'Regoliamo\nil suono?';

  @override
  String get onboardingSoundTagline =>
      'Il telefono suona qualche clic e misura il proprio ritardo, così le luci cadono a tempo. Pochi secondi, in silenzio.';
}

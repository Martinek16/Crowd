// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Italian (`it`).
class AppLocalizationsIt extends AppLocalizations {
  AppLocalizationsIt([String locale = 'it']) : super(locale);

  @override
  String get homeStartTitle => 'Avvia lo show';

  @override
  String get homeStartSubtitle => 'Trasforma la musica in colore';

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
  String get actionStartShow => 'Avvia spettacolo di luci';

  @override
  String get actionReconnect => 'Riconnetti';

  @override
  String get actionConnect => 'Connetti';

  @override
  String get actionGoBack => 'Torna indietro';

  @override
  String get actionDismiss => 'Chiudi';

  @override
  String get micAccessNeeded => 'Serve l\'accesso al microfono';

  @override
  String get micAllow => 'Consenti microfono';

  @override
  String get startupUpdateTitle => 'Aggiornamento richiesto';

  @override
  String get startupUpdateBody =>
      'Aggiorna Crowd all\'ultima versione per continuare.';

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
  String get settingsSetup => 'Il tuo show';

  @override
  String get settingsColorPalette => 'Palette di colori';

  @override
  String get settingsFlashNote => 'Usa la torcia, senza colori';

  @override
  String get settingsEffectStyle => 'Stile dell\'effetto';

  @override
  String get settingsOnline => 'Dal vivo';

  @override
  String get settingsInviteGuests => 'Invita ospiti';

  @override
  String get settingsGroupMode => 'Ospiti';

  @override
  String groupPhonesJoined(int count) {
    return '$count collegati';
  }

  @override
  String get paletteCustom => 'Personalizzata';

  @override
  String get settingsEditShow => 'Modifica show';

  @override
  String get settingsShowIcon => 'Icona';

  @override
  String get settingsShowIconHint => 'Tocca l\'icona per cambiarla';

  @override
  String get settingsCustomColors => 'Palette personalizzata';

  @override
  String get settingsColor1 => 'Colore 1';

  @override
  String get settingsColor2 => 'Colore 2';

  @override
  String get settingsSwapColors => 'Scambia colori';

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
  String get netConnectingBest => 'Connessione alla rete migliore…';

  @override
  String get groupPrivateDescOn => 'Accesso solo tramite codice QR';

  @override
  String get groupEventName => 'Nome dello show';

  @override
  String get groupInvite => 'Invita';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Connessione a \"$ssid\" — tocca Unisciti nella richiesta di sistema';
  }

  @override
  String get qrScanTitle => 'Scansiona codice QR';

  @override
  String get qrScanHint => 'Punta verso un codice QR di gruppo';

  @override
  String get invalidQrTitle => 'Codice QR non valido';

  @override
  String get invalidQrBody =>
      'Questo codice non appartiene a un evento Crowd.\nScansiona il codice QR fornito all\'evento.';

  @override
  String get eventNoNetworkBody =>
      'Nessuna rete — connettiti allo stesso Wi-Fi dell\'host, oppure tieni i telefoni vicini per la modalità offline';

  @override
  String get eventErrNotFound =>
      'Gruppo non trovato — scansiona di nuovo il QR';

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
  String get visSessionAutoClose =>
      'La sessione si chiuderà automaticamente tra 5 minuti (limite di 4 h).';

  @override
  String get visHostNotFound => 'Host non trovato';

  @override
  String get visHostDisconnected => 'Host disconnesso';

  @override
  String get visTapToExit => 'Tocca 3× per uscire';

  @override
  String get visLightTooWarm => 'Telefono troppo caldo. La luce torna da sola.';

  @override
  String get visTapForStatus => 'Tocca 2×: stato e uscita';

  @override
  String get visHoldToExit => 'Tieni premuto per uscire';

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
  String get betaPointData => 'L\'uso migliora il rilevamento del ritmo';

  @override
  String get betaPointPrivate => 'Mai il tuo audio, nome o posizione';

  @override
  String get introHostTitle => 'Sei l\'host';

  @override
  String get introGuestTitle => 'Sei dentro';

  @override
  String get introTapExit => 'Tocca lo schermo 2 volte per stato e uscita';

  @override
  String get introTapToStart => 'Tocca ovunque per iniziare';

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
  String get feedbackHint => 'Descrivi il problema o la tua idea…';

  @override
  String get feedbackContactHint => 'Email (facoltativa)';

  @override
  String get homeHeadline => 'Un battito.\nTutte le luci.';

  @override
  String get homeNearbyFind => 'Trova show vicini';

  @override
  String get homeNearbyFindMeta => 'Tocca per cercare';

  @override
  String get homeNearbyNone => 'Nessuno show vicino';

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
  String get homeTileSettings => 'Impostazioni';

  @override
  String get homeTileFollow => 'Seguici';

  @override
  String get settingsDeleteData => 'Elimina i miei dati';

  @override
  String get settingsBetaTitle => 'Aiutaci a migliorare Crowd';

  @override
  String get settingsBetaBody =>
      'I dati anonimi dei tuoi show ci aiutano a migliorare Crowd.';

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
  String get feedbackErrorNetwork =>
      'Invio non riuscito — controlla la connessione e riprova.';

  @override
  String get feedbackErrorDetail => 'Aggiungi qualche dettaglio in più.';

  @override
  String get betaPointFix => 'I report dei crash velocizzano i fix';

  @override
  String get betaPointOff => 'Disattivalo quando vuoi';

  @override
  String get reportIntro => 'Un bug o un’idea? Dicci tutto.';

  @override
  String get reportSentBody => 'Il tuo feedback è in viaggio. Grazie!';

  @override
  String get reportSentTitle => 'Inviato';

  @override
  String get reportDone => 'Fatto';

  @override
  String get audioIntro =>
      'Quanto bene le luci seguono la musica su questo telefono.';

  @override
  String get audioPageTitle => 'Audio del telefono';

  @override
  String get audioResetTitle => 'Reimpostare i dati audio?';

  @override
  String get audioResetConfirm => 'Reimposta';

  @override
  String get audioShowsTitle => 'Show finora';

  @override
  String get audioShowsHint => 'Crowd si adatta un po\' dopo ogni show.';

  @override
  String get audioResetBody =>
      'Cancella ciò che questo telefono ha imparato. I dati già inviati restano; cancellali in Impostazioni.';

  @override
  String get audioMeasureTitle => 'Misura il ritardo dell\'altoparlante';

  @override
  String get audioMeasureBody =>
      'Riproduce alcuni clic e misura il ritardo dell\'altoparlante. Serve una stanza silenziosa, senza cuffie né musica.';

  @override
  String get audioMeasureStart => 'Avvia';

  @override
  String get audioAdvPhone => 'Telefono';

  @override
  String get audioAdvModel => 'Modello';

  @override
  String get audioAdvMic => 'Microfono';

  @override
  String get audioAdvScreen => 'Schermo';

  @override
  String get audioAdvClass => 'Prestazioni';

  @override
  String get audioStatusNone => 'Non ancora';

  @override
  String get audioTimingNone => 'Non misurato';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dispositivi',
      one: '1 dispositivo',
    );
    return '$_temp0';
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
  String get groupPublicLabel => 'Show di gruppo';

  @override
  String get groupPublicOnSub => 'I telefoni vicini lo vedono e possono unirsi';

  @override
  String get groupInvertLabel => 'Metà invertita';

  @override
  String get groupInvertOffSub => 'Tutti i telefoni brillano uguale';

  @override
  String get groupInvertOnSub => 'Metà dei telefoni brilla nell\'altro colore';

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
  String netExplainExcellent(int max) {
    return 'La connessione è ottima: i telefoni sulla stessa rete si trovano da soli, quindi possono unirsi fino a $max ospiti.';
  }

  @override
  String get netDoExcellent =>
      'Tutti sulla stessa rete e il più vicino possibile al router. Più i telefoni sono vicini, più è stabile.';

  @override
  String netExplainGood(int max) {
    return 'La connessione è buona: i telefoni Android vicini si collegano direttamente, senza rete. Un telefono regge solo un numero limitato di collegamenti diretti, quindi possono unirsi fino a $max ospiti.';
  }

  @override
  String netExplainPoor(int max) {
    return 'La connessione è debole: i telefoni Android vicini si collegano direttamente, ma lentamente, e ogni telefono in più rallenta ancora. Quindi possono unirsi fino a $max ospiti.';
  }

  @override
  String get netDoLink =>
      'Per più ospiti, metti tutti i telefoni sulla stessa rete. Tieni i telefoni il più vicino possibile.';

  @override
  String get netExplainOfflineIos =>
      'Questo iPhone ora non trova altri telefoni, quindi nessuno può unirsi. Lo show su questo telefono funziona comunque.';

  @override
  String get netDoOfflineIos =>
      'Metti tutti i telefoni sulla stessa rete: a casa, nel locale o sull\'hotspot di un telefono.';

  @override
  String get netExplainOfflineAndroid =>
      'Questo telefono ora non trova altri telefoni, quindi nessuno può unirsi. Lo show su questo telefono funziona comunque.';

  @override
  String get netDoOfflineAndroid =>
      'Se vedi il pulsante Attiva, toccalo e sposta l\'interruttore; non devi collegarti a nulla. Altrimenti metti tutti i telefoni sulla stessa rete.';

  @override
  String get netImproveTitle => 'Come migliorarla';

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
  String get settingsFlashComfort =>
      'Modalità comfort è attivo, quindi Flash funziona come Basic.';

  @override
  String get settingsFlashNoHardware => 'Nessuna torcia su questo dispositivo';

  @override
  String get errorSurfaceTitle => 'Qualcosa si è fermato';

  @override
  String get errorSurfaceBody =>
      'Torna indietro o riapri Crowd per continuare.';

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
  String get dndPromptAllow => 'Consenti';

  @override
  String get homeNearbyNoPhones => 'Nessun altro telefono visibile';

  @override
  String get homeNearbyHowTo => 'Tocca per sapere cosa fare';

  @override
  String get betaConfirmEnableBody =>
      'Il tuo telefono ci invierà informazioni anonime quando qualcosa non va e quali funzioni usi — così possiamo correggere i problemi e far seguire meglio la musica alle luci. Non sentiamo mai il tuo audio e non sappiamo chi sei.';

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
      'Attiva **Non disturbare** o la **modalità aereo** per evitare notifiche durante lo show.';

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
    return 'Festa $code';
  }

  @override
  String get settingsSafety => 'Modalità comfort';

  @override
  String get settingsTorch => 'Consenti la torcia';

  @override
  String get settingsBetaPoint1 => 'Rilevamento del ritmo migliore';

  @override
  String get settingsBetaPoint2 => 'Luci più fluide su ogni telefono';

  @override
  String get settingsBetaPoint3 => 'Meno arresti anomali';

  @override
  String get settingsBetaNever =>
      '* Non viene mai inviato: audio, dati personali o posizione.';

  @override
  String get safetyIntro => 'Adatta lo show a come ti senti.';

  @override
  String get carefulTitle => 'Attiva la modalità comfort';

  @override
  String get carefulBody =>
      'Niente Flash né torcia, cambi di colore più calmi.';

  @override
  String get safetyNotSafe =>
      'La luce lampeggiante può causare crisi in alcune persone, anche in questa modalità.';

  @override
  String get safetyUnwell =>
      'Se ne hai già avute, chiedi prima a un medico. Se ti gira la testa o ti senti male, fermati e distogli lo sguardo.';

  @override
  String get homeNearbyWaiting => 'In attesa di uno show';

  @override
  String get homeNearbyWaitingMeta => 'Compare qui da solo';

  @override
  String get demoShowNoConnect =>
      'Questo è uno show demo, non c\'è nulla a cui collegarsi.';

  @override
  String get homeNearbyTitle => 'Unisciti a uno show';

  @override
  String get homeNearbyNoneYet => 'Ancora nessuno nelle vicinanze';

  @override
  String homeNearbyManyShort(int count) {
    return '$count nelle vicinanze';
  }

  @override
  String get comfortLightTitle => 'Luce più morbida';

  @override
  String get comfortLightBody => 'Lo schermo è più tenue e caldo';

  @override
  String get comfortMotionTitle => 'Niente motivi in movimento';

  @override
  String get comfortMotionBody => 'Un colore calmo, senza anelli né onde';

  @override
  String get comfortColoursTitle => 'Colori più chiari';

  @override
  String get comfortColoursBody => 'Colori ben distinguibili';
}

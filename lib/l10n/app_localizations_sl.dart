// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Slovenian (`sl`).
class AppLocalizationsSl extends AppLocalizations {
  AppLocalizationsSl([String locale = 'sl']) : super(locale);

  @override
  String get homeTaglinePrefix => 'Spremeni telefon v ';

  @override
  String get homeTaglineHighlight => 'svetlobni šov';

  @override
  String get homeWorksOffline => 'DELUJE BREZ POVEZAVE';

  @override
  String get homeNoLogin => 'BREZ PRIJAVE';

  @override
  String get privacyPolicy => 'Pravilnik o zasebnosti';

  @override
  String get settingsAndPrivacy => 'Možnosti';

  @override
  String get joinGroupTitle => 'Pridruži se skupini';

  @override
  String get joinGroupSubtitle => 'Poveži se s prijateljevim šovom';

  @override
  String get homeStartTitle => 'Začni šov';

  @override
  String get homeStartSubtitle => 'Spremeni glasbo v barvo';

  @override
  String get usernameChooseTitle => 'Izberi uporabniško ime';

  @override
  String get usernameChooseSubtitle =>
      'Uporabi isto uporabniško ime na kateri koli napravi za dostop do svojih dogodkov.';

  @override
  String get usernameErrMin => 'Najmanj 3 znaki';

  @override
  String get usernameErrMax => 'Največ 20 znakov';

  @override
  String get usernameErrChars => 'Samo črke, številke in _';

  @override
  String get usernameErrNotFound =>
      'Uporabniško ime ni najdeno. Za dostop se obrni na podporo.';

  @override
  String get actionContinue => 'Naprej';

  @override
  String get betaTitle => 'Pridruži se beta programu';

  @override
  String get betaBody =>
      'Pomagaj nam izboljšati Crowd z deljenjem anonimnih podatkov o napravi in zmogljivosti. Brez osebnih podatkov — le statistika, ki jo potrebujemo, da bo aplikacija boljša za vse.';

  @override
  String get betaInfoDevice => 'Model naprave in različica OS';

  @override
  String get betaInfoNetwork => 'Vrsta omrežja (Wi-Fi / NAN / BLE)';

  @override
  String get betaInfoPerformance =>
      'Zmogljivost aplikacije in kakovost sinhronizacije';

  @override
  String get betaInfoNoPersonal =>
      'Brez stikov, osebnih identifikatorjev ali zgodovine uporabe';

  @override
  String get betaJoin => 'Pridruži se beti';

  @override
  String get betaSkip => 'Preskoči za zdaj';

  @override
  String get actionCancel => 'Prekliči';

  @override
  String get actionApply => 'Uporabi';

  @override
  String get actionDone => 'Končano';

  @override
  String get actionExit => 'Izhod';

  @override
  String get actionGotIt => 'Razumem';

  @override
  String get actionTryAgain => 'Poskusi znova';

  @override
  String get actionStartShow => 'Začni svetlobni šov';

  @override
  String get actionReconnect => 'Ponovno poveži';

  @override
  String get actionConnect => 'Poveži';

  @override
  String get actionSkip => 'Preskoči';

  @override
  String get actionSend => 'Pošlji';

  @override
  String get actionGoBack => 'Nazaj';

  @override
  String get actionDismiss => 'Zapri';

  @override
  String get micAccessNeeded => 'Potreben je dostop do mikrofona';

  @override
  String get micAllow => 'Dovoli mikrofon';

  @override
  String get orgMyEvents => 'Moji dogodki';

  @override
  String get orgNew => 'Nov';

  @override
  String get orgNoEventsTitle => 'Še ni dogodkov';

  @override
  String get orgNoEventsBody =>
      'Ustvari svoj prvi dogodek in prevzemi nadzor nad svetlobnim šovom.';

  @override
  String get orgCreateEvent => 'Ustvari dogodek';

  @override
  String get orgNewEvent => 'Nov dogodek';

  @override
  String get orgRenameEvent => 'Preimenuj dogodek';

  @override
  String get orgEnterEventName => 'Vnesi ime dogodka';

  @override
  String get orgEditEvent => 'Uredi dogodek';

  @override
  String get orgEditEventDesc => 'Spremeni ime ali ikono';

  @override
  String get orgDeleteEvent => 'Izbriši dogodek';

  @override
  String get orgDeleteEventDesc =>
      'Trajno odstrani dogodek in vse njegove podatke';

  @override
  String orgDeleteConfirm(String name) {
    return 'Izbrišem »$name«?';
  }

  @override
  String get orgDelete => 'Izbriši';

  @override
  String get orgSave => 'Shrani';

  @override
  String get orgLoadFailed => 'Dogodkov ni bilo mogoče naložiti.';

  @override
  String get orgCreateFailed =>
      'Dogodka ni bilo mogoče ustvariti. Preveri internetno povezavo.';

  @override
  String get orgSaveFailed =>
      'Sprememb ni bilo mogoče shraniti. Preveri povezavo.';

  @override
  String get orgDeleteFailed => 'Dogodka ni bilo mogoče izbrisati.';

  @override
  String get orgNeverOpened => 'Nikoli odprto';

  @override
  String get orgToday => 'Danes';

  @override
  String get orgYesterday => 'Včeraj';

  @override
  String orgDaysAgo(int n) {
    return 'pred $n d';
  }

  @override
  String orgWeeksAgo(int n) {
    return 'pred $n t';
  }

  @override
  String orgMonthsAgo(int n) {
    return 'pred $n mes';
  }

  @override
  String get commonLive => 'V ŽIVO';

  @override
  String get commonDemo => 'DEMO';

  @override
  String get orgDashStopBeforeReset =>
      'Pred ponastavitvijo kode ustavi dogodek.';

  @override
  String get orgDashResetTitle => 'Ponastavim kodo za pridružitev?';

  @override
  String get orgDashResetBody =>
      'S tem ustvariš novo 6-mestno kodo in QR.\n\nGostje s staro kodo ali QR se ne bodo več mogli pridružiti.';

  @override
  String get orgDashResetConfirm => 'Ponastavi kodo';

  @override
  String get orgDashResetFailed =>
      'Ponastavitev kode ni uspela. Preveri povezavo.';

  @override
  String get orgDashSaveNameFailed =>
      'Shranjevanje imena ni uspelo. Preveri povezavo.';

  @override
  String get orgDashMaxPinned =>
      'Največ 8 pripetih prednastavitev. Najprej eno odpni.';

  @override
  String get orgDashPresetRemoved => 'Ta prednastavitev bo odstranjena.';

  @override
  String get orgDashStopShowTitle => 'Ustavim predstavo?';

  @override
  String orgDashStopShowBody(int guests) {
    return 'Svetlobna predstava se bo ustavila za vseh $guests povezanih gostov. Ostanejo povezani.';
  }

  @override
  String get orgDashStopShowHold => 'Pridrži za ustavitev predstave';

  @override
  String get orgDashKeepRunning => 'Pusti teči';

  @override
  String get orgDashLeaveTitle => 'Zapustim nadzorno ploščo?';

  @override
  String get orgDashLeaveBody => 'Dogodek boš moral znova zagnati od začetka.';

  @override
  String get orgDashLeaveHold => 'Pridrži za izhod';

  @override
  String get orgDashStay => 'Ostani';

  @override
  String get orgDashStopEventTitle => 'Ustavim dogodek?';

  @override
  String orgDashStopEventBodyActive(int guests) {
    return 'S tem boš takoj odklopil vseh $guests gostov.';
  }

  @override
  String get orgDashStopEventBodyIdle =>
      'S tem boš končal dogodek in zaprl prostor.';

  @override
  String get orgDashStopEventHold => 'Pridrži za ustavitev dogodka';

  @override
  String get orgDashSettings => 'NASTAVITVE';

  @override
  String get orgDashShowSettings => 'Prikaži nastavitve';

  @override
  String get orgDashPhaseOffline => 'Brez povezave';

  @override
  String orgDashOnline(int guests) {
    return 'Na spletu · $guests';
  }

  @override
  String get orgDashTabEvent => 'Dogodek';

  @override
  String get orgDashTabShow => 'Predstava';

  @override
  String get orgDashTabFlow => 'Potek';

  @override
  String get orgDashTabControls => 'Krmilniki';

  @override
  String get orgDashTabAudience => 'Občinstvo';

  @override
  String get orgDashTabAccess => 'Dostop';

  @override
  String get orgDashTabStatus => 'Stanje';

  @override
  String get orgDashSettingsTitle => 'Nastavitve';

  @override
  String get orgDashStartingScreen => 'Začetni zaslon';

  @override
  String get orgDashEndingScreen => 'Zaključni zaslon';

  @override
  String get orgDashIntermission => 'Premor';

  @override
  String get orgDashStarting => 'Zagon';

  @override
  String get orgDashEndShort => 'Konec';

  @override
  String get orgDashBlackoutActive => 'Zatemnitev aktivna — tapni za obnovitev';

  @override
  String get orgDashBlackout => 'Zatemnitev';

  @override
  String get orgDashBarPresets => 'Prednastavitve';

  @override
  String get orgDashBarInteractions => 'Interakcije';

  @override
  String get orgDashBarBeat => 'Ritem';

  @override
  String get orgDashMessageFallback => 'Sporočilo';

  @override
  String get orgDashMicRequired => 'Potrebno je dovoljenje za mikrofon';

  @override
  String orgDashWaitingToJoin(int count) {
    return 'Čaka na pridružitev ($count)';
  }

  @override
  String get orgDashGuest => 'Gost';

  @override
  String get orgDashDeny => 'Zavrni';

  @override
  String get orgDashAllow => 'Dovoli';

  @override
  String get orgDashTabEventSub => 'Ime, ikona in splošni podatki';

  @override
  String get orgDashTabShowSub => 'Shranjene prednastavitve učinkov';

  @override
  String get orgDashTabFlowSub => 'Časovni potek in zasloni';

  @override
  String get orgDashTabControlsSub => 'Način predstave in interakcije';

  @override
  String get orgDashTabAudienceSub => 'Dovoljenja gostov in opozorila';

  @override
  String get orgDashTabAccessSub => 'Vidnost in pravila vstopa';

  @override
  String get orgDashTabStatusSub => 'Diagnostika dogodka v živo';

  @override
  String get orgDashSaveName => 'Shrani ime';

  @override
  String get orgDashSectionDescription => 'OPIS';

  @override
  String get orgDashDescriptionHint =>
      'Kratek opis, ki ga gostje vidijo ob pridružitvi';

  @override
  String get orgDashSaveDescription => 'Shrani opis';

  @override
  String get orgDashSectionInfo => 'INFO';

  @override
  String get orgDashCodeCopied => 'Koda kopirana';

  @override
  String get orgDashJoinCode => 'Koda za pridružitev';

  @override
  String get orgDashTapToCopy => 'Tapni za kopiranje';

  @override
  String get orgDashResetJoinCode => 'Ponastavi kodo';

  @override
  String get orgDashGeneratesNewCode => 'Ustvari novo kodo in QR';

  @override
  String get orgDashSectionVisibility => 'VIDNOST';

  @override
  String get orgDashPublicEvent => 'Javni dogodek';

  @override
  String get orgDashPublicEventSub => 'Viden na seznamu javnih dogodkov';

  @override
  String get orgDashSectionEntry => 'VSTOP';

  @override
  String get orgDashLockEvent => 'Zakleni dogodek';

  @override
  String get orgDashLockEventSub => 'Za pridružitev zahtevaj PIN';

  @override
  String get orgDashQrOnly => 'Samo QR koda';

  @override
  String get orgDashQrOnlySub => 'Onemogoči vnos kode — potreben QR';

  @override
  String get orgDashSectionRules => 'PRAVILA';

  @override
  String get orgDashAllowRejoin => 'Dovoli ponovno pridružitev';

  @override
  String get orgDashAllowRejoinSub =>
      'Gostje se lahko po odhodu spet pridružijo';

  @override
  String get orgDashAutoKick => 'Samodejni izmet neaktivnih';

  @override
  String orgDashAutoKickSub(int minutes) {
    return 'Odstrani goste, neaktivne $minutes min';
  }

  @override
  String get orgDashIdleTimeout => 'Časovna omejitev neaktivnosti';

  @override
  String get orgDashIdleTimeoutSub =>
      'Minute, preden je neaktiven gost odstranjen';

  @override
  String get orgDashSectionJoining => 'PRIDRUŽEVANJE';

  @override
  String get orgDashApproveGuests => 'Odobri goste';

  @override
  String get orgDashApproveGuestsSub =>
      'Pred vstopom ročno potrdi vsako prošnjo';

  @override
  String get orgDashLateJoin => 'Pozna pridružitev';

  @override
  String get orgDashLateJoinSub => 'Dovoli pridružitev po začetku predstave';

  @override
  String get orgDashSectionPermissions => 'DOVOLJENJA';

  @override
  String get orgDashGuestReactions => 'Odzivi gostov';

  @override
  String get orgDashGuestReactionsSub =>
      'Gostje lahko pošiljajo emoji odzive, vidne gostitelju';

  @override
  String get orgDashGuestEffects => 'Učinki gostov';

  @override
  String get orgDashGuestEffectsSub =>
      'Gostje lahko izberejo svoj svetlobni učinek';

  @override
  String get orgDashSectionCapacity => 'ZMOGLJIVOST';

  @override
  String get orgDashMaxGuests => 'Največ gostov';

  @override
  String orgDashMaxGuestsRecommended(int n) {
    return 'Priporočeno za trenutno omrežje: $n';
  }

  @override
  String get orgDashMaxGuestsSub => 'Omeji, koliko gostov se lahko pridruži';

  @override
  String orgDashSuggest(int n) {
    return 'Predlagaj $n';
  }

  @override
  String get orgDashCapacityWarning => 'Opozorilo o zmogljivosti';

  @override
  String get orgDashCapacityWarningSub => 'Obvesti, ko se prostor polni';

  @override
  String get orgDashSectionSafety => 'VARNOST';

  @override
  String get orgDashFlashWarning => 'Opozorilo o utripanju';

  @override
  String get orgDashFlashWarningSub =>
      'Gostom ob pridružitvi pokaži opozorilo o svetlobni občutljivosti';

  @override
  String get orgDashLive => 'V živo';

  @override
  String get orgDashEdit => 'Uredi';

  @override
  String get orgDashSectionMode => 'NAČIN';

  @override
  String get orgDashManualBeat => 'Ročni ritem';

  @override
  String get orgDashManualBeatSub => 'Tapni zaslon za sprožitev ritma';

  @override
  String get orgDashManualBeatTitle => 'Način ročnega ritma';

  @override
  String get orgDashManualBeatBody =>
      'V ročnem načinu telefon ne posluša več glasbe. Učinki se spremenijo le, ko tapneš gumb Ritem na nadzorni plošči.\n\nUporabi za popoln ročni nadzor nad predstavo.';

  @override
  String get orgDashEnable => 'Omogoči';

  @override
  String get orgDashOpenBeatPad => 'Odpri ritem ploščico';

  @override
  String get orgDashAutomaticBeat => 'Samodejno – ritem zaznan iz mikrofona';

  @override
  String get orgDashStrobeMode => 'Strobo način';

  @override
  String get orgDashStrobeModeSub =>
      'Utripanje s fiksno hitrostjo — ignorira glasbo';

  @override
  String get orgDashStrobeBody =>
      'Strobo utripa s fiksno hitrostjo. To lahko sproži svetlobno epilepsijo.\n\nUporabi le, če so gostje opozorjeni.';

  @override
  String get orgDashEnableStrobe => 'Omogoči strobo';

  @override
  String get orgDashStrobeRate => 'Hitrost strobo';

  @override
  String get orgDashSectionInteractions => 'INTERAKCIJE';

  @override
  String get orgDashSectionStart => 'ZAČETEK';

  @override
  String get orgDashScheduledStart => 'Načrtovan začetek';

  @override
  String get orgDashStartsImmediately => 'Začne se takoj ob tapu';

  @override
  String get orgDashStartsScheduled => 'Začne se ob načrtovanem času';

  @override
  String get orgDashScheduled => 'Načrtovano';

  @override
  String get orgDashKeepAppOpen =>
      'Pusti aplikacijo odprto · Bodi na prizorišču';

  @override
  String get orgDashSectionScreens => 'ZASLONI';

  @override
  String get orgDashStartingScreenSub => 'Prikazan ob začetku predstave';

  @override
  String get orgDashIntermissionSub => 'Prikazan, ko gostje čakajo';

  @override
  String get orgDashEndingScreenSub => 'Prikazan ob koncu dogodka';

  @override
  String get orgDashChoose => 'Izberi';

  @override
  String get orgDashImageImportSoon => 'Uvoz slik kmalu na voljo';

  @override
  String get orgDashChooseImage => 'Izberi sliko';

  @override
  String get orgDashLogoHint =>
      'Tvoj logotip ali grafika — blagovni zaslon za goste';

  @override
  String get orgDashSectionEvent => 'DOGODEK';

  @override
  String get orgDashPhase => 'Faza';

  @override
  String get orgDashGuests => 'Gostje';

  @override
  String get orgDashDuration => 'Trajanje';

  @override
  String get orgDashEffect => 'Učinek';

  @override
  String get orgDashPalette => 'Paleta';

  @override
  String get orgDashSectionAudio => 'ZVOK';

  @override
  String get orgDashEnergy => 'Energija';

  @override
  String get orgDashBpmConfidence => 'Zanesljivost BPM';

  @override
  String get orgDashBrightness => 'Svetlost';

  @override
  String get orgDashIoiBuffer => 'IOI medpomnilnik';

  @override
  String get orgDashSectionSignal => 'SIGNAL';

  @override
  String get orgDashTransport => 'Prenos';

  @override
  String get orgDashNotChecked => 'Ni preverjeno';

  @override
  String get orgDashSyncAge => 'Starost sinhronizacije';

  @override
  String get orgDashAudioLag => 'Zakasnitev zvoka';

  @override
  String get orgDashLatency => 'Zakasnitev';

  @override
  String get orgDashRunSignalCheck => 'Zaženi preverjanje signala';

  @override
  String get orgDashSectionDisplay => 'PRIKAZ';

  @override
  String get orgDashLiveStatsBar => 'Vrstica statistike v živo';

  @override
  String get orgDashLiveStatsBarSub =>
      'Prikaži BPM, sinhro in zvok nad predogledom';

  @override
  String get orgDashSectionPresets => 'PREDNASTAVITVE';

  @override
  String get orgDashNoPresets =>
      'Še ni prednastavitev — tapni Novo za shranjevanje trenutnega videza.';

  @override
  String orgDashStartsIn(String time) {
    return 'Začne se čez $time';
  }

  @override
  String get orgDashScheduleEvent => 'Načrtuj dogodek';

  @override
  String get orgDashStartEvent => 'Začni dogodek';

  @override
  String get orgDashStopEvent => 'Ustavi dogodek';

  @override
  String get orgDashStartShow => 'Začni predstavo';

  @override
  String get orgDashStopShow => 'Ustavi predstavo';

  @override
  String get orgDashNew => 'Novo';

  @override
  String get orgDashSave => 'Shrani';

  @override
  String get orgDashTypeMessage => 'Sporočilo';

  @override
  String orgDashStrobeRateSub(int hz) {
    return '$hz bliskov na sekundo';
  }

  @override
  String get orgDashTypeRaffle => 'Žrebanje';

  @override
  String get orgDashTypePoll => 'Anketa';

  @override
  String get orgDashEditInteraction => 'Uredi interakcijo';

  @override
  String get orgDashNewInteraction => 'Nova interakcija';

  @override
  String get orgDashName => 'Ime';

  @override
  String get orgDashRaffleName => 'Ime žrebanja';

  @override
  String get orgDashHowManyWinners => 'Koliko zmagovalcev';

  @override
  String get orgDashWriteMessage => 'Tukaj napiši sporočilo';

  @override
  String get orgDashQuestion => 'Vprašanje';

  @override
  String get orgDashPollQuestion => 'Vprašanje ankete';

  @override
  String get orgDashAnswers => 'Odgovori';

  @override
  String orgDashOptionN(int n) {
    return 'Možnost $n';
  }

  @override
  String get orgDashAddOption => 'Dodaj možnost';

  @override
  String get orgDashNoGuestsConnected => 'Ni povezanih gostov';

  @override
  String get orgDashReroll => 'Znova žrebaj';

  @override
  String get orgDashPickWinner => 'Izberi zmagovalca';

  @override
  String get orgDashSendToGuests => 'Pošlji gostom';

  @override
  String get orgDashResendPoll => 'Znova pošlji anketo';

  @override
  String get orgDashSendPoll => 'Pošlji anketo';

  @override
  String get orgDashStartingSoon => 'Kmalu se začne';

  @override
  String get orgDashApplyNow => 'Uporabi zdaj';

  @override
  String get orgDashTapBeat => 'TAPNI RITEM';

  @override
  String get orgDashInviteGuests => 'Povabi goste';

  @override
  String get orgDashInviteGuestsBody =>
      'Prosi goste, naj skenirajo QR kodo v aplikaciji Crowd.';

  @override
  String get orgDashChoose2Colors => 'Izberi 2 barvi';

  @override
  String get orgDashColorPickHint =>
      'Tapni mesto, nato izberi barvo s spodnje lestvice.';

  @override
  String orgDashColorN(int n) {
    return 'Barva $n';
  }

  @override
  String get orgDashNoNetwork => 'Ni omrežja – dogodka ni mogoče začeti';

  @override
  String orgDashReadyCapacity(int devices, String transport) {
    return 'Pripravljeno · do ~$devices naprav · $transport';
  }

  @override
  String get orgDashEnvCheck => 'Preverjanje okolja';

  @override
  String get orgDashEnvCheckBody =>
      'Preverjam, ali je tvoja naprava pripravljena za gostovanje';

  @override
  String get orgDashCannotStart => 'Ni mogoče začeti';

  @override
  String get orgDashEffectBasic => 'Osnovno';

  @override
  String get orgDashEffectPulse => 'Utrip';

  @override
  String get orgDashEffectFlow => 'Tok';

  @override
  String get orgDashEffectFlash => 'Blisk';

  @override
  String get orgDashEditPreset => 'Uredi prednastavitev';

  @override
  String get orgDashNewPreset => 'Nova prednastavitev';

  @override
  String get orgDashSaveChanges => 'Shrani spremembe';

  @override
  String get orgDashSavePreset => 'Shrani prednastavitev';

  @override
  String get orgDashBeatPad => 'Ritem ploščica';

  @override
  String get orgDashBeat => 'RITEM';

  @override
  String get orgDashBeatPadHint =>
      'Tapni za pošiljanje ritmičnega utripa vsem gostom';

  @override
  String get startupUpdateTitle => 'Potrebna posodobitev';

  @override
  String get startupUpdateBody =>
      'Za nadaljevanje posodobi Crowd na najnovejšo različico.';

  @override
  String get startupUpdateAction => 'Posodobil sem, nadaljuj';

  @override
  String get onboardingSlide1Title => 'Zvok,\nviden.';

  @override
  String get onboardingSlide1Tagline => 'Glasba, spremenjena v svetlobo.';

  @override
  String get onboardingSlide2Title => 'Čuti\nritem.';

  @override
  String get onboardingSlide2Tagline => 'V živo. Na napravi.';

  @override
  String get onboardingSlide3Title => 'Pripravljeno.';

  @override
  String get onboardingSlide3Tagline =>
      'Mi poslušamo. Nič ne zapusti tvojega telefona.';

  @override
  String get onboardingPhotoAck => 'Svetle utripajoče luči. S tem se strinjam.';

  @override
  String get onboardingGrantMic => 'Dovoli dostop do mikrofona';

  @override
  String get privacyResetTitle => 'Ponastavi učenje zvoka?';

  @override
  String get privacyResetBody =>
      'Aplikacija se po vsaki seji uči mikrofona tvojega telefona in akustike prizorišča. Ponastavitev vrne zaznavanje ritma na tovarniške nastavitve, učenje pa se začne znova ob naslednji seji.';

  @override
  String get privacyResetConfirm => 'Ponastavi';

  @override
  String get privacyResetDone =>
      'Učenje zvoka ponastavljeno na privzete vrednosti.';

  @override
  String get privacyHardwareHeader => 'Dovoljenja in uporaba strojne opreme';

  @override
  String get privacyMicTitle => 'Mikrofon';

  @override
  String get privacyMicBody =>
      'Analizira glasbo v realnem času za upravljanje svetlobnega šova. Vse ostane na tvoji napravi — zvok se nikoli ne snema, shranjuje ali pošilja nikamor.';

  @override
  String get privacyCameraTitle => 'Kamera';

  @override
  String get privacyCameraBody =>
      'Uporablja se samo za skeniranje QR kod pri pridružitvi skupini. Nobene fotografije ali videoposnetki se ne shranjujejo ali prenašajo.';

  @override
  String get privacyFlashTitle => 'Svetilka';

  @override
  String get privacyFlashBody =>
      'Aktivira se za vizualne učinke utripanja med potekom šova. Do nobenih podatkov se ne dostopa.';

  @override
  String get privacyNearbyTitle => 'Bližnje naprave in lokacija';

  @override
  String get privacyNearbyBody =>
      'Uporablja se za odkrivanje in neposredno povezovanje z bližnjimi telefoni v skupinskem načinu prek Wi-Fi Aware in Bluetooth — brez interneta ali usmerjevalnika. Na nekaterih različicah Androida je za skeniranje Bluetooth/Wi-Fi potrebno dovoljenje za lokacijo. Do tvoje dejanske lokacije se nikoli ne dostopa in se ne shranjuje.';

  @override
  String get privacyLocalNetTitle => 'Lokalno omrežje';

  @override
  String get privacyLocalNetBody =>
      'Skupinski način pošilja pakete za sinhronizacijo ritma (tempo, podatki o frekvenci) neposredno med telefoni v lokalnem omrežju. Nobeni osebni podatki niso vključeni. Promet nikoli ne doseže interneta.';

  @override
  String get privacyDataHeader => 'Podatki in analitika';

  @override
  String get privacyStorageTitle => 'Lokalno shranjevanje';

  @override
  String get privacyStorageBody =>
      'Na tvoji napravi se shranijo le nastavitve aplikacije (paleta, slog učinka). Nič se ne naloži na strežnik.';

  @override
  String get privacyAnalyticsTitle => 'Anonimna analitika (izbirno)';

  @override
  String get privacyAnalyticsBody =>
      'Če se spodaj prijaviš, se pošljejo anonimna poročila o sesutjih in dogodki uporabe za izboljšanje aplikacije. Vključeni niso nobeni osebni podatki, zvok ali identifikatorji naprave. Obdeluje PostHog (skladno z GDPR). Odjaviš se lahko kadar koli.';

  @override
  String get privacyNoAdsTitle => 'Brez oglasov, brez prodaje podatkov';

  @override
  String get privacyNoAdsBody =>
      'Crowd ne vsebuje oglasov ter nikoli ne prodaja ali deli podatkov s tretjimi osebami.';

  @override
  String get privacyRightsHeader => 'Tvoje pravice';

  @override
  String get privacyChildrenTitle => 'Zasebnost otrok';

  @override
  String get privacyChildrenBody =>
      'Od nobenega uporabnika se ne zbirajo osebni podatki, zato je aplikacija varna za vse starosti. Otrok, mlajših od 13 let, namerno ne ciljamo.';

  @override
  String get privacyDeletionTitle => 'Brisanje podatkov';

  @override
  String get privacyDeletionBody =>
      'Odstranitev aplikacije izbriše vse lokalne nastavitve. Če si se prijavil na analitiko, nam pošlji e-pošto za zahtevo izbrisa morebitnih povezanih zapisov.';

  @override
  String get privacyChoicesTitle => 'Tvoje izbire';

  @override
  String get privacyChoicesPart1 =>
      'Vsako dovoljenje lahko kadar koli prekličeš v svojih ';

  @override
  String get privacyChoicesLink => 'nastavitvah naprave';

  @override
  String get privacyChoicesPart2 =>
      '. Aplikacija deluje v samostojnem načinu brez dostopa do mikrofona.';

  @override
  String get privacyContactTitle => 'Stik';

  @override
  String get privacyContactBody =>
      'Vprašanja o tem pravilniku? Uporabi spodnji gumb za povratne informacije ali obišči crowdapp.live.';

  @override
  String get privacyMoreAt => 'Več na ';

  @override
  String get privacyHelpTitle => 'Pomagaj izboljšati Crowd';

  @override
  String get privacyHelpBody =>
      'Vklopi, da pomagaš izboljšati Crowd za vse. Deli le anonimna poročila o sesutjih in uporabi — nikoli tvojega zvoka, imena ali osebnih podatkov. Nadzor imaš ti: izklopiš lahko kadar koli.';

  @override
  String get privacyFeedbackButton =>
      'Prijavi napako ali pošlji povratne informacije';

  @override
  String get privacyResetAudioButton => 'Ponastavi učenje zvoka';

  @override
  String get audioLearningTitle => 'Učenje zvoka';

  @override
  String get audioLearningIntro =>
      'Crowd za prav ta telefon ustvari majhen, zaseben profil nastavitev, da luči vse bolj natančno sledijo ritmu, več ko aplikacijo uporabljaš.';

  @override
  String get audioLearningStatusActive => 'Učenje je aktivno';

  @override
  String get audioLearningStatusFresh => 'Učenje še ni zabeleženo';

  @override
  String audioLearningSessions(int count) {
    return 'Prilagojeno čez $count sej na tem telefonu';
  }

  @override
  String get audioLearningStatusFreshSub =>
      'Učenje se začne ob naslednjem šovu.';

  @override
  String get audioLearningStatSessionsLabel => 'sej';

  @override
  String get audioLearningStatTweaksLabel => 'prilagoditev';

  @override
  String get audioLearningStatLastLabel => 'nazadnje';

  @override
  String get audioLearningLastToday => 'danes';

  @override
  String get audioLearningLastYesterday => 'pred 1d';

  @override
  String audioLearningLastDaysAgo(int count) {
    return 'pred ${count}d';
  }

  @override
  String get audioLearningStatExplain =>
      'Vsak šov rahlo prilagodi nekaj zvočnih nastavitev. Več sej in prilagoditev pomeni tesnejše, bolj osebno ujemanje z ritmom na tem telefonu.';

  @override
  String get audioLearningWhatTitle => 'Kaj je to';

  @override
  String get audioLearningWhatBody =>
      'Mikrofon vsakega telefona sliši glasbo malce drugače. Crowd se nauči, kako se odziva tvoj, in temu prilagodi zaznavanje ritma — da je šov tesneje usklajen prav na tvoji napravi.';

  @override
  String get audioLearningHowTitle => 'Kako deluje';

  @override
  String get audioLearningHowBody =>
      'Po vsakem šovu Crowd pregleda, kako dobro so luči sledile glasbi, in nežno prilagodi svoje zvočne nastavitve. To se dogaja v celoti na tvojem telefonu — zvok se ne snema in ne shranjuje, nič se ne nalaga v oblak.';

  @override
  String get audioLearningWhenTitle => 'Kdaj ponastaviti';

  @override
  String get audioLearningWhenBody =>
      'Če luči kdaj delujejo neusklajeno z ritmom — na primer po uporabi v zelo drugačnem prostoru ali z novim ozvočenjem — ponastavi nastavitve, da počistiš naučeno in začneš znova.';

  @override
  String get audioLearningResetHeader => 'Ponastavi nastavitve';

  @override
  String get audioLearningResetWarn =>
      'To trajno počisti nastavitve, naučene na tem telefonu. Naslednjih nekaj šovov se bo učilo znova od začetka.';

  @override
  String get audioLearningResetCta => 'Ponastavi učenje zvoka';

  @override
  String get audioLearningResetConfirm => 'Da, ponastavi';

  @override
  String get audioLearningCancel => 'Prekliči';

  @override
  String get latencyCalTitle => 'Uskladitev zvočnika';

  @override
  String get latencyCalBody =>
      'Vsak telefon potrebuje trenutek, da sliši svoj zvočnik. Crowd lahko predvaja 12 kratkih preizkusnih tonov in izmeri ta zamik, da luči zadenejo točno na dobo. Naredi enkrat, v tihem prostoru in z glasnostjo predstavnosti navzgor.';

  @override
  String get latencyCalCta => 'Izmeri zamik';

  @override
  String latencyCalStored(int ms) {
    return 'Trenutni popravek: $ms ms';
  }

  @override
  String get latencyCalRunning => 'Poslušam … bodi tiho nekaj sekund.';

  @override
  String latencyCalResult(int ms) {
    return 'Izmerjen zamik: $ms ms';
  }

  @override
  String get latencyCalGood =>
      'Dobra meritev. Shrani jo za natančnejše ujemanje.';

  @override
  String get latencyCalNoisy =>
      'Toni so se vrnili neenakomerno, zato je meritev manj zanesljiva. V tišjem prostoru bo boljša – lahko pa jo vseeno shraniš.';

  @override
  String get latencyCalFailed =>
      'Preizkusnih tonov ni bilo slišati. Povečaj glasnost predstavnosti, položi telefon na mizo in poskusi znova.';

  @override
  String get latencyCalSave => 'Shrani';

  @override
  String get latencyCalSaveAnyway => 'Vseeno shrani';

  @override
  String get latencyCalClose => 'Zapri';

  @override
  String get latencyCalClear => 'Počisti meritev';

  @override
  String get privacyBetaHeader => 'Beta';

  @override
  String get privacyBetaTitle => 'Crowd je v beta različici';

  @override
  String get privacyBetaBody =>
      'Crowd je v beti — zgodnji različici, ki jo še aktivno razvijamo. Nekateri učinki ali povezave v skupinskem načinu morda še ne delujejo brezhibno in stvari se lahko med posodobitvami spremenijo. Če vklopiš »Pomagaj izboljšati Crowd«, deliš anonimna poročila o napakah in uporabi, da težave hitreje najdemo in odpravimo ter aplikacijo naredimo boljšo za vse. Zvok, ime ali karkoli, kar bi te identificiralo, se nikoli ne zbira.';

  @override
  String get settingsVersionDate => 'junij 2026';

  @override
  String get settingsSetup => 'Nastavitev';

  @override
  String get settingsColorPalette => 'Barvna paleta';

  @override
  String get settingsFlashNote =>
      'Bliskavica uporablja svetilko naprave — barve niso uporabljene';

  @override
  String get settingsEffectStyle => 'Slog učinka';

  @override
  String get settingsStarting => 'Zaganjanje…';

  @override
  String get settingsOnline => 'Na spletu';

  @override
  String get settingsInviteGuests => 'Povabi goste';

  @override
  String get settingsGroupMode => 'Skupinski način';

  @override
  String get settingsHostGroup => 'Gosti skupino';

  @override
  String get settingsJoinCode => 'Koda za pridružitev';

  @override
  String get settingsConfigureNameGuest => 'Nastavi ime in nastavitve gostov';

  @override
  String get settingsCustomColors => 'Barve po meri';

  @override
  String get settingsColor1 => 'Barva 1';

  @override
  String get settingsColor2 => 'Barva 2';

  @override
  String get settingsColorsMustDiffer => 'Izberi dve dovolj različni barvi';

  @override
  String get effectBasic => 'Osnovno';

  @override
  String get effectPulse => 'Utrip';

  @override
  String get effectFlow => 'Tok';

  @override
  String get effectFlash => 'Bliskavica';

  @override
  String get shareBody => 'Pridruži se mojemu svetlobnemu šovu Crowd!';

  @override
  String get shareSubject => 'Svetlobni šov Crowd';

  @override
  String get netWifi => 'Wi-Fi';

  @override
  String get netWifiBody =>
      'Vsak telefon se usklajuje prek tvojega Wi-Fi omrežja, zato celotna svetlobna predstava ostane popolnoma usklajena. Gostje se lahko pridružijo od koder koli v istem omrežju — brez interneta.';

  @override
  String get netNanTitle => 'Brez usmerjevalnika — neposredna sinhronizacija';

  @override
  String get netNanBody =>
      'Wi-Fi usmerjevalnik ni potreben — telefoni se povežejo neposredno med seboj. Deluje povsod, a doseg in število gostov sta bolj omejena.';

  @override
  String get netOfflineTitle => 'Brez omrežja';

  @override
  String get netOfflineBody =>
      'Omrežja ni bilo mogoče najti, zato te naprave drugi telefoni še ne vidijo. Na tej napravi lahko še vedno zaženeš samostojno svetlobno predstavo.';

  @override
  String get netHowLabel => 'Kako deluje';

  @override
  String get netImproveLabel => 'Poveži več';

  @override
  String get netNanImprove =>
      'Poveži vse telefone v isto Wi-Fi omrežje — tudi brez interneta — da dosežeš ves prostor in sprejmeš več gostov.';

  @override
  String get netOfflineImprove =>
      'Vklopi Wi-Fi in se poveži v omrežje, da se telefoni najdejo. V sistemu Android lahko gostiš bližnje telefone tudi z izklopljenim Wi-Fi.';

  @override
  String get capUpTo20 => 'Do 20 gostov';

  @override
  String get capUpTo8 => 'Do 8 gostov';

  @override
  String capUpToGuests(int count) {
    return 'Do $count gostov';
  }

  @override
  String get capSoloOnly => 'Samo samostojno';

  @override
  String get groupCapacity => 'Zmogljivost';

  @override
  String get netConnectingBest => 'Povezovanje z najboljšim omrežjem…';

  @override
  String get netWifiConnected => 'Wi-Fi povezan';

  @override
  String get netNoRouterP2p =>
      'Brez usmerjevalnika — neposredna sinhronizacija';

  @override
  String get netNoNetworkDetected => 'Omrežje ni zaznano';

  @override
  String get groupMaxGuests => 'Največ gostov';

  @override
  String groupConnected(int count) {
    return '$count povezanih';
  }

  @override
  String get groupLimitJoin => 'Omeji število pridruženih';

  @override
  String get groupSecurity => 'Varnost';

  @override
  String get groupPrivateEvent => 'Zasebni dogodek';

  @override
  String get groupPrivateDescOn => 'Pridružitev le prek QR ali kode';

  @override
  String get groupPrivateDescOff => 'Viden vsem v bližini';

  @override
  String get groupLockPin => 'Zakleni s PIN';

  @override
  String get groupLockPinDescOn => 'Gostje potrebujejo 4-mestni PIN';

  @override
  String get groupLockPinDescOff => 'Pridruži se lahko vsak s kodo';

  @override
  String get groupEnterPinError => 'Vnesi 4-mestni PIN';

  @override
  String get groupSetup => 'Nastavitev skupine';

  @override
  String get groupEventName => 'Ime dogodka';

  @override
  String get groupInvite => 'Povabi';

  @override
  String get groupShowQr => 'Pokaži QR kodo';

  @override
  String get groupShowQrDesc =>
      'Tapni za odpiranje — skeniraj za takojšnjo pridružitev';

  @override
  String get groupInviteFriends => 'Povabi prijatelje';

  @override
  String get groupInviteFriendsDesc =>
      'Skeniraj za pridružitev · tapni za deljenje';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Pridruževanje \"$ssid\" — tapni Pridruži se v sistemskem pozivu';
  }

  @override
  String get groupModeJoinTitle => 'Pridruži se skupini';

  @override
  String get groupModeSearchHint => 'Vnesi ime ali kodo skupine';

  @override
  String get groupModeNoWifiSearching =>
      'Brez Wi-Fi — neposredno iskanje bližnjih naprav';

  @override
  String get groupModeLiveEvents => 'Dogodki v živo';

  @override
  String get groupModeNoMatching => 'Ni ujemajočih se skupin';

  @override
  String get groupModeNoGroups => 'Ni najdenih skupin';

  @override
  String get groupModeTryDifferent => 'Poskusi drugo ime ali vnesi kodo';

  @override
  String get groupModePullRefresh =>
      'Povleci navzdol za osvežitev ali zgoraj vnesi kodo';

  @override
  String get groupModeHideSearch => 'Skrij iskanje';

  @override
  String get groupModeSearchScan => 'Iskanje ali skeniranje kode';

  @override
  String get qrScanTitle => 'Skeniraj QR kodo';

  @override
  String get qrScanHint => 'Usmeri proti QR kodi skupine';

  @override
  String get qrScanChecking => 'Preverjanje…';

  @override
  String get qrScanNotFound =>
      'Ta skupina ni aktivna — preveri kodo ali poskusi znova';

  @override
  String get qrScanTryAnyway => 'Vseeno poskusi';

  @override
  String get invalidQrTitle => 'Neveljavna QR koda';

  @override
  String get invalidQrBody =>
      'Ta koda ne pripada dogodku Crowd.\nSkeniraj QR kodo, posredovano na dogodku.';

  @override
  String get groupCardRecent => 'NEDAVNO';

  @override
  String get groupCardPrivate => 'ZASEBNO';

  @override
  String get eventNoNetworkBody =>
      'Brez omrežja — poveži se z istim Wi-Fi kot gostitelj ali drži telefone blizu za način brez povezave';

  @override
  String get eventErrWrongPin => 'Napačen PIN — poskusi znova';

  @override
  String get eventErrNotFound => 'Skupina ni najdena — preveri kodo';

  @override
  String get eventErrFull => 'Ta skupina je polna';

  @override
  String get eventErrLateJoin =>
      'Šov se je že začel — pozna pridružitev je onemogočena';

  @override
  String get eventErrQrOnly => 'Potrebna QR koda — skeniraj kodo na prizorišču';

  @override
  String get eventErrRejected =>
      'Pridružitev ni uspela — tapni Poveži za nov poskus';

  @override
  String get eventHostNotRespondingNearby =>
      'Gostitelj se ne odziva — premakni se bližje napravi gostitelja';

  @override
  String get eventHostNotRespondingWifi =>
      'Gostitelj se ne odziva — poskrbi, da sta oba telefona na istem Wi-Fi, ali ju drži blizu za način brez povezave';

  @override
  String get eventFlashWarning =>
      'Ta šov lahko vsebuje utripajoče luči. Ni primeren za fotosenzitivno epilepsijo.';

  @override
  String get eventJoiningByCode => 'Pridruževanje s kodo';

  @override
  String get eventPinRequired => 'Potreben PIN';

  @override
  String get eventEnterPin => 'Vnesi 4-mestni PIN';

  @override
  String get eventOrganizedBadge => 'ORGANIZIRAN DOGODEK';

  @override
  String eventMembersListening(String count) {
    return '$count posluša';
  }

  @override
  String get eventDetailConnection => 'Povezava';

  @override
  String get eventDetailGuests => 'Gostje';

  @override
  String get eventDetailAccess => 'Dostop';

  @override
  String get eventConnManualCode => 'Ročna koda';

  @override
  String get eventConnUnknown => 'Neznano';

  @override
  String get eventConnNearbyShort => 'V bližini';

  @override
  String get eventConnLimitedShort => 'Omejeno';

  @override
  String get eventConnTypeOnJoin => 'Vrsta povezave določena ob pridružitvi';

  @override
  String get eventConnTriesWifi =>
      'Aplikacija najprej poskusi Wi-Fi, nato bližnje naprave';

  @override
  String get eventConnUseJoinScreen =>
      'Za bolj gladko povezavo uporabi zaslon za pridružitev za samodejno odkrivanje prostora';

  @override
  String get eventConnNearby => 'V bližini (Wi-Fi Aware)';

  @override
  String get eventConnLimitedCapacity => 'Omejena zmogljivost';

  @override
  String get eventConnDirectDevice =>
      'Neposredno med napravami · brez usmerjevalnika';

  @override
  String get eventConnRange30 => 'Doseg do ~30 m · enako kot Wi-Fi';

  @override
  String get eventConnBestGroups30 => 'Najboljše za skupine do ~30 naprav';

  @override
  String get eventConnJoinSameWifi =>
      'Za do ~100 gostov se pridruži istemu omrežju Wi-Fi';

  @override
  String get eventConnKeepForeground => 'Med šovom imej aplikacijo v ospredju';

  @override
  String get eventConnWifiNetwork => 'Omrežje Wi-Fi';

  @override
  String get eventConnOptimal => 'Optimalno';

  @override
  String get eventConnSameLocalNet => 'Isto lokalno omrežje kot gostitelj';

  @override
  String get eventConnSupports100 => 'Podpira do ~100 gostov';

  @override
  String get eventConnBestSync => 'Najboljša kakovost sinhronizacije in doseg';

  @override
  String get eventConnCurrent => 'Trenutno';

  @override
  String get eventConnBestType =>
      'Uporabljaš najboljšo vrsto povezave. Med šovom imej aplikacijo v ospredju.';

  @override
  String get eventConnHowToImprove => 'Kako izboljšati';

  @override
  String get visSessionAutoClose =>
      'Seja se bo samodejno zaprla čez 5 minut (omejitev 4 h).';

  @override
  String get visHostNotFound => 'Gostitelj ni najden';

  @override
  String get visHostDisconnected => 'Gostitelj prekinjen';

  @override
  String get visSwipeToChange => 'Podrsaj za spremembo';

  @override
  String get visTapToExit => 'Tapni 3× za izhod';

  @override
  String get visBeatSyncQuestion => 'Kako dobro se je ujemal ritem?';

  @override
  String get visBeatSyncHelp => 'Pomaga nam izboljšati zaznavanje BPM';

  @override
  String get visFeedbackHint => 'Še kaj? (izbirno)';

  @override
  String get visPaused => 'Začasno ustavljeno';

  @override
  String get visUntilShowStarts => 'do začetka šova';

  @override
  String get visHostAdjusting => 'Gostitelj prilagaja nastavitve';

  @override
  String get visShowEnded => 'Šov končan';

  @override
  String get visStartingSoon => 'Začetek kmalu';

  @override
  String get visHostMayHaveLeft => 'Gostitelj je morda zapustil sejo.';

  @override
  String get visHostOffline => 'Niso povezani ali so se oddaljili.';

  @override
  String get visRaffleWinner => 'Zmagovalec';

  @override
  String get visIsWinner => 'je zmagovalec!';

  @override
  String get betaConfirmEnableTitle => 'Pomagaš izboljšati Crowd?';

  @override
  String get betaConfirmEnableBody =>
      'Tvoj telefon nam bo poslal anonimne podatke, kadar gre kaj narobe, in katere funkcije uporabljaš — da lahko odpravimo napake in izboljšamo, kako luči sledijo glasbi. Nikoli ne slišimo tvojega zvoka in ne vemo, kdo si.';

  @override
  String get betaConfirmDisableTitle => 'Nehaš deliti?';

  @override
  String get betaConfirmDisableBody =>
      'Tvoj telefon ne bo več pošiljal ničesar. To je čisto v redu — znova lahko vklopiš, kadar koli želiš.';

  @override
  String get betaConfirmEnableCta => 'Ja, pomagam';

  @override
  String get betaConfirmDisableCta => 'Izklopi';

  @override
  String get betaPointHelp =>
      'Preizkušaš zgodnjo različico — in pomagaš jo oblikovati';

  @override
  String get betaPointData => 'Deli le anonimna poročila o sesutjih in uporabi';

  @override
  String get betaPointPrivate => 'Nikoli tvoj zvok, ime ali karkoli osebnega';

  @override
  String get audioLearningStatMatchLabel => 'ujemanje';

  @override
  String get netWifiImprove =>
      'Naj bodo vsi telefoni v istem Wi-Fi omrežju in blizu usmerjevalnika — tako ostane največ gostov popolnoma usklajenih.';

  @override
  String get netKeepStrongLabel => 'Ohrani močno';

  @override
  String get introHostTitle => 'Ti si gostitelj';

  @override
  String get introGuestTitle => 'Notri si';

  @override
  String get introSwipeEffect => 'Podrsni levo ali desno za menjavo efekta';

  @override
  String get introTapExit => '3-krat pritisni na zaslon za izhod';

  @override
  String get introTapToStart => 'Pritisni kamorkoli za začetek';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

  @override
  String get buildUnidentifiedBanner =>
      'Paket ni prepoznan — telemetrija je IZKLOPLJENA';
}

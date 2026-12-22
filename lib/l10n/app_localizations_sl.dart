// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Slovenian (`sl`).
class AppLocalizationsSl extends AppLocalizations {
  AppLocalizationsSl([String locale = 'sl']) : super(locale);

  @override
  String get homeStartTitle => 'Začni šov';

  @override
  String get homeStartSubtitle => 'Spremeni glasbo v barvo';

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
  String get actionStartShow => 'Začni svetlobni šov';

  @override
  String get actionReconnect => 'Ponovno poveži';

  @override
  String get actionConnect => 'Poveži';

  @override
  String get actionGoBack => 'Nazaj';

  @override
  String get actionDismiss => 'Zapri';

  @override
  String get micAccessNeeded => 'Potreben je dostop do mikrofona';

  @override
  String get micAllow => 'Dovoli mikrofon';

  @override
  String get startupUpdateTitle => 'Potrebna posodobitev';

  @override
  String get startupUpdateBody =>
      'Za nadaljevanje posodobi Crowd na najnovejšo različico.';

  @override
  String get introMicNote =>
      'Crowd mikrofon uporablja samo, da sliši ritem. Zvok se nikoli ne snema ne pošilja.';

  @override
  String get introFlashNotice =>
      'Močne utripajoče luči — pri občutljivosti na svetlobo ravnaj previdno.';

  @override
  String get privacyResetTitle => 'Ponastavi učenje zvoka?';

  @override
  String get privacyResetDone =>
      'Učenje zvoka ponastavljeno na privzete vrednosti.';

  @override
  String get audioLearningTitle => 'Prilagojeno telefonu';

  @override
  String get audioLearningResetWarn =>
      'To trajno počisti nastavitve, naučene na tem telefonu. Naslednjih nekaj šovov se bo učilo znova od začetka.';

  @override
  String get audioLearningResetCta => 'Ponastavi podatke';

  @override
  String get audioLearningResetConfirm => 'Da, ponastavi';

  @override
  String get audioLearningCancel => 'Prekliči';

  @override
  String get latencyCalTitle => 'Zamik zvočnika';

  @override
  String get latencyCalCta => 'Izmeri';

  @override
  String get latencyCalRunning => 'Poslušam … bodi tiho nekaj sekund.';

  @override
  String get latencyCalNoisy => 'Preveč hrupa v ozadju — ni shranjeno.';

  @override
  String get latencyCalFailed => 'Meritev ni uspela — poskusi znova.';

  @override
  String get settingsSetup => 'Tvoj šov';

  @override
  String get settingsColorPalette => 'Barvna paleta';

  @override
  String get settingsFlashNote => 'Uporablja svetilko, brez barv';

  @override
  String get settingsEffectStyle => 'Slog učinka';

  @override
  String get settingsOnline => 'V živo';

  @override
  String get settingsInviteGuests => 'Povabi goste';

  @override
  String get settingsGroupMode => 'Gostje';

  @override
  String groupPhonesJoined(int count) {
    return '$count pridruženih';
  }

  @override
  String get paletteCustom => 'Po meri';

  @override
  String get settingsEditShow => 'Uredi šov';

  @override
  String get settingsShowIcon => 'Ikona';

  @override
  String get settingsShowIconHint => 'Tapni ikono za novo';

  @override
  String get settingsCustomColors => 'Paleta po meri';

  @override
  String get settingsColor1 => 'Barva 1';

  @override
  String get settingsColor2 => 'Barva 2';

  @override
  String get settingsSwapColors => 'Zamenjaj barvi';

  @override
  String get settingsLightness => 'Svetlost';

  @override
  String get settingsAutoContrast => 'Avto kontrast';

  @override
  String get settingsCvdWarning => 'Nizek kontrast za barvno slepoto';

  @override
  String get settingsCvdFix => 'Prilagodi';

  @override
  String get effectBasic => 'Osnovno';

  @override
  String get effectPulse => 'Utrip';

  @override
  String get effectFlow => 'Tok';

  @override
  String get effectFlash => 'Bliskavica';

  @override
  String get netConnectingBest => 'Povezovanje z najboljšim omrežjem…';

  @override
  String get groupPrivateDescOn => 'Pridružitev le prek QR';

  @override
  String get groupEventName => 'Ime šova';

  @override
  String get groupInvite => 'Povabi';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Pridruževanje \"$ssid\" — tapni Pridruži se v sistemskem pozivu';
  }

  @override
  String get qrScanTitle => 'Skeniraj QR kodo';

  @override
  String get qrScanHint => 'Usmeri proti QR kodi skupine';

  @override
  String get invalidQrTitle => 'Neveljavna QR koda';

  @override
  String get invalidQrBody =>
      'Ta koda ne pripada dogodku Crowd.\nSkeniraj QR kodo, posredovano na dogodku.';

  @override
  String get eventNoNetworkBody =>
      'Brez omrežja — poveži se z istim Wi-Fi kot gostitelj ali drži telefone blizu za način brez povezave';

  @override
  String get eventErrNotFound => 'Skupina ni najdena — skeniraj QR ponovno';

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
  String get visSessionAutoClose =>
      'Seja se bo samodejno zaprla čez 5 minut (omejitev 4 h).';

  @override
  String get visHostNotFound => 'Gostitelj ni najden';

  @override
  String get visHostDisconnected => 'Povezava z gostiteljem prekinjena';

  @override
  String get visTapToExit => 'Tapni 3× za izhod';

  @override
  String get visLightTooWarm => 'Telefon je pretopel. Luč se vrne sama.';

  @override
  String get visTapForStatus => 'Tapni 2× za stanje in izhod';

  @override
  String get visHoldToExit => 'Pridrži za izhod';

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
  String get visHostOffline => 'Ni povezan ali se je oddaljil.';

  @override
  String get visNoAudio => 'Ni zvoka';

  @override
  String get visNoAudioBlocked =>
      'Mikrofon je blokiran. Vklopi ga v Nastavitvah.';

  @override
  String get visNoAudioPermission => 'Potrebno je dovoljenje za mikrofon.';

  @override
  String get visNoAudioMicBusy => 'Mikrofon uporablja druga aplikacija.';

  @override
  String get visNoAudioPlayMusic =>
      'Predvajaj glasbo v bližini ali se približaj zvočniku.';

  @override
  String get visNoAudioTapHide => 'Tapni, da skriješ do konca šova';

  @override
  String get visNoAudioTapRetry => 'Tapni za ponovni poskus';

  @override
  String get visNoAudioTapAllow => 'Tapni, da dovoliš mikrofon';

  @override
  String get visNoAudioTapSettings => 'Tapni, da odpreš Nastavitve';

  @override
  String get betaConfirmEnableTitle => 'Pomagaš izboljšati Crowd?';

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
  String get betaPointData => 'Statistika izboljša zaznavanje ritma';

  @override
  String get betaPointPrivate => 'Nikoli tvoj zvok, ime ali lokacija';

  @override
  String get introHostTitle => 'Ti si gostitelj';

  @override
  String get introGuestTitle => 'Notri si';

  @override
  String get introTapExit => 'Dvakrat tapni zaslon za stanje in izhod';

  @override
  String get introTapToStart => 'Tapni kamor koli za začetek';

  @override
  String get buildUnidentifiedBanner =>
      'Paket ni prepoznan — telemetrija je IZKLOPLJENA';

  @override
  String get audioAdvanced => 'Napredno';

  @override
  String audioFactAccuracyMs(int ms) {
    return '±$ms ms';
  }

  @override
  String audioFactTweaksN(int count) {
    return '$count prilagojenih nastavitev';
  }

  @override
  String get audioFactLock => 'Luči na ritem';

  @override
  String get audioLockGood => 'Odlično';

  @override
  String get audioLockFair => 'V redu';

  @override
  String get audioLockWeak => 'Nestabilno';

  @override
  String get audioFactsDetail => 'Podrobnosti meritve';

  @override
  String get audioDetailTones => 'Slišani testni toni';

  @override
  String get audioDetailRoom => 'Prostor med meritvijo';

  @override
  String get audioDetailReported => 'Telefon je poročal';

  @override
  String get audioDetailMeasured => 'Dejansko izmerjeno';

  @override
  String get audioLockNone => 'Še ni šova';

  @override
  String get audioLockHintNone => 'Pokaže, kako je šlo na zadnjem šovu.';

  @override
  String get audioLockHintWeak =>
      'Približaj se zvočniku ali daj glasbo glasneje.';

  @override
  String get audioTimingDone => 'Popravljeno';

  @override
  String get audioTimingHintNone => 'Pritisni Izmeri, če luči zamujajo.';

  @override
  String get audioTimingHintDone => 'Luči so zamaknjene, da padejo na ritem.';

  @override
  String get audioLearningHint => 'Crowd se po vsakem šovu malo prilagodi.';

  @override
  String get audioDetailCorrection => 'Popravek zamika';

  @override
  String get audioDetailScore => 'Ocena ritma, zadnji šov';

  @override
  String get audioDetailQuiet => 'dovolj tiho';

  @override
  String get audioDetailLoud => 'preveč hrupa';

  @override
  String get audioWhatMeasure =>
      'Izmeri predvaja nekaj testnih tonov in odpravi zamik zvočnika.';

  @override
  String get latencyCalOk => 'Meritev je uspela.';

  @override
  String get latencyCalFailHeadset =>
      'Odklopi slušalke — potreben je zvočnik telefona.';

  @override
  String get latencyCalFailMusic => 'Ustavi glasbo na tem telefonu.';

  @override
  String get latencyCalFailVolume => 'Povečaj glasnost medijev.';

  @override
  String get latencyCalFailNoise => 'Tu je preveč hrupa — izmeri v tišini.';

  @override
  String get latencyCalFailNoSignal =>
      'Mikrofon ni slišal zvočnika — vklopi zvok ali odkrij telefon.';

  @override
  String get latencyCalFailMic => 'Mikrofon uporablja druga aplikacija.';

  @override
  String get latencyCalFailShow => 'Najprej ustavi svetlobno predstavo.';

  @override
  String get feedbackSend => 'Pošlji';

  @override
  String get feedbackHint => 'Opiši težavo ali svojo idejo …';

  @override
  String get feedbackContactHint => 'E-pošta (neobvezno)';

  @override
  String get homeHeadline => 'En utrip.\nVse luči.';

  @override
  String get homeNearbyFind => 'Poišči šove v bližini';

  @override
  String get homeNearbyFindMeta => 'Tapni za iskanje';

  @override
  String get homeNearbyNone => 'Ni šovov v bližini';

  @override
  String get homeNearbyChoose => 'Tapni za izbiro';

  @override
  String get homeNearbyOffline => 'Ni omrežja';

  @override
  String get homeNearbyOfflineMeta => 'Vklopi Wi-Fi za iskanje šovov';

  @override
  String get nearbySheetTitle => 'Šovi v bližini';

  @override
  String get homeTileFeedback => 'Odziv';

  @override
  String get homeTileAudio => 'Zvok';

  @override
  String get homeTileSettings => 'Nastavitve';

  @override
  String get homeTileFollow => 'Sledi nam';

  @override
  String get settingsDeleteData => 'Izbriši moje podatke';

  @override
  String get settingsBetaTitle => 'Pomagaj izboljšati Crowd';

  @override
  String get settingsBetaBody =>
      'Anonimni podatki iz tvojih šovov nam pomagajo izboljšati Crowd.';

  @override
  String get settingsBetaNote =>
      'Zvoka nikoli ne snemamo. Podatki so shranjeni pod naključno oznako, ne pod tvojim imenom. Izklopiš lahko kadar koli.';

  @override
  String get settingsSectionShow => 'Svetlobni šov';

  @override
  String get settingsSectionGeneral => 'Splošno';

  @override
  String get settingsDeleteBody =>
      'Trajno izbriše anonimne dnevnike sej in sesutij, povezane s tem telefonom, ter izklopi deljenje.';

  @override
  String get settingsDeleteConfirmCta => 'Trajno izbriši';

  @override
  String get settingsDeleteSuccess => 'Tvoji podatki so izbrisani.';

  @override
  String get settingsDeleteFailed =>
      'Brisanje trenutno ni uspelo. Preveri povezavo in poskusi znova.';

  @override
  String get homeTileWebsite => 'Spletna stran';

  @override
  String get settingsLanguage => 'Jezik';

  @override
  String get settingsTerms => 'Pogoji uporabe';

  @override
  String get settingsLicenses => 'Licence';

  @override
  String get settingsAbout => 'O aplikaciji';

  @override
  String get aboutTagline => 'Vsak telefon postane del svetlobne predstave.';

  @override
  String get aboutPrivacy => 'Politika zasebnosti';

  @override
  String get aboutLicences => 'Odprtokodne licence';

  @override
  String get aboutContact => 'Kontakt';

  @override
  String get aboutEmail => 'E-pošta';

  @override
  String get aboutEmailCopied => 'E-poštni naslov kopiran';

  @override
  String get settingsMusicBrightness => 'Svetlost sledi glasbi';

  @override
  String get feedbackErrorNetwork =>
      'Pošiljanje ni uspelo — preveri povezavo in poskusi znova.';

  @override
  String get feedbackErrorDetail => 'Dodaj še malo podrobnosti.';

  @override
  String get betaPointFix => 'Poročila o sesutjih pohitrijo popravke';

  @override
  String get betaPointOff => 'Izklopiš lahko kadar koli';

  @override
  String get reportIntro => 'Si našel napako ali imaš idejo? Povej nam.';

  @override
  String get reportSentBody => 'Tvoja povratna informacija je na poti. Hvala!';

  @override
  String get reportSentTitle => 'Poslano';

  @override
  String get reportDone => 'Končano';

  @override
  String get audioIntro => 'Kako dobro luči sledijo glasbi na tem telefonu.';

  @override
  String get audioPageTitle => 'Zvok telefona';

  @override
  String get audioResetTitle => 'Ponastaviti zvočne podatke?';

  @override
  String get audioResetConfirm => 'Ponastavi';

  @override
  String get audioShowsTitle => 'Dosedanji šovi';

  @override
  String get audioShowsHint => 'Crowd se po vsakem šovu malo bolj prilagodi.';

  @override
  String get audioResetBody =>
      'Izbriše, kar se je naučil ta telefon. Že poslani podatki ostanejo; izbrišeš jih v Nastavitvah.';

  @override
  String get audioMeasureTitle => 'Izmeri zamik zvočnika';

  @override
  String get audioMeasureBody =>
      'Predvaja nekaj klikov in izmeri zamik zvočnika. Potrebuje tiho sobo, brez slušalk in glasbe.';

  @override
  String get audioMeasureStart => 'Začni';

  @override
  String get audioAdvPhone => 'Telefon';

  @override
  String get audioAdvModel => 'Model';

  @override
  String get audioAdvMic => 'Mikrofon';

  @override
  String get audioAdvScreen => 'Zaslon';

  @override
  String get audioAdvClass => 'Zmogljivost';

  @override
  String get audioStatusNone => 'Še ne';

  @override
  String get audioTimingNone => 'Ni izmerjeno';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count naprav',
      few: '$count naprave',
      two: '$count napravi',
      one: '$count naprava',
    );
    return '$_temp0';
  }

  @override
  String audioStatusLearned(int count) {
    return 'Po $count šovih';
  }

  @override
  String audioTimingMs(int ms) {
    return '$ms ms';
  }

  @override
  String get groupPublicLabel => 'Skupinski šov';

  @override
  String get groupPublicOnSub =>
      'Telefoni v bližini ga vidijo in se lahko pridružijo';

  @override
  String get groupInvertLabel => 'Polovica obratno';

  @override
  String get groupInvertOffSub => 'Vsi telefoni svetijo enako';

  @override
  String get groupInvertOnSub => 'Pol telefonov sveti v drugi barvi';

  @override
  String groupPhonesJoinedOf(int count, int max) {
    return '$count/$max pridruženih';
  }

  @override
  String get netConnectionTitle => 'Povezava';

  @override
  String get netTierChecking => 'Preverjam …';

  @override
  String get netTierExcellent => 'Odlično';

  @override
  String get netTierGood => 'Dobro';

  @override
  String get netTierPoor => 'Šibko';

  @override
  String get netTierOffline => 'Ni povezave';

  @override
  String netTierCapacity(int max) {
    return 'Do $max gostov';
  }

  @override
  String netExplainExcellent(int max) {
    return 'Povezava je odlična: telefoni na istem omrežju se najdejo sami, zato se lahko pridruži do $max gostov.';
  }

  @override
  String get netDoExcellent =>
      'Vsi naj bodo na istem omrežju, čim bližje usmerjevalniku. Bližje ko so telefoni, bolj stabilno je.';

  @override
  String netExplainGood(int max) {
    return 'Povezava je dobra: telefoni Android v bližini se povežejo neposredno, brez omrežja. Telefon drži le omejeno število neposrednih povezav, zato se lahko pridruži do $max gostov.';
  }

  @override
  String netExplainPoor(int max) {
    return 'Povezava je šibka: telefoni Android v bližini se povežejo neposredno, a počasi, z vsakim dodatnim telefonom pa še počasneje. Zato se lahko pridruži do $max gostov.';
  }

  @override
  String get netDoLink =>
      'Za več gostov naj bodo vsi telefoni na istem omrežju. Telefoni naj bodo čim bližje skupaj.';

  @override
  String get netExplainOfflineIos =>
      'Ta iPhone zdaj ne najde drugih telefonov, zato se nihče ne more pridružiti. Šov na tem telefonu vseeno deluje.';

  @override
  String get netDoOfflineIos =>
      'Vse telefone poveži na isto omrežje: doma, v lokalu ali na dostopni točki enega telefona.';

  @override
  String get netExplainOfflineAndroid =>
      'Ta telefon zdaj ne najde drugih telefonov, zato se nihče ne more pridružiti. Šov na tem telefonu vseeno deluje.';

  @override
  String get netDoOfflineAndroid =>
      'Če vidiš gumb Vklopi, ga tapni in prižgi stikalo; z ničemer se ti ni treba povezati. Sicer naj bodo vsi telefoni na istem omrežju.';

  @override
  String get netImproveTitle => 'Kako izboljšati';

  @override
  String get netHeadChecking => 'Preverjam povezavo …';

  @override
  String get netHeadExcellent => 'Odlična povezava';

  @override
  String get netHeadGood => 'Dobra povezava';

  @override
  String get netHeadPoor => 'Šibka povezava';

  @override
  String get netHeadOffline => 'Ni povezave';

  @override
  String get eventErrNanWifiOff =>
      'Vklopi Wi-Fi za neposredno sinhronizacijo (usmerjevalnik ni potreben).';

  @override
  String get eventErrHotspotUnavailable =>
      'Ni mogoče ustvariti točke za goste brez Wi-Fi. Vklopi Wi-Fi (usmerjevalnik ni potreben) in poskusi znova.';

  @override
  String get startupUpdateOpenStore => 'Posodobi zdaj';

  @override
  String get permissionCameraTitle => 'Potreben dostop do kamere';

  @override
  String get permissionCameraBody =>
      'Crowd potrebuje dostop do kamere za skeniranje QR kod dogodkov. Omogoči ga v Nastavitvah.';

  @override
  String get permissionNearbyTitle => 'Potrebne bližnje naprave';

  @override
  String get permissionNearbyBody =>
      'Crowd uporablja bližnje naprave in Bluetooth za iskanje ter sinhronizacijo s telefoni v bližini. Omogoči to v Nastavitvah.';

  @override
  String get actionOpenSettings => 'Odpri nastavitve';

  @override
  String get settingsFlashComfort =>
      'Udobni način je vklopljen, zato se Flash predvaja kot Basic.';

  @override
  String get settingsFlashNoHardware => 'Ta naprava nima svetilke';

  @override
  String get errorSurfaceTitle => 'Nekaj se je ustavilo';

  @override
  String get errorSurfaceBody => 'Vrni se nazaj ali znova odpri Crowd.';

  @override
  String get connFixRadioTitle => 'Naj te drugi telefoni najdejo';

  @override
  String get connFixRadioBody =>
      'Tapni Vklopi in v oknu, ki se odpre, prižgi stikalo. Ničesar drugega ni treba izbrati.';

  @override
  String get connFixRadioAction => 'Vklopi';

  @override
  String get actionNotNow => 'Ne zdaj';

  @override
  String get connFixSameTitle => 'Telefoni se še ne vidijo';

  @override
  String get connFixSameBody =>
      'Vsi telefoni naj bodo na istem omrežju: doma, v lokalu, ali pa na enem telefonu prižgi dostopno točko in se nanjo poveži z ostalimi.';

  @override
  String get connFixSameBodyIos =>
      'iPhone najde druge telefone samo prek skupnega omrežja. Na vseh telefonih odpri Nastavitve in izberi isto: doma, v lokalu ali dostopno točko enega telefona.';

  @override
  String get dndPromptTitle => 'Brez motenj med šovom';

  @override
  String get dndPromptBody =>
      'Crowd lahko med šovom utiša klice in obvestila ter jih potem spet vklopi. Tapni Dovoli in v seznamu vklopi Crowd.';

  @override
  String get dndPromptAllow => 'Dovoli';

  @override
  String get homeNearbyNoPhones => 'Ne vidim drugih telefonov';

  @override
  String get homeNearbyHowTo => 'Tapni za navodilo';

  @override
  String get betaConfirmEnableBody =>
      'Tvoj telefon nam bo poslal anonimne podatke, kadar gre kaj narobe, in katere funkcije uporabljaš — da lahko odpravimo napake in izboljšamo, kako luči sledijo glasbi. Nikoli ne slišimo tvojega zvoka in ne vemo, kdo si.';

  @override
  String get notifReminderTitle => 'Crowd.';

  @override
  String get notifReminderBody1 => 'Nocojšnja množica rabi luč.';

  @override
  String get notifReminderBody2 => 'En utrip. Vse luči.';

  @override
  String get notifReminderBody3 => 'Greš nocoj ven? Vzemi luči s sabo.';

  @override
  String get notifChannelName => 'Dnevni opomnik';

  @override
  String get notifChannelDesc =>
      'Kratek večerni opomnik pred nocojšnjim šovom.';

  @override
  String get iosShowDndTip =>
      'Vklopi **Ne moti** ali **letalski način**, da obvestila ne motijo šova.';

  @override
  String get preJoinCta => 'Pridruži se šovu';

  @override
  String get hostLeaveTitle => 'Šov še vedno teče';

  @override
  String hostLeaveBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Povezanih je $count gostov.',
      few: 'Povezani so $count gostje.',
      two: 'Povezana sta 2 gosta.',
      one: 'Povezan je 1 gost.',
    );
    return '$_temp0';
  }

  @override
  String get hostLeaveKeepLive => 'Ohrani v ozadju';

  @override
  String get hostLeaveEndShow => 'Zaključi šov';

  @override
  String get guestLimitTitle => 'Omejitev gostov';

  @override
  String guestLimitSub(int max) {
    return 'Varna meja za to povezavo: do $max gostov.';
  }

  @override
  String get homeReturnToShow => 'Vrni se v svoj šov';

  @override
  String get homeNearbyNoneCalm => 'Še brez šovov';

  @override
  String homeNearbyRejoin(String name) {
    return 'Nazaj v $name';
  }

  @override
  String get homeNearbyRejoinMeta => 'Tapni za vrnitev';

  @override
  String homeNearbyManyCount(int count) {
    return '$count šovi v bližini';
  }

  @override
  String get shareLink => 'Deli povezavo';

  @override
  String defaultEventName(String code) {
    return 'Zabava $code';
  }

  @override
  String get settingsSafety => 'Udobni način';

  @override
  String get settingsTorch => 'Dovoli svetilko';

  @override
  String get settingsBetaPoint1 => 'Boljša zaznava ritma';

  @override
  String get settingsBetaPoint2 => 'Bolj gladke luči na vsakem telefonu';

  @override
  String get settingsBetaPoint3 => 'Manj zrušitev';

  @override
  String get settingsBetaNever =>
      '* Nikoli se ne pošlje: zvok, osebni podatki ali lokacija.';

  @override
  String get safetyIntro => 'Prilagodi šov svojemu počutju.';

  @override
  String get carefulTitle => 'Vklopi udobni način';

  @override
  String get carefulBody => 'Brez Flasha in svetilke, mirnejše menjave barv.';

  @override
  String get safetyNotSafe =>
      'Utripajoča svetloba lahko pri nekaterih sproži epileptični napad, tudi v tem načinu.';

  @override
  String get safetyUnwell =>
      'Če so se ti napadi že kdaj zgodili, se pred uporabo posvetuj z zdravnikom. Če se ti zvrti ali ti postane slabo, prenehaj in umakni pogled.';

  @override
  String get homeNearbyWaiting => 'Čakam na šov';

  @override
  String get homeNearbyWaitingMeta => 'Prikaže se kar sam';

  @override
  String get demoShowNoConnect =>
      'To je demo šov, tukaj se ni na kaj povezati.';

  @override
  String get homeNearbyTitle => 'Pridruži se šovu';

  @override
  String get homeNearbyNoneYet => 'Še nobenega v bližini';

  @override
  String homeNearbyManyShort(int count) {
    return '$count v bližini';
  }

  @override
  String get comfortLightTitle => 'Mehkejša svetloba';

  @override
  String get comfortLightBody => 'Zaslon je temnejši in toplejši';

  @override
  String get comfortMotionTitle => 'Brez gibljivih vzorcev';

  @override
  String get comfortMotionBody => 'Mirna barva namesto obročev in valov';

  @override
  String get comfortColoursTitle => 'Razločnejše barve';

  @override
  String get comfortColoursBody => 'Barve, ki jih zlahka ločiš';
}

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Croatian (`hr`).
class AppLocalizationsHr extends AppLocalizations {
  AppLocalizationsHr([String locale = 'hr']) : super(locale);

  @override
  String get homeStartTitle => 'Pokreni show';

  @override
  String get homeStartSubtitle => 'Pretvori glazbu u boju';

  @override
  String get betaSkip => 'Kasnije';

  @override
  String get actionCancel => 'Odustani';

  @override
  String get actionApply => 'Primijeni';

  @override
  String get actionDone => 'Gotovo';

  @override
  String get actionExit => 'Izlaz';

  @override
  String get actionGotIt => 'Razumijem';

  @override
  String get actionStartShow => 'Pokreni svjetlosnu predstavu';

  @override
  String get actionReconnect => 'Ponovno se poveži';

  @override
  String get actionConnect => 'Poveži se';

  @override
  String get actionGoBack => 'Natrag';

  @override
  String get actionDismiss => 'Zatvori';

  @override
  String get micAccessNeeded => 'Potreban je pristup mikrofonu';

  @override
  String get micAllow => 'Dopusti mikrofon';

  @override
  String get startupUpdateTitle => 'Potrebno je ažuriranje';

  @override
  String get startupUpdateBody =>
      'Ažuriraj Crowd na najnoviju verziju za nastavak.';

  @override
  String get introMicNote =>
      'Crowd koristi mikrofon samo da čuje ritam. Zvuk se nikad ne snima ni ne šalje.';

  @override
  String get introFlashNotice =>
      'Jaka treperava svjetla — budi oprezan ako si osjetljiv na svjetlo.';

  @override
  String get privacyResetTitle => 'Poništiti učenje zvuka?';

  @override
  String get privacyResetDone => 'Učenje zvuka vraćeno na zadane postavke.';

  @override
  String get audioLearningTitle => 'Prilagođeno telefonu';

  @override
  String get audioLearningResetWarn =>
      'Ovo trajno briše ugađanje naučeno na ovom telefonu. Tvoje sljedeće predstave učit će iznova od nule.';

  @override
  String get audioLearningResetCta => 'Poništi podatke';

  @override
  String get audioLearningResetConfirm => 'Da, resetiraj ugađanje';

  @override
  String get audioLearningCancel => 'Odustani';

  @override
  String get latencyCalTitle => 'Kašnjenje zvučnika';

  @override
  String get latencyCalCta => 'Izmjeri';

  @override
  String get latencyCalRunning => 'Slušam… budi tiho nekoliko sekundi.';

  @override
  String get latencyCalNoisy => 'Previše buke u pozadini — nije spremljeno.';

  @override
  String get latencyCalFailed => 'Mjerenje nije uspjelo — pokušaj ponovno.';

  @override
  String get settingsSetup => 'Tvoj show';

  @override
  String get settingsColorPalette => 'Paleta boja';

  @override
  String get settingsFlashNote => 'Koristi svjetiljku, bez boja';

  @override
  String get settingsEffectStyle => 'Stil efekta';

  @override
  String get settingsOnline => 'Uživo';

  @override
  String get settingsInviteGuests => 'Pozovi goste';

  @override
  String get settingsGroupMode => 'Gosti';

  @override
  String groupPhonesJoined(int count) {
    return '$count pridruženih';
  }

  @override
  String get paletteCustom => 'Prilagođeno';

  @override
  String get settingsEditShow => 'Uredi predstavu';

  @override
  String get settingsShowIcon => 'Ikona';

  @override
  String get settingsShowIconHint => 'Dodirni ikonu za novu';

  @override
  String get settingsCustomColors => 'Prilagođena paleta';

  @override
  String get settingsColor1 => 'Boja 1';

  @override
  String get settingsColor2 => 'Boja 2';

  @override
  String get settingsSwapColors => 'Zamijeni boje';

  @override
  String get settingsLightness => 'Svjetlina';

  @override
  String get settingsAutoContrast => 'Auto kontrast';

  @override
  String get settingsCvdWarning => 'Nizak kontrast za daltonizam';

  @override
  String get settingsCvdFix => 'Prilagodi';

  @override
  String get effectBasic => 'Osnovno';

  @override
  String get effectPulse => 'Puls';

  @override
  String get effectFlow => 'Tok';

  @override
  String get effectFlash => 'Bljesak';

  @override
  String get netConnectingBest => 'Povezivanje na najbolju mrežu…';

  @override
  String get groupPrivateDescOn => 'Pridruživanje samo putem QR koda';

  @override
  String get groupEventName => 'Naziv nastupa';

  @override
  String get groupInvite => 'Pozovi';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Pridruživanje mreži \"$ssid\" — dodirni Pridruži se na sistemskom upitu';
  }

  @override
  String get qrScanTitle => 'Skeniraj QR kôd';

  @override
  String get qrScanHint => 'Usmjeri na QR kôd grupe';

  @override
  String get invalidQrTitle => 'Nevažeći QR kôd';

  @override
  String get invalidQrBody =>
      'Ovaj kôd ne pripada Crowd događaju.\nSkeniraj QR kôd dostupan na događaju.';

  @override
  String get eventNoNetworkBody =>
      'Bez mreže — poveži se na isti Wi-Fi kao domaćin ili drži telefone blizu za rad bez interneta';

  @override
  String get eventErrNotFound => 'Grupa nije pronađena — ponovno skeniraj QR';

  @override
  String get eventErrFull => 'Ova grupa je puna';

  @override
  String get eventErrLateJoin =>
      'Predstava je već počela — naknadno pridruživanje je onemogućeno';

  @override
  String get eventErrQrOnly => 'Potreban je QR kôd — skeniraj kôd na lokaciji';

  @override
  String get eventErrRejected =>
      'Pridruživanje nije uspjelo — dodirni Poveži se za ponovni pokušaj';

  @override
  String get eventHostNotRespondingNearby =>
      'Domaćin ne odgovara — približi se domaćinovom uređaju';

  @override
  String get eventHostNotRespondingWifi =>
      'Domaćin ne odgovara — provjeri jesu li oba telefona na istom Wi-Fi-ju ili ih drži blizu za rad bez interneta';

  @override
  String get eventFlashWarning =>
      'Ova predstava može sadržavati treperava svjetla. Nije prikladna za osobe s fotoosjetljivom epilepsijom.';

  @override
  String get visSessionAutoClose =>
      'Sesija će se automatski zatvoriti za 5 minuta (ograničenje 4 h).';

  @override
  String get visHostNotFound => 'Domaćin nije pronađen';

  @override
  String get visHostDisconnected => 'Domaćin se odspojio';

  @override
  String get visTapToExit => 'Dodirni još jednom za izlaz';

  @override
  String get visLightTooWarm => 'Mobitel je pretopao. Svjetlo se vraća samo.';

  @override
  String get visTapForStatus => 'Dodirni 2× za stanje i izlaz';

  @override
  String get visHoldToExit => 'Drži za izlaz';

  @override
  String get visPaused => 'Pauzirano';

  @override
  String get visUntilShowStarts => 'do početka predstave';

  @override
  String get visHostAdjusting => 'Domaćin prilagođava postavke';

  @override
  String get visShowEnded => 'Predstava je završila';

  @override
  String get visStartingSoon => 'Uskoro počinje';

  @override
  String get visHostMayHaveLeft => 'Domaćin je možda napustio sesiju.';

  @override
  String get visHostOffline => 'Izvan mreže je ili izvan dometa.';

  @override
  String get visNoAudio => 'Nema zvuka';

  @override
  String get visNoAudioBlocked =>
      'Mikrofon je blokiran. Uključi ga u Postavkama.';

  @override
  String get visNoAudioPermission => 'Potrebno je dopuštenje za mikrofon.';

  @override
  String get visNoAudioMicBusy => 'Mikrofon koristi druga aplikacija.';

  @override
  String get visNoAudioPlayMusic =>
      'Pusti glazbu u blizini ili se približi zvučniku.';

  @override
  String get visNoAudioTapHide => 'Dodirni za skrivanje do kraja showa';

  @override
  String get visNoAudioTapRetry => 'Dodirni za ponovni pokušaj';

  @override
  String get visNoAudioTapAllow => 'Dodirni da dopustiš mikrofon';

  @override
  String get visNoAudioTapSettings => 'Dodirni da otvoriš Postavke';

  @override
  String get betaConfirmEnableTitle => 'Pomoći poboljšati Crowd?';

  @override
  String get betaConfirmDisableTitle => 'Prestati dijeliti?';

  @override
  String get betaConfirmDisableBody =>
      'Tvoj telefon više neće ništa slati. To je sasvim u redu — možeš ponovno uključiti kad god želiš.';

  @override
  String get betaConfirmEnableCta => 'Da, pomoći';

  @override
  String get betaConfirmDisableCta => 'Isključi';

  @override
  String get betaPointData => 'Statistika poboljšava prepoznavanje';

  @override
  String get betaPointPrivate => 'Nikad tvoj zvuk, ime ili lokacija';

  @override
  String get introHostTitle => 'Ti si domaćin';

  @override
  String get introGuestTitle => 'Unutra si';

  @override
  String get introTapExit => 'Dodirni zaslon 2 puta za stanje i izlaz';

  @override
  String get introTapToStart => 'Dodirni bilo gdje za početak';

  @override
  String get buildUnidentifiedBanner =>
      'Build not identified — telemetry is OFF';

  @override
  String get audioAdvanced => 'Više o tome';

  @override
  String audioFactAccuracyMs(int ms) {
    return '±$ms ms';
  }

  @override
  String audioFactTweaksN(int count) {
    return '$count prilagođenih postavki';
  }

  @override
  String get audioFactLock => 'Svjetla u ritmu';

  @override
  String get audioLockGood => 'Odlično';

  @override
  String get audioLockFair => 'U redu';

  @override
  String get audioLockWeak => 'Nestabilno';

  @override
  String get audioFactsDetail => 'Detalji mjerenja';

  @override
  String get audioDetailTones => 'Čuveni probni tonovi';

  @override
  String get audioDetailRoom => 'Prostorija pri mjerenju';

  @override
  String get audioDetailReported => 'Telefon je prijavio';

  @override
  String get audioDetailMeasured => 'Stvarno izmjereno';

  @override
  String get audioLockNone => 'Još nema šova';

  @override
  String get audioLockHintNone => 'Pokazuje kako je prošao zadnji šov.';

  @override
  String get audioLockHintWeak => 'Približi se zvučniku ili pojačaj glazbu.';

  @override
  String get audioTimingDone => 'Ispravljeno';

  @override
  String get audioTimingHintNone => 'Dodirni Izmjeri ako svjetla kasne.';

  @override
  String get audioTimingHintDone =>
      'Svjetla su pomaknuta da padnu točno na ritam.';

  @override
  String get audioLearningHint => 'Crowd se malo prilagodi nakon svakog šova.';

  @override
  String get audioDetailCorrection => 'Ispravak kašnjenja';

  @override
  String get audioDetailScore => 'Ocjena ritma, zadnji šov';

  @override
  String get audioDetailQuiet => 'dovoljno tiho';

  @override
  String get audioDetailLoud => 'previše buke';

  @override
  String get audioWhatMeasure =>
      '„Izmjeri“ pušta nekoliko probnih tonova i mjeri kad ih mikrofon čuje. Taj se zaostatak odbija kako bi svjetla pala na ritam.';

  @override
  String get latencyCalOk => 'Mjerenje je uspjelo.';

  @override
  String get latencyCalFailHeadset =>
      'Odspoji slušalice — potreban je zvučnik telefona.';

  @override
  String get latencyCalFailMusic => 'Zaustavi glazbu na ovom telefonu.';

  @override
  String get latencyCalFailVolume => 'Pojačaj glasnoću medija.';

  @override
  String get latencyCalFailNoise => 'Ovdje je previše buke — izmjeri u tišini.';

  @override
  String get latencyCalFailNoSignal =>
      'Mikrofon nije čuo zvučnik — utišan ili prekriven?';

  @override
  String get latencyCalFailMic => 'Mikrofon koristi druga aplikacija.';

  @override
  String get latencyCalFailShow => 'Najprije zaustavi svjetlosnu predstavu.';

  @override
  String get feedbackSend => 'Pošalji';

  @override
  String get feedbackHint => 'Opiši problem ili svoju ideju…';

  @override
  String get feedbackContactHint => 'E-pošta (neobavezno)';

  @override
  String get homeHeadline => 'Jedan puls.\nSva svjetla.';

  @override
  String get homeNearbyFind => 'Nađi nastupe u blizini';

  @override
  String get homeNearbyFindMeta => 'Dotakni za traženje';

  @override
  String get homeNearbyNone => 'Nema nastupa u blizini';

  @override
  String get homeNearbyChoose => 'Dotakni za odabir';

  @override
  String get homeNearbyOffline => 'Nema mreže';

  @override
  String get homeNearbyOfflineMeta => 'Uključi Wi-Fi da nađeš nastupe';

  @override
  String get nearbySheetTitle => 'Nastupi u blizini';

  @override
  String get homeTileFeedback => 'Odziv';

  @override
  String get homeTileAudio => 'Zvuk';

  @override
  String get homeTileSettings => 'Postavke';

  @override
  String get homeTileFollow => 'Prati nas';

  @override
  String get settingsDeleteData => 'Izbriši moje podatke';

  @override
  String get settingsBetaTitle => 'Pomozi poboljšati Crowd';

  @override
  String get settingsBetaBody =>
      'Anonimni podaci iz tvojih showova pomažu nam poboljšati Crowd.';

  @override
  String get settingsBetaNote =>
      'Zvuk se nikad ne snima. Podaci se spremaju pod nasumičnom oznakom, a ne pod tvojim imenom. Možeš isključiti u bilo kojem trenutku.';

  @override
  String get settingsSectionShow => 'Svjetlosni show';

  @override
  String get settingsSectionGeneral => 'Općenito';

  @override
  String get settingsDeleteBody =>
      'Briše zapise sesija povezane s ovim telefonom i sve što aplikacija pamti o tvojim showovima te isključuje dijeljenje. Statistika korištenja i izvješća o rušenju već poslana pružateljima usluga ostaju.';

  @override
  String get settingsDeleteConfirmCta => 'Trajno izbriši';

  @override
  String get settingsDeleteSuccess => 'Tvoji podaci su izbrisani.';

  @override
  String get settingsDeleteFailed =>
      'Brisanje trenutačno nije uspjelo. Provjeri vezu i pokušaj ponovno.';

  @override
  String get homeTileWebsite => 'Web stranica';

  @override
  String get settingsLanguage => 'Jezik';

  @override
  String get settingsTerms => 'Uvjeti korištenja';

  @override
  String get settingsLicenses => 'Licence';

  @override
  String get settingsAbout => 'O aplikaciji';

  @override
  String get aboutTagline => 'Svaki mobitel postaje dio svjetlosnog showa.';

  @override
  String get aboutPrivacy => 'Pravila privatnosti';

  @override
  String get aboutLicences => 'Licence otvorenog koda';

  @override
  String get aboutContact => 'Kontakt';

  @override
  String get aboutEmail => 'E-mail';

  @override
  String get aboutEmailCopied => 'Adresa e-pošte kopirana';

  @override
  String get feedbackErrorNetwork =>
      'Slanje nije uspjelo — provjeri vezu i pokušaj ponovno.';

  @override
  String get feedbackErrorDetail => 'Dodaj malo više detalja.';

  @override
  String get betaPointFix => 'Izvještaji o rušenju ubrzaju popravke';

  @override
  String get betaPointOff => 'Isključi kad želiš';

  @override
  String get reportIntro => 'Našao si grešku ili imaš ideju? Javi nam.';

  @override
  String get reportSentBody => 'Tvoja povratna informacija je na putu. Hvala!';

  @override
  String get reportSentTitle => 'Poslano';

  @override
  String get reportDone => 'Gotovo';

  @override
  String get audioIntro =>
      'Koliko dobro svjetla prate glazbu na ovom telefonu.';

  @override
  String get audioPageTitle => 'Zvuk telefona';

  @override
  String get audioResetTitle => 'Poništiti zvučne podatke?';

  @override
  String get audioResetConfirm => 'Poništi';

  @override
  String get audioShowsTitle => 'Dosadašnji showovi';

  @override
  String get audioShowsHint =>
      'Crowd se nakon svakog showa malo bolje prilagodi.';

  @override
  String get audioResetBody =>
      'Briše što je ovaj telefon naučio. Već poslani podaci ostaju; obriši ih u Postavkama.';

  @override
  String get audioMeasureTitle => 'Izmjeri kašnjenje zvučnika';

  @override
  String get audioMeasureBody =>
      'Pusti nekoliko klikova i izmjeri kašnjenje zvučnika. Treba tiha prostorija, bez slušalica i glazbe.';

  @override
  String get audioMeasureStart => 'Započni';

  @override
  String get audioAdvPhone => 'Telefon';

  @override
  String get audioAdvModel => 'Model';

  @override
  String get audioAdvMic => 'Mikrofon';

  @override
  String get audioAdvScreen => 'Zaslon';

  @override
  String get audioAdvClass => 'Performanse';

  @override
  String get audioStatusNone => 'Još ne';

  @override
  String get audioTimingNone => 'Nije izmjereno';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count uređaja',
      few: '$count uređaja',
      one: '$count uređaj',
    );
    return '$_temp0';
  }

  @override
  String audioStatusLearned(int count) {
    return 'Nakon $count šova';
  }

  @override
  String audioTimingMs(int ms) {
    return '$ms ms';
  }

  @override
  String get groupPublicLabel => 'Grupni šou';

  @override
  String get groupPublicOnSub =>
      'Mobiteli u blizini je vide i mogu se pridružiti';

  @override
  String get groupInvertLabel => 'Polovica obrnuto';

  @override
  String get groupInvertOffSub => 'Svi mobiteli svijetle jednako';

  @override
  String get groupInvertOnSub => 'Pola mobitela svijetli u drugoj boji';

  @override
  String groupPhonesJoinedOf(int count, int max) {
    return '$count/$max pridruženih';
  }

  @override
  String get netConnectionTitle => 'Veza';

  @override
  String get netTierChecking => 'Provjeravam…';

  @override
  String get netTierExcellent => 'Odlično';

  @override
  String get netTierGood => 'Dobro';

  @override
  String get netTierPoor => 'Slabo';

  @override
  String get netTierOffline => 'Nema veze';

  @override
  String netTierCapacity(int max) {
    return 'Do $max gostiju';
  }

  @override
  String netExplainExcellent(int max) {
    return 'Veza je odlična: telefoni na istoj mreži pronalaze se sami, pa se može pridružiti do $max gostiju.';
  }

  @override
  String get netDoExcellent =>
      'Svi na istoj mreži i što bliže usmjerivaču. Što su telefoni bliže, to je stabilnije.';

  @override
  String netExplainGood(int max) {
    return 'Veza je dobra: obližnji Android telefoni povezuju se izravno, bez mreže. Telefon drži samo ograničen broj izravnih veza, pa se može pridružiti do $max gostiju.';
  }

  @override
  String netExplainPoor(int max) {
    return 'Veza je slaba: obližnji Android telefoni povezuju se izravno, ali sporo, a svaki dodatni telefon usporava još više. Zato se može pridružiti do $max gostiju.';
  }

  @override
  String get netDoLink =>
      'Za više gostiju neka svi telefoni budu na istoj mreži. Telefone držite što bliže.';

  @override
  String get netExplainOfflineIos =>
      'Ovaj iPhone trenutno ne pronalazi druge telefone, pa se nitko ne može pridružiti. Show na ovom telefonu ipak radi.';

  @override
  String get netDoOfflineIos =>
      'Sve telefone spoji na istu mrežu: kod kuće, u lokalu ili na pristupnoj točki jednog telefona.';

  @override
  String get netExplainOfflineAndroid =>
      'Ovaj telefon trenutno ne pronalazi druge telefone, pa se nitko ne može pridružiti. Show na ovom telefonu ipak radi.';

  @override
  String get netDoOfflineAndroid =>
      'Ako vidiš gumb Uključi, dodirni ga i prebaci prekidač; ne trebaš se ni na što spajati. Inače neka svi telefoni budu na istoj mreži.';

  @override
  String get netImproveTitle => 'Kako poboljšati';

  @override
  String get netHeadChecking => 'Provjeravam vezu…';

  @override
  String get netHeadExcellent => 'Odlična veza';

  @override
  String get netHeadGood => 'Dobra veza';

  @override
  String get netHeadPoor => 'Slaba veza';

  @override
  String get netHeadOffline => 'Nema veze';

  @override
  String get eventErrNanWifiOff =>
      'Uključi Wi-Fi za izravnu sinkronizaciju (usmjerivač nije potreban).';

  @override
  String get eventErrHotspotUnavailable =>
      'Nije moguće stvoriti točku za goste bez Wi-Fi-ja. Uključi Wi-Fi (usmjerivač nije potreban) i pokušaj ponovno.';

  @override
  String get startupUpdateOpenStore => 'Ažuriraj sada';

  @override
  String get permissionCameraTitle => 'Potreban pristup kameri';

  @override
  String get permissionCameraBody =>
      'Crowd treba pristup kameri za skeniranje QR kodova događaja. Omogući ga u Postavkama.';

  @override
  String get permissionNearbyTitle => 'Potrebni uređaji u blizini';

  @override
  String get permissionNearbyBody =>
      'Crowd koristi uređaje u blizini i Bluetooth za pronalaženje i sinkronizaciju s mobitelima oko tebe. Omogući to u Postavkama.';

  @override
  String get actionOpenSettings => 'Otvori postavke';

  @override
  String get settingsFlashComfort => 'Ugodni način: svjetiljka treperi sporo.';

  @override
  String get settingsFlashNoHardware => 'Ovaj uređaj nema svjetiljku';

  @override
  String get errorSurfaceTitle => 'Nešto je stalo';

  @override
  String get errorSurfaceBody =>
      'Vrati se natrag ili ponovno otvori Crowd za nastavak.';

  @override
  String get connFixRadioTitle => 'Neka te drugi telefoni pronađu';

  @override
  String get connFixRadioBody =>
      'Dodirni Uključi i u prozoru koji se otvori upali prekidač. Ništa drugo ne treba birati.';

  @override
  String get connFixRadioAction => 'Uključi';

  @override
  String get actionNotNow => 'Ne sada';

  @override
  String get connFixSameTitle => 'Telefoni se još ne vide';

  @override
  String get connFixSameBody =>
      'Neka svi telefoni budu na istoj mreži: doma, u lokalu, ili na jednom telefonu upali pristupnu točku i spoji ostale na nju.';

  @override
  String get connFixSameBodyIos =>
      'iPhone pronalazi druge telefone samo preko zajedničke mreže. Na svim telefonima otvori Postavke i odaberi istu: doma, u lokalu ili pristupnu točku jednog telefona.';

  @override
  String get dndPromptTitle => 'Bez ometanja tijekom showa';

  @override
  String get dndPromptBody =>
      'Crowd može utišati pozive i obavijesti dok svjetla rade i poslije ih opet uključiti. Dodirni Dopusti i u popisu uključi Crowd.';

  @override
  String get dndPromptAllow => 'Dopusti';

  @override
  String get homeNearbyNoPhones => 'Ne vidim druge telefone';

  @override
  String get homeNearbyHowTo => 'Dodirni za upute';

  @override
  String get betaConfirmEnableBody =>
      'Tvoj telefon slat će nam anonimne podatke kad nešto pođe po zlu i koje značajke koristiš — kako bismo popravili probleme i poboljšali praćenje glazbe svjetlima. Nikad ne čujemo tvoj zvuk i ne znamo tko si.';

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
      'Uključi **Ne ometaj** ili **zrakoplovni način** kako obavijesti ne bi ometale šou.';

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
    return 'Žurka $code';
  }

  @override
  String get settingsSafety => 'Ugodni način';

  @override
  String get settingsTorch => 'Dopusti svjetiljku';

  @override
  String get settingsBetaPoint1 => 'Bolje prepoznavanje ritma';

  @override
  String get settingsBetaPoint2 => 'Glađa svjetla na svakom telefonu';

  @override
  String get settingsBetaPoint3 => 'Manje rušenja';

  @override
  String get settingsBetaNever =>
      '* Nikada se ne šalje: zvuk, osobni podaci ili lokacija.';

  @override
  String get safetyIntro => 'Prilagodi show tome kako se osjećaš.';

  @override
  String get carefulTitle => 'Uključi ugodni način';

  @override
  String get carefulBody => 'Mirnije izmjene boja, Bljesak treperi sporo.';

  @override
  String get safetyNotSafe =>
      'Trepćuća svjetlost kod nekih može izazvati napadaj, i u ovom načinu.';

  @override
  String get safetyUnwell =>
      'Ako si ga ikad imao, prije korištenja pitaj liječnika. Ako ti se zavrti ili ti pozli, prestani i odvrati pogled.';

  @override
  String get homeNearbyWaiting => 'Čekam show';

  @override
  String get homeNearbyWaitingMeta => 'Pojavit će se ovdje sam';

  @override
  String get demoShowNoConnect => 'Ovo je demo show, nema se na što povezati.';

  @override
  String get homeNearbyTitle => 'Pridruži se showu';

  @override
  String get homeNearbyNoneYet => 'Još nema nijednog u blizini';

  @override
  String homeNearbyManyShort(int count) {
    return '$count u blizini';
  }

  @override
  String get comfortLightTitle => 'Mekše svjetlo';

  @override
  String get comfortLightBody => 'Zaslon je tamniji i topliji';

  @override
  String get comfortMotionTitle => 'Bez pomičnih uzoraka';

  @override
  String get comfortMotionBody => 'Mirna boja umjesto prstenova i valova';

  @override
  String get comfortColoursTitle => 'Jasnije boje';

  @override
  String get comfortColoursBody => 'Boje koje se lako razlikuju';
}

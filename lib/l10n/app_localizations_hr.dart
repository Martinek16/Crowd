// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Croatian (`hr`).
class AppLocalizationsHr extends AppLocalizations {
  AppLocalizationsHr([String locale = 'hr']) : super(locale);

  @override
  String get homeTaglinePrefix => 'Pretvori svoj telefon u ';

  @override
  String get homeTaglineHighlight => 'svjetlosnu predstavu';

  @override
  String get homeWorksOffline => 'RADI BEZ INTERNETA';

  @override
  String get homeNoLogin => 'BEZ PRIJAVE';

  @override
  String get settingsAndPrivacy => 'Opcije';

  @override
  String get joinGroupTitle => 'Pridruži se grupi';

  @override
  String get joinGroupSubtitle => 'Poveži se s prijateljevim showom';

  @override
  String get homeStartTitle => 'Pokreni show';

  @override
  String get homeStartSubtitle => 'Pretvori glazbu u boju';

  @override
  String get usernameChooseTitle => 'Odaberi korisničko ime';

  @override
  String get usernameChooseSubtitle =>
      'Koristi isto korisničko ime na bilo kojem uređaju za pristup svojim događajima.';

  @override
  String get usernameErrMin => 'Najmanje 3 znaka';

  @override
  String get usernameErrMax => 'Najviše 20 znakova';

  @override
  String get usernameErrChars => 'Samo slova, brojevi i _';

  @override
  String get usernameErrNotFound =>
      'Korisničko ime nije pronađeno. Obrati se podršci za pristup.';

  @override
  String get actionContinue => 'Nastavi';

  @override
  String get betaTitle => 'Pridruži se beta programu';

  @override
  String get betaInfoDevice => 'Model uređaja i verzija OS-a';

  @override
  String get betaInfoNetwork => 'Vrsta mreže (Wi-Fi / NAN / BLE)';

  @override
  String get betaInfoPerformance =>
      'Performanse aplikacije i kvaliteta sinkronizacije';

  @override
  String get betaInfoNoPersonal =>
      'Bez kontakata, osobnih identifikatora ili povijesti korištenja';

  @override
  String get betaJoin => 'Pridruži se beti';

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
  String get actionTryAgain => 'Pokušaj ponovno';

  @override
  String get actionStartShow => 'Pokreni svjetlosnu predstavu';

  @override
  String get actionReconnect => 'Ponovno se poveži';

  @override
  String get actionConnect => 'Poveži se';

  @override
  String get actionSkip => 'Preskoči';

  @override
  String get actionSend => 'Pošalji';

  @override
  String get actionGoBack => 'Natrag';

  @override
  String get actionDismiss => 'Zatvori';

  @override
  String get actionCopy => 'Kopiraj';

  @override
  String get micAccessNeeded => 'Potreban je pristup mikrofonu';

  @override
  String get micAllow => 'Dopusti mikrofon';

  @override
  String get orgMyEvents => 'Moji događaji';

  @override
  String get orgNew => 'Novo';

  @override
  String get orgNoEventsTitle => 'Još nema događaja';

  @override
  String get orgNoEventsBody =>
      'Stvori svoj prvi događaj i preuzmi kontrolu nad svjetlosnom predstavom.';

  @override
  String get orgCreateEvent => 'Stvori događaj';

  @override
  String get orgNewEvent => 'Novi događaj';

  @override
  String get orgRenameEvent => 'Preimenuj događaj';

  @override
  String get orgEnterEventName => 'Unesi naziv događaja';

  @override
  String get orgEditEvent => 'Uredi događaj';

  @override
  String get orgEditEventDesc => 'Promijeni naziv ili ikonu';

  @override
  String get orgDeleteEvent => 'Izbriši događaj';

  @override
  String get orgDeleteEventDesc =>
      'Trajno uklanja događaj i sve njegove podatke';

  @override
  String orgDeleteConfirm(String name) {
    return 'Izbrisati „$name“?';
  }

  @override
  String get orgDelete => 'Izbriši';

  @override
  String get orgSave => 'Spremi';

  @override
  String get orgLoadFailed => 'Događaje nije moguće učitati.';

  @override
  String get orgCreateFailed =>
      'Događaj nije moguće stvoriti. Provjeri internetsku vezu.';

  @override
  String get orgSaveFailed => 'Promjene nije moguće spremiti. Provjeri vezu.';

  @override
  String get orgDeleteFailed => 'Događaj nije moguće izbrisati.';

  @override
  String get orgNeverOpened => 'Nikad otvoreno';

  @override
  String get orgToday => 'Danas';

  @override
  String get orgYesterday => 'Jučer';

  @override
  String orgDaysAgo(int n) {
    return 'prije $n d';
  }

  @override
  String orgWeeksAgo(int n) {
    return 'prije $n tj';
  }

  @override
  String orgMonthsAgo(int n) {
    return 'prije $n mj';
  }

  @override
  String get commonLive => 'UŽIVO';

  @override
  String get commonDemo => 'DEMO';

  @override
  String get startupUpdateTitle => 'Potrebno je ažuriranje';

  @override
  String get startupUpdateBody =>
      'Ažuriraj Crowd na najnoviju verziju za nastavak.';

  @override
  String get startupUpdateAction => 'Ažurirao sam, nastavi';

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
  String get audioLearningWhatTitle => 'Što je to';

  @override
  String get audioLearningWhatBody =>
      'Mikrofon svakog telefona čuje glazbu malo drukčije. Crowd uči kako tvoj reagira i prilagođava svoje prepoznavanje ritma tome — tako da se predstava čini preciznijom upravo na tvom uređaju.';

  @override
  String get audioLearningHowTitle => 'Kako radi';

  @override
  String get audioLearningHowBody =>
      'Nakon svake predstave Crowd pregledava koliko su dobro svjetla pratila glazbu i nježno prilagođava vlastite audio postavke. To se odvija u potpunosti na tvom telefonu — nikakav se zvuk ne snima ni pohranjuje, i ništa se nikada ne učitava.';

  @override
  String get audioLearningWhenTitle => 'Kada resetirati';

  @override
  String get audioLearningWhenBody =>
      'Ako ti se svjetla ikad učine izvan ritma — primjerice nakon korištenja aplikacije u vrlo drukčijoj prostoriji ili s novim ozvučenjem — resetiraj ugađanje da očistiš naučeno i kreneš iznova.';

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
  String get settingsVersionDate => 'Lipanj 2026.';

  @override
  String get settingsSetup => 'Tvoj show';

  @override
  String get settingsColorPalette => 'Paleta boja';

  @override
  String get settingsFlashNote => 'Koristi svjetiljku, bez boja';

  @override
  String get settingsEffectStyle => 'Stil efekta';

  @override
  String get settingsStarting => 'Pokretanje…';

  @override
  String get settingsOnline => 'Uživo';

  @override
  String get settingsInviteGuests => 'Pozovi goste';

  @override
  String get settingsGroupMode => 'Gosti';

  @override
  String get settingsHostGroup => 'Neka ti se drugi pridruže';

  @override
  String get settingsJoinCode => 'Kôd za pridruživanje';

  @override
  String get groupVisibleNearby => 'Vidljivo u blizini';

  @override
  String get groupQrOnly => 'Samo QR';

  @override
  String get groupSharingOff => 'Isključeno';

  @override
  String get groupLetOthersJoinSub =>
      'Drugi se telefoni mogu pridružiti ovoj predstavi';

  @override
  String groupPhonesJoined(int count) {
    return '$count pridruženih';
  }

  @override
  String get groupOnlyYourPhone => 'Samo tvoj telefon';

  @override
  String get paletteCustom => 'Prilagođeno';

  @override
  String get settingsEditShow => 'Uredi predstavu';

  @override
  String get settingsShowIcon => 'Ikona';

  @override
  String get settingsShowIconHint => 'Dodirni ikonu za novu';

  @override
  String get groupVisibleNearbyLabel => 'Vidljivo ljudima u blizini';

  @override
  String get groupVisibleNearbySub => 'Svatko u blizini može se pridružiti';

  @override
  String get groupQrOnlySub => 'Samo putem QR koda';

  @override
  String get groupStatusStarting => 'Pokretanje …';

  @override
  String get groupStatusLiveWifi => 'Uživo · Na Wi-Fi mreži';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'Uživo · Na Wi-Fi mreži: $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'Uživo · Izravni Wi-Fi';

  @override
  String get groupStatusLiveNoNetwork => 'Uživo · Nema mreže';

  @override
  String get groupPrivateShort => 'Privatno';

  @override
  String get groupPrivateHiddenDesc =>
      'Skriveno od okolice · pridruživanje samo QR-om';

  @override
  String groupJoinedOf(int joined, int max) {
    return '$joined/$max pridruženih';
  }

  @override
  String groupUpToOnWifi(int count) {
    return 'Do $count preko Wi-Fi';
  }

  @override
  String get groupCodeCopied => 'Kod kopiran';

  @override
  String get actionShare => 'Podijeli';

  @override
  String get settingsConfigureNameGuest => 'Postavi naziv i postavke gostiju';

  @override
  String get settingsCustomColors => 'Prilagođena paleta';

  @override
  String get settingsColor1 => 'Boja 1';

  @override
  String get settingsColor2 => 'Boja 2';

  @override
  String get settingsSwapColors => 'Zamijeni boje';

  @override
  String get settingsColorsMustDiffer => 'Odaberi dvije jasno različite boje';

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
  String get shareBody => 'Pridruži se mojoj Crowd svjetlosnoj predstavi!';

  @override
  String get shareSubject => 'Crowd svjetlosna predstava';

  @override
  String get netWifi => 'Wi-Fi';

  @override
  String get netWifiBody =>
      'Svaki se telefon usklađuje preko tvog Wi-Fi-ja, pa cijela svjetlosna predstava ostaje savršeno u ritmu. Gosti se mogu pridružiti s bilo kojeg mjesta na istoj mreži — bez interneta.';

  @override
  String get netNanTitle => 'Bez usmjerivača — izravna sinkronizacija';

  @override
  String get netNanBody =>
      'Wi-Fi usmjerivač nije potreban — telefoni se povezuju izravno međusobno. Radi svugdje, no domet i broj gostiju su ograničeniji.';

  @override
  String get netOfflineTitle => 'Nema mreže';

  @override
  String get netOfflineBody =>
      'Mreža nije pronađena pa drugi telefoni još ne vide ovaj. I dalje možeš pokrenuti samostalnu svjetlosnu predstavu na ovom uređaju.';

  @override
  String get netHowLabel => 'Kako radi';

  @override
  String get netImproveLabel => 'Poveži više';

  @override
  String get netNanImprove =>
      'Poveži sve telefone na isti Wi-Fi — čak i bez interneta — kako bi obuhvatio cijeli prostor i primio više gostiju.';

  @override
  String get netOfflineImprove =>
      'Uključi Wi-Fi i pridruži se mreži kako bi se telefoni pronašli. Na Androidu možeš ugostiti obližnje telefone i s isključenim Wi-Fi-jem.';

  @override
  String get capUpTo20 => 'Do 20 gostiju';

  @override
  String get capUpTo8 => 'Do 8 gostiju';

  @override
  String capUpToGuests(int count) {
    return 'Do $count gostiju';
  }

  @override
  String get capSoloOnly => 'Samo solo';

  @override
  String get groupCapacity => 'Kapacitet';

  @override
  String get netConnectingBest => 'Povezivanje na najbolju mrežu…';

  @override
  String get netWifiConnected => 'Wi-Fi povezan';

  @override
  String get netNoRouterP2p => 'Bez usmjerivača — izravna sinkronizacija';

  @override
  String get netNoNetworkDetected => 'Mreža nije otkrivena';

  @override
  String get groupMaxGuests => 'Najviše gostiju';

  @override
  String groupConnected(int count) {
    return '$count povezano';
  }

  @override
  String get groupLimitJoin => 'Ograniči broj sudionika';

  @override
  String get groupSecurity => 'Sigurnost';

  @override
  String get groupPrivateEvent => 'Privatni nastup';

  @override
  String get groupPrivateDescOn =>
      'Pridruživanje samo putem QR koda ili ručnog unosa koda';

  @override
  String get groupPrivateDescOff => 'Vidljivo svima u blizini bez koda';

  @override
  String get groupLockPin => 'Zaključaj PIN-om';

  @override
  String get groupLockPinDescOn => 'Gosti trebaju 4-znamenkasti PIN';

  @override
  String get groupLockPinDescOff => 'Svatko s kodom može se pridružiti';

  @override
  String get groupEnterPinError => 'Unesi 4-znamenkasti PIN';

  @override
  String get groupSetup => 'Postavljanje grupe';

  @override
  String get groupEventName => 'Naziv nastupa';

  @override
  String get groupInvite => 'Pozovi';

  @override
  String get groupShowQr => 'Prikaži QR kôd';

  @override
  String get groupShowQrDesc =>
      'Dodirni za otvaranje — skeniraj za trenutno pridruživanje';

  @override
  String get groupInviteFriends => 'Pozovi prijatelje';

  @override
  String get groupInviteFriendsDesc =>
      'Skeniraj za pridruživanje · dodirni za dijeljenje';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Pridruživanje mreži \"$ssid\" — dodirni Pridruži se na sistemskom upitu';
  }

  @override
  String get groupModeJoinTitle => 'Pridruži se grupi';

  @override
  String get groupModeSearchHint => 'Unesi naziv ili kôd grupe';

  @override
  String get groupModeNoWifiSearching =>
      'Bez Wi-Fi-ja — izravno pretraživanje uređaja u blizini';

  @override
  String get groupModeLiveEvents => 'Događaji uživo';

  @override
  String get groupModeNoMatching => 'Nema podudarnih grupa';

  @override
  String get groupModeNoGroups => 'Nema pronađenih grupa';

  @override
  String get groupModeTryDifferent => 'Pokušaj s drugim nazivom ili unesi kôd';

  @override
  String get groupModePullRefresh =>
      'Povuci prema dolje za osvježavanje ili unesi kôd iznad';

  @override
  String get groupModeHideSearch => 'Sakrij pretraživanje';

  @override
  String get groupModeSearchScan => 'Pretraži ili skeniraj kôd';

  @override
  String get qrScanTitle => 'Skeniraj QR kôd';

  @override
  String get qrScanHint => 'Usmjeri na QR kôd grupe';

  @override
  String get qrScanChecking => 'Provjera…';

  @override
  String get qrScanNotFound =>
      'Ova grupa nije aktivna — provjeri kôd ili pokušaj ponovno';

  @override
  String get qrScanTryAnyway => 'Ipak pokušaj';

  @override
  String get invalidQrTitle => 'Nevažeći QR kôd';

  @override
  String get invalidQrBody =>
      'Ovaj kôd ne pripada Crowd događaju.\nSkeniraj QR kôd dostupan na događaju.';

  @override
  String get groupCardRecent => 'NEDAVNO';

  @override
  String get groupCardPrivate => 'PRIVATNO';

  @override
  String get eventNoNetworkBody =>
      'Bez mreže — poveži se na isti Wi-Fi kao domaćin ili drži telefone blizu za rad bez interneta';

  @override
  String get eventErrWrongPin => 'Netočan PIN — pokušaj ponovno';

  @override
  String get eventErrNotFound => 'Grupa nije pronađena — provjeri kôd';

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
  String get eventJoiningByCode => 'Pridruživanje kodom';

  @override
  String get eventPinRequired => 'Potreban PIN';

  @override
  String get eventEnterPin => 'Unesi 4-znamenkasti PIN';

  @override
  String get eventOrganizedBadge => 'ORGANIZIRANI DOGAĐAJ';

  @override
  String eventMembersListening(String count) {
    return '$count sluša';
  }

  @override
  String get eventDetailConnection => 'Veza';

  @override
  String get eventDetailGuests => 'Gosti';

  @override
  String get eventDetailAccess => 'Pristup';

  @override
  String get eventConnManualCode => 'Ručni kôd';

  @override
  String get eventConnUnknown => 'Nepoznato';

  @override
  String get eventConnNearbyShort => 'U blizini';

  @override
  String get eventConnLimitedShort => 'Ograničeno';

  @override
  String get eventConnTypeOnJoin => 'Vrsta veze određuje se pri pridruživanju';

  @override
  String get eventConnTriesWifi =>
      'Aplikacija prvo pokušava Wi-Fi, zatim uređaje u blizini';

  @override
  String get eventConnUseJoinScreen =>
      'Koristi zaslon Pridruži se za automatsko otkrivanje sobe radi glatkijeg povezivanja';

  @override
  String get eventConnNearby => 'U blizini (Wi-Fi Aware)';

  @override
  String get eventConnLimitedCapacity => 'Ograničen kapacitet';

  @override
  String get eventConnDirectDevice =>
      'Izravno uređaj-na-uređaj · usmjerivač nije potreban';

  @override
  String get eventConnRange30 => 'Domet do ~30 m · isto kao Wi-Fi';

  @override
  String get eventConnBestGroups30 => 'Najbolje za grupe do ~30 uređaja';

  @override
  String get eventConnJoinSameWifi =>
      'Pridruži se istoj Wi-Fi mreži za do ~100 gostiju';

  @override
  String get eventConnKeepForeground =>
      'Drži aplikaciju u prvom planu tijekom predstave';

  @override
  String get eventConnWifiNetwork => 'Wi-Fi mreža';

  @override
  String get eventConnOptimal => 'Optimalno';

  @override
  String get eventConnSameLocalNet => 'Ista lokalna mreža kao domaćin';

  @override
  String get eventConnSupports100 => 'Podržava do ~100 gostiju';

  @override
  String get eventConnBestSync => 'Najbolja kvaliteta sinkronizacije i domet';

  @override
  String get eventConnCurrent => 'Trenutno';

  @override
  String get eventConnBestType =>
      'Koristiš najbolju vrstu veze. Drži aplikaciju u prvom planu tijekom predstave.';

  @override
  String get eventConnHowToImprove => 'Kako poboljšati';

  @override
  String get visSessionAutoClose =>
      'Sesija će se automatski zatvoriti za 5 minuta (ograničenje 4 h).';

  @override
  String get visHostNotFound => 'Domaćin nije pronađen';

  @override
  String get visHostDisconnected => 'Domaćin se odspojio';

  @override
  String get visSwipeToChange => 'Prijeđi prstom za promjenu';

  @override
  String get visTapToExit => 'Dodirni 3× za izlaz';

  @override
  String get visHoldToExit => 'Drži za izlaz';

  @override
  String get visBeatSyncQuestion => 'Koliko je dobro ritam bio sinkroniziran?';

  @override
  String get visBeatSyncHelp => 'Pomaže nam poboljšati detekciju BPM-a';

  @override
  String get visFeedbackHint => 'Još nešto? (neobavezno)';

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
  String get visRaffleWinner => 'Pobjednik';

  @override
  String get visIsWinner => 'je pobjednik!';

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
  String get betaPointHelp => 'Testiraš ranu verziju — i pomažeš je oblikovati';

  @override
  String get betaPointData => 'Statistika poboljšava prepoznavanje';

  @override
  String get betaPointPrivate => 'Nikad tvoj zvuk, ime ili lokacija';

  @override
  String get netWifiImprove =>
      'Neka svi telefoni budu na istom Wi-Fi-ju i blizu usmjerivača — tako najviše gostiju ostaje savršeno usklađeno.';

  @override
  String get netKeepStrongLabel => 'Održi snažno';

  @override
  String get introHostTitle => 'Ti si domaćin';

  @override
  String get introGuestTitle => 'Unutra si';

  @override
  String get introSwipeEffect => 'Povuci lijevo ili desno za promjenu efekta';

  @override
  String get introTapExit => 'Dodirni zaslon 3 puta za izlaz';

  @override
  String get introTapToStart => 'Dodirni bilo gdje za početak';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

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
  String get audioWhatReset =>
      '„Poništi“ briše sve što je telefon naučio slušajući glazbu. Koristi samo ako svjetla rade lošije.';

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
  String get feedbackHint => 'Što se dogodilo? Više detalja, bolje je.';

  @override
  String get feedbackContactHint => 'E-pošta (neobavezno, ako želiš odgovor)';

  @override
  String get homeHeadline => 'Jedan puls.\nSva svjetla.';

  @override
  String get homeNearbyFind => 'Nađi nastupe u blizini';

  @override
  String get homeNearbyFindMeta => 'Dotakni za traženje';

  @override
  String get homeNearbyNone => 'Nema nastupa u blizini';

  @override
  String get homeNearbyNoneMeta => 'Dotakni za novo traženje';

  @override
  String get homeNearbySearching => 'Tražim…';

  @override
  String get homeNearbyJoin => 'Dotakni za pridruživanje';

  @override
  String get homeNearbyMany => 'Nastupi u blizini';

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
  String get homeTilePrivacy => 'Privatnost';

  @override
  String get homeTileSettings => 'Postavke';

  @override
  String get homeTileFollow => 'Prati nas';

  @override
  String get settingsDarkMode => 'Tamni način';

  @override
  String get settingsDeleteData => 'Izbriši moje podatke';

  @override
  String get settingsBetaTitle => 'Pomozi poboljšati Crowd';

  @override
  String get settingsBetaBody =>
      'Nakon svakog showa mobitel nam pošalje kratko, anonimno izvješće o tome kako su svjetla radila.';

  @override
  String get settingsBetaNote =>
      'Zvuk se nikad ne snima. Podaci se spremaju pod nasumičnom oznakom, a ne pod tvojim imenom. Možeš isključiti u bilo kojem trenutku.';

  @override
  String get settingsSectionShow => 'Svjetlosni show';

  @override
  String get settingsSectionGeneral => 'Općenito';

  @override
  String get settingsDeleteBody =>
      'Trajno briše anonimne zapise sesija i padova povezane s ovim uređajem te isključuje dijeljenje.';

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
  String get settingsPermissions => 'Dopuštenja';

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
  String get settingsMusicBrightness => 'Svjetlina prati glazbu';

  @override
  String get settingsTorch => 'Dopusti svjetiljku';

  @override
  String get settingsLanguagePhone => 'Jezik mobitela';

  @override
  String get homeTileImprove => 'Poboljšaj';

  @override
  String get audioLearningLastToday => 'danas';

  @override
  String get audioLearningLastYesterday => 'prije 1 d';

  @override
  String get latencyCalGood => 'Dobro mjerenje. Spremi ga za precizniji ritam.';

  @override
  String get feedbackSent => 'Poslano';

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
  String get reportIntro => 'Reci nam što se dogodilo ili što popraviti.';

  @override
  String get reportSentBody => 'Tvoja povratna informacija je na putu. Hvala!';

  @override
  String get reportDone => 'Gotovo';

  @override
  String get audioIntro =>
      'Crowd se sam prilagođava tvom telefonu. Ovdje vidiš koliko su dobro svjetla pratila glazbu i možeš ih popraviti ako kasne.';

  @override
  String get audioStatusNone => 'Još ne';

  @override
  String get audioTimingNone => 'Nije izmjereno';

  @override
  String get latencyCalChecking => 'Pripremam telefon…';

  @override
  String get latencyCalReady => 'Zvučnik, glasnoća i prostorija su provjereni.';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count telefona',
      one: '$count telefon',
    );
    return '$_temp0';
  }

  @override
  String audioLearningLastDaysAgo(Object count) {
    return 'prije $count d';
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
  String audioDetailLine(
    Object db,
    Object kept,
    Object played,
    Object verdict,
  ) {
    return 'Čuveni tonovi $kept od $played · prostorija $db dB, $verdict';
  }

  @override
  String audioDetailDelay(Object measured, Object reported) {
    return 'Telefon prijavljuje $reported ms, stvarno $measured ms';
  }

  @override
  String get groupPublicLabel => 'Javna predstava';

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
  String get groupGuestEffectsOffSub => 'Gosti prikazuju tvoj efekt';

  @override
  String get showBrightnessMusicSub => 'Svjetlije kad je glazba glasnija';

  @override
  String get showBrightnessSteadySub => 'Jedna stalna svjetlina';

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
  String get netExcellentBody =>
      'Telefoni na istoj mreži kao ovaj sami pronađu show. Neke mreže za goste to blokiraju.';

  @override
  String get netGoodBody =>
      'Mreža nije potrebna: telefoni s ovim razgovaraju izravno. Prvih nekoliko je najbrže. Samo Android telefoni u blizini.';

  @override
  String get netPoorBody =>
      'Mreža nije potrebna: telefoni s ovim razgovaraju izravno, ali sporo. Samo nekoliko Android telefona u blizini.';

  @override
  String get netOfflineBody2 =>
      'Drugi telefoni ovaj još ne pronalaze. Show i dalje radi na ovom telefonu.';

  @override
  String get netImproveTitle => 'Kako poboljšati';

  @override
  String get netTipsExcellent => 'Gosti neka budu na istoj mreži kao ti.';

  @override
  String get netTipsLink =>
      'Za više gostiju neka svi telefoni budu na jednoj mreži: doma, u lokalu ili na pristupnoj točki jednog telefona.\nTelefoni neka budu blizu tvojeg.\nDopusti Crowdu »Uređaji u blizini«.';

  @override
  String get netTipsOffline =>
      'Svi telefoni neka budu na jednoj mreži: doma, u lokalu ili na pristupnoj točki jednog telefona.';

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
  String get enterCodeTitle => 'Unesi kôd';

  @override
  String get enterCodeHint => 'Kôd od 6 znakova';

  @override
  String get enterCodeInvalid => 'Unesi valjani kôd od 6 znakova (A–Z, 2–9).';

  @override
  String get enterCodeJoinCta => 'Pridruži se';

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
  String get settingsFlashDisabled => 'Svjetiljka je isključena u postavkama';

  @override
  String get settingsFlashEnable => 'Uključi';

  @override
  String get settingsFlashNoHardware => 'Ovaj uređaj nema svjetiljku';

  @override
  String get errorSurfaceTitle => 'Nešto je stalo';

  @override
  String get errorSurfaceBody =>
      'Vrati se natrag ili ponovno otvori Crowd za nastavak.';

  @override
  String get settingsBrightnessLabel => 'Svjetlina';

  @override
  String get inviteCodePrefix => 'Kôd';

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
  String get dndPromptBodyIos =>
      'Da ništa ne iskoči preko svjetala, prije showa povuci prema dolje iz gornjeg desnog kuta i dodirni mjesec (Ne uznemiravaj).';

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
  String get settingsBetaGetBeat => 'Jesu li svjetla pratila ritam';

  @override
  String get settingsBetaGetCrash =>
      'Je li se aplikacija zamrznula ili zatvorila';

  @override
  String get settingsBetaGetPhone => 'Model mobitela i verzija sustava';

  @override
  String get settingsBetaNever => 'Nikad tvoj zvuk, ime ili lokacija';

  @override
  String get settingsBetaDeleteAsk => 'Želiš da ih obrišemo? ';

  @override
  String get homeEventName => 'Naziv događaja';

  @override
  String get homeEventYours => 'Tvoj događaj ovdje';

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

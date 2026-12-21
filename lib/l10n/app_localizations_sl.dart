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
  String get actionCopy => 'Kopiraj';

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
  String get startupUpdateTitle => 'Potrebna posodobitev';

  @override
  String get startupUpdateBody =>
      'Za nadaljevanje posodobi Crowd na najnovejšo različico.';

  @override
  String get startupUpdateAction => 'Posodobil sem, nadaljuj';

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
  String get settingsVersionDate => 'junij 2026';

  @override
  String get settingsSetup => 'Tvoj šov';

  @override
  String get settingsColorPalette => 'Barvna paleta';

  @override
  String get settingsFlashNote => 'Uporablja svetilko, brez barv';

  @override
  String get settingsEffectStyle => 'Slog učinka';

  @override
  String get settingsStarting => 'Zaganjanje…';

  @override
  String get settingsOnline => 'V živo';

  @override
  String get settingsInviteGuests => 'Povabi goste';

  @override
  String get settingsGroupMode => 'Gostje';

  @override
  String get settingsHostGroup => 'Naj se pridružijo drugi';

  @override
  String get settingsJoinCode => 'Koda za pridružitev';

  @override
  String get groupVisibleNearby => 'Vidno v bližini';

  @override
  String get groupQrOnly => 'Samo QR';

  @override
  String get groupSharingOff => 'Izklop';

  @override
  String get groupLetOthersJoinSub =>
      'Drugi telefoni se lahko pridružijo tej predstavi';

  @override
  String groupPhonesJoined(int count) {
    return '$count pridruženih';
  }

  @override
  String get groupOnlyYourPhone => 'Samo tvoj telefon';

  @override
  String get paletteCustom => 'Po meri';

  @override
  String get settingsEditShow => 'Uredi šov';

  @override
  String get settingsShowIcon => 'Ikona';

  @override
  String get settingsShowIconHint => 'Tapni ikono za novo';

  @override
  String get groupVisibleNearbyLabel => 'Vidno ljudem v bližini';

  @override
  String get groupVisibleNearbySub => 'Vsakdo v bližini se lahko pridruži';

  @override
  String get groupQrOnlySub => 'Samo prek QR kode';

  @override
  String get groupStatusStarting => 'Zagon …';

  @override
  String get groupStatusLiveWifi => 'V živo · Na Wi-Fi';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'V živo · Na Wi-Fi: $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'V živo · Neposredni Wi-Fi';

  @override
  String get groupStatusLiveNoNetwork => 'V živo · Brez omrežja';

  @override
  String get groupPrivateShort => 'Zasebno';

  @override
  String get groupPrivateHiddenDesc =>
      'Skrito pred bližnjimi · pridružitev le prek QR';

  @override
  String groupJoinedOf(int joined, int max) {
    return '$joined/$max pridruženih';
  }

  @override
  String groupUpToOnWifi(int count) {
    return 'Do $count prek Wi-Fi';
  }

  @override
  String get groupCodeCopied => 'Koda kopirana';

  @override
  String get actionShare => 'Deli';

  @override
  String get settingsConfigureNameGuest => 'Nastavi ime in nastavitve gostov';

  @override
  String get settingsCustomColors => 'Paleta po meri';

  @override
  String get settingsColor1 => 'Barva 1';

  @override
  String get settingsColor2 => 'Barva 2';

  @override
  String get settingsSwapColors => 'Zamenjaj barvi';

  @override
  String get settingsColorsMustDiffer => 'Izberi dve dovolj različni barvi';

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
  String get groupPrivateEvent => 'Zasebni šov';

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
  String get groupEventName => 'Ime šova';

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
  String get visHostDisconnected => 'Povezava z gostiteljem prekinjena';

  @override
  String get visSwipeToChange => 'Podrsaj za spremembo';

  @override
  String get visTapToExit => 'Tapni 3× za izhod';

  @override
  String get visHoldToExit => 'Pridrži za izhod';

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
  String get visRaffleWinner => 'Zmagovalec';

  @override
  String get visIsWinner => 'je zmagovalec!';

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
  String get betaPointHelp =>
      'Preizkušaš zgodnjo različico — in pomagaš jo oblikovati';

  @override
  String get betaPointData => 'Statistika izboljša zaznavanje ritma';

  @override
  String get betaPointPrivate => 'Nikoli tvoj zvok, ime ali lokacija';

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
  String get introTapExit => '3-krat tapni zaslon za izhod';

  @override
  String get introTapToStart => 'Tapni kamor koli za začetek';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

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
  String get audioWhatReset =>
      'Ponastavi izbriše vse, kar se je telefon naučil o poslušanju glasbe. Uporabi samo, če luči delujejo slabše.';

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
  String get feedbackHint => 'Kaj se je zgodilo? Več podrobnosti, bolje je.';

  @override
  String get feedbackContactHint => 'E-pošta (neobvezno, če želiš odgovor)';

  @override
  String get homeHeadline => 'En utrip.\nVse luči.';

  @override
  String get homeNearbyFind => 'Poišči šove v bližini';

  @override
  String get homeNearbyFindMeta => 'Tapni za iskanje';

  @override
  String get homeNearbyNone => 'V bližini ni šovov';

  @override
  String get homeNearbyNoneMeta => 'Tapni za ponovno iskanje';

  @override
  String get homeNearbySearching => 'Iščem…';

  @override
  String get homeNearbyJoin => 'Tapni za pridružitev';

  @override
  String get homeNearbyMany => 'Šovi v bližini';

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
  String get homeTilePrivacy => 'Zasebnost';

  @override
  String get homeTileSettings => 'Nastavitve';

  @override
  String get homeTileFollow => 'Sledi nam';

  @override
  String get settingsDarkMode => 'Temni način';

  @override
  String get settingsDeleteData => 'Izbriši moje podatke';

  @override
  String get settingsBetaTitle => 'Pomagaj izboljšati Crowd';

  @override
  String get settingsBetaBody =>
      'Po vsakem šovu nam telefon pošlje kratko, anonimno poročilo o tem, kako so delovale luči.';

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
  String get settingsPermissions => 'Dovoljenja';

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
  String get settingsTorch => 'Dovoli svetilko';

  @override
  String get settingsLanguagePhone => 'Jezik telefona';

  @override
  String get homeTileImprove => 'Izboljšaj';

  @override
  String get audioLearningLastToday => 'danes';

  @override
  String get audioLearningLastYesterday => 'pred 1d';

  @override
  String get latencyCalGood => 'Meritev je uspela in je samodejno shranjena.';

  @override
  String get feedbackSent => 'Poslano';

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
  String get reportIntro => 'Povej, kaj se je zgodilo ali kaj naj izboljšamo.';

  @override
  String get reportSentBody => 'Tvoja povratna informacija je na poti. Hvala!';

  @override
  String get reportDone => 'Končano';

  @override
  String get audioIntro =>
      'Crowd se sam prilagodi telefonu. Preveri usklajenost luči ali izmeri zamik, če zamujajo.';

  @override
  String get audioStatusNone => 'Še ne';

  @override
  String get audioTimingNone => 'Ni izmerjeno';

  @override
  String get latencyCalChecking => 'Pripravljam telefon …';

  @override
  String get latencyCalReady => 'Zvočnik, glasnost in prostor so preverjeni.';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count telefonov',
      few: '$count telefoni',
      two: '$count telefona',
      one: '$count telefon',
    );
    return '$_temp0';
  }

  @override
  String audioLearningLastDaysAgo(Object count) {
    return 'pred ${count}d';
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
  String audioDetailLine(
    Object db,
    Object kept,
    Object played,
    Object verdict,
  ) {
    return 'Slišani toni $kept od $played · hrup $db dB, $verdict';
  }

  @override
  String audioDetailDelay(Object measured, Object reported) {
    return 'Telefon poroča $reported ms, dejansko $measured ms';
  }

  @override
  String get groupPublicLabel => 'Javni šov';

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
  String get groupGuestEffectsOffSub => 'Gostje prikazujejo tvoj učinek';

  @override
  String get showBrightnessMusicSub => 'Svetleje, ko je glasba glasnejša';

  @override
  String get showBrightnessSteadySub => 'Ena stalna svetlost';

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
  String get netExcellentBody =>
      'Telefoni na istem omrežju kot ta šov najdejo sami. Nekatera omrežja za goste to blokirajo.';

  @override
  String get netGoodBody =>
      'Omrežje ni potrebno: telefoni se s tem pogovarjajo neposredno. Prvih nekaj je najhitrejših. Samo telefoni Android v bližini.';

  @override
  String get netPoorBody =>
      'Omrežje ni potrebno: telefoni se s tem pogovarjajo neposredno, a počasi. Le nekaj telefonov Android v bližini.';

  @override
  String get netOfflineBody2 =>
      'Drugi telefoni tega še ne najdejo. Šov na tem telefonu vseeno deluje.';

  @override
  String get netImproveTitle => 'Kako izboljšati';

  @override
  String get netTipsExcellent => 'Gostje naj bodo na istem omrežju kot ti.';

  @override
  String get netTipsLink =>
      'Za več gostov naj bodo vsi telefoni na enem omrežju: doma, v lokalu ali na dostopni točki enega telefona.\nTelefoni naj bodo blizu tvojega.\nCrowdu dovoli »Naprave v bližini«.';

  @override
  String get netTipsOffline =>
      'Vsi telefoni naj bodo na enem omrežju: doma, v lokalu ali na dostopni točki enega telefona.';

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
  String get enterCodeTitle => 'Vnesi kodo';

  @override
  String get enterCodeHint => '6-mestna koda';

  @override
  String get enterCodeInvalid => 'Vnesi veljavno 6-mestno kodo (A–Z, 2–9).';

  @override
  String get enterCodeJoinCta => 'Pridruži se';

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
  String get settingsFlashDisabled => 'Svetilka je izklopljena v nastavitvah';

  @override
  String get settingsFlashEnable => 'Vklopi';

  @override
  String get settingsFlashNoHardware => 'Ta naprava nima svetilke';

  @override
  String get errorSurfaceTitle => 'Nekaj se je ustavilo';

  @override
  String get errorSurfaceBody => 'Vrni se nazaj ali znova odpri Crowd.';

  @override
  String get settingsBrightnessLabel => 'Svetlost';

  @override
  String get inviteCodePrefix => 'Koda';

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
  String get dndPromptBodyIos =>
      'Da ti nič ne skoči čez lučke, pred šovom potegni navzdol iz zgornjega desnega kota in tapni luno (Ne moti).';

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
  String get settingsBetaGetBeat => 'Ali so luči sledile ritmu';

  @override
  String get settingsBetaGetCrash =>
      'Ali se je aplikacija zataknila ali zaprla';

  @override
  String get settingsBetaGetPhone => 'Model telefona in različica sistema';

  @override
  String get settingsBetaNever => 'Nikoli tvojega zvoka, imena ali lokacije';

  @override
  String get settingsBetaDeleteAsk => 'Želiš, da jih izbrišemo? ';

  @override
  String get homeEventName => 'Ime dogodka';

  @override
  String get homeEventYours => 'Tukaj je lahko tvoj dogodek';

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
  String get settingsTestNotification => 'Testno obvestilo (10 s)';

  @override
  String get settingsTestNotificationScheduled =>
      'Obvestilo je nastavljeno čez 10 s. Zakleni telefon za predogled.';

  @override
  String get settingsHideNotifications => 'Skrij obvestila med šovom';

  @override
  String get iosShowDndTip =>
      'Za čist zaslon potegni z desnega vrha in tapni Ne moti.';

  @override
  String get settingsIosStageSilence => 'Samodejno Ne moti (Shortcuts)';

  @override
  String get settingsIosStageSilenceHint =>
      'Če se obvestila še prikazujejo, v Nastavitve → Fokus → Ne moti → Možnosti izberi Utišaj obvestila: Vedno.';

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
}

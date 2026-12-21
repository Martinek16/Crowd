// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get homeTaglinePrefix => 'Transformez votre téléphone en ';

  @override
  String get homeTaglineHighlight => 'spectacle lumineux';

  @override
  String get homeWorksOffline => 'FONCTIONNE HORS LIGNE';

  @override
  String get homeNoLogin => 'SANS CONNEXION';

  @override
  String get settingsAndPrivacy => 'Options';

  @override
  String get joinGroupTitle => 'Rejoindre le groupe';

  @override
  String get joinGroupSubtitle => 'Rejoins le show d\'un ami';

  @override
  String get homeStartTitle => 'Lancer le show';

  @override
  String get homeStartSubtitle => 'Transforme la musique en couleur';

  @override
  String get usernameChooseTitle => 'Choisissez un nom d\'utilisateur';

  @override
  String get usernameChooseSubtitle =>
      'Utilisez le même nom d\'utilisateur sur n\'importe quel appareil pour accéder à vos événements.';

  @override
  String get usernameErrMin => 'Minimum 3 caractères';

  @override
  String get usernameErrMax => 'Maximum 20 caractères';

  @override
  String get usernameErrChars => 'Lettres, chiffres et _ uniquement';

  @override
  String get usernameErrNotFound =>
      'Nom d\'utilisateur introuvable. Contactez le support pour obtenir l\'accès.';

  @override
  String get actionContinue => 'Continuer';

  @override
  String get betaTitle => 'Rejoindre le programme bêta';

  @override
  String get betaInfoDevice => 'Modèle de l\'appareil et version de l\'OS';

  @override
  String get betaInfoNetwork => 'Type de réseau (Wi-Fi / NAN / BLE)';

  @override
  String get betaInfoPerformance =>
      'Performances de l\'app et qualité de la synchronisation';

  @override
  String get betaInfoNoPersonal =>
      'Aucun contact, identifiant personnel ni historique d\'utilisation';

  @override
  String get betaJoin => 'Rejoindre la bêta';

  @override
  String get betaSkip => 'Plus tard';

  @override
  String get actionCancel => 'Annuler';

  @override
  String get actionApply => 'Appliquer';

  @override
  String get actionDone => 'Terminé';

  @override
  String get actionExit => 'Quitter';

  @override
  String get actionGotIt => 'Compris';

  @override
  String get actionTryAgain => 'Réessayer';

  @override
  String get actionStartShow => 'Lancer le show';

  @override
  String get actionReconnect => 'Se reconnecter';

  @override
  String get actionConnect => 'Se connecter';

  @override
  String get actionSkip => 'Passer';

  @override
  String get actionSend => 'Envoyer';

  @override
  String get actionGoBack => 'Retour';

  @override
  String get actionDismiss => 'Fermer';

  @override
  String get actionCopy => 'Copier';

  @override
  String get micAccessNeeded => 'Accès au microphone requis';

  @override
  String get micAllow => 'Autoriser le microphone';

  @override
  String get orgMyEvents => 'Mes événements';

  @override
  String get orgNew => 'Nouveau';

  @override
  String get orgNoEventsTitle => 'Aucun événement';

  @override
  String get orgNoEventsBody =>
      'Crée ton premier événement et prends le contrôle de ton spectacle lumineux.';

  @override
  String get orgCreateEvent => 'Créer un événement';

  @override
  String get orgNewEvent => 'Nouvel événement';

  @override
  String get orgRenameEvent => 'Renommer l\'événement';

  @override
  String get orgEnterEventName => 'Saisis un nom d\'événement';

  @override
  String get orgEditEvent => 'Modifier l\'événement';

  @override
  String get orgEditEventDesc => 'Changer le nom ou l\'icône';

  @override
  String get orgDeleteEvent => 'Supprimer l\'événement';

  @override
  String get orgDeleteEventDesc =>
      'Supprime définitivement l\'événement et toutes ses données';

  @override
  String orgDeleteConfirm(String name) {
    return 'Supprimer « $name » ?';
  }

  @override
  String get orgDelete => 'Supprimer';

  @override
  String get orgSave => 'Enregistrer';

  @override
  String get orgLoadFailed => 'Impossible de charger les événements.';

  @override
  String get orgCreateFailed =>
      'Impossible de créer l\'événement. Vérifie ta connexion internet.';

  @override
  String get orgSaveFailed =>
      'Impossible d\'enregistrer les modifications. Vérifie ta connexion.';

  @override
  String get orgDeleteFailed => 'Impossible de supprimer l\'événement.';

  @override
  String get orgNeverOpened => 'Jamais ouvert';

  @override
  String get orgToday => 'Aujourd\'hui';

  @override
  String get orgYesterday => 'Hier';

  @override
  String orgDaysAgo(int n) {
    return 'il y a $n j';
  }

  @override
  String orgWeeksAgo(int n) {
    return 'il y a $n sem';
  }

  @override
  String orgMonthsAgo(int n) {
    return 'il y a $n mois';
  }

  @override
  String get commonLive => 'LIVE';

  @override
  String get commonDemo => 'DEMO';

  @override
  String get startupUpdateTitle => 'Mise à jour requise';

  @override
  String get startupUpdateBody =>
      'Veuillez mettre à jour Crowd vers la dernière version pour continuer.';

  @override
  String get startupUpdateAction => 'J\'ai mis à jour, continuer';

  @override
  String get introMicNote =>
      'Crowd utilise le micro seulement pour entendre le rythme. Le son n’est jamais enregistré ni envoyé.';

  @override
  String get introFlashNotice =>
      'Lumières vives et clignotantes — prudence si tu es sensible à la lumière.';

  @override
  String get privacyResetTitle => 'Réinitialiser l\'apprentissage audio ?';

  @override
  String get privacyResetDone =>
      'Apprentissage audio réinitialisé aux valeurs par défaut.';

  @override
  String get audioLearningTitle => 'Calibré pour ce téléphone';

  @override
  String get audioLearningWhatTitle => 'Ce que c\'est';

  @override
  String get audioLearningWhatBody =>
      'Le micro de chaque téléphone entend la musique un peu différemment. Crowd apprend comment le tien réagit et adapte sa détection du rythme en conséquence — pour que le show soit plus précis spécifiquement sur ton appareil.';

  @override
  String get audioLearningHowTitle => 'Comment ça marche';

  @override
  String get audioLearningHowBody =>
      'Après chaque show, Crowd évalue à quel point les lumières ont suivi la musique et ajuste doucement ses propres réglages audio. Tout se passe entièrement sur ton téléphone — aucun son n\'est enregistré ni conservé, et rien n\'est jamais envoyé.';

  @override
  String get audioLearningWhenTitle => 'Quand réinitialiser';

  @override
  String get audioLearningWhenBody =>
      'Si les lumières te semblent un jour décalées par rapport au rythme — par exemple après avoir utilisé l\'app dans une pièce très différente ou avec une nouvelle sono — réinitialise le réglage pour effacer ce qui a été appris et repartir de zéro.';

  @override
  String get audioLearningResetWarn =>
      'Ceci efface définitivement le réglage appris sur ce téléphone. Tes prochains shows réapprendront depuis le début.';

  @override
  String get audioLearningResetCta => 'Effacer les données';

  @override
  String get audioLearningResetConfirm => 'Oui, réinitialiser le réglage';

  @override
  String get audioLearningCancel => 'Annuler';

  @override
  String get latencyCalTitle => 'Retard du haut-parleur';

  @override
  String get latencyCalCta => 'Mesurer';

  @override
  String get latencyCalRunning =>
      'À l\'écoute… restez silencieux quelques secondes.';

  @override
  String get latencyCalNoisy => 'Trop de bruit de fond — non enregistrée.';

  @override
  String get latencyCalFailed => 'La mesure a échoué — réessayez.';

  @override
  String get settingsVersionDate => 'Juin 2026';

  @override
  String get settingsSetup => 'Ton show';

  @override
  String get settingsColorPalette => 'Palette de couleurs';

  @override
  String get settingsFlashNote => 'Utilise la lampe torche, sans couleurs';

  @override
  String get settingsEffectStyle => 'Style d\'effet';

  @override
  String get settingsStarting => 'Démarrage…';

  @override
  String get settingsOnline => 'En direct';

  @override
  String get settingsInviteGuests => 'Inviter des invités';

  @override
  String get settingsGroupMode => 'Invités';

  @override
  String get settingsHostGroup => 'Laisser les autres rejoindre';

  @override
  String get settingsJoinCode => 'Code d\'accès';

  @override
  String get groupVisibleNearby => 'Visible à proximité';

  @override
  String get groupQrOnly => 'QR seulement';

  @override
  String get groupSharingOff => 'Désactivé';

  @override
  String get groupLetOthersJoinSub =>
      'D\'autres téléphones peuvent rejoindre ce show';

  @override
  String groupPhonesJoined(int count) {
    return '$count connectés';
  }

  @override
  String get groupOnlyYourPhone => 'Seulement ton téléphone';

  @override
  String get paletteCustom => 'Personnalisée';

  @override
  String get settingsEditShow => 'Modifier le show';

  @override
  String get settingsShowIcon => 'Icône';

  @override
  String get settingsShowIconHint => 'Appuie sur l\'icône pour en changer';

  @override
  String get groupVisibleNearbyLabel => 'Visible par les personnes à proximité';

  @override
  String get groupVisibleNearbySub =>
      'Toute personne à proximité peut rejoindre';

  @override
  String get groupQrOnlySub => 'Uniquement par code QR';

  @override
  String get groupStatusStarting => 'Démarrage…';

  @override
  String get groupStatusLiveWifi => 'En direct · Sur Wi-Fi';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'En direct · Sur Wi-Fi : $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'En direct · Wi-Fi direct';

  @override
  String get groupStatusLiveNoNetwork => 'En direct · Aucun réseau';

  @override
  String get groupPrivateShort => 'Privé';

  @override
  String get groupPrivateHiddenDesc =>
      'Masqué aux alentours · rejoindre par QR seulement';

  @override
  String groupJoinedOf(int joined, int max) {
    return '$joined/$max connectés';
  }

  @override
  String groupUpToOnWifi(int count) {
    return 'Jusqu’à $count en Wi-Fi';
  }

  @override
  String get groupCodeCopied => 'Code copié';

  @override
  String get actionShare => 'Partager';

  @override
  String get settingsConfigureNameGuest =>
      'Configurer le nom et les paramètres des invités';

  @override
  String get settingsCustomColors => 'Palette personnalisée';

  @override
  String get settingsColor1 => 'Couleur 1';

  @override
  String get settingsColor2 => 'Couleur 2';

  @override
  String get settingsSwapColors => 'Inverser les couleurs';

  @override
  String get settingsColorsMustDiffer =>
      'Choisis deux couleurs nettement différentes';

  @override
  String get settingsLightness => 'Luminosité';

  @override
  String get settingsAutoContrast => 'Contraste auto';

  @override
  String get settingsCvdWarning => 'Contraste faible pour le daltonisme';

  @override
  String get settingsCvdFix => 'Ajuster';

  @override
  String get effectBasic => 'Basique';

  @override
  String get effectPulse => 'Pulsation';

  @override
  String get effectFlow => 'Flux';

  @override
  String get effectFlash => 'Flash';

  @override
  String get shareBody => 'Rejoignez mon spectacle lumineux Crowd !';

  @override
  String get shareSubject => 'Spectacle lumineux Crowd';

  @override
  String get netWifi => 'Wi-Fi';

  @override
  String get netWifiBody =>
      'Chaque téléphone se synchronise via ton Wi-Fi, pour que tout le spectacle lumineux reste parfaitement rythmé. Les invités peuvent rejoindre depuis n\'importe où sur le même réseau, sans internet.';

  @override
  String get netNanTitle => 'Sans routeur — synchronisation directe';

  @override
  String get netNanBody =>
      'Aucun routeur Wi-Fi nécessaire : les téléphones se connectent directement entre eux. Ça marche partout, mais la portée et le nombre d\'invités sont plus limités.';

  @override
  String get netOfflineTitle => 'Aucun réseau';

  @override
  String get netOfflineBody =>
      'Aucun réseau détecté, les autres téléphones ne voient donc pas encore celui-ci. Tu peux quand même lancer un spectacle lumineux en solo sur cet appareil.';

  @override
  String get netHowLabel => 'Comment ça marche';

  @override
  String get netImproveLabel => 'Connecter plus';

  @override
  String get netNanImprove =>
      'Mets tous les téléphones sur le même Wi-Fi — même sans internet — pour couvrir toute la salle et accueillir plus d\'invités.';

  @override
  String get netOfflineImprove =>
      'Active le Wi-Fi et rejoins un réseau pour que les téléphones se trouvent. Sur Android, tu peux aussi héberger les téléphones proches avec le Wi-Fi éteint.';

  @override
  String get capUpTo20 => 'Jusqu\'à 20 invités';

  @override
  String get capUpTo8 => 'Jusqu\'à 8 invités';

  @override
  String capUpToGuests(int count) {
    return 'Jusqu\'à $count invités';
  }

  @override
  String get capSoloOnly => 'Solo uniquement';

  @override
  String get groupCapacity => 'Capacité';

  @override
  String get netConnectingBest => 'Connexion au meilleur réseau…';

  @override
  String get netWifiConnected => 'Wi-Fi connecté';

  @override
  String get netNoRouterP2p => 'Sans routeur — synchronisation directe';

  @override
  String get netNoNetworkDetected => 'Aucun réseau détecté';

  @override
  String get groupMaxGuests => 'Invités max.';

  @override
  String groupConnected(int count) {
    return '$count connecté(s)';
  }

  @override
  String get groupLimitJoin => 'Limiter le nombre de participants';

  @override
  String get groupSecurity => 'Sécurité';

  @override
  String get groupPrivateEvent => 'Show privé';

  @override
  String get groupPrivateDescOn =>
      'Rejoindre uniquement via code QR ou saisie manuelle du code';

  @override
  String get groupPrivateDescOff => 'Visible par tous à proximité sans code';

  @override
  String get groupLockPin => 'Verrouiller avec un PIN';

  @override
  String get groupLockPinDescOn =>
      'Les invités ont besoin d\'un PIN à 4 chiffres';

  @override
  String get groupLockPinDescOff =>
      'Toute personne disposant du code peut rejoindre';

  @override
  String get groupEnterPinError => 'Saisissez un PIN à 4 chiffres';

  @override
  String get groupSetup => 'Configuration du groupe';

  @override
  String get groupEventName => 'Nom du show';

  @override
  String get groupInvite => 'Inviter';

  @override
  String get groupShowQr => 'Afficher le code QR';

  @override
  String get groupShowQrDesc =>
      'Touchez pour ouvrir — scannez pour rejoindre instantanément';

  @override
  String get groupInviteFriends => 'Inviter des amis';

  @override
  String get groupInviteFriendsDesc =>
      'Scannez pour rejoindre · touchez pour partager';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Connexion à « $ssid » — appuie sur Rejoindre sur l\'invite système';
  }

  @override
  String get groupModeJoinTitle => 'Rejoindre le groupe';

  @override
  String get groupModeSearchHint => 'Saisissez le nom ou le code du groupe';

  @override
  String get groupModeNoWifiSearching =>
      'Pas de Wi-Fi — recherche directe des appareils à proximité';

  @override
  String get groupModeLiveEvents => 'Événements en direct';

  @override
  String get groupModeNoMatching => 'Aucun groupe correspondant';

  @override
  String get groupModeNoGroups => 'Aucun groupe trouvé';

  @override
  String get groupModeTryDifferent =>
      'Essayez un autre nom ou saisissez un code';

  @override
  String get groupModePullRefresh =>
      'Tirez vers le bas pour actualiser ou saisissez un code ci-dessus';

  @override
  String get groupModeHideSearch => 'Masquer la recherche';

  @override
  String get groupModeSearchScan => 'Rechercher ou scanner un code';

  @override
  String get qrScanTitle => 'Scanner le code QR';

  @override
  String get qrScanHint => 'Pointez vers un code QR de groupe';

  @override
  String get qrScanChecking => 'Vérification…';

  @override
  String get qrScanNotFound =>
      'Ce groupe n\'est pas actif — vérifie le code ou réessaie';

  @override
  String get qrScanTryAnyway => 'Essayer quand même';

  @override
  String get invalidQrTitle => 'Code QR invalide';

  @override
  String get invalidQrBody =>
      'Ce code n\'appartient pas à un événement Crowd.\nScannez le code QR fourni lors de l\'événement.';

  @override
  String get groupCardRecent => 'RÉCENT';

  @override
  String get groupCardPrivate => 'PRIVÉ';

  @override
  String get eventNoNetworkBody =>
      'Aucun réseau — connecte-toi au même Wi-Fi que l\'hôte, ou garde les téléphones proches pour le mode hors ligne';

  @override
  String get eventErrWrongPin => 'PIN incorrect — réessayez';

  @override
  String get eventErrNotFound => 'Groupe introuvable — vérifie le code';

  @override
  String get eventErrFull => 'Ce groupe est complet';

  @override
  String get eventErrLateJoin =>
      'Le spectacle a déjà commencé — l\'adhésion tardive est désactivée';

  @override
  String get eventErrQrOnly => 'Code QR requis — scannez le code sur place';

  @override
  String get eventErrRejected =>
      'Impossible de rejoindre — appuie sur Se connecter pour réessayer';

  @override
  String get eventHostNotRespondingNearby =>
      'L\'hôte ne répond pas — rapproche-toi de l\'appareil de l\'hôte';

  @override
  String get eventHostNotRespondingWifi =>
      'L\'hôte ne répond pas — vérifie que les deux téléphones sont sur le même Wi-Fi, ou garde-les proches pour le mode hors ligne';

  @override
  String get eventFlashWarning =>
      'Ce spectacle peut comporter des lumières clignotantes. Déconseillé en cas d\'épilepsie photosensible.';

  @override
  String get eventJoiningByCode => 'Connexion par code';

  @override
  String get eventPinRequired => 'PIN requis';

  @override
  String get eventEnterPin => 'Saisis le PIN à 4 chiffres';

  @override
  String get eventOrganizedBadge => 'ÉVÉNEMENT ORGANISÉ';

  @override
  String eventMembersListening(String count) {
    return '$count à l\'écoute';
  }

  @override
  String get eventDetailConnection => 'Connexion';

  @override
  String get eventDetailGuests => 'Invités';

  @override
  String get eventDetailAccess => 'Accès';

  @override
  String get eventConnManualCode => 'Code manuel';

  @override
  String get eventConnUnknown => 'Inconnu';

  @override
  String get eventConnNearbyShort => 'À proximité';

  @override
  String get eventConnLimitedShort => 'Limité';

  @override
  String get eventConnTypeOnJoin => 'Type de connexion déterminé à l\'adhésion';

  @override
  String get eventConnTriesWifi =>
      'L\'app essaie d\'abord le Wi-Fi, puis les appareils à proximité';

  @override
  String get eventConnUseJoinScreen =>
      'Utilisez l\'écran Rejoindre pour découvrir automatiquement la salle et obtenir une connexion plus fluide';

  @override
  String get eventConnNearby => 'À proximité (Wi-Fi Aware)';

  @override
  String get eventConnLimitedCapacity => 'Capacité limitée';

  @override
  String get eventConnDirectDevice =>
      'Direct d\'appareil à appareil · aucun routeur nécessaire';

  @override
  String get eventConnRange30 => 'Portée jusqu\'à ~30 m · comme le Wi-Fi';

  @override
  String get eventConnBestGroups30 =>
      'Idéal pour les groupes jusqu\'à ~30 appareils';

  @override
  String get eventConnJoinSameWifi =>
      'Rejoignez le même réseau Wi-Fi pour jusqu\'à ~100 invités';

  @override
  String get eventConnKeepForeground =>
      'Gardez l\'app au premier plan pendant le spectacle';

  @override
  String get eventConnWifiNetwork => 'Réseau Wi-Fi';

  @override
  String get eventConnOptimal => 'Optimal';

  @override
  String get eventConnSameLocalNet => 'Même réseau local que l\'hôte';

  @override
  String get eventConnSupports100 => 'Prend en charge jusqu\'à ~100 invités';

  @override
  String get eventConnBestSync =>
      'Meilleure qualité de synchronisation et portée';

  @override
  String get eventConnCurrent => 'Actuel';

  @override
  String get eventConnBestType =>
      'Vous utilisez le meilleur type de connexion. Gardez l\'app au premier plan pendant le spectacle.';

  @override
  String get eventConnHowToImprove => 'Comment améliorer';

  @override
  String get visSessionAutoClose =>
      'La session se fermera automatiquement dans 5 minutes (limite de 4 h).';

  @override
  String get visHostNotFound => 'Hôte introuvable';

  @override
  String get visHostDisconnected => 'Hôte déconnecté';

  @override
  String get visSwipeToChange => 'Balayez pour changer';

  @override
  String get visTapToExit => 'Appuie 3× pour quitter';

  @override
  String get visHoldToExit => 'Maintiens pour quitter';

  @override
  String get visBeatSyncQuestion =>
      'La synchronisation du rythme était-elle bonne ?';

  @override
  String get visBeatSyncHelp => 'Nous aide à améliorer la détection du BPM';

  @override
  String get visFeedbackHint => 'Autre chose ? (facultatif)';

  @override
  String get visPaused => 'En pause';

  @override
  String get visUntilShowStarts => 'avant le début du spectacle';

  @override
  String get visHostAdjusting => 'L\'hôte ajuste les paramètres';

  @override
  String get visShowEnded => 'Spectacle terminé';

  @override
  String get visStartingSoon => 'Commence bientôt';

  @override
  String get visHostMayHaveLeft => 'L\'hôte a peut-être quitté la session.';

  @override
  String get visHostOffline => 'L\'hôte est hors ligne ou hors de portée.';

  @override
  String get visNoAudio => 'Aucun son détecté';

  @override
  String get visNoAudioBlocked =>
      'Le micro est bloqué. Active-le dans les Paramètres.';

  @override
  String get visNoAudioPermission => 'L\'autorisation du micro est nécessaire.';

  @override
  String get visNoAudioMicBusy => 'Une autre app utilise le micro.';

  @override
  String get visNoAudioPlayMusic =>
      'Lance de la musique à proximité ou rapproche-toi de l\'enceinte.';

  @override
  String get visNoAudioTapHide => 'Touche pour masquer pendant ce show';

  @override
  String get visNoAudioTapRetry => 'Touche pour réessayer';

  @override
  String get visNoAudioTapAllow => 'Touche pour autoriser le micro';

  @override
  String get visNoAudioTapSettings => 'Touche pour ouvrir les Paramètres';

  @override
  String get visRaffleWinner => 'Gagnant';

  @override
  String get visIsWinner => 'est le gagnant !';

  @override
  String get betaConfirmEnableTitle => 'Aider à améliorer Crowd ?';

  @override
  String get betaConfirmDisableTitle => 'Arrêter de partager ?';

  @override
  String get betaConfirmDisableBody =>
      'Ton téléphone n\'enverra plus rien. C\'est tout à fait bien — tu peux le réactiver quand tu veux.';

  @override
  String get betaConfirmEnableCta => 'Oui, aider';

  @override
  String get betaConfirmDisableCta => 'Désactiver';

  @override
  String get betaPointHelp =>
      'Tu testes une version préliminaire — et tu aides à la façonner';

  @override
  String get betaPointData => 'L\'usage affine la détection du rythme';

  @override
  String get betaPointPrivate => 'Jamais ton audio, nom ou position';

  @override
  String get netWifiImprove =>
      'Garde tous les téléphones sur le même Wi-Fi et près du routeur : c\'est ainsi que le plus d\'invités restent parfaitement synchronisés.';

  @override
  String get netKeepStrongLabel => 'Garder une bonne sync';

  @override
  String get introHostTitle => 'Tu es l\'hôte';

  @override
  String get introGuestTitle => 'Tu es connecté';

  @override
  String get introSwipeEffect =>
      'Balaie à gauche ou à droite pour changer d\'effet';

  @override
  String get introTapExit => 'Tape 3 fois sur l\'écran pour quitter';

  @override
  String get introTapToStart => 'Tape n\'importe où pour commencer';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

  @override
  String get buildUnidentifiedBanner =>
      'Build not identified — telemetry is OFF';

  @override
  String get audioAdvanced => 'En savoir plus';

  @override
  String audioFactAccuracyMs(int ms) {
    return '±$ms ms';
  }

  @override
  String audioFactTweaksN(int count) {
    return '$count réglages ajustés';
  }

  @override
  String get audioFactLock => 'Lumières en rythme';

  @override
  String get audioLockGood => 'Super';

  @override
  String get audioLockFair => 'Correct';

  @override
  String get audioLockWeak => 'Instable';

  @override
  String get audioFactsDetail => 'Détails de la mesure';

  @override
  String get audioDetailTones => 'Tonalités entendues';

  @override
  String get audioDetailRoom => 'Pièce pendant la mesure';

  @override
  String get audioDetailReported => 'Le téléphone annonçait';

  @override
  String get audioDetailMeasured => 'Réellement mesuré';

  @override
  String get audioLockNone => 'Aucun show';

  @override
  String get audioLockHintNone =>
      'Indique comment s\'est passé ton dernier show.';

  @override
  String get audioLockHintWeak =>
      'Rapproche-toi de l\'enceinte ou monte le son.';

  @override
  String get audioTimingDone => 'Corrigé';

  @override
  String get audioTimingHintNone =>
      'Appuie sur Mesurer si les lumières semblent en retard.';

  @override
  String get audioTimingHintDone =>
      'Les lumières sont calées pour tomber sur le temps.';

  @override
  String get audioLearningHint => 'Crowd s\'ajuste un peu après chaque show.';

  @override
  String get audioDetailCorrection => 'Correction du retard';

  @override
  String get audioDetailScore => 'Score de rythme, dernier show';

  @override
  String get audioDetailQuiet => 'assez calme';

  @override
  String get audioDetailLoud => 'trop bruyant';

  @override
  String get audioWhatMeasure =>
      '« Mesurer » joue quelques tonalités de test et mesure quand le micro les entend. Ce retard est soustrait, pour que les lumières tombent sur le temps.';

  @override
  String get audioWhatReset =>
      '« Réinitialiser » efface ce que ce téléphone a appris en écoutant la musique. À utiliser seulement si les lumières se sont dégradées.';

  @override
  String get latencyCalOk => 'Mesure réussie.';

  @override
  String get latencyCalFailHeadset =>
      'Débranchez les écouteurs — il faut le haut-parleur du téléphone.';

  @override
  String get latencyCalFailMusic => 'Arrêtez la musique sur ce téléphone.';

  @override
  String get latencyCalFailVolume => 'Augmentez le volume média.';

  @override
  String get latencyCalFailNoise => 'Trop de bruit ici — mesurez au calme.';

  @override
  String get latencyCalFailNoSignal =>
      'Le micro n’a pas entendu le haut-parleur — silencieux ou couvert ?';

  @override
  String get latencyCalFailMic => 'Une autre app utilise le micro.';

  @override
  String get latencyCalFailShow => 'Arrêtez d’abord le spectacle lumineux.';

  @override
  String get feedbackSend => 'Envoyer';

  @override
  String get feedbackHint =>
      'Que s\'est-il passé ? Plus de détails, mieux c\'est.';

  @override
  String get feedbackContactHint =>
      'E-mail (facultatif, si tu veux une réponse)';

  @override
  String get homeHeadline => 'Un battement.\nToutes les lumières.';

  @override
  String get homeNearbyFind => 'Trouver des shows à proximité';

  @override
  String get homeNearbyFindMeta => 'Appuie pour chercher';

  @override
  String get homeNearbyNone => 'Aucun show à proximité';

  @override
  String get homeNearbyNoneMeta => 'Touchez pour chercher à nouveau';

  @override
  String get homeNearbySearching => 'Recherche…';

  @override
  String get homeNearbyJoin => 'Appuie pour rejoindre';

  @override
  String get homeNearbyMany => 'Shows à proximité';

  @override
  String get homeNearbyChoose => 'Appuie pour choisir';

  @override
  String get homeNearbyOffline => 'Pas de réseau';

  @override
  String get homeNearbyOfflineMeta => 'Activez le Wi-Fi pour trouver des shows';

  @override
  String get nearbySheetTitle => 'Shows à proximité';

  @override
  String get homeTileFeedback => 'Retour';

  @override
  String get homeTileAudio => 'Audio';

  @override
  String get homeTilePrivacy => 'Confidentialité';

  @override
  String get homeTileSettings => 'Réglages';

  @override
  String get homeTileFollow => 'Suis-nous';

  @override
  String get settingsDarkMode => 'Mode sombre';

  @override
  String get settingsDeleteData => 'Supprimer mes données';

  @override
  String get settingsBetaTitle => 'Aide-nous à améliorer Crowd';

  @override
  String get settingsBetaBody =>
      'Après chaque show, ton téléphone nous envoie un court rapport anonyme sur le fonctionnement des lumières.';

  @override
  String get settingsBetaNote =>
      'Le son n\'est jamais enregistré. Les données sont conservées sous un identifiant aléatoire, pas sous ton nom. Tu peux désactiver le partage à tout moment.';

  @override
  String get settingsSectionShow => 'Show lumineux';

  @override
  String get settingsSectionGeneral => 'Général';

  @override
  String get settingsDeleteBody =>
      'Supprime définitivement les journaux anonymes de session et de plantage liés à ce téléphone et désactive le partage.';

  @override
  String get settingsDeleteConfirmCta => 'Supprimer définitivement';

  @override
  String get settingsDeleteSuccess => 'Tes données ont été supprimées.';

  @override
  String get settingsDeleteFailed =>
      'Impossible de supprimer pour le moment. Vérifie ta connexion et réessaie.';

  @override
  String get homeTileWebsite => 'Site web';

  @override
  String get settingsLanguage => 'Langue';

  @override
  String get settingsPermissions => 'Autorisations';

  @override
  String get settingsTerms => 'Conditions d\'utilisation';

  @override
  String get settingsLicenses => 'Licences';

  @override
  String get settingsAbout => 'À propos';

  @override
  String get aboutTagline =>
      'Fait de chaque téléphone une partie du show lumière.';

  @override
  String get aboutPrivacy => 'Politique de confidentialité';

  @override
  String get aboutLicences => 'Licences open source';

  @override
  String get aboutContact => 'Contact';

  @override
  String get aboutEmail => 'E-mail';

  @override
  String get aboutEmailCopied => 'Adresse e-mail copiée';

  @override
  String get settingsMusicBrightness => 'La luminosité suit la musique';

  @override
  String get settingsTorch => 'Autoriser la lampe torche';

  @override
  String get settingsLanguagePhone => 'Langue du téléphone';

  @override
  String get homeTileImprove => 'Améliorer';

  @override
  String get audioLearningLastToday => 'aujourd\'hui';

  @override
  String get audioLearningLastYesterday => 'il y a 1 j';

  @override
  String get latencyCalGood =>
      'Bonne mesure. Enregistrez-la pour affiner la synchronisation.';

  @override
  String get feedbackSent => 'Envoyé';

  @override
  String get feedbackErrorNetwork =>
      'Envoi impossible — vérifie ta connexion et réessaie.';

  @override
  String get feedbackErrorDetail => 'Ajoutez un peu plus de détails.';

  @override
  String get betaPointFix => 'Rapports de plantage, correctifs rapides';

  @override
  String get betaPointOff => 'Désactivable à tout moment';

  @override
  String get reportIntro =>
      'Dites-nous ce qui s’est passé ou ce qu’il faut améliorer.';

  @override
  String get reportSentBody => 'Ton retour est bien envoyé. Merci !';

  @override
  String get reportDone => 'Terminé';

  @override
  String get audioIntro =>
      'Crowd s\'adapte tout seul à ton téléphone. Ici tu vois si les lumières ont bien suivi la musique, et tu peux corriger un éventuel décalage.';

  @override
  String get audioStatusNone => 'Pas encore';

  @override
  String get audioTimingNone => 'Non mesuré';

  @override
  String get latencyCalChecking => 'Préparation du téléphone…';

  @override
  String get latencyCalReady => 'Haut-parleur, volume et pièce vérifiés.';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count téléphones',
      one: '1 téléphone',
    );
    return '$_temp0';
  }

  @override
  String audioLearningLastDaysAgo(Object count) {
    return 'il y a $count j';
  }

  @override
  String audioStatusLearned(int count) {
    return 'Après $count shows';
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
    return 'Tonalités entendues $kept sur $played · pièce $db dB, $verdict';
  }

  @override
  String audioDetailDelay(Object measured, Object reported) {
    return 'Le téléphone annonce $reported ms, réel $measured ms';
  }

  @override
  String get groupPublicLabel => 'Show public';

  @override
  String get groupPublicOnSub =>
      'Les téléphones à proximité le voient et peuvent le rejoindre';

  @override
  String get groupInvertLabel => 'Moitié inversée';

  @override
  String get groupInvertOffSub => 'Tous les téléphones brillent pareil';

  @override
  String get groupInvertOnSub =>
      'La moitié des téléphones brille dans l\'autre couleur';

  @override
  String get groupGuestEffectsOffSub => 'Les invités affichent ton effet';

  @override
  String get showBrightnessMusicSub => 'Plus lumineux quand la musique monte';

  @override
  String get showBrightnessSteadySub => 'Une luminosité constante';

  @override
  String groupPhonesJoinedOf(int count, int max) {
    return '$count/$max connectés';
  }

  @override
  String get netConnectionTitle => 'Connexion';

  @override
  String get netTierChecking => 'Vérification…';

  @override
  String get netTierExcellent => 'Excellente';

  @override
  String get netTierGood => 'Bonne';

  @override
  String get netTierPoor => 'Faible';

  @override
  String get netTierOffline => 'Pas de connexion';

  @override
  String netTierCapacity(int max) {
    return 'Jusqu’à $max invités';
  }

  @override
  String get netExcellentBody =>
      'Les téléphones sur le même réseau que celui-ci trouvent le show tout seuls. Certains réseaux invités le bloquent.';

  @override
  String get netGoodBody =>
      'Pas besoin de réseau : les téléphones parlent directement à celui-ci. Les premiers sont les plus rapides. Téléphones Android à proximité uniquement.';

  @override
  String get netPoorBody =>
      'Pas besoin de réseau : les téléphones parlent directement à celui-ci, mais lentement. Seulement quelques téléphones Android à proximité.';

  @override
  String get netOfflineBody2 =>
      'Les autres téléphones ne trouvent pas encore celui-ci. Le show tourne quand même sur ce téléphone.';

  @override
  String get netImproveTitle => 'Pour l’améliorer';

  @override
  String get netTipsExcellent =>
      'Les invités utilisent le même réseau que toi.';

  @override
  String get netTipsLink =>
      'Pour plus d\'invités, mets tous les téléphones sur un même réseau : à la maison, sur place ou le partage de connexion d\'un téléphone.\nGarde les téléphones près du tien.\nAutorise « Appareils à proximité » pour Crowd.';

  @override
  String get netTipsOffline =>
      'Mets tous les téléphones sur un même réseau : à la maison, sur place ou le partage de connexion d\'un téléphone.';

  @override
  String get netHeadChecking => 'Vérification de la connexion…';

  @override
  String get netHeadExcellent => 'Excellente connexion';

  @override
  String get netHeadGood => 'Bonne connexion';

  @override
  String get netHeadPoor => 'Connexion faible';

  @override
  String get netHeadOffline => 'Pas de connexion';

  @override
  String get eventErrNanWifiOff =>
      'Active le Wi-Fi pour la synchronisation directe (sans routeur requis).';

  @override
  String get eventErrHotspotUnavailable =>
      'Impossible de créer un point d\'accès pour les invités sans Wi-Fi. Active le Wi-Fi (sans routeur requis) et réessaie.';

  @override
  String get enterCodeTitle => 'Entrer le code';

  @override
  String get enterCodeHint => 'Code à 6 caractères';

  @override
  String get enterCodeInvalid =>
      'Saisis un code valide à 6 caractères (A–Z, 2–9).';

  @override
  String get enterCodeJoinCta => 'Rejoindre';

  @override
  String get startupUpdateOpenStore => 'Mettre à jour';

  @override
  String get permissionCameraTitle => 'Accès à la caméra requis';

  @override
  String get permissionCameraBody =>
      'Crowd a besoin de la caméra pour scanner les QR codes d\'événement. Active-la dans les Réglages.';

  @override
  String get permissionNearbyTitle => 'Appareils à proximité requis';

  @override
  String get permissionNearbyBody =>
      'Crowd utilise les appareils à proximité et le Bluetooth pour trouver et synchroniser les téléphones autour de toi. Active-les dans les Réglages.';

  @override
  String get actionOpenSettings => 'Ouvrir les réglages';

  @override
  String get settingsFlashDisabled =>
      'La lampe torche est désactivée dans les réglages';

  @override
  String get settingsFlashEnable => 'Activer';

  @override
  String get settingsFlashNoHardware => 'Aucun flash sur cet appareil';

  @override
  String get errorSurfaceTitle => 'Quelque chose s\'est arrêté';

  @override
  String get errorSurfaceBody =>
      'Reviens en arrière ou rouvre Crowd pour continuer.';

  @override
  String get settingsBrightnessLabel => 'Luminosité';

  @override
  String get inviteCodePrefix => 'Code';

  @override
  String get connFixRadioTitle => 'Laisse les autres téléphones te trouver';

  @override
  String get connFixRadioBody =>
      'Touche Activer, puis bascule l\'interrupteur dans la fenêtre qui s\'ouvre. Rien d\'autre à choisir.';

  @override
  String get connFixRadioAction => 'Activer';

  @override
  String get actionNotNow => 'Plus tard';

  @override
  String get connFixSameTitle => 'Les téléphones ne se voient pas encore';

  @override
  String get connFixSameBody =>
      'Mets tous les téléphones sur le même réseau : à la maison, sur place, ou active le partage de connexion sur un téléphone et connecte les autres dessus.';

  @override
  String get connFixSameBodyIos =>
      'Un iPhone ne trouve d\'autres téléphones que via un réseau commun. Ouvre Réglages sur chaque téléphone et choisis le même : à la maison, sur place ou le partage de connexion d\'un téléphone.';

  @override
  String get dndPromptTitle => 'Aucune interruption pendant le show';

  @override
  String get dndPromptBody =>
      'Crowd peut couper les appels et les notifications pendant les lumières, puis les remettre après. Touche Autoriser, puis active Crowd dans la liste.';

  @override
  String get dndPromptBodyIos =>
      'Pour que rien ne s\'affiche sur les lumières, avant le show glisse vers le bas depuis le coin supérieur droit et touche la lune (Ne pas déranger).';

  @override
  String get dndPromptAllow => 'Autoriser';

  @override
  String get homeNearbyNoPhones => 'Aucun autre téléphone visible';

  @override
  String get homeNearbyHowTo => 'Touche pour savoir quoi faire';

  @override
  String get betaConfirmEnableBody =>
      'Ton téléphone nous enverra des infos anonymes quand quelque chose ne va pas et quelles fonctions tu utilises — pour corriger les problèmes et mieux synchroniser les lumières avec la musique. Nous n\'entendons jamais ton audio et ne savons jamais qui tu es.';

  @override
  String get settingsBetaGetBeat => 'Si les lumières ont suivi le rythme';

  @override
  String get settingsBetaGetCrash => 'Si l\'app s\'est figée ou fermée';

  @override
  String get settingsBetaGetPhone =>
      'Le modèle de ton téléphone et la version du système';

  @override
  String get settingsBetaNever => 'Jamais ton son, ton nom ou ta position';

  @override
  String get settingsBetaDeleteAsk => 'Tu veux qu\'on les supprime ? ';

  @override
  String get homeEventName => 'Nom de l’événement';

  @override
  String get homeEventYours => 'Ton événement ici';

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

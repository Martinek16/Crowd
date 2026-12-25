// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppLocalizationsFr extends AppLocalizations {
  AppLocalizationsFr([String locale = 'fr']) : super(locale);

  @override
  String get homeStartTitle => 'Lancer le show';

  @override
  String get homeStartSubtitle => 'Transforme la musique en couleur';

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
  String get actionStartShow => 'Lancer le show';

  @override
  String get actionReconnect => 'Se reconnecter';

  @override
  String get actionConnect => 'Se connecter';

  @override
  String get actionGoBack => 'Retour';

  @override
  String get actionDismiss => 'Fermer';

  @override
  String get micAccessNeeded => 'Accès au microphone requis';

  @override
  String get micAllow => 'Autoriser le microphone';

  @override
  String get startupUpdateTitle => 'Mise à jour requise';

  @override
  String get startupUpdateBody =>
      'Veuillez mettre à jour Crowd vers la dernière version pour continuer.';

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
  String get settingsSetup => 'Ton show';

  @override
  String get settingsColorPalette => 'Palette de couleurs';

  @override
  String get settingsFlashNote => 'Utilise la lampe torche, sans couleurs';

  @override
  String get settingsEffectStyle => 'Style d\'effet';

  @override
  String get settingsOnline => 'En direct';

  @override
  String get settingsInviteGuests => 'Inviter des invités';

  @override
  String get settingsGroupMode => 'Invités';

  @override
  String groupPhonesJoined(int count) {
    return '$count connectés';
  }

  @override
  String get paletteCustom => 'Personnalisée';

  @override
  String get settingsEditShow => 'Modifier le show';

  @override
  String get settingsShowIcon => 'Icône';

  @override
  String get settingsShowIconHint => 'Appuie sur l\'icône pour en changer';

  @override
  String get settingsCustomColors => 'Palette personnalisée';

  @override
  String get settingsColor1 => 'Couleur 1';

  @override
  String get settingsColor2 => 'Couleur 2';

  @override
  String get settingsSwapColors => 'Inverser les couleurs';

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
  String get netConnectingBest => 'Connexion au meilleur réseau…';

  @override
  String get groupPrivateDescOn => 'Rejoindre uniquement via code QR';

  @override
  String get groupEventName => 'Nom du show';

  @override
  String get groupInvite => 'Inviter';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Connexion à « $ssid » — appuie sur Rejoindre sur l\'invite système';
  }

  @override
  String get qrScanTitle => 'Scanner le code QR';

  @override
  String get qrScanHint => 'Pointez vers un code QR de groupe';

  @override
  String get invalidQrTitle => 'Code QR invalide';

  @override
  String get invalidQrBody =>
      'Ce code n\'appartient pas à un événement Crowd.\nScannez le code QR fourni lors de l\'événement.';

  @override
  String get eventNoNetworkBody =>
      'Aucun réseau — connecte-toi au même Wi-Fi que l\'hôte, ou garde les téléphones proches pour le mode hors ligne';

  @override
  String get eventErrNotFound => 'Groupe introuvable — scannez à nouveau le QR';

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
  String get visSessionAutoClose =>
      'La session se fermera automatiquement dans 5 minutes (limite de 4 h).';

  @override
  String get visHostNotFound => 'Hôte introuvable';

  @override
  String get visHostDisconnected => 'Hôte déconnecté';

  @override
  String get visTapToExit => 'Appuie encore pour quitter';

  @override
  String get visLightTooWarm =>
      'Téléphone trop chaud. La lumière reviendra toute seule.';

  @override
  String get visTapForStatus => 'Appuie 2× : état et sortie';

  @override
  String get visHoldToExit => 'Maintiens pour quitter';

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
  String get betaPointData => 'L\'usage affine la détection du rythme';

  @override
  String get betaPointPrivate => 'Jamais ton audio, nom ou position';

  @override
  String get introHostTitle => 'Tu es l\'hôte';

  @override
  String get introGuestTitle => 'Tu es connecté';

  @override
  String get introTapExit =>
      'Appuie 2 fois sur l’écran pour voir l’état et quitter';

  @override
  String get introTapToStart => 'Tape n\'importe où pour commencer';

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
  String get feedbackHint => 'Décris le problème ou ton idée…';

  @override
  String get feedbackContactHint => 'E-mail (facultatif)';

  @override
  String get homeHeadline => 'Un battement.\nToutes les lumières.';

  @override
  String get homeNearbyFind => 'Trouver des shows à proximité';

  @override
  String get homeNearbyFindMeta => 'Appuie pour chercher';

  @override
  String get homeNearbyNone => 'Aucun show à proximité';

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
  String get homeTileSettings => 'Réglages';

  @override
  String get homeTileFollow => 'Suis-nous';

  @override
  String get settingsDeleteData => 'Supprimer mes données';

  @override
  String get settingsBetaTitle => 'Aide-nous à améliorer Crowd';

  @override
  String get settingsBetaBody =>
      'Les données anonymes de vos shows nous aident à améliorer Crowd.';

  @override
  String get settingsBetaNote =>
      'Le son n\'est jamais enregistré. Les données sont conservées sous un identifiant aléatoire, pas sous ton nom. Tu peux désactiver le partage à tout moment.';

  @override
  String get settingsSectionShow => 'Show lumineux';

  @override
  String get settingsSectionGeneral => 'Général';

  @override
  String get settingsDeleteBody =>
      'Supprime les journaux de session de ce téléphone et ce que l’app a retenu de tes shows, et désactive le partage. Les statistiques d’utilisation et rapports de plantage déjà envoyés à nos prestataires sont conservés.';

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
  String get feedbackErrorNetwork =>
      'Envoi impossible — vérifie ta connexion et réessaie.';

  @override
  String get feedbackErrorDetail => 'Ajoutez un peu plus de détails.';

  @override
  String get betaPointFix => 'Rapports de plantage, correctifs rapides';

  @override
  String get betaPointOff => 'Désactivable à tout moment';

  @override
  String get reportIntro => 'Un bug ou une idée ? Dis-le-nous.';

  @override
  String get reportSentBody => 'Ton retour est bien envoyé. Merci !';

  @override
  String get reportSentTitle => 'Envoyé';

  @override
  String get reportDone => 'Terminé';

  @override
  String get audioIntro =>
      'À quel point les lumières suivent la musique sur ce téléphone.';

  @override
  String get audioPageTitle => 'Audio du téléphone';

  @override
  String get audioResetTitle => 'Réinitialiser les données audio ?';

  @override
  String get audioResetConfirm => 'Réinitialiser';

  @override
  String get audioShowsTitle => 'Shows jusqu\'ici';

  @override
  String get audioShowsHint => 'Crowd s\'ajuste un peu après chaque show.';

  @override
  String get audioResetBody =>
      'Efface ce que ce téléphone a appris. Les données déjà envoyées restent ; supprime-les dans Réglages.';

  @override
  String get audioMeasureTitle => 'Mesurer le décalage du haut-parleur';

  @override
  String get audioMeasureBody =>
      'Joue quelques clics et mesure le retard du haut-parleur. Il faut une pièce calme, sans écouteurs ni musique.';

  @override
  String get audioMeasureStart => 'Démarrer';

  @override
  String get audioAdvPhone => 'Téléphone';

  @override
  String get audioAdvModel => 'Modèle';

  @override
  String get audioAdvMic => 'Micro';

  @override
  String get audioAdvScreen => 'Écran';

  @override
  String get audioAdvClass => 'Performances';

  @override
  String get audioStatusNone => 'Pas encore';

  @override
  String get audioTimingNone => 'Non mesuré';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count appareils',
      one: '1 appareil',
    );
    return '$_temp0';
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
  String get groupPublicLabel => 'Show en groupe';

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
  String netExplainExcellent(int max) {
    return 'La connexion est excellente : les téléphones du même réseau se trouvent seuls, donc jusqu\'à $max invités peuvent se joindre.';
  }

  @override
  String get netDoExcellent =>
      'Tous sur le même réseau et au plus près du routeur. Plus les téléphones sont proches, plus c\'est stable.';

  @override
  String netExplainGood(int max) {
    return 'La connexion est bonne : les téléphones Android proches se relient directement, sans réseau. Un téléphone ne tient qu\'un nombre limité de liaisons directes, donc jusqu\'à $max invités peuvent se joindre.';
  }

  @override
  String netExplainPoor(int max) {
    return 'La connexion est faible : les téléphones Android proches se relient directement, mais lentement, et chaque téléphone en plus la ralentit. Donc jusqu\'à $max invités peuvent se joindre.';
  }

  @override
  String get netDoLink =>
      'Pour plus d\'invités, mettez tous les téléphones sur le même réseau. Gardez-les le plus près possible.';

  @override
  String get netExplainOfflineIos =>
      'Cet iPhone ne trouve pas d\'autres téléphones pour l\'instant, donc personne ne peut se joindre. Le show sur ce téléphone fonctionne quand même.';

  @override
  String get netDoOfflineIos =>
      'Mettez tous les téléphones sur le même réseau : à la maison, sur place ou sur le point d\'accès d\'un téléphone.';

  @override
  String get netExplainOfflineAndroid =>
      'Ce téléphone ne trouve pas d\'autres téléphones pour l\'instant, donc personne ne peut se joindre. Le show sur ce téléphone fonctionne quand même.';

  @override
  String get netDoOfflineAndroid =>
      'Si tu vois le bouton Activer, appuie dessus et bascule l\'interrupteur ; pas besoin de te connecter à quoi que ce soit. Sinon, mettez tous les téléphones sur le même réseau.';

  @override
  String get netImproveTitle => 'Pour l’améliorer';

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
  String get settingsFlashComfort =>
      'Mode confort : le flash clignote lentement.';

  @override
  String get settingsFlashNoHardware => 'Aucun flash sur cet appareil';

  @override
  String get errorSurfaceTitle => 'Quelque chose s\'est arrêté';

  @override
  String get errorSurfaceBody =>
      'Reviens en arrière ou rouvre Crowd pour continuer.';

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
  String get dndPromptAllow => 'Autoriser';

  @override
  String get homeNearbyNoPhones => 'Aucun autre téléphone visible';

  @override
  String get homeNearbyHowTo => 'Touche pour savoir quoi faire';

  @override
  String get betaConfirmEnableBody =>
      'Ton téléphone nous enverra des infos anonymes quand quelque chose ne va pas et quelles fonctions tu utilises — pour corriger les problèmes et mieux synchroniser les lumières avec la musique. Nous n\'entendons jamais ton audio et ne savons jamais qui tu es.';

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
      'Activez **Ne pas déranger** ou le **mode Avion** pour éviter les notifications pendant le show.';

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
    return 'Soirée $code';
  }

  @override
  String get settingsSafety => 'Mode confort';

  @override
  String get settingsTorch => 'Autoriser la lampe torche';

  @override
  String get settingsBetaPoint1 => 'Meilleure détection du rythme';

  @override
  String get settingsBetaPoint2 => 'Lumières plus fluides sur chaque téléphone';

  @override
  String get settingsBetaPoint3 => 'Moins de plantages';

  @override
  String get settingsBetaNever =>
      '* Jamais envoyé : son, données personnelles ni position.';

  @override
  String get safetyIntro => 'Adaptez le show à ce que vous ressentez.';

  @override
  String get carefulTitle => 'Activer le mode confort';

  @override
  String get carefulBody => 'Couleurs plus calmes ; Flash clignote lentement.';

  @override
  String get safetyNotSafe =>
      'La lumière clignotante peut déclencher des crises chez certaines personnes, même dans ce mode.';

  @override
  String get safetyUnwell =>
      'Si vous en avez déjà eu, demandez d’abord à un médecin. En cas de vertige ou de malaise, arrêtez et détournez le regard.';

  @override
  String get homeNearbyWaiting => 'En attente d\'un show';

  @override
  String get homeNearbyWaitingMeta => 'Il apparaît ici tout seul';

  @override
  String get demoShowNoConnect =>
      'Ceci est un show de démonstration, il n\'y a rien à rejoindre.';

  @override
  String get homeNearbyTitle => 'Rejoindre un show';

  @override
  String get homeNearbyNoneYet => 'Aucun à proximité pour l\'instant';

  @override
  String homeNearbyManyShort(int count) {
    return '$count à proximité';
  }

  @override
  String get comfortLightTitle => 'Lumière plus douce';

  @override
  String get comfortLightBody => 'L’écran est plus sombre et plus chaud';

  @override
  String get comfortMotionTitle => 'Aucun motif en mouvement';

  @override
  String get comfortMotionBody => 'Une couleur calme, sans anneaux ni vagues';

  @override
  String get comfortColoursTitle => 'Couleurs plus nettes';

  @override
  String get comfortColoursBody => 'Des couleurs bien distinctes';
}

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
  String get betaBody =>
      'Aidez-nous à améliorer Crowd en partageant des données anonymes sur l\'appareil et les performances. Aucune information personnelle — juste les statistiques nécessaires pour améliorer l\'application pour tous.';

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
  String get actionStartShow => 'Démarrer le spectacle lumineux';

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
  String get orgDashStopBeforeReset =>
      'Arrête l\'événement avant de réinitialiser le code d\'accès.';

  @override
  String get orgDashResetTitle => 'Réinitialiser le code d\'accès ?';

  @override
  String get orgDashResetBody =>
      'Cela génère un nouveau code à 6 caractères et un QR.\n\nLes invités avec l\'ancien code ou QR ne pourront plus rejoindre.';

  @override
  String get orgDashResetConfirm => 'Réinitialiser le code';

  @override
  String get orgDashResetFailed =>
      'Échec de la réinitialisation du code. Vérifie ta connexion.';

  @override
  String get orgDashSaveNameFailed =>
      'Échec de l\'enregistrement du nom. Vérifie ta connexion.';

  @override
  String get orgDashMaxPinned =>
      '8 préréglages épinglés maximum. Détache-en un d\'abord.';

  @override
  String get orgDashPresetRemoved => 'Ce préréglage sera supprimé.';

  @override
  String get orgDashStopShowTitle => 'Arrêter le show ?';

  @override
  String orgDashStopShowBody(int guests) {
    return 'Le show lumineux se met en pause pour les $guests invités connectés. Ils restent connectés.';
  }

  @override
  String get orgDashStopShowHold => 'Maintiens pour arrêter le show';

  @override
  String get orgDashKeepRunning => 'Continuer';

  @override
  String get orgDashLeaveTitle => 'Quitter le tableau de bord ?';

  @override
  String get orgDashLeaveBody =>
      'Tu devras relancer l\'événement depuis le début.';

  @override
  String get orgDashLeaveHold => 'Maintiens pour quitter';

  @override
  String get orgDashStay => 'Rester';

  @override
  String get orgDashStopEventTitle => 'Arrêter l\'événement ?';

  @override
  String orgDashStopEventBodyActive(int guests) {
    return 'Cela déconnectera immédiatement les $guests invités.';
  }

  @override
  String get orgDashStopEventBodyIdle =>
      'Cela mettra fin à l\'événement et fermera le salon.';

  @override
  String get orgDashStopEventHold => 'Maintiens pour arrêter l\'événement';

  @override
  String get orgDashSettings => 'PARAMÈTRES';

  @override
  String get orgDashShowSettings => 'Afficher les paramètres';

  @override
  String get orgDashPhaseOffline => 'Hors ligne';

  @override
  String orgDashOnline(int guests) {
    return 'En ligne · $guests';
  }

  @override
  String get orgDashTabEvent => 'Événement';

  @override
  String get orgDashTabShow => 'Show';

  @override
  String get orgDashTabFlow => 'Déroulé';

  @override
  String get orgDashTabControls => 'Contrôles';

  @override
  String get orgDashTabAudience => 'Public';

  @override
  String get orgDashTabAccess => 'Accès';

  @override
  String get orgDashTabStatus => 'Statut';

  @override
  String get orgDashSettingsTitle => 'Paramètres';

  @override
  String get orgDashStartingScreen => 'Écran de début';

  @override
  String get orgDashEndingScreen => 'Écran de fin';

  @override
  String get orgDashIntermission => 'Entracte';

  @override
  String get orgDashStarting => 'Démarrage';

  @override
  String get orgDashEndShort => 'Fin';

  @override
  String get orgDashBlackoutActive => 'Blackout actif — touche pour rétablir';

  @override
  String get orgDashBlackout => 'Blackout';

  @override
  String get orgDashBarPresets => 'Préréglages';

  @override
  String get orgDashBarInteractions => 'Interactions';

  @override
  String get orgDashBarBeat => 'Rythme';

  @override
  String get orgDashMessageFallback => 'Message';

  @override
  String get orgDashMicRequired => 'Autorisation du micro requise';

  @override
  String orgDashWaitingToJoin(int count) {
    return 'En attente d\'arrivée ($count)';
  }

  @override
  String get orgDashGuest => 'Invité';

  @override
  String get orgDashDeny => 'Refuser';

  @override
  String get orgDashAllow => 'Autoriser';

  @override
  String get orgDashTabEventSub => 'Nom, icône et infos générales';

  @override
  String get orgDashTabShowSub => 'Préréglages d\'effets lumineux enregistrés';

  @override
  String get orgDashTabFlowSub => 'Timing et écrans de l\'événement';

  @override
  String get orgDashTabControlsSub => 'Mode show et interactions du public';

  @override
  String get orgDashTabAudienceSub =>
      'Autorisations des invités et avertissements';

  @override
  String get orgDashTabAccessSub => 'Visibilité et règles d\'entrée';

  @override
  String get orgDashTabStatusSub => 'Diagnostic de l\'événement en direct';

  @override
  String get orgDashSaveName => 'Enregistrer le nom';

  @override
  String get orgDashSectionDescription => 'DESCRIPTION';

  @override
  String get orgDashDescriptionHint =>
      'Courte accroche affichée aux invités à leur arrivée';

  @override
  String get orgDashSaveDescription => 'Enregistrer la description';

  @override
  String get orgDashSectionInfo => 'INFO';

  @override
  String get orgDashCodeCopied => 'Code copié dans le presse-papiers';

  @override
  String get orgDashJoinCode => 'Code d\'accès';

  @override
  String get orgDashTapToCopy => 'Touche pour copier';

  @override
  String get orgDashResetJoinCode => 'Réinitialiser le code d\'accès';

  @override
  String get orgDashGeneratesNewCode => 'Génère un nouveau code et QR';

  @override
  String get orgDashSectionVisibility => 'VISIBILITÉ';

  @override
  String get orgDashPublicEvent => 'Événement public';

  @override
  String get orgDashPublicEventSub =>
      'Visible dans la liste des événements publics';

  @override
  String get orgDashSectionEntry => 'ENTRÉE';

  @override
  String get orgDashLockEvent => 'Verrouiller l\'événement';

  @override
  String get orgDashLockEventSub => 'Exiger un PIN pour rejoindre';

  @override
  String get orgDashQrOnly => 'Code QR uniquement';

  @override
  String get orgDashQrOnlySub =>
      'Désactiver l\'accès par code texte — scan du QR requis';

  @override
  String get orgDashSectionRules => 'RÈGLES';

  @override
  String get orgDashAllowRejoin => 'Autoriser le retour';

  @override
  String get orgDashAllowRejoinSub =>
      'Les invités peuvent revenir après leur départ';

  @override
  String get orgDashAutoKick => 'Exclusion auto des inactifs';

  @override
  String orgDashAutoKickSub(int minutes) {
    return 'Retirer les invités inactifs depuis $minutes min';
  }

  @override
  String get orgDashIdleTimeout => 'Délai d\'inactivité';

  @override
  String get orgDashIdleTimeoutSub =>
      'Minutes avant le retrait d\'un invité inactif';

  @override
  String get orgDashSectionJoining => 'ARRIVÉE';

  @override
  String get orgDashApproveGuests => 'Approuver les invités';

  @override
  String get orgDashApproveGuestsSub =>
      'Confirme manuellement chaque demande avant l\'entrée';

  @override
  String get orgDashLateJoin => 'Arrivée tardive';

  @override
  String get orgDashLateJoinSub =>
      'Autoriser à rejoindre après le début du show';

  @override
  String get orgDashSectionPermissions => 'AUTORISATIONS';

  @override
  String get orgDashGuestReactions => 'Réactions des invités';

  @override
  String get orgDashGuestReactionsSub =>
      'Les invités peuvent envoyer des emojis visibles par l\'hôte';

  @override
  String get orgDashGuestEffects => 'Effets des invités';

  @override
  String get orgDashGuestEffectsSub =>
      'Les invités peuvent choisir leur propre effet lumineux';

  @override
  String get orgDashSectionCapacity => 'CAPACITÉ';

  @override
  String get orgDashMaxGuests => 'Invités max';

  @override
  String orgDashMaxGuestsRecommended(int n) {
    return 'Recommandé pour le réseau actuel : $n';
  }

  @override
  String get orgDashMaxGuestsSub =>
      'Limite le nombre d\'invités pouvant rejoindre';

  @override
  String orgDashSuggest(int n) {
    return 'Suggérer $n';
  }

  @override
  String get orgDashCapacityWarning => 'Alerte de capacité';

  @override
  String get orgDashCapacityWarningSub => 'Avertir quand la salle se remplit';

  @override
  String get orgDashSectionSafety => 'SÉCURITÉ';

  @override
  String get orgDashFlashWarning => 'Avertissement flashs';

  @override
  String get orgDashFlashWarningSub =>
      'Afficher un avis de photosensibilité aux invités à l\'arrivée';

  @override
  String get orgDashLive => 'En direct';

  @override
  String get orgDashEdit => 'Modifier';

  @override
  String get orgDashSectionMode => 'MODE';

  @override
  String get orgDashManualBeat => 'Rythme manuel';

  @override
  String get orgDashManualBeatSub =>
      'Touche l\'écran pour déclencher les rythmes';

  @override
  String get orgDashManualBeatTitle => 'Mode rythme manuel';

  @override
  String get orgDashManualBeatBody =>
      'En mode manuel, le téléphone cesse d\'écouter la musique. Les effets ne changent que lorsque tu touches le bouton Rythme sur le tableau de bord.\n\nUtilise ce mode pour un contrôle manuel total du show lumineux.';

  @override
  String get orgDashEnable => 'Activer';

  @override
  String get orgDashOpenBeatPad => 'Ouvrir le Beat Pad';

  @override
  String get orgDashAutomaticBeat =>
      'Automatique – rythme détecté par le micro';

  @override
  String get orgDashStrobeMode => 'Mode stroboscope';

  @override
  String get orgDashStrobeModeSub =>
      'Clignote à cadence fixe — ignore la musique';

  @override
  String get orgDashStrobeBody =>
      'Le stroboscope clignote à cadence fixe. Cela peut déclencher une épilepsie photosensible.\n\nÀ n\'utiliser que si les invités ont été avertis.';

  @override
  String get orgDashEnableStrobe => 'Activer le stroboscope';

  @override
  String get orgDashStrobeRate => 'Cadence du stroboscope';

  @override
  String get orgDashSectionInteractions => 'INTERACTIONS';

  @override
  String get orgDashSectionStart => 'DÉBUT';

  @override
  String get orgDashScheduledStart => 'Début programmé';

  @override
  String get orgDashStartsImmediately => 'Démarre immédiatement à la touche';

  @override
  String get orgDashStartsScheduled => 'Démarre à l\'heure programmée';

  @override
  String get orgDashScheduled => 'Programmé';

  @override
  String get orgDashKeepAppOpen => 'Garde l\'app ouverte · Sois sur place';

  @override
  String get orgDashSectionScreens => 'ÉCRANS';

  @override
  String get orgDashStartingScreenSub => 'Affiché au début du show';

  @override
  String get orgDashIntermissionSub =>
      'Affiché pendant que les invités attendent';

  @override
  String get orgDashEndingScreenSub => 'Affiché à la fin de l\'événement';

  @override
  String get orgDashChoose => 'Choisir';

  @override
  String get orgDashImageImportSoon => 'Import d\'images bientôt disponible';

  @override
  String get orgDashChooseImage => 'Choisir une image';

  @override
  String get orgDashLogoHint =>
      'Ton logo ou visuel — écran de marque affiché aux invités';

  @override
  String get orgDashSectionEvent => 'ÉVÉNEMENT';

  @override
  String get orgDashPhase => 'Phase';

  @override
  String get orgDashGuests => 'Invités';

  @override
  String get orgDashDuration => 'Durée';

  @override
  String get orgDashEffect => 'Effet';

  @override
  String get orgDashPalette => 'Palette';

  @override
  String get orgDashSectionAudio => 'AUDIO';

  @override
  String get orgDashEnergy => 'Énergie';

  @override
  String get orgDashBpmConfidence => 'Confiance BPM';

  @override
  String get orgDashBrightness => 'Luminosité';

  @override
  String get orgDashIoiBuffer => 'Tampon IOI';

  @override
  String get orgDashSectionSignal => 'SIGNAL';

  @override
  String get orgDashTransport => 'Transport';

  @override
  String get orgDashNotChecked => 'Non vérifié';

  @override
  String get orgDashSyncAge => 'Âge de la sync';

  @override
  String get orgDashAudioLag => 'Décalage audio';

  @override
  String get orgDashLatency => 'Latence';

  @override
  String get orgDashRunSignalCheck => 'Lancer le test de signal';

  @override
  String get orgDashSectionDisplay => 'AFFICHAGE';

  @override
  String get orgDashLiveStatsBar => 'Barre de stats en direct';

  @override
  String get orgDashLiveStatsBarSub =>
      'Afficher BPM, sync et mesures audio au-dessus de l\'aperçu';

  @override
  String get orgDashSectionPresets => 'PRÉRÉGLAGES';

  @override
  String get orgDashNoPresets =>
      'Aucun préréglage — touche Nouveau pour enregistrer le look actuel.';

  @override
  String orgDashStartsIn(String time) {
    return 'Démarre dans $time';
  }

  @override
  String get orgDashScheduleEvent => 'Programmer l\'événement';

  @override
  String get orgDashStartEvent => 'Démarrer l\'événement';

  @override
  String get orgDashStopEvent => 'Arrêter l\'événement';

  @override
  String get orgDashStartShow => 'Démarrer le show';

  @override
  String get orgDashStopShow => 'Arrêter le show';

  @override
  String get orgDashNew => 'Nouveau';

  @override
  String get orgDashSave => 'Enregistrer';

  @override
  String get orgDashTypeMessage => 'Message';

  @override
  String orgDashStrobeRateSub(int hz) {
    return '$hz flashs par seconde';
  }

  @override
  String get orgDashTypeRaffle => 'Tirage au sort';

  @override
  String get orgDashTypePoll => 'Sondage';

  @override
  String get orgDashEditInteraction => 'Modifier l\'interaction';

  @override
  String get orgDashNewInteraction => 'Nouvelle interaction';

  @override
  String get orgDashName => 'Nom';

  @override
  String get orgDashRaffleName => 'Nom du tirage';

  @override
  String get orgDashHowManyWinners => 'Combien de gagnants';

  @override
  String get orgDashWriteMessage => 'Écris ton message ici';

  @override
  String get orgDashQuestion => 'Question';

  @override
  String get orgDashPollQuestion => 'Question du sondage';

  @override
  String get orgDashAnswers => 'Réponses';

  @override
  String orgDashOptionN(int n) {
    return 'Option $n';
  }

  @override
  String get orgDashAddOption => 'Ajouter une option';

  @override
  String get orgDashNoGuestsConnected => 'Aucun invité connecté';

  @override
  String get orgDashReroll => 'Retirer';

  @override
  String get orgDashPickWinner => 'Choisir le gagnant';

  @override
  String get orgDashSendToGuests => 'Envoyer aux invités';

  @override
  String get orgDashResendPoll => 'Renvoyer le sondage';

  @override
  String get orgDashSendPoll => 'Envoyer le sondage';

  @override
  String get orgDashStartingSoon => 'Commence bientôt';

  @override
  String get orgDashApplyNow => 'Appliquer maintenant';

  @override
  String get orgDashTapBeat => 'TOUCHE LE RYTHME';

  @override
  String get orgDashInviteGuests => 'Inviter des invités';

  @override
  String get orgDashInviteGuestsBody =>
      'Demande aux invités de scanner le code QR dans l\'app Crowd.';

  @override
  String get orgDashChoose2Colors => 'Choisis 2 couleurs';

  @override
  String get orgDashColorPickHint =>
      'Touche un emplacement, puis choisis une couleur sur l\'échelle ci-dessous.';

  @override
  String orgDashColorN(int n) {
    return 'Couleur $n';
  }

  @override
  String get orgDashNoNetwork =>
      'Aucun réseau disponible – impossible de démarrer l\'événement';

  @override
  String orgDashReadyCapacity(int devices, String transport) {
    return 'Prêt · jusqu\'à ~$devices appareils · $transport';
  }

  @override
  String get orgDashEnvCheck => 'Vérification de l\'environnement';

  @override
  String get orgDashEnvCheckBody =>
      'Vérifie si ton appareil est prêt à héberger';

  @override
  String get orgDashCannotStart => 'Impossible de démarrer';

  @override
  String get orgDashEffectBasic => 'Basique';

  @override
  String get orgDashEffectPulse => 'Pulsation';

  @override
  String get orgDashEffectFlow => 'Flux';

  @override
  String get orgDashEffectFlash => 'Flash';

  @override
  String get orgDashEditPreset => 'Modifier le préréglage';

  @override
  String get orgDashNewPreset => 'Nouveau préréglage';

  @override
  String get orgDashSaveChanges => 'Enregistrer les modifications';

  @override
  String get orgDashSavePreset => 'Enregistrer le préréglage';

  @override
  String get orgDashBeatPad => 'Beat Pad';

  @override
  String get orgDashBeat => 'RYTHME';

  @override
  String get orgDashBeatPadHint =>
      'Touche pour envoyer une impulsion de rythme à tous les invités';

  @override
  String get startupUpdateTitle => 'Mise à jour requise';

  @override
  String get startupUpdateBody =>
      'Veuillez mettre à jour Crowd vers la dernière version pour continuer.';

  @override
  String get startupUpdateAction => 'J\'ai mis à jour, continuer';

  @override
  String get onboardingSlide1Title => 'Ton téléphone,\nune lumière.';

  @override
  String get onboardingSlide1Tagline =>
      'Lève-le. Il entend la musique et s’allume en rythme.';

  @override
  String get onboardingSlide2Title => 'Plein de téléphones,\nun seul show.';

  @override
  String get onboardingSlide2Tagline =>
      'Lance un show, les téléphones proches le rejoignent. Wi-Fi activé, sans internet.';

  @override
  String get onboardingSlide3Title => 'Prêt.';

  @override
  String get onboardingSlide3Tagline =>
      'Crowd utilise le micro seulement pour entendre le rythme. Le son n’est jamais enregistré ni envoyé.';

  @override
  String get onboardingPhotoAck =>
      'Lumières clignotantes vives. Je suis d\'accord avec ça.';

  @override
  String get onboardingGrantMic => 'Autoriser le micro';

  @override
  String get privacyResetTitle => 'Réinitialiser l\'apprentissage audio ?';

  @override
  String get privacyResetDone =>
      'Apprentissage audio réinitialisé aux valeurs par défaut.';

  @override
  String get audioLearningTitle => 'Apprentissage audio';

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
  String get latencyCalTitle => 'Synchronisation du haut-parleur';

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
  String get groupLetOthersJoinSub => 'Other phones can join this show';

  @override
  String groupPhonesJoined(int count) {
    return '$count connectés';
  }

  @override
  String get groupOnlyYourPhone => 'Seulement ton téléphone';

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
    return 'Connexion à « $ssid » — touchez Rejoindre sur l\'invite système';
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
      'Ce groupe n\'est pas actif — vérifiez le code ou réessayez';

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
      'Aucun réseau — connectez-vous au même Wi-Fi que l\'hôte, ou gardez les téléphones proches pour le mode hors ligne';

  @override
  String get eventErrWrongPin => 'PIN incorrect — réessayez';

  @override
  String get eventErrNotFound => 'Groupe introuvable — vérifiez le code';

  @override
  String get eventErrFull => 'Ce groupe est complet';

  @override
  String get eventErrLateJoin =>
      'Le spectacle a déjà commencé — l\'adhésion tardive est désactivée';

  @override
  String get eventErrQrOnly => 'Code QR requis — scannez le code sur place';

  @override
  String get eventErrRejected =>
      'Impossible de rejoindre — touchez Se connecter pour réessayer';

  @override
  String get eventHostNotRespondingNearby =>
      'L\'hôte ne répond pas — rapprochez-vous de l\'appareil de l\'hôte';

  @override
  String get eventHostNotRespondingWifi =>
      'L\'hôte ne répond pas — assurez-vous que les deux téléphones sont sur le même Wi-Fi, ou gardez-les proches pour le mode hors ligne';

  @override
  String get eventFlashWarning =>
      'Ce spectacle peut comporter des lumières clignotantes. Déconseillé en cas d\'épilepsie photosensible.';

  @override
  String get eventJoiningByCode => 'Connexion par code';

  @override
  String get eventPinRequired => 'PIN requis';

  @override
  String get eventEnterPin => 'Saisissez le PIN à 4 chiffres';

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
  String get visTapToExit => 'Touchez 3× pour quitter';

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
  String get visHostOffline => 'Ils sont hors ligne ou hors de portée.';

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
  String get betaConfirmEnableBody =>
      'Ton téléphone nous enverra des infos anonymes quand quelque chose ne va pas et quelles fonctions tu utilises — pour corriger les problèmes et mieux synchroniser les lumières avec la musique. Nous n\'entendons jamais ton audio et ne savons jamais qui tu es.';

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
  String get betaPointPrivate => 'Jamais votre audio, nom ou position';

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
  String get audioFactLock => 'Accroche au tempo (dernier show)';

  @override
  String get audioLockGood => 'bon';

  @override
  String get audioLockFair => 'correct';

  @override
  String get audioLockWeak => 'faible';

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
  String get homeNearbyFindMeta => 'Touchez pour chercher';

  @override
  String get homeNearbyNone => 'Aucun show à proximité';

  @override
  String get homeNearbyNoneMeta => 'Touchez pour chercher à nouveau';

  @override
  String get homeNearbySearching => 'Recherche…';

  @override
  String get homeNearbyJoin => 'Touchez pour rejoindre';

  @override
  String get homeNearbyMany => 'Shows à proximité';

  @override
  String get homeNearbyChoose => 'Touchez pour choisir';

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
  String get settingsDeleteBody =>
      'Envoie-nous un petit message et on supprimera tout ce que ton téléphone nous a envoyé.';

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
      'Envoi impossible — vérifiez la connexion et réessayez.';

  @override
  String get feedbackErrorDetail => 'Ajoutez un peu plus de détails.';

  @override
  String get betaPointFix => 'Rapports de plantage, correctifs rapides';

  @override
  String get betaPointOff => 'À désactiver quand vous voulez';

  @override
  String get reportIntro =>
      'Dites-nous ce qui s’est passé ou ce qu’il faut améliorer.';

  @override
  String get reportSentBody => 'Votre retour est en route. Merci !';

  @override
  String get reportDone => 'Terminé';

  @override
  String get audioIntro =>
      'Crowd apprend comment ton téléphone capte le tempo pour que les lumières le suivent de plus près.';

  @override
  String get audioStatusNone => 'Pas encore de réglage';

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
    return '$count shows appris';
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
  String get groupGuestEffectsOffSub => 'Les invités affichent ton effet';

  @override
  String get showBrightnessMusicSub => 'Plus lumineux quand la musique monte';

  @override
  String get showBrightnessSteadySub => 'Une luminosité constante';

  @override
  String get batteryTitle => 'Garde le show allumé';

  @override
  String get batteryBody =>
      'Android peut mettre Crowd en pause en arrière-plan pour économiser la batterie et couper le show. Autorise l’activité en arrière-plan pour qu’il tienne tout l’événement.';

  @override
  String get batteryAllow => 'Autoriser l’arrière-plan';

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
      'Tu es sur un réseau Wi-Fi. Les téléphones du même réseau le rejoignent. Certains Wi-Fi invités le bloquent.';

  @override
  String get netGoodBody =>
      'Wi-Fi activé, aucun réseau requis. Les premiers téléphones ont un lien direct rapide, les autres un plus lent. Android seulement, à proximité.';

  @override
  String get netPoorBody =>
      'Wi-Fi activé, aucun réseau requis. Les téléphones parlent directement au tien, mais lentement. Quelques Android seulement, à proximité.';

  @override
  String get netOfflineBody2 =>
      'Ni Wi-Fi ni lien direct : la plupart des téléphones ne joignent pas le tien. Le show tourne quand même sur ce téléphone.';

  @override
  String get netImproveTitle => 'Pour l’améliorer';

  @override
  String get netTipsExcellent =>
      'Demande aux invités de rejoindre le même Wi-Fi.\nRestez près du routeur.';

  @override
  String get netTipsLink =>
      'Rejoins un Wi-Fi avec tes invités, même sans internet. Elle devient alors Excellente.\nGarde les téléphones près du tien.\nAutorise « Appareils à proximité » pour Crowd.';

  @override
  String get netTipsOffline =>
      'Active le Wi-Fi, inutile de rejoindre un réseau.\nOu rejoins un Wi-Fi avec tes invités.';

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
  String get onboardingSoundTitle => 'Régler\nle son ?';

  @override
  String get onboardingSoundTagline =>
      'Ton téléphone joue quelques clics et mesure son propre délai, pour que les lumières tombent sur le rythme. Quelques secondes, au calme.';
}

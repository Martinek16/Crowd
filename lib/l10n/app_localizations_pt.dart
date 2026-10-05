// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get homeTaglinePrefix => 'Transforme o seu telefone num ';

  @override
  String get homeTaglineHighlight => 'show de luzes';

  @override
  String get homeWorksOffline => 'FUNCIONA OFFLINE';

  @override
  String get homeNoLogin => 'SEM LOGIN';

  @override
  String get settingsAndPrivacy => 'Opções';

  @override
  String get joinGroupTitle => 'Entrar no grupo';

  @override
  String get joinGroupSubtitle => 'Conecta-te ao show de um amigo';

  @override
  String get homeStartTitle => 'Iniciar o show';

  @override
  String get homeStartSubtitle => 'Transforme música em cor';

  @override
  String get usernameChooseTitle => 'Escolha um nome de usuário';

  @override
  String get usernameChooseSubtitle =>
      'Use o mesmo nome de usuário em qualquer dispositivo para acessar seus eventos.';

  @override
  String get usernameErrMin => 'Mínimo de 3 caracteres';

  @override
  String get usernameErrMax => 'Máximo de 20 caracteres';

  @override
  String get usernameErrChars => 'Apenas letras, números e _';

  @override
  String get usernameErrNotFound =>
      'Nome de usuário não encontrado. Entre em contato com o suporte para obter acesso.';

  @override
  String get actionContinue => 'Continuar';

  @override
  String get betaTitle => 'Participe do programa beta';

  @override
  String get betaBody =>
      'Ajude-nos a melhorar o Crowd compartilhando dados anônimos do dispositivo e de desempenho. Sem informações pessoais — apenas as estatísticas necessárias para tornar o app melhor para todos.';

  @override
  String get betaInfoDevice => 'Modelo do dispositivo e versão do SO';

  @override
  String get betaInfoNetwork => 'Tipo de rede (Wi-Fi / NAN / BLE)';

  @override
  String get betaInfoPerformance =>
      'Desempenho do app e qualidade da sincronização';

  @override
  String get betaInfoNoPersonal =>
      'Sem contatos, identificadores pessoais ou histórico de uso';

  @override
  String get betaJoin => 'Participar da beta';

  @override
  String get betaSkip => 'Agora não';

  @override
  String get actionCancel => 'Cancelar';

  @override
  String get actionApply => 'Aplicar';

  @override
  String get actionDone => 'Concluído';

  @override
  String get actionExit => 'Sair';

  @override
  String get actionGotIt => 'Entendi';

  @override
  String get actionTryAgain => 'Tentar novamente';

  @override
  String get actionStartShow => 'Iniciar show de luzes';

  @override
  String get actionReconnect => 'Reconectar';

  @override
  String get actionConnect => 'Conectar';

  @override
  String get actionSkip => 'Pular';

  @override
  String get actionSend => 'Enviar';

  @override
  String get actionGoBack => 'Voltar';

  @override
  String get actionDismiss => 'Fechar';

  @override
  String get micAccessNeeded => 'É necessário acesso ao microfone';

  @override
  String get micAllow => 'Permitir microfone';

  @override
  String get orgMyEvents => 'Os meus eventos';

  @override
  String get orgNew => 'Novo';

  @override
  String get orgNoEventsTitle => 'Ainda não há eventos';

  @override
  String get orgNoEventsBody =>
      'Cria o teu primeiro evento e assume o controlo do teu espetáculo de luzes.';

  @override
  String get orgCreateEvent => 'Criar evento';

  @override
  String get orgNewEvent => 'Novo evento';

  @override
  String get orgRenameEvent => 'Renomear evento';

  @override
  String get orgEnterEventName => 'Introduz um nome de evento';

  @override
  String get orgEditEvent => 'Editar evento';

  @override
  String get orgEditEventDesc => 'Alterar nome ou ícone';

  @override
  String get orgDeleteEvent => 'Eliminar evento';

  @override
  String get orgDeleteEventDesc =>
      'Remove permanentemente o evento e todos os seus dados';

  @override
  String orgDeleteConfirm(String name) {
    return 'Eliminar «$name»?';
  }

  @override
  String get orgDelete => 'Eliminar';

  @override
  String get orgSave => 'Guardar';

  @override
  String get orgLoadFailed => 'Não foi possível carregar os eventos.';

  @override
  String get orgCreateFailed =>
      'Não foi possível criar o evento. Verifica a tua ligação à internet.';

  @override
  String get orgSaveFailed =>
      'Não foi possível guardar as alterações. Verifica a tua ligação.';

  @override
  String get orgDeleteFailed => 'Não foi possível eliminar o evento.';

  @override
  String get orgNeverOpened => 'Nunca aberto';

  @override
  String get orgToday => 'Hoje';

  @override
  String get orgYesterday => 'Ontem';

  @override
  String orgDaysAgo(int n) {
    return 'há $n d';
  }

  @override
  String orgWeeksAgo(int n) {
    return 'há $n sem';
  }

  @override
  String orgMonthsAgo(int n) {
    return 'há $n mes';
  }

  @override
  String get commonLive => 'AO VIVO';

  @override
  String get commonDemo => 'DEMO';

  @override
  String get orgDashStopBeforeReset =>
      'Para o evento antes de redefinir o código de entrada.';

  @override
  String get orgDashResetTitle => 'Redefinir o código de entrada?';

  @override
  String get orgDashResetBody =>
      'Isto gera um novo código de 6 caracteres e um QR.\n\nConvidados com o código ou QR antigo já não poderão entrar.';

  @override
  String get orgDashResetConfirm => 'Redefinir código';

  @override
  String get orgDashResetFailed =>
      'Falha ao redefinir o código. Verifica a tua ligação.';

  @override
  String get orgDashSaveNameFailed =>
      'Falha ao guardar o nome. Verifica a tua ligação.';

  @override
  String get orgDashMaxPinned =>
      'Máximo de 8 predefinições fixadas. Solta uma primeiro.';

  @override
  String get orgDashPresetRemoved => 'Esta predefinição será removida.';

  @override
  String get orgDashStopShowTitle => 'Parar o show?';

  @override
  String orgDashStopShowBody(int guests) {
    return 'O show de luzes será pausado para os $guests convidados ligados. Eles permanecem ligados.';
  }

  @override
  String get orgDashStopShowHold => 'Mantém para parar o show';

  @override
  String get orgDashKeepRunning => 'Continuar';

  @override
  String get orgDashLeaveTitle => 'Sair do painel?';

  @override
  String get orgDashLeaveBody => 'Terás de reiniciar o evento desde o início.';

  @override
  String get orgDashLeaveHold => 'Mantém para sair';

  @override
  String get orgDashStay => 'Ficar';

  @override
  String get orgDashStopEventTitle => 'Parar o evento?';

  @override
  String orgDashStopEventBodyActive(int guests) {
    return 'Isto irá desligar os $guests convidados de imediato.';
  }

  @override
  String get orgDashStopEventBodyIdle =>
      'Isto irá encerrar o evento e fechar o lobby.';

  @override
  String get orgDashStopEventHold => 'Mantém para parar o evento';

  @override
  String get orgDashSettings => 'DEFINIÇÕES';

  @override
  String get orgDashShowSettings => 'Mostrar definições';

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
  String get orgDashTabFlow => 'Fluxo';

  @override
  String get orgDashTabControls => 'Controlos';

  @override
  String get orgDashTabAudience => 'Público';

  @override
  String get orgDashTabAccess => 'Acesso';

  @override
  String get orgDashTabStatus => 'Estado';

  @override
  String get orgDashSettingsTitle => 'Definições';

  @override
  String get orgDashStartingScreen => 'Ecrã inicial';

  @override
  String get orgDashEndingScreen => 'Ecrã final';

  @override
  String get orgDashIntermission => 'Intervalo';

  @override
  String get orgDashStarting => 'A iniciar';

  @override
  String get orgDashEndShort => 'Fim';

  @override
  String get orgDashBlackoutActive => 'Blackout ativo — toca para restaurar';

  @override
  String get orgDashBlackout => 'Blackout';

  @override
  String get orgDashBarPresets => 'Predefinições';

  @override
  String get orgDashBarInteractions => 'Interações';

  @override
  String get orgDashBarBeat => 'Batida';

  @override
  String get orgDashMessageFallback => 'Mensagem';

  @override
  String get orgDashMicRequired => 'É necessária permissão do microfone';

  @override
  String orgDashWaitingToJoin(int count) {
    return 'À espera de entrar ($count)';
  }

  @override
  String get orgDashGuest => 'Convidado';

  @override
  String get orgDashDeny => 'Recusar';

  @override
  String get orgDashAllow => 'Permitir';

  @override
  String get orgDashTabEventSub => 'Nome, ícone e informações gerais';

  @override
  String get orgDashTabShowSub => 'Predefinições de efeitos de luz guardadas';

  @override
  String get orgDashTabFlowSub => 'Tempos e ecrãs do evento';

  @override
  String get orgDashTabControlsSub => 'Modo de show e interações do público';

  @override
  String get orgDashTabAudienceSub => 'Permissões dos convidados e avisos';

  @override
  String get orgDashTabAccessSub => 'Visibilidade e regras de entrada';

  @override
  String get orgDashTabStatusSub => 'Diagnóstico do evento ao vivo';

  @override
  String get orgDashSaveName => 'Guardar nome';

  @override
  String get orgDashSectionDescription => 'DESCRIÇÃO';

  @override
  String get orgDashDescriptionHint =>
      'Frase curta mostrada aos convidados ao entrarem';

  @override
  String get orgDashSaveDescription => 'Guardar descrição';

  @override
  String get orgDashSectionInfo => 'INFO';

  @override
  String get orgDashCodeCopied => 'Código copiado para a área de transferência';

  @override
  String get orgDashJoinCode => 'Código de entrada';

  @override
  String get orgDashTapToCopy => 'Toca para copiar';

  @override
  String get orgDashResetJoinCode => 'Redefinir código de entrada';

  @override
  String get orgDashGeneratesNewCode => 'Gera um novo código e QR';

  @override
  String get orgDashSectionVisibility => 'VISIBILIDADE';

  @override
  String get orgDashPublicEvent => 'Evento público';

  @override
  String get orgDashPublicEventSub => 'Visível na lista de eventos públicos';

  @override
  String get orgDashSectionEntry => 'ENTRADA';

  @override
  String get orgDashLockEvent => 'Bloquear evento';

  @override
  String get orgDashLockEventSub => 'Exigir PIN para entrar';

  @override
  String get orgDashQrOnly => 'Apenas código QR';

  @override
  String get orgDashQrOnlySub =>
      'Desativar entrada por código de texto — é necessário ler o QR';

  @override
  String get orgDashSectionRules => 'REGRAS';

  @override
  String get orgDashAllowRejoin => 'Permitir reentrada';

  @override
  String get orgDashAllowRejoinSub =>
      'Os convidados podem voltar a entrar depois de sair';

  @override
  String get orgDashAutoKick => 'Remover inativos auto.';

  @override
  String orgDashAutoKickSub(int minutes) {
    return 'Remover convidados inativos durante $minutes min';
  }

  @override
  String get orgDashIdleTimeout => 'Tempo de inatividade';

  @override
  String get orgDashIdleTimeoutSub =>
      'Minutos antes de remover um convidado inativo';

  @override
  String get orgDashSectionJoining => 'ENTRADA';

  @override
  String get orgDashApproveGuests => 'Aprovar convidados';

  @override
  String get orgDashApproveGuestsSub =>
      'Confirma manualmente cada pedido antes de entrarem';

  @override
  String get orgDashLateJoin => 'Entrada tardia';

  @override
  String get orgDashLateJoinSub => 'Permitir entrada depois de o show começar';

  @override
  String get orgDashSectionPermissions => 'PERMISSÕES';

  @override
  String get orgDashGuestReactions => 'Reações dos convidados';

  @override
  String get orgDashGuestReactionsSub =>
      'Os convidados podem enviar emojis visíveis para o anfitrião';

  @override
  String get orgDashGuestEffects => 'Efeitos dos convidados';

  @override
  String get orgDashGuestEffectsSub =>
      'Os convidados podem escolher o seu próprio efeito de luz';

  @override
  String get orgDashSectionCapacity => 'CAPACIDADE';

  @override
  String get orgDashMaxGuests => 'Máx. convidados';

  @override
  String orgDashMaxGuestsRecommended(int n) {
    return 'Recomendado para a rede atual: $n';
  }

  @override
  String get orgDashMaxGuestsSub => 'Limita quantos convidados podem entrar';

  @override
  String orgDashSuggest(int n) {
    return 'Sugerir $n';
  }

  @override
  String get orgDashCapacityWarning => 'Aviso de capacidade';

  @override
  String get orgDashCapacityWarningSub =>
      'Avisar quando a sala estiver a encher';

  @override
  String get orgDashSectionSafety => 'SEGURANÇA';

  @override
  String get orgDashFlashWarning => 'Aviso de flashes';

  @override
  String get orgDashFlashWarningSub =>
      'Mostrar aviso de fotossensibilidade aos convidados ao entrarem';

  @override
  String get orgDashLive => 'Ao vivo';

  @override
  String get orgDashEdit => 'Editar';

  @override
  String get orgDashSectionMode => 'MODO';

  @override
  String get orgDashManualBeat => 'Batida manual';

  @override
  String get orgDashManualBeatSub => 'Toca no ecrã para acionar batidas';

  @override
  String get orgDashManualBeatTitle => 'Modo de batida manual';

  @override
  String get orgDashManualBeatBody =>
      'No modo manual, o telefone para de ouvir a música. Os efeitos mudam apenas quando tocas no botão Batida no painel.\n\nUsa isto para controlo manual total sobre o show de luzes.';

  @override
  String get orgDashEnable => 'Ativar';

  @override
  String get orgDashOpenBeatPad => 'Abrir Beat Pad';

  @override
  String get orgDashAutomaticBeat =>
      'Automático – batida detetada pelo microfone';

  @override
  String get orgDashStrobeMode => 'Modo estroboscópico';

  @override
  String get orgDashStrobeModeSub => 'Pisca a um ritmo fixo — ignora a música';

  @override
  String get orgDashStrobeBody =>
      'O estroboscópio pisca a um ritmo fixo. Isto pode desencadear epilepsia fotossensível.\n\nUsa apenas se os convidados tiverem sido avisados.';

  @override
  String get orgDashEnableStrobe => 'Ativar estroboscópio';

  @override
  String get orgDashStrobeRate => 'Ritmo do estroboscópio';

  @override
  String get orgDashSectionInteractions => 'INTERAÇÕES';

  @override
  String get orgDashSectionStart => 'INÍCIO';

  @override
  String get orgDashScheduledStart => 'Início agendado';

  @override
  String get orgDashStartsImmediately => 'Começa imediatamente ao tocar';

  @override
  String get orgDashStartsScheduled => 'Começa à hora agendada';

  @override
  String get orgDashScheduled => 'Agendado';

  @override
  String get orgDashKeepAppOpen => 'Mantém a app aberta · Está no local';

  @override
  String get orgDashSectionScreens => 'ECRÃS';

  @override
  String get orgDashStartingScreenSub => 'Mostrado quando o show começa';

  @override
  String get orgDashIntermissionSub =>
      'Mostrado enquanto os convidados esperam';

  @override
  String get orgDashEndingScreenSub => 'Mostrado quando o evento termina';

  @override
  String get orgDashChoose => 'Escolher';

  @override
  String get orgDashImageImportSoon => 'Importação de imagens em breve';

  @override
  String get orgDashChooseImage => 'Escolher imagem';

  @override
  String get orgDashLogoHint =>
      'O teu logótipo ou imagem — ecrã com marca mostrado aos convidados';

  @override
  String get orgDashSectionEvent => 'EVENTO';

  @override
  String get orgDashPhase => 'Fase';

  @override
  String get orgDashGuests => 'Convidados';

  @override
  String get orgDashDuration => 'Duração';

  @override
  String get orgDashEffect => 'Efeito';

  @override
  String get orgDashPalette => 'Paleta';

  @override
  String get orgDashSectionAudio => 'AUDIO';

  @override
  String get orgDashEnergy => 'Energia';

  @override
  String get orgDashBpmConfidence => 'Confiança do BPM';

  @override
  String get orgDashBrightness => 'Brilho';

  @override
  String get orgDashIoiBuffer => 'Buffer IOI';

  @override
  String get orgDashSectionSignal => 'SIGNAL';

  @override
  String get orgDashTransport => 'Transporte';

  @override
  String get orgDashNotChecked => 'Não verificado';

  @override
  String get orgDashSyncAge => 'Idade da sincr.';

  @override
  String get orgDashAudioLag => 'Atraso de áudio';

  @override
  String get orgDashLatency => 'Latência';

  @override
  String get orgDashRunSignalCheck => 'Executar verificação de sinal';

  @override
  String get orgDashSectionDisplay => 'ECRÃ';

  @override
  String get orgDashLiveStatsBar => 'Barra de estatísticas ao vivo';

  @override
  String get orgDashLiveStatsBarSub =>
      'Mostrar BPM, sincr. e métricas de áudio sobre a pré-visualização';

  @override
  String get orgDashSectionPresets => 'PREDEFINIÇÕES';

  @override
  String get orgDashNoPresets =>
      'Ainda sem predefinições — toca em Novo para guardar o visual atual.';

  @override
  String orgDashStartsIn(String time) {
    return 'Começa em $time';
  }

  @override
  String get orgDashScheduleEvent => 'Agendar evento';

  @override
  String get orgDashStartEvent => 'Iniciar evento';

  @override
  String get orgDashStopEvent => 'Parar evento';

  @override
  String get orgDashStartShow => 'Iniciar show';

  @override
  String get orgDashStopShow => 'Parar show';

  @override
  String get orgDashNew => 'Novo';

  @override
  String get orgDashSave => 'Guardar';

  @override
  String get orgDashTypeMessage => 'Mensagem';

  @override
  String orgDashStrobeRateSub(int hz) {
    return '$hz flashes por segundo';
  }

  @override
  String get orgDashTypeRaffle => 'Sorteio';

  @override
  String get orgDashTypePoll => 'Sondagem';

  @override
  String get orgDashEditInteraction => 'Editar interação';

  @override
  String get orgDashNewInteraction => 'Nova interação';

  @override
  String get orgDashName => 'Nome';

  @override
  String get orgDashRaffleName => 'Nome do sorteio';

  @override
  String get orgDashHowManyWinners => 'Quantos vencedores';

  @override
  String get orgDashWriteMessage => 'Escreve a tua mensagem aqui';

  @override
  String get orgDashQuestion => 'Pergunta';

  @override
  String get orgDashPollQuestion => 'Pergunta da sondagem';

  @override
  String get orgDashAnswers => 'Respostas';

  @override
  String orgDashOptionN(int n) {
    return 'Opção $n';
  }

  @override
  String get orgDashAddOption => 'Adicionar opção';

  @override
  String get orgDashNoGuestsConnected => 'Nenhum convidado ligado';

  @override
  String get orgDashReroll => 'Sortear de novo';

  @override
  String get orgDashPickWinner => 'Escolher vencedor';

  @override
  String get orgDashSendToGuests => 'Enviar aos convidados';

  @override
  String get orgDashResendPoll => 'Reenviar sondagem';

  @override
  String get orgDashSendPoll => 'Enviar sondagem';

  @override
  String get orgDashStartingSoon => 'Começa em breve';

  @override
  String get orgDashApplyNow => 'Aplicar agora';

  @override
  String get orgDashTapBeat => 'TOCA A BATIDA';

  @override
  String get orgDashInviteGuests => 'Convidar convidados';

  @override
  String get orgDashInviteGuestsBody =>
      'Pede aos convidados para lerem o código QR na app Crowd.';

  @override
  String get orgDashChoose2Colors => 'Escolhe 2 cores';

  @override
  String get orgDashColorPickHint =>
      'Toca num espaço e depois escolhe uma cor da escala abaixo.';

  @override
  String orgDashColorN(int n) {
    return 'Cor $n';
  }

  @override
  String get orgDashNoNetwork =>
      'Nenhuma rede disponível – não é possível iniciar o evento';

  @override
  String orgDashReadyCapacity(int devices, String transport) {
    return 'Pronto · até ~$devices dispositivos · $transport';
  }

  @override
  String get orgDashEnvCheck => 'Verificação do ambiente';

  @override
  String get orgDashEnvCheckBody =>
      'A verificar se o teu dispositivo está pronto para ser anfitrião';

  @override
  String get orgDashCannotStart => 'Não é possível iniciar';

  @override
  String get orgDashEffectBasic => 'Básico';

  @override
  String get orgDashEffectPulse => 'Pulso';

  @override
  String get orgDashEffectFlow => 'Fluxo';

  @override
  String get orgDashEffectFlash => 'Flash';

  @override
  String get orgDashEditPreset => 'Editar predefinição';

  @override
  String get orgDashNewPreset => 'Nova predefinição';

  @override
  String get orgDashSaveChanges => 'Guardar alterações';

  @override
  String get orgDashSavePreset => 'Guardar predefinição';

  @override
  String get orgDashBeatPad => 'Beat Pad';

  @override
  String get orgDashBeat => 'BATIDA';

  @override
  String get orgDashBeatPadHint =>
      'Toca para enviar um pulso de batida a todos os convidados';

  @override
  String get startupUpdateTitle => 'Atualização necessária';

  @override
  String get startupUpdateBody =>
      'Atualize o Crowd para a versão mais recente para continuar.';

  @override
  String get startupUpdateAction => 'Atualizei, continuar';

  @override
  String get onboardingSlide1Title => 'O teu telemóvel,\numa luz.';

  @override
  String get onboardingSlide1Tagline =>
      'Levanta-o. Ouve a música e acende ao ritmo.';

  @override
  String get onboardingSlide2Title => 'Muitos telemóveis,\num espetáculo.';

  @override
  String get onboardingSlide2Tagline =>
      'Começa um espetáculo e os telemóveis por perto juntam-se. Wi-Fi ligado, sem internet.';

  @override
  String get onboardingSlide3Title => 'Pronto.';

  @override
  String get onboardingSlide3Tagline =>
      'O Crowd usa o microfone só para ouvir o ritmo. O som nunca é gravado nem enviado.';

  @override
  String get onboardingPhotoAck =>
      'Luzes piscantes intensas. Estou de acordo com isso.';

  @override
  String get onboardingGrantMic => 'Permitir microfone';

  @override
  String get privacyResetTitle => 'Redefinir aprendizado de áudio?';

  @override
  String get privacyResetDone =>
      'Aprendizado de áudio redefinido para o padrão.';

  @override
  String get audioLearningTitle => 'Aprendizagem de áudio';

  @override
  String get audioLearningWhatTitle => 'O que é';

  @override
  String get audioLearningWhatBody =>
      'O microfone de cada telefone ouve a música de forma um pouco diferente. O Crowd aprende como o teu responde e adapta a sua deteção de ritmo para corresponder — para que o show fique mais preciso especificamente no teu dispositivo.';

  @override
  String get audioLearningHowTitle => 'Como funciona';

  @override
  String get audioLearningHowBody =>
      'Depois de cada show, o Crowd analisa o quão bem as luzes acompanharam a música e ajusta suavemente as suas próprias definições de áudio. Isto acontece inteiramente no teu telefone — nenhum áudio é gravado ou guardado, e nada é alguma vez enviado.';

  @override
  String get audioLearningWhenTitle => 'Quando repor';

  @override
  String get audioLearningWhenBody =>
      'Se as luzes alguma vez parecerem fora de ritmo — por exemplo depois de usares a app numa sala muito diferente ou com um novo sistema de som — repõe o ajuste para limpar o que foi aprendido e começar de novo.';

  @override
  String get audioLearningResetWarn =>
      'Isto apaga permanentemente o ajuste aprendido neste telefone. Os teus próximos shows vão reaprender do zero.';

  @override
  String get audioLearningResetCta => 'Reiniciar dados';

  @override
  String get audioLearningResetConfirm => 'Sim, repor ajuste';

  @override
  String get audioLearningCancel => 'Cancelar';

  @override
  String get latencyCalTitle => 'Sincronização do altifalante';

  @override
  String get latencyCalCta => 'Medir';

  @override
  String get latencyCalRunning => 'A ouvir… fica em silêncio uns segundos.';

  @override
  String get latencyCalNoisy => 'Demasiado ruído de fundo — não foi guardada.';

  @override
  String get latencyCalFailed => 'A medição falhou — tenta de novo.';

  @override
  String get settingsVersionDate => 'Junho de 2026';

  @override
  String get settingsSetup => 'O teu show';

  @override
  String get settingsColorPalette => 'Paleta de cores';

  @override
  String get settingsFlashNote => 'Usa a lanterna, sem cores';

  @override
  String get settingsEffectStyle => 'Estilo de efeito';

  @override
  String get settingsStarting => 'Iniciando…';

  @override
  String get settingsOnline => 'Ao vivo';

  @override
  String get settingsInviteGuests => 'Convidar convidados';

  @override
  String get settingsGroupMode => 'Convidados';

  @override
  String get settingsHostGroup => 'Deixa outros entrarem';

  @override
  String get settingsJoinCode => 'Código de entrada';

  @override
  String get groupVisibleNearby => 'Visível por perto';

  @override
  String get groupQrOnly => 'Só QR';

  @override
  String get groupSharingOff => 'Desligado';

  @override
  String get groupLetOthersJoinSub => 'Other phones can join this show';

  @override
  String groupPhonesJoined(int count) {
    return '$count ligados';
  }

  @override
  String get groupOnlyYourPhone => 'Só o teu telemóvel';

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
  String get groupPrivateShort => 'Privado';

  @override
  String get groupPrivateHiddenDesc =>
      'Escondido de quem está perto · entrar só por QR';

  @override
  String groupJoinedOf(int joined, int max) {
    return '$joined/$max ligados';
  }

  @override
  String groupUpToOnWifi(int count) {
    return 'Até $count por Wi-Fi';
  }

  @override
  String get groupCodeCopied => 'Código copiado';

  @override
  String get actionShare => 'Partilhar';

  @override
  String get settingsConfigureNameGuest =>
      'Configurar nome e configurações de convidados';

  @override
  String get settingsCustomColors => 'Paleta personalizada';

  @override
  String get settingsColor1 => 'Cor 1';

  @override
  String get settingsColor2 => 'Cor 2';

  @override
  String get settingsSwapColors => 'Trocar cores';

  @override
  String get settingsColorsMustDiffer =>
      'Escolhe duas cores claramente diferentes';

  @override
  String get effectBasic => 'Básico';

  @override
  String get effectPulse => 'Pulso';

  @override
  String get effectFlow => 'Fluxo';

  @override
  String get effectFlash => 'Flash';

  @override
  String get shareBody => 'Entre no meu show de luzes do Crowd!';

  @override
  String get shareSubject => 'Show de luzes do Crowd';

  @override
  String get netWifi => 'Wi-Fi';

  @override
  String get netWifiBody =>
      'Cada telemóvel sincroniza pelo teu Wi-Fi, por isso todo o espetáculo de luzes fica perfeitamente no ritmo. Os convidados podem juntar-se de qualquer lugar na mesma rede — sem internet.';

  @override
  String get netNanTitle => 'Sem router — sincronização direta';

  @override
  String get netNanBody =>
      'Não é preciso router Wi-Fi — os telemóveis ligam-se diretamente uns aos outros. Funciona em qualquer lugar, mas o alcance e o número de convidados são mais limitados.';

  @override
  String get netOfflineTitle => 'Sem rede';

  @override
  String get netOfflineBody =>
      'Não foi encontrada nenhuma rede, por isso outros telemóveis ainda não veem este. Podes mesmo assim iniciar um espetáculo de luzes a solo neste dispositivo.';

  @override
  String get netHowLabel => 'Como funciona';

  @override
  String get netImproveLabel => 'Ligar mais';

  @override
  String get netNanImprove =>
      'Coloca todos os telemóveis na mesma rede Wi-Fi — mesmo sem internet — para alcançar toda a sala e receber mais convidados.';

  @override
  String get netOfflineImprove =>
      'Liga o Wi-Fi e entra numa rede para que os telemóveis se encontrem. No Android também podes alojar telemóveis próximos com o Wi-Fi desligado.';

  @override
  String get capUpTo20 => 'Até 20 convidados';

  @override
  String get capUpTo8 => 'Até 8 convidados';

  @override
  String capUpToGuests(int count) {
    return 'Até $count convidados';
  }

  @override
  String get capSoloOnly => 'Apenas solo';

  @override
  String get groupCapacity => 'Capacidade';

  @override
  String get netConnectingBest => 'Conectando à melhor rede…';

  @override
  String get netWifiConnected => 'Wi-Fi conectado';

  @override
  String get netNoRouterP2p => 'Sem router — sincronização direta';

  @override
  String get netNoNetworkDetected => 'Nenhuma rede detectada';

  @override
  String get groupMaxGuests => 'Máx. de convidados';

  @override
  String groupConnected(int count) {
    return '$count conectados';
  }

  @override
  String get groupLimitJoin => 'Limitar quantos podem entrar';

  @override
  String get groupSecurity => 'Segurança';

  @override
  String get groupPrivateEvent => 'Show privado';

  @override
  String get groupPrivateDescOn =>
      'Entrada apenas via código QR ou inserção manual de código';

  @override
  String get groupPrivateDescOff => 'Visível para todos por perto sem código';

  @override
  String get groupLockPin => 'Bloquear com PIN';

  @override
  String get groupLockPinDescOn =>
      'Os convidados precisam de um PIN de 4 dígitos';

  @override
  String get groupLockPinDescOff => 'Qualquer pessoa com o código pode entrar';

  @override
  String get groupEnterPinError => 'Digite um PIN de 4 dígitos';

  @override
  String get groupSetup => 'Configuração do grupo';

  @override
  String get groupEventName => 'Nome do show';

  @override
  String get groupInvite => 'Convidar';

  @override
  String get groupShowQr => 'Mostrar código QR';

  @override
  String get groupShowQrDesc =>
      'Toque para abrir — escaneie para entrar instantaneamente';

  @override
  String get groupInviteFriends => 'Convidar amigos';

  @override
  String get groupInviteFriendsDesc =>
      'Escaneie para entrar · toque para compartilhar';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Entrando em \"$ssid\" — toque em Entrar no aviso do sistema';
  }

  @override
  String get groupModeJoinTitle => 'Entrar no grupo';

  @override
  String get groupModeSearchHint => 'Digite o nome ou código do grupo';

  @override
  String get groupModeNoWifiSearching =>
      'Sem Wi-Fi — buscando dispositivos próximos diretamente';

  @override
  String get groupModeLiveEvents => 'Eventos ao vivo';

  @override
  String get groupModeNoMatching => 'Nenhum grupo correspondente';

  @override
  String get groupModeNoGroups => 'Nenhum grupo encontrado';

  @override
  String get groupModeTryDifferent =>
      'Tente um nome diferente ou digite um código';

  @override
  String get groupModePullRefresh =>
      'Puxe para baixo para atualizar ou digite um código acima';

  @override
  String get groupModeHideSearch => 'Ocultar pesquisa';

  @override
  String get groupModeSearchScan => 'Pesquisar ou ler código';

  @override
  String get qrScanTitle => 'Escanear código QR';

  @override
  String get qrScanHint => 'Aponte para o código QR de um grupo';

  @override
  String get qrScanChecking => 'A verificar…';

  @override
  String get qrScanNotFound =>
      'Este grupo não está ativo — verifica o código ou tenta novamente';

  @override
  String get qrScanTryAnyway => 'Tentar mesmo assim';

  @override
  String get invalidQrTitle => 'Código QR inválido';

  @override
  String get invalidQrBody =>
      'Este código não pertence a um evento Crowd.\nEscaneie o código QR fornecido no evento.';

  @override
  String get groupCardRecent => 'RECENTE';

  @override
  String get groupCardPrivate => 'PRIVADO';

  @override
  String get eventNoNetworkBody =>
      'Sem rede — conecte-se ao mesmo Wi-Fi do anfitrião, ou mantenha os telefones próximos para o modo offline';

  @override
  String get eventErrWrongPin => 'PIN incorreto — tente novamente';

  @override
  String get eventErrNotFound => 'Grupo não encontrado — verifique o código';

  @override
  String get eventErrFull => 'Este grupo está cheio';

  @override
  String get eventErrLateJoin =>
      'O show já começou — entrada tardia desativada';

  @override
  String get eventErrQrOnly =>
      'Código QR necessário — escaneie o código no local';

  @override
  String get eventErrRejected =>
      'Não foi possível entrar — toque em Conectar para tentar novamente';

  @override
  String get eventHostNotRespondingNearby =>
      'O anfitrião não está respondendo — aproxime-se do dispositivo do anfitrião';

  @override
  String get eventHostNotRespondingWifi =>
      'O anfitrião não está respondendo — certifique-se de que ambos os telefones estão na mesma rede Wi-Fi, ou mantenha-os próximos para o modo offline';

  @override
  String get eventFlashWarning =>
      'Este show pode incluir luzes piscantes. Não recomendado para epilepsia fotossensível.';

  @override
  String get eventJoiningByCode => 'Entrando por código';

  @override
  String get eventPinRequired => 'PIN necessário';

  @override
  String get eventEnterPin => 'Digite o PIN de 4 dígitos';

  @override
  String get eventOrganizedBadge => 'EVENTO ORGANIZADO';

  @override
  String eventMembersListening(String count) {
    return '$count ouvindo';
  }

  @override
  String get eventDetailConnection => 'Conexão';

  @override
  String get eventDetailGuests => 'Convidados';

  @override
  String get eventDetailAccess => 'Acesso';

  @override
  String get eventConnManualCode => 'Código manual';

  @override
  String get eventConnUnknown => 'Desconhecido';

  @override
  String get eventConnNearbyShort => 'Por perto';

  @override
  String get eventConnLimitedShort => 'Limitado';

  @override
  String get eventConnTypeOnJoin => 'Tipo de conexão determinado ao entrar';

  @override
  String get eventConnTriesWifi =>
      'O app tenta o Wi-Fi primeiro, depois os dispositivos próximos';

  @override
  String get eventConnUseJoinScreen =>
      'Use a tela Entrar para descobrir a sala automaticamente e ter uma conexão mais suave';

  @override
  String get eventConnNearby => 'Próximo (Wi-Fi Aware)';

  @override
  String get eventConnLimitedCapacity => 'Capacidade limitada';

  @override
  String get eventConnDirectDevice =>
      'Direto de dispositivo para dispositivo · sem roteador necessário';

  @override
  String get eventConnRange30 => 'Alcance de até ~30 m · igual ao Wi-Fi';

  @override
  String get eventConnBestGroups30 =>
      'Ideal para grupos de até ~30 dispositivos';

  @override
  String get eventConnJoinSameWifi =>
      'Entre na mesma rede Wi-Fi para até ~100 convidados';

  @override
  String get eventConnKeepForeground =>
      'Mantenha o app em primeiro plano durante o show';

  @override
  String get eventConnWifiNetwork => 'Rede Wi-Fi';

  @override
  String get eventConnOptimal => 'Ótimo';

  @override
  String get eventConnSameLocalNet => 'Mesma rede local que o anfitrião';

  @override
  String get eventConnSupports100 => 'Suporta até ~100 convidados';

  @override
  String get eventConnBestSync => 'Melhor qualidade de sincronização e alcance';

  @override
  String get eventConnCurrent => 'Atual';

  @override
  String get eventConnBestType =>
      'Você está no melhor tipo de conexão. Mantenha o app em primeiro plano durante o show.';

  @override
  String get eventConnHowToImprove => 'Como melhorar';

  @override
  String get visSessionAutoClose =>
      'A sessão será encerrada automaticamente em 5 minutos (limite de 4 h).';

  @override
  String get visHostNotFound => 'Anfitrião não encontrado';

  @override
  String get visHostDisconnected => 'Anfitrião desconectado';

  @override
  String get visSwipeToChange => 'Deslize para mudar';

  @override
  String get visTapToExit => 'Toque 3× para sair';

  @override
  String get visBeatSyncQuestion => 'Quão bem o ritmo sincronizou?';

  @override
  String get visBeatSyncHelp => 'Ajuda-nos a melhorar a detecção de BPM';

  @override
  String get visFeedbackHint => 'Algo mais? (opcional)';

  @override
  String get visPaused => 'Pausado';

  @override
  String get visUntilShowStarts => 'até o show começar';

  @override
  String get visHostAdjusting => 'O anfitrião está ajustando as configurações';

  @override
  String get visShowEnded => 'Show encerrado';

  @override
  String get visStartingSoon => 'Começando em breve';

  @override
  String get visHostMayHaveLeft => 'O anfitrião pode ter saído da sessão.';

  @override
  String get visHostOffline => 'Ficaram offline ou saíram do alcance.';

  @override
  String get visNoAudio => 'Nenhum som detetado';

  @override
  String get visNoAudioBlocked =>
      'O microfone está bloqueado. Ativa-o nas Definições.';

  @override
  String get visNoAudioPermission => 'É necessária a permissão do microfone.';

  @override
  String get visNoAudioMicBusy => 'Outra app está a usar o microfone.';

  @override
  String get visNoAudioPlayMusic =>
      'Põe música por perto ou aproxima-te da coluna.';

  @override
  String get visNoAudioTapHide => 'Toca para ocultar durante este show';

  @override
  String get visNoAudioTapRetry => 'Toca para tentar de novo';

  @override
  String get visNoAudioTapAllow => 'Toca para permitir o microfone';

  @override
  String get visNoAudioTapSettings => 'Toca para abrir as Definições';

  @override
  String get visRaffleWinner => 'Vencedor';

  @override
  String get visIsWinner => 'é o vencedor!';

  @override
  String get betaConfirmEnableTitle => 'Ajudar a melhorar o Crowd?';

  @override
  String get betaConfirmEnableBody =>
      'O teu telemóvel enviará informação anónima quando algo corre mal e que funções usas — para corrigirmos problemas e fazer as luzes acompanharem melhor a música. Nunca ouvimos o teu áudio nem sabemos quem és.';

  @override
  String get betaConfirmDisableTitle => 'Parar de partilhar?';

  @override
  String get betaConfirmDisableBody =>
      'O teu telemóvel deixará de enviar seja o que for. Não há problema — podes reativar quando quiseres.';

  @override
  String get betaConfirmEnableCta => 'Sim, ajudar';

  @override
  String get betaConfirmDisableCta => 'Desativar';

  @override
  String get betaPointHelp =>
      'Estás a testar uma versão inicial — e a ajudar a moldá-la';

  @override
  String get betaPointData => 'O uso melhora a deteção do ritmo';

  @override
  String get betaPointPrivate => 'Nunca o teu áudio, nome ou localização';

  @override
  String get netWifiImprove =>
      'Mantém todos os telemóveis na mesma rede Wi-Fi e perto do router — é assim que o maior número de convidados fica perfeitamente sincronizado.';

  @override
  String get netKeepStrongLabel => 'Mantém-no forte';

  @override
  String get introHostTitle => 'És o anfitrião';

  @override
  String get introGuestTitle => 'Estás dentro';

  @override
  String get introSwipeEffect =>
      'Desliza para a esquerda ou direita para mudar o efeito';

  @override
  String get introTapExit => 'Toca no ecrã 3 vezes para sair';

  @override
  String get introTapToStart => 'Toca em qualquer lugar para começar';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

  @override
  String get buildUnidentifiedBanner =>
      'Build not identified — telemetry is OFF';

  @override
  String get audioAdvanced => 'Mais detalhes';

  @override
  String audioFactAccuracyMs(int ms) {
    return '±$ms ms';
  }

  @override
  String audioFactTweaksN(int count) {
    return '$count ajustes afinados';
  }

  @override
  String get audioFactLock => 'Encaixe no beat (último show)';

  @override
  String get audioLockGood => 'bom';

  @override
  String get audioLockFair => 'razoável';

  @override
  String get audioLockWeak => 'fraco';

  @override
  String get audioFactsDetail => 'Detalhes da medição';

  @override
  String get audioDetailTones => 'Tons de teste ouvidos';

  @override
  String get audioDetailRoom => 'Sala durante a medição';

  @override
  String get audioDetailReported => 'O telemóvel indicava';

  @override
  String get audioDetailMeasured => 'Realmente medido';

  @override
  String get audioDetailQuiet => 'silencioso o suficiente';

  @override
  String get audioDetailLoud => 'demasiado ruído';

  @override
  String get audioWhatMeasure =>
      '«Medir» toca alguns tons de teste e mede quando o microfone os ouve. Esse atraso é subtraído, para as luzes caírem no beat.';

  @override
  String get audioWhatReset =>
      '«Reiniciar» apaga o que este telemóvel aprendeu a ouvir música. Usa só se as luzes ficaram piores.';

  @override
  String get latencyCalOk => 'Medição bem-sucedida.';

  @override
  String get latencyCalFailHeadset =>
      'Desliga os auscultadores — é preciso o altifalante do telemóvel.';

  @override
  String get latencyCalFailMusic => 'Para a música neste telemóvel.';

  @override
  String get latencyCalFailVolume => 'Aumenta o volume de multimédia.';

  @override
  String get latencyCalFailNoise =>
      'Está demasiado ruído aqui — mede em silêncio.';

  @override
  String get latencyCalFailNoSignal =>
      'O microfone não ouviu o altifalante — em silêncio ou tapado?';

  @override
  String get latencyCalFailMic => 'Outra app está a usar o microfone.';

  @override
  String get latencyCalFailShow => 'Para primeiro o espetáculo de luzes.';

  @override
  String get feedbackSend => 'Enviar';

  @override
  String get feedbackHint => 'O que aconteceu? Quanto mais detalhes, melhor.';

  @override
  String get feedbackContactHint => 'E-mail (opcional, se quiseres resposta)';

  @override
  String get homeHeadline => 'Uma batida.\nTodas as luzes.';

  @override
  String get homeNearbyFind => 'Encontrar shows por perto';

  @override
  String get homeNearbyFindMeta => 'Toca para procurar';

  @override
  String get homeNearbyNone => 'Nenhum show por perto';

  @override
  String get homeNearbyNoneMeta => 'Toca para procurar de novo';

  @override
  String get homeNearbySearching => 'A procurar…';

  @override
  String get homeNearbyJoin => 'Toca para entrar';

  @override
  String get homeNearbyMany => 'Shows por perto';

  @override
  String get homeNearbyChoose => 'Toca para escolher';

  @override
  String get homeNearbyOffline => 'Sem rede';

  @override
  String get homeNearbyOfflineMeta => 'Liga o Wi-Fi para encontrar shows';

  @override
  String get nearbySheetTitle => 'Shows por perto';

  @override
  String get homeTileFeedback => 'Comentários';

  @override
  String get homeTileAudio => 'Áudio';

  @override
  String get homeTilePrivacy => 'Privacidade';

  @override
  String get homeTileSettings => 'Definições';

  @override
  String get homeTileFollow => 'Siga-nos';

  @override
  String get settingsDarkMode => 'Modo escuro';

  @override
  String get settingsDeleteData => 'Eliminar os meus dados';

  @override
  String get settingsBetaTitle => 'Ajuda a melhorar o Crowd';

  @override
  String get settingsBetaBody =>
      'Depois de cada show, o teu telemóvel envia-nos um relatório curto e anónimo sobre como as luzes funcionaram.';

  @override
  String get settingsBetaGetBeat => 'Se as luzes seguiram o ritmo';

  @override
  String get settingsBetaGetCrash => 'Se a app bloqueou ou fechou';

  @override
  String get settingsBetaGetPhone =>
      'O modelo do telemóvel e a versão do sistema';

  @override
  String get settingsBetaNever => 'Nunca o teu som, nome ou localização';

  @override
  String get settingsBetaDeleteAsk => 'Queres que os apaguemos? ';

  @override
  String get settingsDeleteBody =>
      'Envia-nos uma mensagem curta e apagamos tudo o que o teu telemóvel nos enviou.';

  @override
  String get homeTileWebsite => 'Site';

  @override
  String get settingsLanguage => 'Idioma';

  @override
  String get settingsPermissions => 'Permissões';

  @override
  String get settingsTerms => 'Termos de utilização';

  @override
  String get settingsLicenses => 'Licenças';

  @override
  String get settingsAbout => 'Sobre';

  @override
  String get aboutTagline =>
      'Transforma cada telemóvel numa parte do espetáculo de luzes.';

  @override
  String get aboutPrivacy => 'Política de privacidade';

  @override
  String get aboutLicences => 'Licenças de código aberto';

  @override
  String get aboutContact => 'Contacto';

  @override
  String get aboutEmail => 'E-mail';

  @override
  String get aboutEmailCopied => 'Endereço de email copiado';

  @override
  String get settingsMusicBrightness => 'O brilho segue a música';

  @override
  String get settingsTorch => 'Permitir lanterna';

  @override
  String get settingsLanguagePhone => 'Idioma do telemóvel';

  @override
  String get homeTileImprove => 'Melhorar';

  @override
  String get audioLearningLastToday => 'hoje';

  @override
  String get audioLearningLastYesterday => 'há 1 d';

  @override
  String get latencyCalGood =>
      'Boa medição. Guarda-a para afinar a sincronização.';

  @override
  String get feedbackSent => 'Enviado';

  @override
  String get feedbackErrorNetwork =>
      'Não foi possível enviar — verifica a ligação e tenta de novo.';

  @override
  String get feedbackErrorDetail => 'Acrescenta um pouco mais de detalhe.';

  @override
  String get betaPointFix => 'Relatórios de falhas aceleram correções';

  @override
  String get betaPointOff => 'Desliga quando quiseres';

  @override
  String get reportIntro => 'Diz-nos o que aconteceu ou o que melhorar.';

  @override
  String get reportSentBody => 'O teu feedback está a caminho. Obrigado!';

  @override
  String get reportDone => 'Concluído';

  @override
  String get audioIntro =>
      'O Crowd aprende como o teu telemóvel apanha o beat para as luzes o seguirem melhor.';

  @override
  String get audioStatusNone => 'Ainda sem afinação';

  @override
  String get audioTimingNone => 'Não medido';

  @override
  String get latencyCalChecking => 'A preparar o telemóvel…';

  @override
  String get latencyCalReady => 'Altifalante, volume e sala verificados.';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count telemóveis',
      one: '1 telemóvel',
    );
    return '$_temp0';
  }

  @override
  String audioLearningLastDaysAgo(Object count) {
    return 'há $count d';
  }

  @override
  String audioStatusLearned(int count) {
    return '$count shows aprendidos';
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
    return 'Tons ouvidos $kept de $played · sala $db dB, $verdict';
  }

  @override
  String audioDetailDelay(Object measured, Object reported) {
    return 'O telemóvel indica $reported ms, real $measured ms';
  }

  @override
  String get groupPublicLabel => 'Show público';

  @override
  String get groupPublicOnSub => 'Celulares por perto veem e podem entrar';

  @override
  String get groupGuestEffectsOffSub => 'Os convidados mostram o seu efeito';

  @override
  String get showBrightnessMusicSub => 'Mais brilho quando a música sobe';

  @override
  String get showBrightnessSteadySub => 'Um brilho constante';

  @override
  String get batteryTitle => 'Mantenha o show rodando';

  @override
  String get batteryBody =>
      'O Android pode pausar o Crowd em segundo plano para poupar bateria e cortar o show de luzes. Permita a atividade em segundo plano para que dure o evento inteiro.';

  @override
  String get batteryAllow => 'Permitir atividade em segundo plano';

  @override
  String groupPhonesJoinedOf(int count, int max) {
    return '$count/$max ligados';
  }

  @override
  String get netConnectionTitle => 'Ligação';

  @override
  String get netTierChecking => 'A verificar…';

  @override
  String get netTierExcellent => 'Excelente';

  @override
  String get netTierGood => 'Boa';

  @override
  String get netTierPoor => 'Fraca';

  @override
  String get netTierOffline => 'Sem ligação';

  @override
  String netTierCapacity(int max) {
    return 'Até $max convidados';
  }

  @override
  String get netExcellentBody =>
      'Estás numa rede Wi-Fi. Os telemóveis na mesma rede ligam-se por ela. Algumas redes de convidados bloqueiam isto.';

  @override
  String get netGoodBody =>
      'Wi-Fi ligado, sem rede. Os primeiros telemóveis têm uma ligação direta rápida, os restantes uma mais lenta. Só Android, por perto.';

  @override
  String get netPoorBody =>
      'Wi-Fi ligado, sem rede. Os telemóveis falam diretamente com o teu, mas devagar. Só alguns Android, por perto.';

  @override
  String get netOfflineBody2 =>
      'Sem Wi-Fi nem ligação direta, a maioria dos telemóveis não chega ao teu. O espetáculo continua neste telemóvel.';

  @override
  String get netImproveTitle => 'Como melhorar';

  @override
  String get netTipsExcellent =>
      'Pede aos convidados para usarem a mesma Wi-Fi.\nFiquem perto do router.';

  @override
  String get netTipsLink =>
      'Liga-te a uma Wi-Fi com os convidados, mesmo sem internet. Assim fica Excelente.\nMantém os telemóveis perto do teu.\nPermite “Dispositivos próximos” ao Crowd.';

  @override
  String get netTipsOffline =>
      'Liga o Wi-Fi; não precisas de te ligar a uma rede.\nOu liga-te a uma Wi-Fi com os convidados.';

  @override
  String get netHeadChecking => 'A verificar ligação…';

  @override
  String get netHeadExcellent => 'Ligação excelente';

  @override
  String get netHeadGood => 'Ligação boa';

  @override
  String get netHeadPoor => 'Ligação fraca';

  @override
  String get netHeadOffline => 'Sem ligação';

  @override
  String get onboardingSoundTitle => 'Ajustar\no som?';

  @override
  String get onboardingSoundTagline =>
      'O telemóvel toca alguns cliques e mede o seu atraso, para as luzes acertarem no ritmo. Alguns segundos, em silêncio.';
}

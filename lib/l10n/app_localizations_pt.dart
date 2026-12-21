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
  String get actionSkip => 'Ignorar';

  @override
  String get actionSend => 'Enviar';

  @override
  String get actionGoBack => 'Voltar';

  @override
  String get actionDismiss => 'Fechar';

  @override
  String get actionCopy => 'Copiar';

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
  String get startupUpdateTitle => 'Atualização necessária';

  @override
  String get startupUpdateBody =>
      'Atualize o Crowd para a versão mais recente para continuar.';

  @override
  String get startupUpdateAction => 'Atualizei, continuar';

  @override
  String get introMicNote =>
      'O Crowd usa o microfone só para ouvir o ritmo. O som nunca é gravado nem enviado.';

  @override
  String get introFlashNotice =>
      'Luzes piscantes intensas — tem cuidado se fores sensível à luz.';

  @override
  String get privacyResetTitle => 'Redefinir aprendizado de áudio?';

  @override
  String get privacyResetDone =>
      'Aprendizado de áudio redefinido para o padrão.';

  @override
  String get audioLearningTitle => 'Ajustado a este telemóvel';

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
  String get latencyCalTitle => 'Atraso do altifalante';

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
  String get groupLetOthersJoinSub =>
      'Outros telemóveis podem juntar-se a este show';

  @override
  String groupPhonesJoined(int count) {
    return '$count ligados';
  }

  @override
  String get groupOnlyYourPhone => 'Só o teu telemóvel';

  @override
  String get paletteCustom => 'Personalizada';

  @override
  String get settingsEditShow => 'Editar show';

  @override
  String get settingsShowIcon => 'Ícone';

  @override
  String get settingsShowIconHint => 'Toca no ícone para mudar';

  @override
  String get groupVisibleNearbyLabel => 'Visível para pessoas próximas';

  @override
  String get groupVisibleNearbySub => 'Qualquer pessoa por perto pode entrar';

  @override
  String get groupQrOnlySub => 'Apenas por código QR';

  @override
  String get groupStatusStarting => 'A iniciar…';

  @override
  String get groupStatusLiveWifi => 'Em direto · Em Wi-Fi';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'Em direto · Em Wi-Fi: $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'Em direto · Wi-Fi direto';

  @override
  String get groupStatusLiveNoNetwork => 'Em direto · Sem rede';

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
  String get settingsLightness => 'Luminosidade';

  @override
  String get settingsAutoContrast => 'Contraste auto';

  @override
  String get settingsCvdWarning => 'Baixo contraste para daltonismo';

  @override
  String get settingsCvdFix => 'Ajustar';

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
  String get visHoldToExit => 'Segure para sair';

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
  String get visHostOffline => 'Ficou offline ou saiu do alcance.';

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
  String get audioFactLock => 'Luzes no ritmo';

  @override
  String get audioLockGood => 'Ótimo';

  @override
  String get audioLockFair => 'OK';

  @override
  String get audioLockWeak => 'Instável';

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
  String get audioLockNone => 'Sem show ainda';

  @override
  String get audioLockHintNone => 'Mostra como correu o teu último show.';

  @override
  String get audioLockHintWeak => 'Aproxima-te da coluna ou aumenta o volume.';

  @override
  String get audioTimingDone => 'Corrigido';

  @override
  String get audioTimingHintNone =>
      'Toca em Medir se as luzes parecerem atrasadas.';

  @override
  String get audioTimingHintDone =>
      'As luzes são ajustadas para cair na batida.';

  @override
  String get audioLearningHint => 'O Crowd ajusta-se um pouco após cada show.';

  @override
  String get audioDetailCorrection => 'Correção de atraso';

  @override
  String get audioDetailScore => 'Pontuação de ritmo, último show';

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
  String get homeTileFollow => 'Segue-nos';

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
  String get settingsBetaNote =>
      'O som nunca é gravado. Os dados são guardados com um ID aleatório, não com o teu nome. Podes desativar a qualquer momento.';

  @override
  String get settingsSectionShow => 'Espetáculo de luzes';

  @override
  String get settingsSectionGeneral => 'Geral';

  @override
  String get settingsDeleteBody =>
      'Elimina permanentemente os registos anónimos de sessão e falhas associados a este telemóvel e desativa a partilha.';

  @override
  String get settingsDeleteConfirmCta => 'Eliminar permanentemente';

  @override
  String get settingsDeleteSuccess => 'Os teus dados foram eliminados.';

  @override
  String get settingsDeleteFailed =>
      'Não foi possível eliminar agora. Verifica a ligação e tenta novamente.';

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
      'O Crowd ajusta-se sozinho ao teu telemóvel. Aqui vês quão bem as luzes acompanharam a música e podes corrigir se parecerem atrasadas.';

  @override
  String get audioStatusNone => 'Ainda não';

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
    return 'Após $count shows';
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
  String get groupInvertLabel => 'Metade invertida';

  @override
  String get groupInvertOffSub => 'Todos os celulares brilham igual';

  @override
  String get groupInvertOnSub => 'Metade dos celulares brilha na outra cor';

  @override
  String get groupGuestEffectsOffSub => 'Os convidados mostram o seu efeito';

  @override
  String get showBrightnessMusicSub => 'Mais brilho quando a música sobe';

  @override
  String get showBrightnessSteadySub => 'Um brilho constante';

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
      'Os telemóveis na mesma rede que este encontram o espetáculo sozinhos. Algumas redes de convidados bloqueiam isto.';

  @override
  String get netGoodBody =>
      'Não é preciso rede: os telemóveis falam diretamente com este. Os primeiros são os mais rápidos. Só telemóveis Android por perto.';

  @override
  String get netPoorBody =>
      'Não é preciso rede: os telemóveis falam diretamente com este, mas devagar. Só alguns telemóveis Android por perto.';

  @override
  String get netOfflineBody2 =>
      'Os outros telemóveis ainda não encontram este. O espetáculo continua neste telemóvel.';

  @override
  String get netImproveTitle => 'Como melhorar';

  @override
  String get netTipsExcellent => 'Os convidados usam a mesma rede que tu.';

  @override
  String get netTipsLink =>
      'Para mais convidados, põe todos os telemóveis numa rede: em casa, no local ou o hotspot de um telemóvel.\nMantém os telemóveis perto do teu.\nPermite “Dispositivos próximos” ao Crowd.';

  @override
  String get netTipsOffline =>
      'Põe todos os telemóveis numa rede: em casa, no local ou o hotspot de um telemóvel.';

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
  String get eventErrNanWifiOff =>
      'Ativa o Wi-Fi para sincronização direta (não precisas de router).';

  @override
  String get eventErrHotspotUnavailable =>
      'Não é possível criar um hotspot para convidados sem Wi-Fi. Ativa o Wi-Fi (não precisas de router) e tenta novamente.';

  @override
  String get enterCodeTitle => 'Inserir código';

  @override
  String get enterCodeHint => 'Código de 6 caracteres';

  @override
  String get enterCodeInvalid =>
      'Introduz um código válido de 6 caracteres (A–Z, 2–9).';

  @override
  String get enterCodeJoinCta => 'Entrar';

  @override
  String get startupUpdateOpenStore => 'Atualizar agora';

  @override
  String get permissionCameraTitle => 'Acesso à câmera necessário';

  @override
  String get permissionCameraBody =>
      'O Crowd precisa de acesso à câmara para ler códigos QR de eventos. Ativa-o nas Definições.';

  @override
  String get permissionNearbyTitle => 'Dispositivos próximos necessários';

  @override
  String get permissionNearbyBody =>
      'O Crowd usa dispositivos próximos e Bluetooth para encontrar e sincronizar telemóveis à tua volta. Ativa-o nas Definições.';

  @override
  String get actionOpenSettings => 'Abrir definições';

  @override
  String get settingsFlashDisabled =>
      'A lanterna está desativada nas definições';

  @override
  String get settingsFlashEnable => 'Ativar';

  @override
  String get settingsFlashNoHardware => 'Este dispositivo não tem lanterna';

  @override
  String get errorSurfaceTitle => 'Algo parou';

  @override
  String get errorSurfaceBody =>
      'Volta atrás ou reabre o Crowd para continuar.';

  @override
  String get settingsBrightnessLabel => 'Brilho';

  @override
  String get inviteCodePrefix => 'Código';

  @override
  String get connFixRadioTitle => 'Deixa os outros telemóveis encontrar-te';

  @override
  String get connFixRadioBody =>
      'Toca em Ligar e ativa o interruptor na janela que abrir. Não precisas de escolher mais nada.';

  @override
  String get connFixRadioAction => 'Ligar';

  @override
  String get actionNotNow => 'Agora não';

  @override
  String get connFixSameTitle => 'Os telemóveis ainda não se veem';

  @override
  String get connFixSameBody =>
      'Põe todos os telemóveis na mesma rede: em casa, no local, ou ativa o hotspot num telemóvel e liga os outros a ele.';

  @override
  String get connFixSameBodyIos =>
      'Um iPhone só encontra outros telemóveis através de uma rede partilhada. Abre Definições em cada telemóvel e escolhe a mesma: em casa, no local ou o hotspot de um telemóvel.';

  @override
  String get dndPromptTitle => 'Sem interrupções durante o espetáculo';

  @override
  String get dndPromptBody =>
      'O Crowd pode silenciar chamadas e notificações enquanto as luzes correm e voltar a ligá-las depois. Toca em Permitir e ativa o Crowd na lista.';

  @override
  String get dndPromptBodyIos =>
      'Para nada aparecer sobre as luzes, antes do espetáculo desliza para baixo a partir do canto superior direito e toca na lua (Não incomodar).';

  @override
  String get dndPromptAllow => 'Permitir';

  @override
  String get homeNearbyNoPhones => 'Não se veem outros telemóveis';

  @override
  String get homeNearbyHowTo => 'Toca para ver o que fazer';

  @override
  String get betaConfirmEnableBody =>
      'O teu telemóvel enviará informação anónima quando algo corre mal e que funções usas — para corrigirmos problemas e fazer as luzes acompanharem melhor a música. Nunca ouvimos o teu áudio nem sabemos quem és.';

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
  String get homeEventName => 'Nome do evento';

  @override
  String get homeEventYours => 'O seu evento aqui';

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

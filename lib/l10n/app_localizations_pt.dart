// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppLocalizationsPt extends AppLocalizations {
  AppLocalizationsPt([String locale = 'pt']) : super(locale);

  @override
  String get homeStartTitle => 'Iniciar o show';

  @override
  String get homeStartSubtitle => 'Transforme música em cor';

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
  String get actionStartShow => 'Iniciar show de luzes';

  @override
  String get actionReconnect => 'Reconectar';

  @override
  String get actionConnect => 'Conectar';

  @override
  String get actionGoBack => 'Voltar';

  @override
  String get actionDismiss => 'Fechar';

  @override
  String get micAccessNeeded => 'É necessário acesso ao microfone';

  @override
  String get micAllow => 'Permitir microfone';

  @override
  String get startupUpdateTitle => 'Atualização necessária';

  @override
  String get startupUpdateBody =>
      'Atualize o Crowd para a versão mais recente para continuar.';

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
  String get settingsSetup => 'O teu show';

  @override
  String get settingsColorPalette => 'Paleta de cores';

  @override
  String get settingsFlashNote => 'Usa a lanterna, sem cores';

  @override
  String get settingsEffectStyle => 'Estilo de efeito';

  @override
  String get settingsOnline => 'Ao vivo';

  @override
  String get settingsInviteGuests => 'Convidar convidados';

  @override
  String get settingsGroupMode => 'Convidados';

  @override
  String groupPhonesJoined(int count) {
    return '$count ligados';
  }

  @override
  String get paletteCustom => 'Personalizada';

  @override
  String get settingsEditShow => 'Editar show';

  @override
  String get settingsShowIcon => 'Ícone';

  @override
  String get settingsShowIconHint => 'Toca no ícone para mudar';

  @override
  String get settingsCustomColors => 'Paleta personalizada';

  @override
  String get settingsColor1 => 'Cor 1';

  @override
  String get settingsColor2 => 'Cor 2';

  @override
  String get settingsSwapColors => 'Trocar cores';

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
  String get netConnectingBest => 'Conectando à melhor rede…';

  @override
  String get groupPrivateDescOn => 'Entrada apenas via código QR';

  @override
  String get groupEventName => 'Nome do show';

  @override
  String get groupInvite => 'Convidar';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Entrando em \"$ssid\" — toque em Entrar no aviso do sistema';
  }

  @override
  String get qrScanTitle => 'Escanear código QR';

  @override
  String get qrScanHint => 'Aponte para o código QR de um grupo';

  @override
  String get invalidQrTitle => 'Código QR inválido';

  @override
  String get invalidQrBody =>
      'Este código não pertence a um evento Crowd.\nEscaneie o código QR fornecido no evento.';

  @override
  String get eventNoNetworkBody =>
      'Sem rede — conecte-se ao mesmo Wi-Fi do anfitrião, ou mantenha os telefones próximos para o modo offline';

  @override
  String get eventErrNotFound =>
      'Grupo não encontrado — escaneie o QR novamente';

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
  String get visSessionAutoClose =>
      'A sessão será encerrada automaticamente em 5 minutos (limite de 4 h).';

  @override
  String get visHostNotFound => 'Anfitrião não encontrado';

  @override
  String get visHostDisconnected => 'Anfitrião desconectado';

  @override
  String get visTapToExit => 'Toca 3× para sair';

  @override
  String get visLightTooWarm => 'Telemóvel muito quente. A luz volta sozinha.';

  @override
  String get visTapForStatus => 'Toca 2×: estado e sair';

  @override
  String get visHoldToExit => 'Segure para sair';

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
  String get betaPointData => 'O uso melhora a deteção do ritmo';

  @override
  String get betaPointPrivate => 'Nunca o teu áudio, nome ou localização';

  @override
  String get introHostTitle => 'És o anfitrião';

  @override
  String get introGuestTitle => 'Estás dentro';

  @override
  String get introTapExit => 'Toca no ecrã 2 vezes para ver o estado e sair';

  @override
  String get introTapToStart => 'Toca em qualquer lugar para começar';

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
  String get feedbackHint => 'Descreve o problema ou a tua ideia…';

  @override
  String get feedbackContactHint => 'E-mail (opcional)';

  @override
  String get homeHeadline => 'Uma batida.\nTodas as luzes.';

  @override
  String get homeNearbyFind => 'Encontrar shows por perto';

  @override
  String get homeNearbyFindMeta => 'Toca para procurar';

  @override
  String get homeNearbyNone => 'Nenhum show por perto';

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
  String get homeTileSettings => 'Definições';

  @override
  String get homeTileFollow => 'Segue-nos';

  @override
  String get settingsDeleteData => 'Eliminar os meus dados';

  @override
  String get settingsBetaTitle => 'Ajuda a melhorar o Crowd';

  @override
  String get settingsBetaBody =>
      'Os dados anónimos dos teus shows ajudam-nos a melhorar o Crowd.';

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
  String get feedbackErrorNetwork =>
      'Não foi possível enviar — verifica a ligação e tenta de novo.';

  @override
  String get feedbackErrorDetail => 'Acrescenta um pouco mais de detalhe.';

  @override
  String get betaPointFix => 'Relatórios de falhas aceleram correções';

  @override
  String get betaPointOff => 'Desliga quando quiseres';

  @override
  String get reportIntro => 'Encontraste um erro ou tens uma ideia? Diz-nos.';

  @override
  String get reportSentBody => 'O teu feedback está a caminho. Obrigado!';

  @override
  String get reportSentTitle => 'Enviado';

  @override
  String get reportDone => 'Concluído';

  @override
  String get audioIntro =>
      'Quão bem as luzes acompanham a música neste telemóvel.';

  @override
  String get audioPageTitle => 'Áudio do telemóvel';

  @override
  String get audioResetTitle => 'Repor os dados de áudio?';

  @override
  String get audioResetConfirm => 'Repor';

  @override
  String get audioShowsTitle => 'Shows até agora';

  @override
  String get audioShowsHint => 'O Crowd ajusta-se um pouco após cada show.';

  @override
  String get audioResetBody =>
      'Apaga o que este telemóvel aprendeu. Os dados já enviados ficam; apaga-os nas Definições.';

  @override
  String get audioMeasureTitle => 'Medir o atraso da coluna';

  @override
  String get audioMeasureBody =>
      'Toca alguns cliques e mede o atraso da coluna. Precisa de uma sala silenciosa, sem auscultadores nem música.';

  @override
  String get audioMeasureStart => 'Iniciar';

  @override
  String get audioAdvPhone => 'Telemóvel';

  @override
  String get audioAdvModel => 'Modelo';

  @override
  String get audioAdvMic => 'Microfone';

  @override
  String get audioAdvScreen => 'Ecrã';

  @override
  String get audioAdvClass => 'Desempenho';

  @override
  String get audioStatusNone => 'Ainda não';

  @override
  String get audioTimingNone => 'Não medido';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dispositivos',
      one: '1 dispositivo',
    );
    return '$_temp0';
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
  String get groupPublicLabel => 'Show em grupo';

  @override
  String get groupPublicOnSub => 'Celulares por perto veem e podem entrar';

  @override
  String get groupInvertLabel => 'Metade invertida';

  @override
  String get groupInvertOffSub => 'Todos os celulares brilham igual';

  @override
  String get groupInvertOnSub => 'Metade dos celulares brilha na outra cor';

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
  String netExplainExcellent(int max) {
    return 'A ligação é excelente: os telemóveis na mesma rede encontram-se sozinhos, por isso podem juntar-se até $max convidados.';
  }

  @override
  String get netDoExcellent =>
      'Todos na mesma rede e o mais perto possível do router. Quanto mais perto os telemóveis, mais estável.';

  @override
  String netExplainGood(int max) {
    return 'A ligação é boa: os telemóveis Android próximos ligam-se diretamente, sem rede. Um telemóvel só aguenta um número limitado de ligações diretas, por isso podem juntar-se até $max convidados.';
  }

  @override
  String netExplainPoor(int max) {
    return 'A ligação é fraca: os telemóveis Android próximos ligam-se diretamente, mas devagar, e cada telemóvel extra abranda mais. Por isso podem juntar-se até $max convidados.';
  }

  @override
  String get netDoLink =>
      'Para mais convidados, põe todos os telemóveis na mesma rede. Mantém os telemóveis o mais perto possível.';

  @override
  String get netExplainOfflineIos =>
      'Este iPhone não encontra outros telemóveis agora, por isso ninguém se pode juntar. O show neste telemóvel continua a funcionar.';

  @override
  String get netDoOfflineIos =>
      'Põe todos os telemóveis na mesma rede: em casa, no local ou no ponto de acesso de um telemóvel.';

  @override
  String get netExplainOfflineAndroid =>
      'Este telemóvel não encontra outros telemóveis agora, por isso ninguém se pode juntar. O show neste telemóvel continua a funcionar.';

  @override
  String get netDoOfflineAndroid =>
      'Se vires o botão Ativar, toca nele e muda o interruptor; não precisas de te ligar a nada. Caso contrário, põe todos os telemóveis na mesma rede.';

  @override
  String get netImproveTitle => 'Como melhorar';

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
  String get settingsFlashComfort =>
      'O Modo conforto está ligado, por isso o Flash funciona como Basic.';

  @override
  String get settingsFlashNoHardware => 'Este dispositivo não tem lanterna';

  @override
  String get errorSurfaceTitle => 'Algo parou';

  @override
  String get errorSurfaceBody =>
      'Volta atrás ou reabre o Crowd para continuar.';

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
  String get dndPromptAllow => 'Permitir';

  @override
  String get homeNearbyNoPhones => 'Não se veem outros telemóveis';

  @override
  String get homeNearbyHowTo => 'Toca para ver o que fazer';

  @override
  String get betaConfirmEnableBody =>
      'O teu telemóvel enviará informação anónima quando algo corre mal e que funções usas — para corrigirmos problemas e fazer as luzes acompanharem melhor a música. Nunca ouvimos o teu áudio nem sabemos quem és.';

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
      'Ative **Não perturbe** ou o **modo avião** para que as notificações não interrompam o show.';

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
    return 'Festa $code';
  }

  @override
  String get settingsSafety => 'Modo conforto';

  @override
  String get settingsTorch => 'Permitir lanterna';

  @override
  String get settingsBetaPoint1 => 'Melhor deteção do ritmo';

  @override
  String get settingsBetaPoint2 => 'Luzes mais fluidas em cada telemóvel';

  @override
  String get settingsBetaPoint3 => 'Menos falhas';

  @override
  String get settingsBetaNever =>
      '* Nunca é enviado: som, dados pessoais ou localização.';

  @override
  String get safetyIntro => 'Adapta o show a como te sentes.';

  @override
  String get carefulTitle => 'Ativar modo conforto';

  @override
  String get carefulBody =>
      'Sem Flash nem lanterna, mudanças de cor mais calmas.';

  @override
  String get safetyNotSafe =>
      'A luz intermitente pode provocar convulsões em algumas pessoas, mesmo neste modo.';

  @override
  String get safetyUnwell =>
      'Se já tiveste alguma, consulta antes um médico. Se ficares com tonturas ou mal disposto, pára e desvia o olhar.';

  @override
  String get homeNearbyWaiting => 'À espera de um show';

  @override
  String get homeNearbyWaitingMeta => 'Aparece aqui automaticamente';

  @override
  String get demoShowNoConnect =>
      'Este é um show de demonstração, não há nada a que ligar.';

  @override
  String get homeNearbyTitle => 'Entrar num show';

  @override
  String get homeNearbyNoneYet => 'Ainda nenhum por perto';

  @override
  String homeNearbyManyShort(int count) {
    return '$count por perto';
  }

  @override
  String get comfortLightTitle => 'Luz mais suave';

  @override
  String get comfortLightBody => 'O ecrã fica mais escuro e quente';

  @override
  String get comfortMotionTitle => 'Sem padrões em movimento';

  @override
  String get comfortMotionBody => 'Uma cor calma, sem anéis nem ondas';

  @override
  String get comfortColoursTitle => 'Cores mais claras';

  @override
  String get comfortColoursBody => 'Cores bem diferentes';
}

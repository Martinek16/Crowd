// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get homeTaglinePrefix => 'Convierte tu teléfono en un ';

  @override
  String get homeTaglineHighlight => 'espectáculo de luces';

  @override
  String get homeWorksOffline => 'FUNCIONA SIN CONEXIÓN';

  @override
  String get homeNoLogin => 'SIN INICIAR SESIÓN';

  @override
  String get settingsAndPrivacy => 'Opciones';

  @override
  String get joinGroupTitle => 'Unirse al grupo';

  @override
  String get joinGroupSubtitle => 'Conéctate al show de un amigo';

  @override
  String get homeStartTitle => 'Empezar el show';

  @override
  String get homeStartSubtitle => 'Convierte la música en color';

  @override
  String get usernameChooseTitle => 'Elige un nombre de usuario';

  @override
  String get usernameChooseSubtitle =>
      'Usa el mismo nombre de usuario en cualquier dispositivo para acceder a tus eventos.';

  @override
  String get usernameErrMin => 'Mínimo 3 caracteres';

  @override
  String get usernameErrMax => 'Máximo 20 caracteres';

  @override
  String get usernameErrChars => 'Solo letras, números y _';

  @override
  String get usernameErrNotFound =>
      'Nombre de usuario no encontrado. Contacta con soporte para obtener acceso.';

  @override
  String get actionContinue => 'Continuar';

  @override
  String get betaTitle => 'Únete al programa beta';

  @override
  String get betaBody =>
      'Ayúdanos a mejorar Crowd compartiendo datos anónimos del dispositivo y de rendimiento. Sin información personal: solo las estadísticas que necesitamos para mejorar la app para todos.';

  @override
  String get betaInfoDevice => 'Modelo del dispositivo y versión del SO';

  @override
  String get betaInfoNetwork => 'Tipo de red (Wi-Fi / NAN / BLE)';

  @override
  String get betaInfoPerformance =>
      'Rendimiento de la app y calidad de sincronización';

  @override
  String get betaInfoNoPersonal =>
      'Sin contactos, identificadores personales ni historial de uso';

  @override
  String get betaJoin => 'Unirse a la beta';

  @override
  String get betaSkip => 'Omitir por ahora';

  @override
  String get actionCancel => 'Cancelar';

  @override
  String get actionApply => 'Aplicar';

  @override
  String get actionDone => 'Listo';

  @override
  String get actionExit => 'Salir';

  @override
  String get actionGotIt => 'Entendido';

  @override
  String get actionTryAgain => 'Reintentar';

  @override
  String get actionStartShow => 'Iniciar espectáculo de luces';

  @override
  String get actionReconnect => 'Reconectar';

  @override
  String get actionConnect => 'Conectar';

  @override
  String get actionSkip => 'Omitir';

  @override
  String get actionSend => 'Enviar';

  @override
  String get actionGoBack => 'Volver';

  @override
  String get actionDismiss => 'Cerrar';

  @override
  String get micAccessNeeded => 'Se necesita acceso al micrófono';

  @override
  String get micAllow => 'Permitir micrófono';

  @override
  String get orgMyEvents => 'Mis eventos';

  @override
  String get orgNew => 'Nuevo';

  @override
  String get orgNoEventsTitle => 'Aún no hay eventos';

  @override
  String get orgNoEventsBody =>
      'Crea tu primer evento y toma el control de tu espectáculo de luces.';

  @override
  String get orgCreateEvent => 'Crear evento';

  @override
  String get orgNewEvent => 'Nuevo evento';

  @override
  String get orgRenameEvent => 'Renombrar evento';

  @override
  String get orgEnterEventName => 'Introduce un nombre de evento';

  @override
  String get orgEditEvent => 'Editar evento';

  @override
  String get orgEditEventDesc => 'Cambia el nombre o el icono';

  @override
  String get orgDeleteEvent => 'Eliminar evento';

  @override
  String get orgDeleteEventDesc =>
      'Elimina permanentemente el evento y todos sus datos';

  @override
  String orgDeleteConfirm(String name) {
    return '¿Eliminar «$name»?';
  }

  @override
  String get orgDelete => 'Eliminar';

  @override
  String get orgSave => 'Guardar';

  @override
  String get orgLoadFailed => 'No se pudieron cargar los eventos.';

  @override
  String get orgCreateFailed =>
      'No se pudo crear el evento. Comprueba tu conexión a internet.';

  @override
  String get orgSaveFailed =>
      'No se pudieron guardar los cambios. Comprueba tu conexión.';

  @override
  String get orgDeleteFailed => 'No se pudo eliminar el evento.';

  @override
  String get orgNeverOpened => 'Nunca abierto';

  @override
  String get orgToday => 'Hoy';

  @override
  String get orgYesterday => 'Ayer';

  @override
  String orgDaysAgo(int n) {
    return 'hace $n d';
  }

  @override
  String orgWeeksAgo(int n) {
    return 'hace $n sem';
  }

  @override
  String orgMonthsAgo(int n) {
    return 'hace $n mes';
  }

  @override
  String get commonLive => 'EN VIVO';

  @override
  String get commonDemo => 'DEMO';

  @override
  String get orgDashStopBeforeReset =>
      'Detén el evento antes de restablecer el código de acceso.';

  @override
  String get orgDashResetTitle => '¿Restablecer el código de acceso?';

  @override
  String get orgDashResetBody =>
      'Esto genera un nuevo código de 6 caracteres y un QR.\n\nLos invitados con el código o QR antiguo ya no podrán unirse.';

  @override
  String get orgDashResetConfirm => 'Restablecer código';

  @override
  String get orgDashResetFailed =>
      'No se pudo restablecer el código. Revisa tu conexión.';

  @override
  String get orgDashSaveNameFailed =>
      'No se pudo guardar el nombre. Revisa tu conexión.';

  @override
  String get orgDashMaxPinned =>
      'Máximo 8 presets fijados. Desfija uno primero.';

  @override
  String get orgDashPresetRemoved => 'Este preset se eliminará.';

  @override
  String get orgDashStopShowTitle => '¿Detener el show?';

  @override
  String orgDashStopShowBody(int guests) {
    return 'El show de luces se pausará para los $guests invitados conectados. Siguen conectados.';
  }

  @override
  String get orgDashStopShowHold => 'Mantén para detener el show';

  @override
  String get orgDashKeepRunning => 'Seguir activo';

  @override
  String get orgDashLeaveTitle => '¿Salir del panel?';

  @override
  String get orgDashLeaveBody =>
      'Tendrás que reiniciar el evento desde el principio.';

  @override
  String get orgDashLeaveHold => 'Mantén para salir';

  @override
  String get orgDashStay => 'Quedarse';

  @override
  String get orgDashStopEventTitle => '¿Detener el evento?';

  @override
  String orgDashStopEventBodyActive(int guests) {
    return 'Esto desconectará a los $guests invitados de inmediato.';
  }

  @override
  String get orgDashStopEventBodyIdle =>
      'Esto finalizará el evento y cerrará la sala.';

  @override
  String get orgDashStopEventHold => 'Mantén para detener el evento';

  @override
  String get orgDashSettings => 'AJUSTES';

  @override
  String get orgDashShowSettings => 'Mostrar ajustes';

  @override
  String get orgDashPhaseOffline => 'Sin conexión';

  @override
  String orgDashOnline(int guests) {
    return 'En línea · $guests';
  }

  @override
  String get orgDashTabEvent => 'Evento';

  @override
  String get orgDashTabShow => 'Show';

  @override
  String get orgDashTabFlow => 'Flujo';

  @override
  String get orgDashTabControls => 'Controles';

  @override
  String get orgDashTabAudience => 'Público';

  @override
  String get orgDashTabAccess => 'Acceso';

  @override
  String get orgDashTabStatus => 'Estado';

  @override
  String get orgDashSettingsTitle => 'Ajustes';

  @override
  String get orgDashStartingScreen => 'Pantalla de inicio';

  @override
  String get orgDashEndingScreen => 'Pantalla final';

  @override
  String get orgDashIntermission => 'Intermedio';

  @override
  String get orgDashStarting => 'Iniciando';

  @override
  String get orgDashEndShort => 'Fin';

  @override
  String get orgDashBlackoutActive => 'Apagón activo — toca para restaurar';

  @override
  String get orgDashBlackout => 'Apagón';

  @override
  String get orgDashBarPresets => 'Presets';

  @override
  String get orgDashBarInteractions => 'Interacciones';

  @override
  String get orgDashBarBeat => 'Ritmo';

  @override
  String get orgDashMessageFallback => 'Mensaje';

  @override
  String get orgDashMicRequired => 'Se requiere permiso de micrófono';

  @override
  String orgDashWaitingToJoin(int count) {
    return 'Esperando para unirse ($count)';
  }

  @override
  String get orgDashGuest => 'Invitado';

  @override
  String get orgDashDeny => 'Denegar';

  @override
  String get orgDashAllow => 'Permitir';

  @override
  String get orgDashTabEventSub => 'Nombre, icono e información general';

  @override
  String get orgDashTabShowSub => 'Presets de efectos de luz guardados';

  @override
  String get orgDashTabFlowSub => 'Tiempos y pantallas del evento';

  @override
  String get orgDashTabControlsSub =>
      'Modo de show e interacciones del público';

  @override
  String get orgDashTabAudienceSub => 'Permisos de invitados y avisos';

  @override
  String get orgDashTabAccessSub => 'Visibilidad y reglas de entrada';

  @override
  String get orgDashTabStatusSub => 'Diagnóstico del evento en vivo';

  @override
  String get orgDashSaveName => 'Guardar nombre';

  @override
  String get orgDashSectionDescription => 'DESCRIPCIÓN';

  @override
  String get orgDashDescriptionHint =>
      'Lema breve que se muestra a los invitados al unirse';

  @override
  String get orgDashSaveDescription => 'Guardar descripción';

  @override
  String get orgDashSectionInfo => 'INFO';

  @override
  String get orgDashCodeCopied => 'Código copiado al portapapeles';

  @override
  String get orgDashJoinCode => 'Código de acceso';

  @override
  String get orgDashTapToCopy => 'Toca para copiar';

  @override
  String get orgDashResetJoinCode => 'Restablecer código de acceso';

  @override
  String get orgDashGeneratesNewCode => 'Genera un nuevo código y QR';

  @override
  String get orgDashSectionVisibility => 'VISIBILIDAD';

  @override
  String get orgDashPublicEvent => 'Evento público';

  @override
  String get orgDashPublicEventSub => 'Visible en la lista de eventos públicos';

  @override
  String get orgDashSectionEntry => 'ENTRADA';

  @override
  String get orgDashLockEvent => 'Bloquear evento';

  @override
  String get orgDashLockEventSub => 'Requerir PIN para unirse';

  @override
  String get orgDashQrOnly => 'Solo código QR';

  @override
  String get orgDashQrOnlySub =>
      'Desactivar acceso por código de texto — requiere escanear QR';

  @override
  String get orgDashSectionRules => 'REGLAS';

  @override
  String get orgDashAllowRejoin => 'Permitir reingreso';

  @override
  String get orgDashAllowRejoinSub =>
      'Los invitados pueden volver a unirse tras salir';

  @override
  String get orgDashAutoKick => 'Expulsar inactivos';

  @override
  String orgDashAutoKickSub(int minutes) {
    return 'Eliminar invitados inactivos durante $minutes min';
  }

  @override
  String get orgDashIdleTimeout => 'Tiempo de inactividad';

  @override
  String get orgDashIdleTimeoutSub =>
      'Minutos antes de eliminar a un invitado inactivo';

  @override
  String get orgDashSectionJoining => 'UNIRSE';

  @override
  String get orgDashApproveGuests => 'Aprobar invitados';

  @override
  String get orgDashApproveGuestsSub =>
      'Confirma manualmente cada solicitud antes de que entren';

  @override
  String get orgDashLateJoin => 'Unirse tarde';

  @override
  String get orgDashLateJoinSub =>
      'Permitir unirse después de que comience el show';

  @override
  String get orgDashSectionPermissions => 'PERMISOS';

  @override
  String get orgDashGuestReactions => 'Reacciones de invitados';

  @override
  String get orgDashGuestReactionsSub =>
      'Los invitados pueden enviar emojis visibles para el anfitrión';

  @override
  String get orgDashGuestEffects => 'Efectos de invitados';

  @override
  String get orgDashGuestEffectsSub =>
      'Los invitados pueden elegir su propio efecto de luz';

  @override
  String get orgDashSectionCapacity => 'CAPACIDAD';

  @override
  String get orgDashMaxGuests => 'Máx. invitados';

  @override
  String orgDashMaxGuestsRecommended(int n) {
    return 'Recomendado para la red actual: $n';
  }

  @override
  String get orgDashMaxGuestsSub => 'Limita cuántos invitados pueden unirse';

  @override
  String orgDashSuggest(int n) {
    return 'Sugerir $n';
  }

  @override
  String get orgDashCapacityWarning => 'Aviso de capacidad';

  @override
  String get orgDashCapacityWarningSub =>
      'Avisar cuando la sala se esté llenando';

  @override
  String get orgDashSectionSafety => 'SEGURIDAD';

  @override
  String get orgDashFlashWarning => 'Aviso de destellos';

  @override
  String get orgDashFlashWarningSub =>
      'Mostrar aviso de fotosensibilidad a los invitados al unirse';

  @override
  String get orgDashLive => 'En vivo';

  @override
  String get orgDashEdit => 'Editar';

  @override
  String get orgDashSectionMode => 'MODO';

  @override
  String get orgDashManualBeat => 'Ritmo manual';

  @override
  String get orgDashManualBeatSub => 'Toca la pantalla para marcar ritmos';

  @override
  String get orgDashManualBeatTitle => 'Modo de ritmo manual';

  @override
  String get orgDashManualBeatBody =>
      'En modo manual, el teléfono deja de escuchar la música. Los efectos cambian solo cuando tocas el botón Ritmo en el panel.\n\nUsa esto para tener control manual total sobre el show de luces.';

  @override
  String get orgDashEnable => 'Activar';

  @override
  String get orgDashOpenBeatPad => 'Abrir Beat Pad';

  @override
  String get orgDashAutomaticBeat =>
      'Automático – ritmo detectado por el micrófono';

  @override
  String get orgDashStrobeMode => 'Modo estroboscópico';

  @override
  String get orgDashStrobeModeSub => 'Destella a ritmo fijo — ignora la música';

  @override
  String get orgDashStrobeBody =>
      'El estroboscopio destella a ritmo fijo. Esto puede provocar epilepsia fotosensible.\n\nÚsalo solo si los invitados han sido advertidos.';

  @override
  String get orgDashEnableStrobe => 'Activar estroboscopio';

  @override
  String get orgDashStrobeRate => 'Frecuencia del estroboscopio';

  @override
  String get orgDashSectionInteractions => 'INTERACCIONES';

  @override
  String get orgDashSectionStart => 'INICIO';

  @override
  String get orgDashScheduledStart => 'Inicio programado';

  @override
  String get orgDashStartsImmediately => 'Empieza al instante al tocar';

  @override
  String get orgDashStartsScheduled => 'Empieza a la hora programada';

  @override
  String get orgDashScheduled => 'Programado';

  @override
  String get orgDashKeepAppOpen => 'Mantén la app abierta · Estate en el lugar';

  @override
  String get orgDashSectionScreens => 'PANTALLAS';

  @override
  String get orgDashStartingScreenSub => 'Se muestra cuando empieza el show';

  @override
  String get orgDashIntermissionSub =>
      'Se muestra mientras los invitados esperan';

  @override
  String get orgDashEndingScreenSub => 'Se muestra cuando termina el evento';

  @override
  String get orgDashChoose => 'Elegir';

  @override
  String get orgDashImageImportSoon => 'Importar imágenes muy pronto';

  @override
  String get orgDashChooseImage => 'Elegir imagen';

  @override
  String get orgDashLogoHint =>
      'Tu logo o gráfico — pantalla con marca para los invitados';

  @override
  String get orgDashSectionEvent => 'EVENTO';

  @override
  String get orgDashPhase => 'Fase';

  @override
  String get orgDashGuests => 'Invitados';

  @override
  String get orgDashDuration => 'Duración';

  @override
  String get orgDashEffect => 'Efecto';

  @override
  String get orgDashPalette => 'Paleta';

  @override
  String get orgDashSectionAudio => 'AUDIO';

  @override
  String get orgDashEnergy => 'Energía';

  @override
  String get orgDashBpmConfidence => 'Confianza de BPM';

  @override
  String get orgDashBrightness => 'Brillo';

  @override
  String get orgDashIoiBuffer => 'Búfer IOI';

  @override
  String get orgDashSectionSignal => 'SIGNAL';

  @override
  String get orgDashTransport => 'Transporte';

  @override
  String get orgDashNotChecked => 'Sin comprobar';

  @override
  String get orgDashSyncAge => 'Antigüedad de sincr.';

  @override
  String get orgDashAudioLag => 'Retardo de audio';

  @override
  String get orgDashLatency => 'Latencia';

  @override
  String get orgDashRunSignalCheck => 'Ejecutar comprobación de señal';

  @override
  String get orgDashSectionDisplay => 'PANTALLA';

  @override
  String get orgDashLiveStatsBar => 'Barra de estadísticas en vivo';

  @override
  String get orgDashLiveStatsBarSub =>
      'Mostrar BPM, sincr. y métricas de audio sobre la vista previa';

  @override
  String get orgDashSectionPresets => 'PRESETS';

  @override
  String get orgDashNoPresets =>
      'Aún no hay presets — toca Nuevo para guardar el look actual.';

  @override
  String orgDashStartsIn(String time) {
    return 'Empieza en $time';
  }

  @override
  String get orgDashScheduleEvent => 'Programar evento';

  @override
  String get orgDashStartEvent => 'Iniciar evento';

  @override
  String get orgDashStopEvent => 'Detener evento';

  @override
  String get orgDashStartShow => 'Iniciar show';

  @override
  String get orgDashStopShow => 'Detener show';

  @override
  String get orgDashNew => 'Nuevo';

  @override
  String get orgDashSave => 'Guardar';

  @override
  String get orgDashTypeMessage => 'Mensaje';

  @override
  String orgDashStrobeRateSub(int hz) {
    return '$hz destellos por segundo';
  }

  @override
  String get orgDashTypeRaffle => 'Sorteo';

  @override
  String get orgDashTypePoll => 'Encuesta';

  @override
  String get orgDashEditInteraction => 'Editar interacción';

  @override
  String get orgDashNewInteraction => 'Nueva interacción';

  @override
  String get orgDashName => 'Nombre';

  @override
  String get orgDashRaffleName => 'Nombre del sorteo';

  @override
  String get orgDashHowManyWinners => 'Cuántos ganadores';

  @override
  String get orgDashWriteMessage => 'Escribe tu mensaje aquí';

  @override
  String get orgDashQuestion => 'Pregunta';

  @override
  String get orgDashPollQuestion => 'Pregunta de la encuesta';

  @override
  String get orgDashAnswers => 'Respuestas';

  @override
  String orgDashOptionN(int n) {
    return 'Opción $n';
  }

  @override
  String get orgDashAddOption => 'Añadir opción';

  @override
  String get orgDashNoGuestsConnected => 'No hay invitados conectados';

  @override
  String get orgDashReroll => 'Volver a sortear';

  @override
  String get orgDashPickWinner => 'Elegir ganador';

  @override
  String get orgDashSendToGuests => 'Enviar a invitados';

  @override
  String get orgDashResendPoll => 'Reenviar encuesta';

  @override
  String get orgDashSendPoll => 'Enviar encuesta';

  @override
  String get orgDashStartingSoon => 'Empieza pronto';

  @override
  String get orgDashApplyNow => 'Aplicar ahora';

  @override
  String get orgDashTapBeat => 'TOCA RITMO';

  @override
  String get orgDashInviteGuests => 'Invitar invitados';

  @override
  String get orgDashInviteGuestsBody =>
      'Pide a los invitados que escaneen el código QR en la app Crowd.';

  @override
  String get orgDashChoose2Colors => 'Elige 2 colores';

  @override
  String get orgDashColorPickHint =>
      'Toca una ranura y luego elige un color de la escala de abajo.';

  @override
  String orgDashColorN(int n) {
    return 'Color $n';
  }

  @override
  String get orgDashNoNetwork =>
      'No hay red disponible – no se puede iniciar el evento';

  @override
  String orgDashReadyCapacity(int devices, String transport) {
    return 'Listo · hasta ~$devices dispositivos · $transport';
  }

  @override
  String get orgDashEnvCheck => 'Comprobación del entorno';

  @override
  String get orgDashEnvCheckBody =>
      'Comprobando si tu dispositivo está listo para ser anfitrión';

  @override
  String get orgDashCannotStart => 'No se puede iniciar';

  @override
  String get orgDashEffectBasic => 'Básico';

  @override
  String get orgDashEffectPulse => 'Pulso';

  @override
  String get orgDashEffectFlow => 'Flujo';

  @override
  String get orgDashEffectFlash => 'Destello';

  @override
  String get orgDashEditPreset => 'Editar preset';

  @override
  String get orgDashNewPreset => 'Nuevo preset';

  @override
  String get orgDashSaveChanges => 'Guardar cambios';

  @override
  String get orgDashSavePreset => 'Guardar preset';

  @override
  String get orgDashBeatPad => 'Beat Pad';

  @override
  String get orgDashBeat => 'RITMO';

  @override
  String get orgDashBeatPadHint =>
      'Toca para enviar un pulso de ritmo a todos los invitados';

  @override
  String get startupUpdateTitle => 'Actualización necesaria';

  @override
  String get startupUpdateBody =>
      'Actualiza Crowd a la última versión para continuar.';

  @override
  String get startupUpdateAction => 'Ya actualicé, continuar';

  @override
  String get onboardingSlide1Title => 'Tu móvil,\nuna luz.';

  @override
  String get onboardingSlide1Tagline =>
      'Levántalo. Oye la música y se ilumina al ritmo.';

  @override
  String get onboardingSlide2Title => 'Muchos móviles,\nun show.';

  @override
  String get onboardingSlide2Tagline =>
      'Empieza un show y los móviles cercanos se unen. Wi-Fi activada, sin internet.';

  @override
  String get onboardingSlide3Title => 'Listo.';

  @override
  String get onboardingSlide3Tagline =>
      'Crowd usa el micro solo para oír el ritmo. El sonido nunca se graba ni se envía.';

  @override
  String get onboardingPhotoAck =>
      'Luces brillantes e intermitentes. Estoy de acuerdo con eso.';

  @override
  String get onboardingGrantMic => 'Permitir micrófono';

  @override
  String get privacyResetTitle => '¿Restablecer el aprendizaje de audio?';

  @override
  String get privacyResetDone =>
      'Aprendizaje de audio restablecido a los valores predeterminados.';

  @override
  String get audioLearningTitle => 'Aprendizaje de audio';

  @override
  String get audioLearningWhatTitle => 'Qué es';

  @override
  String get audioLearningWhatBody =>
      'El micrófono de cada teléfono oye la música de forma un poco distinta. Crowd aprende cómo responde el tuyo y adapta su detección del ritmo para que coincida, así el show se siente más preciso específicamente en tu dispositivo.';

  @override
  String get audioLearningHowTitle => 'Cómo funciona';

  @override
  String get audioLearningHowBody =>
      'Después de cada show, Crowd revisa lo bien que las luces siguieron la música y ajusta suavemente sus propios parámetros de audio. Esto ocurre por completo en tu teléfono: no se graba ni se guarda ningún audio, y nunca se sube nada.';

  @override
  String get audioLearningWhenTitle => 'Cuándo restablecer';

  @override
  String get audioLearningWhenBody =>
      'Si alguna vez las luces se sienten fuera de ritmo —por ejemplo tras usar la app en una sala muy distinta o con un nuevo equipo de sonido— restablece el ajuste para borrar lo aprendido y empezar de cero.';

  @override
  String get audioLearningResetWarn =>
      'Esto borra de forma permanente el ajuste aprendido en este teléfono. Tus próximos shows volverán a aprender desde cero.';

  @override
  String get audioLearningResetCta => 'Reiniciar datos';

  @override
  String get audioLearningResetConfirm => 'Sí, restablecer ajuste';

  @override
  String get audioLearningCancel => 'Cancelar';

  @override
  String get latencyCalTitle => 'Sincronización del altavoz';

  @override
  String get latencyCalCta => 'Medir';

  @override
  String get latencyCalRunning => 'Escuchando… guarda silencio unos segundos.';

  @override
  String get latencyCalNoisy => 'Demasiado ruido de fondo — no se guardó.';

  @override
  String get latencyCalFailed => 'La medición falló — inténtalo otra vez.';

  @override
  String get settingsVersionDate => 'Junio de 2026';

  @override
  String get settingsSetup => 'Tu show';

  @override
  String get settingsColorPalette => 'Paleta de colores';

  @override
  String get settingsFlashNote => 'Usa la linterna, sin colores';

  @override
  String get settingsEffectStyle => 'Estilo de efecto';

  @override
  String get settingsStarting => 'Iniciando…';

  @override
  String get settingsOnline => 'En directo';

  @override
  String get settingsInviteGuests => 'Invitar a invitados';

  @override
  String get settingsGroupMode => 'Invitados';

  @override
  String get settingsHostGroup => 'Deja que otros se unan';

  @override
  String get settingsJoinCode => 'Código para unirse';

  @override
  String get groupVisibleNearby => 'Visible cerca';

  @override
  String get groupQrOnly => 'Solo QR';

  @override
  String get groupSharingOff => 'Apagado';

  @override
  String get groupLetOthersJoinSub => 'Other phones can join this show';

  @override
  String groupPhonesJoined(int count) {
    return '$count unidos';
  }

  @override
  String get groupOnlyYourPhone => 'Solo tu teléfono';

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
      'Oculto para los cercanos · unirse solo por QR';

  @override
  String groupJoinedOf(int joined, int max) {
    return '$joined/$max unidos';
  }

  @override
  String groupUpToOnWifi(int count) {
    return 'Hasta $count por Wi-Fi';
  }

  @override
  String get groupCodeCopied => 'Código copiado';

  @override
  String get actionShare => 'Compartir';

  @override
  String get settingsConfigureNameGuest =>
      'Configurar nombre y ajustes de invitados';

  @override
  String get settingsCustomColors => 'Paleta personalizada';

  @override
  String get settingsColor1 => 'Color 1';

  @override
  String get settingsColor2 => 'Color 2';

  @override
  String get settingsSwapColors => 'Intercambiar colores';

  @override
  String get settingsColorsMustDiffer =>
      'Elige dos colores claramente diferentes';

  @override
  String get effectBasic => 'Básico';

  @override
  String get effectPulse => 'Pulso';

  @override
  String get effectFlow => 'Flujo';

  @override
  String get effectFlash => 'Flash';

  @override
  String get shareBody => '¡Únete a mi espectáculo de luces de Crowd!';

  @override
  String get shareSubject => 'Espectáculo de luces de Crowd';

  @override
  String get netWifi => 'Wi-Fi';

  @override
  String get netWifiBody =>
      'Cada teléfono se sincroniza por tu Wi-Fi, así todo el espectáculo de luces se mantiene perfectamente al compás. Los invitados pueden unirse desde cualquier lugar de la misma red, sin internet.';

  @override
  String get netNanTitle => 'Sin router — sincronización directa';

  @override
  String get netNanBody =>
      'No hace falta router Wi-Fi: los teléfonos se conectan directamente entre sí. Funciona en cualquier lugar, aunque el alcance y el número de invitados son más limitados.';

  @override
  String get netOfflineTitle => 'Sin red';

  @override
  String get netOfflineBody =>
      'No se encontró ninguna red, así que otros teléfonos aún no ven este. Aun así puedes lanzar un espectáculo de luces en solitario en este dispositivo.';

  @override
  String get netHowLabel => 'Cómo funciona';

  @override
  String get netImproveLabel => 'Conecta más';

  @override
  String get netNanImprove =>
      'Pon todos los teléfonos en la misma Wi-Fi — incluso una sin internet — para llegar a toda la sala y recibir más invitados.';

  @override
  String get netOfflineImprove =>
      'Activa el Wi-Fi y únete a una red para que los teléfonos se encuentren. En Android también puedes alojar teléfonos cercanos con el Wi-Fi apagado.';

  @override
  String get capUpTo20 => 'Hasta 20 invitados';

  @override
  String get capUpTo8 => 'Hasta 8 invitados';

  @override
  String capUpToGuests(int count) {
    return 'Hasta $count invitados';
  }

  @override
  String get capSoloOnly => 'Solo individual';

  @override
  String get groupCapacity => 'Capacidad';

  @override
  String get netConnectingBest => 'Conectando a la mejor red…';

  @override
  String get netWifiConnected => 'Wi-Fi conectado';

  @override
  String get netNoRouterP2p => 'Sin router — sincronización directa';

  @override
  String get netNoNetworkDetected => 'No se detectó ninguna red';

  @override
  String get groupMaxGuests => 'Máximo de invitados';

  @override
  String groupConnected(int count) {
    return '$count conectados';
  }

  @override
  String get groupLimitJoin => 'Limitar cuántos pueden unirse';

  @override
  String get groupSecurity => 'Seguridad';

  @override
  String get groupPrivateEvent => 'Show privado';

  @override
  String get groupPrivateDescOn =>
      'Unirse solo mediante código QR o introducción manual del código';

  @override
  String get groupPrivateDescOff =>
      'Visible para todos los que estén cerca sin código';

  @override
  String get groupLockPin => 'Bloquear con PIN';

  @override
  String get groupLockPinDescOn =>
      'Los invitados necesitan un PIN de 4 dígitos';

  @override
  String get groupLockPinDescOff =>
      'Cualquiera que tenga el código puede unirse';

  @override
  String get groupEnterPinError => 'Introduce un PIN de 4 dígitos';

  @override
  String get groupSetup => 'Configuración del grupo';

  @override
  String get groupEventName => 'Nombre del show';

  @override
  String get groupInvite => 'Invitar';

  @override
  String get groupShowQr => 'Mostrar código QR';

  @override
  String get groupShowQrDesc =>
      'Toca para abrir: escanea para unirte al instante';

  @override
  String get groupInviteFriends => 'Invitar a amigos';

  @override
  String get groupInviteFriendsDesc =>
      'Escanea para unirte · toca para compartir';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Uniéndose a \"$ssid\": toca Unirse en el aviso del sistema';
  }

  @override
  String get groupModeJoinTitle => 'Unirse al grupo';

  @override
  String get groupModeSearchHint => 'Introduce el nombre o el código del grupo';

  @override
  String get groupModeNoWifiSearching =>
      'Sin Wi-Fi: buscando dispositivos cercanos directamente';

  @override
  String get groupModeLiveEvents => 'Eventos en vivo';

  @override
  String get groupModeNoMatching => 'No hay grupos coincidentes';

  @override
  String get groupModeNoGroups => 'No se encontraron grupos';

  @override
  String get groupModeTryDifferent =>
      'Prueba con un nombre diferente o introduce un código';

  @override
  String get groupModePullRefresh =>
      'Desliza hacia abajo para actualizar o introduce un código arriba';

  @override
  String get groupModeHideSearch => 'Ocultar búsqueda';

  @override
  String get groupModeSearchScan => 'Buscar o escanear código';

  @override
  String get qrScanTitle => 'Escanear código QR';

  @override
  String get qrScanHint => 'Apunta a un código QR de grupo';

  @override
  String get qrScanChecking => 'Comprobando…';

  @override
  String get qrScanNotFound =>
      'Este grupo no está activo — revisa el código o inténtalo de nuevo';

  @override
  String get qrScanTryAnyway => 'Intentar de todos modos';

  @override
  String get invalidQrTitle => 'Código QR no válido';

  @override
  String get invalidQrBody =>
      'Este código no pertenece a un evento de Crowd.\nEscanea el código QR proporcionado en el evento.';

  @override
  String get groupCardRecent => 'RECIENTE';

  @override
  String get groupCardPrivate => 'PRIVADO';

  @override
  String get eventNoNetworkBody =>
      'Sin red: conéctate a la misma Wi-Fi que el anfitrión o mantén los teléfonos cerca para el modo sin conexión';

  @override
  String get eventErrWrongPin => 'PIN incorrecto: reinténtalo';

  @override
  String get eventErrNotFound => 'Grupo no encontrado: comprueba el código';

  @override
  String get eventErrFull => 'Este grupo está lleno';

  @override
  String get eventErrLateJoin =>
      'El espectáculo ya comenzó: la unión tardía está deshabilitada';

  @override
  String get eventErrQrOnly =>
      'Se requiere código QR: escanea el código en el lugar';

  @override
  String get eventErrRejected =>
      'No se pudo unir: toca Conectar para reintentar';

  @override
  String get eventHostNotRespondingNearby =>
      'El anfitrión no responde: acércate al dispositivo del anfitrión';

  @override
  String get eventHostNotRespondingWifi =>
      'El anfitrión no responde: asegúrate de que ambos teléfonos estén en la misma Wi-Fi o mantenlos cerca para el modo sin conexión';

  @override
  String get eventFlashWarning =>
      'Este espectáculo puede incluir luces intermitentes. No apto para epilepsia fotosensible.';

  @override
  String get eventJoiningByCode => 'Uniéndose por código';

  @override
  String get eventPinRequired => 'PIN requerido';

  @override
  String get eventEnterPin => 'Introduce el PIN de 4 dígitos';

  @override
  String get eventOrganizedBadge => 'EVENTO ORGANIZADO';

  @override
  String eventMembersListening(String count) {
    return '$count escuchando';
  }

  @override
  String get eventDetailConnection => 'Conexión';

  @override
  String get eventDetailGuests => 'Invitados';

  @override
  String get eventDetailAccess => 'Acceso';

  @override
  String get eventConnManualCode => 'Código manual';

  @override
  String get eventConnUnknown => 'Desconocido';

  @override
  String get eventConnNearbyShort => 'Cercano';

  @override
  String get eventConnLimitedShort => 'Limitado';

  @override
  String get eventConnTypeOnJoin =>
      'El tipo de conexión se determina al unirse';

  @override
  String get eventConnTriesWifi =>
      'La app prueba primero Wi-Fi, luego dispositivos cercanos';

  @override
  String get eventConnUseJoinScreen =>
      'Usa la pantalla Unirse para descubrir la sala automáticamente y lograr una conexión más fluida';

  @override
  String get eventConnNearby => 'Cercano (Wi-Fi Aware)';

  @override
  String get eventConnLimitedCapacity => 'Capacidad limitada';

  @override
  String get eventConnDirectDevice =>
      'Dispositivo a dispositivo directo · sin router necesario';

  @override
  String get eventConnRange30 => 'Alcance de hasta ~30 m · igual que Wi-Fi';

  @override
  String get eventConnBestGroups30 =>
      'Ideal para grupos de hasta ~30 dispositivos';

  @override
  String get eventConnJoinSameWifi =>
      'Únete a la misma red Wi-Fi para hasta ~100 invitados';

  @override
  String get eventConnKeepForeground =>
      'Mantén la app en primer plano durante el espectáculo';

  @override
  String get eventConnWifiNetwork => 'Red Wi-Fi';

  @override
  String get eventConnOptimal => 'Óptimo';

  @override
  String get eventConnSameLocalNet => 'Misma red local que el anfitrión';

  @override
  String get eventConnSupports100 => 'Admite hasta ~100 invitados';

  @override
  String get eventConnBestSync => 'Mejor calidad de sincronización y alcance';

  @override
  String get eventConnCurrent => 'Actual';

  @override
  String get eventConnBestType =>
      'Estás en el mejor tipo de conexión. Mantén la app en primer plano durante el espectáculo.';

  @override
  String get eventConnHowToImprove => 'Cómo mejorar';

  @override
  String get visSessionAutoClose =>
      'La sesión se cerrará automáticamente en 5 minutos (límite de 4 h).';

  @override
  String get visHostNotFound => 'Anfitrión no encontrado';

  @override
  String get visHostDisconnected => 'Anfitrión desconectado';

  @override
  String get visSwipeToChange => 'Desliza para cambiar';

  @override
  String get visTapToExit => 'Toca 3× para salir';

  @override
  String get visBeatSyncQuestion =>
      '¿Qué tal estuvo la sincronización del ritmo?';

  @override
  String get visBeatSyncHelp => 'Nos ayuda a mejorar la detección de BPM';

  @override
  String get visFeedbackHint => '¿Algo más? (opcional)';

  @override
  String get visPaused => 'En pausa';

  @override
  String get visUntilShowStarts => 'hasta que empiece el espectáculo';

  @override
  String get visHostAdjusting => 'El anfitrión está ajustando la configuración';

  @override
  String get visShowEnded => 'Espectáculo finalizado';

  @override
  String get visStartingSoon => 'Comienza pronto';

  @override
  String get visHostMayHaveLeft =>
      'Es posible que el anfitrión haya abandonado la sesión.';

  @override
  String get visHostOffline => 'Se desconectaron o salieron del alcance.';

  @override
  String get visNoAudio => 'No se detecta audio';

  @override
  String get visNoAudioBlocked =>
      'El micrófono está bloqueado. Actívalo en Ajustes.';

  @override
  String get visNoAudioPermission => 'Se necesita permiso para el micrófono.';

  @override
  String get visNoAudioMicBusy => 'Otra app está usando el micrófono.';

  @override
  String get visNoAudioPlayMusic => 'Pon música cerca o acércate al altavoz.';

  @override
  String get visNoAudioTapHide => 'Toca para ocultarlo durante este show';

  @override
  String get visNoAudioTapRetry => 'Toca para volver a intentarlo';

  @override
  String get visNoAudioTapAllow => 'Toca para permitir el micrófono';

  @override
  String get visNoAudioTapSettings => 'Toca para abrir Ajustes';

  @override
  String get visRaffleWinner => 'Ganador';

  @override
  String get visIsWinner => '¡es el ganador!';

  @override
  String get betaConfirmEnableTitle => '¿Ayudar a mejorar Crowd?';

  @override
  String get betaConfirmEnableBody =>
      'Tu teléfono nos enviará información anónima cuando algo falle y qué funciones usas, para que podamos corregir problemas y hacer que las luces sigan mejor la música. Nunca escuchamos tu audio ni sabemos quién eres.';

  @override
  String get betaConfirmDisableTitle => '¿Dejar de compartir?';

  @override
  String get betaConfirmDisableBody =>
      'Tu teléfono ya no enviará nada. No hay problema: puedes volver a activarlo cuando quieras.';

  @override
  String get betaConfirmEnableCta => 'Sí, ayudar';

  @override
  String get betaConfirmDisableCta => 'Desactivar';

  @override
  String get betaPointHelp =>
      'Estás probando una versión inicial y ayudas a darle forma';

  @override
  String get betaPointData => 'El uso mejora la detección del ritmo';

  @override
  String get betaPointPrivate => 'Nunca tu audio, nombre o ubicación';

  @override
  String get netWifiImprove =>
      'Mantén todos los teléfonos en la misma Wi-Fi y cerca del router: así se mantienen sincronizados la mayor cantidad de invitados.';

  @override
  String get netKeepStrongLabel => 'Mantenlo fuerte';

  @override
  String get introHostTitle => 'Eres el anfitrión';

  @override
  String get introGuestTitle => 'Ya estás dentro';

  @override
  String get introSwipeEffect =>
      'Desliza a izquierda o derecha para cambiar el efecto';

  @override
  String get introTapExit => 'Toca la pantalla 3 veces para salir';

  @override
  String get introTapToStart => 'Toca en cualquier lugar para empezar';

  @override
  String get homeMisbuildNoBackend =>
      'MISBUILD: no backend credentials. Telemetry and remote config are OFF. Rebuild with --dart-define-from-file.';

  @override
  String get buildUnidentifiedBanner =>
      'Build not identified — telemetry is OFF';

  @override
  String get audioAdvanced => 'Más detalles';

  @override
  String audioFactAccuracyMs(int ms) {
    return '±$ms ms';
  }

  @override
  String audioFactTweaksN(int count) {
    return '$count ajustes afinados';
  }

  @override
  String get audioFactLock => 'Enganche al beat (último show)';

  @override
  String get audioLockGood => 'bueno';

  @override
  String get audioLockFair => 'aceptable';

  @override
  String get audioLockWeak => 'flojo';

  @override
  String get audioFactsDetail => 'Detalles de la medición';

  @override
  String get audioDetailTones => 'Tonos de prueba oídos';

  @override
  String get audioDetailRoom => 'Sala al medir';

  @override
  String get audioDetailReported => 'El teléfono informa';

  @override
  String get audioDetailMeasured => 'Medido de verdad';

  @override
  String get audioDetailQuiet => 'bastante silencioso';

  @override
  String get audioDetailLoud => 'demasiado ruido';

  @override
  String get audioWhatMeasure =>
      '«Medir» reproduce unos tonos de prueba y mide cuándo los oye el micrófono. Ese retardo se resta, así las luces caen en el beat.';

  @override
  String get audioWhatReset =>
      '«Reiniciar» borra lo que este teléfono aprendió al oír música. Úsalo solo si las luces empeoraron.';

  @override
  String get latencyCalOk => 'Medición correcta.';

  @override
  String get latencyCalFailHeadset =>
      'Desconecta los auriculares — hace falta el altavoz del teléfono.';

  @override
  String get latencyCalFailMusic => 'Detén la música de este teléfono.';

  @override
  String get latencyCalFailVolume => 'Sube el volumen multimedia.';

  @override
  String get latencyCalFailNoise => 'Hay demasiado ruido — mide en silencio.';

  @override
  String get latencyCalFailNoSignal =>
      'El micrófono no oyó el altavoz — ¿silenciado o tapado?';

  @override
  String get latencyCalFailMic => 'Otra app está usando el micrófono.';

  @override
  String get latencyCalFailShow => 'Detén primero el espectáculo de luces.';

  @override
  String get feedbackSend => 'Enviar';

  @override
  String get feedbackHint => '¿Qué ha pasado? Cuantos más detalles, mejor.';

  @override
  String get feedbackContactHint => 'Correo (opcional, si quieres respuesta)';

  @override
  String get homeHeadline => 'Un latido.\nTodas las luces.';

  @override
  String get homeNearbyFind => 'Buscar shows cerca';

  @override
  String get homeNearbyFindMeta => 'Toca para buscar';

  @override
  String get homeNearbyNone => 'No hay shows cerca';

  @override
  String get homeNearbyNoneMeta => 'Toca para buscar otra vez';

  @override
  String get homeNearbySearching => 'Buscando…';

  @override
  String get homeNearbyJoin => 'Toca para unirte';

  @override
  String get homeNearbyMany => 'Shows cerca';

  @override
  String get homeNearbyChoose => 'Toca para elegir';

  @override
  String get homeNearbyOffline => 'Sin red';

  @override
  String get homeNearbyOfflineMeta => 'Activa el Wi-Fi para encontrar shows';

  @override
  String get nearbySheetTitle => 'Shows cerca';

  @override
  String get homeTileFeedback => 'Comentarios';

  @override
  String get homeTileAudio => 'Audio';

  @override
  String get homeTilePrivacy => 'Privacidad';

  @override
  String get homeTileSettings => 'Ajustes';

  @override
  String get homeTileFollow => 'Síguenos';

  @override
  String get settingsDarkMode => 'Modo oscuro';

  @override
  String get settingsDeleteData => 'Eliminar mis datos';

  @override
  String get settingsBetaTitle => 'Ayuda a mejorar Crowd';

  @override
  String get settingsBetaBody =>
      'Después de cada show, tu teléfono nos envía un informe breve y anónimo sobre cómo funcionaron las luces.';

  @override
  String get settingsBetaGetBeat => 'Si las luces siguieron el ritmo';

  @override
  String get settingsBetaGetCrash => 'Si la app se bloqueó o se cerró';

  @override
  String get settingsBetaGetPhone =>
      'El modelo de tu teléfono y la versión del sistema';

  @override
  String get settingsBetaNever => 'Nunca tu sonido, nombre ni ubicación';

  @override
  String get settingsBetaDeleteAsk => '¿Quieres que los borremos? ';

  @override
  String get settingsDeleteBody =>
      'Envíanos un mensaje corto y borraremos todo lo que tu teléfono nos ha enviado.';

  @override
  String get homeTileWebsite => 'Sitio web';

  @override
  String get settingsLanguage => 'Idioma';

  @override
  String get settingsPermissions => 'Permisos';

  @override
  String get settingsTerms => 'Condiciones de uso';

  @override
  String get settingsLicenses => 'Licencias';

  @override
  String get settingsAbout => 'Acerca de';

  @override
  String get aboutTagline =>
      'Convierte cada teléfono en parte del espectáculo de luces.';

  @override
  String get aboutPrivacy => 'Política de privacidad';

  @override
  String get aboutLicences => 'Licencias de código abierto';

  @override
  String get aboutContact => 'Contacto';

  @override
  String get aboutEmail => 'E-mail';

  @override
  String get aboutEmailCopied => 'Correo copiado';

  @override
  String get settingsMusicBrightness => 'El brillo sigue la música';

  @override
  String get settingsTorch => 'Permitir linterna';

  @override
  String get settingsLanguagePhone => 'Idioma del teléfono';

  @override
  String get homeTileImprove => 'Mejorar';

  @override
  String get audioLearningLastToday => 'hoy';

  @override
  String get audioLearningLastYesterday => 'hace 1 d';

  @override
  String get latencyCalGood =>
      'Buena medición. Guárdala para afinar la sincronización.';

  @override
  String get feedbackSent => 'Enviado';

  @override
  String get feedbackErrorNetwork =>
      'No se pudo enviar — revisa la conexión e inténtalo otra vez.';

  @override
  String get feedbackErrorDetail => 'Añade un poco más de detalle.';

  @override
  String get betaPointFix => 'Informes de fallos: arreglos más rápidos';

  @override
  String get betaPointOff => 'Desactívalo cuando quieras';

  @override
  String get reportIntro => 'Cuéntanos qué pasó o qué mejorarías.';

  @override
  String get reportSentBody => 'Tus comentarios van en camino. ¡Gracias!';

  @override
  String get reportDone => 'Listo';

  @override
  String get audioIntro =>
      'Crowd aprende cómo tu teléfono capta el beat para que las luces lo sigan mejor.';

  @override
  String get audioStatusNone => 'Sin ajuste todavía';

  @override
  String get audioTimingNone => 'Sin medir';

  @override
  String get latencyCalChecking => 'Preparando el teléfono…';

  @override
  String get latencyCalReady => 'Altavoz, volumen y sala comprobados.';

  @override
  String homeNearbyPhones(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count teléfonos',
      one: '1 teléfono',
    );
    return '$_temp0';
  }

  @override
  String audioLearningLastDaysAgo(Object count) {
    return 'hace $count d';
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
    return 'Tonos oídos $kept de $played · sala $db dB, $verdict';
  }

  @override
  String audioDetailDelay(Object measured, Object reported) {
    return 'El teléfono informa $reported ms, real $measured ms';
  }

  @override
  String get groupPublicLabel => 'Show público';

  @override
  String get groupPublicOnSub => 'Los móviles cercanos lo ven y pueden unirse';

  @override
  String get groupGuestEffectsOffSub => 'Los invitados muestran tu efecto';

  @override
  String get showBrightnessMusicSub => 'Más brillo cuando la música sube';

  @override
  String get showBrightnessSteadySub => 'Un brillo constante';

  @override
  String get batteryTitle => 'Que el show no se corte';

  @override
  String get batteryBody =>
      'Android puede pausar Crowd en segundo plano para ahorrar batería y cortar el show de luces. Permite la actividad en segundo plano para que siga durante todo el evento.';

  @override
  String get batteryAllow => 'Permitir actividad en segundo plano';

  @override
  String groupPhonesJoinedOf(int count, int max) {
    return '$count/$max unidos';
  }

  @override
  String get netConnectionTitle => 'Conexión';

  @override
  String get netTierChecking => 'Comprobando…';

  @override
  String get netTierExcellent => 'Excelente';

  @override
  String get netTierGood => 'Buena';

  @override
  String get netTierPoor => 'Débil';

  @override
  String get netTierOffline => 'Sin conexión';

  @override
  String netTierCapacity(int max) {
    return 'Hasta $max invitados';
  }

  @override
  String get netExcellentBody =>
      'Estás en una red Wi-Fi. Los teléfonos en la misma red se unen por ella. Algunas Wi-Fi de invitados lo bloquean.';

  @override
  String get netGoodBody =>
      'Wi-Fi activada, sin red. Los primeros teléfonos tienen un enlace directo rápido, el resto uno más lento. Solo Android, cerca.';

  @override
  String get netPoorBody =>
      'Wi-Fi activada, sin red. Los teléfonos hablan con el tuyo directamente, pero despacio. Solo unos pocos Android, cerca.';

  @override
  String get netOfflineBody2 =>
      'Sin Wi-Fi ni enlace directo: la mayoría de teléfonos no llegan al tuyo. El show sigue en este teléfono.';

  @override
  String get netImproveTitle => 'Cómo mejorarla';

  @override
  String get netTipsExcellent =>
      'Pide a los invitados que usen la misma Wi-Fi.\nQuedaos cerca del router.';

  @override
  String get netTipsLink =>
      'Únete a una Wi-Fi con tus invitados; funciona sin internet. Así será Excelente.\nMantén los teléfonos cerca del tuyo.\nPermite “Dispositivos cercanos” a Crowd.';

  @override
  String get netTipsOffline =>
      'Activa la Wi-Fi; no hace falta unirte a una red.\nO únete a una Wi-Fi con tus invitados.';

  @override
  String get netHeadChecking => 'Comprobando conexión…';

  @override
  String get netHeadExcellent => 'Conexión excelente';

  @override
  String get netHeadGood => 'Conexión buena';

  @override
  String get netHeadPoor => 'Conexión débil';

  @override
  String get netHeadOffline => 'Sin conexión';

  @override
  String get onboardingSoundTitle => '¿Ajustamos\nel sonido?';

  @override
  String get onboardingSoundTagline =>
      'Tu móvil reproduce unos clics y mide su retraso para que las luces caigan en el ritmo. Unos segundos, en silencio.';
}

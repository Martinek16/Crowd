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
  String get actionCopy => 'Copiar';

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
  String get startupUpdateTitle => 'Actualización necesaria';

  @override
  String get startupUpdateBody =>
      'Actualiza Crowd a la última versión para continuar.';

  @override
  String get startupUpdateAction => 'Ya actualicé, continuar';

  @override
  String get introMicNote =>
      'Crowd usa el micro solo para oír el ritmo. El sonido nunca se graba ni se envía.';

  @override
  String get introFlashNotice =>
      'Luces brillantes e intermitentes — precaución si eres sensible a la luz.';

  @override
  String get privacyResetTitle => '¿Restablecer el aprendizaje de audio?';

  @override
  String get privacyResetDone =>
      'Aprendizaje de audio restablecido a los valores predeterminados.';

  @override
  String get audioLearningTitle => 'Ajustado a este teléfono';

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
  String get latencyCalTitle => 'Retraso del altavoz';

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
  String get groupLetOthersJoinSub => 'Otros móviles pueden unirse a este show';

  @override
  String groupPhonesJoined(int count) {
    return '$count unidos';
  }

  @override
  String get groupOnlyYourPhone => 'Solo tu teléfono';

  @override
  String get paletteCustom => 'Personalizada';

  @override
  String get settingsEditShow => 'Editar show';

  @override
  String get settingsShowIcon => 'Icono';

  @override
  String get settingsShowIconHint => 'Toca el icono para elegir otro';

  @override
  String get groupVisibleNearbyLabel => 'Visible para personas cercanas';

  @override
  String get groupVisibleNearbySub => 'Cualquiera cerca puede unirse';

  @override
  String get groupQrOnlySub => 'Solo mediante código QR';

  @override
  String get groupStatusStarting => 'Iniciando…';

  @override
  String get groupStatusLiveWifi => 'En directo · En Wi-Fi';

  @override
  String groupStatusLiveWifiNamed(String ssid) {
    return 'En directo · En Wi-Fi: $ssid';
  }

  @override
  String get groupStatusLiveDirect => 'En directo · Wi-Fi directo';

  @override
  String get groupStatusLiveNoNetwork => 'En directo · Sin red';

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
  String get settingsLightness => 'Luminosidad';

  @override
  String get settingsAutoContrast => 'Contraste auto';

  @override
  String get settingsCvdWarning => 'Bajo contraste para daltonismo';

  @override
  String get settingsCvdFix => 'Ajustar';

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
  String get visHoldToExit => 'Mantén para salir';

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
  String get visHostOffline => 'Se desconectó o salió del alcance.';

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
  String get audioFactLock => 'Luces al ritmo';

  @override
  String get audioLockGood => 'Genial';

  @override
  String get audioLockFair => 'Bien';

  @override
  String get audioLockWeak => 'Inestable';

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
  String get audioLockNone => 'Aún sin show';

  @override
  String get audioLockHintNone => 'Muestra cómo fue tu último show.';

  @override
  String get audioLockHintWeak => 'Acércate al altavoz o sube el volumen.';

  @override
  String get audioTimingDone => 'Corregido';

  @override
  String get audioTimingHintNone =>
      'Toca Medir si sientes que las luces van tarde.';

  @override
  String get audioTimingHintDone =>
      'Las luces se adelantan para caer en el pulso.';

  @override
  String get audioLearningHint =>
      'Crowd se ajusta un poco después de cada show.';

  @override
  String get audioDetailCorrection => 'Corrección de retraso';

  @override
  String get audioDetailScore => 'Puntuación de ritmo, último show';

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
  String get settingsBetaNote =>
      'Nunca se graba sonido. Los datos se guardan con un ID aleatorio, no con tu nombre. Puedes desactivarlo cuando quieras.';

  @override
  String get settingsSectionShow => 'Show de luces';

  @override
  String get settingsSectionGeneral => 'General';

  @override
  String get settingsDeleteBody =>
      'Elimina de forma permanente los registros anónimos de sesión y fallos vinculados a este teléfono y desactiva el envío.';

  @override
  String get settingsDeleteConfirmCta => 'Eliminar para siempre';

  @override
  String get settingsDeleteSuccess => 'Se han eliminado tus datos.';

  @override
  String get settingsDeleteFailed =>
      'No se pudieron eliminar ahora. Revisa tu conexión e inténtalo de nuevo.';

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
      'Crowd se ajusta solo a tu teléfono. Aquí ves qué tan bien siguieron las luces a la música y puedes corregirlo si van con retraso.';

  @override
  String get audioStatusNone => 'Aún no';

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
    return 'Tras $count shows';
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
  String get groupInvertLabel => 'Mitad al revés';

  @override
  String get groupInvertOffSub => 'Todos los móviles brillan igual';

  @override
  String get groupInvertOnSub =>
      'La mitad de los móviles brilla en el otro color';

  @override
  String get groupGuestEffectsOffSub => 'Los invitados muestran tu efecto';

  @override
  String get showBrightnessMusicSub => 'Más brillo cuando la música sube';

  @override
  String get showBrightnessSteadySub => 'Un brillo constante';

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
      'Los teléfonos en la misma red que este encuentran el show solos. Algunas redes de invitados lo bloquean.';

  @override
  String get netGoodBody =>
      'No hace falta red: los teléfonos hablan directamente con este. Los primeros van más rápido. Solo teléfonos Android cercanos.';

  @override
  String get netPoorBody =>
      'No hace falta red: los teléfonos hablan directamente con este, pero despacio. Solo unos pocos teléfonos Android cercanos.';

  @override
  String get netOfflineBody2 =>
      'Los demás teléfonos aún no encuentran este. El show sigue en este teléfono.';

  @override
  String get netImproveTitle => 'Cómo mejorarla';

  @override
  String get netTipsExcellent => 'Los invitados usan la misma red que tú.';

  @override
  String get netTipsLink =>
      'Para más invitados, pon todos los teléfonos en una red: en casa, en el local o el punto de acceso de un teléfono.\nMantén los teléfonos cerca del tuyo.\nPermite “Dispositivos cercanos” a Crowd.';

  @override
  String get netTipsOffline =>
      'Pon todos los teléfonos en una red: en casa, en el local o el punto de acceso de un teléfono.';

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
  String get eventErrNanWifiOff =>
      'Activa el Wi-Fi para la sincronización directa (no hace falta router).';

  @override
  String get eventErrHotspotUnavailable =>
      'No se puede crear un punto de acceso para invitados sin Wi-Fi. Activa el Wi-Fi (no hace falta router) e inténtalo de nuevo.';

  @override
  String get enterCodeTitle => 'Introducir código';

  @override
  String get enterCodeHint => 'Código de 6 caracteres';

  @override
  String get enterCodeInvalid =>
      'Introduce un código válido de 6 caracteres (A–Z, 2–9).';

  @override
  String get enterCodeJoinCta => 'Unirse';

  @override
  String get startupUpdateOpenStore => 'Actualizar ahora';

  @override
  String get permissionCameraTitle => 'Acceso a la cámara necesario';

  @override
  String get permissionCameraBody =>
      'Crowd necesita acceso a la cámara para escanear códigos QR de eventos. Actívalo en Ajustes.';

  @override
  String get permissionNearbyTitle => 'Dispositivos cercanos necesarios';

  @override
  String get permissionNearbyBody =>
      'Crowd usa dispositivos cercanos y Bluetooth para encontrar y sincronizar móviles a tu alrededor. Actívalo en Ajustes.';

  @override
  String get actionOpenSettings => 'Abrir ajustes';

  @override
  String get settingsFlashDisabled => 'La linterna está desactivada en Ajustes';

  @override
  String get settingsFlashEnable => 'Activar';

  @override
  String get settingsFlashNoHardware => 'Este dispositivo no tiene linterna';

  @override
  String get errorSurfaceTitle => 'Algo se ha detenido';

  @override
  String get errorSurfaceBody =>
      'Vuelve atrás o vuelve a abrir Crowd para continuar.';

  @override
  String get settingsBrightnessLabel => 'Brillo';

  @override
  String get inviteCodePrefix => 'Código';

  @override
  String get connFixRadioTitle => 'Deja que otros teléfonos te encuentren';

  @override
  String get connFixRadioBody =>
      'Toca Activar y enciende el interruptor en la ventana que se abre. No hace falta elegir nada más.';

  @override
  String get connFixRadioAction => 'Activar';

  @override
  String get actionNotNow => 'Ahora no';

  @override
  String get connFixSameTitle => 'Los teléfonos aún no se ven';

  @override
  String get connFixSameBody =>
      'Pon todos los teléfonos en la misma red: en casa, en el local, o activa el punto de acceso en un teléfono y conecta los demás a él.';

  @override
  String get connFixSameBodyIos =>
      'Un iPhone solo encuentra otros teléfonos a través de una red compartida. Abre Ajustes en cada teléfono y elige la misma: en casa, en el local o el punto de acceso de un teléfono.';

  @override
  String get dndPromptTitle => 'Sin interrupciones durante el show';

  @override
  String get dndPromptBody =>
      'Crowd puede silenciar llamadas y notificaciones mientras suenan las luces y volver a activarlas después. Toca Permitir y activa Crowd en la lista.';

  @override
  String get dndPromptBodyIos =>
      'Para que nada salte sobre las luces, antes del show desliza hacia abajo desde la esquina superior derecha y toca la luna (No molestar).';

  @override
  String get dndPromptAllow => 'Permitir';

  @override
  String get homeNearbyNoPhones => 'No se ven otros teléfonos';

  @override
  String get homeNearbyHowTo => 'Toca para ver qué hacer';

  @override
  String get betaConfirmEnableBody =>
      'Tu teléfono nos enviará información anónima cuando algo falle y qué funciones usas, para que podamos corregir problemas y hacer que las luces sigan mejor la música. Nunca escuchamos tu audio ni sabemos quién eres.';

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
  String get homeEventName => 'Nombre del evento';

  @override
  String get homeEventYours => 'Tu evento aquí';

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

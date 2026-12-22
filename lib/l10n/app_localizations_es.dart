// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get homeStartTitle => 'Empezar el show';

  @override
  String get homeStartSubtitle => 'Convierte la música en color';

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
  String get actionStartShow => 'Iniciar espectáculo de luces';

  @override
  String get actionReconnect => 'Reconectar';

  @override
  String get actionConnect => 'Conectar';

  @override
  String get actionGoBack => 'Volver';

  @override
  String get actionDismiss => 'Cerrar';

  @override
  String get micAccessNeeded => 'Se necesita acceso al micrófono';

  @override
  String get micAllow => 'Permitir micrófono';

  @override
  String get startupUpdateTitle => 'Actualización necesaria';

  @override
  String get startupUpdateBody =>
      'Actualiza Crowd a la última versión para continuar.';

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
  String get settingsSetup => 'Tu show';

  @override
  String get settingsColorPalette => 'Paleta de colores';

  @override
  String get settingsFlashNote => 'Usa la linterna, sin colores';

  @override
  String get settingsEffectStyle => 'Estilo de efecto';

  @override
  String get settingsOnline => 'En directo';

  @override
  String get settingsInviteGuests => 'Invitar a invitados';

  @override
  String get settingsGroupMode => 'Invitados';

  @override
  String groupPhonesJoined(int count) {
    return '$count unidos';
  }

  @override
  String get paletteCustom => 'Personalizada';

  @override
  String get settingsEditShow => 'Editar show';

  @override
  String get settingsShowIcon => 'Icono';

  @override
  String get settingsShowIconHint => 'Toca el icono para elegir otro';

  @override
  String get settingsCustomColors => 'Paleta personalizada';

  @override
  String get settingsColor1 => 'Color 1';

  @override
  String get settingsColor2 => 'Color 2';

  @override
  String get settingsSwapColors => 'Intercambiar colores';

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
  String get netConnectingBest => 'Conectando a la mejor red…';

  @override
  String get groupPrivateDescOn => 'Unirse solo mediante código QR';

  @override
  String get groupEventName => 'Nombre del show';

  @override
  String get groupInvite => 'Invitar';

  @override
  String groupModeJoiningSsid(String ssid) {
    return 'Uniéndose a \"$ssid\": toca Unirse en el aviso del sistema';
  }

  @override
  String get qrScanTitle => 'Escanear código QR';

  @override
  String get qrScanHint => 'Apunta a un código QR de grupo';

  @override
  String get invalidQrTitle => 'Código QR no válido';

  @override
  String get invalidQrBody =>
      'Este código no pertenece a un evento de Crowd.\nEscanea el código QR proporcionado en el evento.';

  @override
  String get eventNoNetworkBody =>
      'Sin red: conéctate a la misma Wi-Fi que el anfitrión o mantén los teléfonos cerca para el modo sin conexión';

  @override
  String get eventErrNotFound => 'Grupo no encontrado: escanea el QR de nuevo';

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
  String get visSessionAutoClose =>
      'La sesión se cerrará automáticamente en 5 minutos (límite de 4 h).';

  @override
  String get visHostNotFound => 'Anfitrión no encontrado';

  @override
  String get visHostDisconnected => 'Anfitrión desconectado';

  @override
  String get visTapToExit => 'Toca 3× para salir';

  @override
  String get visLightTooWarm => 'Teléfono muy caliente. La luz volverá sola.';

  @override
  String get visTapForStatus => 'Toca 2×: estado y salida';

  @override
  String get visHoldToExit => 'Mantén para salir';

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
  String get betaPointData => 'El uso mejora la detección del ritmo';

  @override
  String get betaPointPrivate => 'Nunca tu audio, nombre o ubicación';

  @override
  String get introHostTitle => 'Eres el anfitrión';

  @override
  String get introGuestTitle => 'Ya estás dentro';

  @override
  String get introTapExit =>
      'Toca la pantalla 2 veces para ver el estado y salir';

  @override
  String get introTapToStart => 'Toca en cualquier lugar para empezar';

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
  String get feedbackHint => 'Describe el problema o tu idea…';

  @override
  String get feedbackContactHint => 'Correo (opcional)';

  @override
  String get homeHeadline => 'Un latido.\nTodas las luces.';

  @override
  String get homeNearbyFind => 'Buscar shows cerca';

  @override
  String get homeNearbyFindMeta => 'Toca para buscar';

  @override
  String get homeNearbyNone => 'No hay shows cerca';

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
  String get homeTileSettings => 'Ajustes';

  @override
  String get homeTileFollow => 'Síguenos';

  @override
  String get settingsDeleteData => 'Eliminar mis datos';

  @override
  String get settingsBetaTitle => 'Ayuda a mejorar Crowd';

  @override
  String get settingsBetaBody =>
      'Los datos anónimos de tus shows nos ayudan a mejorar Crowd.';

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
  String get feedbackErrorNetwork =>
      'No se pudo enviar — revisa la conexión e inténtalo otra vez.';

  @override
  String get feedbackErrorDetail => 'Añade un poco más de detalle.';

  @override
  String get betaPointFix => 'Informes de fallos: arreglos más rápidos';

  @override
  String get betaPointOff => 'Desactívalo cuando quieras';

  @override
  String get reportIntro => '¿Un fallo o una idea? Cuéntanoslo.';

  @override
  String get reportSentBody => 'Tus comentarios van en camino. ¡Gracias!';

  @override
  String get reportSentTitle => 'Enviado';

  @override
  String get reportDone => 'Listo';

  @override
  String get audioIntro =>
      'Qué tan bien siguen las luces la música en este teléfono.';

  @override
  String get audioPageTitle => 'Audio del teléfono';

  @override
  String get audioResetTitle => '¿Restablecer los datos de audio?';

  @override
  String get audioResetConfirm => 'Restablecer';

  @override
  String get audioShowsTitle => 'Shows hasta ahora';

  @override
  String get audioShowsHint => 'Crowd se ajusta un poco tras cada show.';

  @override
  String get audioResetBody =>
      'Borra lo que aprendió este teléfono. Los datos ya enviados se quedan; bórralos en Ajustes.';

  @override
  String get audioMeasureTitle => 'Medir el retraso del altavoz';

  @override
  String get audioMeasureBody =>
      'Reproduce unos clics y mide el retraso del altavoz. Necesita una sala tranquila, sin auriculares ni música.';

  @override
  String get audioMeasureStart => 'Empezar';

  @override
  String get audioAdvPhone => 'Teléfono';

  @override
  String get audioAdvModel => 'Modelo';

  @override
  String get audioAdvMic => 'Micrófono';

  @override
  String get audioAdvScreen => 'Pantalla';

  @override
  String get audioAdvClass => 'Rendimiento';

  @override
  String get audioStatusNone => 'Aún no';

  @override
  String get audioTimingNone => 'Sin medir';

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
    return 'Tras $count shows';
  }

  @override
  String audioTimingMs(int ms) {
    return '$ms ms';
  }

  @override
  String get groupPublicLabel => 'Show grupal';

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
  String netExplainExcellent(int max) {
    return 'La conexión es excelente: los móviles de la misma red se encuentran solos, así que pueden unirse hasta $max invitados.';
  }

  @override
  String get netDoExcellent =>
      'Todos en la misma red y lo más cerca posible del router. Cuanto más cerca estén los móviles, más estable.';

  @override
  String netExplainGood(int max) {
    return 'La conexión es buena: los móviles Android cercanos se enlazan directamente, sin red. Un móvil solo sostiene un número limitado de enlaces directos, así que pueden unirse hasta $max invitados.';
  }

  @override
  String netExplainPoor(int max) {
    return 'La conexión es débil: los móviles Android cercanos se enlazan directamente, pero despacio, y cada móvil extra la ralentiza más. Por eso pueden unirse hasta $max invitados.';
  }

  @override
  String get netDoLink =>
      'Para más invitados, pon todos los móviles en la misma red. Mantén los móviles lo más cerca posible.';

  @override
  String get netExplainOfflineIos =>
      'Este iPhone no encuentra otros móviles ahora, así que nadie puede unirse. El show en este móvil sigue funcionando.';

  @override
  String get netDoOfflineIos =>
      'Pon todos los móviles en la misma red: en casa, en el local o en el punto de acceso de un móvil.';

  @override
  String get netExplainOfflineAndroid =>
      'Este móvil no encuentra otros móviles ahora, así que nadie puede unirse. El show en este móvil sigue funcionando.';

  @override
  String get netDoOfflineAndroid =>
      'Si ves el botón Activar, púlsalo y mueve el interruptor; no hace falta conectarse a nada. Si no, pon todos los móviles en la misma red.';

  @override
  String get netImproveTitle => 'Cómo mejorarla';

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
  String get settingsFlashComfort =>
      'Modo confort está activado, así que Flash funciona como Basic.';

  @override
  String get settingsFlashNoHardware => 'Este dispositivo no tiene linterna';

  @override
  String get errorSurfaceTitle => 'Algo se ha detenido';

  @override
  String get errorSurfaceBody =>
      'Vuelve atrás o vuelve a abrir Crowd para continuar.';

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
  String get dndPromptAllow => 'Permitir';

  @override
  String get homeNearbyNoPhones => 'No se ven otros teléfonos';

  @override
  String get homeNearbyHowTo => 'Toca para ver qué hacer';

  @override
  String get betaConfirmEnableBody =>
      'Tu teléfono nos enviará información anónima cuando algo falle y qué funciones usas, para que podamos corregir problemas y hacer que las luces sigan mejor la música. Nunca escuchamos tu audio ni sabemos quién eres.';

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
      'Activa **No molestar** o el **modo avión** para que las notificaciones no interrumpan el show.';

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
    return 'Fiesta $code';
  }

  @override
  String get settingsSafety => 'Modo confort';

  @override
  String get settingsTorch => 'Permitir linterna';

  @override
  String get settingsBetaPoint1 => 'Mejor detección del ritmo';

  @override
  String get settingsBetaPoint2 => 'Luces más fluidas en cada teléfono';

  @override
  String get settingsBetaPoint3 => 'Menos fallos';

  @override
  String get settingsBetaNever =>
      '* Nunca se envía: sonido, datos personales ni ubicación.';

  @override
  String get safetyIntro => 'Adapta el show a cómo te sientes.';

  @override
  String get carefulTitle => 'Activar modo confort';

  @override
  String get carefulBody =>
      'Sin Flash ni linterna, cambios de color más suaves.';

  @override
  String get safetyNotSafe =>
      'La luz intermitente puede provocar convulsiones en algunas personas, incluso en este modo.';

  @override
  String get safetyUnwell =>
      'Si has tenido alguna, consulta antes a un médico. Si te mareas o te sientes mal, para y aparta la vista.';

  @override
  String get homeNearbyWaiting => 'Esperando un show';

  @override
  String get homeNearbyWaitingMeta => 'Aparece aquí automáticamente';

  @override
  String get demoShowNoConnect =>
      'Este es un show de demostración, no hay nada a lo que conectarse.';

  @override
  String get homeNearbyTitle => 'Unirse a un show';

  @override
  String get homeNearbyNoneYet => 'Aún no hay ninguno cerca';

  @override
  String homeNearbyManyShort(int count) {
    return '$count cerca';
  }

  @override
  String get comfortLightTitle => 'Luz más suave';

  @override
  String get comfortLightBody => 'La pantalla es más tenue y cálida';

  @override
  String get comfortMotionTitle => 'Sin patrones en movimiento';

  @override
  String get comfortMotionBody => 'Color tranquilo en vez de anillos y olas';

  @override
  String get comfortColoursTitle => 'Colores más claros';

  @override
  String get comfortColoursBody => 'Colores que se distinguen bien';
}

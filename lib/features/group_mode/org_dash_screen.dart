import '../../core/dsp_params.dart';
import 'dart:async';
import 'dart:convert' as dart_convert;
import 'dart:io';
import 'dart:math' show sin, cos, pi;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import '../../core/permissions_service.dart';
import '../../app/di.dart';
import '../../audio/audio_analyzer.dart';
import '../../audio/audio_reactive_controller.dart';
import '../org_event/org_event.dart';
import '../org_event/org_event_repository.dart';
import '../../common/app_colors.dart';
import '../../l10n/app_localizations.dart';
import '../../common/models.dart';
import '../../common/responsive.dart';
import '../../core/analytics.dart';
import '../../core/app_info.dart';
import '../../core/beta_telemetry_service.dart';
import '../../core/binary_protocol.dart';
import '../../core/org_session_logger.dart';
import '../../core/supabase_service.dart';
import '../../platform/channels/wifi_aware_channel.dart';
import 'group_repository.dart' show PendingApproval;
import 'group_session.dart';
import 'group_state.dart';
import 'org_dash_preset.dart';
import 'org_env_test.dart';
import 'org_interaction.dart';

class OrgDashScreen extends ConsumerStatefulWidget {
  final OrgEvent orgEvent;
  const OrgDashScreen({super.key, required this.orgEvent});

  @override
  ConsumerState<OrgDashScreen> createState() => _OrgDashScreenState();
}

class _OrgDashScreenState extends ConsumerState<OrgDashScreen> {

  // ── Hosting ────────────────────────────────────────────────────────────────
  bool _isHosting       = false;
  bool _permissionError = false;
  String _supabaseSessionId = '';
  DateTime? _hostingStartedAt;

  // ── Org-event session tracking ─────────────────────────────────────────────
  String? _orgSessionId;
  int _peakMembers = 0;
  final _sessionLogger = OrgSessionLogger();

  // ── Audio ──────────────────────────────────────────────────────────────────
  late final AudioReactiveController _audioController;
  StreamSubscription<AnalyzedAudio>? _audioSub;
  AnalyzedAudio? _lastAudio;
  int _seq        = 0;
  int _lastSyncMs = 0;
  static const _syncIntervalMs = 50; // 20 Hz

  // Sync payload buffer — v2 layout (75 bytes). See visualizer_screen.dart for
  // the byte map; v1 clients still read the first 61 bytes unchanged.
  static const _syncVersion = 0x02;
  static const _syncPayloadSize = 75;
  final _syncPayloadBuf   = Uint8List(_syncPayloadSize);
  final _syncPayloadExtFloat = Float32List(2);
  final _syncPayloadFloat = Float32List(4);

  // ── Settings ───────────────────────────────────────────────────────────────
  EffectStyle  _effect  = EffectStyle.pulse;
  ColorPalette _palette = ColorPalette.nature;
  // access
  bool _isLocked          = false;
  late final TextEditingController _lockPinController;
  int  _maxGuests         = 100;
  bool _allowLateJoin     = true;
  bool _allowCodeJoin     = true;
  bool _requireApproval   = false;
  // audience
  bool   _allowGuestEffects = false;
  bool   _flashWarning      = true;
  // beat / controls
  bool   _manualBeatMode   = false;
  bool   _showLiveStats    = false;
  // flow (phase behaviour)
  int         _startMode       = 0;    // 0=Manual, 1=Scheduled
  TimeOfDay?  _scheduledTime;
  bool        _autoStartArmed  = false;
  final int   _holdingEffect   = 1;    // always branded
  String?     _holdScreenImage;         // path; null = not yet chosen
  String?     _startScreenImage;
  String?     _endScreenImage;
  // show
  // access
  bool   _isPublic         = true;
  // status
  EnvCheckResult? _envResult;
  Timer? _uiTimer;

  // ── Event ──────────────────────────────────────────────────────────────────
  late String _name;
  late String _code;
  late String _icon;
  String? _eventImagePath;
  late final TextEditingController _eventNameController;
  late final TextEditingController _eventDescController;
  String _eventDescription = '';

  // ── Access extras ──────────────────────────────────────────────────────────
  bool _capacityWarning    = true;
  int  _capacityWarningPct = 80;
  int  _rejoinLimit        = 0;   // 0 = unlimited (legacy, not shown)
  bool _allowRejoin        = true;
  bool _autoKickIdle       = false;
  int  _autoKickMinutes    = 10;
  bool _allowGuestNickname = true;

  // ── Audience extras ────────────────────────────────────────────────────────
  late final TextEditingController _welcomeMsgController;
  bool _showGuestCount     = true;
  bool _guestTorchSync     = false;
  bool _allowReactions     = true;
  bool _vibrationOnBeat    = false;

  // ── Controls extras ────────────────────────────────────────────────────────
  double _beatSensitivity  = 0.5;
  bool   _bpmLock          = false;
  int    _bpmLockValue     = 128;
  bool   _effectAutoCycle  = false;
  int    _autoCycleBeats   = 16;
  int    _autoCycleBeatCount = 0;
  bool   _isBlackedOut     = false;
  bool   _strobeMode       = false;
  int    _strobeHz         = 4;
  Timer? _strobeTimer;

  // ── Flow extras ────────────────────────────────────────────────────────────
  bool _autoEndEnabled     = false;
  int  _autoEndHours       = 2;
  bool _countdownToGuests  = true;
  int  _fadeInSecs         = 2;
  int  _fadeOutSecs        = 2;
  bool _showTimerToGuests  = false;


  // ── Phase & UI ─────────────────────────────────────────────────────────────
  EventPhase _phase          = EventPhase.idle;
  bool       _showStartScreen = false; // shown briefly when show starts
  bool       _showEndScreen  = false; // guests see ending screen (hold + end overlay)
  bool       _showSettings   = false; // settings page open
  String?    _activeGroup;            // which category is open (null = list)

  // ── Approval queue ─────────────────────────────────────────────────────────
  List<PendingApproval> _pendingApprovals = [];
  StreamSubscription<List<PendingApproval>>? _approvalSubscription;

  // ── Presets ────────────────────────────────────────────────────────────────
  List<OrgPreset> _presets = [];

  // ── Audience interactions ──────────────────────────────────────────────────
  List<AudienceInteraction>   _savedInteractions = [];
  StreamSubscription<BinaryPacket>? _interactionSub;
  /// Active poll: id → option-index → vote count
  String?           _activePollId;
  Map<int, int>     _pollVotes = {};
  int               _activePollOptionCount = 0;
  final Set<String> _pollVoters = {};

  // The Setup grid's set and order (setup_screen `_paletteOrder`).
  static const _paletteOrder = [
    ColorPalette.nature,
    ColorPalette.opulence,
    ColorPalette.prestige,
    ColorPalette.tenderness,
    ColorPalette.coral,
    ColorPalette.lagoon,
    ColorPalette.monochrome,
    ColorPalette.custom,
  ];

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _name = widget.orgEvent.name;
    _code = widget.orgEvent.code;
    _icon = widget.orgEvent.icon;
    _eventNameController = TextEditingController(text: _name);
    _lockPinController    = TextEditingController(text: '');
    _eventDescController  = TextEditingController(text: '');
    _welcomeMsgController = TextEditingController(text: '');
    _audioController = ref.read(audioControllerProvider);

    _loadPresets();
    _loadInteractions();
    _loadSettings();
    _loadScreenPaths();
  }

  // ── Scheduled countdown ────────────────────────────────────────────────────

  /// Unix ms of the scheduled start; null when not scheduled or time passed.
  int? get _scheduledStartMs {
    if (_startMode != 1 || _scheduledTime == null) return null;
    final now    = DateTime.now();
    var   target = DateTime(now.year, now.month, now.day,
        _scheduledTime!.hour, _scheduledTime!.minute);
    if (target.isBefore(now)) target = target.add(const Duration(days: 1));
    return target.millisecondsSinceEpoch;
  }

  Duration? get _scheduledCountdown {
    if (_startMode != 1 || _scheduledTime == null) return null;
    final now    = DateTime.now();
    var   target = DateTime(now.year, now.month, now.day,
        _scheduledTime!.hour, _scheduledTime!.minute);
    if (target.isBefore(now)) target = target.add(const Duration(days: 1));
    return target.difference(now);
  }

  /// The screen's single 1 Hz tick: refreshes the clock-driven chrome
  /// (countdown, duration) and fires the scheduled auto-start.
  ///
  /// One timer, not two. The countdown and the hosting clock both wanted a
  /// 1 Hz `setState(() {})` of the same tree and used to run their own timers,
  /// which rebuilt it twice a second for one second's worth of change. Starting
  /// is idempotent, so both callers may ask for it.
  void _startUiTimer() {
    if (_uiTimer != null) return;
    _uiTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final cd = _scheduledCountdown;
      if (cd != null && cd.inSeconds <= 0 && _autoStartArmed &&
          _phase == EventPhase.idle) {
        _autoStartArmed = false;
        _startEvent(); // keeps ticking for the hosting clock; it setStates itself
        return;
      }
      setState(() {});
    });
  }

  void _stopUiTimer() {
    _uiTimer?.cancel();
    _uiTimer = null;
  }

  void _startCountdownTimer() {
    _autoStartArmed = true;
    _startUiTimer();
  }

  void _cancelCountdownTimer() {
    _autoStartArmed = false;
    // Hosting owns the same timer for its duration readout — only the idle
    // countdown's own tick goes away here.
    if (!_isHosting) _stopUiTimer();
  }

  @override
  void dispose() {
    _approvalSubscription?.cancel();
    _interactionSub?.cancel();
    _uiTimer?.cancel();
    _strobeTimer?.cancel();
    _audioSub?.cancel();
    _eventNameController.dispose();
    _eventDescController.dispose();
    _welcomeMsgController.dispose();
    _lockPinController.dispose();
    if (_isHosting) {
      if (_phase == EventPhase.live) _audioController.stop();
      ref.read(groupControllerProvider.notifier).stop();
      final durationS = _hostingStartedAt != null
          ? DateTime.now().difference(_hostingStartedAt!).inSeconds
          : 0;
      unawaited(SupabaseService.updateAppSession(
        sessionId:   _supabaseSessionId,
        durationS:   durationS,
        peakMembers: _peakMembers,
      ));
      unawaited(BetaTelemetryService.stopSession());
      Analytics.endSession();
      // Save session log on unexpected dispose
      final sessionId = _orgSessionId;
      if (sessionId != null && _sessionLogger.isStarted) {
        final payload = _sessionLogger.finish(peakMembersOverride: _peakMembers);
        unawaited(OrgEventRepository.endSession(
          sessionId,
          peakMembers: payload.peakMembers,
          totalJoins:  payload.totalJoins,
        ));
        unawaited(OrgEventRepository.saveSessionLog(
          eventId:     widget.orgEvent.id,
          sessionId:   sessionId,
          peakMembers: payload.peakMembers,
          totalJoins:  payload.totalJoins,
          durationS:   payload.durationS,
          logData:     payload.logData,
        ));
      }
    }
    super.dispose();
  }

  // ── Hosting lifecycle ──────────────────────────────────────────────────────
  //
  //  idle ──[Start Event]──► warmup ──[Start Show]──► live
  //                              ◄──[Stop Event]──         ◄──[Stop Show]──
  //                                                   live ──[Stop Event]──► idle

  /// Phase 1: open the lobby — guests can discover & join, viz NOT running yet.
  Future<void> _startEvent() async {
    final pin = _lockPinController.text.trim();
    final session = GroupSession(
      roomId:            'room_$_code',
      role:              VisualizerRole.host,
      eventCode:         _code,
      eventName:         _name,
      isPublic:          _isPublic,
      isLocked:          _isLocked,
      lockPin:           _isLocked && pin.isNotEmpty ? pin : null,
      maxGuests:         _maxGuests,
      allowGuestEffects: _allowGuestEffects,
      allowLateJoin:     _allowLateJoin,
      allowCodeJoin:     _allowCodeJoin,
      requireApproval:   _requireApproval,
      flashWarning:      _flashWarning,
      holdingEffect:     _holdingEffect,
      scheduledStartMs:  _scheduledStartMs,
      liveOnStart:       false,
    );
    await ref.read(groupControllerProvider.notifier).startHosting(session);

    // Listen for guests waiting for manual approval
    await _approvalSubscription?.cancel();
    _approvalSubscription =
        ref.read(groupRepositoryProvider).approvalRequests.listen((list) {
      if (mounted) setState(() => _pendingApprovals = list);
    });

    _supabaseSessionId = Analytics.startSession();
    _hostingStartedAt  = DateTime.now();
    Analytics.orgEventHostingStarted(eventName: widget.orgEvent.name);
    final optIn = ref.read(analyticsOptInProvider);
    BetaTelemetryService.startSession(_supabaseSessionId, optIn: optIn, role: 'org_host');
    final vizColors = resolveColors(ref.read(appStateProvider).settings);
    unawaited(SupabaseService.insertAppSession(
      sessionId:     _supabaseSessionId,
      role:          'org_host',
      effect:        _effect.name,
      paletteColors: vizColors.map(colorToHex).join(','),
      appVersion:    AppInfo.version,
      eventCode:     _code,
    ));

    // ── Org-event session record + logger ─────────────────────────────────
    _peakMembers = 0;
    _sessionLogger.start(settingsSnapshot: {
      'effect':  _effect.name,
      'palette': _palette.name,
      'locked':  _isLocked,
      'max_guests': _maxGuests,
      'start_mode': _startMode,
    });
    _orgSessionId = await OrgEventRepository.startSession(widget.orgEvent.id);

    _startUiTimer();
    setState(() {
      _isHosting = true;
      _phase     = EventPhase.warmup;
    });
  }

  /// Phase 2: start the light-show visualization (requires mic permission).
  Future<void> _startVisualization() async {
    final granted = await PermissionsService.ensureMic(context: context);
    if (!granted) {
      setState(() => _permissionError = true);
      return;
    }
    setState(() => _permissionError = false);

    // No row for this version (or offline) is not a reason to skip the fan-out:
    // an empty map makes every module apply its Dart default explicitly, which
    // is deterministic, whereas skipping the call leaves whatever the previous
    // session left behind.
    final dsp = await SupabaseService.fetchDspVersionConfig(AppInfo.version) ??
        const <String, dynamic>{};
    _audioController.analyzer.applyRemoteConfig(dsp);
    ref.read(groupRepositoryProvider).configureBasic(dsp);
    await _audioController.start();
    await _audioController.pushNativeConfig(DspParams.nativeConfigMap());
    _audioSub = _audioController.analyzedStream.listen(
      _onAnalyzedData, onError: (_) {}, cancelOnError: false,
    );

    setState(() { _phase = EventPhase.live; _showStartScreen = true; });
    _sessionLogger.logPhaseChange('live');
    final repo = ref.read(groupRepositoryProvider);
    repo.setShowStarted(true);
    repo.sendShowPhase(1, _holdingEffect);
    _sendSettingsSync();
    // Restart strobe timer if it was enabled (e.g. restored from saved settings)
    if (_strobeMode) _startStrobeTimer();
  }

  /// Pause the visualization — event stays live, guests remain connected.
  void _stopVisualization() {
    _stopStrobeTimer();
    _audioSub?.cancel();
    _audioSub = null;
    _audioController.stop();
    final repo = ref.read(groupRepositoryProvider);
    repo.setShowStarted(false);
    repo.sendShowPhase(0, _holdingEffect);
    _sessionLogger.logPhaseChange('warmup');
    setState(() {
      _phase            = EventPhase.warmup;
      _showStartScreen  = false;
      _lastAudio        = null;
    });
  }

  /// Stop the entire event — disconnects all guests.
  void _stopEvent() {
    ref.read(groupRepositoryProvider).sendShowPhase(2, _holdingEffect);
    if (_phase == EventPhase.live) {
      _audioSub?.cancel();
      _audioSub = null;
      _audioController.stop();
    }
    _stopStrobeTimer();
    _stopUiTimer();

    final guests = (ref.read(groupControllerProvider).memberCount - 1)
        .clamp(0, 9999);
    ref.read(groupControllerProvider.notifier).stop();

    final durationS = _hostingStartedAt != null
        ? DateTime.now().difference(_hostingStartedAt!).inSeconds
        : 0;
    unawaited(SupabaseService.updateAppSession(
      sessionId:   _supabaseSessionId,
      durationS:   durationS,
      peakMembers: guests,
    ));
    unawaited(BetaTelemetryService.stopSession());
    Analytics.endSession();

    // ── Org-event session finalisation ────────────────────────────────────
    final sessionId = _orgSessionId;
    if (sessionId != null) {
      final payload = _sessionLogger.finish(peakMembersOverride: _peakMembers);
      unawaited(OrgEventRepository.endSession(
        sessionId,
        peakMembers: payload.peakMembers,
        totalJoins:  payload.totalJoins,
      ));
      unawaited(OrgEventRepository.saveSessionLog(
        eventId:     widget.orgEvent.id,
        sessionId:   sessionId,
        peakMembers: payload.peakMembers,
        totalJoins:  payload.totalJoins,
        durationS:   payload.durationS,
        logData:     payload.logData,
      ));
    }
    _orgSessionId = null;

    _approvalSubscription?.cancel();
    _approvalSubscription = null;
    setState(() {
      _pendingApprovals  = [];
      _isHosting         = false;
      _phase             = EventPhase.idle;
      _showStartScreen   = false;
      _showEndScreen     = false;
      _lastAudio         = null;
    });
  }

  // ── Env check sheet ────────────────────────────────────────────────────────

  void _showEnvCheckSheet() {
    _cancelCountdownTimer(); // prevent double-start if countdown was armed
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF2EDE3),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _EnvCheckSheet(
        wifiAware: ref.read(wifiAwareChannelProvider),
        onStart: (result) {
          setState(() => _envResult = result);
          Navigator.pop(ctx);
          _startEvent();
        },
      ),
    );
  }

  /// Signal check only — same sheet but without starting the event.
  void _showSignalCheckSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF2EDE3),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _EnvCheckSheet(
        wifiAware:    ref.read(wifiAwareChannelProvider),
        confirmLabel: AppLocalizations.of(context).actionDone,
        onStart: (result) {
          setState(() => _envResult = result);
          Navigator.pop(ctx);
        },
      ),
    );
  }

  // ── Audio frame ────────────────────────────────────────────────────────────

  void _onAnalyzedData(AnalyzedAudio analyzed) {
    ref.read(groupRepositoryProvider).observeBasic(analyzed);
    final effectiveBpm = _bpmLock ? _bpmLockValue.toDouble() : analyzed.bpm;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastSyncMs >= _syncIntervalMs) {
      _lastSyncMs = nowMs;
      // v1 core (bytes 0..61) — unchanged so pre-v2 clients still parse.
      analyzed.raw.toRawBytesInto(_syncPayloadBuf);
      _syncPayloadFloat[0] = effectiveBpm;
      _syncPayloadFloat[1] = analyzed.beatPhase;
      _syncPayloadFloat[2] = analyzed.bpmConfidence;
      _syncPayloadFloat[3] = analyzed.energyLevel;
      _syncPayloadBuf.setRange(44, 60, _syncPayloadFloat.buffer.asUint8List());
      _syncPayloadBuf[60] = analyzed.isBeat ? 1 : 0;
      // v2 extension (bytes 61..75) — musical structure + flywheel hints.
      _syncPayloadBuf[61] = _syncVersion;
      _syncPayloadExtFloat[0] = analyzed.msToNextBeat.clamp(0.0, 5000.0);
      _syncPayloadExtFloat[1] = analyzed.flywheelPhase.clamp(0.0, 1.0);
      _syncPayloadBuf.setRange(62, 70, _syncPayloadExtFloat.buffer.asUint8List());
      final barIdx = analyzed.barIndex & 0xFFFF;
      _syncPayloadBuf[70] = barIdx & 0xFF;
      _syncPayloadBuf[71] = (barIdx >> 8) & 0xFF;
      _syncPayloadBuf[72] = analyzed.beatInBar & 0xFF;
      _syncPayloadBuf[73] = analyzed.musicalSection.index & 0xFF;
      var flags = 0;
      if (analyzed.isDownbeat) flags |= 0x01;
      if (analyzed.isDropEdge) flags |= 0x02;
      _syncPayloadBuf[74] = flags;
      ref.read(groupRepositoryProvider).sendSyncPacket(BinaryPacket(
        type:     PacketType.syncTick,
        sequence: _seq++,
        payload:  _syncPayloadBuf,
      ));
    }
    if (analyzed.isBeat && _effectAutoCycle && _isHosting) {
      _autoCycleBeatCount++;
      if (_autoCycleBeatCount >= _autoCycleBeats) {
        _autoCycleBeatCount = 0;
        final effects = EffectStyle.values;
        _setEffect(effects[(effects.indexOf(_effect) + 1) % effects.length]);
      }
    }
    _sessionLogger.sampleAudio(bpm: analyzed.bpm, isBeat: analyzed.isBeat);
    BetaTelemetryService.onAudioFrame(analyzed);
    if (mounted) setState(() => _lastAudio = analyzed);
  }

  // ── Settings ───────────────────────────────────────────────────────────────

  void _setEffect(EffectStyle style) {
    if (_isHosting && _sessionLogger.isStarted) {
      _sessionLogger.logEffectChange(style.name, _palette.telemetryId);
    }
    setState(() => _effect = style);
    ref.read(appStateProvider.notifier).setStyle(style);
    _saveControlsSettings();
    if (_isHosting) _sendSettingsSync();
  }

  void _setPalette(ColorPalette palette) {
    if (_isHosting && _sessionLogger.isStarted) {
      _sessionLogger.logEffectChange(_effect.name, palette.telemetryId);
    }
    setState(() => _palette = palette);
    ref.read(appStateProvider.notifier).setPalette(palette);
    _saveControlsSettings();
    if (_isHosting) _sendSettingsSync();
  }

  void _requestPreset(OrgPreset preset) {
    if (_phase == EventPhase.live) {
      _showConfirmChangeSheet(
        title: "Apply '${preset.name}'?",
        onConfirm: () => _applyPreset(preset),
      );
    } else {
      _applyPreset(preset);
    }
  }

  void _applyPreset(OrgPreset preset) {
    if (preset.palette == ColorPalette.custom) {
      ref.read(appStateProvider.notifier).setCustomColors(
        preset.customColor1 ?? const Color(0xFF00E5FF),
        preset.customColor2 ?? const Color(0xFFFF4081),
        preset.customColor3 ?? Colors.white,
      );
    }
    _setEffect(preset.effect);
    _setPalette(preset.palette);
  }

  void _sendManualBeat() {
    // One-shot manual beat — allocates on click (rare), so no pool needed.
    // Emits a full v2 payload with zeroed extension so pre/post-v2 clients
    // both render it as a clean beat with no extra musical-structure hints.
    final buf      = Uint8List(_syncPayloadSize);
    final audio    = _lastAudio;
    final floatBuf = Float32List(4);
    if (audio != null) {
      audio.raw.toRawBytesInto(buf);
      floatBuf[0] = audio.bpm;
      floatBuf[1] = 0.0;
      floatBuf[2] = 1.0;
      floatBuf[3] = 1.0;
    } else {
      floatBuf[0] = 120.0;
      floatBuf[1] = 0.0;
      floatBuf[2] = 1.0;
      floatBuf[3] = 1.0;
    }
    buf.setRange(44, 60, floatBuf.buffer.asUint8List());
    buf[60] = 1;
    buf[61] = _syncVersion; // Remaining bytes are already zero from Uint8List init.
    ref.read(groupRepositoryProvider).sendSyncPacket(BinaryPacket(
      type:     PacketType.syncTick,
      sequence: _seq++,
      payload:  buf,
    ));
  }

  void _sendSettingsSync() {
    final buf = Uint8List(15); // byte 14: allowGuestEffects flag
    buf[0] = _palette.index;
    buf[1] = _effect.index;
    if (_palette == ColorPalette.custom) {
      final s  = ref.read(appStateProvider).settings;
      final c1 = (s.customColor1 ?? const Color(0xFFFFFFFF)).toARGB32();
      final c2 = (s.customColor2 ?? const Color(0xFFFFFFFF)).toARGB32();
      final c3 = (s.customColor3 ?? const Color(0xFFFFFFFF)).toARGB32();
      final bd = ByteData.view(buf.buffer);
      bd.setUint32(2,  c1, Endian.little);
      bd.setUint32(6,  c2, Endian.little);
      bd.setUint32(10, c3, Endian.little);
    }
    buf[14] = _allowGuestEffects ? 1 : 0;
    ref.read(groupRepositoryProvider).sendSyncPacket(BinaryPacket(
      type:     PacketType.settingsSync,
      sequence: _seq++,
      payload:  buf,
    ));
  }


  void _showBeatPad() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      backgroundColor: const Color(0xFF0A0A0A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _BeatPadSheet(
        onBeat: _sendManualBeat,
        lastAudio: _lastAudio,
      ),
    );
  }


  void _showShareSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _ShareSheet(
        qrData: 'https://crowdapp.live/join/$_code',
      ),
    );
  }

  // ── Reset event code ────────────────────────────────────────────────────────

  Future<void> _resetEventCode() async {
    final l10n = AppLocalizations.of(context);
    if (_isHosting) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.orgDashStopBeforeReset),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(l10n.orgDashResetTitle),
        content: Text(l10n.orgDashResetBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFC23B3B)),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.orgDashResetConfirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final newCode = await OrgEventRepository.resetEventCode(widget.orgEvent.id);
      if (mounted) setState(() => _code = newCode);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.orgDashResetFailed),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  // ── Event image ─────────────────────────────────────────────────────────────

  Future<void> _pickEventImage() async {
    final XFile? file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
      maxWidth: 1080,
    );
    if (file == null || !mounted) return;
    setState(() => _eventImagePath = file.path);
    await OrgEventRepository.saveScreenPath(
        widget.orgEvent.id, 'event_icon', file.path);
  }

  // ── Blackout ────────────────────────────────────────────────────────────────

  void _toggleBlackout() {
    setState(() => _isBlackedOut = !_isBlackedOut);
    _sendAudienceCmd({'t': 'blackout', 'on': _isBlackedOut});
    HapticFeedback.heavyImpact();
  }

  // ── Strobe ──────────────────────────────────────────────────────────────────

  void _startStrobeTimer() {
    _strobeTimer?.cancel();
    _strobeTimer = Timer.periodic(
      Duration(milliseconds: (1000 / _strobeHz).round()),
      (_) => _sendManualBeat(),
    );
  }

  void _stopStrobeTimer() {
    _strobeTimer?.cancel();
    _strobeTimer = null;
  }

  // ── Presets ────────────────────────────────────────────────────────────────

  Future<void> _loadPresets() async {
    final loaded = await OrgPresetStore.load(widget.orgEvent.id);
    if (mounted) setState(() => _presets = loaded);
  }

  Future<void> _loadInteractions() async {
    final loaded = await AudienceInteractionStore.load(widget.orgEvent.id);
    if (mounted) setState(() => _savedInteractions = loaded);
  }

  Future<void> _loadSettings() async {
    final results = await Future.wait([
      OrgEventRepository.loadSettings(widget.orgEvent.id, SettingsCategory.access),
      OrgEventRepository.loadSettings(widget.orgEvent.id, SettingsCategory.flow),
      OrgEventRepository.loadSettings(widget.orgEvent.id, SettingsCategory.audience),
      OrgEventRepository.loadSettings(widget.orgEvent.id, SettingsCategory.controls),
      OrgEventRepository.loadSettings(widget.orgEvent.id, SettingsCategory.event),
    ]);
    final access   = results[0];
    final flow     = results[1];
    final audience = results[2];
    final controls = results[3];
    final eventExt = results[4];
    if (!mounted) return;
    setState(() {
      if (access != null) {
        _isPublic            = access['is_public']            as bool? ?? true;
        _isLocked            = access['is_locked']            as bool? ?? false;
        _maxGuests           = access['max_guests']           as int?  ?? 100;
        _allowLateJoin       = access['allow_late_join']      as bool? ?? true;
        _allowCodeJoin       = access['allow_code_join']      as bool? ?? true;
        _requireApproval     = access['require_approval']     as bool? ?? false;
        _capacityWarning     = access['capacity_warning']     as bool? ?? true;
        _capacityWarningPct  = access['capacity_warning_pct'] as int?  ?? 80;
        _rejoinLimit         = access['rejoin_limit']         as int?  ?? 0;
        _allowRejoin         = access['allow_rejoin']         as bool? ?? true;
        _autoKickIdle        = access['auto_kick_idle']       as bool? ?? false;
        _autoKickMinutes     = access['auto_kick_minutes']    as int?  ?? 10;
        _allowGuestNickname  = access['allow_guest_nickname'] as bool? ?? true;
        _lockPinController.text = access['pin'] as String? ?? '';
      }
      if (flow != null) {
        _startMode         = flow['start_mode']          as int?  ?? 0;
        _autoEndEnabled    = flow['auto_end_enabled']    as bool? ?? false;
        _autoEndHours      = flow['auto_end_hours']      as int?  ?? 2;
        _countdownToGuests = flow['countdown_to_guests'] as bool? ?? true;
        _fadeInSecs        = flow['fade_in_secs']        as int?  ?? 2;
        _fadeOutSecs       = flow['fade_out_secs']       as int?  ?? 2;
        _showTimerToGuests = flow['show_timer_to_guests'] as bool? ?? false;
        final timeStr = flow['scheduled_time'] as String?;
        if (timeStr != null) {
          final parts = timeStr.split(':');
          _scheduledTime = TimeOfDay(
            hour:   int.parse(parts[0]),
            minute: int.parse(parts[1]),
          );
        }
      }
      if (audience != null) {
        _allowGuestEffects = audience['allow_guest_effects'] as bool? ?? false;
        _flashWarning      = audience['flash_warning']       as bool? ?? true;
        _showGuestCount    = audience['show_guest_count']    as bool? ?? true;
        _guestTorchSync    = audience['guest_torch_sync']    as bool? ?? false;
        _allowReactions    = audience['allow_reactions']     as bool? ?? true;
        _vibrationOnBeat   = audience['vibration_on_beat']   as bool? ?? false;
        final wm = audience['welcome_message'] as String? ?? '';
        _welcomeMsgController.text = wm;
      }
      if (controls != null) {
        _manualBeatMode   = controls['manual_beat_mode']  as bool?   ?? false;
        _showLiveStats    = controls['show_live_stats']   as bool?   ?? false;
        _beatSensitivity  = (controls['beat_sensitivity'] as num?)?.toDouble() ?? 0.5;
        _bpmLock          = controls['bpm_lock']          as bool?   ?? false;
        _bpmLockValue     = controls['bpm_lock_value']    as int?    ?? 128;
        _effectAutoCycle  = controls['effect_auto_cycle'] as bool?   ?? false;
        _autoCycleBeats   = controls['auto_cycle_beats']  as int?    ?? 16;
        _strobeMode       = controls['strobe_mode']       as bool?   ?? false;
        _strobeHz         = controls['strobe_hz']         as int?    ?? 4;
        final effName = controls['effect'] as String?;
        if (effName != null) {
          final eff = EffectStyle.values.where((e) => e.name == effName).firstOrNull;
          if (eff != null) {
            _effect = eff;
            ref.read(appStateProvider.notifier).setStyle(eff);
          }
        }
        final palName = controls['palette'] as String?;
        if (palName != null) {
          final found =
              ColorPalette.values.where((p) => p.name == palName).firstOrNull;
          final pal = found == null ? null : migrateRetiredPalette(found);
          if (pal != null) {
            _palette = pal;
            ref.read(appStateProvider.notifier).setPalette(pal);
          }
        }
      }
      if (eventExt != null) {
        _eventDescription = eventExt['description'] as String? ?? '';
        _eventDescController.text = _eventDescription;
      }
    });
  }

  Future<void> _loadScreenPaths() async {
    final paths = await OrgEventRepository.loadScreenPaths(widget.orgEvent.id);
    if (!mounted) return;
    setState(() {
      _startScreenImage = paths['start'];
      _holdScreenImage  = paths['hold'];
      _endScreenImage   = paths['end'];
      _eventImagePath   = paths['event_icon'];
    });
  }

  void _saveEventExtras() {
    setState(() => _eventDescription = _eventDescController.text.trim());
    OrgEventRepository.saveSettings(widget.orgEvent.id, SettingsCategory.event, {
      'description': _eventDescController.text.trim(),
    });
  }

  void _saveAccessSettings() {
    OrgEventRepository.saveSettings(widget.orgEvent.id, SettingsCategory.access, {
      'is_public':            _isPublic,
      'is_locked':            _isLocked,
      'pin':                  _lockPinController.text,
      'max_guests':           _maxGuests,
      'allow_late_join':      _allowLateJoin,
      'allow_code_join':      _allowCodeJoin,
      'require_approval':     _requireApproval,
      'capacity_warning':     _capacityWarning,
      'capacity_warning_pct': _capacityWarningPct,
      'rejoin_limit':         _rejoinLimit,
      'allow_rejoin':         _allowRejoin,
      'auto_kick_idle':       _autoKickIdle,
      'auto_kick_minutes':    _autoKickMinutes,
      'allow_guest_nickname': _allowGuestNickname,
    });
  }

  void _saveFlowSettings() {
    final t = _scheduledTime;
    OrgEventRepository.saveSettings(widget.orgEvent.id, SettingsCategory.flow, {
      'start_mode':          _startMode,
      'auto_end_enabled':    _autoEndEnabled,
      'auto_end_hours':      _autoEndHours,
      'countdown_to_guests': _countdownToGuests,
      'fade_in_secs':        _fadeInSecs,
      'fade_out_secs':       _fadeOutSecs,
      'show_timer_to_guests': _showTimerToGuests,
      if (t != null)
        'scheduled_time':
            '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
    });
  }

  void _saveAudienceSettings() {
    OrgEventRepository.saveSettings(widget.orgEvent.id, SettingsCategory.audience, {
      'allow_guest_effects': _allowGuestEffects,
      'flash_warning':       _flashWarning,
      'show_guest_count':    _showGuestCount,
      'guest_torch_sync':    _guestTorchSync,
      'allow_reactions':     _allowReactions,
      'vibration_on_beat':   _vibrationOnBeat,
      'welcome_message':     _welcomeMsgController.text.trim(),
    });
  }

  void _saveControlsSettings() {
    OrgEventRepository.saveSettings(widget.orgEvent.id, SettingsCategory.controls, {
      'manual_beat_mode':  _manualBeatMode,
      'show_live_stats':   _showLiveStats,
      'beat_sensitivity':  _beatSensitivity,
      'bpm_lock':          _bpmLock,
      'bpm_lock_value':    _bpmLockValue,
      'effect_auto_cycle': _effectAutoCycle,
      'auto_cycle_beats':  _autoCycleBeats,
      'strobe_mode':       _strobeMode,
      'strobe_hz':         _strobeHz,
      'effect':            _effect.name,
      'palette':           _palette.name,
    });
  }

  Future<void> _saveEventName() async {
    final name = _eventNameController.text.trim();
    if (name.isEmpty || name == _name) return;
    try {
      await OrgEventRepository.updateEvent(
        widget.orgEvent.id,
        name: name,
        icon: _icon,
      );
      if (mounted) setState(() => _name = name);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).orgDashSaveNameFailed),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _saveInteraction(AudienceInteraction item) async {
    final updated = [..._savedInteractions, item];
    setState(() => _savedInteractions = updated);
    await AudienceInteractionStore.save(widget.orgEvent.id, updated);
  }

  Future<void> _deleteInteraction(String id) async {
    final updated = _savedInteractions.where((i) => i.id != id).toList();
    setState(() => _savedInteractions = updated);
    await AudienceInteractionStore.save(widget.orgEvent.id, updated);
  }

  Future<void> _togglePinInteraction(String id) async {
    final updated = _savedInteractions
        .map((i) => i.id == id ? i.copyWith(pinned: !i.pinned) : i)
        .toList();
    setState(() => _savedInteractions = updated);
    await AudienceInteractionStore.save(widget.orgEvent.id, updated);
  }

  void _sendAudienceCmd(Map<String, dynamic> payload) {
    if (!_isHosting) return;
    final bytes = dart_convert.utf8.encode(dart_convert.jsonEncode(payload));
    ref.read(groupRepositoryProvider).sendSyncPacket(BinaryPacket(
      type:    PacketType.audienceCmd,
      sequence: ++_seq,
      payload: Uint8List.fromList(bytes),
    ));
  }

  void _sendInteraction(AudienceInteraction item, {int? raffleWinner}) {
    final json = item.toPacketJson(raffleWinner: raffleWinner);
    if (item.type == AudienceInteractionType.poll) {
      setState(() {
        _activePollId = item.id;
        _pollVotes    = {};
        _activePollOptionCount = item.options.length;
        _pollVoters.clear();
      });
      _interactionSub?.cancel();
      _interactionSub = ref
          .read(groupRepositoryProvider)
          .packets
          .where((p) => p.type == PacketType.audienceCmd)
          .listen(_onAudienceCmdPacket);
    }
    _sendAudienceCmd(json);
  }

  void _onAudienceCmdPacket(BinaryPacket packet) {
    if (!mounted) return;
    try {
      final map = dart_convert.jsonDecode(
          dart_convert.utf8.decode(packet.payload)) as Map<String, dynamic>;
      if (map['t'] == 'vote' && map['id'] == _activePollId) {
        final opt = map['opt'];
        // One vote per guest, and only for an option that exists: votes come
        // from the network, and an arbitrary `opt` grew the map without bound.
        final voter = packet.nanPeerId ?? packet.sourceAddress;
        if (opt is! int || opt < 0 || opt >= _activePollOptionCount) return;
        if (voter == null || !_pollVoters.add(voter)) return;
        setState(() {
          _pollVotes = {..._pollVotes, opt: (_pollVotes[opt] ?? 0) + 1};
        });
        // Broadcast updated counts back to all guests. JSON keys must be
        // strings — a Map<int, int> made jsonEncode throw, so no guest ever
        // saw live results. Guests parse the keys with int.tryParse.
        _sendAudienceCmd({
          't': 'pollResult',
          'id': _activePollId,
          'counts': {
            for (final e in _pollVotes.entries) '${e.key}': e.value,
          },
        });
      }
    } catch (_) {}
  }

  Future<void> _saveCurrentAsPreset(
    String name, {
    ColorPalette? palette,
    EffectStyle? effect,
  }) async {
    final settings = ref.read(appStateProvider).settings;
    final p = palette ?? _palette;
    final e = effect  ?? _effect;
    final preset = OrgPreset(
      id:           OrgPresetStore.newId(),
      name:         name,
      palette:      p,
      effect:       e,
      customColor1: p == ColorPalette.custom ? settings.customColor1 : null,
      customColor2: p == ColorPalette.custom ? settings.customColor2 : null,
      customColor3: p == ColorPalette.custom ? settings.customColor3 : null,
    );
    final updated = [..._presets, preset];
    setState(() => _presets = updated);
    await OrgPresetStore.save(widget.orgEvent.id, updated);
  }

  Future<void> _updatePreset(OrgPreset updated) async {
    final idx = _presets.indexWhere((p) => p.id == updated.id);
    if (idx < 0) return;
    final list = List<OrgPreset>.from(_presets);
    list[idx] = updated;
    setState(() => _presets = list);
    await OrgPresetStore.save(widget.orgEvent.id, list);
  }

  Future<void> _deletePreset(String id) async {
    final updated = _presets.where((p) => p.id != id).toList();
    setState(() => _presets = updated);
    await OrgPresetStore.save(widget.orgEvent.id, updated);
  }

  Future<void> _togglePinPreset(String id) async {
    final preset = _presets.firstWhere((p) => p.id == id);
    if (!preset.pinned && _presets.where((p) => p.pinned).length >= 8) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).orgDashMaxPinned),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return;
    }
    final list = _presets.map((p) =>
        p.id == id ? p.copyWith(pinned: !p.pinned) : p).toList();
    setState(() => _presets = list);
    await OrgPresetStore.save(widget.orgEvent.id, list);
  }

  // ── Dialogs & sheets ───────────────────────────────────────────────────────

  void _showConfirmChangeSheet({
    required String title,
    required VoidCallback onConfirm,
  }) {
    final guests = (ref.read(groupControllerProvider).memberCount - 1)
        .clamp(0, 9999);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ConfirmChangeSheet(
        title:    title,
        subtitle: '$guests connected phone${guests == 1 ? '' : 's'}',
        onConfirm: () {
          Navigator.pop(ctx);
          onConfirm();
        },
      ),
    );
  }

  void _showCreatePresetSheet() {
    final settings = ref.read(appStateProvider).settings;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF2EDE3),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _CreatePresetSheet(
        initialPalette:      _palette,
        initialEffect:       _effect,
        paletteOrder:        _paletteOrder,
        initialCustomColor1: settings.customColor1,
        initialCustomColor2: settings.customColor2,
        onCustomColorsChanged: (c1, c2) =>
            ref.read(appStateProvider.notifier).setCustomColors(c1, c2, Colors.white),
        onSave: (name, palette, effect) =>
            _saveCurrentAsPreset(name, palette: palette, effect: effect),
      ),
    );
  }

  void _showEditPresetSheet(OrgPreset preset) {
    HapticFeedback.selectionClick();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF2EDE3),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _CreatePresetSheet(
        initialName:         preset.name,
        initialPalette:      preset.palette,
        initialEffect:       preset.effect,
        paletteOrder:        _paletteOrder,
        initialCustomColor1: preset.customColor1,
        initialCustomColor2: preset.customColor2,
        onCustomColorsChanged: (c1, c2) =>
            ref.read(appStateProvider.notifier).setCustomColors(c1, c2, Colors.white),
        onSave: (name, palette, effect) {
          final settings = ref.read(appStateProvider).settings;
          _updatePreset(OrgPreset(
            id:           preset.id,
            name:         name,
            palette:      palette,
            effect:       effect,
            customColor1: palette == ColorPalette.custom ? settings.customColor1 : null,
            customColor2: palette == ColorPalette.custom ? settings.customColor2 : null,
            customColor3: palette == ColorPalette.custom ? settings.customColor3 : null,
          ));
        },
        onDelete: () => _deletePreset(preset.id),
      ),
    );
  }

  void _showDeletePresetDialog(OrgPreset preset) {
    HapticFeedback.mediumImpact();
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.orgDeleteConfirm(preset.name)),
        content: Text(l10n.orgDashPresetRemoved),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFC23B3B)),
            onPressed: () {
              Navigator.pop(ctx);
              _deletePreset(preset.id);
            },
            child: Text(l10n.orgDelete),
          ),
        ],
      ),
    );
  }

  /// Confirms stopping the visualization only (event stays live).
  void _showStopVizDialog() {
    final l10n = AppLocalizations.of(context);
    final guests = (ref.read(groupControllerProvider).memberCount - 1)
        .clamp(0, 9999);
    _showHoldDialog(
      title: l10n.orgDashStopShowTitle,
      body: l10n.orgDashStopShowBody(guests),
      holdLabel: l10n.orgDashStopShowHold,
      holdColor: const Color(0xFF5E6B73),
      cancelLabel: l10n.orgDashKeepRunning,
      onConfirm: _stopVisualization,
    );
  }

  /// Back/exit button handler — steps through the lifecycle in reverse.
  /// live → stop show (stay on page) | warmup → stop event + exit | idle → exit
  void _showExitDialog() {
    if (_phase == EventPhase.live) {
      _showStopVizDialog();
      return;
    }
    if (_phase == EventPhase.warmup) {
      _showStopEventDialog(popOnConfirm: true);
      return;
    }
    final l10n = AppLocalizations.of(context);
    _showHoldDialog(
      title: l10n.orgDashLeaveTitle,
      body: l10n.orgDashLeaveBody,
      holdLabel: l10n.orgDashLeaveHold,
      holdColor: AppColors.textSecondary,
      cancelLabel: l10n.orgDashStay,
      onConfirm: () { if (mounted) Navigator.pop(context); },
    );
  }

  void _showStopEventDialog({bool popOnConfirm = false}) {
    final l10n = AppLocalizations.of(context);
    final guests = (ref.read(groupControllerProvider).memberCount - 1)
        .clamp(0, 9999);
    _showHoldDialog(
      title: l10n.orgDashStopEventTitle,
      body: guests > 0
          ? l10n.orgDashStopEventBodyActive(guests)
          : l10n.orgDashStopEventBodyIdle,
      holdLabel: l10n.orgDashStopEventHold,
      holdColor: const Color(0xFFC23B3B),
      cancelLabel: l10n.orgDashKeepRunning,
      onConfirm: () {
        _stopEvent();
        if (popOnConfirm && mounted) Navigator.pop(context);
      },
    );
  }

  void _showHoldDialog({
    required String title,
    required String body,
    required String holdLabel,
    required Color holdColor,
    required String cancelLabel,
    required VoidCallback onConfirm,
  }) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Text(body,
                  style: const TextStyle(
                      fontSize: 14, color: Color(0xFF5E6B73))),
              const SizedBox(height: 20),
              _HoldConfirmButton(
                label: holdLabel,
                color: holdColor,
                onConfirm: () {
                  Navigator.pop(ctx);
                  onConfirm();
                },
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                style: TextButton.styleFrom(
                    minimumSize: const Size(double.infinity, 40)),
                child: Text(cancelLabel,
                    style: const TextStyle(color: Color(0xFF9EA8AD))),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  List<Color> _presetColors(OrgPreset preset) {
    if (preset.palette == ColorPalette.custom) {
      return [
        preset.customColor1 ?? const Color(0xFF00E5FF),
        preset.customColor2 ?? const Color(0xFFFF4081),
      ];
    }
    return (paletteColors[preset.palette] ?? const <Color>[]).take(2).toList();
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // Track member count changes for session logging
    ref.listen<GroupState>(groupControllerProvider, (prev, next) {
      if (!_isHosting || !_sessionLogger.isStarted) return;
      final prevCount = prev?.memberCount ?? 0;
      final nextCount = next.memberCount;
      if (nextCount == prevCount) return;
      if (nextCount > prevCount) {
        _sessionLogger.logGuestJoin(nextCount);
      } else {
        _sessionLogger.logGuestLeave(nextCount);
      }
      final guestCount = (nextCount - 1).clamp(0, 99999);
      if (guestCount > _peakMembers) {
        setState(() => _peakMembers = guestCount);
      }
    });

    final groupState  = ref.watch(groupControllerProvider);
    final memberCount = groupState.memberCount;
    final guests      = (memberCount - 1).clamp(0, 9999);
    final settings    = ref.watch(appStateProvider).settings;
    final vizColors   = resolveColors(settings);
    const accent      = AppColors.brand;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_activeGroup != null) {
            setState(() => _activeGroup = null);
          } else if (_showSettings) {
            setState(() => _showSettings = false);
          } else {
            _showExitDialog();
          }
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF2EDE3),
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(guests, accent),
              if (!_showSettings) ...[
                if (_showLiveStats) _buildLiveStats(accent, guests),
                _buildMiniViz(vizColors, guests),
                _buildQuickPresetBar(accent),
              ],
              if (_permissionError) _buildPermissionError(),
              Expanded(
                child: _showSettings
                    ? _buildSettingsPage(accent, groupState, guests)
                    : _buildDashContent(accent, guests),
              ),
              _buildBottomBar(guests, accent),
            ],
          ),
        ),
      ),
    );
  }

  // ── Main dash content (presets visible, single settings nav row) ───────────

  Widget _buildDashContent(Color accent, int guests) {
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            context.dp(16), context.dp(8),
            context.dp(16), context.dp(16)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_pendingApprovals.isNotEmpty) ...[
              _buildApprovalQueue(accent),
              SizedBox(height: context.dp(12)),
            ],
            // ── Settings navigation row ───────────────────────────────────
            Padding(
              padding: EdgeInsets.only(top: context.dp(14)),
              child: Text(AppLocalizations.of(context).orgDashSettings,
                  style: TextStyle(
                    fontSize:     context.sp(11),
                    fontWeight:   FontWeight.w700,
                    letterSpacing: 0.7,
                    color:        AppColors.textSecondary,
                  )),
            ),
            SizedBox(height: context.dp(4)),
            GestureDetector(
              onTap: () => setState(() => _showSettings = true),
              child: Container(
                decoration: BoxDecoration(
                  color:        Colors.white,
                  borderRadius: BorderRadius.circular(context.dp(12)),
                  border:       Border.all(color: AppColors.border),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                      horizontal: context.dp(12), vertical: context.dp(11)),
                  child: Row(
                    children: [
                      Icon(Icons.tune_rounded,
                          size: context.dp(20), color: accent),
                      SizedBox(width: context.dp(10)),
                      Expanded(
                        child: Text(
                          AppLocalizations.of(context).orgDashShowSettings,
                          style: TextStyle(
                            fontSize:   context.sp(13),
                            fontWeight: FontWeight.w600,
                            color:      AppColors.textPrimary,
                          ),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: context.dp(18),
                          color: AppColors.textSecondary),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Settings page (full settings groups, back → main) ──────────────────────

  Widget _buildSettingsPage(Color accent, GroupState groupState, int guests) {
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            context.dp(16), context.dp(8),
            context.dp(16), context.dp(24)),
        child: _buildSettingGroups(accent, groupState, guests),
      ),
    );
  }


  // ── Header ─────────────────────────────────────────────────────────────────

  Widget _buildHeader(int guests, Color accent) {
    final l10n = AppLocalizations.of(context);
    final (dotColor, statusText) = switch (_phase) {
      EventPhase.idle                              => (const Color(0xFFB0BEC5), l10n.orgDashPhaseOffline),
      EventPhase.testing || EventPhase.warmup ||
      EventPhase.live                              => (
          AppColors.successDark,
          l10n.orgDashOnline(guests),
        ),
    };

    final inSettings = _showSettings;
    final void Function() backAction = inSettings
        ? () {
            if (_activeGroup != null) {
              setState(() => _activeGroup = null);
            } else {
              setState(() => _showSettings = false);
            }
          }
        : _showExitDialog;

    final String settingsTitle = _activeGroup != null
        ? {
            'event':    l10n.orgDashTabEvent,
            'show':     l10n.orgDashTabShow,
            'flow':     l10n.orgDashTabFlow,
            'controls': l10n.orgDashTabControls,
            'audience': l10n.orgDashTabAudience,
            'access':   l10n.orgDashTabAccess,
            'status':   l10n.orgDashTabStatus,
          }[_activeGroup] ?? l10n.orgDashSettingsTitle
        : l10n.orgDashSettingsTitle;

    final Widget titleWidget = inSettings
        ? Text(
            settingsTitle,
            style: TextStyle(
              fontSize:   context.sp(17),
              fontWeight: FontWeight.w700,
              color:      AppColors.textPrimary,
            ),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_icon, style: TextStyle(fontSize: context.sp(20))),
              SizedBox(width: context.dp(8)),
              Expanded(
                child: Text(
                  _name,
                  style: TextStyle(
                    fontSize:   context.sp(17),
                    fontWeight: FontWeight.w700,
                    color:      AppColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );

    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(4), context.dp(8), context.dp(16), 0),
      child: Row(
        children: [
          IconButton(
            onPressed: backAction,
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
            iconSize: context.dp(20),
            color: AppColors.textPrimary,
          ),
          Expanded(child: titleWidget),
          SizedBox(width: context.dp(8)),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width:  context.dp(7),
                height: context.dp(7),
                decoration: BoxDecoration(
                  color: dotColor, shape: BoxShape.circle,
                ),
              ),
              SizedBox(width: context.dp(6)),
              Text(
                statusText,
                style: TextStyle(
                  fontSize:   context.sp(13),
                  fontWeight: FontWeight.w500,
                  color:      dotColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Mini visualizer ────────────────────────────────────────────────────────

  Widget _buildMiniViz(List<Color> vizColors, int guests) {
    final isWarmup = _phase == EventPhase.warmup;
    final isLive   = _phase == EventPhase.live;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(10), context.dp(16), 0),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(context.dp(16)),
        child: SizedBox(
          height: context.dp(160),
          width:  double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _MiniVizPainter(
                  audio:     _lastAudio,
                  colors:    vizColors,
                  isLive:    isLive && !_showEndScreen,
                  effect:    _effect,
                ),
              ),
              // Hold screen (warmup, not ending)
              if (isWarmup && !_showEndScreen)
                _WaitingPreviewAnim(
                  effect:    _holdingEffect,
                  eventName: _name,
                ),
              // Starting screen overlay (briefly shown when show begins)
              if (isLive && _showStartScreen)
                Container(
                  color: Colors.black.withValues(alpha: 0.72),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.play_circle_fill_rounded,
                            size: context.dp(32), color: Colors.white54),
                        SizedBox(height: context.dp(8)),
                        Text(
                          AppLocalizations.of(context).orgDashStartingScreen,
                          style: TextStyle(
                            fontSize:   context.sp(14),
                            fontWeight: FontWeight.w600,
                            color:      Colors.white.withValues(alpha: 0.5),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              // Overlay label chip
              if ((isWarmup || _showEndScreen || (isLive && _showStartScreen)) && _isHosting)
                Positioned(
                  top: context.dp(10),
                  left: context.dp(12),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: context.dp(8), vertical: context.dp(3)),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _showEndScreen
                          ? AppLocalizations.of(context).orgDashEndingScreen
                          : _showStartScreen
                              ? AppLocalizations.of(context).orgDashStartingScreen
                              : AppLocalizations.of(context).orgDashIntermission,
                      style: TextStyle(
                        fontSize:   context.sp(11),
                        fontWeight: FontWeight.w600,
                        color:      Colors.white,
                      ),
                    ),
                  ),
                ),
              // Ending screen placeholder
              if (_showEndScreen)
                Container(
                  color: Colors.black.withValues(alpha: 0.75),
                  child: Center(
                    child: Text(
                      AppLocalizations.of(context).orgDashEndingScreen,
                      style: TextStyle(
                        fontSize:   context.sp(14),
                        fontWeight: FontWeight.w600,
                        color:      Colors.white.withValues(alpha: 0.4),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Quick preset bar (always visible, below mini viz) ─────────────────────
  // 4-column grid of color cards, max 2 rows (8 presets).
  // Last slot is always the "+" add card (if < 8 presets).

  Widget _buildScreenCard({
    required IconData icon,
    required String label,
    required Color accent,
    bool isActive = false,
    VoidCallback? onTap,
  }) {
    final isEnabled = onTap != null;
    final Color fg = isActive
        ? accent
        : isEnabled
            ? AppColors.textBody
            : AppColors.textHint;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(vertical: context.dp(9)),
        decoration: BoxDecoration(
          color: isActive
              ? accent.withValues(alpha: 0.09)
              : Colors.white,
          borderRadius: BorderRadius.circular(context.dp(8)),
          border: Border.all(
            color: isActive ? accent : const Color(0xFFDDD8D0),
            width: isActive ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: context.dp(18), color: fg),
            SizedBox(height: context.dp(4)),
            Text(
              label,
              style: TextStyle(
                fontSize: context.sp(11),
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickPresetBar(Color accent) {
    final shown = _presets.where((p) => p.pinned).take(8).toList();

    Widget barLabel(String text) => Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: context.sp(11),
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: AppColors.textSecondary,
          ),
        );

    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(8), context.dp(16), context.dp(6)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Starting screen (left)
              Expanded(
                child: _buildScreenCard(
                  icon: Icons.play_arrow_rounded,
                  label: AppLocalizations.of(context).orgDashStarting,
                  accent: accent,
                  isActive: _isHosting && _phase == EventPhase.live && !_showEndScreen,
                  onTap: _isHosting && (_phase == EventPhase.warmup || _showEndScreen)
                      ? () {
                          setState(() => _showEndScreen = false);
                          unawaited(_startVisualization());
                        }
                      : _isHosting && _phase == EventPhase.live && _showStartScreen
                          ? () => setState(() => _showStartScreen = false)
                          : null,
                ),
              ),
              SizedBox(width: context.dp(6)),
              // Intermission (middle)
              Expanded(
                child: _buildScreenCard(
                  icon: Icons.hourglass_top_rounded,
                  label: AppLocalizations.of(context).orgDashIntermission,
                  accent: accent,
                  isActive: _isHosting && _phase == EventPhase.warmup && !_showEndScreen,
                  onTap: _isHosting && (_phase == EventPhase.live || _showEndScreen)
                      ? () {
                          if (_phase == EventPhase.live) _showStopVizDialog();
                          setState(() => _showEndScreen = false);
                        }
                      : null,
                ),
              ),
              SizedBox(width: context.dp(6)),
              // End screen (right)
              Expanded(
                child: _buildScreenCard(
                  icon: Icons.flag_rounded,
                  label: AppLocalizations.of(context).orgDashEndShort,
                  accent: accent,
                  isActive: _isHosting && _showEndScreen,
                  onTap: _isHosting
                      ? () {
                          unawaited(HapticFeedback.mediumImpact());
                          if (_phase == EventPhase.live) _stopVisualization();
                          setState(() => _showEndScreen = true);
                        }
                      : null,
                ),
              ),
            ],
          ),

          // ── Blackout ─────────────────────────────────────────────────
          if (_isHosting) ...[
            SizedBox(height: context.dp(10)),
            GestureDetector(
              onTap: _toggleBlackout,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: double.infinity,
                padding: EdgeInsets.symmetric(vertical: context.dp(11)),
                decoration: BoxDecoration(
                  color: _isBlackedOut
                      ? const Color(0xFF111111)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(context.dp(10)),
                  border: Border.all(
                    color: _isBlackedOut
                        ? const Color(0xFF333333)
                        : const Color(0xFFDDD8D0),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _isBlackedOut
                          ? Icons.visibility_off_rounded
                          : Icons.dark_mode_rounded,
                      size: context.dp(16),
                      color: _isBlackedOut ? Colors.white : AppColors.textPrimary,
                    ),
                    SizedBox(width: context.dp(8)),
                    Text(
                      _isBlackedOut
                          ? AppLocalizations.of(context).orgDashBlackoutActive
                          : AppLocalizations.of(context).orgDashBlackout,
                      style: TextStyle(
                        fontSize:   context.sp(13),
                        fontWeight: FontWeight.w600,
                        color: _isBlackedOut ? Colors.white : AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          // ── Color presets ────────────────────────────────────────────────
          if (shown.isNotEmpty) ...[
            SizedBox(height: context.dp(12)),
            barLabel(AppLocalizations.of(context).orgDashBarPresets),
            SizedBox(height: context.dp(6)),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount:   4,
                crossAxisSpacing: context.dp(6),
                mainAxisSpacing:  context.dp(6),
                childAspectRatio: 1.55,
              ),
              itemCount: shown.length.clamp(0, 8),
              itemBuilder: (_, i) {
                final preset  = shown[i];
                final isActive = preset.palette == _palette &&
                    preset.effect == _effect;
                return _buildMiniPresetCard(preset, isActive, accent);
              },
            ),
          ],

          // ── Interactions quick bar ────────────────────────────────────────
          Builder(builder: (_) {
            final pinned = _savedInteractions.where((i) => i.pinned).toList();
            if (pinned.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: context.dp(12)),
                barLabel(AppLocalizations.of(context).orgDashBarInteractions),
                SizedBox(height: context.dp(6)),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount:   3,
                    crossAxisSpacing: context.dp(6),
                    mainAxisSpacing:  context.dp(6),
                    childAspectRatio: 2.4,
                  ),
                  itemCount: pinned.length.clamp(0, 6),
                  itemBuilder: (_, i) {
                    final item = pinned[i];
                    final isActivePoll = item.type == AudienceInteractionType.poll
                        && item.id == _activePollId;
                    return _buildInteractionCard(item, isActivePoll, accent,
                        enabled: _isHosting);
                  },
                ),
              ],
            );
          }),

          // ── Manual beat button ────────────────────────────────────────────
          if (_isHosting && _manualBeatMode) ...[
            SizedBox(height: context.dp(12)),
            barLabel(AppLocalizations.of(context).orgDashBarBeat),
            SizedBox(height: context.dp(6)),
            _ManualBeatButton(
              onBeat: () {
                HapticFeedback.mediumImpact();
                _sendManualBeat();
              },
              accent: accent,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInteractionCard(
      AudienceInteraction item, bool isActive, Color accent,
      {bool enabled = true}) {
    final iconColor = isActive ? accent : enabled ? AppColors.textSecondary : AppColors.textHint;
    final textColor = isActive ? accent : enabled ? AppColors.textPrimary  : AppColors.textHint;
    final label = item.type == AudienceInteractionType.message
        ? (item.body.isEmpty  ? AppLocalizations.of(context).orgDashMessageFallback : item.body)
        : (item.title.isEmpty ? item.type.name : item.title);
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: GestureDetector(
        onTap: enabled ? () => _quickSendInteraction(accent, item) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(
              horizontal: context.dp(10), vertical: context.dp(8)),
          decoration: BoxDecoration(
            color: isActive ? accent.withValues(alpha: 0.08) : Colors.white,
            borderRadius: BorderRadius.circular(context.dp(10)),
            border: Border.all(
              color: isActive ? accent : const Color(0xFFDDD8D0),
              width: isActive ? 1.8 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Container(
                width:  context.dp(28),
                height: context.dp(28),
                decoration: BoxDecoration(
                  color: isActive
                      ? accent.withValues(alpha: 0.15)
                      : const Color(0xFFF0EDE8),
                  borderRadius: BorderRadius.circular(context.dp(7)),
                ),
                child: Icon(_interactionIcon(item.type),
                    size: context.dp(15), color: iconColor),
              ),
              SizedBox(width: context.dp(8)),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize:   context.sp(11),
                    fontWeight: FontWeight.w600,
                    color:      textColor,
                    height:     1.2,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Live stats row ─────────────────────────────────────────────────────────

  Widget _buildLiveStats(Color accent, int guests) {
    final a  = _lastAudio;
    final on = _phase != EventPhase.idle;

    // Duration
    String dur = '—';
    if (_hostingStartedAt != null) {
      final d = DateTime.now().difference(_hostingStartedAt!);
      final h = d.inHours;
      final m = d.inMinutes.remainder(60);
      final s = d.inSeconds.remainder(60);
      dur = h > 0
          ? '$h:${m.toString().padLeft(2,'0')}:${s.toString().padLeft(2,'0')}'
          : '$m:${s.toString().padLeft(2, '0')}';
    }

    final bpm    = a?.bpm ?? 0.0;
    final conf   = a?.bpmConfidence ?? 0.0;
    final energy = a?.energyLevel ?? 0.0;

    const ok   = Color(0xFF1A8745);
    const warn = Color(0xFFFF9800);
    const bad  = Color(0xFFC23B3B);

    final nowMs = DateTime.now().millisecondsSinceEpoch;

    final syncAgeMs = on && _lastSyncMs > 0 ? nowMs - _lastSyncMs : -1;
    String syncStr  = '—';
    Color  syncClr  = AppColors.textHint;
    if (syncAgeMs >= 0) {
      syncStr = syncAgeMs < 1000 ? '${syncAgeMs}ms' : '${(syncAgeMs/1000).toStringAsFixed(1)}s';
      syncClr = syncAgeMs < 100  ? ok : syncAgeMs < 300 ? warn : bad;
    }

    final audioTs    = a?.raw.timestamp ?? 0;
    final audioAgeMs = on && audioTs > 0 ? nowMs - audioTs : -1;
    String audioStr  = '—';
    Color  audioClr  = AppColors.textHint;
    if (audioAgeMs >= 0) {
      audioStr = audioAgeMs < 1000 ? '${audioAgeMs}ms' : '>${(audioAgeMs/1000).toStringAsFixed(0)}s';
      audioClr = audioAgeMs < 80   ? ok : audioAgeMs < 200 ? warn : bad;
    }

    Color bpmClr() {
      if (!on || bpm < 1) return bad;
      if (conf < 0.45)    return warn;
      return ok;
    }
    Color energyClr() {
      if (!on || energy == 0) return AppColors.textHint;
      if (energy < 0.08 || energy > 0.92) return warn;
      return ok;
    }
    Color confClr() {
      if (!on || conf == 0) return AppColors.textHint;
      if (conf < 0.40)      return bad;
      if (conf < 0.65)      return warn;
      return ok;
    }

    // Flat inline stat spread across full width
    Widget stat(IconData icon, String val, Color valColor) => Expanded(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: context.dp(13), color: accent),
          SizedBox(width: context.dp(4)),
          Text(val,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize:   context.sp(12),
                fontWeight: FontWeight.w700,
                color:      valColor,
              )),
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(8), context.dp(16), 0),
      child: Row(
        children: [
          stat(Icons.timer_outlined,        dur,                                          on ? AppColors.textPrimary : AppColors.textHint),
          stat(Icons.music_note_rounded,    bpm > 1 ? '${bpm.round()}' : '—',            bpmClr()),
          stat(Icons.send_rounded,          syncStr,                                      syncClr),
          stat(Icons.mic_none_rounded,      audioStr,                                     audioClr),
          stat(Icons.bolt_rounded,          energy > 0 ? '${(energy*100).round()}%':'—', energyClr()),
          stat(Icons.track_changes_rounded, conf > 0   ? '${(conf*100).round()}%'  :'—', confClr()),
        ],
      ),
    );
  }

  // ── Permission error banner ────────────────────────────────────────────────

  Widget _buildPermissionError() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(8), context.dp(16), 0),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(context.dp(10)),
        decoration: BoxDecoration(
          color: AppColors.error.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(Icons.mic_off_rounded,
                color: AppColors.error, size: 16),
            const SizedBox(width: 8),
            Text(AppLocalizations.of(context).orgDashMicRequired,
                style: TextStyle(
                    fontSize: context.sp(12),
                    color: AppColors.error)),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniPresetCard(OrgPreset preset, bool isActive, Color accent,
      {bool showStar = false}) {
    final colors  = _presetColors(preset);
    final borderW = isActive ? 2.5 : 1.0;
    final innerR  = isActive ? context.dp(5.5) : context.dp(7);

    return GestureDetector(
      onTap:       () => _requestPreset(preset),
      onDoubleTap: () => _showEditPresetSheet(preset),
      onLongPress: () => _showDeletePresetDialog(preset),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(context.dp(8)),
          border: Border.all(
            color: isActive ? accent : const Color(0xFFDDD8D0),
            width: borderW,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(innerR),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Color swatches
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: colors
                    .map((c) => Expanded(child: ColoredBox(color: c)))
                    .toList(),
              ),
              // Name bar at bottom — tight dark strip, readable on any palette
              Positioned(
                bottom: 0, left: 0, right: 0,
                child: ColoredBox(
                  color: const Color(0xCC000000),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                        horizontal: context.dp(2), vertical: context.dp(1)),
                    child: Text(
                      preset.name,
                      style: TextStyle(
                        fontSize:   context.sp(8),
                        fontWeight: FontWeight.w600,
                        color:      Colors.white,
                        height:     1.1,
                      ),
                      maxLines: 1,
                      overflow:  TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
              // Active checkmark (top-left)
              if (isActive)
                Positioned(
                  top: 3, left: 3,
                  child: Container(
                    width: 14, height: 14,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check_rounded,
                        size: 9, color: Colors.white),
                  ),
                ),
              // Star pin toggle (top-right) — only shown in Show group
              if (showStar)
                Positioned(
                  top: 2, right: 2,
                  child: GestureDetector(
                    onTap: () => _togglePinPreset(preset.id),
                    behavior: HitTestBehavior.opaque,
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        preset.pinned
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: context.dp(13),
                        color: preset.pinned
                            ? const Color(0xFFFFCA28)
                            : Colors.white.withValues(alpha: 0.75),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Approval queue ─────────────────────────────────────────────────────────

  Widget _buildApprovalQueue(Color accent) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(context.dp(16)),
        border: Border.all(color: accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(14), context.dp(12), context.dp(14), context.dp(8)),
            child: Row(
              children: [
                Icon(Icons.how_to_reg_rounded,
                    size: context.dp(15), color: accent),
                SizedBox(width: context.dp(7)),
                Text(
                  AppLocalizations.of(context).orgDashWaitingToJoin(_pendingApprovals.length),
                  style: TextStyle(
                    fontSize: context.sp(13),
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFEAE7E0)),
          ...List.generate(_pendingApprovals.length, (i) {
            final approval = _pendingApprovals[i];
            final isLast = i == _pendingApprovals.length - 1;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(
                      horizontal: context.dp(14), vertical: context.dp(10)),
                  child: Row(
                    children: [
                      Container(
                        width: context.dp(34),
                        height: context.dp(34),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.person_rounded,
                            size: context.dp(18), color: accent),
                      ),
                      SizedBox(width: context.dp(10)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              AppLocalizations.of(context).orgDashGuest,
                              style: TextStyle(
                                fontSize: context.sp(13),
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              approval.displayName,
                              style: TextStyle(
                                fontSize: context.sp(11),
                                color: const Color(0xFF7A7A7A),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: context.dp(8)),
                      // Reject button
                      GestureDetector(
                        onTap: () {
                          unawaited(HapticFeedback.lightImpact());
                          ref
                              .read(groupRepositoryProvider)
                              .rejectGuest(approval.id);
                        },
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: context.dp(12),
                              vertical: context.dp(6)),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            AppLocalizations.of(context).orgDashDeny,
                            style: TextStyle(
                              fontSize: context.sp(12),
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFFC23B3B),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: context.dp(6)),
                      // Approve button
                      GestureDetector(
                        onTap: () {
                          unawaited(HapticFeedback.mediumImpact());
                          ref
                              .read(groupRepositoryProvider)
                              .approveGuest(approval.id);
                        },
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: context.dp(12),
                              vertical: context.dp(6)),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            AppLocalizations.of(context).orgDashAllow,
                            style: TextStyle(
                              fontSize: context.sp(12),
                              fontWeight: FontWeight.w600,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isLast)
                  const Divider(
                      height: 1,
                      indent: 14,
                      endIndent: 14,
                      color: Color(0xFFEAE7E0)),
              ],
            );
          }),
        ],
      ),
    );
  }

  // ── Setting groups ─────────────────────────────────────────────────────────

  Widget _buildSettingGroups(Color accent, GroupState groupState, int guests) {
    final l10n = AppLocalizations.of(context);
    final groups = [
      (key: 'event',    icon: Icons.event_note_rounded,      title: l10n.orgDashTabEvent,
       subtitle: l10n.orgDashTabEventSub,
       content: _buildEventContent(accent)),
      (key: 'show',     icon: Icons.auto_awesome_rounded,    title: l10n.orgDashTabShow,
       subtitle: l10n.orgDashTabShowSub,
       content: _buildShowContent(accent)),
      (key: 'flow',     icon: Icons.timeline_rounded,        title: l10n.orgDashTabFlow,
       subtitle: l10n.orgDashTabFlowSub,
       content: _buildFlowContent(accent)),
      (key: 'controls', icon: Icons.tune_rounded,            title: l10n.orgDashTabControls,
       subtitle: l10n.orgDashTabControlsSub,
       content: _buildBeatContent(accent)),
      (key: 'audience', icon: Icons.people_rounded,          title: l10n.orgDashTabAudience,
       subtitle: l10n.orgDashTabAudienceSub,
       content: _buildAudienceContent(accent)),
      (key: 'access',   icon: Icons.key_rounded,             title: l10n.orgDashTabAccess,
       subtitle: l10n.orgDashTabAccessSub,
       content: _buildAccessContent(accent)),
      (key: 'status',   icon: Icons.monitor_heart_outlined,  title: l10n.orgDashTabStatus,
       subtitle: l10n.orgDashTabStatusSub,
       content: _buildStatusContent(accent, groupState, guests)),
    ];

    // ── Category detail page ──────────────────────────────────────────────
    if (_activeGroup != null) {
      final g = groups.firstWhere((g) => g.key == _activeGroup);
      return _buildCategoryDetail(
        icon:     g.icon,
        title:    g.title,
        accent:   accent,
        trailing: g.key == 'show' ? _buildNewPresetButton(accent) : null,
        content:  g.content,
      );
    }

    // ── Category list ─────────────────────────────────────────────────────
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          decoration: BoxDecoration(
            color:        Colors.white,
            borderRadius: BorderRadius.circular(context.dp(14)),
            border:       Border.all(color: AppColors.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (int i = 0; i < groups.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: AppColors.border),
                _buildCategoryRow(
                  icon:     groups[i].icon,
                  title:    groups[i].title,
                  subtitle: groups[i].subtitle,
                  accent:   accent,
                  isFirst:  i == 0,
                  isLast:   i == groups.length - 1,
                  onTap:    () => setState(() => _activeGroup = groups[i].key),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNewPresetButton(Color accent) => GestureDetector(
    onTap: _showCreatePresetSheet,
    child: Container(
      padding: EdgeInsets.symmetric(
          horizontal: context.dp(14), vertical: context.dp(8)),
      decoration: BoxDecoration(
        color:        accent,
        borderRadius: BorderRadius.circular(context.dp(10)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.add_rounded, size: context.dp(15), color: Colors.white),
          SizedBox(width: context.dp(5)),
          Text(AppLocalizations.of(context).orgDashNew,
              style: TextStyle(
                  fontSize:   context.sp(13),
                  fontWeight: FontWeight.w600,
                  color:      Colors.white)),
        ],
      ),
    ),
  );

  Widget _buildCategoryRow({
    required IconData    icon,
    required String      title,
    required String      subtitle,
    required Color       accent,
    required bool        isFirst,
    required bool        isLast,
    required VoidCallback onTap,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        top:    isFirst ? Radius.circular(context.dp(14)) : Radius.zero,
        bottom: isLast  ? Radius.circular(context.dp(14)) : Radius.zero,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: context.dp(16), vertical: context.dp(11)),
            child: Row(
              children: [
                Container(
                  width:  context.dp(32),
                  height: context.dp(32),
                  decoration: BoxDecoration(
                    color:        accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(context.dp(9)),
                  ),
                  child: Icon(icon, size: context.dp(17), color: accent),
                ),
                SizedBox(width: context.dp(12)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize:   context.sp(14),
                              fontWeight: FontWeight.w600,
                              color:      AppColors.textPrimary)),
                      Text(subtitle,
                          style: TextStyle(
                              fontSize: context.sp(11),
                              color:    AppColors.textSecondary)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    size: context.dp(18), color: AppColors.textHint),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryDetail({
    required IconData icon,
    required String   title,
    required Color    accent,
    required Widget   content,
    Widget?           trailing,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (trailing != null)
          Align(
            alignment: Alignment.centerRight,
            child: trailing,
          ),
        content,
        SizedBox(height: context.dp(12)),
      ],
    );
  }

  /// Section label — small bold heading above a settings group.
  Widget _sectionLabel(String text) => Padding(
    padding: EdgeInsets.fromLTRB(
        context.dp(4), context.dp(14), 0, context.dp(6)),
    child: Text(
      text,
      style: TextStyle(
        fontSize:    context.sp(11),
        fontWeight:  FontWeight.w700,
        letterSpacing: 0.7,
        color:       AppColors.textSecondary,
      ),
    ),
  );

  Widget _sectionLabelWithAction(String text, Widget action) => Padding(
    padding: EdgeInsets.fromLTRB(
        context.dp(4), context.dp(14), context.dp(4), context.dp(6)),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize:    context.sp(11),
            fontWeight:  FontWeight.w700,
            letterSpacing: 0.7,
            color:       AppColors.textSecondary,
          ),
        ),
        action,
      ],
    ),
  );

  /// White rounded card wrapping a group of setting rows.
  Widget _settingsGroup(Widget child) => Container(
    decoration: BoxDecoration(
      color:        Colors.white,
      borderRadius: BorderRadius.circular(context.dp(14)),
      border:       Border.all(color: AppColors.border),
    ),
    child: child,
  );

  // ── Event content ──────────────────────────────────────────────────────────

  Widget _buildEventContent(Color accent) {
    final l10n = AppLocalizations.of(context);
    final nameChanged = _eventNameController.text.trim() != _name &&
        _eventNameController.text.trim().isNotEmpty;
    final descChanged = _eventDescController.text.trim() != _eventDescription;

    InputDecoration fieldDeco(String hint) => InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(
              horizontal: context.dp(14), vertical: context.dp(13)),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(context.dp(12)),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(context.dp(12)),
            borderSide: const BorderSide(color: AppColors.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(context.dp(12)),
            borderSide: BorderSide(color: accent, width: 1.5),
          ),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Identity: image + name ───────────────────────────────────────────
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Event image placeholder
            GestureDetector(
              onTap: _pickEventImage,
              child: Container(
                width:  context.dp(48),
                height: context.dp(48),
                decoration: BoxDecoration(
                  color:        const Color(0xFFF0EDEA),
                  borderRadius: BorderRadius.circular(context.dp(10)),
                  border:       Border.all(color: AppColors.border),
                ),
                child: _eventImagePath != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(context.dp(10)),
                        child: Image.file(
                          File(_eventImagePath!),
                          fit:    BoxFit.cover,
                          width:  context.dp(48),
                          height: context.dp(48),
                        ),
                      )
                    : Center(
                        child: Icon(Icons.add_a_photo_rounded,
                            size: context.dp(18), color: AppColors.textHint),
                      ),
              ),
            ),
            SizedBox(width: context.dp(12)),
            // Name field
            Expanded(
              child: TextField(
                controller: _eventNameController,
                textCapitalization: TextCapitalization.words,
                maxLength: 40,
                buildCounter: (_, {required currentLength,
                    required isFocused, maxLength}) => null,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _saveEventName(),
                style: TextStyle(
                    fontSize: context.sp(14), color: AppColors.textPrimary),
                decoration: fieldDeco(l10n.groupEventName),
              ),
            ),
          ],
        ),
        if (nameChanged) ...[
          SizedBox(height: context.dp(8)),
          SizedBox(
            width: double.infinity,
            height: context.dp(44),
            child: FilledButton(
              onPressed: _saveEventName,
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(context.dp(10))),
              ),
              child: Text(l10n.orgDashSaveName,
                  style: TextStyle(
                      fontSize:   context.sp(14),
                      fontWeight: FontWeight.w600)),
            ),
          ),
        ],

        // ── Description ─────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionDescription),
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _eventDescController,
              maxLength: 120,
              maxLines: 2,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              buildCounter: (_, {required currentLength,
                  required isFocused, maxLength}) => null,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _saveEventExtras(),
              style: TextStyle(fontSize: context.sp(14), color: AppColors.textPrimary),
              decoration: fieldDeco(l10n.orgDashDescriptionHint),
            ),
            if (descChanged) ...[
              SizedBox(height: context.dp(8)),
              SizedBox(
                width:  double.infinity,
                height: context.dp(44),
                child: FilledButton(
                  onPressed: _saveEventExtras,
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(context.dp(10))),
                  ),
                  child: Text(l10n.orgDashSaveDescription,
                      style: TextStyle(
                          fontSize: context.sp(14), fontWeight: FontWeight.w600)),
                ),
              ),
            ],
          ],
        ),

        // ── Info ────────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionInfo),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Join code
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: _code));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(l10n.orgDashCodeCopied),
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      context.dp(16), context.dp(12), context.dp(16), context.dp(12)),
                  child: Row(
                    children: [
                      Icon(Icons.tag_rounded,
                          size: context.dp(18), color: AppColors.textSecondary),
                      SizedBox(width: context.dp(10)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l10n.orgDashJoinCode,
                                style: TextStyle(
                                  fontSize:   context.sp(13),
                                  fontWeight: FontWeight.w500,
                                  color:      AppColors.textPrimary,
                                )),
                            Text(l10n.orgDashTapToCopy,
                                style: TextStyle(
                                  fontSize: context.sp(11),
                                  color:    AppColors.textSecondary,
                                )),
                          ],
                        ),
                      ),
                      Container(
                        padding: EdgeInsets.symmetric(
                            horizontal: context.dp(10), vertical: context.dp(5)),
                        decoration: BoxDecoration(
                          color:        accent.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(context.dp(8)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_code,
                                style: TextStyle(
                                  fontSize:      context.sp(13),
                                  fontWeight:    FontWeight.w700,
                                  letterSpacing: 2.0,
                                  color:         accent,
                                )),
                            SizedBox(width: context.dp(6)),
                            Icon(Icons.copy_rounded,
                                size: context.dp(12), color: accent),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Reset code
            const Divider(height: 1, color: AppColors.border),
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(14)),
                onTap: _resetEventCode,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      context.dp(16), context.dp(12), context.dp(16), context.dp(12)),
                  child: Row(
                    children: [
                      Icon(Icons.refresh_rounded,
                          size: context.dp(18), color: const Color(0xFFC23B3B)),
                      SizedBox(width: context.dp(10)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l10n.orgDashResetJoinCode,
                                style: TextStyle(
                                  fontSize:   context.sp(13),
                                  fontWeight: FontWeight.w500,
                                  color:      const Color(0xFFC23B3B),
                                )),
                            Text(l10n.orgDashGeneratesNewCode,
                                style: TextStyle(
                                    fontSize: context.sp(11),
                                    color:    AppColors.textSecondary)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: context.dp(18), color: AppColors.textHint),
                    ],
                  ),
                ),
              ),
            ),
          ],
        )),
      ],
    );
  }

  Widget _buildAccessContent(Color accent) {
    final l10n = AppLocalizations.of(context);
    final isLive = _phase == EventPhase.live;
    return Opacity(
      opacity: isLive ? 0.45 : 1.0,
      child: IgnorePointer(
        ignoring: isLive,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Visibility ─────────────────────────────────────────────────
            _sectionLabel(l10n.orgDashSectionVisibility),
            _settingsGroup(_ToggleRow(
              icon: Icons.public_rounded, title: l10n.orgDashPublicEvent,
              subtitle: l10n.orgDashPublicEventSub,
              value: _isPublic,
              onChanged: (v) { setState(() => _isPublic = v); _saveAccessSettings(); }, accent: accent,
            )),

            // ── Entry ──────────────────────────────────────────────────────
            _sectionLabel(l10n.orgDashSectionEntry),
            _settingsGroup(Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ToggleRow(
                  icon: Icons.lock_outline_rounded, title: l10n.orgDashLockEvent,
                  subtitle: l10n.orgDashLockEventSub,
                  value: _isLocked,
                  onChanged: (v) { setState(() => _isLocked = v); _saveAccessSettings(); }, accent: accent,
                ),
                if (_isLocked) ...[
                  const Divider(height: 1, color: AppColors.border),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                        context.dp(16), context.dp(12),
                        context.dp(16), context.dp(12)),
                    child: TextField(
                      controller: _lockPinController,
                      keyboardType: TextInputType.number,
                      maxLength: 8,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      onChanged: (_) => _saveAccessSettings(),
                      decoration: InputDecoration(
                        labelText: 'PIN',
                        prefixIcon: Icon(Icons.pin_outlined, size: context.dp(18)),
                        counterText: '',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(context.dp(12)),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(context.dp(12)),
                          borderSide: const BorderSide(color: AppColors.border),
                        ),
                        contentPadding: EdgeInsets.symmetric(
                            horizontal: context.dp(14), vertical: context.dp(12)),
                      ),
                    ),
                  ),
                ],
                const Divider(height: 1, color: AppColors.border),
                _ToggleRow(
                  icon: Icons.qr_code_rounded, title: l10n.orgDashQrOnly,
                  subtitle: l10n.orgDashQrOnlySub,
                  value: !_allowCodeJoin,
                  onChanged: (v) { setState(() => _allowCodeJoin = !v); _saveAccessSettings(); }, accent: accent,
                ),
              ],
            )),

            // ── Rules ──────────────────────────────────────────────────────
            _sectionLabel(l10n.orgDashSectionRules),
            _settingsGroup(Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ToggleRow(
                  icon: Icons.replay_rounded, title: l10n.orgDashAllowRejoin,
                  subtitle: l10n.orgDashAllowRejoinSub,
                  value: _allowRejoin,
                  onChanged: (v) { setState(() => _allowRejoin = v); _saveAccessSettings(); }, accent: accent,
                ),
                const Divider(height: 1, color: AppColors.border),
                _ToggleRow(
                  icon: Icons.timer_off_rounded, title: l10n.orgDashAutoKick,
                  subtitle: l10n.orgDashAutoKickSub(_autoKickMinutes),
                  value: _autoKickIdle,
                  onChanged: (v) { setState(() => _autoKickIdle = v); _saveAccessSettings(); }, accent: accent,
                ),
                if (_autoKickIdle) ...[
                  const Divider(height: 1, color: AppColors.border),
                  _StepperRow(
                    icon: Icons.hourglass_bottom_rounded, title: l10n.orgDashIdleTimeout,
                    subtitle: l10n.orgDashIdleTimeoutSub,
                    value: _autoKickMinutes, min: 2, max: 30, step: 1,
                    onChanged: (v) { setState(() => _autoKickMinutes = v); _saveAccessSettings(); }, accent: accent,
                  ),
                ],
              ],
            )),
          ],
        ),
      ),
    );
  }

  Widget _buildAudienceContent(Color accent) {
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Joining ──────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionJoining),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ToggleRow(
              icon: Icons.how_to_reg_rounded, title: l10n.orgDashApproveGuests,
              subtitle: l10n.orgDashApproveGuestsSub,
              value: _requireApproval,
              onChanged: (v) { setState(() => _requireApproval = v); _saveAccessSettings(); },
              accent: accent,
            ),
            const Divider(height: 1, color: AppColors.border),
            _ToggleRow(
              icon: Icons.login_rounded, title: l10n.orgDashLateJoin,
              subtitle: l10n.orgDashLateJoinSub,
              value: _allowLateJoin,
              onChanged: (v) { setState(() => _allowLateJoin = v); _saveAccessSettings(); },
              accent: accent,
            ),
          ],
        )),

        // ── Permissions ──────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionPermissions),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ToggleRow(
              icon: Icons.emoji_emotions_outlined, title: l10n.orgDashGuestReactions,
              subtitle: l10n.orgDashGuestReactionsSub,
              value: _allowReactions,
              onChanged: (v) { setState(() => _allowReactions = v); _saveAudienceSettings(); },
              accent: accent,
            ),
            const Divider(height: 1, color: AppColors.border),
            _ToggleRow(
              icon: Icons.people_alt_outlined, title: l10n.orgDashGuestEffects,
              subtitle: l10n.orgDashGuestEffectsSub,
              value: _allowGuestEffects,
              onChanged: (v) {
                setState(() => _allowGuestEffects = v);
                _saveAudienceSettings();
                if (_isHosting) _sendSettingsSync();
              },
              accent: accent,
            ),
          ],
        )),

        // ── Capacity ─────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionCapacity),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _StepperRow(
              icon: Icons.people_outline_rounded, title: l10n.orgDashMaxGuests,
              subtitle: _envResult != null
                  ? l10n.orgDashMaxGuestsRecommended(_envResult!.recommendedMaxGuests)
                  : l10n.orgDashMaxGuestsSub,
              value: _maxGuests, min: 10, max: 500, step: 10,
              onChanged: (v) { setState(() => _maxGuests = v); _saveAccessSettings(); }, accent: accent,
              trailingHint: _envResult != null && _maxGuests != _envResult!.recommendedMaxGuests
                  ? l10n.orgDashSuggest(_envResult!.recommendedMaxGuests)
                  : null,
              onTrailingHintTap: _envResult != null
                  ? () { setState(() => _maxGuests = _envResult!.recommendedMaxGuests); _saveAccessSettings(); }
                  : null,
            ),
            const Divider(height: 1, color: AppColors.border),
            _ToggleRow(
              icon: Icons.notifications_active_outlined, title: l10n.orgDashCapacityWarning,
              subtitle: l10n.orgDashCapacityWarningSub,
              value: _capacityWarning,
              onChanged: (v) { setState(() => _capacityWarning = v); _saveAccessSettings(); }, accent: accent,
            ),
          ],
        )),

        // ── Safety ───────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionSafety),
        _settingsGroup(_ToggleRow(
          icon: Icons.warning_amber_rounded, title: l10n.orgDashFlashWarning,
          subtitle: l10n.orgDashFlashWarningSub,
          value: _flashWarning,
          onChanged: (v) { setState(() => _flashWarning = v); _saveAudienceSettings(); },
          accent: accent,
        )),
      ],
    );
  }

  Widget _buildInteractionsSection(Color accent) {
    if (_savedInteractions.isEmpty) return const SizedBox.shrink();

    Widget interactionRow(AudienceInteraction item, bool isFirst) {
      final isActivePoll = item.type == AudienceInteractionType.poll &&
          item.id == _activePollId;
      final isPinned = item.pinned;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isFirst) const Divider(height: 1, color: AppColors.border),
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(14), context.dp(12),
                context.dp(12), context.dp(12)),
            child: Row(
              children: [
                Container(
                  width:  context.dp(32),
                  height: context.dp(32),
                  decoration: BoxDecoration(
                    color:        const Color(0xFFF0EDE8),
                    borderRadius: BorderRadius.circular(context.dp(8)),
                  ),
                  child: Icon(_interactionIcon(item.type),
                      size: context.dp(16), color: AppColors.textSecondary),
                ),
                SizedBox(width: context.dp(10)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.type == AudienceInteractionType.message
                            ? (item.body.isEmpty ? '(no message)' : item.body)
                            : (item.title.isEmpty ? '(no title)' : item.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize:   context.sp(13),
                          fontWeight: FontWeight.w600,
                          color:      AppColors.textPrimary,
                        ),
                      ),
                      if (item.type == AudienceInteractionType.poll)
                        Text('${item.options.length} options',
                            style: TextStyle(
                              fontSize: context.sp(11),
                              color:    AppColors.textSecondary,
                            )),
                    ],
                  ),
                ),
                if (isActivePoll)
                  Container(
                    margin: EdgeInsets.only(right: context.dp(8)),
                    padding: EdgeInsets.symmetric(
                        horizontal: context.dp(7), vertical: context.dp(3)),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(AppLocalizations.of(context).orgDashLive,
                        style: TextStyle(
                          fontSize:   context.sp(10),
                          fontWeight: FontWeight.w700,
                          color:      accent,
                        )),
                  ),
                GestureDetector(
                  onTap: () => _togglePinInteraction(item.id),
                  child: Icon(
                    isPinned ? Icons.star_rounded : Icons.star_border_rounded,
                    size:  context.dp(18),
                    color: isPinned ? accent : AppColors.textHint,
                  ),
                ),
                SizedBox(width: context.dp(10)),
                GestureDetector(
                  onTap: () => _showInteractionOptionsMenu(accent, item),
                  child: Icon(Icons.more_horiz_rounded,
                      size: context.dp(18), color: AppColors.textHint),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return _settingsGroup(Column(
      mainAxisSize: MainAxisSize.min,
      children: _savedInteractions.asMap().entries
          .map((e) => interactionRow(e.value, e.key == 0))
          .toList(),
    ));
  }

  IconData _interactionIcon(AudienceInteractionType type) => switch (type) {
    AudienceInteractionType.raffle  => Icons.casino_outlined,
    AudienceInteractionType.message => Icons.chat_bubble_outline_rounded,
    AudienceInteractionType.poll    => Icons.poll_outlined,
  };

  /// Opens the create/edit sheet (manage mode — no Send button).
  void _showInteractionSheet(Color accent, {AudienceInteraction? initial}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF2EDE3),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _InteractionEditSheet(
        accent:  accent,
        initial: initial,
        // onSend intentionally omitted — settings is manage-only
        onSave: (item) {
          Navigator.pop(ctx);
          if (initial != null) {
            // update existing
            final updated = _savedInteractions
                .map((i) => i.id == item.id ? item : i)
                .toList();
            setState(() => _savedInteractions = updated);
            AudienceInteractionStore.save(widget.orgEvent.id, updated);
          } else {
            _saveInteraction(item);
          }
        },
      ),
    );
  }

  /// Three-dots context menu for an interaction row.
  void _showInteractionOptionsMenu(Color accent, AudienceInteraction item) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
              context.dp(16), context.dp(12),
              context.dp(16), context.dp(8)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: context.dp(36), height: context.dp(4),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              SizedBox(height: context.dp(12)),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(AppLocalizations.of(context).orgDashEdit),
                onTap: () {
                  Navigator.pop(ctx);
                  _showInteractionSheet(accent, initial: item);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded,
                    color: Colors.redAccent),
                title: Text(AppLocalizations.of(context).orgDelete,
                    style: const TextStyle(color: Colors.redAccent)),
                onTap: () {
                  Navigator.pop(ctx);
                  _deleteInteraction(item.id);
                },
              ),
              SizedBox(height: context.dp(4)),
            ],
          ),
        ),
      ),
    );
  }

  /// Dashboard quick-fire: shows send sheet (with winner picker for raffle).
  void _quickSendInteraction(Color accent, AudienceInteraction item) {
    final guests = (ref.read(groupControllerProvider).memberCount - 1).clamp(0, 9999);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF2EDE3),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => _InteractionSendSheet(
        item:      item,
        accent:    accent,
        guests:    guests,
        pollVotes: item.id == _activePollId ? _pollVotes : {},
        onSend: (winner) {
          Navigator.pop(ctx);
          _sendInteraction(item, raffleWinner: winner);
        },
        onEdit: () {
          Navigator.pop(ctx);
          _showInteractionSheet(accent, initial: item);
        },
      ),
    );
  }

  Widget _buildBeatContent(Color accent) {
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Mode ──────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionMode),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ToggleRow(
              icon: Icons.touch_app_outlined, title: l10n.orgDashManualBeat,
              subtitle: l10n.orgDashManualBeatSub,
              value: _manualBeatMode,
              onChanged: (v) async {
                if (v) {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: AppColors.surface,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20)),
                      title: Text(l10n.orgDashManualBeatTitle),
                      content: Text(l10n.orgDashManualBeatBody),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(l10n.actionCancel),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(l10n.orgDashEnable),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true) return;
                }
                setState(() => _manualBeatMode = v);
                _saveControlsSettings();
              },
              accent: accent,
            ),
            if (_isHosting && _manualBeatMode) ...[
              const Divider(height: 1, color: AppColors.border),
              Padding(
                padding: EdgeInsets.fromLTRB(
                    context.dp(16), context.dp(12), context.dp(16), context.dp(12)),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _showBeatPad,
                    icon:  Icon(Icons.radio_button_checked_rounded,
                        size: context.dp(16)),
                    label: Text(l10n.orgDashOpenBeatPad),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      minimumSize: Size(0, context.dp(44)),
                    ),
                  ),
                ),
              ),
            ],
            if (!_manualBeatMode) ...[
              const Divider(height: 1, color: AppColors.border),
              Padding(
                padding: EdgeInsets.fromLTRB(
                    context.dp(16), context.dp(12), context.dp(16), context.dp(12)),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome_rounded,
                        size: context.dp(18), color: AppColors.textSecondary),
                    SizedBox(width: context.dp(10)),
                    Expanded(
                      child: Text(l10n.orgDashAutomaticBeat,
                          style: TextStyle(
                              fontSize: context.sp(13),
                              color:    AppColors.textSecondary)),
                    ),
                  ],
                ),
              ),
            ],
            const Divider(height: 1, color: AppColors.border),
            _ToggleRow(
              icon: Icons.flash_on_rounded, title: l10n.orgDashStrobeMode,
              subtitle: l10n.orgDashStrobeModeSub,
              value: _strobeMode,
              onChanged: (v) async {
                if (v) {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      backgroundColor: AppColors.surface,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20)),
                      title: Text(l10n.orgDashStrobeMode),
                      content: Text(l10n.orgDashStrobeBody),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: Text(l10n.actionCancel),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFFC23B3B)),
                          onPressed: () => Navigator.pop(ctx, true),
                          child: Text(l10n.orgDashEnableStrobe),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true) return;
                }
                setState(() => _strobeMode = v);
                _saveControlsSettings();
                if (v && _isHosting) {
                  _startStrobeTimer();
                } else {
                  _stopStrobeTimer();
                }
              },
              accent: accent,
            ),
            if (_strobeMode) ...[
              const Divider(height: 1, color: AppColors.border),
              _StepperRow(
                icon: Icons.timer_rounded, title: l10n.orgDashStrobeRate,
                subtitle: l10n.orgDashStrobeRateSub(_strobeHz),
                value: _strobeHz, min: 1, max: 20, step: 1,
                onChanged: (v) {
                  setState(() => _strobeHz = v);
                  _saveControlsSettings();
                  if (_isHosting && _strobeMode) _startStrobeTimer();
                },
                accent: accent,
              ),
            ],
          ],
        )),

        // ── Interactions ──────────────────────────────────────────────────
        _sectionLabelWithAction(
          l10n.orgDashSectionInteractions,
          GestureDetector(
            onTap: () => _showInteractionSheet(accent),
            child: Container(
              padding: EdgeInsets.symmetric(
                  horizontal: context.dp(14), vertical: context.dp(8)),
              decoration: BoxDecoration(
                color:        accent,
                borderRadius: BorderRadius.circular(context.dp(10)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, size: context.dp(15), color: Colors.white),
                  SizedBox(width: context.dp(5)),
                  Text(AppLocalizations.of(context).orgDashNew,
                      style: TextStyle(
                        fontSize:   context.sp(13),
                        fontWeight: FontWeight.w600,
                        color:      Colors.white,
                      )),
                ],
              ),
            ),
          ),
        ),
        _buildInteractionsSection(accent),
      ],
    );
  }


  // ── Flow group ─────────────────────────────────────────────────────────────

  Widget _buildFlowContent(Color accent) {
    final l10n = AppLocalizations.of(context);
    Widget timeUnit(int value, int max, void Function(int) onChange) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () => onChange((value + 1) % (max + 1)),
            child: Icon(Icons.keyboard_arrow_up_rounded,
                size: context.dp(20), color: accent),
          ),
          Container(
            width:   context.dp(36),
            padding: EdgeInsets.symmetric(vertical: context.dp(4)),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              value.toString().padLeft(2, '0'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize:     context.sp(20),
                fontWeight:   FontWeight.w700,
                color:        AppColors.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          GestureDetector(
            onTap: () => onChange((value - 1 + max + 1) % (max + 1)),
            child: Icon(Icons.keyboard_arrow_down_rounded,
                size: context.dp(20), color: accent),
          ),
        ],
      );
    }

    final nextHour = () {
      final now = DateTime.now();
      return now.minute == 0 && now.second == 0 ? now.hour : (now.hour + 1) % 24;
    }();
    final h = _scheduledTime?.hour   ?? nextHour;
    final m = _scheduledTime?.minute ?? 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [

        // ── Start ─────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionStart),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                  context.dp(16), context.dp(12), context.dp(12), context.dp(12)),
              child: Row(
                children: [
                  Icon(Icons.schedule_rounded,
                      size: context.dp(18), color: AppColors.textSecondary),
                  SizedBox(width: context.dp(10)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(l10n.orgDashScheduledStart,
                            style: TextStyle(fontSize: context.sp(13),
                                fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
                        Text(_startMode == 0
                                ? l10n.orgDashStartsImmediately
                                : l10n.orgDashStartsScheduled,
                            style: TextStyle(fontSize: context.sp(11),
                                color: AppColors.textSecondary)),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      final next = _startMode == 0 ? 1 : 0;
                      setState(() {
                        _startMode = next;
                        if (next == 1 && _scheduledTime == null) {
                          final now = DateTime.now();
                          final rounded = now.minute == 0 && now.second == 0
                              ? now
                              : DateTime(now.year, now.month, now.day, now.hour + 1);
                          _scheduledTime = TimeOfDay(hour: rounded.hour % 24, minute: 0);
                        }
                      });
                      if (next == 0) _cancelCountdownTimer();
                      _saveFlowSettings();
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: EdgeInsets.symmetric(
                          horizontal: context.dp(10), vertical: context.dp(5)),
                      decoration: BoxDecoration(
                        color: _startMode == 1 ? Colors.white : accent,
                        borderRadius: BorderRadius.circular(7),
                        border: _startMode == 1
                            ? Border.all(color: accent, width: 1.5)
                            : null,
                      ),
                      child: Text(l10n.orgDashScheduled,
                          style: TextStyle(
                              fontSize: context.sp(12),
                              fontWeight: FontWeight.w600,
                              color: _startMode == 1 ? accent : Colors.white)),
                    ),
                  ),
                ],
              ),
            ),
            if (_startMode == 1)
              Padding(
                padding: EdgeInsets.fromLTRB(
                    context.dp(16), context.dp(2), context.dp(16), context.dp(8)),
                child: Container(
                  decoration: BoxDecoration(
                    color:        accent.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                    border:       Border.all(color: accent.withValues(alpha: 0.2)),
                  ),
                  padding: EdgeInsets.symmetric(
                      horizontal: context.dp(12), vertical: context.dp(10)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          timeUnit(h, 23, (v) {
                            setState(() => _scheduledTime = TimeOfDay(hour: v, minute: m));
                            _startCountdownTimer();
                            _saveFlowSettings();
                          }),
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: context.dp(6)),
                            child: Text(':',
                                style: TextStyle(fontSize: context.sp(22),
                                    fontWeight: FontWeight.w700,
                                    color:      AppColors.textPrimary)),
                          ),
                          timeUnit(m, 59, (v) {
                            setState(() => _scheduledTime = TimeOfDay(hour: h, minute: v));
                            _startCountdownTimer();
                            _saveFlowSettings();
                          }),
                        ],
                      ),
                      SizedBox(height: context.dp(6)),
                      Text(l10n.orgDashKeepAppOpen,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: context.sp(11),
                              color:    AppColors.textSecondary)),
                    ],
                  ),
                ),
              ),
          ],
        )),

        // ── Screens ────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionScreens),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildScreenSettingRow(
              accent: accent, icon: Icons.play_circle_outline_rounded,
              title: l10n.orgDashStartingScreen, subtitle: l10n.orgDashStartingScreenSub,
              imagePath: _startScreenImage,
              onChoose: () => _showScreenSheet(accent: accent,
                title: l10n.orgDashStartingScreen, subtitle: l10n.orgDashStartingScreenSub,
                onChoose: () => setState(() => _startScreenImage = null)),
            ),
            const Divider(height: 1, color: AppColors.border),
            _buildScreenSettingRow(
              accent: accent, icon: Icons.hourglass_empty_rounded,
              title: l10n.orgDashIntermission, subtitle: l10n.orgDashIntermissionSub,
              imagePath: _holdScreenImage,
              onChoose: () => _showScreenSheet(accent: accent,
                title: l10n.orgDashIntermission, subtitle: l10n.orgDashIntermissionSub,
                onChoose: () => setState(() => _holdScreenImage = null)),
            ),
            const Divider(height: 1, color: AppColors.border),
            _buildScreenSettingRow(
              accent: accent, icon: Icons.flag_rounded,
              title: l10n.orgDashEndingScreen, subtitle: l10n.orgDashEndingScreenSub,
              imagePath: _endScreenImage,
              onChoose: () => _showScreenSheet(accent: accent,
                title: l10n.orgDashEndingScreen, subtitle: l10n.orgDashEndingScreenSub,
                onChoose: () => setState(() => _endScreenImage = null)),
            ),
          ],
        )),
      ],
    );
  }

  Widget _buildScreenSettingRow({
    required Color accent,
    required IconData icon,
    required String title,
    required String subtitle,
    required String? imagePath,
    required VoidCallback onChoose,
  }) {
    return GestureDetector(
      onTap: onChoose,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            context.dp(16), context.dp(12), context.dp(12), context.dp(12)),
        child: Row(
          children: [
            Icon(icon, size: context.dp(18), color: AppColors.textSecondary),
            SizedBox(width: context.dp(10)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: context.sp(13),
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary)),
                  Text(subtitle,
                      style: TextStyle(
                          fontSize: context.sp(11),
                          color: AppColors.textSecondary)),
                ],
              ),
            ),
            if (imagePath != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  width: context.dp(40),
                  height: context.dp(40),
                  color: const Color(0xFF1A1A1A),
                  child: const Icon(Icons.image_rounded,
                      size: 18, color: Color(0xFF666666)),
                ),
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(AppLocalizations.of(context).orgDashChoose,
                      style: TextStyle(
                          fontSize: context.sp(12),
                          fontWeight: FontWeight.w600,
                          color: accent)),
                  SizedBox(width: context.dp(2)),
                  Icon(Icons.arrow_forward_ios_rounded,
                      size: context.dp(11), color: accent),
                ],
              ),
          ],
        ),
      ),
    );
  }

  // ── Screen image sheet ─────────────────────────────────────────────────────

  void _showScreenSheet({
    required Color accent,
    required String title,
    required String subtitle,
    required VoidCallback onChoose,
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: EdgeInsets.fromLTRB(
              context.dp(20), context.dp(16), context.dp(20), context.dp(32)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // handle
              Container(
                width: context.dp(36), height: context.dp(4),
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              SizedBox(height: context.dp(16)),
              Text(title,
                  style: TextStyle(fontSize: context.sp(15),
                      fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
              SizedBox(height: context.dp(4)),
              Text(subtitle,
                  style: TextStyle(fontSize: context.sp(12),
                      color: AppColors.textSecondary)),
              SizedBox(height: context.dp(20)),

              // ── Phone preview mockup ───────────────────────────────────
              Container(
                width: context.dp(120),
                height: context.dp(200),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A0A0A),
                  borderRadius: BorderRadius.circular(context.dp(16)),
                  border: Border.all(color: const Color(0xFF2A2A2A), width: 2),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(context.dp(14)),
                  child: _WaitingPreviewAnim(
                      effect: 1,
                      eventName: _name),
                ),
              ),
              SizedBox(height: context.dp(20)),

              // ── Import image button ────────────────────────────────────
              GestureDetector(
                onTap: () {
                  // TODO: image_picker integration
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(AppLocalizations.of(context).orgDashImageImportSoon)),
                  );
                },
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(vertical: context.dp(12)),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.image_outlined,
                          size: context.dp(16),
                          color: AppColors.textSecondary),
                      SizedBox(width: context.dp(8)),
                      Text(AppLocalizations.of(context).orgDashChooseImage,
                          style: TextStyle(
                              fontSize: context.sp(13),
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary)),
                    ],
                  ),
                ),
              ),
              SizedBox(height: context.dp(6)),
              Text(AppLocalizations.of(context).orgDashLogoHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: context.sp(11), color: AppColors.textHint)),
            ],
          ),
        );
      },
    );
  }

  // ── Status group ───────────────────────────────────────────────────────────

  Widget _buildStatusContent(Color accent, GroupState groupState, int guests) {
    final l10n     = AppLocalizations.of(context);
    final a        = _lastAudio;
    final bpm      = a?.bpm;
    final isActive = _phase != EventPhase.idle;
    final nowMs    = DateTime.now().millisecondsSinceEpoch;
    final duration = _hostingStartedAt != null
        ? DateTime.now().difference(_hostingStartedAt!)
        : null;

    const ok   = Color(0xFF1A8745);
    const warn = Color(0xFFFF9800);
    const bad  = Color(0xFFC23B3B);

    String fmtDuration(Duration d) {
      final h = d.inHours;
      final m = d.inMinutes.remainder(60);
      final s = d.inSeconds.remainder(60);
      if (h > 0) return '${h}h ${m}m';
      if (m > 0) return '${m}m ${s.toString().padLeft(2, '0')}s';
      return '${s}s';
    }

    String capitalize(String s) =>
        s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

    final phaseColor = switch (_phase) {
      EventPhase.idle                         => AppColors.textSecondary,
      EventPhase.testing || EventPhase.warmup => warn,
      EventPhase.live                         => ok,
    };
    final phaseLabel = switch (_phase) {
      EventPhase.idle                         => l10n.orgDashPhaseOffline,
      EventPhase.testing || EventPhase.warmup => l10n.orgDashStarting,
      EventPhase.live                         => l10n.orgDashLive,
    };

    // ── derived audio values ──────────────────────────────────────────────────
    final energy  = a?.energyLevel   ?? 0.0;
    final conf    = a?.bpmConfidence ?? 0.0;
    final bright  = a?.spectralCentroid ?? 0.0;
    final ioi     = a?.onsetBufferCount ?? 0;

    Color energyColor() {
      if (!isActive || energy == 0) return AppColors.textHint;
      if (energy < 0.08 || energy > 0.92) return warn;
      return ok;
    }
    Color confColor() {
      if (!isActive || conf == 0) return AppColors.textHint;
      if (conf < 0.40) return bad;
      if (conf < 0.65) return warn;
      return ok;
    }

    // ── sync / audio age ─────────────────────────────────────────────────────
    final syncAgeMs  = isActive && _lastSyncMs > 0 ? nowMs - _lastSyncMs : -1;
    final audioAgeMs = isActive && (a?.raw.timestamp ?? 0) > 0
        ? nowMs - a!.raw.timestamp : -1;

    String fmtAge(int ms) =>
        ms < 0 ? '–' : ms < 1000 ? '$ms ms' : '${(ms / 1000).toStringAsFixed(1)} s';
    Color ageColor(int ms, int okMs, int warnMs) {
      if (ms < 0) return AppColors.textHint;
      if (ms < okMs)   return ok;
      if (ms < warnMs) return warn;
      return bad;
    }

    // ── row builders ─────────────────────────────────────────────────────────
    Widget infoRow(IconData icon, String label, String value,
        {Color? valueColor, double? barValue, Color? barColor}) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(16), context.dp(11), context.dp(16), context.dp(11)),
            child: Row(
              children: [
                Icon(icon, size: context.dp(16), color: AppColors.textSecondary),
                SizedBox(width: context.dp(10)),
                Expanded(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: context.sp(12),
                          color: AppColors.textSecondary)),
                ),
                Text(value,
                    style: TextStyle(
                        fontSize:   context.sp(13),
                        fontWeight: FontWeight.w600,
                        color:      valueColor ?? AppColors.textPrimary)),
              ],
            ),
          ),
          if (barValue != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                  context.dp(42), 0, context.dp(16), context.dp(6)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value:           barValue.clamp(0.0, 1.0),
                  backgroundColor: AppColors.border,
                  color:           barColor ?? accent,
                  minHeight:       3,
                ),
              ),
            ),
        ],
      );
    }

    Widget divider() => const Divider(height: 1, color: AppColors.border);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [

        // ── EVENT ─────────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionEvent),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            infoRow(Icons.lens_rounded,    l10n.orgDashPhase,   phaseLabel, valueColor: phaseColor),
            divider(),
            infoRow(Icons.people_rounded,  l10n.orgDashGuests,  isActive ? '$guests / $_maxGuests' : '–',
                barValue: isActive && _maxGuests > 0 ? guests / _maxGuests : null,
                barColor: accent),
            if (isActive) ...[
              divider(),
              infoRow(Icons.timer_outlined, l10n.orgDashDuration,
                  duration != null ? fmtDuration(duration) : '–'),
              divider(),
              infoRow(Icons.auto_awesome_rounded, l10n.orgDashEffect,
                  capitalize(_effect.name)),
              divider(),
              infoRow(Icons.palette_outlined, l10n.orgDashPalette,
                  capitalize(_palette.name)),
            ],
          ],
        )),

        // ── AUDIO ─────────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionAudio),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            infoRow(Icons.graphic_eq_rounded, 'BPM',
                bpm != null && bpm > 0 ? '${bpm.round()}' : '–'),
            divider(),
            infoRow(Icons.bolt_rounded, l10n.orgDashEnergy,
                isActive && energy > 0 ? '${(energy * 100).round()} %' : '–',
                valueColor: energyColor(),
                barValue:   isActive ? energy : null,
                barColor:   energyColor()),
            divider(),
            infoRow(Icons.track_changes_rounded, l10n.orgDashBpmConfidence,
                isActive && conf > 0 ? '${(conf * 100).round()} %' : '–',
                valueColor: confColor(),
                barValue:   isActive ? conf : null,
                barColor:   confColor()),
            divider(),
            infoRow(Icons.wb_sunny_outlined, l10n.orgDashBrightness,
                isActive && bright > 0 ? '${(bright * 100).round()} %' : '–'),
            divider(),
            infoRow(Icons.timeline_rounded, l10n.orgDashIoiBuffer,
                isActive ? '$ioi / 24' : '–',
                barValue: isActive ? ioi / 24 : null,
                barColor: ioi >= 12 ? ok : ioi >= 6 ? warn : bad),
          ],
        )),

        // ── SIGNAL ────────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionSignal),
        _settingsGroup(Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Transport technology
            infoRow(Icons.wifi_rounded, l10n.orgDashTransport, () {
              if (_envResult == null) return l10n.orgDashNotChecked;
              if (_envResult!.nanAvailable && _envResult!.wifiOk) {
                return 'Wi-Fi Aware + WiFi';
              }
              if (_envResult!.nanAvailable) return 'Wi-Fi Aware (NAN)';
              if (_envResult!.wifiOk) return 'WiFi / UDP';
              return 'No transport';
            }(),
                valueColor: _envResult == null
                    ? AppColors.textHint
                    : _envResult!.canStart ? ok : bad),
            if (isActive) ...[
              divider(),
              infoRow(Icons.send_rounded, l10n.orgDashSyncAge,
                  fmtAge(syncAgeMs),
                  valueColor: ageColor(syncAgeMs, 100, 300)),
              divider(),
              infoRow(Icons.mic_none_rounded, l10n.orgDashAudioLag,
                  fmtAge(audioAgeMs),
                  valueColor: ageColor(audioAgeMs, 80, 200)),
              divider(),
              infoRow(Icons.speed_rounded, l10n.orgDashLatency,
                  '${groupState.latencyMs.round()} ms',
                  valueColor: ageColor(
                      groupState.latencyMs.round(), 50, 150)),
            ],
            divider(),
            // Manual signal check button
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _showSignalCheckSheet,
                borderRadius: BorderRadius.vertical(
                    bottom: Radius.circular(context.dp(14))),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      context.dp(16), context.dp(12),
                      context.dp(12), context.dp(12)),
                  child: Row(
                    children: [
                      Icon(Icons.radar_rounded,
                          size: context.dp(16), color: accent),
                      SizedBox(width: context.dp(10)),
                      Expanded(
                        child: Text(l10n.orgDashRunSignalCheck,
                            style: TextStyle(
                              fontSize:   context.sp(13),
                              fontWeight: FontWeight.w600,
                              color:      accent,
                            )),
                      ),
                      Icon(Icons.chevron_right_rounded,
                          size: context.dp(16),
                          color: AppColors.textSecondary),
                    ],
                  ),
                ),
              ),
            ),
          ],
        )),

        // ── DISPLAY ───────────────────────────────────────────────────────────
        _sectionLabel(l10n.orgDashSectionDisplay),
        _settingsGroup(_ToggleRow(
          icon:     Icons.bar_chart_rounded,
          title:    l10n.orgDashLiveStatsBar,
          subtitle: l10n.orgDashLiveStatsBarSub,
          value:    _showLiveStats,
          onChanged: (v) { setState(() => _showLiveStats = v); _saveControlsSettings(); },
          accent:   accent,
        )),
      ],
    );
  }

  // ── Show group ─────────────────────────────────────────────────────────────

  Widget _buildShowContent(Color accent) {
    final l10n = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionLabel(l10n.orgDashSectionPresets),
        if (_presets.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(
                horizontal: context.dp(4), vertical: context.dp(8)),
            child: Text(
              l10n.orgDashNoPresets,
              style: TextStyle(
                  fontSize: context.sp(12),
                  color:    AppColors.textSecondary),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount:   4,
              crossAxisSpacing: context.dp(6),
              mainAxisSpacing:  context.dp(6),
              childAspectRatio: 1.75,
            ),
            itemCount: _presets.length,
            itemBuilder: (_, i) {
              final preset   = _presets[i];
              final isActive = preset.palette == _palette &&
                  preset.effect == _effect;
              return _buildMiniPresetCard(preset, isActive, accent,
                  showStar: true);
            },
          ),

      ],
    );
  }

  // ── Bottom bar ─────────────────────────────────────────────────────────────

  Widget _buildIdleBar(Color accent) {
    final l10n = AppLocalizations.of(context);
    final cd = _scheduledCountdown;
    final hasSchedule = _startMode == 1 && _scheduledTime != null;

    String fmtCd(Duration d) {
      final h = d.inHours;
      final m = d.inMinutes.remainder(60);
      final s = d.inSeconds.remainder(60);
      if (h > 0) return '${h}h ${m.toString().padLeft(2,'0')}m ${s.toString().padLeft(2,'0')}s';
      if (m > 0) return '${m}m ${s.toString().padLeft(2,'0')}s';
      return '${s}s';
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hasSchedule && cd != null)
          Padding(
            padding: EdgeInsets.only(bottom: context.dp(8)),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                  horizontal: context.dp(14), vertical: context.dp(8)),
              decoration: BoxDecoration(
                color:        accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border:       Border.all(color: accent.withValues(alpha: 0.2)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.timer_outlined,
                      size: context.dp(14), color: accent),
                  SizedBox(width: context.dp(6)),
                  Text(
                    l10n.orgDashStartsIn(fmtCd(cd)),
                    style: TextStyle(
                      fontSize:   context.sp(13),
                      fontWeight: FontWeight.w600,
                      color:      accent,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        Row(
          children: [
            SizedBox(
              width:  context.dp(52),
              height: context.dp(52),
              child: OutlinedButton(
                onPressed: _showShareSheet,
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFDDD8D0)),
                  foregroundColor: AppColors.textSecondary,
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Icon(Icons.qr_code_rounded, size: context.dp(22)),
              ),
            ),
            SizedBox(width: context.dp(10)),
            Expanded(
              child: SizedBox(
                height: context.dp(52),
                child: FilledButton.icon(
                  onPressed: _showEnvCheckSheet,
                  icon: Icon(
                    hasSchedule
                        ? Icons.schedule_rounded
                        : Icons.rocket_launch_rounded,
                    size: context.dp(18),
                  ),
                  label: Text(hasSchedule
                      ? l10n.orgDashScheduleEvent
                      : l10n.orgDashStartEvent),
                  style: FilledButton.styleFrom(backgroundColor: accent),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBottomBar(int guests, Color accent) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(8), context.dp(16), context.dp(20)),
      child: switch (_phase) {

        // ── IDLE ──────────────────────────────────────────────────────────────
        EventPhase.idle => _buildIdleBar(accent),

        // testing phase falls back to idle UI (sheet is shown separately)
        EventPhase.testing => const SizedBox.shrink(),

        // ── WARMUP ────────────────────────────────────────────────────────────
        EventPhase.warmup => Row(
          children: [
            SizedBox(
              height: context.dp(52),
              child: OutlinedButton.icon(
                onPressed: _showStopEventDialog,
                icon:  Icon(Icons.stop_rounded, size: context.dp(17)),
                label: Text(AppLocalizations.of(context).orgDashStopEvent),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFC23B3B)),
                  foregroundColor: const Color(0xFFC23B3B),
                  padding: EdgeInsets.symmetric(
                      horizontal: context.dp(16)),
                ),
              ),
            ),
            SizedBox(width: context.dp(10)),
            Expanded(
              child: SizedBox(
                height: context.dp(52),
                child: FilledButton.icon(
                  onPressed: _startVisualization,
                  icon:  Icon(Icons.play_circle_rounded, size: context.dp(20)),
                  label: Text(AppLocalizations.of(context).orgDashStartShow),
                  style: FilledButton.styleFrom(backgroundColor: accent),
                ),
              ),
            ),
          ],
        ),

        // ── LIVE ──────────────────────────────────────────────────────────────
        // Stop event is NOT available while show is running — stop show first.
        EventPhase.live => SizedBox(
          width: double.infinity,
          height: context.dp(52),
          child: OutlinedButton.icon(
            onPressed: _showStopVizDialog,
            icon:  Icon(Icons.stop_circle_rounded, size: context.dp(20)),
            label: Text(AppLocalizations.of(context).orgDashStopShow),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFFDDD8D0)),
              foregroundColor: AppColors.textSecondary,
              padding: EdgeInsets.symmetric(horizontal: context.dp(16)),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      },
    );
  }
}

// ═════════════════════════════════════════════════════════════════════════════
// ── Audience interaction sheets ───────────────────────────────────────────────
// ═════════════════════════════════════════════════════════════════════════════

/// Bottom sheet for creating/editing an interaction template.
class _InteractionEditSheet extends StatefulWidget {
  final Color accent;
  final AudienceInteraction? initial;
  final void Function(AudienceInteraction item) onSave;

  const _InteractionEditSheet({
    required this.accent,
    this.initial,
    required this.onSave,
  });

  @override
  State<_InteractionEditSheet> createState() => _InteractionEditSheetState();
}

class _InteractionEditSheetState extends State<_InteractionEditSheet> {
  late AudienceInteractionType _type;
  late TextEditingController _titleCtrl;
  late TextEditingController _bodyCtrl;
  late List<TextEditingController> _optionCtrls;
  late int _winnerCount;

  @override
  void initState() {
    super.initState();
    final init   = widget.initial;
    _type        = init?.type ?? AudienceInteractionType.message;
    _titleCtrl   = TextEditingController(text: init?.title ?? '');
    _bodyCtrl    = TextEditingController(text: init?.body  ?? '');
    final opts   = init?.options ?? ['', ''];
    _optionCtrls = opts.map((o) => TextEditingController(text: o)).toList();
    _winnerCount = init?.winnerCount ?? 1;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    for (final c in _optionCtrls) { c.dispose(); }
    super.dispose();
  }

  AudienceInteraction _build() => AudienceInteraction(
    id:          widget.initial?.id ?? AudienceInteractionStore.newId(),
    type:        _type,
    title:       _titleCtrl.text.trim(),
    body:        _bodyCtrl.text.trim(),
    winnerCount: _winnerCount,
    options:     _optionCtrls.map((c) => c.text.trim()).toList(),
    pinned:      widget.initial?.pinned ?? true,
  );

  bool get _canSend {
    final title = _titleCtrl.text.trim();
    if (_type == AudienceInteractionType.poll) {
      if (title.isEmpty) return false;
      final valid = _optionCtrls.where((c) => c.text.trim().isNotEmpty).length;
      return valid >= 2;
    }
    if (_type == AudienceInteractionType.message) {
      return _bodyCtrl.text.trim().isNotEmpty;
    }
    return true; // raffle always ok
  }

  @override
  Widget build(BuildContext context) {
    final l10n      = AppLocalizations.of(context);
    final accent    = widget.accent;
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final isEditing = widget.initial != null;

    final types = [
      (AudienceInteractionType.raffle,  l10n.orgDashTypeRaffle,  Icons.casino_outlined),
      (AudienceInteractionType.message, l10n.orgDashTypeMessage, Icons.chat_bubble_outline_rounded),
      (AudienceInteractionType.poll,    l10n.orgDashTypePoll,    Icons.poll_outlined),
    ];

    Widget field(String hint, TextEditingController ctrl,
        {int maxLines = 1, TextInputAction action = TextInputAction.next}) =>
        TextField(
          controller:  ctrl,
          maxLines:    maxLines,
          textInputAction: action,
          decoration:  InputDecoration(
            hintText:  hint,
            hintStyle: TextStyle(color: AppColors.textHint,
                fontSize: context.sp(13)),
            filled:        true,
            fillColor:     Colors.white,
            contentPadding: EdgeInsets.symmetric(
                horizontal: context.dp(14), vertical: context.dp(10)),
            border:        OutlineInputBorder(
              borderRadius: BorderRadius.circular(context.dp(10)),
              borderSide:   const BorderSide(color: AppColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(context.dp(10)),
              borderSide:   const BorderSide(color: AppColors.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(context.dp(10)),
              borderSide:   BorderSide(color: accent),
            ),
          ),
          onChanged: (_) => setState(() {}),
        );

    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFF2EDE3),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
            context.dp(20), context.dp(16),
            context.dp(20), context.dp(20) + bottomPad),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: context.dp(36), height: context.dp(4),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              SizedBox(height: context.dp(14)),
              Text(isEditing
                      ? l10n.orgDashEditInteraction
                      : l10n.orgDashNewInteraction,
                  style: TextStyle(
                    fontSize:   context.sp(17),
                    fontWeight: FontWeight.w700,
                    color:      AppColors.textPrimary,
                  )),
              SizedBox(height: context.dp(16)),

              // ── Type cards (horizontal row) ──────────────────────────────
              if (!isEditing) ...[
                Row(
                  children: types.asMap().entries.map((e) {
                    final i      = e.key;
                    final t      = e.value;
                    final active = _type == t.$1;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                            left:  i == 0 ? 0 : context.dp(6)),
                        child: GestureDetector(
                          onTap: () => setState(() => _type = t.$1),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 130),
                            padding: EdgeInsets.symmetric(
                                vertical: context.dp(12)),
                            decoration: BoxDecoration(
                              color: active
                                  ? accent.withValues(alpha: 0.07)
                                  : Colors.white,
                              borderRadius:
                                  BorderRadius.circular(context.dp(12)),
                              border: Border.all(
                                color: active ? accent : AppColors.border,
                                width: active ? 1.5 : 1.0,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(t.$3,
                                    size: context.dp(20),
                                    color: active
                                        ? accent
                                        : AppColors.textSecondary),
                                SizedBox(height: context.dp(5)),
                                Text(t.$2,
                                    style: TextStyle(
                                      fontSize:   context.sp(12),
                                      fontWeight: FontWeight.w600,
                                      color: active
                                          ? accent
                                          : AppColors.textPrimary,
                                    )),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                SizedBox(height: context.dp(16)),
              ],

              // ── Raffle fields ────────────────────────────────────────────
              if (_type == AudienceInteractionType.raffle) ...[
                Text(l10n.orgDashName,
                    style: TextStyle(fontSize: context.sp(12),
                        color: AppColors.textSecondary)),
                SizedBox(height: context.dp(6)),
                field(l10n.orgDashRaffleName, _titleCtrl),
                SizedBox(height: context.dp(14)),
                Text(l10n.orgDashHowManyWinners,
                    style: TextStyle(fontSize: context.sp(12),
                        color: AppColors.textSecondary)),
                SizedBox(height: context.dp(8)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    GestureDetector(
                      onTap: () {
                        if (_winnerCount > 1) {
                          setState(() => _winnerCount--);
                        }
                      },
                      child: Container(
                        width:  context.dp(36),
                        height: context.dp(36),
                        decoration: BoxDecoration(
                          color:        Colors.white,
                          borderRadius: BorderRadius.circular(context.dp(8)),
                          border:       Border.all(color: AppColors.border),
                        ),
                        child: Icon(Icons.remove_rounded,
                            size: context.dp(16),
                            color: _winnerCount > 1
                                ? AppColors.textPrimary
                                : AppColors.textHint),
                      ),
                    ),
                    SizedBox(width: context.dp(20)),
                    Text('$_winnerCount',
                        style: TextStyle(
                          fontSize:   context.sp(22),
                          fontWeight: FontWeight.w700,
                          color:      AppColors.textPrimary,
                        )),
                    SizedBox(width: context.dp(20)),
                    GestureDetector(
                      onTap: () => setState(() => _winnerCount++),
                      child: Container(
                        width:  context.dp(36),
                        height: context.dp(36),
                        decoration: BoxDecoration(
                          color:        Colors.white,
                          borderRadius: BorderRadius.circular(context.dp(8)),
                          border:       Border.all(color: AppColors.border),
                        ),
                        child: Icon(Icons.add_rounded,
                            size: context.dp(16),
                            color: AppColors.textPrimary),
                      ),
                    ),
                  ],
                ),
              ],

              // ── Message fields ───────────────────────────────────────────
              if (_type == AudienceInteractionType.message) ...[
                Text(l10n.orgDashTypeMessage,
                    style: TextStyle(fontSize: context.sp(12),
                        color: AppColors.textSecondary)),
                SizedBox(height: context.dp(6)),
                field(l10n.orgDashWriteMessage,
                    _bodyCtrl, maxLines: 4,
                    action: TextInputAction.newline),
              ],

              // ── Poll fields ──────────────────────────────────────────────
              if (_type == AudienceInteractionType.poll) ...[
                Text(l10n.orgDashQuestion,
                    style: TextStyle(fontSize: context.sp(12),
                        color: AppColors.textSecondary)),
                SizedBox(height: context.dp(6)),
                field(l10n.orgDashPollQuestion, _titleCtrl),
                SizedBox(height: context.dp(12)),
                Text(l10n.orgDashAnswers,
                    style: TextStyle(fontSize: context.sp(12),
                        color: AppColors.textSecondary)),
                SizedBox(height: context.dp(6)),
                ...List.generate(_optionCtrls.length, (i) => Padding(
                  padding: EdgeInsets.only(bottom: context.dp(8)),
                  child: Row(
                    children: [
                      Expanded(
                        child: field(
                          l10n.orgDashOptionN(i + 1),
                          _optionCtrls[i],
                          action: i < _optionCtrls.length - 1
                              ? TextInputAction.next
                              : TextInputAction.done,
                        ),
                      ),
                      if (_optionCtrls.length > 2) ...[
                        SizedBox(width: context.dp(8)),
                        GestureDetector(
                          onTap: () => setState(() {
                            _optionCtrls[i].dispose();
                            _optionCtrls.removeAt(i);
                          }),
                          child: Icon(Icons.remove_circle_outline_rounded,
                              size: context.dp(20),
                              color: AppColors.textHint),
                        ),
                      ],
                    ],
                  ),
                )),
                if (_optionCtrls.length < 4)
                  GestureDetector(
                    onTap: () => setState(() =>
                        _optionCtrls.add(TextEditingController())),
                    child: Row(
                      children: [
                        Icon(Icons.add_circle_outline_rounded,
                            size: context.dp(16), color: accent),
                        SizedBox(width: context.dp(6)),
                        Text(l10n.orgDashAddOption,
                            style: TextStyle(
                              fontSize:   context.sp(13),
                              fontWeight: FontWeight.w600,
                              color:      accent,
                            )),
                      ],
                    ),
                  ),
              ],

              SizedBox(height: context.dp(20)),

              // ── Save button ──────────────────────────────────────────────
              SizedBox(
                width: double.infinity,
                height: context.dp(50),
                child: FilledButton(
                  onPressed: _canSend ? () => widget.onSave(_build()) : null,
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  child: Text(l10n.orgDashSave),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Interaction send/preview sheet ────────────────────────────────────────────

class _InteractionSendSheet extends StatefulWidget {
  final AudienceInteraction item;
  final Color accent;
  final int guests;
  final Map<int, int> pollVotes;
  final void Function(int? raffleWinner) onSend;
  final VoidCallback onEdit;

  const _InteractionSendSheet({
    required this.item,
    required this.accent,
    required this.guests,
    required this.pollVotes,
    required this.onSend,
    required this.onEdit,
  });

  @override
  State<_InteractionSendSheet> createState() => _InteractionSendSheetState();
}

class _InteractionSendSheetState extends State<_InteractionSendSheet> {
  int? _raffleWinner;
  bool _rolling = false;

  void _rollRaffle() async {
    if (widget.guests <= 0) return;
    setState(() => _rolling = true);
    final seed   = DateTime.now().millisecondsSinceEpoch;
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    final winner = (seed % widget.guests) + 1;
    if (mounted) setState(() { _rolling = false; _raffleWinner = winner; });
  }

  @override
  Widget build(BuildContext context) {
    final l10n    = AppLocalizations.of(context);
    final item    = widget.item;
    final accent  = widget.accent;
    final bottom  = MediaQuery.of(context).padding.bottom;
    final totalVotes = widget.pollVotes.values.fold(0, (a, b) => a + b);

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFF2EDE3),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
          context.dp(20), context.dp(16),
          context.dp(20), context.dp(20) + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: context.dp(36), height: context.dp(4),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          SizedBox(height: context.dp(14)),
          Row(
            children: [
              Icon(_iconFor(item.type),
                  size: context.dp(18), color: AppColors.textSecondary),
              SizedBox(width: context.dp(8)),
              Expanded(
                child: Text(
                  item.type == AudienceInteractionType.message
                      ? (item.body.isEmpty ? l10n.orgDashTypeMessage : item.body)
                      : (item.title.isEmpty ? item.type.name : item.title),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize:   context.sp(17),
                    fontWeight: FontWeight.w700,
                    color:      AppColors.textPrimary,
                  ),
                ),
              ),
              GestureDetector(
                onTap: widget.onEdit,
                child: Icon(Icons.edit_outlined,
                    size: context.dp(18), color: AppColors.textSecondary),
              ),
            ],
          ),
          SizedBox(height: context.dp(16)),

          // ── Raffle ──────────────────────────────────────────────────────
          if (item.type == AudienceInteractionType.raffle) ...[
            Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _rolling
                    ? Text('???',
                        key: const ValueKey('roll'),
                        style: TextStyle(
                          fontSize:   context.sp(48),
                          fontWeight: FontWeight.w900,
                          color:      accent,
                        ))
                    : _raffleWinner != null
                        ? Column(
                            key: const ValueKey('winner'),
                            children: [
                              Text('#$_raffleWinner',
                                  style: TextStyle(
                                    fontSize:   context.sp(52),
                                    fontWeight: FontWeight.w900,
                                    color:      accent,
                                  )),
                              Text('is the winner!',
                                  style: TextStyle(
                                    fontSize: context.sp(14),
                                    color:    AppColors.textSecondary,
                                  )),
                            ],
                          )
                        : Text(widget.guests > 0
                                ? '${widget.guests} guests connected'
                                : 'No guests connected',
                            key: const ValueKey('idle'),
                            style: TextStyle(
                              fontSize: context.sp(14),
                              color:    AppColors.textSecondary,
                            )),
              ),
            ),
            SizedBox(height: context.dp(20)),
            SizedBox(
              width: double.infinity,
              height: context.dp(50),
              child: FilledButton.icon(
                onPressed: widget.guests > 0 && !_rolling
                    ? () async {
                        _rollRaffle();
                        await Future<void>.delayed(
                            const Duration(milliseconds: 1200));
                        if (mounted && _raffleWinner != null) {
                          widget.onSend(_raffleWinner);
                        }
                      }
                    : null,
                icon: Icon(Icons.casino_outlined, size: context.dp(18)),
                label: Text(_raffleWinner != null ? 'Re-roll' : 'Pick winner'),
                style: FilledButton.styleFrom(backgroundColor: accent),
              ),
            ),
          ],

          // ── Message ─────────────────────────────────────────────────────
          if (item.type == AudienceInteractionType.message) ...[
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(context.dp(14)),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(context.dp(12)),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (item.title.isNotEmpty) ...[
                    Text(item.title,
                        style: TextStyle(
                          fontSize:   context.sp(13),
                          fontWeight: FontWeight.w700,
                          color:      AppColors.textPrimary,
                        )),
                    SizedBox(height: context.dp(4)),
                  ],
                  Text(item.body,
                      style: TextStyle(
                        fontSize: context.sp(13),
                        color:    AppColors.textBody,
                      )),
                ],
              ),
            ),
            SizedBox(height: context.dp(16)),
            SizedBox(
              width: double.infinity,
              height: context.dp(50),
              child: FilledButton.icon(
                onPressed: () => widget.onSend(null),
                icon: Icon(Icons.send_rounded, size: context.dp(16)),
                label: const Text('Send to guests'),
                style: FilledButton.styleFrom(backgroundColor: accent),
              ),
            ),
          ],

          // ── Poll ────────────────────────────────────────────────────────
          if (item.type == AudienceInteractionType.poll) ...[
            ...item.options.asMap().entries.map((e) {
              final idx   = e.key;
              final opt   = e.value;
              final votes = widget.pollVotes[idx] ?? 0;
              final frac  = totalVotes > 0 ? votes / totalVotes : 0.0;
              return Padding(
                padding: EdgeInsets.only(bottom: context.dp(8)),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(context.dp(10)),
                    border: Border.all(color: AppColors.border),
                  ),
                  clipBehavior: Clip.hardEdge,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: FractionallySizedBox(
                          alignment: Alignment.centerLeft,
                          widthFactor: frac,
                          child: Container(
                              color: accent.withValues(alpha: 0.12)),
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: context.dp(14),
                            vertical:   context.dp(10)),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(opt,
                                  style: TextStyle(
                                    fontSize:   context.sp(13),
                                    fontWeight: FontWeight.w600,
                                    color:      AppColors.textPrimary,
                                  )),
                            ),
                            Text('$votes',
                                style: TextStyle(
                                  fontSize:   context.sp(13),
                                  fontWeight: FontWeight.w700,
                                  color:      accent,
                                )),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
            if (totalVotes > 0)
              Padding(
                padding: EdgeInsets.only(bottom: context.dp(8)),
                child: Text('$totalVotes vote${totalVotes == 1 ? '' : 's'}',
                    style: TextStyle(
                      fontSize: context.sp(11),
                      color:    AppColors.textSecondary,
                    )),
              ),
            SizedBox(height: context.dp(8)),
            SizedBox(
              width: double.infinity,
              height: context.dp(50),
              child: FilledButton.icon(
                onPressed: () => widget.onSend(null),
                icon: Icon(Icons.poll_outlined, size: context.dp(16)),
                label: Text(totalVotes > 0 ? 'Re-send poll' : 'Send poll'),
                style: FilledButton.styleFrom(backgroundColor: accent),
              ),
            ),
          ],
        ],
      ),
    );
  }

  IconData _iconFor(AudienceInteractionType t) => switch (t) {
    AudienceInteractionType.raffle  => Icons.casino_outlined,
    AudienceInteractionType.message => Icons.chat_bubble_outline_rounded,
    AudienceInteractionType.poll    => Icons.poll_outlined,
  };
}

// ═════════════════════════════════════════════════════════════════════════════
// ── Widget classes ────────────────────────────────────────────────────────────
// ═════════════════════════════════════════════════════════════════════════════

// ── Waiting screen preview ────────────────────────────────────────────────────

class _WaitingPreviewAnim extends StatelessWidget {
  final int effect; // 0=Dark, 1=Branding
  final String eventName;

  const _WaitingPreviewAnim({
    required this.effect,
    required this.eventName,
  });

  @override
  Widget build(BuildContext context) {
    if (effect == 0) {
      // Dark — pure black, nothing shown
      return const ColoredBox(color: Color(0xFF060606));
    }

    // Branding — mirrors the actual guest waiting screen
    return ColoredBox(
      color: const Color(0xFF060606),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              eventName,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFFEEEEEE),
                height: 1.3,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Starting soon',
              style: TextStyle(
                fontSize: 9,
                color: Color(0xFF555555),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Mini Visualizer ───────────────────────────────────────────────────────────

class _MiniVizPainter extends CustomPainter {
  final AnalyzedAudio? audio;
  final List<Color> colors;
  final bool isLive;
  final EffectStyle effect;

  _MiniVizPainter({
    required this.audio,
    required this.colors,
    required this.isLive,
    required this.effect,
  });

  Color get _c1 => colors.isNotEmpty ? colors[0] : const Color(0xFF0F7C85);
  Color get _c2 => colors.length > 1  ? colors[1] : _c1;

  @override
  void paint(Canvas canvas, Size size) {
    // When not live, preview is fully black — matches what guest phones show
    if (!isLive) {
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
      return;
    }

    final energy    = audio?.energyLevel ?? 0.0;
    final isBeat    = audio?.isBeat     ?? false;
    final beatPhase = audio?.beatPhase  ?? 0.0;
    final center    = Offset(size.width / 2, size.height / 2);

    switch (effect) {
      case EffectStyle.basic:
        _paintSwap(canvas, size, center, energy, isBeat, beatPhase);
      case EffectStyle.pulse:
        _paintPulse(canvas, size, center, energy, isBeat);
      case EffectStyle.flow:
        _paintFlow(canvas, size, center, energy, beatPhase);
      case EffectStyle.flash:
        _paintFlash(canvas, size, energy, isBeat);
    }

    if (audio != null && audio!.bpm > 0) {
      _paintBpm(canvas, size, audio!.bpm);
    }
  }

  // ── Basic: solid background lerping A→B, radial glow on beat ──────────────

  void _paintSwap(Canvas canvas, Size size, Offset center,
      double energy, bool isBeat, double beatPhase) {
    final t = isLive
        ? (beatPhase * 0.5 + energy * 0.25).clamp(0.0, 1.0)
        : 0.35;
    canvas.drawRect(Offset.zero & size,
        Paint()..color = Color.lerp(_c1, _c2, t)!);

    if (isLive && energy > 0.08) {
      final r  = size.longestSide * (0.45 + energy * 0.30);
      final ia = (isBeat ? 0.45 : energy * 0.22).clamp(0.0, 0.50);
      canvas.drawRect(Offset.zero & size,
          Paint()..shader = RadialGradient(
            colors: [_c2.withValues(alpha: ia), _c2.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(
              center: Offset(size.width * .5, size.height * .45),
              radius: r)));
    }
  }

  // ── Pulse: solid A background + expanding B rings ─────────────────────────

  void _paintPulse(Canvas canvas, Size size, Offset center,
      double energy, bool isBeat) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _c1);

    final count = isLive ? (2 + (energy * 2).round()).clamp(1, 4) : 3;
    for (int i = 0; i < count; i++) {
      final t     = i / count.toDouble();
      final r     = size.shortestSide * (0.10 + t * 0.42
                      + (isLive ? energy * 0.08 : 0));
      final alpha = (0.55 - t * 0.45).clamp(0.0, 0.80);
      canvas.drawCircle(center, r,
          Paint()
            ..color      = _c2.withValues(alpha: alpha)
            ..style      = PaintingStyle.stroke
            ..strokeWidth = 1.5 + (isLive ? energy * 1.5 : 0));
    }

    if (isLive && isBeat) {
      canvas.drawCircle(center, size.shortestSide * 0.07,
          Paint()..color = _c2.withValues(alpha: 0.85));
    }
  }

  // ── Flow: dark background + two drifting radial blobs ─────────────────────

  void _paintFlow(Canvas canvas, Size size, Offset center,
      double energy, double beatPhase) {
    final tint = Color.lerp(_c1, _c2, 0.5)!;
    canvas.drawRect(Offset.zero & size,
        Paint()..color = Color.lerp(
            const Color(0xFF0A0A0A), tint, 0.08 + energy * 0.05)!);

    final baseR = size.longestSide * (0.50 + energy * 0.18);
    final Offset posA, posB;
    if (isLive) {
      posA = Offset(
        center.dx + sin(beatPhase * 0.73) * size.width  * 0.28,
        center.dy + cos(beatPhase * 0.51) * size.height * 0.32,
      );
      posB = Offset(
        center.dx + sin(beatPhase * 0.73 + pi) * size.width  * 0.28,
        center.dy + cos(beatPhase * 0.51 + pi) * size.height * 0.32,
      );
    } else {
      posA = Offset(size.width * 0.35, size.height * 0.40);
      posB = Offset(size.width * 0.65, size.height * 0.62);
    }

    _blob(canvas, size, posA, baseR,        _c1, 0.65 + energy * 0.18);
    _blob(canvas, size, posB, baseR * 0.85, _c2, 0.60 + energy * 0.15);
  }

  void _blob(Canvas canvas, Size size, Offset pos, double r,
      Color color, double alpha) {
    canvas.drawRect(Offset.zero & size,
        Paint()..shader = RadialGradient(
          colors: [color.withValues(alpha: alpha.clamp(0.0, 1.0)),
                   color.withValues(alpha: 0.0)],
        ).createShader(Rect.fromCircle(center: pos, radius: r)));
  }

  // ── Flash: black + white strobe on beat ───────────────────────────────────

  void _paintFlash(Canvas canvas, Size size, double energy, bool isBeat) {
    canvas.drawRect(Offset.zero & size,
        Paint()..color = const Color(0xFF000000));
    if (!isLive) {
      canvas.drawRect(Offset.zero & size,
          Paint()..color = _c1.withValues(alpha: 0.08));
      return;
    }
    if (isBeat) {
      canvas.drawRect(Offset.zero & size,
          Paint()..color = Colors.white.withValues(
              alpha: energy.clamp(0.0, 0.95)));
    }
  }

  // ── BPM overlay ───────────────────────────────────────────────────────────

  void _paintBpm(Canvas canvas, Size size, double bpm) {
    final tp = TextPainter(
      text: TextSpan(
        text: '${bpm.round()} BPM',
        style: const TextStyle(
          color:      Color(0x4DFFFFFF),
          fontSize:   10,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(size.width - tp.width - 8, 8));
  }

  @override
  bool shouldRepaint(_MiniVizPainter old) =>
      old.audio != audio    ||
      old.isLive != isLive ||
      old.colors != colors  ||
      old.effect != effect;
}

// ── Confirm change sheet ──────────────────────────────────────────────────────

class _ConfirmChangeSheet extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onConfirm;

  const _ConfirmChangeSheet({
    required this.title,
    required this.subtitle,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;
    const accent    = AppColors.accent;

    return Container(
      decoration: const BoxDecoration(
        color:        Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(24, 16, 24, 16 + bottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36, height: 4,
            decoration: BoxDecoration(
              color:        const Color(0xFFDDDDDD),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 7, height: 7,
                decoration: const BoxDecoration(
                  color: Color(0xFF1A8745), shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                subtitle,
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 50),
                    side: const BorderSide(color: Color(0xFFDDD8D0)),
                    foregroundColor: AppColors.textSecondary,
                  ),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: onConfirm,
                  icon:  const Icon(Icons.bolt_rounded, size: 16),
                  label: const Text('Apply now'),
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    minimumSize: const Size(0, 50),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Share sheet ───────────────────────────────────────────────────────────────

// ── Manual beat button (dashboard) ─────────────────────────────────────────

class _ManualBeatButton extends StatefulWidget {
  final VoidCallback onBeat;
  final Color accent;
  const _ManualBeatButton({required this.onBeat, required this.accent});

  @override
  State<_ManualBeatButton> createState() => _ManualBeatButtonState();
}

class _ManualBeatButtonState extends State<_ManualBeatButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 80),
      reverseDuration: const Duration(milliseconds: 200),
    );
    _scale = Tween<double>(begin: 1.0, end: 0.93).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onTapDown(_) => _ctrl.forward();
  void _onTapUp(_) {
    _ctrl.reverse();
    widget.onBeat();
  }
  void _onTapCancel() => _ctrl.reverse();

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    return GestureDetector(
      onTapDown: _onTapDown,
      onTapUp:   _onTapUp,
      onTapCancel: _onTapCancel,
      child: ScaleTransition(
        scale: _scale,
        child: Container(
          width: double.infinity,
          height: context.dp(64),
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(context.dp(16)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.radio_button_checked_rounded,
                  size: context.dp(22), color: Colors.white),
              SizedBox(width: context.dp(10)),
              Text(
                'TAP BEAT',
                style: TextStyle(
                  fontSize:   context.sp(16),
                  fontWeight: FontWeight.w800,
                  color:      Colors.white,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


// ── Share sheet ─────────────────────────────────────────────────────────────

class _ShareSheet extends StatelessWidget {
  final String qrData;
  const _ShareSheet({required this.qrData});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(24), context.dp(20),
          context.dp(24), context.dp(32)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: context.dp(36), height: context.dp(4),
            decoration: BoxDecoration(
              color:        Colors.black26,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          SizedBox(height: context.dp(20)),
          Text('Invite guests',
              style: TextStyle(
                  fontSize:   context.sp(18),
                  fontWeight: FontWeight.w700)),
          SizedBox(height: context.dp(4)),
          Text(
            'Ask guests to scan the QR code in the Crowd app.',
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: context.sp(12),
                color: const Color(0xFF5E6B73)),
          ),
          SizedBox(height: context.dp(20)),
          Container(
            padding: EdgeInsets.all(context.dp(16)),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(context.dp(16)),
              border: Border.all(color: const Color(0xFFE5E0D8)),
              boxShadow: [
                BoxShadow(
                  color:      Colors.black.withValues(alpha: 0.06),
                  blurRadius: 16,
                  offset:     const Offset(0, 4),
                ),
              ],
            ),
            child: SizedBox(
              width: 300, height: 300,
              child: PrettyQrView.data(
                data:               qrData,
                errorCorrectLevel:  QrErrorCorrectLevel.H,
                decoration: const PrettyQrDecoration(
                  shape: PrettyQrSmoothSymbol(
                    color:       Color(0xFF0F7C85),
                    roundFactor: 0.5,
                  ),
                  image: PrettyQrDecorationImage(
                    image: AssetImage(
                      'assets/icons/transparent/android_launcher_round_96x96.png',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Palette card ──────────────────────────────────────────────────────────────

class _DashPaletteCard extends StatefulWidget {
  final List<Color> colors;
  final bool isSelected;
  final bool isCustom;
  final VoidCallback onTap;

  const _DashPaletteCard({
    required this.colors,
    required this.isSelected,
    required this.onTap,
    this.isCustom = false,
  });

  @override
  State<_DashPaletteCard> createState() => _DashPaletteCardState();
}

class _DashPaletteCardState extends State<_DashPaletteCard> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    const accent  = Color(0xFF0F7C85);
    final borderW = widget.isSelected ? 2.5 : 1.0;
    final innerR  = widget.isSelected ? 6.5 : 8.0;

    return GestureDetector(
      onTapDown:  (_) => setState(() => _scale = 0.94),
      onTapUp: (_) {
        setState(() => _scale = 1.0);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _scale = 1.0),
      child: AnimatedScale(
        scale:    _scale,
        duration: const Duration(milliseconds: 120),
        curve:    Curves.easeOut,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: widget.isSelected ? accent : AppColors.border,
              width: borderW,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(innerR),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: widget.colors
                      .map((c) => Expanded(child: ColoredBox(color: c)))
                      .toList(),
                ),
                if (widget.isCustom)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(5),
                      decoration: const BoxDecoration(
                        color: Color(0x99000000), shape: BoxShape.circle,
                      ),
                      child: const Icon(
                          Icons.edit_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                if (widget.isSelected)
                  Positioned(
                    bottom: 4, right: 4,
                    child: Container(
                      width: 18, height: 18,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                          Icons.check_rounded, size: 12, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Custom color picker sheet ─────────────────────────────────────────────────

class _DashColorPickerSheet extends StatefulWidget {
  final Color initialColor1;
  final Color initialColor2;
  final void Function(Color, Color) onConfirm;

  const _DashColorPickerSheet({
    required this.initialColor1,
    required this.initialColor2,
    required this.onConfirm,
  });

  @override
  State<_DashColorPickerSheet> createState() => _DashColorPickerSheetState();
}

class _DashColorPickerSheetState extends State<_DashColorPickerSheet> {
  late Color _color1;
  late Color _color2;
  int _editingIndex = 0;

  @override
  void initState() {
    super.initState();
    _color1 = widget.initialColor1;
    _color2 = widget.initialColor2;
  }

  void _setActiveColor(Color color) {
    setState(() {
      if (_editingIndex == 0) { _color1 = color; }
      else                    { _color2 = color; }
    });
  }

  Color get _activeColor => _editingIndex == 0 ? _color1 : _color2;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;
    const accent    = Color(0xFF0F7C85);

    return Container(
      decoration: const BoxDecoration(
        color:        Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: EdgeInsets.fromLTRB(20, 16, 20, 16 + bottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 36, height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFDDDDDD),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          SizedBox(height: context.dp(16)),
          Text(
            'Choose 2 colors',
            style: TextStyle(
              fontSize:   context.sp(17),
              fontWeight: FontWeight.w700,
              color:      AppColors.textPrimary,
            ),
          ),
          SizedBox(height: context.dp(6)),
          Text(
            'Tap a slot, then pick a color from the scale below.',
            style: TextStyle(
              fontSize: context.sp(12),
              color:    AppColors.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
          SizedBox(height: context.dp(16)),
          Row(
            children: [
              _buildColorSlot(0, _color1, 'Color 1', accent),
              SizedBox(width: context.dp(10)),
              _buildColorSlot(1, _color2, 'Color 2', accent),
            ],
          ),
          SizedBox(height: context.dp(16)),
          _DashHueBar(
            selectedColor:   _activeColor,
            onColorSelected: (color) {
              _setActiveColor(color);
              // auto-advance: after picking Color 1, move focus to Color 2
              if (_editingIndex == 0) setState(() => _editingIndex = 1);
            },
          ),
          SizedBox(height: context.dp(20)),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                Navigator.pop(context);
                widget.onConfirm(_color1, _color2);
              },
              style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  minimumSize: Size(0, context.dp(50))),
              child: const Text('Apply'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorSlot(int index, Color color, String label, Color accent) {
    final isActive = _editingIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _editingIndex = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: context.dp(64),
          decoration: BoxDecoration(
            color:        color,
            borderRadius: BorderRadius.circular(context.dp(12)),
            border: Border.all(
              color: isActive ? accent : Colors.black12,
              width: isActive ? 2.5 : 1.0,
            ),
            boxShadow: isActive
                ? [BoxShadow(
                    color: accent.withValues(alpha: 0.3),
                    blurRadius: 8, spreadRadius: 1)]
                : null,
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize:   context.sp(13),
                fontWeight: FontWeight.w600,
                color: color.computeLuminance() > 0.45
                    ? Colors.black54
                    : Colors.white70,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── Hue bar ───────────────────────────────────────────────────────────────────

class _DashHueBar extends StatelessWidget {
  final Color selectedColor;
  final ValueChanged<Color> onColorSelected;

  const _DashHueBar({
    required this.selectedColor,
    required this.onColorSelected,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: context.dp(36),
      child: LayoutBuilder(
        builder: (context, constraints) {
          return GestureDetector(
            onTapDown:  (d) =>
                _onSelect(d.localPosition.dx, constraints.maxWidth),
            onPanUpdate: (d) =>
                _onSelect(d.localPosition.dx, constraints.maxWidth),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(
                  colors: [
                    Color(0xFFFF0000), Color(0xFFFFFF00), Color(0xFF00FF00),
                    Color(0xFF00FFFF), Color(0xFF0000FF), Color(0xFFFF00FF),
                    Color(0xFFFF0000),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _onSelect(double dx, double maxWidth) {
    final hue = (dx / maxWidth).clamp(0.0, 1.0) * 360.0;
    onColorSelected(HSVColor.fromAHSV(1.0, hue, 0.85, 0.95).toColor());
  }
}

// ── Toggle row ────────────────────────────────────────────────────────────────

class _StepperRow extends StatelessWidget {
  final IconData icon;
  final String   title;
  final String   subtitle;
  final int      value;
  final int      min;
  final int      max;
  final int      step;
  final ValueChanged<int> onChanged;
  final Color    accent;
  /// Optional short label shown as a tappable hint (e.g. "Suggest 80").
  final String?  trailingHint;
  final VoidCallback? onTrailingHintTap;

  const _StepperRow({
    required this.icon, required this.title, required this.subtitle,
    required this.value, required this.min, required this.max,
    required this.step, required this.onChanged, required this.accent,
    this.trailingHint, this.onTrailingHintTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(9), context.dp(12), context.dp(9)),
      child: Row(
        children: [
          Icon(icon, size: context.dp(18), color: AppColors.textSecondary),
          SizedBox(width: context.dp(10)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: TextStyle(fontSize: context.sp(13),
                    fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
                Text(subtitle, style: TextStyle(fontSize: context.sp(11),
                    color: AppColors.textSecondary)),
                if (trailingHint != null)
                  GestureDetector(
                    onTap: onTrailingHintTap,
                    child: Padding(
                      padding: EdgeInsets.only(top: context.dp(2)),
                      child: Text(
                        trailingHint!,
                        style: TextStyle(
                          fontSize: context.sp(11),
                          fontWeight: FontWeight.w600,
                          color: accent,
                          decoration: TextDecoration.underline,
                          decorationColor: accent,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StepButton(
                icon: Icons.remove_rounded,
                onTap: value > min
                    ? () => onChanged((value - step).clamp(min, max))
                    : null,
                accent: accent,
              ),
              SizedBox(
                width: context.dp(40),
                child: Text('$value',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: context.sp(14),
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary)),
              ),
              _StepButton(
                icon: Icons.add_rounded,
                onTap: value < max
                    ? () => onChanged((value + step).clamp(min, max))
                    : null,
                accent: accent,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final Color accent;
  const _StepButton({required this.icon, required this.onTap, required this.accent});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width:  context.dp(28),
        height: context.dp(28),
        decoration: BoxDecoration(
          color:        enabled
              ? accent.withValues(alpha: 0.1)
              : const Color(0xFFF0EDE8),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon,
            size:  context.dp(16),
            color: enabled ? accent : AppColors.textSecondary),
      ),
    );
  }
}

class _ToggleRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color accent;

  const _ToggleRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(9),
          context.dp(8),  context.dp(9)),
      child: Row(
        children: [
          Icon(icon, size: context.dp(18), color: AppColors.textSecondary),
          SizedBox(width: context.dp(10)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title,
                    style: TextStyle(
                      fontSize:   context.sp(13),
                      fontWeight: FontWeight.w500,
                      color:      AppColors.textPrimary,
                    )),
                Text(subtitle,
                    style: TextStyle(
                      fontSize: context.sp(11),
                      color:    AppColors.textSecondary,
                    )),
              ],
            ),
          ),
          Transform.scale(
            scale:     0.85,
            alignment: Alignment.centerRight,
            child: Switch.adaptive(
              value:           value,
              activeTrackColor: accent,
              onChanged:       onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Environment check sheet ───────────────────────────────────────────────────

class _EnvCheckSheet extends StatefulWidget {
  final WifiAwareChannel wifiAware;
  final void Function(EnvCheckResult) onStart;
  final String confirmLabel;

  const _EnvCheckSheet({
    required this.wifiAware,
    required this.onStart,
    this.confirmLabel = 'Start event',
  });

  @override
  State<_EnvCheckSheet> createState() => _EnvCheckSheetState();
}

class _EnvCheckSheetState extends State<_EnvCheckSheet> {
  late final OrgEnvTester _tester;
  StreamSubscription<List<EnvCheckStep>>? _sub;
  List<EnvCheckStep> _steps = [];
  EnvCheckResult?    _result;

  static const _accent = AppColors.brand;

  @override
  void initState() {
    super.initState();
    _tester = OrgEnvTester(widget.wifiAware);
    _sub = _tester.steps.listen(
      (s) { if (mounted) setState(() => _steps = s); },
    );
    _tester.run().then((r) { if (mounted) setState(() => _result = r); });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _tester.dispose();
    super.dispose();
  }

  String _capacityLine(EnvCheckResult r) {
    if (!r.canStart) return 'No network available – cannot start event';
    return 'Ready · up to ~${r.estimatedCapacity} devices · ${r.transportSummary}';
  }

  @override
  Widget build(BuildContext context) {
    final isDone    = _result != null;
    final canStart  = _result?.canStart == true;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Padding(
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFF2EDE3),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
            context.dp(20), context.dp(16),
            context.dp(20), context.dp(20) + bottomPad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: context.dp(36), height: context.dp(4),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            SizedBox(height: context.dp(16)),
            Text(
              'Environment check',
              style: TextStyle(
                fontSize:   context.sp(17),
                fontWeight: FontWeight.w700,
                color:      AppColors.textPrimary,
              ),
            ),
            SizedBox(height: context.dp(2)),
            Text(
              'Checking if your device is ready to host',
              style: TextStyle(
                fontSize: context.sp(12),
                color:    AppColors.textSecondary,
              ),
            ),
            SizedBox(height: context.dp(16)),

            // Steps card
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(context.dp(14)),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: _steps.asMap().entries.map((e) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (e.key > 0)
                        const Divider(height: 1, color: AppColors.border),
                      _buildStepRow(e.value),
                    ],
                  );
                }).toList(),
              ),
            ),

            // Result banner
            if (isDone) ...[
              SizedBox(height: context.dp(12)),
              Container(
                width: double.infinity,
                padding: EdgeInsets.all(context.dp(12)),
                decoration: BoxDecoration(
                  color: canStart
                      ? AppColors.success.withValues(alpha: 0.1)
                      : AppColors.error.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(context.dp(10)),
                ),
                child: Row(
                  children: [
                    Icon(
                      canStart
                          ? Icons.check_circle_outline_rounded
                          : Icons.error_outline_rounded,
                      size: context.dp(16),
                      color: canStart
                          ? AppColors.successDark
                          : AppColors.error,
                    ),
                    SizedBox(width: context.dp(8)),
                    Expanded(
                      child: Text(
                        _capacityLine(_result!),
                        style: TextStyle(
                          fontSize:   context.sp(12),
                          fontWeight: FontWeight.w500,
                          color: canStart
                              ? AppColors.successDark
                              : AppColors.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Warnings
            if (isDone && _result!.warnings.isNotEmpty) ...[
              SizedBox(height: context.dp(8)),
              ..._result!.warnings.map((w) => Padding(
                padding: EdgeInsets.only(bottom: context.dp(4)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        size: context.dp(14), color: AppColors.warning),
                    SizedBox(width: context.dp(6)),
                    Expanded(
                      child: Text(w,
                          style: TextStyle(
                              fontSize: context.sp(12),
                              color: AppColors.textSecondary)),
                    ),
                  ],
                ),
              )),
            ],

            SizedBox(height: context.dp(16)),

            // Action buttons
            Row(
              children: [
                SizedBox(
                  height: context.dp(50),
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Color(0xFFDDD8D0)),
                      foregroundColor: AppColors.textSecondary,
                      padding: EdgeInsets.symmetric(
                          horizontal: context.dp(20)),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                SizedBox(width: context.dp(10)),
                Expanded(
                  child: SizedBox(
                    height: context.dp(50),
                    child: FilledButton.icon(
                      // Only enabled when check is done AND canStart
                      onPressed: (isDone && canStart)
                          ? () => widget.onStart(_result!)
                          : null,
                      icon: Icon(Icons.play_circle_rounded,
                          size: context.dp(20)),
                      label: Text(
                        isDone && !canStart
                            ? 'Cannot start'
                            : widget.confirmLabel,
                      ),
                      style: FilledButton.styleFrom(
                          backgroundColor: _accent),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepRow(EnvCheckStep step) {
    final (iconData, color) = switch (step.status) {
      EnvCheckStatus.pending => (Icons.circle_outlined,        AppColors.border),
      EnvCheckStatus.running => (Icons.circle,                 _accent),
      EnvCheckStatus.ok      => (Icons.check_circle_rounded,   AppColors.successDark),
      EnvCheckStatus.warning => (Icons.warning_amber_rounded,  AppColors.warning),
      EnvCheckStatus.fail    => (Icons.cancel_rounded,         AppColors.error),
    };

    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(12), context.dp(16), context.dp(12)),
      child: Row(
        children: [
          step.status == EnvCheckStatus.running
              ? SizedBox(
                  width:  context.dp(18),
                  height: context.dp(18),
                  child: const CircularProgressIndicator(
                      strokeWidth: 2, color: _accent),
                )
              : Icon(iconData, size: context.dp(18), color: color),
          SizedBox(width: context.dp(12)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  step.label,
                  style: TextStyle(
                    fontSize:   context.sp(13),
                    fontWeight: FontWeight.w500,
                    color:      AppColors.textPrimary,
                  ),
                ),
                if (step.detail != null)
                  Text(
                    step.detail!,
                    style: TextStyle(
                        fontSize: context.sp(11),
                        color:    AppColors.textSecondary),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Create preset sheet ───────────────────────────────────────────────────────

class _CreatePresetSheet extends StatefulWidget {
  final String?     initialName;
  final ColorPalette initialPalette;
  final EffectStyle  initialEffect;
  final List<ColorPalette> paletteOrder;
  final void Function(String name, ColorPalette palette, EffectStyle effect)
      onSave;
  final VoidCallback? onDelete;
  final Color? initialCustomColor1;
  final Color? initialCustomColor2;
  final void Function(Color, Color)? onCustomColorsChanged;

  const _CreatePresetSheet({
    this.initialName,
    required this.initialPalette,
    required this.initialEffect,
    required this.paletteOrder,
    required this.onSave,
    this.onDelete,
    this.initialCustomColor1,
    this.initialCustomColor2,
    this.onCustomColorsChanged,
  });

  @override
  State<_CreatePresetSheet> createState() => _CreatePresetSheetState();
}

class _CreatePresetSheetState extends State<_CreatePresetSheet> {
  late ColorPalette _palette;
  late EffectStyle  _effect;
  late final TextEditingController _nameController;
  late Color _customColor1;
  late Color _customColor2;

  static const _accent = Color(0xFF0F7C85);

  bool get _isEditing => widget.initialName != null;

  @override
  void initState() {
    super.initState();
    _palette        = widget.initialPalette;
    _effect         = widget.initialEffect;
    _nameController = TextEditingController(text: widget.initialName ?? '');
    _customColor1   = widget.initialCustomColor1 ?? const Color(0xFF00E5FF);
    _customColor2   = widget.initialCustomColor2 ?? const Color(0xFFFF4081);
  }

  void _showCustomColorPicker() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _DashColorPickerSheet(
        initialColor1: _customColor1,
        initialColor2: _customColor2,
        onConfirm: (c1, c2) {
          setState(() {
            _customColor1 = c1;
            _customColor2 = c2;
          });
          widget.onCustomColorsChanged?.call(c1, c2);
        },
      ),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  static String _effectLabel(EffectStyle s) {
    switch (s) {
      case EffectStyle.basic: return 'Basic';
      case EffectStyle.pulse: return 'Pulse';
      case EffectStyle.flow:  return 'Flow';
      case EffectStyle.flash: return 'Flash';
    }
  }

  Widget _sectionLabel(String text) => Padding(
    padding: EdgeInsets.only(bottom: context.dp(6)),
    child: Text(text,
        style: TextStyle(
          fontSize:   context.sp(12),
          fontWeight: FontWeight.w600,
          color:      AppColors.textSecondary,
        )),
  );

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final chipDeco = BoxDecoration(
      color:        Colors.white,
      borderRadius: BorderRadius.circular(10),
      border:       Border.all(color: AppColors.border),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFF2EDE3),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
            context.dp(20), context.dp(14),
            context.dp(20), context.dp(16) + bottomPad),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── drag handle + title ──────────────────────────────────────────
            Center(
              child: Container(
                width: context.dp(36), height: context.dp(4),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            SizedBox(height: context.dp(12)),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _isEditing ? 'Edit preset' : 'New preset',
                    style: TextStyle(
                      fontSize:   context.sp(16),
                      fontWeight: FontWeight.w700,
                      color:      AppColors.textPrimary,
                    ),
                  ),
                ),
                if (_isEditing && widget.onDelete != null)
                  GestureDetector(
                    onTap: () { Navigator.pop(context); widget.onDelete!(); },
                    child: Icon(Icons.delete_outline_rounded,
                        size: context.dp(20), color: const Color(0xFFC23B3B)),
                  ),
              ],
            ),
            SizedBox(height: context.dp(14)),

            // ── Name ─────────────────────────────────────────────────────────
            _sectionLabel('Name'),
            TextField(
              controller:           _nameController,
              textCapitalization:   TextCapitalization.words,
              style: TextStyle(
                fontSize:   context.sp(13),
                fontWeight: FontWeight.w600,
                color:      AppColors.textPrimary,
              ),
              decoration: InputDecoration(
                hintText:    'e.g. Opener, Drop, Finale',
                hintStyle:   TextStyle(
                    fontSize: context.sp(13),
                    color:    AppColors.textSecondary,
                    fontWeight: FontWeight.w400),
                isDense:     true,
                filled:      true,
                fillColor:   Colors.white,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppColors.border)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppColors.border)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: _accent)),
                contentPadding: EdgeInsets.symmetric(
                    horizontal: context.dp(12), vertical: context.dp(10)),
              ),
            ),
            SizedBox(height: context.dp(12)),

            // ── Effect ───────────────────────────────────────────────────────
            _sectionLabel('Effect'),
            Row(
              children: EffectStyle.values.map((style) {
                final sel    = style == _effect;
                final isLast = style == EffectStyle.values.last;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: isLast ? 0 : context.dp(6)),
                    child: GestureDetector(
                      onTap: () => setState(() => _effect = style),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: EdgeInsets.symmetric(vertical: context.dp(9)),
                        decoration: sel
                            ? BoxDecoration(
                                color:        _accent,
                                borderRadius: BorderRadius.circular(10),
                                border:       Border.all(color: _accent))
                            : chipDeco,
                        child: Text(
                          _effectLabel(style),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize:   context.sp(12),
                            fontWeight: FontWeight.w600,
                            color: sel ? Colors.white : AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
            SizedBox(height: context.dp(12)),

            // ── Palette ──────────────────────────────────────────────────────
            _sectionLabel('Palette'),
            GridView.count(
              crossAxisCount: 4,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              crossAxisSpacing: context.dp(6),
              mainAxisSpacing:  context.dp(6),
              childAspectRatio: 1.55,
              children: widget.paletteOrder.map((p) {
                final List<Color> pColors = p == ColorPalette.custom
                    ? [_customColor1, _customColor2]
                    : (paletteColors[p] ?? const <Color>[]);
                return _DashPaletteCard(
                  colors:     pColors,
                  isSelected: p == _palette,
                  isCustom:   p == ColorPalette.custom,
                  onTap: () {
                    setState(() => _palette = p);
                    if (p == ColorPalette.custom) _showCustomColorPicker();
                  },
                );
              }).toList(),
            ),
            SizedBox(height: context.dp(14)),

            // ── Save ─────────────────────────────────────────────────────────
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  final name = _nameController.text.trim();
                  if (name.isEmpty) return;
                  Navigator.pop(context);
                  widget.onSave(name, _palette, _effect);
                },
                style: FilledButton.styleFrom(
                  backgroundColor: _accent,
                  minimumSize: Size(0, context.dp(46)),
                ),
                child: Text(_isEditing ? 'Save changes' : 'Save preset'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Beat Pad sheet ────────────────────────────────────────────────────────────

class _BeatPadSheet extends StatefulWidget {
  final VoidCallback onBeat;
  final AnalyzedAudio? lastAudio;

  const _BeatPadSheet({required this.onBeat, this.lastAudio});

  @override
  State<_BeatPadSheet> createState() => _BeatPadSheetState();
}

class _BeatPadSheetState extends State<_BeatPadSheet>
    with SingleTickerProviderStateMixin {
  late AnimationController _pulse;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync:     this,
      duration:  const Duration(milliseconds: 120),
      lowerBound: 0.92,
      upperBound: 1.0,
    )..value = 1.0;
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) {
    setState(() => _pressed = true);
    _pulse.reverse();
    widget.onBeat();
  }

  void _onTapUp(TapUpDetails _) {
    setState(() => _pressed = false);
    _pulse.forward();
  }

  void _onTapCancel() {
    setState(() => _pressed = false);
    _pulse.forward();
  }

  @override
  Widget build(BuildContext context) {
    final bpm       = widget.lastAudio?.bpm ?? 0.0;
    final bottomPad = MediaQuery.of(context).padding.bottom;
    const accent    = Color(0xFF0F7C85);

    return Container(
      decoration: const BoxDecoration(
        color:        Color(0xFF0A0A0A),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(
          context.dp(24), context.dp(16),
          context.dp(24), context.dp(20) + bottomPad),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: context.dp(36), height: context.dp(4),
            decoration: BoxDecoration(
              color:        Colors.white24,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          SizedBox(height: context.dp(16)),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('Beat Pad',
                  style: TextStyle(
                    fontSize:   context.sp(18),
                    fontWeight: FontWeight.w700,
                    color:      Colors.white,
                  )),
              if (bpm > 0) ...[
                SizedBox(width: context.dp(10)),
                Container(
                  padding: EdgeInsets.symmetric(
                      horizontal: context.dp(8), vertical: context.dp(3)),
                  decoration: BoxDecoration(
                    color:        accent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '${bpm.round()} BPM',
                    style: TextStyle(
                      fontSize:   context.sp(12),
                      fontWeight: FontWeight.w600,
                      color:      accent,
                    ),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: context.dp(32)),
          GestureDetector(
            onTapDown:  _onTapDown,
            onTapUp:    _onTapUp,
            onTapCancel: _onTapCancel,
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, child) => Transform.scale(
                scale: _pulse.value,
                child: child,
              ),
              child: Container(
                width: context.dp(180), height: context.dp(180),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _pressed
                      ? accent
                      : accent.withValues(alpha: 0.15),
                  border: Border.all(
                    color: accent.withValues(alpha: _pressed ? 1.0 : 0.4),
                    width: context.dp(3),
                  ),
                  boxShadow: _pressed
                      ? [
                          BoxShadow(
                            color:      accent.withValues(alpha: 0.5),
                            blurRadius: 32,
                            spreadRadius: 4,
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: Text(
                    'BEAT',
                    style: TextStyle(
                      fontSize:   context.sp(22),
                      fontWeight: FontWeight.w900,
                      letterSpacing: 3,
                      color: _pressed ? Colors.white : accent,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: context.dp(32)),
          Text(
            'Tap to send a beat pulse to all guests',
            style: TextStyle(
                fontSize: context.sp(12), color: Colors.white38),
          ),
          SizedBox(height: context.dp(8)),
        ],
      ),
    );
  }
}

// ── Hold-to-confirm button ─────────────────────────────────────────────────

class _HoldConfirmButton extends StatefulWidget {
  const _HoldConfirmButton({
    required this.label,
    required this.color,
    required this.onConfirm,
  });

  final String       label;
  final Color        color;
  final VoidCallback onConfirm;

  @override
  State<_HoldConfirmButton> createState() => _HoldConfirmButtonState();
}

class _HoldConfirmButtonState extends State<_HoldConfirmButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onConfirm();
    });

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown:   (_) => _ctrl.forward(),
      onPointerUp:     (_) => _ctrl.reverse(),
      onPointerCancel: (_) => _ctrl.reverse(),
      child: SizedBox(
        height: 48,
        width:  double.infinity,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, child) => Stack(
              fit: StackFit.expand,
              children: [
                // track
                Container(color: widget.color.withValues(alpha: 0.15)),
                // fill
                FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: _ctrl.value,
                  child: Container(color: widget.color.withValues(alpha: 0.85)),
                ),
                // label
                Center(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      fontSize:   14,
                      fontWeight: FontWeight.w700,
                      color: _ctrl.value > 0.5
                          ? Colors.white
                          : widget.color,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

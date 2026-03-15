import 'dart:async';
import 'dart:math' show sin, cos, pi;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';
import '../../app/di.dart';
import '../../audio/audio_analyzer.dart';
import '../../audio/audio_reactive_controller.dart';
import '../../common/app_colors.dart';
import '../../common/color_palettes.dart';
import '../../common/models.dart';
import '../../common/responsive.dart';
import '../../core/analytics.dart';
import '../../core/app_info.dart';
import '../../core/beta_telemetry_service.dart';
import '../../core/binary_protocol.dart';
import '../../core/supabase_service.dart';
import '../../platform/channels/wifi_aware_channel.dart';
import 'group_session.dart';
import 'group_state.dart';
import 'org_dash_preset.dart';
import 'org_env_test.dart';

class OrgDashScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic> event;
  const OrgDashScreen({super.key, required this.event});

  @override
  ConsumerState<OrgDashScreen> createState() => _OrgDashScreenState();
}

class _OrgDashScreenState extends ConsumerState<OrgDashScreen> {

  // ── Hosting ────────────────────────────────────────────────────────────────
  bool _isHosting       = false;
  bool _permissionError = false;
  String _supabaseSessionId = '';
  DateTime? _hostingStartedAt;

  // ── Audio ──────────────────────────────────────────────────────────────────
  late final AudioReactiveController _audioController;
  StreamSubscription<AnalyzedAudio>? _audioSub;
  AnalyzedAudio? _lastAudio;
  int _seq        = 0;
  int _lastSyncMs = 0;
  static const _syncIntervalMs = 50; // 20 Hz

  final _syncPayloadBuf   = Uint8List(61);
  final _syncPayloadFloat = Float32List(4);

  // ── Settings ───────────────────────────────────────────────────────────────
  EffectStyle  _effect  = EffectStyle.pulse;
  ColorPalette _palette = ColorPalette.energy;
  // access
  bool _isLocked          = false;
  late final TextEditingController _lockPinController;
  int  _maxGuests         = 100;
  bool _allowLateJoin     = true;
  // audience
  bool   _allowGuestEffects = false;
  bool   _flashWarning      = true;
  // beat / controls
  bool   _manualBeatMode   = false;
  // flow (phase behaviour)
  int         _startMode       = 0;    // 0=Manual, 1=Scheduled
  TimeOfDay?  _scheduledTime;
  bool        _autoStartArmed  = false;
  Timer?      _countdownTimer;
  int         _holdingEffect   = 1;    // 0=Dark, 1=Branding
  // show
  // access
  bool   _isPublic         = true;
  // status
  EnvCheckResult? _envResult;
  Timer? _uiTimer;

  // ── Event ──────────────────────────────────────────────────────────────────
  late final String _name;
  late final String _code;
  late final String _icon;

  // ── Phase & UI ─────────────────────────────────────────────────────────────
  EventPhase _phase       = EventPhase.idle;
  String?    _activeGroup;
  int        _peakGuests  = 0;

  // ── Presets ────────────────────────────────────────────────────────────────
  List<OrgPreset> _presets = [];


  static const _paletteOrder = [
    ColorPalette.monochrome,
    ColorPalette.nature,
    ColorPalette.opulence,
    ColorPalette.prestige,
    ColorPalette.tenderness,
    ColorPalette.energy,
    ColorPalette.custom,
  ];

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _name     = (widget.event['name'] as String?) ?? 'Event';
    _code     = (widget.event['code'] as String?) ?? '';
    _icon     = (widget.event['icon'] as String?) ?? '🎉';
    _isLocked   = widget.event['is_locked'] == true;
    _isPublic   = widget.event['is_public'] != false;
    _maxGuests  = (widget.event['max_guests'] as int?) ?? 100;
    _lockPinController = TextEditingController(
      text: (widget.event['pin'] as String?) ?? '',
    );
    _audioController = ref.read(audioControllerProvider);
    final s = ref.read(appStateProvider).settings;
    _effect          = s.style;
    _palette         = s.palette;

    _loadPresets();
  }

  // ── Scheduled countdown ────────────────────────────────────────────────────

  Duration? get _scheduledCountdown {
    if (_startMode != 1 || _scheduledTime == null) return null;
    final now    = DateTime.now();
    var   target = DateTime(now.year, now.month, now.day,
        _scheduledTime!.hour, _scheduledTime!.minute);
    if (target.isBefore(now)) target = target.add(const Duration(days: 1));
    return target.difference(now);
  }

  void _startCountdownTimer() {
    _countdownTimer?.cancel();
    _autoStartArmed = true;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final cd = _scheduledCountdown;
      if (cd != null && cd.inSeconds <= 0 && _autoStartArmed &&
          _phase == EventPhase.idle) {
        _autoStartArmed = false;
        _countdownTimer?.cancel();
        _startEvent();
      } else {
        setState(() {});
      }
    });
  }

  void _cancelCountdownTimer() {
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _autoStartArmed  = false;
  }

  @override
  void dispose() {
    _uiTimer?.cancel();
    _countdownTimer?.cancel();
    _audioSub?.cancel();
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
        peakMembers: 0,
      ));
      unawaited(BetaTelemetryService.stopSession());
      Analytics.endSession();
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
      flashWarning:      _flashWarning,
      holdingEffect:     _holdingEffect,
    );
    await ref.read(groupControllerProvider.notifier).startHosting(session);

    _supabaseSessionId = Analytics.startSession();
    _hostingStartedAt  = DateTime.now();
    final optIn = ref.read(analyticsOptInProvider);
    BetaTelemetryService.startSession(_supabaseSessionId, optIn: optIn);
    final vizColors = resolveColors(ref.read(appStateProvider).settings);
    unawaited(SupabaseService.insertAppSession(
      sessionId:     _supabaseSessionId,
      role:          'org_host',
      effect:        _effect.name,
      paletteColors: vizColors.map(colorToHex).join(','),
      appVersion:    AppInfo.version,
      eventCode:     _code,
    ));

    _uiTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    setState(() {
      _isHosting = true;
      _phase     = EventPhase.warmup;
    });
  }

  /// Phase 2: start the light-show visualization (requires mic permission).
  Future<void> _startVisualization() async {
    var status = await Permission.microphone.status;
    if (!status.isGranted) status = await Permission.microphone.request();
    if (!status.isGranted) {
      setState(() => _permissionError = true);
      return;
    }
    setState(() => _permissionError = false);

    await _audioController.start();
    _audioSub = _audioController.analyzedStream.listen(
      _onAnalyzedData, onError: (_) {}, cancelOnError: false,
    );

    setState(() => _phase = EventPhase.live);
    final repo = ref.read(groupRepositoryProvider);
    repo.setShowStarted(true);
    repo.sendShowPhase(1, _holdingEffect);
    _sendSettingsSync();
  }

  /// Pause the visualization — event stays live, guests remain connected.
  void _stopVisualization() {
    _audioSub?.cancel();
    _audioSub = null;
    _audioController.stop();
    final repo = ref.read(groupRepositoryProvider);
    repo.setShowStarted(false);
    repo.sendShowPhase(0, _holdingEffect);
    setState(() {
      _phase     = EventPhase.warmup;
      _lastAudio = null;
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
    _uiTimer?.cancel();
    _uiTimer = null;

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

    setState(() {
      _isHosting   = false;
      _phase       = EventPhase.idle;
      _lastAudio   = null;
      _peakGuests  = 0;
    });
  }

  // ── Env check sheet ────────────────────────────────────────────────────────

  void _showEnvCheckSheet() {
    _cancelCountdownTimer(); // prevent double-start if countdown was armed
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF7F4EE),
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

  // ── Audio frame ────────────────────────────────────────────────────────────

  void _onAnalyzedData(AnalyzedAudio analyzed) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastSyncMs >= _syncIntervalMs) {
      _lastSyncMs = nowMs;
      analyzed.raw.toRawBytesInto(_syncPayloadBuf);
      _syncPayloadFloat[0] = analyzed.bpm;
      _syncPayloadFloat[1] = analyzed.beatPhase;
      _syncPayloadFloat[2] = analyzed.bpmConfidence;
      _syncPayloadFloat[3] = analyzed.energyLevel;
      _syncPayloadBuf.setRange(44, 60, _syncPayloadFloat.buffer.asUint8List());
      _syncPayloadBuf[60] = analyzed.isBeat ? 1 : 0;
      ref.read(groupRepositoryProvider).sendSyncPacket(BinaryPacket(
        type:     PacketType.syncTick,
        sequence: _seq++,
        payload:  _syncPayloadBuf,
      ));
    }
    BetaTelemetryService.onAudioFrame(analyzed);
    if (mounted) setState(() => _lastAudio = analyzed);
  }

  // ── Settings ───────────────────────────────────────────────────────────────

  void _setEffect(EffectStyle style) {
    setState(() => _effect = style);
    ref.read(appStateProvider.notifier).setStyle(style);
    if (_isHosting) _sendSettingsSync();
  }

  void _setPalette(ColorPalette palette) {
    setState(() => _palette = palette);
    ref.read(appStateProvider.notifier).setPalette(palette);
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
    final buf      = Uint8List(61);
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
      backgroundColor: const Color(0xFFF7F4EE),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _ShareSheet(
        qrData: 'https://crowdapp.live/join/$_code',
      ),
    );
  }

  // ── Presets ────────────────────────────────────────────────────────────────

  Future<void> _loadPresets() async {
    final loaded = await OrgPresetStore.load();
    if (mounted) setState(() => _presets = loaded);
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
    await OrgPresetStore.save(updated);
  }

  Future<void> _updatePreset(OrgPreset updated) async {
    final idx = _presets.indexWhere((p) => p.id == updated.id);
    if (idx < 0) return;
    final list = List<OrgPreset>.from(_presets);
    list[idx] = updated;
    setState(() => _presets = list);
    await OrgPresetStore.save(list);
  }

  Future<void> _deletePreset(String id) async {
    final updated = _presets.where((p) => p.id != id).toList();
    setState(() => _presets = updated);
    await OrgPresetStore.save(updated);
  }

  Future<void> _togglePinPreset(String id) async {
    final list = _presets.map((p) =>
        p.id == id ? p.copyWith(pinned: !p.pinned) : p).toList();
    setState(() => _presets = list);
    await OrgPresetStore.save(list);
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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFF7F4EE),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _CreatePresetSheet(
        initialPalette: _palette,
        initialEffect:  _effect,
        paletteOrder:   _paletteOrder,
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
      backgroundColor: const Color(0xFFF7F4EE),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => _CreatePresetSheet(
        initialName:    preset.name,
        initialPalette: preset.palette,
        initialEffect:  preset.effect,
        paletteOrder:   _paletteOrder,
        onSave: (name, palette, effect) => _updatePreset(
          OrgPreset(
            id:           preset.id,
            name:         name,
            palette:      palette,
            effect:       effect,
            customColor1: preset.customColor1,
            customColor2: preset.customColor2,
            customColor3: preset.customColor3,
          ),
        ),
        onDelete: () => _deletePreset(preset.id),
      ),
    );
  }

  void _showDeletePresetDialog(OrgPreset preset) {
    HapticFeedback.mediumImpact();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${preset.name}"?'),
        content: const Text('This preset will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFD94040)),
            onPressed: () {
              Navigator.pop(ctx);
              _deletePreset(preset.id);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  /// Confirms stopping the visualization only (event stays live).
  void _showStopVizDialog() {
    final guests = (ref.read(groupControllerProvider).memberCount - 1)
        .clamp(0, 9999);
    _showHoldDialog(
      title: 'Stop show?',
      body: 'The light show will pause for all $guests connected '
            'guest${guests == 1 ? '' : 's'}. They stay connected.',
      holdLabel: 'Hold to stop show',
      holdColor: const Color(0xFF5E6B73),
      cancelLabel: 'Keep running',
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
    _showHoldDialog(
      title: 'Leave dashboard?',
      body: 'You will need to restart the event from the beginning.',
      holdLabel: 'Hold to exit',
      holdColor: AppColors.textSecondary,
      cancelLabel: 'Stay',
      onConfirm: () { if (mounted) Navigator.pop(context); },
    );
  }

  void _showStopEventDialog({bool popOnConfirm = false}) {
    final guests = (ref.read(groupControllerProvider).memberCount - 1)
        .clamp(0, 9999);
    _showHoldDialog(
      title: 'Stop event?',
      body: guests > 0
          ? 'This will disconnect all $guests guest${guests == 1 ? '' : 's'} immediately.'
          : 'This will end the event and close the lobby.',
      holdLabel: 'Hold to stop event',
      holdColor: const Color(0xFFD94040),
      cancelLabel: 'Keep running',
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
    return ColorPalettes.getByIndex(preset.palette.index).colors.take(2).toList();
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final groupState  = ref.watch(groupControllerProvider);
    final memberCount = groupState.memberCount;
    final guests      = (memberCount - 1).clamp(0, 9999);
    final settings    = ref.watch(appStateProvider).settings;
    final vizColors   = resolveColors(settings);
    const accent      = Color(0xFF1FA2AD);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_activeGroup != null) {
            setState(() => _activeGroup = null);
          } else {
            _showExitDialog();
          }
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF7F4EE),
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(guests, accent),
              _buildMiniViz(vizColors, guests),
              if (_permissionError) _buildPermissionError(),
              Expanded(
                child: SingleChildScrollView(
                  physics: const ClampingScrollPhysics(),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                        context.dp(16), context.dp(10),
                        context.dp(16), context.dp(16)),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildPresetStrip(accent),
                        SizedBox(height: context.dp(8)),
                        _buildSettingGroups(accent, groupState, guests),
                      ],
                    ),
                  ),
                ),
              ),
              _buildBottomBar(guests, accent),
            ],
          ),
        ),
      ),
    );
  }

  // ── Header ─────────────────────────────────────────────────────────────────

  Widget _buildHeader(int guests, Color accent) {
    final (dotColor, statusText) = switch (_phase) {
      EventPhase.idle                              => (const Color(0xFFB0BEC5), 'Offline'),
      EventPhase.testing || EventPhase.warmup ||
      EventPhase.live                              => (
          const Color(0xFF2EAD6E),
          'Online · $guests',
        ),
    };

    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(4), context.dp(8), context.dp(16), 0),
      child: Row(
        children: [
          IconButton(
            onPressed: _showExitDialog,
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
            iconSize: context.dp(20),
            color: const Color(0xFF121717),
          ),
          SizedBox(width: context.dp(2)),
          Text(_icon, style: TextStyle(fontSize: context.sp(20))),
          SizedBox(width: context.dp(8)),
          Expanded(
            child: Text(
              _name,
              style: TextStyle(
                fontSize: context.sp(17),
                fontWeight: FontWeight.w700,
                color: const Color(0xFF121717),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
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
          height: context.dp(120),
          width:  double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              CustomPaint(
                painter: _MiniVizPainter(
                  audio:     _lastAudio,
                  colors:    vizColors,
                  isLive:    isLive,
                  effect:    _effect,
                ),
              ),
              // Warmup: show the actual waiting screen guests will see
              if (isWarmup)
                _WaitingPreviewAnim(
                  effect:    _holdingEffect,
                  eventName: _name,
                ),
            ],
          ),
        ),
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
          color: const Color(0xFFFFEBEB),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(Icons.mic_off_rounded,
                color: Color(0xFFB22222), size: 16),
            const SizedBox(width: 8),
            Text('Microphone permission required',
                style: TextStyle(
                    fontSize: context.sp(12),
                    color: const Color(0xFFB22222))),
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

  // ── Preset strip ───────────────────────────────────────────────────────────

  Widget _buildPresetStrip(Color accent) {
    return Container(
      decoration: BoxDecoration(
        color:        Colors.white,
        borderRadius: BorderRadius.circular(context.dp(12)),
        border:       Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(12), context.dp(9), context.dp(12), context.dp(9)),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded,
                    size: context.dp(16), color: AppColors.textSecondary),
                SizedBox(width: context.dp(8)),
                Text('Presets',
                    style: TextStyle(
                        fontSize:   context.sp(13),
                        fontWeight: FontWeight.w600,
                        color:      AppColors.textPrimary)),
              ],
            ),
          ),
          // Grid or empty state
          Builder(builder: (context) {
            final pinned = _presets.where((p) => p.pinned).toList();
            if (pinned.isEmpty) {
              return Padding(
                padding: EdgeInsets.fromLTRB(
                    context.dp(12), 0, context.dp(12), context.dp(12)),
                child: Text('Tap ★ on a preset in Show to pin it here.',
                    style: TextStyle(
                        fontSize: context.sp(12),
                        color:    AppColors.textSecondary)),
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Divider(height: 1, color: AppColors.border),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                      context.dp(12), context.dp(8), context.dp(12), context.dp(10)),
                  child: GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount:   4,
                      crossAxisSpacing: context.dp(6),
                      mainAxisSpacing:  context.dp(6),
                      childAspectRatio: 1.875,
                    ),
                    itemCount: pinned.length.clamp(0, 8),
                    itemBuilder: (_, i) {
                      final preset   = pinned[i];
                      final isActive = preset.palette == _palette &&
                          preset.effect == _effect;
                      return _buildMiniPresetCard(preset, isActive, accent);
                    },
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  // ── Setting groups ─────────────────────────────────────────────────────────

  Widget _buildSettingGroups(Color accent, GroupState groupState, int guests) {
    final groups = [
      // ── appearance & guests ──────────────────────────────────────────────
      (key: 'show', icon: Icons.auto_awesome_rounded, title: 'Show',
       subtitle: 'Light effect & presets',
       content: _buildShowContent(accent)),
      (key: 'flow', icon: Icons.timeline_rounded, title: 'Flow',
       subtitle: 'Event timing & flow',
       content: _buildFlowContent(accent)),
      (key: 'controls', icon: Icons.tune_rounded, title: 'Controls',
       subtitle: 'Beat detection & manual mode',
       content: _buildBeatContent(accent)),
      (key: 'audience', icon: Icons.people_rounded, title: 'Audience',
       subtitle: 'Guest permissions & warnings',
       content: _buildAudienceContent(accent)),
      (key: 'access', icon: Icons.key_rounded, title: 'Access',
       subtitle: 'Visibility, PIN & guest limit',
       content: _buildAccessContent(accent)),
      // ── organizer only ───────────────────────────────────────────────────
      (key: 'status', icon: Icons.monitor_heart_outlined, title: 'Status',
       subtitle: 'Live event diagnostics',
       content: _buildStatusContent(accent, groupState, guests)),
    ];

    if (_activeGroup == null) {
      return Container(
        decoration: BoxDecoration(
          color:        Colors.white,
          borderRadius: BorderRadius.circular(context.dp(12)),
          border:       Border.all(color: AppColors.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < groups.length; i++) ...[
              if (i > 0) const Divider(height: 1, color: AppColors.border),
              _buildGroupRow(
                key:      groups[i].key,
                icon:     groups[i].icon,
                title:    groups[i].title,
                subtitle: groups[i].subtitle,
                accent:   accent,
                isFirst:  i == 0,
                isLast:   i == groups.length - 1,
              ),
            ],
          ],
        ),
      );
    }

    final g = groups.firstWhere((g) => g.key == _activeGroup);
    return _buildGroupDetail(
      icon:     g.icon,
      title:    g.title,
      subtitle: g.subtitle,
      accent:   accent,
      content:  g.content,
    );
  }

  Widget _buildGroupRow({
    required String   key,
    required IconData icon,
    required String   title,
    required String   subtitle,
    required Color    accent,
    required bool     isFirst,
    required bool     isLast,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.vertical(
        top:    isFirst ? Radius.circular(context.dp(12)) : Radius.zero,
        bottom: isLast  ? Radius.circular(context.dp(12)) : Radius.zero,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => setState(() => _activeGroup = key),
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: context.dp(12), vertical: context.dp(9)),
            child: Row(
              children: [
                Icon(icon, size: context.dp(20), color: accent),
                SizedBox(width: context.dp(10)),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize:   context.sp(13),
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
                    size: context.dp(18), color: AppColors.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGroupDetail({
    required IconData icon,
    required String   title,
    required String   subtitle,
    required Color    accent,
    required Widget   content,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(context.dp(12)),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header — styled exactly like a group row, tinted to show it's active
          ClipRRect(
            borderRadius: BorderRadius.vertical(
                top: Radius.circular(context.dp(11))),
            child: Material(
              color: accent.withValues(alpha: 0.06),
              child: InkWell(
                onTap: () => setState(() => _activeGroup = null),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                      horizontal: context.dp(12), vertical: context.dp(9)),
                  child: Row(
                    children: [
                      Icon(Icons.arrow_back_ios_new_rounded,
                          size: context.dp(13), color: accent),
                      SizedBox(width: context.dp(6)),
                      Icon(icon, size: context.dp(20), color: accent),
                      SizedBox(width: context.dp(10)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize:   context.sp(13),
                                    fontWeight: FontWeight.w600,
                                    color:      AppColors.textPrimary)),
                            Text(subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: context.sp(11),
                                    color:    AppColors.textSecondary)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Divider(height: 1, color: accent.withValues(alpha: 0.2)),
          content,
        ],
      ),
    );
  }

  Widget _buildAccessContent(Color accent) {
    final isLive = _phase == EventPhase.live;
    return Opacity(
      opacity: isLive ? 0.45 : 1.0,
      child: IgnorePointer(
        ignoring: isLive,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ToggleRow(
              icon:      Icons.public_rounded,
              title:     'Public event',
              subtitle:  'Visible in public event list',
              value:     _isPublic,
              onChanged: (v) => setState(() => _isPublic = v),
              accent:    accent,
            ),
            const Divider(height: 1, color: AppColors.border),
            _StepperRow(
              icon:     Icons.people_outline_rounded,
              title:    'Max guests',
              subtitle: 'Limit how many can join',
              value:    _maxGuests,
              min:      10, max: 500, step: 10,
              onChanged: (v) => setState(() => _maxGuests = v),
              accent:   accent,
            ),
            const Divider(height: 1, color: AppColors.border),
            _ToggleRow(
              icon:      Icons.lock_outline_rounded,
              title:     'Lock event',
              subtitle:  'Require PIN to join',
              value:     _isLocked,
              onChanged: (v) => setState(() => _isLocked = v),
              accent:    accent,
            ),
            if (_isLocked) ...[
              const Divider(height: 1, color: AppColors.border),
              Padding(
                padding: EdgeInsets.fromLTRB(
                    context.dp(16), context.dp(10),
                    context.dp(16), context.dp(12)),
                child: TextField(
                  controller: _lockPinController,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'PIN',
                    prefixIcon: Icon(Icons.pin_outlined, size: context.dp(18)),
                    counterText: '',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: AppColors.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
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
              icon:      Icons.login_rounded,
              title:     'Late join',
              subtitle:  'Allow joining after show starts',
              value:     _allowLateJoin,
              onChanged: (v) => setState(() => _allowLateJoin = v),
              accent:    accent,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAudienceContent(Color accent) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ToggleRow(
          icon:      Icons.people_alt_outlined,
          title:     'Guest effects',
          subtitle:  'Guests choose their own effect',
          value:     _allowGuestEffects,
          onChanged: (v) {
            setState(() => _allowGuestEffects = v);
            if (_isHosting) _sendSettingsSync();
          },
          accent:    accent,
        ),
        const Divider(height: 1, color: AppColors.border),
        _ToggleRow(
          icon:      Icons.warning_amber_rounded,
          title:     'Flash warning',
          subtitle:  'Guests see photosensitivity notice',
          value:     _flashWarning,
          onChanged: (v) => setState(() => _flashWarning = v),
          accent:    accent,
        ),
      ],
    );
  }

  Widget _buildBeatContent(Color accent) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ToggleRow(
          icon:      Icons.touch_app_outlined,
          title:     'Manual beat',
          subtitle:  'Tap screen to trigger beats',
          value:     _manualBeatMode,
          onChanged: (v) => setState(() => _manualBeatMode = v),
          accent:    accent,
        ),
        if (_isHosting && _manualBeatMode) ...[
          const Divider(height: 1, color: AppColors.border),
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(16), context.dp(10),
                context.dp(16), context.dp(10)),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _showBeatPad,
                icon:  Icon(Icons.radio_button_checked_rounded,
                    size: context.dp(16)),
                label: const Text('Open Beat Pad'),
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
                context.dp(16), context.dp(10),
                context.dp(16), context.dp(10)),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded,
                    size: context.dp(16), color: AppColors.textSecondary),
                SizedBox(width: context.dp(10)),
                Expanded(
                  child: Text('Automatic – beat detected from mic',
                      style: TextStyle(
                          fontSize: context.sp(12),
                          color:    AppColors.textSecondary)),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }


  // ── Flow group ─────────────────────────────────────────────────────────────

  Widget _buildFlowContent(Color accent) {
    const holdLabels = ['Dark', 'Branding'];

    Widget trailingChips(List<String> labels, int selected, void Function(int) onSelect) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(labels.length, (i) {
          final sel = i == selected;
          return Padding(
            padding: EdgeInsets.only(left: i > 0 ? context.dp(5) : 0),
            child: GestureDetector(
              onTap: () => onSelect(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: EdgeInsets.symmetric(
                    horizontal: context.dp(10), vertical: context.dp(5)),
                decoration: sel
                    ? BoxDecoration(color: accent, borderRadius: BorderRadius.circular(7), border: Border.all(color: accent))
                    : BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(7), border: Border.all(color: AppColors.border)),
                child: Text(labels[i],
                    style: TextStyle(fontSize: context.sp(12), fontWeight: FontWeight.w600,
                        color: sel ? Colors.white : AppColors.textSecondary)),
              ),
            ),
          );
        }),
      );
    }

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
      children: [

        // ── Start mode ────────────────────────────────────────────────────────
        Padding(
          padding: EdgeInsets.fromLTRB(
              context.dp(16), context.dp(4), context.dp(12), context.dp(4)),
          child: Row(
            children: [
              Icon(Icons.play_circle_outline_rounded,
                  size: context.dp(18), color: AppColors.textSecondary),
              SizedBox(width: context.dp(10)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Start',
                        style: TextStyle(fontSize: context.sp(13),
                            fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
                    Text(_startMode == 0
                            ? 'Starts immediately on tap'
                            : 'Starts at scheduled time',
                        style: TextStyle(fontSize: context.sp(11),
                            color: AppColors.textSecondary)),
                  ],
                ),
              ),
              trailingChips(['Manual', 'Scheduled'], _startMode, (i) {
                setState(() {
                  _startMode = i;
                  if (i == 1 && _scheduledTime == null) {
                    final now = DateTime.now();
                    final next = now.minute == 0 && now.second == 0
                        ? now
                        : DateTime(now.year, now.month, now.day, now.hour + 1);
                    _scheduledTime = TimeOfDay(hour: next.hour % 24, minute: 0);
                  }
                });
                if (i == 0) _cancelCountdownTimer();
              }),
            ],
          ),
        ),

        // ── Scheduled time sub-card ───────────────────────────────────────────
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
                      }),
                    ],
                  ),
                  SizedBox(height: context.dp(6)),
                  Text('Keep app open · Be at the venue',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: context.sp(11),
                          color:    AppColors.textSecondary)),
                ],
              ),
            ),
          ),

        // ── Waiting screen ────────────────────────────────────────────────────
        const Divider(height: 1, color: AppColors.border),
        Padding(
          padding: EdgeInsets.fromLTRB(
              context.dp(16), context.dp(4), context.dp(12), context.dp(4)),
          child: Row(
            children: [
              Icon(Icons.hourglass_empty_rounded,
                  size: context.dp(18), color: AppColors.textSecondary),
              SizedBox(width: context.dp(10)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Waiting screen',
                        style: TextStyle(fontSize: context.sp(13),
                            fontWeight: FontWeight.w500, color: AppColors.textPrimary)),
                    Text(holdLabels[_holdingEffect],
                        style: TextStyle(fontSize: context.sp(11),
                            color: AppColors.textSecondary)),
                  ],
                ),
              ),
              GestureDetector(
                onTap: () => _showWaitingPreviewSheet(accent),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Preview',
                        style: TextStyle(fontSize: context.sp(12),
                            fontWeight: FontWeight.w600, color: accent)),
                    SizedBox(width: context.dp(2)),
                    Icon(Icons.arrow_forward_ios_rounded,
                        size: context.dp(11), color: accent),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ── Waiting screen preview ─────────────────────────────────────────────────

  void _showWaitingPreviewSheet(Color accent) {
    const holdLabels = ['Dark', 'Branding'];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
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
                  Text('Waiting screen',
                      style: TextStyle(fontSize: context.sp(15),
                          fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                  SizedBox(height: context.dp(4)),
                  Text('Guests see this before the show starts',
                      style: TextStyle(fontSize: context.sp(12),
                          color: AppColors.textSecondary)),
                  SizedBox(height: context.dp(20)),

                  // ── Phone preview mockup ─────────────────────────────────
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
                          effect: _holdingEffect,
                          eventName: _name),
                    ),
                  ),
                  SizedBox(height: context.dp(20)),

                  // ── Chip selector ────────────────────────────────────────
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(holdLabels.length, (i) {
                      final sel = i == _holdingEffect;
                      return Padding(
                        padding: EdgeInsets.only(left: i > 0 ? context.dp(8) : 0),
                        child: GestureDetector(
                          onTap: () {
                            setState(() => _holdingEffect = i);
                            setSheet(() {});
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            padding: EdgeInsets.symmetric(
                                horizontal: context.dp(16), vertical: context.dp(8)),
                            decoration: sel
                                ? BoxDecoration(color: accent,
                                    borderRadius: BorderRadius.circular(8))
                                : BoxDecoration(color: Colors.white,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: AppColors.border)),
                            child: Text(holdLabels[i],
                                style: TextStyle(fontSize: context.sp(13),
                                    fontWeight: FontWeight.w600,
                                    color: sel ? Colors.white : AppColors.textSecondary)),
                          ),
                        ),
                      );
                    }),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  // ── Status group ───────────────────────────────────────────────────────────

  Widget _buildStatusContent(Color accent, GroupState groupState, int guests) {
    final bpm      = _lastAudio?.bpm;
    final isActive = _phase != EventPhase.idle;
    final duration = _hostingStartedAt != null
        ? DateTime.now().difference(_hostingStartedAt!)
        : null;

    String fmtDuration(Duration d) {
      final h = d.inHours;
      final m = d.inMinutes.remainder(60);
      final s = d.inSeconds.remainder(60);
      if (h > 0) return '${h}h ${m}m';
      if (m > 0) return '${m}m ${s.toString().padLeft(2, '0')}s';
      return '${s}s';
    }

    final phaseColor = switch (_phase) {
      EventPhase.idle                         => AppColors.textSecondary,
      EventPhase.testing || EventPhase.warmup => const Color(0xFFF59E0B),
      EventPhase.live                         => const Color(0xFF2EAD6E),
    };
    final phaseLabel = switch (_phase) {
      EventPhase.idle                         => 'Offline',
      EventPhase.testing || EventPhase.warmup => 'Starting',
      EventPhase.live                         => 'Online',
    };

    Widget infoRow(IconData icon, String label, String value,
        {Color? valueColor}) {
      return Padding(
        padding: EdgeInsets.fromLTRB(
            context.dp(16), context.dp(8), context.dp(16), context.dp(8)),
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
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        infoRow(Icons.lens_rounded, 'Phase', phaseLabel,
            valueColor: phaseColor),
        const Divider(height: 1, color: AppColors.border),
        infoRow(Icons.people_rounded, 'Guests',
            isActive ? '$guests / $_maxGuests' : '–'),
        if (isActive && _maxGuests > 0) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(42), 0, context.dp(16), context.dp(6)),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: (guests / _maxGuests).clamp(0.0, 1.0),
                backgroundColor: AppColors.border,
                color: accent,
                minHeight: 3,
              ),
            ),
          ),
        ],
        const Divider(height: 1, color: AppColors.border),
        infoRow(
          Icons.wifi_rounded, 'Network',
          _envResult == null
              ? '–'
              : (_envResult!.nanAvailable ? 'Wi-Fi Aware' : 'WiFi'),
        ),
        const Divider(height: 1, color: AppColors.border),
        infoRow(Icons.graphic_eq_rounded, 'BPM',
            bpm != null && bpm > 0 ? '${bpm.round()}' : '–'),
        if (isActive) ...[
          const Divider(height: 1, color: AppColors.border),
          infoRow(Icons.speed_rounded, 'Latency',
              '${groupState.latencyMs.round()} ms'),
          const Divider(height: 1, color: AppColors.border),
          infoRow(Icons.timer_outlined, 'Duration',
              duration != null ? fmtDuration(duration) : '–'),
        ],
      ],
    );
  }

  // ── Show group ─────────────────────────────────────────────────────────────

  Widget _buildShowContent(Color accent) {
    const effectLabels = ['Basic', 'Pulse', 'Flow', 'Flash'];

    Widget chipRow({
      required int count,
      required int selected,
      required List<String> labels,
      required void Function(int) onSelect,
    }) {
      return Row(
        children: List.generate(count, (i) {
          final sel    = i == selected;
          final isLast = i == count - 1;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: isLast ? 0 : context.dp(6)),
              child: GestureDetector(
                onTap: () => onSelect(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: EdgeInsets.symmetric(vertical: context.dp(8)),
                  decoration: sel
                      ? BoxDecoration(
                          color:        accent,
                          borderRadius: BorderRadius.circular(8),
                          border:       Border.all(color: accent))
                      : BoxDecoration(
                          color:        Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border:       Border.all(color: AppColors.border)),
                  child: Text(labels[i],
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize:   context.sp(12),
                          fontWeight: FontWeight.w600,
                          color: sel ? Colors.white : AppColors.textSecondary)),
                ),
              ),
            ),
          );
        }),
      );
    }

    Widget section(String label, Widget child) => Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(12), context.dp(10), context.dp(12), context.dp(10)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize:   context.sp(11),
                  fontWeight: FontWeight.w600,
                  color:      AppColors.textSecondary)),
          SizedBox(height: context.dp(6)),
          child,
        ],
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        section('Effect', chipRow(
          count:    EffectStyle.values.length,
          selected: _effect.index,
          labels:   effectLabels,
          onSelect: (i) => _setEffect(EffectStyle.values[i]),
        )),

        // ── Presets ─────────────────────────────────────────────────────────
        const Divider(height: 1, color: AppColors.border),
        Padding(
          padding: EdgeInsets.fromLTRB(
              context.dp(12), context.dp(8), context.dp(8), context.dp(4)),
          child: Row(
            children: [
              Text('Presets',
                  style: TextStyle(
                      fontSize:   context.sp(12),
                      fontWeight: FontWeight.w600,
                      color:      AppColors.textSecondary)),
              const Spacer(),
              GestureDetector(
                onTap: _showCreatePresetSheet,
                child: Padding(
                  padding: EdgeInsets.all(context.dp(4)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded,
                          size: context.dp(15), color: accent),
                      SizedBox(width: context.dp(3)),
                      Text('New',
                          style: TextStyle(
                              fontSize:   context.sp(12),
                              fontWeight: FontWeight.w600,
                              color:      accent)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_presets.isEmpty)
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(12), context.dp(2), context.dp(12), context.dp(12)),
            child: Text(
              'No presets yet — tap New to save the current look.',
              style: TextStyle(
                  fontSize: context.sp(12),
                  color:    AppColors.textSecondary),
            ),
          )
        else
          Padding(
            padding: EdgeInsets.fromLTRB(
                context.dp(12), context.dp(4), context.dp(12), context.dp(10)),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount:   4,
                crossAxisSpacing: context.dp(6),
                mainAxisSpacing:  context.dp(6),
                childAspectRatio: 1.875,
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
          ),
      ],
    );
  }

  // ── Bottom bar ─────────────────────────────────────────────────────────────

  Widget _buildIdleBar(Color accent) {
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
                    'Starts in ${fmtCd(cd)}',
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
                  label: Text(hasSchedule ? 'Schedule event' : 'Start event'),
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
                onPressed: () => _showStopEventDialog(popOnConfirm: true),
                icon:  Icon(Icons.stop_rounded, size: context.dp(17)),
                label: const Text('Stop event'),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Color(0xFFD94040)),
                  foregroundColor: const Color(0xFFD94040),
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
                  label: const Text('Start show'),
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
            label: const Text('Stop show'),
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

  Color get _c1 => colors.isNotEmpty ? colors[0] : const Color(0xFF1FA2AD);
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
                  color: Color(0xFF2EAD6E), shape: BoxShape.circle,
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
                    color:       Color(0xFF1FA2AD),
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
    const accent  = Color(0xFF1FA2AD);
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
  final Color initialColor3;
  final void Function(Color, Color, Color) onConfirm;

  const _DashColorPickerSheet({
    required this.initialColor1,
    required this.initialColor2,
    required this.initialColor3,
    required this.onConfirm,
  });

  @override
  State<_DashColorPickerSheet> createState() => _DashColorPickerSheetState();
}

class _DashColorPickerSheetState extends State<_DashColorPickerSheet> {
  late Color _color1;
  late Color _color2;
  late Color _color3;
  int _editingIndex = 0;

  static const List<Color> _presets = [
    Color(0xFFFFFFFF), Color(0xFF1A1A1A), Color(0xFFC41E3A), Color(0xFFFF6F61),
    Color(0xFFE8B4B8), Color(0xFFD4AF37), Color(0xFF9CAF88), Color(0xFF008080),
    Color(0xFF00E5FF), Color(0xFF1B3A5C), Color(0xFF5B2C6F), Color(0xFFFF4081),
    Color(0xFFFF9800), Color(0xFFFFEB3B), Color(0xFF4CAF50), Color(0xFF2196F3),
  ];

  @override
  void initState() {
    super.initState();
    _color1 = widget.initialColor1;
    _color2 = widget.initialColor2;
    _color3 = widget.initialColor3;
  }

  void _setActiveColor(Color color) {
    setState(() {
      if (_editingIndex == 0)      { _color1 = color; }
      else if (_editingIndex == 1) { _color2 = color; }
      else                         { _color3 = color; }
    });
  }

  Color get _activeColor {
    if (_editingIndex == 0) return _color1;
    if (_editingIndex == 1) return _color2;
    return _color3;
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;
    const accent    = Color(0xFF1FA2AD);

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
            'Custom colors',
            style: TextStyle(
              fontSize:   context.sp(17),
              fontWeight: FontWeight.w700,
              color:      AppColors.textSection,
            ),
          ),
          SizedBox(height: context.dp(14)),
          Row(
            children: [
              _buildColorCard(0, _color1, 'Color 1', accent),
              SizedBox(width: context.dp(8)),
              _buildColorCard(1, _color2, 'Color 2', accent),
              SizedBox(width: context.dp(8)),
              _buildColorCard(2, _color3, 'Accent',  accent),
            ],
          ),
          SizedBox(height: context.dp(14)),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 8, crossAxisSpacing: 8, mainAxisSpacing: 8,
            ),
            itemCount: _presets.length,
            itemBuilder: (context, index) {
              final color    = _presets[index];
              final isActive = _activeColor == color;
              return GestureDetector(
                onTap: () {
                  _setActiveColor(color);
                  if (_editingIndex < 2) setState(() => _editingIndex += 1);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 100),
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isActive
                          ? accent
                          : (color == const Color(0xFFFFFFFF)
                              ? const Color(0xFFDDDDDD)
                              : Colors.transparent),
                      width: isActive ? 2.5 : 1,
                    ),
                  ),
                ),
              );
            },
          ),
          SizedBox(height: context.dp(12)),
          _DashHueBar(
            selectedColor:   _activeColor,
            onColorSelected: (color) {
              _setActiveColor(color);
              if (_editingIndex < 2) setState(() => _editingIndex += 1);
            },
          ),
          SizedBox(height: context.dp(16)),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                widget.onConfirm(_color1, _color2, _color3);
                Navigator.pop(context);
              },
              style: FilledButton.styleFrom(
                  minimumSize: Size(0, context.dp(50))),
              child: const Text('Apply'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorCard(int index, Color color, String label, Color accent) {
    final isActive = _editingIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _editingIndex = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          height: context.dp(58),
          decoration: BoxDecoration(
            color:        color,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive ? accent : Colors.black12,
              width: isActive ? 2.5 : 1.0,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize:   context.sp(12),
                fontWeight: FontWeight.w600,
                color: color.computeLuminance() > 0.5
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

  const _StepperRow({
    required this.icon, required this.title, required this.subtitle,
    required this.value, required this.min, required this.max,
    required this.step, required this.onChanged, required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          context.dp(16), context.dp(4), context.dp(12), context.dp(4)),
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
          context.dp(16), context.dp(4),
          context.dp(8),  context.dp(4)),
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

  const _EnvCheckSheet({required this.wifiAware, required this.onStart});

  @override
  State<_EnvCheckSheet> createState() => _EnvCheckSheetState();
}

class _EnvCheckSheetState extends State<_EnvCheckSheet> {
  late final OrgEnvTester _tester;
  StreamSubscription<List<EnvCheckStep>>? _sub;
  List<EnvCheckStep> _steps = [];
  EnvCheckResult?    _result;

  static const _accent = Color(0xFF1FA2AD);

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
    if (r.nanAvailable && r.wifiOk) {
      return 'Ready · ~${r.estimatedCapacity} devices (Wi-Fi Aware + WiFi)';
    } else if (r.nanAvailable) {
      return 'Ready · ~${r.estimatedCapacity} devices via Wi-Fi Aware';
    } else {
      return 'Ready · ~${r.estimatedCapacity} devices via WiFi';
    }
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
          color: Color(0xFFF7F4EE),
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
                      ? const Color(0xFFE8F5E9)
                      : const Color(0xFFFFEBEB),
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
                          ? const Color(0xFF2E7D32)
                          : const Color(0xFFB22222),
                    ),
                    SizedBox(width: context.dp(8)),
                    Expanded(
                      child: Text(
                        _capacityLine(_result!),
                        style: TextStyle(
                          fontSize:   context.sp(12),
                          fontWeight: FontWeight.w500,
                          color: canStart
                              ? const Color(0xFF2E7D32)
                              : const Color(0xFFB22222),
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
                            : 'Start event',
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
      EnvCheckStatus.ok      => (Icons.check_circle_rounded,   const Color(0xFF2EAD6E)),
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

  const _CreatePresetSheet({
    this.initialName,
    required this.initialPalette,
    required this.initialEffect,
    required this.paletteOrder,
    required this.onSave,
    this.onDelete,
  });

  @override
  State<_CreatePresetSheet> createState() => _CreatePresetSheetState();
}

class _CreatePresetSheetState extends State<_CreatePresetSheet> {
  late ColorPalette _palette;
  late EffectStyle  _effect;
  late final TextEditingController _nameController;

  static const _accent = Color(0xFF1FA2AD);

  bool get _isEditing => widget.initialName != null;

  @override
  void initState() {
    super.initState();
    _palette        = widget.initialPalette;
    _effect         = widget.initialEffect;
    _nameController = TextEditingController(text: widget.initialName ?? '');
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
          color: Color(0xFFF7F4EE),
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
                        size: context.dp(20), color: const Color(0xFFD94040)),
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
                    ? const [Color(0xFF00E5FF), Color(0xFFFF4081), Color(0xFFFFFFFF)]
                    : ColorPalettes.getByIndex(p.index).colors;
                return _DashPaletteCard(
                  colors:     pColors,
                  isSelected: p == _palette,
                  isCustom:   p == ColorPalette.custom,
                  onTap: () => setState(() => _palette = p),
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
    const accent    = Color(0xFF1FA2AD);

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

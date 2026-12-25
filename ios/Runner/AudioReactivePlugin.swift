import Flutter
import UIKit
import AVFoundation
import CallKit
import Accelerate
import CoreML

public class AudioReactivePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private var eventSink: FlutterEventSink?
    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?

    // Audio Engine
    private let audioEngine = AVAudioEngine()
    private var isRunning = false
    /// issue-172: what iOS last did to the audio session, for the log when the
    /// frames stop. Numbers and reasons only.
    private var audioNotes: [String] = []
    private var configObserver: NSObjectProtocol?

    /// issue-176 (dark native_audio_fast_restart): bring the microphone back
    /// after 1 s without frames instead of waiting 4 s for Dart's watchdog.
    private var fastRestart = false
    private var stallTimer: Timer?
    private var lastFastRestartAt = 0.0
    private let callObserver = CXCallObserver()
    private let frameLock = NSLock()
    /// 0 = no frame since capture (re)started, so a slow start is not a stall.
    private var lastFrameAt = 0.0
    private static let stallSec = 1.0
    private static let fastRestartGapSec = 3.0

    // Configuration
    private var featureHz: Double = 45.0
    private var bufferSize: AVAudioFrameCount = 512
    private var lastFeatureTime: TimeInterval = 0

    // Main FFT (512-point) — pre-allocated working arrays
    private let fftSize = 512
    private let log2n: vDSP_Length = 9  // log2(512)
    private var fftSetup: FFTSetup?
    private var hannWindow: [Float]
    private var windowedSamples: [Float]
    private var fftRealPart: [Float]
    private var fftImagPart: [Float]
    private var fftMagnitudes: [Float]

    // Sub-bass ring buffer + 2048-point FFT for frequencies below 94 Hz
    // At 48kHz, 2048-point FFT gives binHz = 23.44 Hz, resolving 20-60 Hz sub-bass
    private let subBassSize = 2048
    private let subBassLog2n: vDSP_Length = 11  // log2(2048)
    private var subBassFftSetup: FFTSetup?
    private var subBassHannWindow: [Float]
    private var subBassRingBuf: [Float]
    private var subBassRingPos = 0
    private var subBassRingFilled = false
    private var lastSubBassValue: Float = 0
    // Telemetry-only: unclamped bass band — the 0–1 clamp in computeBands
    // saturates at loud venues, making the logged bass channel constant 1.0.
    private var lastBassRaw: Float = 0
    // Per-band running-max normalization (2026-07-10) — ON by default since
    // A/B verification (native_band_norm_enabled=0 is the remote kill switch).
    // bass_raw telemetry showed band FFT
    // means 50-100× above the 1.0 clamp: bands pin at 1.0 whenever music
    // plays. When enabled, each band is normalized by its own slow-decay
    // running max (osfRunningMax pattern, frozen during silence).
    private var bandNormEnabled = true
    private var bandRunningMax = [Float](repeating: 0.01, count: 6)
    private var subBassRunningMax: Float = 0.01
    // Pre-allocated working arrays for sub-bass FFT
    private var subBassWindowedSamples: [Float]
    private var subBassRealPart: [Float]
    private var subBassImagPart: [Float]
    private var subBassMagnitudes: [Float]

    // DSP State
    private var env: Float = 0
    private var onsetValue: Float = 0
    private var prevEnv: Float = 0

    // Spectral flux state
    private var prevMagnitudes: [Float]?
    private var spectralFluxValue: Float = 0

    // ─── Tempo tracking: Resonant Filter Bank + PLL ──────────────────────────
    // 29 BPM candidates: 60–200 BPM in 5-BPM steps
    private let tempoCandidates: [Float] = [
        60, 65, 70, 75, 80, 85, 90, 95, 100, 105, 110,
        115, 120, 125, 130, 135, 140, 145, 150, 155, 160,
        165, 170, 175, 180, 185, 190, 195, 200
    ]
    // One resonator per BPM candidate — accumulates OSF autocorrelation
    private var resonators = [Float](repeating: 0, count: 29)

    // OSF ring buffer: 180 slots, one per tempo update (the buffer callback).
    // At 48 kHz / 512 that is ~1.9 s of history; the old "4 seconds at 45 Hz"
    // only holds if updates arrive at the feature rate.
    private var osfRing = [Float](repeating: 0, count: 180)
    private var osfRingHead = 0
    private var osfRingCount = 0

    // PLL oscillator state
    private var pllPhase: Float = 0       // 0.0–1.0, 0 = on beat
    private var pllPeriodMs: Float = 500  // Initial: 120 BPM
    private var lastPllTimeMs: TimeInterval = 0
    private var lastBeatMs: TimeInterval = 0  // refractory: timestamp of last nativeIsBeat=true
    private var lastTempoUpdateMs: TimeInterval = 0  // for actual frame-interval measurement

    // BPM memory: last confident tempo, for fast re-lock after breakdown
    private var memorizedBpm: Float = 0

    // pll_tempo_inject (2026-09-26, dark) — see the Kotlin plugin.
    private var pllTempoInject = false
    private var publishedBpm: Float = 0
    private var publishedAt: TimeInterval = 0
    private var memorizedOnsetCount = 0

    // Resonator Bank v2 (`nb_v2`, Android parity): 71 candidates (60..200 in 2-BPM steps),
    // 400-slot ring (4.27 s @ 48kHz/512), fractional linear interpolation, 3-period comb.
    private var nbV2 = false
    private var nbV2KickMix: Float = 0.7
    private var pllKickPhase = false
    private let nbCands: [Float] = stride(from: Float(60), through: 200, by: 2).map { $0 }
    private var nbRes = [Float](repeating: 0, count: 71)
    private var nbRing = [Float](repeating: 0, count: 400)
    private var nbRingHead = 0
    private var nbRingCount = 0
    private var nbWinner = -1
    private var nbStableBpm: Float = 0
    private var nbStableHops = 0
    private var nbPrevKickE: Float = 0
    private var nbKickMax: Float = 1e-6
    private var bankBpm: Float = 0
    private var bankConf: Float = 0
    private var nativeSalience: Float = 0

    // Spectral whitening & SuperFlux (`computeMelWeightedOsf`, Android parity)
    private var whiteningEnabled = false
    private var superfluxEnabled = false
    private var whiteningPeaks = [Float](repeating: 1e-4, count: 256)
    private var osfMagCurrent = [Float](repeating: 0, count: 256)
    private var osfMagPrev = [Float](repeating: 0, count: 256)
    private var osfMagInitialized = false

    // Octave stickiness (`native_octave_fix_enabled`, `native_octave_sticky_frames`)
    private var octaveFixEnabled = true
    private var octaveStickyFrames = 135
    private var octaveChallengeFrames = 0

    // Mel-weighted OSF state (replaces spectral flux)
    private var osfRunningMax: Float = 0.01

    // Silence gate / breakdown tracking (Android parity)
    private var isSilent = false
    private var silentFrameCount = 0
    private var wasInBreakdown = false

    // Output values set each feature frame
    private var nativeTempoBpm: Float = 0
    private var nativeTempoConf: Float = 0
    private var nativeBeatPhase: Float = 0
    // `nativeIsBeat` must not be clobbered by the feature-send reset if another
    // beat fires in the same buffer pass. We accumulate into a pending counter
    // and expose a boolean that remains true as long as any beat happened
    // since the last feature frame (P0 "nativeIsBeat buffering").
    private var nativeIsBeat = false
    private var pendingBeatCount = 0
    private var nativeOsf: Float = 0
    private var peakOsfSinceEmit: Float = 0
    private var peakOnsetSinceEmit: Float = 0

    // Hop staging buffer so multi-512-sample CoreAudio buffers are processed
    // completely in consecutive 512-sample hops instead of dropping tail frames.
    private var pcmHopBuf = [Float](repeating: 0, count: 512)
    private var pcmHopPos = 0

    // ── Tempo staleness (native_stale_*, dark-launched 2026-07-27) ───────────
    // Android parity — see AudioReactivePlugin.kt. When enabled, the reported
    // confidence decays ~0.98/s while the resonator winner has not been
    // re-validated (> staleAfterSec without a re-blend), and the staleness
    // bit is emitted in the feature map. NOTE: `nowMs` in this file is a
    // TimeInterval in SECONDS despite its name.
    private var staleEnabled = false            // native_stale_enabled
    private var reblendConfThresh: Float = 0.30 // native_reblend_conf
    private var lastReblendMs: TimeInterval = 0
    private var nativeTempoStale = false
    private let staleAfterSec: TimeInterval = 8.0

    // Native-configurable DSP thresholds (pushed from DspParams.nativeConfigMap)
    // MUST match DspParams.nativeOsfBeatThresh default (Dart pushes it on every start anyway)
    // 0.70 -> 0.55 on 2026-07-31 — mirrors the Android default and the value
    // dsp_version_config has shipped for months. See AudioReactivePlugin.kt.
    private var osfBeatThresh: Float = 0.55
    private var bassVetoMin: Float = 0.13
    private var silenceRmsThresh: Float = 0.006
    private var refractoryPct: Float = 0.60
    private var refractoryMinMs: Float = 280.0

    // Analog input gain (far-field A/B, 2026-08-05). .measurement mode gives a
    // raw but quiet capture (1.4.4 telemetry: −21..−35.5 dBFS avg RMS); on
    // devices where the OS exposes the analog stage this raises it without
    // adding AGC. −1 (default) = never touch the session's gain — status quo.
    // Pushed via native_input_gain (0..1); applied on session activation and
    // on the setConfig-triggered restart.
    private var inputGainCfg: Float = -1

    // Dark launch (issue-140, native_bml_enabled): on-device BeatML (INT8 ONNX).
    private let bmlEngine = BeatMlEngine()

    // Adaptive direct-onset threshold (Android parity, recomputeAdaptiveOsfThresh).
    // Hardware AGC at max speaker volume squashes OSF dynamics: normalized peaks
    // land at 0.5–0.65 and the fixed threshold misses every beat. Track ~4 s of
    // gated OSF and set the trigger at p50 + k×(p90−p50), clamped so it can only
    // LOWER the fixed threshold (floor 0.35). Dark launch: active only when BOTH
    // native_adaptive_osf_enabled AND native_adaptive_osf_ios (default 0) are on.
    private var adaptiveOsfEnabled = true
    private var adaptiveOsfIosEnabled = false
    private var adaptiveOsfK: Float = 1.5
    private var adaptiveOsfRing = [Float](repeating: 0, count: 180)
    private var adaptiveOsfHead = 0
    private var adaptiveOsfCount = 0
    private var adaptiveOsfFrame = 0
    private var adaptiveOsfScratch = [Float](repeating: 0, count: 180)
    private var adaptiveOsfThresh: Float = 0.70
    // Lower clamp of the adaptive threshold; only binds at distance/low SNR
    // (compressed+low distribution). Pushed via native_adaptive_osf_floor.
    // 0.35 -> 0.28, mirrors Android.
    private var adaptiveOsfFloor: Float = 0.28
    private var adaptiveOsfActive: Bool { adaptiveOsfEnabled && adaptiveOsfIosEnabled }

    // Telemetry
    private var startTime: TimeInterval = 0
    private var totalDspTime: TimeInterval = 0
    private var dspCount: Int = 0
    private var audioDrops: Int = 0
    private var lastTelemetryTime: TimeInterval = 0
    private var currentSampleRate: Double = 48000.0

    // 6-band frequency edges (Hz)
    private let bandEdges: [Float] = [20, 60, 250, 600, 2000, 6000, 20000]

    override init() {
        // Pre-allocate main FFT arrays
        hannWindow = [Float](repeating: 0, count: 512)
        windowedSamples = [Float](repeating: 0, count: 512)
        fftRealPart = [Float](repeating: 0, count: 256)  // fftSize / 2
        fftImagPart = [Float](repeating: 0, count: 256)
        fftMagnitudes = [Float](repeating: 0, count: 256)

        // Pre-allocate sub-bass FFT arrays
        subBassHannWindow = [Float](repeating: 0, count: 2048)
        subBassRingBuf = [Float](repeating: 0, count: 2048)
        subBassWindowedSamples = [Float](repeating: 0, count: 2048)
        subBassRealPart = [Float](repeating: 0, count: 1024)  // subBassSize / 2
        subBassImagPart = [Float](repeating: 0, count: 1024)
        subBassMagnitudes = [Float](repeating: 0, count: 1024)

        super.init()

        // Compute Hann windows (both sizes)
        vDSP_hann_window(&hannWindow, vDSP_Length(512), Int32(vDSP_HANN_NORM))
        vDSP_hann_window(&subBassHannWindow, vDSP_Length(2048), Int32(vDSP_HANN_NORM))

        // Create vDSP FFT setups — vDSP_create_fftsetup returns nil on allocation failure
        fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))
        subBassFftSetup = vDSP_create_fftsetup(subBassLog2n, FFTRadix(kFFTRadix2))
        if fftSetup == nil || subBassFftSetup == nil {
            NSLog("[Crowd/Audio] FATAL: FFT setup allocation failed — insufficient memory")
        }
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
        if let setup = subBassFftSetup {
            vDSP_destroy_fftsetup(setup)
        }
        NotificationCenter.default.removeObserver(self)
    }

    // Singleton / Registration
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "crowd/audio_reactive", binaryMessenger: registrar.messenger())
        let streamChannel = FlutterEventChannel(name: "crowd/audio_reactive_stream", binaryMessenger: registrar.messenger())

        let instance = AudioReactivePlugin()
        instance.methodChannel = channel
        instance.eventChannel = streamChannel

        registrar.addMethodCallDelegate(instance, channel: channel)
        streamChannel.setStreamHandler(instance)
    }

    // Manual registration helper for AppDelegate
    public func register(messenger: FlutterBinaryMessenger) {
        methodChannel = FlutterMethodChannel(name: "crowd/audio_reactive", binaryMessenger: messenger)
        eventChannel = FlutterEventChannel(name: "crowd/audio_reactive_stream", binaryMessenger: messenger)

        methodChannel?.setMethodCallHandler { [weak self] call, result in
            guard let self else { result(nil); return }
            self.handle(call, result: result)
        }
        eventChannel?.setStreamHandler(self)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "start":
            if let args = call.arguments as? [String: Any] {
                applyConfig(args)
            }
            start(result: result)
        case "stop":
            stop()
            result(nil)
        case "setConfig":
            // Update tunables live without restarting AVAudioEngine so mid-show
            // remote config arrival never wipes DSP state or interrupts capture.
            if let args = call.arguments as? [String: Any] {
                applyConfig(args)
                if isRunning {
                    applyInputGain(AVAudioSession.sharedInstance())
                }
            }
            result(nil)
        case "preloadModel":
            bmlEngine.preload()
            result(nil)
        case "getModelLoad":
            var load = bmlEngine.loadTimes()
            // The input delay, for reading the show log's `kick` rows.
            let session = AVAudioSession.sharedInstance()
            load?["inLatMs"] = session.inputLatency * 1000.0
            load?["bufMs"] = session.ioBufferDuration * 1000.0
            result(load)
        case "getAudioDiag":
            result([
                "running": isRunning,
                "engine": audioEngine.isRunning,
                "other": AVAudioSession.sharedInstance().isOtherAudioPlaying,
                "notes": audioNotes,
            ])
        case "setPublishedTempo":
            // No restart (unlike setConfig): just the latest published tempo.
            if let args = call.arguments as? [String: Any],
               let bpm = (args["bpm"] as? NSNumber)?.floatValue {
                publishedBpm = (40...260).contains(bpm) ? bpm : 0
                publishedAt = CFAbsoluteTimeGetCurrent()
            }
            result(nil)
        case "getPlatformInfo":
            result(getPlatformInfo())
        case "getMicSource":
            // Active input port so the session's audio_config event can tell a
            // built-in mic from a headset/BT route in the far-field A/B.
            let port = AVAudioSession.sharedInstance().currentRoute.inputs.first
            result(port?.portType.rawValue ?? "unknown")
        case "calibrateLatency":
            runLatencyCalibration(result: result)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    // Best-effort analog input gain. Only touches the session when the config
    // asked for it (>= 0) AND the route's gain is settable; errors are silent —
    // a failed gain set must never block capture start.
    private func applyInputGain(_ session: AVAudioSession) {
        guard inputGainCfg >= 0, session.isInputGainSettable else { return }
        try? session.setInputGain(inputGainCfg)
    }

    private func applyConfig(_ args: [String: Any]) {
        func num(_ k: String) -> Double? { (args[k] as? NSNumber)?.doubleValue }

        if let fps = num("featureHz") {
            featureHz = max(1.0, fps)
        }
        if let buf = num("bufferSize") {
            bufferSize = AVAudioFrameCount(max(64, Int(buf)))
        }
        // Native DSP tunables (pushed from dsp_config via DspParams.nativeConfigMap)
        if let v = num("native_osf_beat_thresh")      { osfBeatThresh = Float(v) }
        if let v = num("native_bass_veto_min")        { bassVetoMin = Float(v) }
        if let v = num("native_silence_rms")          { silenceRmsThresh = Float(v) }
        if let v = num("native_refractory_pct")       { refractoryPct = Float(v) }
        if let v = num("native_refractory_min_ms")    { refractoryMinMs = Float(v) }
        if let v = num("native_band_norm_enabled")    { bandNormEnabled = v >= 0.5 }
        if let v = num("native_adaptive_osf_enabled") { adaptiveOsfEnabled = v >= 0.5 }
        if let v = num("native_adaptive_osf_ios")     { adaptiveOsfIosEnabled = v >= 0.5 }
        if let v = num("native_adaptive_osf_k")       { adaptiveOsfK = Float(v) }
        if let v = num("native_adaptive_osf_floor")   { adaptiveOsfFloor = Float(v) }
        if let v = num("native_stale_enabled")        { staleEnabled = v >= 0.5 }
        if let v = num("pll_tempo_inject")            { pllTempoInject = v >= 0.5 }
        if let v = num("nb_v2")                       { nbV2 = v >= 0.5 }
        if let v = num("nb_v2_kick_mix")              { nbV2KickMix = Float(min(max(v, 0.0), 1.0)) }
        if let v = num("pll_kick_phase")              { pllKickPhase = v >= 0.5 }
        if let v = num("native_whitening_enabled")    { whiteningEnabled = v >= 0.5 }
        if let v = num("native_superflux_enabled")    { superfluxEnabled = v >= 0.5 }
        if let v = num("native_octave_fix_enabled")   { octaveFixEnabled = v >= 0.5 }
        if let v = num("native_octave_sticky_frames") { octaveStickyFrames = min(max(Int(v.rounded()), 1), 1000) }
        if let v = num("native_reblend_conf")         { reblendConfThresh = Float(min(max(v, 0.05), 0.60)) }
        if let v = num("native_input_gain")           { inputGainCfg = Float(min(max(v, -1.0), 1.0)) }
        if let v = num("native_audio_fast_restart") { fastRestart = v >= 0.5 }
        if let v = num("native_bml_enabled") {
            bmlEngine.setEnabled(v >= 0.5)
        }
        if let v = num("native_bml_thresh") {
            bmlEngine.setThreshold(Float(min(max(v, -1.0), 2.0)))
        }
    }

    private func getPlatformInfo() -> [String: Any] {
        let device = UIDevice.current
        let processInfo = ProcessInfo.processInfo

        return [
            "model": device.model,
            "osVersion": device.systemVersion,
            "powerSaver": processInfo.isLowPowerModeEnabled,
            "thermal": getThermalStateString()
        ]
    }

    private func getThermalStateString() -> String {
        let state = ProcessInfo.processInfo.thermalState
        switch state {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        // issue-109: only drop the sink, as Android does. Capture stops on the
        // explicit "stop" call. Flutter's EventChannel also sends a cancel right
        // before a re-listen, which used to stop the engine just after a start.
        self.eventSink = nil
        return nil
    }

    private func note(_ what: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.audioNotes.append("\(Int(Date().timeIntervalSince1970)) \(what)")
            if self.audioNotes.count > 8 { self.audioNotes.removeFirst() }
        }
    }

    private func start(result: FlutterResult?) {
        if configObserver == nil {
            // Only noted: a configuration change stops the engine silently.
            configObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: audioEngine, queue: nil
            ) { [weak self] _ in
                self?.note("config_change")
                DispatchQueue.main.async {
                    guard let self = self, !self.audioEngine.isRunning else { return }
                    self.restartStalled("config_change")
                }
            }
        }
        if isRunning {
            if audioEngine.isRunning {
                result?(nil)
                return
            }
            // issue-103: an interruption stopped the engine and no resume came, so
            // isRunning still claims capture. Tear down and start fresh instead of
            // answering "already running" to every watchdog restart.
            stop()
        }

        let session = AVAudioSession.sharedInstance()
        do {
            // A2DP keeps a Bluetooth speaker playing; hands-free (.allowBluetooth)
            // would turn it into a phone call and take its mic (issue-179).
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP, .mixWithOthers])
            try session.setActive(true)
        } catch {
            result?(FlutterError(code: "SESSION_ERROR", message: error.localizedDescription, details: nil))
            return
        }
        applyInputGain(session)

        // Register for interruption notifications (phone calls, Siri, etc.)
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
        // Re-activate AVAudioSession on foreground return if an interruption
        // ended without a .shouldResume delivery.
        NotificationCenter.default.removeObserver(self, name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeActive(_:)),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )

        // Register for route-change notifications (headphones in/out, AirPods connect, BT switch).
        // Route changes do NOT fire an interruption; they require a separate handler.
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.routeChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )

        guard setupAudioTap() else {
            result?(FlutterError(code: "ENGINE_ERROR", message: "no audio input", details: nil))
            return
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
            isRunning = true
            startStallTimer()
            startTime = Date().timeIntervalSince1970
            result?(nil)
        } catch {
            result?(FlutterError(code: "ENGINE_ERROR", message: error.localizedDescription, details: nil))
        }
    }

    private func stop() {
        if !isRunning { return }
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.routeChangeNotification, object: nil)
        NotificationCenter.default.removeObserver(self, name: UIApplication.didBecomeActiveNotification, object: nil)
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        isRunning = false
        stallTimer?.invalidate()
        stallTimer = nil
        bmlEngine.reset()
    }

    private func restartAudio() {
        stop()
        start(result: nil)
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        note(type == .began ? "interrupt_began" : "interrupt_ended")

        switch type {
        case .began:
            // Audio interrupted (phone call, Siri, etc.) — engine stops automatically
            if isRunning {
                audioEngine.inputNode.removeTap(onBus: 0)
                audioEngine.stop()
            }
        case .ended:
            // issue-103: resume regardless of .shouldResume. iOS often leaves it out
            // (Siri, alarms, another app's session), and a capture-only show has no
            // playback the user would not want back; without this the mic stayed off.
            if isRunning {
                // Re-activate session and restart engine
                DispatchQueue.main.async { [weak self] in
                    self?.restartAfterInterruption()
                }
            }
        @unknown default:
            break
        }
    }

    @objc private func handleDidBecomeActive(_ notification: Notification) {
        if isRunning && !audioEngine.isRunning {
            DispatchQueue.main.async { [weak self] in
                self?.restartAfterInterruption()
            }
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
        note("route \(reasonValue)")

        switch reason {
        case .categoryChange:
            // issue-109: our own setCategory in start() posts this too. Restarting
            // on it re-ran setCategory, posted it again and wiped the DSP state on
            // every start. Only react when someone else really changed the category.
            let session = AVAudioSession.sharedInstance()
            guard isRunning, session.category != .playAndRecord else { return }
            DispatchQueue.main.async { [weak self] in
                self?.restartAudio()
            }
        case .newDeviceAvailable,       // headphones / BT connected
             .oldDeviceUnavailable:     // headphones / BT disconnected
            guard isRunning else { return }
            // Restart on the main queue so the engine reconfigures with the new route.
            DispatchQueue.main.async { [weak self] in
                self?.restartAudio()
            }
        default:
            break
        }
    }

    private func restartAfterInterruption() {
        // issue-103: .ended now always lands here. A route-change restart may already
        // have brought the engine back; a second installTap on bus 0 would crash.
        guard isRunning, !audioEngine.isRunning else { return }
        // The frames are old by the length of the interruption: not a stall.
        setLastFrame(0)
        audioEngine.inputNode.removeTap(onBus: 0)
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setActive(true)
            applyInputGain(session)  // an interruption resets the analog stage
            guard setupAudioTap() else {
                audioDrops += 1
                return
            }
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            NSLog("[Crowd/Audio] restart after interruption failed: \(error.localizedDescription)")
            audioDrops += 1
        }
    }

    private func setLastFrame(_ at: Double) {
        frameLock.lock()
        lastFrameAt = at
        frameLock.unlock()
    }

    private func startStallTimer() {
        stallTimer?.invalidate()
        setLastFrame(0)
        stallTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.checkStall()
        }
    }

    private func checkStall() {
        frameLock.lock()
        let last = lastFrameAt
        frameLock.unlock()
        guard last > 0, CACurrentMediaTime() - last > Self.stallSec else { return }
        restartStalled("no_frames")
    }

    /// issue-176: one early try. If it does not bring frames back, Dart's 4 s
    /// watchdog still does what it did before. Any call, ringing included, is
    /// left to the interruption handlers.
    private func restartStalled(_ why: String) {
        let now = CACurrentMediaTime()
        guard fastRestart, isRunning,
              now - lastFastRestartAt > Self.fastRestartGapSec,
              UIApplication.shared.applicationState != .background,
              !callObserver.calls.contains(where: { !$0.hasEnded }) else { return }
        // While the route is still changing the two formats can disagree and
        // installTap would raise; leave that to the watchdog.
        let input = audioEngine.inputNode
        guard input.inputFormat(forBus: 0).sampleRate == input.outputFormat(forBus: 0).sampleRate else { return }
        lastFastRestartAt = now
        setLastFrame(0)
        note("fast_restart \(why)")
        audioEngine.stop()
        restartAfterInterruption()
    }

    /// false = there is no input right now; installTap would raise, uncatchably.
    private func setupAudioTap() -> Bool {
        let inputNode = audioEngine.inputNode
        let hardware = inputNode.inputFormat(forBus: 0)
        guard hardware.sampleRate > 0, hardware.channelCount > 0,
              inputNode.outputFormat(forBus: 0).sampleRate > 0 else { return false }
        let format = inputNode.outputFormat(forBus: 0)
        currentSampleRate = format.sampleRate

        // Reset state
        env = 0
        prevEnv = 0
        dspCount = 0
        totalDspTime = 0
        audioDrops = 0
        prevMagnitudes = nil
        subBassRingPos = 0
        subBassRingFilled = false
        lastSubBassValue = 0
        pcmHopPos = 0
        peakOsfSinceEmit = 0
        peakOnsetSinceEmit = 0
        // Reset tempo tracking state
        for i in 0..<resonators.count { resonators[i] = 0 }
        for i in 0..<osfRing.count { osfRing[i] = 0 }
        osfRingHead = 0
        osfRingCount = 0
        for i in 0..<nbRes.count { nbRes[i] = 0 }
        for i in 0..<nbRing.count { nbRing[i] = 0 }
        nbRingHead = 0
        nbRingCount = 0
        nbWinner = -1
        nbStableBpm = 0
        nbStableHops = 0
        nbPrevKickE = 0
        nbKickMax = 1e-6
        bankBpm = 0
        bankConf = 0
        nativeSalience = 0
        for i in 0..<whiteningPeaks.count { whiteningPeaks[i] = 1e-4 }
        for i in 0..<osfMagCurrent.count { osfMagCurrent[i] = 0 }
        for i in 0..<osfMagPrev.count { osfMagPrev[i] = 0 }
        osfMagInitialized = false
        octaveChallengeFrames = 0
        pllPhase = 0
        pllPeriodMs = 500
        lastPllTimeMs = 0
        lastBeatMs = 0
        memorizedBpm = 0
        memorizedOnsetCount = 0
        isSilent = false
        silentFrameCount = 0
        wasInBreakdown = false
        osfRunningMax = 0.01
        for i in 0..<bandRunningMax.count { bandRunningMax[i] = 0.01 }
        subBassRunningMax = 0.01
        nativeTempoBpm = 0
        nativeTempoConf = 0
        nativeBeatPhase = 0
        nativeIsBeat = false
        pendingBeatCount = 0
        nativeOsf = 0
        lastReblendMs = 0
        nativeTempoStale = false
        lastTempoUpdateMs = 0
        for i in 0..<adaptiveOsfRing.count { adaptiveOsfRing[i] = 0 }
        adaptiveOsfHead = 0
        adaptiveOsfCount = 0
        adaptiveOsfFrame = 0
        adaptiveOsfThresh = osfBeatThresh

        inputNode.installTap(onBus: 0, bufferSize: bufferSize, format: format) { [weak self] (buffer, time) in
            guard let self = self else { return }
            self.processAudio(buffer: buffer, time: time)
        }
        return true
    }

    private func processAudio(buffer: AVAudioPCMBuffer, time: AVAudioTime) {
        let callbackStart = Date().timeIntervalSince1970

        guard let channelData = buffer.floatChannelData else { return }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }
        let ptr = channelData[0]
        setLastFrame(CACurrentMediaTime())

        if bmlEngine.isEnabled {
            bmlEngine.pushPcm(samples: ptr, count: frames, sampleRate: currentSampleRate, nowMs: callbackStart * 1000.0)
        }

        let hopSec = Double(fftSize) / max(currentSampleRate, 8000.0)
        let pendingHops = (pcmHopPos + frames) / fftSize
        var hopIndex = 0

        for i in 0 ..< frames {
            let sample = ptr[i]
            subBassRingBuf[subBassRingPos] = sample
            subBassRingPos += 1
            if subBassRingPos >= subBassSize {
                subBassRingPos = 0
                subBassRingFilled = true
            }

            pcmHopBuf[pcmHopPos] = sample
            pcmHopPos += 1
            if pcmHopPos >= fftSize {
                pcmHopPos = 0
                let offsetFromEnd = Double(max(0, pendingHops - 1 - hopIndex)) * hopSec
                let hopNow = callbackStart - offsetFromEnd
                processHop(now: hopNow, startDsp: Date().timeIntervalSince1970)
                hopIndex += 1
            }
        }
    }

    // issue-145 Phase 2: 8x decimation harmonic branch (6 kHz, 1024-pt @ 10 Hz).
    private let harmonicBranch = HarmonicBranch(sampleRate: 48000)

    private func processHop(now: TimeInterval, startDsp: TimeInterval) {
        let samplesToProcess = fftSize
        harmonicBranch.pushSamples(pcmHopBuf, count: samplesToProcess)

        // --- Sub-bass FFT (2048-point) ---
        if subBassRingFilled {
            lastSubBassValue = computeSubBassFromRingBuffer()
        }

        // --- Time-domain stats ---
        var rmsSum: Float = 0
        var peak: Float = 0
        pcmHopBuf.withUnsafeBufferPointer { bufPtr in
            guard let base = bufPtr.baseAddress else { return }
            vDSP_measqv(base, 1, &rmsSum, vDSP_Length(samplesToProcess))
            vDSP_maxmgv(base, 1, &peak, vDSP_Length(samplesToProcess))
        }
        let rms = sqrt(rmsSum)

        // Silence gate: below silenceRmsThresh = breakdown / between tracks.
        // After ~0.7s of silence we flag `wasInBreakdown` so the PLL can snap
        // its phase on the first strong beat after the drop back in.
        isSilent = rms < silenceRmsThresh
        if isSilent {
            silentFrameCount += 1
            if silentFrameCount > 30 { wasInBreakdown = true }
        } else {
            silentFrameCount = 0
        }

        // --- Apply Hann window (reuse pre-allocated windowedSamples) ---
        vDSP_vmul(pcmHopBuf, 1, hannWindow, 1, &windowedSamples, 1, vDSP_Length(fftSize))

        // --- FFT using vDSP (reuse pre-allocated split complex arrays) ---
        let halfN = fftSize / 2
        windowedSamples.withUnsafeBufferPointer { samplesPtr in
            let typedPtr = UnsafeRawPointer(samplesPtr.baseAddress!).bindMemory(to: DSPComplex.self, capacity: halfN)
            fftRealPart.withUnsafeMutableBufferPointer { realPtr in
                fftImagPart.withUnsafeMutableBufferPointer { imagPtr in
                    var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                    vDSP_ctoz(typedPtr, 2, &splitComplex, 1, vDSP_Length(halfN))
                }
            }
        }

        fftRealPart.withUnsafeMutableBufferPointer { realPtr in
            fftImagPart.withUnsafeMutableBufferPointer { imagPtr in
                var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                if let setup = fftSetup {
                    vDSP_fft_zrip(setup, &splitComplex, 1, log2n, FFTDirection(FFT_FORWARD))
                }
            }
        }

        fftRealPart.withUnsafeMutableBufferPointer { realPtr in
            fftImagPart.withUnsafeMutableBufferPointer { imagPtr in
                var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                vDSP_zvabs(&splitComplex, 1, &fftMagnitudes, 1, vDSP_Length(halfN))
            }
        }

        // Scale by 1/fftSize
        var scale = Float(1.0 / Float(fftSize))
        vDSP_vsmul(fftMagnitudes, 1, &scale, &fftMagnitudes, 1, vDSP_Length(halfN))

        // --- 6-band energy from FFT bins ---
        let binHz = Float(currentSampleRate) / Float(fftSize)
        var bands = computeBands(magnitudes: fftMagnitudes, binHz: binHz, halfN: halfN)

        // Inject sub-bass from 2048-point ring buffer FFT
        bands[0] = lastSubBassValue

        // --- Spectral centroid ---
        let spectralCentroid = computeSpectralCentroid(magnitudes: fftMagnitudes, binHz: binHz, halfN: halfN)

        // --- Spectral flux (half-wave rectified magnitude difference) ---
        spectralFluxValue = computeSpectralFlux(magnitudes: fftMagnitudes, halfN: halfN)

        // --- Mel-weighted OSF (onset strength for tempo tracking) ---
        let rawOsf = computeMelWeightedOsf(magnitudes: fftMagnitudes, halfN: halfN)
        // Gate the OSF during silence so mic noise does not collapse osfRunningMax.
        let osf = isSilent ? 0.0 : rawOsf
        nativeOsf = osf
        if osf > peakOsfSinceEmit { peakOsfSinceEmit = osf }

        // nb_v2: the bank also hears the kick band (40-250 Hz rise, running-max
        // normalised, frozen in silence like the OSF max).
        var bankIn = osf
        if nbV2 {
            var kickE: Float = 0
            let loK = max(1, Int(40.0 / binHz))
            let hiK = min(halfN - 1, Int(250.0 / binHz))
            if hiK >= loK {
                for bin in loK...hiK { kickE += fftMagnitudes[bin] }
            }
            let rise = max(0.0, kickE - nbPrevKickE)
            nbPrevKickE = kickE
            if !isSilent {
                nbKickMax = max(nbKickMax * 0.998, max(rise, 1e-6))
            }
            let kick = isSilent ? 0.0 : min(max(rise / nbKickMax, 0.0), 1.0)
            bankIn = (1.0 - nbV2KickMix) * osf + nbV2KickMix * kick
        }

        // Feed the adaptive-threshold distribution (music frames only) and
        // recompute every ~16 buffers once ~1s of data exists (Android parity).
        if adaptiveOsfActive && !isSilent {
            adaptiveOsfRing[adaptiveOsfHead] = (nbV2 && pllKickPhase) ? bankIn : osf
            adaptiveOsfHead = (adaptiveOsfHead + 1) % adaptiveOsfRing.count
            if adaptiveOsfCount < adaptiveOsfRing.count { adaptiveOsfCount += 1 }
            adaptiveOsfFrame += 1
            if adaptiveOsfFrame >= 16 && adaptiveOsfCount >= 90 {
                adaptiveOsfFrame = 0
                recomputeAdaptiveOsfThresh()
            }
        }

        // --- Envelope & onset ---
        let instantEnv = rms * 2.5
        let attackCoeff: Float = 0.3
        let releaseCoeff: Float = 0.05

        if instantEnv > env {
            env = env * (1.0 - attackCoeff) + instantEnv * attackCoeff
        } else {
            env = env * (1.0 - releaseCoeff) + instantEnv * releaseCoeff
        }

        let envOnset = max((env - prevEnv) * 5.0, 0.0)
        prevEnv = env

        onsetValue = min(envOnset * 0.4 + osf * 0.6, 1.0)
        if onsetValue > peakOnsetSinceEmit { peakOnsetSinceEmit = onsetValue }

        let postDsp = Date().timeIntervalSince1970
        let dspDuration = (postDsp - startDsp) * 1000.0
        totalDspTime += dspDuration
        dspCount += 1

        // Update tempo tracking every hop for fast BPM convergence.
        // This also runs the PLL which may set nativeIsBeat = true.
        updateTempoTracking(osf: osf, nowMs: now, bankIn: bankIn)

        // Bass veto: a real beat (kick) must have meaningful bass energy in the
        // 60–250 Hz band (bands[1]). Hi-hats and ghost notes can spike OSF in
        // treble but fail this check. Threshold `bassVetoMin` ≈ moderate kick.
        if nativeIsBeat && bands[1] < bassVetoMin {
            nativeIsBeat = false
            // undo the pending count increment the PLL made this frame
            if pendingBeatCount > 0 { pendingBeatCount -= 1 }
        }

        if (now - lastFeatureTime) >= (1.0 / featureHz) {
            let rawRms = Double(min(rms, 1.0))
            // Expose whether *any* beat fired since the last feature frame
            // (not just the one on the current buffer). Downstream observes
            // a single boolean, but it is correctly latched over the interval.
            let beatToSend = nativeIsBeat || pendingBeatCount > 0
            sendFeatureEvent(now: now, rms: rawRms, peak: peak,
                             bands: bands, spectralCentroid: spectralCentroid,
                             spectralFlux: spectralFluxValue,
                             tempoBpm: nativeTempoBpm, tempoConf: nativeTempoConf,
                             beatPhase: nativeBeatPhase, isBeatNative: beatToSend,
                             osfValue: peakOsfSinceEmit,
                             onsetVal: peakOnsetSinceEmit,
                             tempoStale: staleEnabled ? nativeTempoStale : nil)
            lastFeatureTime = now
            nativeIsBeat = false
            pendingBeatCount = 0
            peakOsfSinceEmit = 0
            peakOnsetSinceEmit = 0
        }

        if (now - lastTelemetryTime) >= 1.0 {
            sendTelemetryEvent(now: now)
            lastTelemetryTime = now
            totalDspTime = 0
            dspCount = 0
        }
    }

    /// Compute sub-bass energy from the 2048-sample ring buffer using vDSP.
    private func computeSubBassFromRingBuffer() -> Float {
        let halfSubBass = subBassSize / 2

        // Unroll circular buffer with Hann window into pre-allocated working array
        let startIdx = subBassRingPos  // oldest sample
        for i in 0 ..< subBassSize {
            subBassWindowedSamples[i] = subBassRingBuf[(startIdx + i) % subBassSize] * subBassHannWindow[i]
        }

        subBassWindowedSamples.withUnsafeBufferPointer { samplesPtr in
            let typedPtr = UnsafeRawPointer(samplesPtr.baseAddress!).bindMemory(to: DSPComplex.self, capacity: halfSubBass)
            subBassRealPart.withUnsafeMutableBufferPointer { realPtr in
                subBassImagPart.withUnsafeMutableBufferPointer { imagPtr in
                    var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                    vDSP_ctoz(typedPtr, 2, &splitComplex, 1, vDSP_Length(halfSubBass))
                }
            }
        }

        subBassRealPart.withUnsafeMutableBufferPointer { realPtr in
            subBassImagPart.withUnsafeMutableBufferPointer { imagPtr in
                var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                if let setup = subBassFftSetup {
                    vDSP_fft_zrip(setup, &splitComplex, 1, subBassLog2n, FFTDirection(FFT_FORWARD))
                }
            }
        }

        subBassRealPart.withUnsafeMutableBufferPointer { realPtr in
            subBassImagPart.withUnsafeMutableBufferPointer { imagPtr in
                var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                vDSP_zvabs(&splitComplex, 1, &subBassMagnitudes, 1, vDSP_Length(halfSubBass))
            }
        }

        let subBinHz = Float(currentSampleRate) / Float(subBassSize)
        let loBin = max(1, Int(20.0 / subBinHz))
        let hiBin = min(halfSubBass - 1, Int(60.0 / subBinHz))

        if hiBin < loBin { return 0 }

        var sum: Float = 0
        for bin in loBin...hiBin {
            sum += subBassMagnitudes[bin]
        }
        let raw = sum / Float(hiBin - loBin + 1) * 4.0
        if bandNormEnabled {
            if !isSilent {
                subBassRunningMax = max(subBassRunningMax * 0.998, max(raw, 0.001))
            }
            return min(max(raw / subBassRunningMax, 0.0), 1.0)
        }
        return min(raw, 1.0)
    }

    private func computeBands(magnitudes: [Float], binHz: Float, halfN: Int) -> [Float] {
        var bands = [Float](repeating: 0, count: 6)

        for band in 0..<6 {
            let loFreq = bandEdges[band]
            let hiFreq = bandEdges[band + 1]
            let loBin = max(1, Int(loFreq / binHz))
            let hiBin = min(halfN - 1, Int(hiFreq / binHz))

            if hiBin <= loBin { continue }

            var sum: Float = 0
            for bin in loBin...hiBin {
                sum += magnitudes[bin]
            }
            let raw = sum / Float(hiBin - loBin + 1) * 4.0
            if band == 1 { lastBassRaw = raw }
            if bandNormEnabled {
                if !isSilent {
                    bandRunningMax[band] = max(bandRunningMax[band] * 0.998, max(raw, 0.001))
                }
                bands[band] = min(max(raw / bandRunningMax[band], 0.0), 1.0)
            } else {
                bands[band] = min(raw, 1.0)
            }
        }

        return bands
    }

    private func computeSpectralCentroid(magnitudes: [Float], binHz: Float, halfN: Int) -> Float {
        var weightedSum: Double = 0
        var magnitudeSum: Double = 0

        for i in 1..<halfN {
            let freq = Double(i) * Double(binHz)
            let mag = Double(magnitudes[i])
            weightedSum += freq * mag
            magnitudeSum += mag
        }

        if magnitudeSum < 0.0001 { return 0.5 }

        let centroidHz = weightedSum / magnitudeSum
        let clamped = max(100.0, min(centroidHz, 8000.0))
        let logCentroid = log(clamped / 100.0) / log(80.0)
        return Float(max(0, min(logCentroid, 1.0)))
    }

    private func computeSpectralFlux(magnitudes: [Float], halfN: Int) -> Float {
        let prev = prevMagnitudes
        prevMagnitudes = magnitudes

        guard let prev = prev else { return 0 }

        var flux: Float = 0
        for i in 0..<halfN {
            let diff = magnitudes[i] - prev[i]
            if diff > 0 { flux += diff }
        }

        flux /= Float(halfN)
        return min(flux * 15.0, 1.0)
    }

    /// Mel-weighted OSF (Onset Strength Function) with optional spectral
    /// whitening and SuperFlux max-filter (Android parity).
    private func computeMelWeightedOsf(magnitudes: [Float], halfN: Int) -> Float {
        let count = min(halfN, osfMagCurrent.count)
        if whiteningEnabled {
            for i in 0..<count {
                let peak = max(magnitudes[i], whiteningPeaks[i] * 0.997, 1e-4)
                whiteningPeaks[i] = peak
                osfMagCurrent[i] = magnitudes[i] / peak
            }
        } else {
            for i in 0..<count {
                osfMagCurrent[i] = magnitudes[i]
            }
        }

        if !osfMagInitialized {
            osfMagInitialized = true
            swap(&osfMagPrev, &osfMagCurrent)
            return 0
        }

        let binHz = Float(currentSampleRate) / Float(fftSize)
        var osf: Float = 0
        for i in 1..<count {
            let binFreq = Float(i) * binHz
            let melWeight: Float
            if binFreq < 200 {
                melWeight = 4.0      // sub-bass + bass: kick dominant
            } else if binFreq < 1000 {
                melWeight = 2.0      // low-mid: snare
            } else if binFreq < 4000 {
                melWeight = 1.0      // mid: reference
            } else {
                melWeight = 1.0 / sqrtf(binFreq / 4000)  // treble: pink noise decay
            }
            let prevRef: Float
            if superfluxEnabled {
                var m = osfMagPrev[i]
                let lo = max(1, i - 2)
                let hi = min(count - 1, i + 2)
                if hi >= lo {
                    for k in lo...hi where osfMagPrev[k] > m { m = osfMagPrev[k] }
                }
                prevRef = m
            } else {
                prevRef = osfMagPrev[i]
            }
            let delta = osfMagCurrent[i] - prevRef
            if delta > 0 { osf += delta * melWeight }
        }
        osf /= Float(max(count, 1))
        swap(&osfMagPrev, &osfMagCurrent)
        // Running max normalization — decays slowly: ×0.998 per frame.
        // FREEZE during silence: if allowed to decay during a breakdown, the
        // running max collapses and every frame saturates at 1.0 when the beat
        // returns, causing a 2–3s storm of false onsets before it recovers.
        if !isSilent {
            osfRunningMax = max(osfRunningMax * 0.998, max(osf, 0.001))
        }
        return min(max(osf / osfRunningMax, 0.0), 1.0)
    }

    /// Ring read `lag` hops back (fractional: linear between slots, Android parity).
    private func nbDelayed(_ lag: Float) -> Float {
        if Float(nbRingCount) <= lag + 1.0 { return 0 }
        let n = nbRing.count
        let lo = Int(lag)
        let f = lag - Float(lo)
        let a = nbRing[(nbRingHead - lo - 1 + 3 * n) % n]
        let b = nbRing[(nbRingHead - lo - 2 + 3 * n) % n]
        return a * (1.0 - f) + b * f
    }

    /// Update resonant filter bank (v1 or nb_v2) and PLL with the new OSF value.
    private func updateTempoTracking(osf: Float, nowMs: TimeInterval, bankIn: Float) {
        // Store OSF in ring buffer
        osfRing[osfRingHead] = osf
        osfRingHead = (osfRingHead + 1) % 180
        if osfRingCount < 180 { osfRingCount += 1 }

        // Exact sample-hop timebase (`fftSize * 1000 / sampleRate`), matching
        // AudioReactivePlugin.kt to eliminate wall-clock jitter BPM bias.
        let frameMs = Float(Double(fftSize) * 1000.0 / max(currentSampleRate, 8000.0))
        lastTempoUpdateMs = nowMs

        var bestScore: Float = 0
        var bestIdx = -1
        var scoreSum: Float = 0

        let v2 = nbV2
        let cands = v2 ? nbCands : tempoCandidates

        if v2 {
            nbRing[nbRingHead] = bankIn
            nbRingHead = (nbRingHead + 1) % nbRing.count
            if nbRingCount < nbRing.count { nbRingCount += 1 }

            for i in 0..<nbCands.count {
                let lag = 60000.0 / nbCands[i] / frameMs
                let comb = nbDelayed(lag) + 0.7 * nbDelayed(2.0 * lag) + 0.5 * nbDelayed(3.0 * lag)
                nbRes[i] = nbRes[i] * 0.99 + bankIn * comb / 2.2
                let prior: Float = (nbCands[i] >= 80 && nbCands[i] <= 155) ? 0.20 : 0
                let score = nbRes[i] * (1.0 + prior)
                scoreSum += score
                if score > bestScore {
                    bestScore = score
                    bestIdx = i
                }
            }
            if nbWinner >= 0 && bestIdx >= 0 && bestIdx != nbWinner {
                let prior: Float = (nbCands[nbWinner] >= 80 && nbCands[nbWinner] <= 155) ? 0.20 : 0
                let keep = nbRes[nbWinner] * (1.0 + prior)
                if bestScore < keep * 1.25 {
                    bestIdx = nbWinner
                    bestScore = keep
                }
            }
            nbWinner = bestIdx
        } else {
            for i in 0..<tempoCandidates.count {
                let bpm = tempoCandidates[i]
                let periodFrames = max(1, min(Int((60000 / bpm / frameMs).rounded()), max(osfRingCount - 1, 1)))
                let delayedIdx = ((osfRingHead - periodFrames - 1 + 540) % 180)
                let delayedOsf: Float = osfRingCount > periodFrames ? osfRing[delayedIdx] : 0

                // Resonator: exponential smoothing of OSF autocorrelation
                resonators[i] = resonators[i] * 0.94 + osf * delayedOsf

                // Groove prior: +20% for 80–155 BPM (Android parity)
                let prior: Float = (bpm >= 80 && bpm <= 155) ? 0.20 : 0
                let score = resonators[i] * (1.0 + prior)
                scoreSum += score
                if score > bestScore {
                    bestScore = score
                    bestIdx = i
                }
            }
        }

        let meanScore = scoreSum / Float(cands.count)
        nativeSalience = meanScore > 0 ? bestScore / meanScore : 0

        // Active-resonator normalization matching AudioReactivePlugin.kt
        let noiseFloor = bestScore * 0.15
        var activeScore: Float = 0
        for i in 0..<cands.count {
            let prior: Float = (cands[i] >= 80 && cands[i] <= 155) ? 0.20 : 0
            let raw = v2 ? nbRes[i] : resonators[i]
            let score = raw * (1.0 + prior)
            if score >= noiseFloor { activeScore += score }
        }
        let confScale = 2.5 * Float(cands.count) / Float(tempoCandidates.count)
        let confRaw: Float = (activeScore > 0 && bestIdx >= 0) ? (bestScore / activeScore * confScale) : 0
        let conf: Float = min(max(confRaw, 0), 1.0)

        // Competitive inhibition when one candidate is truly dominant (confRaw > 1.5).
        if bestIdx >= 0 && confRaw > 1.5 {
            if v2 {
                for i in 0..<nbRes.count where i != bestIdx { nbRes[i] *= 0.75 }
            } else {
                for i in 0..<resonators.count where i != bestIdx { resonators[i] *= 0.75 }
            }
        }

        let detectedBpm: Float = bestIdx >= 0 ? cands[bestIdx] : 0
        bankBpm = detectedBpm
        bankConf = conf

        nativeTempoConf = nativeTempoConf * 0.9 + conf * 0.1
        var nbStable = false
        if v2 && detectedBpm > 0 {
            if abs(detectedBpm - nbStableBpm) <= 2.0 {
                nbStableHops += 1
            } else {
                nbStableBpm = detectedBpm
                nbStableHops = 0
            }
            nbStable = nbStableHops >= 188 // ~2 s of hops
        }
        if (conf > reblendConfThresh || nbStable) && detectedBpm > 0 {
            let ratio = nativeTempoBpm > 0 ? detectedBpm / nativeTempoBpm : 0
            let octaveChallenge = octaveFixEnabled && nativeTempoConf > 0.55 &&
                ((ratio >= 1.7 && ratio <= 2.3) || (ratio >= 0.43 && ratio <= 0.58))
            octaveChallengeFrames = octaveChallenge ? octaveChallengeFrames + 1 : 0
            if !octaveChallenge || octaveChallengeFrames >= octaveStickyFrames {
                nativeTempoBpm = nativeTempoBpm == 0 ? detectedBpm
                    : nativeTempoBpm * 0.92 + detectedBpm * 0.08
                lastReblendMs = nowMs  // winner revalidated against live OSF
                if nativeTempoConf > 0.6 { memorizedBpm = nativeTempoBpm }
            }
        } else if nativeTempoConf < 0.45 && memorizedBpm > 0 && (!v2 || wasInBreakdown) {
            if osf > 0.35 && osfRingCount > 5 {
                let expectedFrames = max(1, min(Int((60000 / memorizedBpm / frameMs).rounded()), osfRingCount - 1))
                let checkIdx = ((osfRingHead - expectedFrames - 1 + 540) % 180)
                let matchOsf = osfRing[checkIdx]
                if matchOsf > 0.3 {
                    memorizedOnsetCount += 1
                    if memorizedOnsetCount >= 2 {
                        nativeTempoBpm = memorizedBpm
                        nativeTempoConf = 0.55
                        memorizedOnsetCount = 0
                        lastReblendMs = nowMs  // memory re-lock = revalidation
                    }
                } else {
                    memorizedOnsetCount = 0
                }
            }
        }

        // Tempo staleness (dark-launched): publish whether the resonator winner has
        // gone unrevalidated for > staleAfterSec (Android parity).
        nativeTempoStale = staleEnabled && nativeTempoBpm > 0 &&
            lastReblendMs > 0 && (nowMs - lastReblendMs) > staleAfterSec

        updatePLL(osf: (v2 && pllKickPhase) ? bankIn : osf, nowMs: nowMs)
        nativeBeatPhase = pllPhase
    }

    /// Adaptive direct-onset threshold: p50 + k×(p90−p50) of the recent gated
    /// OSF distribution, clamped to [adaptiveOsfFloor, osfBeatThresh] (Android parity).
    private func recomputeAdaptiveOsfThresh() {
        let n = adaptiveOsfCount
        guard n > 0 else { return }
        for i in 0..<n { adaptiveOsfScratch[i] = adaptiveOsfRing[i] }
        adaptiveOsfScratch[0..<n].sort()
        let p50 = adaptiveOsfScratch[n / 2]
        let p90 = adaptiveOsfScratch[min(n * 9 / 10, n - 1)]
        let adaptiveOsfLo = min(adaptiveOsfFloor, osfBeatThresh)
        adaptiveOsfThresh = min(max(p50 + adaptiveOsfK * (p90 - p50), adaptiveOsfLo), osfBeatThresh)
    }

    /// Phase-Locked Loop (PLL) oscillator — continues during breakdowns.
    private func updatePLL(osf: Float, nowMs: TimeInterval) {
        if lastPllTimeMs == 0 {
            lastPllTimeMs = nowMs
            return
        }
        let dt = Float((nowMs - lastPllTimeMs) * 1000)  // convert to ms
        lastPllTimeMs = nowMs

        let injected = pllTempoInject && publishedBpm > 0 &&
            (CFAbsoluteTimeGetCurrent() - publishedAt) < 3.0
        let targetBpm: Float
        if injected {
            targetBpm = publishedBpm
        } else if nativeTempoConf > 0.3 && nativeTempoBpm > 0 {
            targetBpm = nativeTempoBpm
        } else if memorizedBpm > 0 {
            targetBpm = memorizedBpm
        } else {
            targetBpm = 0
        }
        if targetBpm > 0 {
            let targetPeriod = 60000 / targetBpm
            let blendSpeed: Float = injected ? 0.04
                : (nativeTempoConf > 0.3 ? 0.04 * nativeTempoConf : 0.002)
            pllPeriodMs = pllPeriodMs * (1 - blendSpeed) + targetPeriod * blendSpeed
        }

        if pllPeriodMs > 0 {
            pllPhase = (pllPhase + dt / pllPeriodMs).truncatingRemainder(dividingBy: 1.0)
        }

        // PLL correction on strong onsets — only nudge phase when onset is strong.
        // Fast re-lock after a breakdown: on the first strong beat, snap phase
        // to 0 in a single frame instead of letting it converge over 3–5 beats.
        if osf > 0.35 {
            if wasInBreakdown && osf > 0.55 && nativeTempoConf > 0.4 {
                pllPhase = 0
                wasInBreakdown = false
                if (nowMs - lastBeatMs) > (Double(refractoryMinMs) / 1000.0) {
                    nativeIsBeat = true
                    pendingBeatCount += 1
                    lastBeatMs = nowMs
                }
            } else {
                let phaseError: Float = pllPhase < 0.5 ? -pllPhase : (1.0 - pllPhase)
                let corrStrength: Float = osf * 0.30
                pllPhase = min(max(pllPhase + phaseError * corrStrength, 0), 1.0)
            }
        }

        // Shared refractory: refractoryPct × beat period, floored at refractoryMinMs.
        // Blocks snares/off-beats (~250ms) while allowing real beats through.
        let refractory = max(Double(pllPeriodMs) * Double(refractoryPct) / 1000.0,
                             Double(refractoryMinMs) / 1000.0)

        // Direct onset beat: strong onset (osfBeatThresh × running max).
        // Adaptive threshold can only LOWER the gate (dark-launched on iOS).
        let directThresh = adaptiveOsfActive ? adaptiveOsfThresh : osfBeatThresh
        if osf > directThresh && (nowMs - lastBeatMs) > refractory {
            nativeIsBeat = true
            pendingBeatCount += 1
            lastBeatMs = nowMs
        }

        // Phase crossing beat: secondary trigger when onset is weak/absent
        // (breakdown). Requires nativeTempoConf > 0.45: PLL must be converged
        // before this fires. Otherwise an unconverged PLL adds false beats
        // during tempo-uncertain sections (intros, transitions).
        if pllPhase < 0.10 && nativeTempoConf > 0.45 && (nowMs - lastBeatMs) > refractory {
            nativeIsBeat = true
            pendingBeatCount += 1
            lastBeatMs = nowMs
        }
    }

    private func sendFeatureEvent(now: TimeInterval, rms: Double, peak: Float,
                                  bands: [Float], spectralCentroid: Float,
                                  spectralFlux: Float,
                                  tempoBpm: Float = 0, tempoConf: Float = 0,
                                  beatPhase: Float = 0, isBeatNative: Bool = false,
                                  osfValue: Float = 0,
                                  onsetVal: Float = 0,
                                  tempoStale: Bool? = nil) {
        let t = Int(now * 1000)
        var event: [String: Any] = [
            "type": "features",
            "t": t,
            "env": Double(min(env, 1.0)),
            "onset": Double(min(onsetVal, 1.0)),
            "bands": bands.map { Double($0) },
            "rms": rms,
            "peak": Double(min(peak, 1.0)),
            "spectralCentroid": Double(spectralCentroid),
            "spectralFlux": Double(spectralFlux),
            "nativeTempoBpm": Double(tempoBpm),
            "nativeTempoConf": Double(tempoConf),
            "nativeBeatPhase": Double(beatPhase),
            "nativeIsBeat": isBeatNative,
            "nativeOsf": Double(osfValue),
            "nativeSalience": Double(nativeSalience),
            "bassRaw": Double(lastBassRaw),
            "pllBpm": pllPeriodMs > 0 ? Double(60000 / pllPeriodMs) : 0,
            "bankBpm": Double(bankBpm),
            "bankConf": Double(bankConf),
        ]
        // Absent while native_stale_enabled is off → Dart arbiter keeps its
        // local freshness heuristic (dark-launch identical behaviour).
        if let tempoStale = tempoStale {
            event["nativeTempoStale"] = tempoStale
        }
        if bmlEngine.isEnabled, let snap = bmlEngine.snapshot() {
            let nowMs = now * 1000.0
            event["bmlBpm"] = snap.bpm
            event["bmlConf"] = snap.conf
            event["bmlBeatAgeMs"] = snap.lastBeatMs > 0 ? (nowMs - snap.lastBeatMs) : -1.0
            event["bmlDownAgeMs"] = snap.lastDownbeatMs > 0 ? (nowMs - snap.lastDownbeatMs) : -1.0
            event["bmlRunMs"] = snap.runMs
        }
        event["harmonicFlux"] = harmonicBranch.harmonicFlux
        event["chromaEntropy"] = harmonicBranch.chromaEntropy

        DispatchQueue.main.async {
            self.eventSink?(event)
        }
    }

    private func sendTelemetryEvent(now: TimeInterval) {
        let avgDsp = dspCount > 0 ? totalDspTime / Double(dspCount) : 0.0
        let route = AVAudioSession.sharedInstance().currentRoute.outputs.first?.portName ?? "unknown"

        let event: [String: Any] = [
            "type": "telemetry",
            "t": Int(now * 1000),
            "sampleRate": Int(currentSampleRate),
            "bufferSize": Int(bufferSize),
            "audioDrops": audioDrops,
            "avgDspMs": avgDsp,
            "route": route,
            "powerSaver": ProcessInfo.processInfo.isLowPowerModeEnabled,
            "thermal": getThermalStateString(),
            // Effective direct-onset gate (Android parity). While the adaptive
            // path is dark (native_adaptive_osf_ios=0) this equals osfBeatThresh.
            "dspAdaptiveOsfThresh": Double(adaptiveOsfActive ? adaptiveOsfThresh : osfBeatThresh)
        ]

        DispatchQueue.main.async {
            self.eventSink?(event)
        }
    }

    /// iOS loopback latency self-calibration matching Android's `calibrateLatency`
    /// contract (lib/audio/latency_calibration.dart): plays 12 jittered 2 kHz
    /// bursts through the built-in speaker and timestamps mic onsets on a
    /// background queue.
    private func runLatencyCalibration(result: @escaping FlutterResult) {
        if isRunning {
            result(["ok": false, "error": "BUSY"])
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let reply: [String: Any] = self.performLatencyCalibrationSync()
            DispatchQueue.main.async {
                result(reply)
            }
        }
    }

    private func performLatencyCalibrationSync() -> [String: Any] {
        let session = AVAudioSession.sharedInstance()
        if session.isOtherAudioPlaying {
            return ["ok": false, "error": "music_playing"]
        }
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.defaultToSpeaker]
            )
            try session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)
        } catch {
            return ["ok": false, "error": "mic_init"]
        }
        defer {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }

        if let outPort = session.currentRoute.outputs.first {
            switch outPort.portType {
            case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio:
                return ["ok": false, "error": "route_\(outPort.portType.rawValue)"]
            default:
                break
            }
        }
        if session.outputVolume < 0.05 {
            return ["ok": false, "error": "volume_locked"]
        }

        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)

        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        let sampleRate = inputFormat.sampleRate
        guard sampleRate >= 8000,
              let playFormat = AVAudioFormat(
                  standardFormatWithSampleRate: sampleRate,
                  channels: 1
              ) else {
            return ["ok": false, "error": "mic_rate"]
        }
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)

        // Build one 8 ms raised-cosine 2 kHz tone burst.
        let burstFrames = AVAudioFrameCount(max(64, Int(sampleRate * 0.008)))
        guard let burstBuf = AVAudioPCMBuffer(
            pcmFormat: playFormat,
            frameCapacity: burstFrames
        ) else {
            return ["ok": false, "error": "mic_init"]
        }
        burstBuf.frameLength = burstFrames
        if let ch = burstBuf.floatChannelData?[0] {
            let n = Int(burstFrames)
            for i in 0 ..< n {
                let win = 0.5 * (1.0 - cos(2.0 * Double.pi * Double(i) / Double(max(1, n - 1))))
                let tone = sin(2.0 * Double.pi * 2000.0 * Double(i) / sampleRate)
                ch[i] = Float(0.75 * win * tone)
            }
        }

        let lock = NSLock()
        var warmupSumSq = 0.0
        var warmupCount = 0
        var warmupPeak: Float = 0.0
        var warmupDone = false
        var onsetMs = [Double]()
        var lastOnsetMs = -1e9
        var detectThresh: Float = 0.02

        inputNode.installTap(onBus: 0, bufferSize: 512, format: inputFormat) { buffer, _ in
            guard let ch = buffer.floatChannelData?[0] else { return }
            let n = Int(buffer.frameLength)
            if n <= 0 { return }
            let nowMs = CFAbsoluteTimeGetCurrent() * 1000.0
            let bufDurMs = Double(n) * 1000.0 / sampleRate
            let bufStartMs = nowMs - bufDurMs

            lock.lock()
            let isWarmup = !warmupDone
            let thresh = detectThresh
            lock.unlock()

            if isWarmup {
                var sumSq = 0.0
                var pk: Float = 0.0
                for i in 0 ..< n {
                    let s = ch[i]
                    let a = abs(s)
                    if a > pk { pk = a }
                    sumSq += Double(s * s)
                }
                lock.lock()
                warmupSumSq += sumSq
                warmupCount += n
                if pk > warmupPeak { warmupPeak = pk }
                lock.unlock()
                return
            }

            // Detect sharp rising edge of each speaker burst (220 ms refractory).
            for i in 0 ..< n {
                if abs(ch[i]) >= thresh {
                    let hitMs = bufStartMs + Double(i) * 1000.0 / sampleRate
                    lock.lock()
                    if hitMs - lastOnsetMs >= 220.0 {
                        lastOnsetMs = hitMs
                        onsetMs.append(hitMs)
                    }
                    lock.unlock()
                    break
                }
            }
        }

        do {
            try engine.start()
            player.play()
        } catch {
            inputNode.removeTap(onBus: 0)
            return ["ok": false, "error": "mic_start"]
        }

        defer {
            player.stop()
            inputNode.removeTap(onBus: 0)
            engine.stop()
        }

        // 400 ms ambient room-noise warmup.
        Thread.sleep(forTimeInterval: 0.40)

        lock.lock()
        let rms = warmupCount > 0 ? sqrt(warmupSumSq / Double(warmupCount)) : 1e-6
        let noiseDbfs = 20.0 * log10(max(rms, 1e-6))
        detectThresh = max(warmupPeak * 4.5, 0.015)
        warmupDone = true
        lock.unlock()

        if noiseDbfs > -24.0 {
            return [
                "ok": false,
                "error": "room_loud",
                "noiseDbfs": noiseDbfs,
            ]
        }

        // Play 12 jittered bursts (400..520 ms spacing -> never aliases 370 ms window).
        let spacingsMs: [Double] = [420, 470, 410, 500, 440, 490, 415, 465, 510, 430, 480, 450]
        var clickDacMs = [Double]()
        let outLatMs = session.outputLatency * 1000.0
        for gap in spacingsMs {
            let tPlayMs = CFAbsoluteTimeGetCurrent() * 1000.0 + outLatMs
            player.scheduleBuffer(burstBuf, at: nil, options: [], completionHandler: nil)
            clickDacMs.append(tPlayMs)
            Thread.sleep(forTimeInterval: gap / 1000.0)
        }
        // Tail wait so the final click's arrival is captured.
        Thread.sleep(forTimeInterval: 0.35)

        lock.lock()
        let capturedOnsets = onsetMs
        lock.unlock()

        return [
            "ok": true,
            "clickDacMs": clickDacMs,
            "onsetMs": capturedOnsets,
            "played": clickDacMs.count,
            "detected": capturedOnsets.count,
            "halLatencyMs": session.inputLatency * 1000.0,
            "noiseDbfs": noiseDbfs,
            "format": "float32",
        ]
    }
}

// MARK: - BeatML (INT8 ONNX, issue-140)

private struct BmlSnapshot {
    let bpm: Double
    let conf: Double
    let lastBeatMs: Double
    let lastDownbeatMs: Double
    let runMs: Double
}

/// On-device BeatML (Apple CoreML FP16, issue-140) engine for iOS.
/// Loaded lazily ONLY when `native_bml_enabled >= 0.5`. Uses Accelerate vDSP
/// for 1024-pt STFT + 128-bin Slaney log-mel (`22.05 kHz`, `hop=441`,
/// `log1p(1000 * x)`) and runs CoreML inference every 240 ms on a serial queue
/// (Apple Neural Engine / GPU / CPU via `.all` computeUnits, zero third-party pods).
private final class BeatMlEngine {
    private static let modelResourceName = "BeatML"
    private static let targetSr: Double = 22050.0
    private static let nFft = 1024
    private static let log2n: vDSP_Length = 10
    private static let nBins = 513 // nFft / 2 + 1
    private static let hop = 441
    private static let nMels = 128
    private static let winFrames = 250
    private static let stepFrames = 12 // 240 ms
    // vDSP_fft_zrip produces 2x DFT; torchaudio normalized="frame_length" divides by sqrt(1024)=32.
    private static let normScale: Float = 1.0 / 64.0
    private static let defaultSclmThresh: Float = 0.0 // 50% prob for live phone mic
    private static let sclmCooldown = 5

    private let queue = DispatchQueue(label: "com.crowd.beatml", qos: .userInitiated)
    private let stateLock = NSLock()
    private var enabled = false
    private var sclmThresh: Float = defaultSclmThresh
    private var busy = false
    private var loadStartedAt = 0.0
    private var loadReadyAt = 0.0
    private var loadFailed = false
    private var resetGen: UInt64 = 0
    private var mlModel: MLModel?
    private var lastSnap: BmlSnapshot?

    var isEnabled: Bool {
        stateLock.lock()
        let v = enabled
        stateLock.unlock()
        return v
    }

    // Audio-thread resampler + STFT + mel ring (pre-allocated, zero hot-path allocs).
    private var lpState: Double = 0.0
    private var resamplePos: Double = 0.0
    private var prevSample: Float = 0.0
    private var pcmRing = [Float](repeating: 0, count: nFft)
    private var pcmHead = 0
    private var pcmFill = 0
    private var hopAccum = 0

    private let fftSetup: FFTSetup?
    private var hann = [Float](repeating: 0, count: nFft)
    private var windowed = [Float](repeating: 0, count: nFft)
    private var splitReal = [Float](repeating: 0, count: nFft / 2)
    private var splitImag = [Float](repeating: 0, count: nFft / 2)
    private var mag = [Float](repeating: 0, count: nBins)

    private var melStart = [Int](repeating: 0, count: nMels)
    private var melEnd = [Int](repeating: 0, count: nMels)
    private var melWeights = [[Float]](repeating: [], count: nMels)

    private var melRing = [Float](repeating: 0, count: winFrames * nMels)
    private var melHead = 0
    private var melCount = 0
    private var framesSinceRun = 0
    private var workerInput = [Float](repeating: 0, count: winFrames * nMels)

    init() {
        fftSetup = vDSP_create_fftsetup(Self.log2n, FFTRadix(kFFTRadix2))
        for i in 0 ..< Self.nFft {
            hann[i] = Float(0.5 * (1.0 - cos(2.0 * Double.pi * Double(i) / Double(Self.nFft))))
        }
        buildSlaneyFilterbank()
    }

    deinit {
        if let setup = fftSetup {
            vDSP_destroy_fftsetup(setup)
        }
    }

    private static func hzToMelSlaney(_ f: Double) -> Double {
        let fSp = 200.0 / 3.0
        let minLogHz = 1000.0
        let minLogMel = minLogHz / fSp
        let logStep = log(6.4) / 27.0
        return f >= minLogHz ? minLogMel + log(f / minLogHz) / logStep : f / fSp
    }

    private static func melToHzSlaney(_ m: Double) -> Double {
        let fSp = 200.0 / 3.0
        let minLogHz = 1000.0
        let minLogMel = minLogHz / fSp
        let logStep = log(6.4) / 27.0
        return m >= minLogMel ? minLogHz * exp(logStep * (m - minLogMel)) : fSp * m
    }

    private func buildSlaneyFilterbank() {
        let mMin = Self.hzToMelSlaney(30.0)
        let mMax = Self.hzToMelSlaney(11000.0)
        var fPts = [Double](repeating: 0, count: Self.nMels + 2)
        for i in 0 ..< (Self.nMels + 2) {
            fPts[i] = Self.melToHzSlaney(mMin + (mMax - mMin) * Double(i) / Double(Self.nMels + 1))
        }
        let binHz = Self.targetSr / Double(Self.nFft)
        for m in 0 ..< Self.nMels {
            let fLeft = fPts[m]
            let fCenter = fPts[m + 1]
            let fRight = fPts[m + 2]
            let dLeft = max(1e-9, fCenter - fLeft)
            let dRight = max(1e-9, fRight - fCenter)
            var s = Self.nBins
            var e = 0
            var tmp = [Float](repeating: 0, count: Self.nBins)
            for k in 0 ..< Self.nBins {
                let freq = Double(k) * binHz
                let up = (freq - fLeft) / dLeft
                let down = (fRight - freq) / dRight
                let w = Float(max(0.0, min(up, down)))
                if w > 0 {
                    if k < s { s = k }
                    if k + 1 > e { e = k + 1 }
                    tmp[k] = w
                }
            }
            if e > s {
                melStart[m] = s
                melEnd[m] = e
                melWeights[m] = Array(tmp[s ..< e])
            }
        }
    }

    func setEnabled(_ on: Bool) {
        stateLock.lock()
        let changed = (enabled != on)
        enabled = on
        let needLoad = on && mlModel == nil && !loadFailed
        stateLock.unlock()
        if changed && needLoad {
            queue.async { [weak self] in self?.ensureLoaded() }
        }
    }

    /// Load ahead of the first show (issue-164). Nothing runs until enabled.
    func preload() {
        queue.async { [weak self] in self?.ensureLoaded() }
    }

    /// Numbers for the session log; nil until the model is loaded.
    /// `units` is MLComputeUnits' raw value (2 = all).
    func loadTimes() -> [String: Any]? {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard mlModel != nil else { return nil }
        return [
            "loadMs": (loadReadyAt - loadStartedAt) * 1000.0,
            "readyAgoMs": (CACurrentMediaTime() - loadReadyAt) * 1000.0,
            "units": MLComputeUnits.all.rawValue,
        ]
    }

    func setThreshold(_ thresh: Float) {
        stateLock.lock()
        sclmThresh = min(max(thresh, -1.0), 2.0)
        stateLock.unlock()
    }

    private func ensureLoaded() {
        stateLock.lock()
        let already = (mlModel != nil || loadFailed)
        stateLock.unlock()
        if already { return }

        do {
            guard let modelUrl = Bundle.main.url(
                forResource: Self.modelResourceName,
                withExtension: "mlmodelc"
            ) else {
                stateLock.lock(); loadFailed = true; stateLock.unlock()
                return
            }
            let config = MLModelConfiguration()
            config.computeUnits = .all
            let started = CACurrentMediaTime()
            let model = try MLModel(contentsOf: modelUrl, configuration: config)
            stateLock.lock()
            mlModel = model
            loadStartedAt = started
            loadReadyAt = CACurrentMediaTime()
            stateLock.unlock()
        } catch {
            stateLock.lock(); loadFailed = true; stateLock.unlock()
        }
    }

    func pushPcm(samples: UnsafePointer<Float>, count: Int, sampleRate: Double, nowMs: Double) {
        guard count > 0, sampleRate > 0 else { return }
        let ratio = sampleRate / Self.targetSr
        let msPerSample = 1000.0 / sampleRate
        let alpha: Double = sampleRate > 25000.0 ? 0.72 : 1.0

        for i in 0 ..< count {
            let raw = Double(samples[i])
            lpState += alpha * (raw - lpState)
            let cur = Float(lpState)
            let sampleNowMs = nowMs - Double(count - 1 - i) * msPerSample

            while resamplePos < 1.0 {
                let frac = Float(resamplePos)
                let interp = prevSample + frac * (cur - prevSample)
                push22kSample(interp, nowMs: sampleNowMs)
                resamplePos += ratio
            }
            resamplePos -= 1.0
            prevSample = cur
        }
    }

    private func push22kSample(_ s: Float, nowMs: Double) {
        pcmRing[pcmHead] = s
        pcmHead = (pcmHead + 1) & (Self.nFft - 1)
        if pcmFill < Self.nFft {
            pcmFill += 1
            if pcmFill == Self.nFft {
                hopAccum = Self.hop
            } else {
                return
            }
        } else {
            hopAccum += 1
        }
        if hopAccum >= Self.hop {
            hopAccum -= Self.hop
            computeMelFrame()
            framesSinceRun += 1
            if framesSinceRun >= Self.stepFrames {
                stateLock.lock()
                let canRun = (mlModel != nil && !busy)
                let gen = resetGen
                if canRun { busy = true }
                stateLock.unlock()
                if canRun {
                    framesSinceRun = 0
                    dispatchInference(windowEndMs: nowMs, gen: gen)
                }
            }
        }
    }

    private func computeMelFrame() {
        guard let setup = fftSetup else { return }
        let mask = Self.nFft - 1
        for i in 0 ..< Self.nFft {
            windowed[i] = pcmRing[(pcmHead + i) & mask] * hann[i]
        }
        let half = Self.nFft / 2
        splitReal.withUnsafeMutableBufferPointer { rBuf in
            splitImag.withUnsafeMutableBufferPointer { iBuf in
                var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                windowed.withUnsafeBufferPointer { wBuf in
                    wBuf.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: half) { cPtr in
                        vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(half))
                    }
                }
                vDSP_fft_zrip(setup, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
                mag[0] = abs(rBuf[0]) * Self.normScale
                mag[half] = abs(iBuf[0]) * Self.normScale
                for k in 1 ..< half {
                    let re = rBuf[k]
                    let im = iBuf[k]
                    mag[k] = sqrt(re * re + im * im) * Self.normScale
                }
            }
        }

        let rowOff = melHead * Self.nMels
        for m in 0 ..< Self.nMels {
            let s = melStart[m]
            let e = melEnd[m]
            let w = melWeights[m]
            var acc: Float = 0
            var j = 0
            var k = s
            while k < e {
                acc += mag[k] * w[j]
                k += 1
                j += 1
            }
            melRing[rowOff + m] = Float(log(1.0 + 1000.0 * Double(acc)))
        }
        melHead = (melHead + 1) % Self.winFrames
        if melCount < Self.winFrames { melCount += 1 }
    }

    private func dispatchInference(windowEndMs: Double, gen: UInt64) {
        let padFrames = Self.winFrames - melCount
        if padFrames > 0 {
            for i in 0 ..< (padFrames * Self.nMels) { workerInput[i] = 0 }
        }
        let oldest = melCount < Self.winFrames ? 0 : melHead
        for i in 0 ..< melCount {
            let srcRow = (oldest + i) % Self.winFrames
            let dstRow = padFrames + i
            let srcStart = srcRow * Self.nMels
            let dstStart = dstRow * Self.nMels
            for m in 0 ..< Self.nMels {
                workerInput[dstStart + m] = melRing[srcStart + m]
            }
        }
        let inputCopy = workerInput
        queue.async { [weak self] in
            guard let self = self else { return }
            defer {
                self.stateLock.lock()
                self.busy = false
                self.stateLock.unlock()
            }
            self.runInference(inputData: inputCopy, windowEndMs: windowEndMs, gen: gen)
        }
    }

    private static func readLogits(_ arr: MLMultiArray, into dst: inout [Float]) -> Bool {
        let count = min(arr.count, dst.count)
        guard count == dst.count else { return false }
        if arr.dataType == .float32 {
            let ptr = arr.dataPointer.assumingMemoryBound(to: Float.self)
            for i in 0 ..< count {
                dst[i] = ptr[i]
            }
        } else {
            for i in 0 ..< count {
                dst[i] = arr[i].floatValue
            }
        }
        return true
    }

    private func runInference(inputData: [Float], windowEndMs: Double, gen: UInt64) {
        stateLock.lock()
        let model = mlModel
        stateLock.unlock()
        guard let model = model else { return }

        let t0 = CACurrentMediaTime()
        do {
            let mlArray = try MLMultiArray(
                shape: [1, NSNumber(value: Self.winFrames), NSNumber(value: Self.nMels)],
                dataType: .float32
            )
            let dst = mlArray.dataPointer.assumingMemoryBound(to: Float.self)
            inputData.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    dst.update(from: base, count: inputData.count)
                }
            }
            let inputProvider = try MLDictionaryFeatureProvider(
                dictionary: ["mel": MLFeatureValue(multiArray: mlArray)]
            )
            let outputs = try model.prediction(from: inputProvider)
            guard let bArr = outputs.featureValue(for: "beat")?.multiArrayValue,
                  let dArr = outputs.featureValue(for: "downbeat")?.multiArrayValue else { return }
            var beatArr = [Float](repeating: 0, count: Self.winFrames)
            var downArr = [Float](repeating: 0, count: Self.winFrames)
            if Self.readLogits(bArr, into: &beatArr) && Self.readLogits(dArr, into: &downArr) {
                let runMs = (CACurrentMediaTime() - t0) * 1000.0
                parseSclm(beat: beatArr, down: downArr, windowEndMs: windowEndMs, runMs: runMs, gen: gen)
            }
        } catch {
            // Keep last valid snapshot on transient failure.
        }
    }

    private func parseSclm(beat: [Float], down: [Float], windowEndMs: Double, runMs: Double, gen: UInt64) {
        stateLock.lock()
        let thresh = sclmThresh
        stateLock.unlock()

        var beatTimes: [Double] = []
        beatTimes.reserveCapacity(24)
        var lastBeatIdx = -1000
        var lastDownIdx = -1000
        var lastDownMs = -1.0
        var peakLogit: Float = -10.0

        for t in 2 ..< Self.winFrames {
            let cB = beat[t - 1]
            if cB >= thresh && cB >= beat[t - 2] && cB >= beat[t] && (t - lastBeatIdx) >= Self.sclmCooldown {
                let timeMs = windowEndMs + Double(t - (Self.winFrames - 1)) * 20.0
                beatTimes.append(timeMs)
                if cB > peakLogit { peakLogit = cB }
                lastBeatIdx = t

                let maxD = max(down[t - 2], max(down[t - 1], down[t]))
                if maxD >= thresh && (t - lastDownIdx) >= Self.sclmCooldown * 2 {
                    lastDownMs = timeMs
                    lastDownIdx = t
                }
            }
        }

        let snap: BmlSnapshot
        if beatTimes.count < 2 {
            snap = BmlSnapshot(bpm: 0, conf: 0, lastBeatMs: -1, lastDownbeatMs: -1, runMs: runMs)
        } else {
            var rawIbis: [Double] = []
            rawIbis.reserveCapacity(beatTimes.count)
            for i in 1 ..< beatTimes.count {
                let dt = beatTimes[i] - beatTimes[i - 1]
                if dt >= 250.0 && dt <= 1400.0 { rawIbis.append(dt) }
            }
            if rawIbis.isEmpty {
                snap = BmlSnapshot(bpm: 0, conf: 0, lastBeatMs: -1, lastDownbeatMs: -1, runMs: runMs)
            } else {
                rawIbis.sort()
                // Missed-beat-aware IBI folding: lower quartile estimates true beat
                // period even when up to ~50% of intervals are 2x missed-beat gaps.
                let base = rawIbis[min(rawIbis.count - 1, rawIbis.count / 4)]
                var folded: [Double] = []
                folded.reserveCapacity(rawIbis.count)
                for dt in rawIbis {
                    if dt >= base * 1.75 && dt <= base * 2.25 && (dt * 0.5) >= 250.0 {
                        folded.append(dt * 0.5)
                    } else if dt >= base * 2.75 && dt <= base * 3.25 && (dt / 3.0) >= 250.0 {
                        folded.append(dt / 3.0)
                    } else {
                        folded.append(dt)
                    }
                }
                folded.sort()
                let medIbi = folded[folded.count / 2]
                let bpm = 60000.0 / medIbi
                // IBI-regularity confidence: a single strong peak in a noisy/chaotic
                // 5 s window must not report conf=0.99 when intervals scatter.
                var inliers = 0
                let tol = medIbi * 0.12
                for dt in folded {
                    if abs(dt - medIbi) <= tol { inliers += 1 }
                }
                var regularity = Double(inliers) / Double(folded.count)
                if folded.count < 3 { regularity *= 0.5 }
                let peakConf = min(1.0, max(0.0, 1.0 / (1.0 + exp(-Double(peakLogit)))))
                let conf = min(1.0, max(0.0, peakConf * regularity * regularity))
                snap = BmlSnapshot(
                    bpm: bpm,
                    conf: conf,
                    lastBeatMs: beatTimes.last ?? -1,
                    lastDownbeatMs: lastDownMs,
                    runMs: runMs
                )
            }
        }
        stateLock.lock()
        if resetGen == gen {
            lastSnap = snap
        }
        stateLock.unlock()
    }

    func snapshot() -> BmlSnapshot? {
        stateLock.lock()
        let s = lastSnap
        stateLock.unlock()
        return s
    }

    func reset() {
        lpState = 0
        resamplePos = 0
        prevSample = 0
        pcmHead = 0
        pcmFill = 0
        hopAccum = 0
        melHead = 0
        melCount = 0
        framesSinceRun = 0
        for i in 0 ..< melRing.count { melRing[i] = 0 }
        stateLock.lock()
        resetGen &+= 1
        lastSnap = nil
        stateLock.unlock()
    }
}

/// Lightweight 8x decimation harmonic branch (issue-145, Phase 2) — iOS Swift.
/// 4th-order Butterworth LPF (2600 Hz) -> 6 kHz -> 1024-pt Hann vDSP FFT @ 10 Hz
/// -> causal HRPS (L_h=11, L_p=17, beta=1.8) -> HPCP (90-2800 Hz, 4 harmonics)
/// -> 6D Tonnetz Dual-EMA HCDF (200 ms / 1000 ms) + Chroma Entropy.
private final class HarmonicBranch {
    private let decim = 8
    private let fftN = 1024
    private let halfN = 512
    private let hopSamples = 600
    private let hrpsTimeLen = 11
    private let hrpsFreqHalf = 8
    private let hrpsBeta = 1.8
    private let ln12 = log(12.0)

    private var sr: Double
    private var decSr: Double
    private var b0a = 0.0, b1a = 0.0, b2a = 0.0, a1a = 0.0, a2a = 0.0, z1a = 0.0, z2a = 0.0
    private var b0b = 0.0, b1b = 0.0, b2b = 0.0, a1b = 0.0, a2b = 0.0, z1b = 0.0, z2b = 0.0
    private var decimPhase = 0

    private var ring: [Float]
    private var ringWrite = 0
    private var ringFilled = 0
    private var hopCount = 0
    private var hann: [Float]
    private var windowed: [Float]
    private var realp: [Float]
    private var imagp: [Float]
    private var fftSetup: FFTSetup?

    private var mag: [Double]
    private var harmMag: [Double]
    private var histMag: [[Double]]
    private var histIdx = 0
    private var histFilled = 0
    private var tempTime: [Double]
    private var tempFreq: [Double]
    private var chroma: [Double]
    private var tonnetzFast = [Double](repeating: 0.0, count: 6)
    private var tonnetzSlow = [Double](repeating: 0.0, count: 6)
    private var tonnetzSeeded = false
    private var phiMat: [[Double]]

    private(set) var harmonicFlux: Double = 0.0
    private(set) var chromaEntropy: Double = 1.0

    init(sampleRate: Int = 48000) {
        self.sr = max(Double(sampleRate), 8000.0)
        self.decSr = self.sr / Double(decim)
        self.ring = [Float](repeating: 0, count: fftN)
        self.hann = [Float](repeating: 0, count: fftN)
        vDSP_hann_window(&self.hann, vDSP_Length(fftN), Int32(vDSP_HANN_NORM))
        self.windowed = [Float](repeating: 0, count: fftN)
        self.realp = [Float](repeating: 0, count: halfN)
        self.imagp = [Float](repeating: 0, count: halfN)
        self.fftSetup = vDSP_create_fftsetup(vDSP_Length(10), FFTRadix(kFFTRadix2))
        self.mag = [Double](repeating: 0, count: halfN)
        self.harmMag = [Double](repeating: 0, count: halfN)
        self.histMag = Array(repeating: [Double](repeating: 0, count: halfN), count: hrpsTimeLen)
        self.tempTime = [Double](repeating: 0, count: hrpsTimeLen)
        self.tempFreq = [Double](repeating: 0, count: hrpsFreqHalf * 2 + 1)
        self.chroma = [Double](repeating: 0, count: 12)
        self.phiMat = Array(repeating: [Double](repeating: 0, count: 12), count: 6)
        configureBiquads(self.sr)
        for l in 0 ..< 12 {
            let a1 = Double(l) * (7.0 * Double.pi / 6.0)
            let a2 = Double(l) * (3.0 * Double.pi / 2.0)
            let a3 = Double(l) * (2.0 * Double.pi / 3.0)
            phiMat[0][l] = sin(a1); phiMat[1][l] = cos(a1)
            phiMat[2][l] = sin(a2); phiMat[3][l] = cos(a2)
            phiMat[4][l] = 0.5 * sin(a3); phiMat[5][l] = 0.5 * cos(a3)
        }
    }

    deinit {
        if let setup = fftSetup { vDSP_destroy_fftsetup(setup) }
    }

    private func configureBiquads(_ srHz: Double) {
        let fc = min(2600.0, srHz * 0.42)
        let w0 = 2.0 * Double.pi * fc / srHz
        let cosW = cos(w0); let sinW = sin(w0)
        let q1 = 0.541196100146197; let q2 = 1.3065629648763766
        let alpha1 = sinW / (2.0 * q1); let a01 = 1.0 + alpha1
        b0a = ((1.0 - cosW) * 0.5) / a01; b1a = (1.0 - cosW) / a01; b2a = b0a
        a1a = (-2.0 * cosW) / a01; a2a = (1.0 - alpha1) / a01
        let alpha2 = sinW / (2.0 * q2); let a02 = 1.0 + alpha2
        b0b = ((1.0 - cosW) * 0.5) / a02; b1b = (1.0 - cosW) / a02; b2b = b0b
        a1b = (-2.0 * cosW) / a02; a2b = (1.0 - alpha2) / a02
    }

    func pushSamples(_ samples: [Float], count: Int) {
        let n = min(count, samples.count)
        for i in 0 ..< n {
            let x = Double(samples[i])
            let y1 = b0a * x + z1a
            z1a = b1a * x - a1a * y1 + z2a
            z2a = b2a * x - a2a * y1
            let y2 = b0b * y1 + z1b
            z1b = b1b * y1 - a1b * y2 + z2b
            z2b = b2b * y1 - a2b * y2
            decimPhase += 1
            if decimPhase >= decim {
                decimPhase = 0
                ring[ringWrite] = Float(y2)
                ringWrite = (ringWrite + 1) % fftN
                if ringFilled < fftN { ringFilled += 1 }
                hopCount += 1
                if hopCount >= hopSamples && ringFilled >= fftN {
                    hopCount = 0
                    processHarmonicFrame()
                }
            }
        }
    }

    private func processHarmonicFrame() {
        guard let setup = fftSetup else { return }
        for i in 0 ..< fftN {
            let idx = (ringWrite + i) % fftN
            windowed[i] = ring[idx] * hann[i]
        }
        realp.withUnsafeMutableBufferPointer { rBuf in
            imagp.withUnsafeMutableBufferPointer { iBuf in
                var split = DSPSplitComplex(realp: rBuf.baseAddress!, imagp: iBuf.baseAddress!)
                windowed.withUnsafeBytes { raw in
                    let ptr = raw.bindMemory(to: DSPComplex.self).baseAddress!
                    vDSP_ctoz(ptr, 2, &split, 1, vDSP_Length(halfN))
                }
                vDSP_fft_zrip(setup, &split, 1, vDSP_Length(10), FFTDirection(FFT_FORWARD))
                let scale = 1.0 / Double(2 * fftN)
                for k in 0 ..< halfN {
                    mag[k] = hypot(Double(split.realp[k]), Double(split.imagp[k])) * scale
                }
            }
        }
        histMag[histIdx] = mag
        histIdx = (histIdx + 1) % hrpsTimeLen
        if histFilled < hrpsTimeLen { histFilled += 1 }

        let binHz = decSr / Double(fftN)
        let minBin = max(1, Int(90.0 / binHz))
        let maxBin = min(halfN - 2, Int(2800.0 / binHz))
        guard minBin < maxBin else { return }
        for k in minBin ... maxBin {
            for t in 0 ..< histFilled { tempTime[t] = histMag[t][k] }
            let yh = medianOf(&tempTime, len: histFilled)
            var fc = 0
            for j in max(0, k - hrpsFreqHalf) ... min(halfN - 1, k + hrpsFreqHalf) {
                tempFreq[fc] = mag[j]; fc += 1
            }
            let yp = medianOf(&tempFreq, len: fc)
            let num = yh * yh
            let den = num + (hrpsBeta * yp) * (hrpsBeta * yp) + 1e-12
            harmMag[k] = mag[k] * (num / den)
        }
        for c in 0 ..< 12 { chroma[c] = 0.0 }
        for k in minBin ... maxBin {
            let m = harmMag[k]
            if m <= 1e-6 || m < harmMag[k - 1] || m < harmMag[k + 1] { continue }
            let freq = Double(k) * binHz
            let weight = m * m
            var hDecay = 1.0
            for h in 1 ... 4 {
                let fFund = freq / Double(h)
                if fFund < 90.0 { break }
                let semi = 12.0 * (log(fFund / 440.0) / log(2.0)) + 69.0
                let pc = fmod(fmod(semi, 12.0) + 12.0, 12.0)
                for c in 0 ..< 12 {
                    var d = abs(pc - Double(c))
                    if d > 6.0 { d = 12.0 - d }
                    if d < 0.67 {
                        let w = cos(0.5 * Double.pi * d / 0.67)
                        chroma[c] += weight * hDecay * w * w
                    }
                }
                hDecay *= 0.6
            }
        }
        var cSum = 0.0
        for c in 0 ..< 12 { cSum += chroma[c] }
        if cSum <= 1e-12 {
            chromaEntropy = 1.0; harmonicFlux = 0.0; return
        }
        var hEnt = 0.0
        for c in 0 ..< 12 {
            let p = chroma[c] / cSum
            chroma[c] = p
            if p > 1e-12 { hEnt -= p * log(p + 1e-12) }
        }
        chromaEntropy = min(max(hEnt / ln12, 0.0), 1.0)
        let aFast = 1.0 - exp(-0.1 / 0.2)
        let aSlow = 1.0 - exp(-0.1 / 1.0)
        var distSq = 0.0
        for d in 0 ..< 6 {
            var z = 0.0
            for l in 0 ..< 12 { z += phiMat[d][l] * chroma[l] }
            if !tonnetzSeeded {
                tonnetzFast[d] = z; tonnetzSlow[d] = z
            } else {
                tonnetzFast[d] += aFast * (z - tonnetzFast[d])
                tonnetzSlow[d] += aSlow * (z - tonnetzSlow[d])
            }
            let diff = tonnetzFast[d] - tonnetzSlow[d]
            distSq += diff * diff
        }
        tonnetzSeeded = true
        harmonicFlux = min(max(sqrt(distSq), 0.0), 3.0)
    }

    private func medianOf(_ arr: inout [Double], len: Int) -> Double {
        if len <= 0 { return 0.0 }
        for i in 1 ..< len {
            let key = arr[i]
            var j = i - 1
            while j >= 0 && arr[j] > key { arr[j + 1] = arr[j]; j -= 1 }
            arr[j + 1] = key
        }
        return arr[len / 2]
    }
}

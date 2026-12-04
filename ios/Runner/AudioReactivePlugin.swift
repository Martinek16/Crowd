import Flutter
import UIKit
import AVFoundation
import Accelerate

public class AudioReactivePlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private var eventSink: FlutterEventSink?
    private var methodChannel: FlutterMethodChannel?
    private var eventChannel: FlutterEventChannel?

    // Audio Engine
    private let audioEngine = AVAudioEngine()
    private var isRunning = false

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

    // Mel-weighted OSF state (replaces spectral flux)
    private var prevOsfMagnitudes: [Float]?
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

        methodChannel?.setMethodCallDelegate(self)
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
        if let fps = args["featureHz"] as? Int {
            featureHz = Double(fps)
        }
        if let buf = args["bufferSize"] as? Int {
            bufferSize = AVAudioFrameCount(buf)
        }
        // Native DSP tunables (pushed from dsp_version_config via DspParams.nativeConfigMap)
        if let v = args["native_osf_beat_thresh"] as? Double { osfBeatThresh = Float(v) }
        if let v = args["native_bass_veto_min"]   as? Double { bassVetoMin    = Float(v) }
        if let v = args["native_silence_rms"]     as? Double { silenceRmsThresh = Float(v) }
        if let v = args["native_refractory_pct"]  as? Double { refractoryPct  = Float(v) }
        if let v = args["native_refractory_min_ms"] as? Double { refractoryMinMs = Float(v) }
        if let v = args["native_band_norm_enabled"] as? Double { bandNormEnabled = v >= 0.5 }
        if let v = args["native_adaptive_osf_enabled"] as? Double { adaptiveOsfEnabled = v >= 0.5 }
        if let v = args["native_adaptive_osf_ios"]     as? Double { adaptiveOsfIosEnabled = v >= 0.5 }
        if let v = args["native_adaptive_osf_k"]       as? Double { adaptiveOsfK = Float(v) }
        if let v = args["native_adaptive_osf_floor"]   as? Double { adaptiveOsfFloor = Float(v) }
        if let v = args["native_stale_enabled"]        as? Double { staleEnabled = v >= 0.5 }
        if let v = args["pll_tempo_inject"]            as? Double { pllTempoInject = v >= 0.5 }
        if let v = args["native_reblend_conf"]         as? Double { reblendConfThresh = Float(min(max(v, 0.05), 0.60)) }
        if let v = args["native_input_gain"]           as? Double { inputGainCfg = Float(min(max(v, -1.0), 1.0)) }
        // Remaining Android keys (native_octave_fix_enabled, native_alt_*,
        // native_ts_comp_enabled, native_whitening_enabled,
        // native_superflux_enabled) have no iOS implementation yet — ignored.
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
        self.eventSink = nil
        return nil
    }

    private func start(result: FlutterResult?) {
        if isRunning {
            result?(nil)
            return
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers])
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

        // Register for route-change notifications (headphones in/out, AirPods connect, BT switch).
        // Route changes do NOT fire an interruption; they require a separate handler.
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.routeChangeNotification, object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(_:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )

        setupAudioTap()

        do {
            audioEngine.prepare()
            try audioEngine.start()
            isRunning = true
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
        audioEngine.inputNode.removeTap(onBus: 0)
        audioEngine.stop()
        isRunning = false
    }

    private func restartAudio() {
        stop()
        start(result: nil)
    }

    @objc private func handleAudioInterruption(_ notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }

        switch type {
        case .began:
            // Audio interrupted (phone call, Siri, etc.) — engine stops automatically
            if isRunning {
                audioEngine.inputNode.removeTap(onBus: 0)
                audioEngine.stop()
            }
        case .ended:
            // Interruption ended — check if we should resume
            let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            if options.contains(.shouldResume) && isRunning {
                // Re-activate session and restart engine
                DispatchQueue.main.async { [weak self] in
                    self?.restartAfterInterruption()
                }
            }
        @unknown default:
            break
        }
    }

    @objc private func handleRouteChange(_ notification: Notification) {
        guard let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }

        switch reason {
        case .newDeviceAvailable,       // headphones / BT connected
             .oldDeviceUnavailable,     // headphones / BT disconnected
             .categoryChange:           // session category changed externally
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
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setActive(true)
            applyInputGain(session)  // an interruption resets the analog stage
            setupAudioTap()
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            NSLog("[Crowd/Audio] restart after interruption failed: \(error.localizedDescription)")
            audioDrops += 1
        }
    }

    private func setupAudioTap() {
        let inputNode = audioEngine.inputNode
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
        // Reset tempo tracking state
        for i in 0..<resonators.count { resonators[i] = 0 }
        for i in 0..<osfRing.count { osfRing[i] = 0 }
        osfRingHead = 0
        osfRingCount = 0
        pllPhase = 0
        pllPeriodMs = 500
        lastPllTimeMs = 0
        lastBeatMs = 0
        memorizedBpm = 0
        memorizedOnsetCount = 0
        prevOsfMagnitudes = nil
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
    }

    private func processAudio(buffer: AVAudioPCMBuffer, time: AVAudioTime) {
        let callbackStart = Date().timeIntervalSince1970

        guard let channelData = buffer.floatChannelData else { return }
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }
        let ptr = channelData[0]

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

    private func processHop(now: TimeInterval, startDsp: TimeInterval) {
        let samplesToProcess = fftSize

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

        // Feed the adaptive-threshold distribution (music frames only) and
        // recompute every ~16 buffers once ~1s of data exists (Android parity).
        if adaptiveOsfActive && !isSilent {
            adaptiveOsfRing[adaptiveOsfHead] = osf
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

        let postDsp = Date().timeIntervalSince1970
        let dspDuration = (postDsp - startDsp) * 1000.0
        totalDspTime += dspDuration
        dspCount += 1

        // Update tempo tracking every hop for fast BPM convergence.
        // This also runs the PLL which may set nativeIsBeat = true.
        updateTempoTracking(osf: osf, nowMs: now)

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
                             tempoStale: staleEnabled ? nativeTempoStale : nil)
            lastFeatureTime = now
            nativeIsBeat = false
            pendingBeatCount = 0
            peakOsfSinceEmit = 0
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

    /// Mel-weighted OSF (Onset Strength Function).
    /// Perceptual frequency weighting: bass/kick get 4× weight vs hi-hat.
    private func computeMelWeightedOsf(magnitudes: [Float], halfN: Int) -> Float {
        let prev = prevOsfMagnitudes
        prevOsfMagnitudes = magnitudes

        guard let prev = prev else { return 0 }

        let binHz = Float(currentSampleRate) / Float(fftSize)
        var osf: Float = 0
        for i in 1..<halfN {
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
            let delta = magnitudes[i] - prev[i]
            if delta > 0 { osf += delta * melWeight }
        }
        osf /= Float(halfN)
        // Running max normalization — decays slowly: ×0.998 per frame.
        // FREEZE during silence: if allowed to decay during a breakdown, the
        // running max collapses and every frame saturates at 1.0 when the beat
        // returns, causing a 2–3s storm of false onsets before it recovers.
        if !isSilent {
            osfRunningMax = max(osfRunningMax * 0.998, max(osf, 0.001))
        }
        return min(osf / osfRunningMax, 1.0)
    }

    /// Update resonant filter bank and PLL with the new OSF value.
    private func updateTempoTracking(osf: Float, nowMs: TimeInterval) {
        // Store OSF in ring buffer
        osfRing[osfRingHead] = osf
        osfRingHead = (osfRingHead + 1) % 180
        if osfRingCount < 180 { osfRingCount += 1 }

        // Actual call interval — correct regardless of call rate.
        let frameMs: Float = lastTempoUpdateMs > 0
            ? max(1.0, min(100.0, Float((nowMs - lastTempoUpdateMs) * 1000)))
            : Float(1000.0 / featureHz)
        lastTempoUpdateMs = nowMs

        var bestScore: Float = 0
        var bestIdx = -1
        var totalScore: Float = 0

        for i in 0..<tempoCandidates.count {
            let bpm = tempoCandidates[i]
            let periodFrames = max(1, min(Int((60000 / bpm / frameMs).rounded()), osfRingCount - 1))
            let delayedIdx = ((osfRingHead - periodFrames - 1 + 540) % 180)
            let delayedOsf: Float = osfRingCount > periodFrames ? osfRing[delayedIdx] : 0

            // Resonator: exponential smoothing of OSF autocorrelation
            resonators[i] = resonators[i] * 0.94 + osf * delayedOsf

            // Groove prior: +15% for 90–145 BPM
            let prior: Float = (bpm >= 90 && bpm <= 145) ? 0.15 : 0
            let score = resonators[i] * (1 + prior)
            totalScore += score
            if score > bestScore {
                bestScore = score
                bestIdx = i
            }
        }

        let conf: Float = (totalScore > 0 && bestIdx >= 0)
            ? min(bestScore / totalScore * 5, 1.0)
            : 0

        // Competitive inhibition: when one BPM is clearly dominant, drain all
        // rivals 4× faster than the normal decay. Without this, after a DJ
        // BPM shift the old tempo ghost persists for ~8s and causes the output
        // to flip-flop between old and new BPM.
        if bestIdx >= 0 && conf > 0.55 {
            for i in 0..<resonators.count where i != bestIdx {
                resonators[i] *= 0.75
            }
        }

        let detectedBpm: Float = bestIdx >= 0 ? tempoCandidates[bestIdx] : 0

        nativeTempoConf = nativeTempoConf * 0.9 + conf * 0.1
        if conf > reblendConfThresh && detectedBpm > 0 {
            nativeTempoBpm = nativeTempoBpm == 0 ? detectedBpm
                : nativeTempoBpm * 0.92 + detectedBpm * 0.08
            lastReblendMs = nowMs  // winner revalidated against live OSF
            if nativeTempoConf > 0.6 { memorizedBpm = nativeTempoBpm }
        } else if nativeTempoConf < 0.25 && memorizedBpm > 0 {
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

        // Tempo staleness (dark-launched): decay the reported confidence while
        // the resonator winner has not been revalidated, and publish the bit.
        // The confidence decay that used to sit here was removed 2026-07-28 for
        // the reason documented in AudioReactivePlugin.kt — the conf EMA
        // overwhelms it ~100:1, and a decay strong enough to matter would drop
        // conf under this file's own 0.45 / 0.3 gates and kill native beat
        // emission on a stale-but-correct tempo. Android parity.
        nativeTempoStale = staleEnabled && nativeTempoBpm > 0 &&
            lastReblendMs > 0 && (nowMs - lastReblendMs) > staleAfterSec

        updatePLL(osf: osf, nowMs: nowMs)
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
                                  tempoStale: Bool? = nil) {
        let t = Int(now * 1000)
        var event: [String: Any] = [
            "type": "features",
            "t": t,
            "env": Double(min(env, 1.0)),
            "onset": Double(min(onsetValue, 1.0)),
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
            "bassRaw": Double(lastBassRaw),
            "pllBpm": pllPeriodMs > 0 ? Double(60000 / pllPeriodMs) : 0,
        ]
        // Absent while native_stale_enabled is off → Dart arbiter keeps its
        // local freshness heuristic (dark-launch identical behaviour).
        if let tempoStale = tempoStale {
            event["nativeTempoStale"] = tempoStale
        }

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
}

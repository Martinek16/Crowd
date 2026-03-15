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
            if let args = call.arguments as? [String: Any] {
                applyConfig(args)
                if isRunning {
                    restartAudio()
                }
            }
            result(nil)
        case "getPlatformInfo":
            result(getPlatformInfo())
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func applyConfig(_ args: [String: Any]) {
        if let fps = args["featureHz"] as? Int {
            featureHz = Double(fps)
        }
        if let buf = args["bufferSize"] as? Int {
            bufferSize = AVAudioFrameCount(buf)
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

        // Register for interruption notifications (phone calls, Siri, etc.)
        NotificationCenter.default.removeObserver(self, name: AVAudioSession.interruptionNotification, object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAudioInterruption(_:)),
            name: AVAudioSession.interruptionNotification,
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

    private func restartAfterInterruption() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            setupAudioTap()
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            // Best-effort: if restart fails, audioDrops will accumulate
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

        inputNode.installTap(onBus: 0, bufferSize: bufferSize, format: format) { [weak self] (buffer, time) in
            guard let self = self else { return }
            self.processAudio(buffer: buffer, time: time)
        }
    }

    private func processAudio(buffer: AVAudioPCMBuffer, time: AVAudioTime) {
        let startDsp = Date().timeIntervalSince1970

        guard let channelData = buffer.floatChannelData else { return }
        let frames = Int(buffer.frameLength)
        let ptr = channelData[0]
        let samplesToProcess = min(frames, fftSize)

        // --- Fill sub-bass ring buffer ---
        for i in 0 ..< frames {
            subBassRingBuf[subBassRingPos] = ptr[i]
            subBassRingPos += 1
            if subBassRingPos >= subBassSize {
                subBassRingPos = 0
                subBassRingFilled = true
            }
        }

        // --- Sub-bass FFT (2048-point) ---
        if subBassRingFilled {
            lastSubBassValue = computeSubBassFromRingBuffer()
        }

        // --- Time-domain stats ---
        var rmsSum: Float = 0
        var peak: Float = 0
        vDSP_measqv(ptr, 1, &rmsSum, vDSP_Length(samplesToProcess))
        let rms = sqrt(rmsSum)
        vDSP_maxmgv(ptr, 1, &peak, vDSP_Length(samplesToProcess))

        // --- Apply Hann window (reuse pre-allocated windowedSamples) ---
        let count = min(samplesToProcess, fftSize)
        vDSP_vmul(ptr, 1, hannWindow, 1, &windowedSamples, 1, vDSP_Length(count))
        // Zero-pad rest if needed
        if count < fftSize {
            for i in count..<fftSize {
                windowedSamples[i] = 0
            }
        }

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

        // --- Spectral flux ---
        let spectralFlux = computeSpectralFlux(magnitudes: fftMagnitudes, halfN: halfN)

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

        onsetValue = min(envOnset * 0.4 + spectralFlux * 0.6, 1.0)

        let now = Date().timeIntervalSince1970
        let dspDuration = (now - startDsp) * 1000.0
        totalDspTime += dspDuration
        dspCount += 1

        if (now - lastFeatureTime) >= (1.0 / featureHz) {
            let boostedRms = Double(min(rms * 2.5, 1.0))
            sendFeatureEvent(now: now, rms: boostedRms, peak: peak,
                             bands: bands, spectralCentroid: spectralCentroid,
                             spectralFlux: spectralFlux)
            lastFeatureTime = now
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
        return min(sum / Float(hiBin - loBin + 1) * 4.0, 1.0)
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
            bands[band] = min(sum / Float(hiBin - loBin + 1) * 4.0, 1.0)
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

    private func sendFeatureEvent(now: TimeInterval, rms: Double, peak: Float,
                                  bands: [Float], spectralCentroid: Float,
                                  spectralFlux: Float) {
        let t = Int(now * 1000)
        let event: [String: Any] = [
            "type": "features",
            "t": t,
            "env": Double(min(env, 1.0)),
            "onset": Double(min(onsetValue, 1.0)),
            "bands": bands.map { Double($0) },
            "rms": rms,
            "peak": Double(min(peak, 1.0)),
            "spectralCentroid": Double(spectralCentroid),
            "spectralFlux": Double(spectralFlux),
        ]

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
            "thermal": getThermalStateString()
        ]

        DispatchQueue.main.async {
            self.eventSink?(event)
        }
    }
}

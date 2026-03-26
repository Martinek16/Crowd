package com.crowd.lightshow

import android.content.Context
import android.content.Intent
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.EventChannel.StreamHandler
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.*

class AudioReactivePlugin : FlutterPlugin, MethodCallHandler, StreamHandler {
    private lateinit var context: Context
    private lateinit var methodChannel: MethodChannel
    private lateinit var eventChannel: EventChannel

    private var eventSink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    // Audio Configuration
    private var sampleRate = 48000
    private var featureHz = 45

    // Main FFT (512-point for real-time high/mid frequency analysis)
    private val fftSize = 512
    private val hannWindow = FloatArray(fftSize)

    // Sub-bass ring buffer (2048-point FFT for frequencies below 94 Hz)
    // At 48kHz, 2048-point FFT gives binHz = 23.44 Hz, resolving 20-60 Hz sub-bass
    private val subBassSize = 2048
    private val subBassHannWindow = FloatArray(subBassSize)
    private val subBassRingBuf = FloatArray(subBassSize)
    private var subBassRingPos = 0
    private var subBassRingFilled = false
    private var lastSubBassValue = 0f

    // Working arrays for sub-bass FFT (pre-allocated, not on audio thread stack)
    private val subBassReal = FloatArray(subBassSize)
    private val subBassImag = FloatArray(subBassSize)

    // State
    private var isRunning = AtomicBoolean(false)
    private var recordingThread: Thread? = null
    private var audioRecord: AudioRecord? = null

    // DSP State
    private var env = 0f
    private var prevEnv = 0f
    private var onsetValue = 0f

    // Spectral flux state
    private var prevMagnitudes: FloatArray? = null
    private var spectralFluxValue = 0f

    // ─── Tempo tracking: Resonant Filter Bank + PLL ──────────────────────────
    // 29 BPM candidates: 60–200 BPM in 5-BPM steps
    private val tempoCandidates = floatArrayOf(
        60f, 65f, 70f, 75f, 80f, 85f, 90f, 95f, 100f, 105f, 110f,
        115f, 120f, 125f, 130f, 135f, 140f, 145f, 150f, 155f, 160f,
        165f, 170f, 175f, 180f, 185f, 190f, 195f, 200f
    )
    // One resonator per BPM candidate — accumulates OSF autocorrelation
    private val resonators = FloatArray(29) { 0f }

    // OSF ring buffer: 4 seconds at 45 Hz = 180 slots
    private val osfRing = FloatArray(180) { 0f }
    private var osfRingHead = 0
    private var osfRingCount = 0

    // PLL oscillator state
    private var pllPhase = 0f       // 0.0–1.0, 0 = on beat
    private var pllPeriodMs = 500f  // Initial: 120 BPM
    private var lastPllTimeMs = 0L
    private var lastBeatMs = 0L     // refractory: timestamp of last nativeIsBeat=true
    private var lastTempoUpdateMs = 0L  // for actual frame-interval measurement

    // BPM memory: last confident tempo, for fast re-lock after breakdown
    private var memorizedBpm = 0f
    private var memorizedOnsetCount = 0

    // Mel-weighted OSF state (replaces spectral flux)
    private var prevOsfMagnitudes: FloatArray? = null
    private var osfRunningMax = 0.01f  // running max for normalization

    // Output values set each feature frame
    private var nativeTempoBpm = 0f
    private var nativeTempoConf = 0f
    private var nativeBeatPhase = 0f
    private var nativeIsBeat = false
    private var nativeOsf = 0f

    // Telemetry
    private var totalDspTime = 0.0
    private var dspCount = 0
    private var audioDrops = 0
    private var lastTelemetryTime = 0L
    private var lastFeatureTime = 0L

    // 6-band frequency ranges (Hz)
    // sub_bass: 20-60, bass: 60-250, low_mid: 250-600, mid: 600-2000, high_mid: 2000-6000, treble: 6000-20000
    private val bandEdges = floatArrayOf(20f, 60f, 250f, 600f, 2000f, 6000f, 20000f)

    init {
        // Pre-compute Hann windows for both FFT sizes
        for (i in 0 until fftSize) {
            hannWindow[i] = (0.5 * (1.0 - cos(2.0 * PI * i / (fftSize - 1)))).toFloat()
        }
        for (i in 0 until subBassSize) {
            subBassHannWindow[i] = (0.5 * (1.0 - cos(2.0 * PI * i / (subBassSize - 1)))).toFloat()
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        methodChannel = MethodChannel(binding.binaryMessenger, "crowd/audio_reactive")
        eventChannel = EventChannel(binding.binaryMessenger, "crowd/audio_reactive_stream")

        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        stopEncoding()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                val args = call.arguments as? Map<String, Any>
                applyConfig(args)
                if (startRecording()) {
                    result.success(null)
                } else {
                    result.error("AUDIO_ERROR", "Failed to start audio recording", null)
                }
            }
            "stop" -> {
                stopEncoding()
                result.success(null)
            }
            "setConfig" -> {
                val args = call.arguments as? Map<String, Any>
                applyConfig(args)
                result.success(null)
            }
            "getPlatformInfo" -> {
                result.success(getPlatformInfo())
            }
            else -> result.notImplemented()
        }
    }

    private fun applyConfig(args: Map<String, Any>?) {
        if (args == null) return
        featureHz = args["featureHz"] as? Int ?: featureHz
    }

    private fun getPlatformInfo(): Map<String, Any> {
        return mapOf(
            "model" to Build.MODEL,
            "osVersion" to Build.VERSION.RELEASE,
            "powerSaver" to isPowerSaveMode(),
            "thermal" to getThermalState()
        )
    }

    private fun isPowerSaveMode(): Boolean {
        val powerManager = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        return powerManager.isPowerSaveMode
    }

    private fun getThermalState(): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            return when (pm.currentThermalStatus) {
                PowerManager.THERMAL_STATUS_NONE -> "nominal"
                PowerManager.THERMAL_STATUS_LIGHT -> "fair"
                PowerManager.THERMAL_STATUS_MODERATE -> "fair"
                PowerManager.THERMAL_STATUS_SEVERE -> "serious"
                PowerManager.THERMAL_STATUS_CRITICAL,
                PowerManager.THERMAL_STATUS_EMERGENCY,
                PowerManager.THERMAL_STATUS_SHUTDOWN -> "critical"
                else -> "unknown"
            }
        }
        return "nominal"
    }

    private fun getAudioRoute(): String {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val outputs = am.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        for (dev in outputs) {
            when {
                dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> return "bluetoothA2DP"
                dev.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> return "bluetoothSCO"
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        dev.type == AudioDeviceInfo.TYPE_BLE_HEADSET -> return "bluetoothLE"
                dev.type == AudioDeviceInfo.TYPE_WIRED_HEADSET -> return "wiredHeadset"
                dev.type == AudioDeviceInfo.TYPE_WIRED_HEADPHONES -> return "wiredHeadphones"
                dev.type == AudioDeviceInfo.TYPE_USB_HEADSET -> return "wiredHeadset"
            }
        }
        return "builtInSpeaker"
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        stopEncoding()
    }

    private fun startForegroundService() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(context, AudioCaptureService::class.java).apply {
                action = AudioCaptureService.ACTION_START
            }
            context.startForegroundService(intent)
        }
    }

    private fun stopForegroundService() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.stopService(Intent(context, AudioCaptureService::class.java))
        }
    }

    private fun startRecording(): Boolean {
        if (isRunning.get()) return true

        // Find valid sample rate
        val rates = intArrayOf(48000, 44100)
        var validRate = 0
        var minBuff = 0

        for (rate in rates) {
            minBuff = AudioRecord.getMinBufferSize(
                rate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT
            )
            if (minBuff != AudioRecord.ERROR && minBuff != AudioRecord.ERROR_BAD_VALUE) {
                validRate = rate
                break
            }
        }

        if (validRate == 0) return false
        sampleRate = validRate

        // Buffer: at least minBuff, at least fftSize*2 bytes (16-bit = 2 bytes per sample)
        val finalBuffSize = max(minBuff, fftSize * 2)

        try {
            audioRecord = AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                finalBuffSize
            )

            if (audioRecord?.state != AudioRecord.STATE_INITIALIZED) {
                audioRecord = AudioRecord(
                    MediaRecorder.AudioSource.MIC,
                    sampleRate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                    finalBuffSize
                )
            }

            if (audioRecord?.state != AudioRecord.STATE_INITIALIZED) return false

            // Start foreground service before beginning capture (API 26+ requirement)
            startForegroundService()

            audioRecord?.startRecording()
            isRunning.set(true)

            recordingThread = Thread { processAudioLoop() }
            recordingThread?.priority = Thread.MAX_PRIORITY
            recordingThread?.start()

            return true
        } catch (e: Exception) {
            e.printStackTrace()
            return false
        }
    }

    private fun stopEncoding() {
        if (!isRunning.get()) return
        isRunning.set(false)

        try {
            audioRecord?.stop()
            audioRecord?.release()
        } catch (e: Exception) {
            e.printStackTrace()
        }
        audioRecord = null

        try {
            recordingThread?.join(500)
        } catch (e: Exception) {
        }
        recordingThread = null

        stopForegroundService()
    }

    private fun processAudioLoop() {
        val buffer = ShortArray(fftSize)

        // FFT working arrays (pre-allocated, not on stack per-iteration)
        val fftReal = FloatArray(fftSize)
        val fftImag = FloatArray(fftSize)
        val magnitudes = FloatArray(fftSize / 2)

        // Reset state
        env = 0f
        prevEnv = 0f
        dspCount = 0
        totalDspTime = 0.0
        audioDrops = 0
        lastTelemetryTime = System.currentTimeMillis()
        prevMagnitudes = null
        subBassRingPos = 0
        subBassRingFilled = false
        lastSubBassValue = 0f
        // Reset tempo tracking state
        resonators.fill(0f)
        osfRing.fill(0f)
        osfRingHead = 0
        osfRingCount = 0
        pllPhase = 0f
        pllPeriodMs = 500f
        lastPllTimeMs = 0L
        lastBeatMs = 0L
        memorizedBpm = 0f
        memorizedOnsetCount = 0
        prevOsfMagnitudes = null
        osfRunningMax = 0.01f
        nativeTempoBpm = 0f
        nativeTempoConf = 0f
        nativeBeatPhase = 0f
        nativeIsBeat = false
        nativeOsf = 0f
        lastTempoUpdateMs = 0L

        while (isRunning.get()) {
            val startDsp = System.nanoTime()

            val readSize = audioRecord?.read(buffer, 0, fftSize) ?: -1
            if (readSize < 0) {
                audioDrops++
                Thread.sleep(10)
                continue
            }
            if (readSize == 0) continue

            // --- Fill sub-bass ring buffer ---
            for (i in 0 until readSize) {
                subBassRingBuf[subBassRingPos] = buffer[i] / 32767.0f
                subBassRingPos++
                if (subBassRingPos >= subBassSize) {
                    subBassRingPos = 0
                    subBassRingFilled = true
                }
            }

            // --- Sub-bass FFT (2048-point) for sub-bass band resolution ---
            // Runs every iteration when ring buffer is full; 2048-pt FFT is fast (<0.5ms)
            if (subBassRingFilled) {
                lastSubBassValue = computeSubBassFromRingBuffer()
            }

            // --- Basic time-domain stats ---
            var rmsSum = 0.0
            var peakVal = 0f

            for (i in 0 until readSize) {
                val sample = buffer[i] / 32767.0f
                val absSample = abs(sample)
                rmsSum += sample * sample
                if (absSample > peakVal) peakVal = absSample

                // Prepare windowed FFT input
                if (i < fftSize) {
                    fftReal[i] = sample * hannWindow[i]
                    fftImag[i] = 0f
                }
            }

            // Zero-pad if readSize < fftSize
            for (i in readSize until fftSize) {
                fftReal[i] = 0f
                fftImag[i] = 0f
            }

            val rms = sqrt(rmsSum / readSize).toFloat()

            // --- FFT (in-place Cooley-Tukey radix-2) ---
            fft(fftReal, fftImag, fftSize)

            // Compute magnitudes for positive frequencies
            val halfN = fftSize / 2
            for (i in 0 until halfN) {
                magnitudes[i] = sqrt(fftReal[i] * fftReal[i] + fftImag[i] * fftImag[i])
            }

            // --- 6-band energy from FFT bins ---
            val binHz = sampleRate.toFloat() / fftSize
            val bands = computeBands(magnitudes, binHz, halfN)

            // Inject sub-bass from 2048-point ring buffer FFT (overrides band[0])
            bands[0] = lastSubBassValue

            // --- Spectral centroid from raw FFT bins ---
            val spectralCentroid = computeSpectralCentroid(magnitudes, binHz, halfN)

            // --- Mel-weighted OSF onset detection (replaces spectral flux) ---
            val osf = computeMelWeightedOsf(magnitudes, halfN)
            nativeOsf = osf

            // --- True spectral flux (half-wave rectified spectral change) ---
            val spectralFlux = computeSpectralFlux(magnitudes, halfN)

            // --- Envelope & onset (time-domain, same as before) ---
            val instantEnv = rms * 2.5f
            val attack = 0.3f
            val release = 0.05f

            if (instantEnv > env) {
                env = env * (1.0f - attack) + instantEnv * attack
            } else {
                env = env * (1.0f - release) + instantEnv * release
            }

            val envOnset = max((env - prevEnv) * 5.0f, 0.0f)
            prevEnv = env

            // Combine envelope onset + mel-weighted OSF
            onsetValue = (envOnset * 0.4f + osf * 0.6f).coerceIn(0f, 1f)

            val dspTimeMs = (System.nanoTime() - startDsp) / 1_000_000.0
            totalDspTime += dspTimeMs
            dspCount++

            // Feature throttle
            val now = System.currentTimeMillis()

            // Update tempo tracking every buffer for fast BPM convergence.
            updateTempoTracking(osf, now)
            if ((now - lastFeatureTime) >= (1000 / featureHz)) {
                sendFeatureEvent(
                    now,
                    env.coerceIn(0f, 1f),
                    onsetValue,
                    bands,
                    rms.coerceIn(0f, 1f),
                    peakVal.coerceIn(0f, 1f),
                    spectralCentroid,
                    spectralFlux,
                    nativeTempoBpm,
                    nativeTempoConf,
                    nativeBeatPhase,
                    nativeIsBeat,
                    nativeOsf,
                )
                lastFeatureTime = now
                nativeIsBeat = false
            }

            // Telemetry
            if ((now - lastTelemetryTime) >= 1000) {
                sendTelemetryEvent(now)
                lastTelemetryTime = now
                dspCount = 0
                totalDspTime = 0.0
            }
        }
    }

    /**
     * Compute sub-bass energy using a 2048-point FFT on the ring buffer.
     * At 48kHz, binHz = 23.44 Hz, resolving 20-60 Hz (sub-bass range).
     * Returns normalized [0, 1] sub-bass energy.
     */
    private fun computeSubBassFromRingBuffer(): Float {
        // Unroll circular buffer into working arrays with Hann window applied
        val startIdx = subBassRingPos  // oldest sample starts here
        for (i in 0 until subBassSize) {
            val sample = subBassRingBuf[(startIdx + i) % subBassSize]
            subBassReal[i] = sample * subBassHannWindow[i]
            subBassImag[i] = 0f
        }

        fft(subBassReal, subBassImag, subBassSize)

        val subBinHz = sampleRate.toFloat() / subBassSize
        val loBin = max(1, (20f / subBinHz).toInt())
        val hiBin = min(subBassSize / 2 - 1, (60f / subBinHz).toInt())

        if (hiBin < loBin) return 0f

        var sum = 0f
        for (bin in loBin..hiBin) {
            sum += sqrt(subBassReal[bin] * subBassReal[bin] + subBassImag[bin] * subBassImag[bin])
        }
        return (sum / (hiBin - loBin + 1) * 4.0f).coerceIn(0f, 1f)
    }

    /**
     * Compute 6-band energy from FFT magnitudes.
     * Band[0] (sub_bass) is overridden by the 2048-point ring buffer result after this call.
     */
    private fun computeBands(magnitudes: FloatArray, binHz: Float, halfN: Int): FloatArray {
        val numBands = 6
        val bands = FloatArray(numBands)

        for (band in 0 until numBands) {
            val loFreq = bandEdges[band]
            val hiFreq = bandEdges[band + 1]
            val loBin = max(1, (loFreq / binHz).toInt())
            val hiBin = min(halfN - 1, (hiFreq / binHz).toInt())

            if (hiBin <= loBin) continue

            var sum = 0f
            for (bin in loBin..hiBin) {
                sum += magnitudes[bin]
            }
            bands[band] = (sum / (hiBin - loBin + 1) * 4.0f).coerceIn(0f, 1f)
        }

        return bands
    }

    /**
     * Spectral centroid: weighted average frequency of the spectrum.
     * Returns normalized 0.0 (bass heavy) to 1.0 (treble heavy).
     */
    private fun computeSpectralCentroid(magnitudes: FloatArray, binHz: Float, halfN: Int): Float {
        var weightedSum = 0.0
        var magnitudeSum = 0.0

        for (i in 1 until halfN) {
            val freq = i * binHz
            val mag = magnitudes[i].toDouble()
            weightedSum += freq * mag
            magnitudeSum += mag
        }

        if (magnitudeSum < 0.0001) return 0.5f

        val centroidHz = weightedSum / magnitudeSum
        val logCentroid = ln(centroidHz.coerceIn(100.0, 8000.0) / 100.0) / ln(80.0)
        return logCentroid.toFloat().coerceIn(0f, 1f)
    }

    /**
     * Spectral flux: half-wave rectified change in spectral magnitudes.
     */
    private fun computeSpectralFlux(magnitudes: FloatArray, halfN: Int): Float {
        val prev = prevMagnitudes
        prevMagnitudes = magnitudes.copyOf()

        if (prev == null) return 0f

        var flux = 0f
        for (i in 0 until halfN) {
            val diff = magnitudes[i] - prev[i]
            if (diff > 0) flux += diff
        }

        flux /= halfN
        return (flux * 15.0f).coerceIn(0f, 1f)
    }

    private fun sendFeatureEvent(
        t: Long,
        env: Float,
        onset: Float,
        bands: FloatArray,
        rms: Float,
        peak: Float,
        spectralCentroid: Float,
        spectralFlux: Float,
        tempoBpm: Float = 0f,
        tempoConf: Float = 0f,
        beatPhase: Float = 0f,
        isBeatNative: Boolean = false,
        osfValue: Float = 0f,
    ) {
        val event = mapOf(
            "type" to "features",
            "t" to t,
            "env" to env,
            "onset" to onset,
            "bands" to bands.toList(),
            "rms" to rms,
            "peak" to peak,
            "spectralCentroid" to spectralCentroid,
            "spectralFlux" to spectralFlux,
            "nativeTempoBpm" to tempoBpm,
            "nativeTempoConf" to tempoConf,
            "nativeBeatPhase" to beatPhase,
            "nativeIsBeat" to isBeatNative,
            "nativeOsf" to osfValue,
        )
        mainHandler.post {
            eventSink?.success(event)
        }
    }

    private fun sendTelemetryEvent(t: Long) {
        val avgDsp = if (dspCount > 0) totalDspTime / dspCount else 0.0

        val event = mapOf(
            "type" to "telemetry",
            "t" to t,
            "sampleRate" to sampleRate,
            "bufferSize" to fftSize,
            "audioDrops" to audioDrops,
            "avgDspMs" to avgDsp,
            "route" to getAudioRoute(),
            "powerSaver" to isPowerSaveMode(),
            "thermal" to getThermalState()
        )
        mainHandler.post {
            eventSink?.success(event)
        }
    }

    /**
     * Mel-weighted OSF (Onset Strength Function).
     * Perceptual frequency weighting: bass/kick get 4× weight vs hi-hat.
     * This makes the onset detector ~3× more sensitive to kick drums.
     */
    private fun computeMelWeightedOsf(magnitudes: FloatArray, halfN: Int): Float {
        val prev = prevOsfMagnitudes
        prevOsfMagnitudes = magnitudes.copyOf()
        if (prev == null) return 0f

        val binHz = sampleRate.toFloat() / fftSize
        var osf = 0f
        for (i in 1 until halfN) {
            val binFreq = i * binHz
            val melWeight = when {
                binFreq < 200f  -> 4.0f                          // sub-bass + bass: kick
                binFreq < 1000f -> 2.0f                          // low-mid: snare
                binFreq < 4000f -> 1.0f                          // mid: reference
                else            -> 1f / sqrt(binFreq / 4000f)    // treble: pink noise decay
            }
            val delta = magnitudes[i] - prev[i]
            if (delta > 0f) osf += delta * melWeight
        }
        osf /= halfN
        // Running max normalization — decays slowly: ×0.998 per frame
        osfRunningMax = max(osfRunningMax * 0.998f, max(osf, 0.001f))
        return (osf / osfRunningMax).coerceIn(0f, 1f)
    }

    /**
     * Update resonant filter bank and PLL with the new OSF value.
     * Each resonator accumulates the autocorrelation of OSF at its BPM period.
     * Works during breakdowns: even weak periodic signals accumulate over 4 seconds.
     */
    private fun updateTempoTracking(osf: Float, nowMs: Long) {
        // Store OSF in ring buffer
        osfRing[osfRingHead] = osf
        osfRingHead = (osfRingHead + 1) % 180
        if (osfRingCount < 180) osfRingCount++

        // Measure actual call interval so periodFrames is correct regardless of
        // whether we're called at audio-buffer rate or feature rate.
        val frameMs = if (lastTempoUpdateMs > 0L)
            (nowMs - lastTempoUpdateMs).toFloat().coerceIn(1f, 100f)
        else
            1000f / featureHz.toFloat()
        lastTempoUpdateMs = nowMs

        // Update each resonator: correlate current OSF with OSF from 1 period ago
        var bestScore = 0f
        var bestIdx = -1
        var totalScore = 0f

        for (i in tempoCandidates.indices) {
            val bpm = tempoCandidates[i]
            val periodFrames = (60000f / bpm / frameMs).roundToInt().coerceIn(1, maxOf(osfRingCount - 1, 1))
            val delayedIdx = ((osfRingHead - periodFrames - 1 + 540) % 180)
            val delayedOsf = if (osfRingCount > periodFrames) osfRing[delayedIdx] else 0f

            // Exponential smoothing of OSF autocorrelation; 0.94 decay ≈ 8s half-life
            resonators[i] = resonators[i] * 0.94f + osf * delayedOsf

            // Groove prior: +15% for 90–145 BPM (dance music range)
            val prior = if (bpm in 90f..145f) 0.15f else 0f
            val score = resonators[i] * (1f + prior)
            totalScore += score
            if (score > bestScore) {
                bestScore = score
                bestIdx = i
            }
        }

        // Confidence: peak resonator strength relative to total
        val conf = if (totalScore > 0f && bestIdx >= 0) {
            (bestScore / totalScore * 5f).coerceIn(0f, 1f)
        } else 0f

        val detectedBpm = if (bestIdx >= 0) tempoCandidates[bestIdx] else 0f

        // Smooth tempo output
        nativeTempoConf = nativeTempoConf * 0.9f + conf * 0.1f
        if (conf > 0.3f && detectedBpm > 0f) {
            nativeTempoBpm = if (nativeTempoBpm == 0f) detectedBpm
            else nativeTempoBpm * 0.92f + detectedBpm * 0.08f
            // Save to memory when confidence is reliable
            if (nativeTempoConf > 0.6f) memorizedBpm = nativeTempoBpm
        } else if (nativeTempoConf < 0.25f && memorizedBpm > 0f) {
            // Memory re-lock: check if current onset matches memorized BPM
            if (osf > 0.35f && osfRingCount > 5) {
                val expectedFrames = (60000f / memorizedBpm / frameMs).roundToInt()
                    .coerceIn(1, osfRingCount - 1)
                val checkIdx = ((osfRingHead - expectedFrames - 1 + 540) % 180)
                val matchOsf = osfRing[checkIdx]
                if (matchOsf > 0.3f) {
                    memorizedOnsetCount++
                    if (memorizedOnsetCount >= 2) {
                        nativeTempoBpm = memorizedBpm
                        nativeTempoConf = 0.55f
                        memorizedOnsetCount = 0
                    }
                } else {
                    memorizedOnsetCount = 0
                }
            }
        }

        // Update PLL oscillator
        updatePLL(osf, nowMs)
        nativeBeatPhase = pllPhase
    }

    /**
     * Phase-Locked Loop (PLL) oscillator for continuous beat phase tracking.
     * Continues oscillating during breakdowns; corrects on strong onsets.
     * Never goes silent — ensures effects always have a phase to react to.
     */
    private fun updatePLL(osf: Float, nowMs: Long) {
        if (lastPllTimeMs == 0L) {
            lastPllTimeMs = nowMs
            return
        }
        val dt = (nowMs - lastPllTimeMs).toFloat()
        lastPllTimeMs = nowMs

        // Blend PLL period toward detected tempo
        val targetBpm = if (nativeTempoConf > 0.3f && nativeTempoBpm > 0f) nativeTempoBpm
                        else if (memorizedBpm > 0f) memorizedBpm
                        else 0f
        if (targetBpm > 0f) {
            val targetPeriod = 60000f / targetBpm
            val blendSpeed = if (nativeTempoConf > 0.3f) 0.04f * nativeTempoConf else 0.002f
            pllPeriodMs = pllPeriodMs * (1f - blendSpeed) + targetPeriod * blendSpeed
        }

        // Advance phase
        if (pllPeriodMs > 0f) {
            pllPhase = (pllPhase + dt / pllPeriodMs) % 1.0f
        }

        // PLL correction on strong onsets — only nudge phase when onset is strong
        if (osf > 0.35f) {
            val phaseError = if (pllPhase < 0.5f) -pllPhase else (1.0f - pllPhase)
            val corrStrength = osf * 0.30f
            pllPhase = (pllPhase + phaseError * corrStrength).coerceIn(0f, 1f)
        }

        // Shared refractory for both triggers: 60% of beat period, min 280ms.
        // At 120 BPM → 300ms: blocks snares/off-beats at 250ms ("and" of 1)
        // while allowing the next real beat at 500ms through.
        // Without this, snares cause a quick B→A reversal right after A→B.
        val refractory = (pllPeriodMs * 0.60f).toLong().coerceAtLeast(280L)

        // Direct onset beat: requires strong onset (65%+ of recent max).
        // Threshold 0.65 filters out snares/cymbals — kick drums dominate the
        // mel-weighted spectrum (4× weight below 200 Hz) and reliably reach 0.7+.
        if (osf > 0.65f && (nowMs - lastBeatMs) > refractory) {
            nativeIsBeat = true
            lastBeatMs = nowMs
        }

        // Phase crossing beat: secondary trigger when onset is weak/absent.
        if (pllPhase < 0.10f && (nowMs - lastBeatMs) > refractory) {
            nativeIsBeat = true
            lastBeatMs = nowMs
        }
    }

    // ─── In-place radix-2 Cooley-Tukey FFT ──────────────────────────────
    // Operates on float32 arrays for mobile performance.
    // n must be a power of 2.

    private fun fft(real: FloatArray, imag: FloatArray, n: Int) {
        // Bit-reversal permutation
        var j = 0
        for (i in 0 until n) {
            if (i < j) {
                var temp = real[i]; real[i] = real[j]; real[j] = temp
                temp = imag[i]; imag[i] = imag[j]; imag[j] = temp
            }
            var m = n shr 1
            while (m >= 1 && j >= m) {
                j -= m
                m = m shr 1
            }
            j += m
        }

        // Butterfly stages
        var mLen = 2
        while (mLen <= n) {
            val halfM = mLen shr 1
            val wReal = cos(PI / halfM).toFloat()
            val wImag = -sin(PI / halfM).toFloat()

            for (k in 0 until n step mLen) {
                var wr = 1.0f
                var wi = 0.0f
                for (jj in 0 until halfM) {
                    val idx1 = k + jj
                    val idx2 = k + jj + halfM
                    val tReal = wr * real[idx2] - wi * imag[idx2]
                    val tImag = wr * imag[idx2] + wi * real[idx2]
                    real[idx2] = real[idx1] - tReal
                    imag[idx2] = imag[idx1] - tImag
                    real[idx1] = real[idx1] + tReal
                    imag[idx1] = imag[idx1] + tImag
                    val newWr = wr * wReal - wi * wImag
                    wi = wr * wImag + wi * wReal
                    wr = newWr
                }
            }
            mLen = mLen shl 1
        }
    }
}

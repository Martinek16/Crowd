package com.crowd.lightshow

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.util.Log
import io.flutter.FlutterInjector
import java.nio.FloatBuffer
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * On-device Beat This! Live (INT8 ONNX, issue-140) engine for Android.
 *
 * Loaded lazily ONLY when `native_btl_enabled >= 0.5`. Runs on a dedicated
 * single-thread background executor every 240 ms (12 mel frames) over the last
 * 5.0 s (250 frames) of 128-bin Slaney log-mel spectrograms (`22.05 kHz`,
 * `n_fft=1024`, `hop=441`, `log1p(1000 * x)`), matching `torchaudio`.
 */
class BeatThisLiveEngine(private val context: Context) : AudioReactivePlugin.BtlEngine {
    companion object {
        private const val TAG = "Crowd/BTL"
        private const val ASSET_PATH = "assets/models/beat_this_live_int8.onnx"
        private const val TARGET_SR = 22050.0
        private const val N_FFT = 1024
        private const val N_BINS = N_FFT / 2 + 1 // 513
        private const val HOP = 441
        private const val N_MELS = 128
        private const val WIN_FRAMES = 250
        private const val STEP_FRAMES = 12 // 240 ms
        private const val NORM_SCALE = 1.0f / 32.0f // 1 / sqrt(1024)
        private const val DEFAULT_SCLM_THRESH = 0.0f // 50% prob for live phone mic
        private const val SCLM_COOLDOWN = 5
    }

    private val executor = Executors.newSingleThreadExecutor { r ->
        Thread(r, "CrowdBTL").apply { isDaemon = true }
    }
    private val busy = AtomicBoolean(false)
    private val resetGen = AtomicLong(0L)
    @Volatile private var enabled = false
    @Volatile private var sclmThresh = DEFAULT_SCLM_THRESH
    @Volatile private var closed = false
    @Volatile private var ortEnv: OrtEnvironment? = null
    @Volatile private var ortSession: OrtSession? = null
    @Volatile private var loadFailed = false

    // Latest immutable inference result read by audio thread on emit.
    @Volatile private var lastSnap: AudioReactivePlugin.BtlSnapshot? = null

    // Resampler + STFT + mel ring state (audio-thread owned).
    private var lpState = 0.0
    private var resamplePos = 0.0
    private var prevSample = 0.0f
    private val pcmRing = FloatArray(N_FFT)
    private var pcmHead = 0
    private var pcmFill = 0
    private var hopAccum = 0

    // Precomputed Hann window, radix-2 FFT tables, and sparse Slaney mel filterbank.
    private val hann = FloatArray(N_FFT) { i ->
        (0.5 * (1.0 - cos(2.0 * PI * i / N_FFT))).toFloat()
    }
    private val fftRe = FloatArray(N_FFT)
    private val fftIm = FloatArray(N_FFT)
    private val mag = FloatArray(N_BINS)
    private val melStart = IntArray(N_MELS)
    private val melEnd = IntArray(N_MELS)
    private val melWeights = Array(N_MELS) { FloatArray(0) }

    // 250 x 128 circular mel frame buffer + worker copy buffer.
    private val melRing = FloatArray(WIN_FRAMES * N_MELS)
    private var melHead = 0
    private var melCount = 0
    private var framesSinceRun = 0
    private val workerInput = FloatArray(WIN_FRAMES * N_MELS)

    init {
        buildSlaneyFilterbank()
    }

    private fun hzToMelSlaney(f: Double): Double {
        val fSp = 200.0 / 3.0
        val minLogHz = 1000.0
        val minLogMel = minLogHz / fSp
        val logStep = ln(6.4) / 27.0
        return if (f >= minLogHz) minLogMel + ln(f / minLogHz) / logStep else f / fSp
    }

    private fun melToHzSlaney(m: Double): Double {
        val fSp = 200.0 / 3.0
        val minLogHz = 1000.0
        val minLogMel = minLogHz / fSp
        val logStep = ln(6.4) / 27.0
        return if (m >= minLogMel) minLogHz * exp(logStep * (m - minLogMel)) else fSp * m
    }

    private fun buildSlaneyFilterbank() {
        val mMin = hzToMelSlaney(30.0)
        val mMax = hzToMelSlaney(11000.0)
        val fPts = DoubleArray(N_MELS + 2) { i ->
            melToHzSlaney(mMin + (mMax - mMin) * i / (N_MELS + 1))
        }
        val binHz = TARGET_SR / N_FFT
        for (m in 0 until N_MELS) {
            val fLeft = fPts[m]
            val fCenter = fPts[m + 1]
            val fRight = fPts[m + 2]
            val dLeft = max(1e-9, fCenter - fLeft)
            val dRight = max(1e-9, fRight - fCenter)
            var s = N_BINS
            var e = 0
            val tmp = FloatArray(N_BINS)
            for (k in 0 until N_BINS) {
                val freq = k * binHz
                val up = (freq - fLeft) / dLeft
                val down = (fRight - freq) / dRight
                val w = max(0.0, min(up, down)).toFloat()
                if (w > 0f) {
                    if (k < s) s = k
                    if (k + 1 > e) e = k + 1
                    tmp[k] = w
                }
            }
            if (e > s) {
                melStart[m] = s
                melEnd[m] = e
                melWeights[m] = tmp.copyOfRange(s, e)
            } else {
                melStart[m] = 0
                melEnd[m] = 0
                melWeights[m] = FloatArray(0)
            }
        }
    }

    override fun setEnabled(on: Boolean) {
        if (enabled == on) return
        enabled = on
        if (on && ortSession == null && !loadFailed && !closed) {
            try {
                executor.execute { ensureLoaded() }
            } catch (_: RejectedExecutionException) {
            }
        }
    }

    override fun setThreshold(thresh: Float) {
        sclmThresh = thresh.coerceIn(-1.0f, 2.0f)
    }

    private fun ensureLoaded() {
        if (ortSession != null || loadFailed || closed) return
        try {
            val env = OrtEnvironment.getEnvironment()
            val loader = FlutterInjector.instance().flutterLoader()
            val assetKey = loader.getLookupKeyForAsset(ASSET_PATH)
            val modelBytes = context.assets.open(assetKey).use { it.readBytes() }
            OrtSession.SessionOptions().use { opts ->
                opts.setIntraOpNumThreads(2)
                opts.setInterOpNumThreads(1)
                ortEnv = env
                ortSession = env.createSession(modelBytes, opts)
            }
            Log.i(TAG, "Loaded Beat This! Live INT8 ONNX (${modelBytes.size / 1024} KB)")
        } catch (e: Throwable) {
            loadFailed = true
            Log.e(TAG, "Failed to load Beat This! Live ONNX: ${e.message}")
        }
    }

    override fun pushPcm(samples: FloatArray, count: Int, sampleRate: Int, nowMs: Long) {
        if (!enabled || closed || loadFailed || count <= 0 || sampleRate <= 0) return
        val ratio = sampleRate.toDouble() / TARGET_SR
        val msPerSample = 1000.0 / sampleRate.toDouble()
        // Simple 1-pole anti-alias LPF (~10 kHz) before decimation when sr > 22050.
        val alpha = if (sampleRate > 25000) 0.72 else 1.0

        for (i in 0 until count) {
            val raw = samples[i].toDouble()
            lpState += alpha * (raw - lpState)
            val cur = lpState.toFloat()
            val sampleNowMs = nowMs.toDouble() - (count - 1 - i) * msPerSample

            while (resamplePos < 1.0) {
                val frac = resamplePos.toFloat()
                val interp = prevSample + frac * (cur - prevSample)
                push22kSample(interp, sampleNowMs)
                resamplePos += ratio
            }
            resamplePos -= 1.0
            prevSample = cur
        }
    }

    private fun push22kSample(s: Float, nowMs: Double) {
        pcmRing[pcmHead] = s
        pcmHead = (pcmHead + 1) and (N_FFT - 1)
        if (pcmFill < N_FFT) {
            pcmFill++
            if (pcmFill == N_FFT) {
                hopAccum = HOP // trigger first full frame immediately, then every HOP samples
            } else {
                return
            }
        } else {
            hopAccum++
        }
        if (hopAccum >= HOP) {
            hopAccum -= HOP
            computeMelFrame()
            framesSinceRun++
            if (framesSinceRun >= STEP_FRAMES && ortSession != null && !closed && busy.compareAndSet(false, true)) {
                framesSinceRun = 0
                dispatchInference(nowMs)
            }
        }
    }

    private fun computeMelFrame() {
        val mask = N_FFT - 1
        for (i in 0 until N_FFT) {
            fftRe[i] = pcmRing[(pcmHead + i) and mask] * hann[i]
            fftIm[i] = 0f
        }
        fftRadix2(fftRe, fftIm)
        for (k in 0 until N_BINS) {
            val re = fftRe[k]
            val im = fftIm[k]
            mag[k] = sqrt(re * re + im * im) * NORM_SCALE
        }
        val rowOff = melHead * N_MELS
        for (m in 0 until N_MELS) {
            val s = melStart[m]
            val e = melEnd[m]
            val w = melWeights[m]
            var acc = 0f
            var j = 0
            var k = s
            while (k < e) {
                acc += mag[k] * w[j]
                k++
                j++
            }
            melRing[rowOff + m] = ln(1.0 + 1000.0 * acc.toDouble()).toFloat()
        }
        melHead = (melHead + 1) % WIN_FRAMES
        if (melCount < WIN_FRAMES) melCount++
    }

    private fun dispatchInference(windowEndMs: Double) {
        val gen = resetGen.get()
        // Copy chronologically oldest -> newest into workerInput (zero-padded left).
        val padFrames = WIN_FRAMES - melCount
        if (padFrames > 0) {
            workerInput.fill(0f, 0, padFrames * N_MELS)
        }
        val oldest = if (melCount < WIN_FRAMES) 0 else melHead
        for (i in 0 until melCount) {
            val srcRow = (oldest + i) % WIN_FRAMES
            System.arraycopy(
                melRing,
                srcRow * N_MELS,
                workerInput,
                (padFrames + i) * N_MELS,
                N_MELS
            )
        }
        val snapBuf = workerInput.copyOf()
        try {
            executor.execute {
                try {
                    runInference(snapBuf, windowEndMs, gen)
                } finally {
                    busy.set(false)
                }
            }
        } catch (_: RejectedExecutionException) {
            busy.set(false)
        }
    }

    private fun runInference(inputData: FloatArray, windowEndMs: Double, gen: Long) {
        val env = ortEnv ?: return
        val session = ortSession ?: return
        val t0 = System.nanoTime()
        try {
            val shape = longArrayOf(1L, WIN_FRAMES.toLong(), N_MELS.toLong())
            OnnxTensor.createTensor(env, FloatBuffer.wrap(inputData), shape).use { tensor ->
                session.run(mapOf("mel" to tensor)).use { result ->
                    val beatOut = (result.get(0).value as Array<FloatArray>)[0]
                    val downOut = (result.get(1).value as Array<FloatArray>)[0]
                    val runMs = (System.nanoTime() - t0) / 1_000_000.0
                    parseSclm(beatOut, downOut, windowEndMs, runMs, gen)
                }
            }
        } catch (e: Throwable) {
            Log.w(TAG, "Inference error: ${e.message}")
        }
    }

    private fun parseSclm(beat: FloatArray, down: FloatArray, windowEndMs: Double, runMs: Double, gen: Long) {
        val thresh = sclmThresh
        val beatTimes = ArrayList<Double>(24)
        var lastBeatIdx = -1000
        var lastDownIdx = -1000
        var lastDownMs = -1.0
        var peakLogit = -10f

        for (t in 2 until WIN_FRAMES) {
            val cB = beat[t - 1]
            if (cB >= thresh && cB >= beat[t - 2] && cB >= beat[t] && (t - lastBeatIdx) >= SCLM_COOLDOWN) {
                val timeMs = windowEndMs + (t - (WIN_FRAMES - 1)) * 20.0
                beatTimes.add(timeMs)
                if (cB > peakLogit) peakLogit = cB
                lastBeatIdx = t

                val maxD = max(down[t - 2], max(down[t - 1], down[t]))
                if (maxD >= thresh && (t - lastDownIdx) >= SCLM_COOLDOWN * 2) {
                    lastDownMs = timeMs
                    lastDownIdx = t
                }
            }
        }

        if (resetGen.get() != gen) return
        if (beatTimes.size < 2) {
            lastSnap = AudioReactivePlugin.BtlSnapshot(0.0, 0.0, -1.0, -1.0, runMs)
            return
        }

        val rawIbis = ArrayList<Double>(20)
        for (i in 1 until beatTimes.size) {
            val dt = beatTimes[i] - beatTimes[i - 1]
            if (dt in 250.0..1400.0) rawIbis.add(dt)
        }
        if (rawIbis.isEmpty()) {
            lastSnap = AudioReactivePlugin.BtlSnapshot(0.0, 0.0, -1.0, -1.0, runMs)
            return
        }
        rawIbis.sort()
        // Missed-beat-aware IBI folding: lower quartile estimates the true beat
        // period even when up to ~50% of intervals are 2x missed-beat gaps.
        val base = rawIbis[min(rawIbis.size - 1, rawIbis.size / 4)]
        val folded = ArrayList<Double>(rawIbis.size)
        for (dt in rawIbis) {
            val adj = when {
                dt >= base * 1.75 && dt <= base * 2.25 && (dt * 0.5) >= 250.0 -> dt * 0.5
                dt >= base * 2.75 && dt <= base * 3.25 && (dt / 3.0) >= 250.0 -> dt / 3.0
                else -> dt
            }
            folded.add(adj)
        }
        folded.sort()
        val medIbi = folded[folded.size / 2]
        val bpm = 60000.0 / medIbi
        // IBI-regularity confidence: a single strong peak in a noisy/chaotic
        // 5 s window must not report conf=0.99 when intervals scatter.
        var inliers = 0
        val tol = medIbi * 0.12
        for (dt in folded) {
            if (kotlin.math.abs(dt - medIbi) <= tol) inliers++
        }
        var regularity = inliers.toDouble() / folded.size.toDouble()
        if (folded.size < 3) regularity *= 0.5
        val peakConf = (1.0 / (1.0 + exp(-peakLogit.toDouble()))).coerceIn(0.0, 1.0)
        val conf = (peakConf * regularity * regularity).coerceIn(0.0, 1.0)
        if (resetGen.get() != gen) return
        lastSnap = AudioReactivePlugin.BtlSnapshot(
            bpm = bpm,
            conf = conf,
            lastBeatMs = beatTimes.last(),
            lastDownbeatMs = lastDownMs,
            runMs = runMs
        )
    }

    override fun snapshot(nowMs: Long): AudioReactivePlugin.BtlSnapshot? = lastSnap

    override fun reset() {
        resetGen.incrementAndGet()
        lpState = 0.0
        resamplePos = 0.0
        prevSample = 0f
        pcmHead = 0
        pcmFill = 0
        hopAccum = 0
        melRing.fill(0f)
        melHead = 0
        melCount = 0
        framesSinceRun = 0
        lastSnap = null
    }

    override fun release() {
        closed = true
        enabled = false
        executor.execute {
            try { ortSession?.close() } catch (_: Throwable) {}
            ortSession = null
        }
        executor.shutdown()
    }

    private fun fftRadix2(re: FloatArray, im: FloatArray) {
        val n = re.size
        var j = 0
        for (i in 1 until n) {
            var bit = n shr 1
            while (j and bit != 0) {
                j = j xor bit
                bit = bit shr 1
            }
            j = j xor bit
            if (i < j) {
                val tr = re[i]; re[i] = re[j]; re[j] = tr
                val ti = im[i]; im[i] = im[j]; im[j] = ti
            }
        }
        var len = 2
        while (len <= n) {
            val half = len shr 1
            val ang = -2.0 * PI / len
            val wLenRe = cos(ang).toFloat()
            val wLenIm = sin(ang).toFloat()
            var i = 0
            while (i < n) {
                var wRe = 1f
                var wIm = 0f
                for (k in 0 until half) {
                    val uRe = re[i + k]
                    val uIm = im[i + k]
                    val vRe = re[i + k + half] * wRe - im[i + k + half] * wIm
                    val vIm = re[i + k + half] * wIm + im[i + k + half] * wRe
                    re[i + k] = uRe + vRe
                    im[i + k] = uIm + vIm
                    re[i + k + half] = uRe - vRe
                    im[i + k + half] = uIm - vIm
                    val nextRe = wRe * wLenRe - wIm * wLenIm
                    wIm = wRe * wLenIm + wIm * wLenRe
                    wRe = nextRe
                }
                i += len
            }
            len = len shl 1
        }
    }
}

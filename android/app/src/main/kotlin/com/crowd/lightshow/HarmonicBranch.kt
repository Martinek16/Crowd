package com.crowd.lightshow

import kotlin.math.*

/**
 * Lightweight 8x decimation harmonic analysis branch (issue-145, Phase 2).
 *
 * - 4th-order Butterworth LPF (2 cascaded biquads @ 2600 Hz) -> 8x decimation
 *   (48 kHz -> 6000 Hz, 44.1 kHz -> 5512.5 Hz).
 * - 1024-pt real Hann FFT (5.86 Hz/bin @ 6 kHz, 170.7 ms window) at 10 Hz
 *   (600-sample hop).
 * - Causal HRPS: temporal median L_h = 11 frames (~1.1 s) vs frequency median
 *   L_p = 17 bins (~100 Hz), beta = 1.8.
 * - Gomez / Essentia HPCP (90-2800 Hz, 12-bin chroma, cos^2 weighting b=0.67
 *   semitones, 4 harmonics s=0.6).
 * - 6D Tonnetz centroid (Harte & Sandler, r1=1.0, r2=1.0, r3=0.5) -> Dual-EMA
 *   causal HCDF (tau_fast=200 ms, tau_slow=1000 ms).
 * - Chroma entropy H_chroma in [0, 1] (>0.88 locks harmonic trigger on speech/noise).
 *
 * Pure Kotlin (zero Android SDK imports) so `tools/jvm-harness` compiles and
 * runs the exact same harmonic branch in offline `make eval`.
 */
class HarmonicBranch(sampleRate: Int = 48000) {
    companion object {
        private const val DECIM = 8
        private const val FFT_N = 1024
        private const val HALF_N = FFT_N / 2 // 512
        private const val HOP_SAMPLES = 600 // 10 Hz @ 6000 Hz
        private const val HRPS_TIME_LEN = 11
        private const val HRPS_FREQ_HALF = 8 // 2*8 + 1 = 17 bins
        private const val HRPS_BETA = 1.8
        private const val HPCP_MIN_HZ = 90.0
        private const val HPCP_MAX_HZ = 2800.0
        private const val HPCP_B_SEMITONES = 0.67
        private const val HPCP_HARMONICS = 4
        private const val HPCP_HARM_DECAY = 0.6
        private const val LN12 = 2.4849066497880004
    }

    private var sr: Double = sampleRate.toDouble().coerceAtLeast(8000.0)
    private var decSr: Double = sr / DECIM

    // 2 cascaded 2nd-order Butterworth LPF biquads (cutoff 2600 Hz).
    private var b0a = 0.0; private var b1a = 0.0; private var b2a = 0.0
    private var a1a = 0.0; private var a2a = 0.0
    private var z1a = 0.0; private var z2a = 0.0

    private var b0b = 0.0; private var b1b = 0.0; private var b2b = 0.0
    private var a1b = 0.0; private var a2b = 0.0
    private var z1b = 0.0; private var z2b = 0.0

    private var decimPhase = 0

    // Circular buffer for 1024-pt decimated samples + hop counter.
    private val ring = DoubleArray(FFT_N)
    private var ringWrite = 0
    private var ringFilled = 0
    private var hopCount = 0

    // Precomputed Hann window + FFT scratch arrays.
    private val hann = DoubleArray(FFT_N) { i ->
        0.5 * (1.0 - cos(2.0 * PI * i / (FFT_N - 1)))
    }
    private val fftRe = DoubleArray(FFT_N)
    private val fftIm = DoubleArray(FFT_N)
    private val mag = DoubleArray(HALF_N)
    private val harmMag = DoubleArray(HALF_N)

    // Causal HRPS history: 11 frames x 512 bins.
    private val histMag = Array(HRPS_TIME_LEN) { DoubleArray(HALF_N) }
    private var histIdx = 0
    private var histFilled = 0
    private val tempTime = DoubleArray(HRPS_TIME_LEN)
    private val tempFreq = DoubleArray(HRPS_FREQ_HALF * 2 + 1)

    // 12-bin HPCP chroma & 6D Tonnetz dual-EMA state.
    private val chroma = DoubleArray(12)
    private val tonnetzFast = DoubleArray(6)
    private val tonnetzSlow = DoubleArray(6)
    private var tonnetzSeeded = false

    // Tonnetz projection matrix (6 x 12) for r1=1.0, r2=1.0, r3=0.5.
    private val phiMat = Array(6) { DoubleArray(12) }

    @Volatile
    var harmonicFlux: Double = 0.0
        private set

    @Volatile
    var chromaEntropy: Double = 1.0
        private set

    init {
        configureBiquads(sr)
        for (l in 0 until 12) {
            val a1 = l * (7.0 * PI / 6.0)
            val a2 = l * (3.0 * PI / 2.0)
            val a3 = l * (2.0 * PI / 3.0)
            phiMat[0][l] = 1.0 * sin(a1)
            phiMat[1][l] = 1.0 * cos(a1)
            phiMat[2][l] = 1.0 * sin(a2)
            phiMat[3][l] = 1.0 * cos(a2)
            phiMat[4][l] = 0.5 * sin(a3)
            phiMat[5][l] = 0.5 * cos(a3)
        }
    }

    fun reset(sampleRate: Int = sr.toInt()) {
        sr = sampleRate.toDouble().coerceAtLeast(8000.0)
        decSr = sr / DECIM
        configureBiquads(sr)
        z1a = 0.0; z2a = 0.0; z1b = 0.0; z2b = 0.0
        decimPhase = 0
        ring.fill(0.0)
        ringWrite = 0
        ringFilled = 0
        hopCount = 0
        for (row in histMag) row.fill(0.0)
        histIdx = 0
        histFilled = 0
        tonnetzFast.fill(0.0)
        tonnetzSlow.fill(0.0)
        tonnetzSeeded = false
        harmonicFlux = 0.0
        chromaEntropy = 1.0
    }

    private fun configureBiquads(sampleRateHz: Double) {
        val fc = min(2600.0, sampleRateHz * 0.42)
        val w0 = 2.0 * PI * fc / sampleRateHz
        val cosW = cos(w0)
        val sinW = sin(w0)
        // 4th-order Butterworth Q values: 0.5411961 and 1.3065630
        val q1 = 0.541196100146197
        val q2 = 1.3065629648763766

        val alpha1 = sinW / (2.0 * q1)
        val a01 = 1.0 + alpha1
        b0a = ((1.0 - cosW) * 0.5) / a01
        b1a = (1.0 - cosW) / a01
        b2a = ((1.0 - cosW) * 0.5) / a01
        a1a = (-2.0 * cosW) / a01
        a2a = (1.0 - alpha1) / a01

        val alpha2 = sinW / (2.0 * q2)
        val a02 = 1.0 + alpha2
        b0b = ((1.0 - cosW) * 0.5) / a02
        b1b = (1.0 - cosW) / a02
        b2b = ((1.0 - cosW) * 0.5) / a02
        a1b = (-2.0 * cosW) / a02
        a2b = (1.0 - alpha2) / a02
    }

    /** Push one PCM FloatArray block (zero allocations) from the capture hop. */
    fun pushFloatSamples(samples: FloatArray, count: Int = samples.size) {
        val n = min(count, samples.size)
        for (i in 0 until n) {
            val x = samples[i].toDouble()
            val y1 = b0a * x + z1a
            z1a = b1a * x - a1a * y1 + z2a
            z2a = b2a * x - a2a * y1
            val y2 = b0b * y1 + z1b
            z1b = b1b * y1 - a1b * y2 + z2b
            z2b = b2b * y1 - a2b * y2

            decimPhase++
            if (decimPhase >= DECIM) {
                decimPhase = 0
                ring[ringWrite] = y2
                ringWrite = (ringWrite + 1) % FFT_N
                if (ringFilled < FFT_N) ringFilled++
                hopCount++
                if (hopCount >= HOP_SAMPLES && ringFilled >= FFT_N) {
                    hopCount = 0
                    processHarmonicFrame()
                }
            }
        }
    }

    /** Push one PCM block (float/double in [-1, 1]) from the main capture hop. */
    fun pushSamples(samples: DoubleArray, count: Int = samples.size) {
        val n = min(count, samples.size)
        for (i in 0 until n) {
            val x = samples[i]
            // Biquad 1 (Direct Form II Transposed)
            val y1 = b0a * x + z1a
            z1a = b1a * x - a1a * y1 + z2a
            z2a = b2a * x - a2a * y1
            // Biquad 2
            val y2 = b0b * y1 + z1b
            z1b = b1b * y1 - a1b * y2 + z2b
            z2b = b2b * y1 - a2b * y2

            decimPhase++
            if (decimPhase >= DECIM) {
                decimPhase = 0
                ring[ringWrite] = y2
                ringWrite = (ringWrite + 1) % FFT_N
                if (ringFilled < FFT_N) ringFilled++
                hopCount++
                if (hopCount >= HOP_SAMPLES && ringFilled >= FFT_N) {
                    hopCount = 0
                    processHarmonicFrame()
                }
            }
        }
    }

    private fun processHarmonicFrame() {
        // 1. Copy ring in chronological order with Hann window.
        for (i in 0 until FFT_N) {
            val idx = (ringWrite + i) % FFT_N
            fftRe[i] = ring[idx] * hann[i]
            fftIm[i] = 0.0
        }
        fftInPlace(fftRe, fftIm)
        for (k in 0 until HALF_N) {
            mag[k] = hypot(fftRe[k], fftIm[k]) / FFT_N
        }

        // 2. Store into causal HRPS ring & compute harmonic mask M_h.
        System.arraycopy(mag, 0, histMag[histIdx], 0, HALF_N)
        histIdx = (histIdx + 1) % HRPS_TIME_LEN
        if (histFilled < HRPS_TIME_LEN) histFilled++

        val binHz = decSr / FFT_N
        val minBin = max(1, (HPCP_MIN_HZ / binHz).toInt())
        val maxBin = min(HALF_N - 2, (HPCP_MAX_HZ / binHz).toInt())

        for (k in minBin..maxBin) {
            // Temporal median (L_h = histFilled <= 11)
            for (t in 0 until histFilled) {
                tempTime[t] = histMag[t][k]
            }
            val yh = medianOf(tempTime, histFilled)

            // Frequency median (L_p = 17 bins)
            var fc = 0
            val lo = max(0, k - HRPS_FREQ_HALF)
            val hi = min(HALF_N - 1, k + HRPS_FREQ_HALF)
            for (j in lo..hi) {
                tempFreq[fc++] = mag[j]
            }
            val yp = medianOf(tempFreq, fc)

            val num = yh * yh
            val den = num + (HRPS_BETA * yp) * (HRPS_BETA * yp) + 1e-12
            harmMag[k] = mag[k] * (num / den)
        }

        // 3. Gomez / Essentia HPCP (12-bin chroma, 4 harmonics, cos^2 window).
        chroma.fill(0.0)
        for (k in minBin..maxBin) {
            val m = harmMag[k]
            if (m <= 1e-6) continue
            // Local spectral peak check
            if (m < harmMag[k - 1] || m < harmMag[k + 1]) continue
            val freq = k * binHz
            val weight = m * m
            var hDecay = 1.0
            for (h in 1..HPCP_HARMONICS) {
                val fFund = freq / h
                if (fFund < HPCP_MIN_HZ) break
                // MIDI semitone relative to C (A4 = 440 Hz -> MIDI 69, C = 0 mod 12)
                val semi = 12.0 * (ln(fFund / 440.0) / ln(2.0)) + 69.0
                val pc = ((semi % 12.0) + 12.0) % 12.0
                for (c in 0 until 12) {
                    var d = abs(pc - c)
                    if (d > 6.0) d = 12.0 - d
                    if (d < HPCP_B_SEMITONES) {
                        val w = cos(0.5 * PI * d / HPCP_B_SEMITONES)
                        chroma[c] += weight * hDecay * w * w
                    }
                }
                hDecay *= HPCP_HARM_DECAY
            }
        }

        // L1 normalize chroma + compute normalized Chroma Entropy H_chroma.
        var cSum = 0.0
        for (c in 0 until 12) cSum += chroma[c]
        if (cSum <= 1e-12) {
            chromaEntropy = 1.0
            harmonicFlux = 0.0
            return
        }
        var hEnt = 0.0
        for (c in 0 until 12) {
            val p = chroma[c] / cSum
            chroma[c] = p
            if (p > 1e-12) {
                hEnt -= p * ln(p + 1e-12)
            }
        }
        chromaEntropy = (hEnt / LN12).coerceIn(0.0, 1.0)

        // 4. 6D Tonnetz centroid & Dual-EMA causal HCDF (10 Hz -> dt = 0.1 s).
        // tau_fast = 200 ms -> alpha = 1 - exp(-0.1 / 0.2) = 0.3935
        // tau_slow = 1000 ms -> alpha = 1 - exp(-0.1 / 1.0) = 0.0952
        val aFast = 1.0 - exp(-0.1 / 0.2)
        val aSlow = 1.0 - exp(-0.1 / 1.0)
        var distSq = 0.0
        for (d in 0 until 6) {
            var z = 0.0
            val row = phiMat[d]
            for (l in 0 until 12) {
                z += row[l] * chroma[l]
            }
            if (!tonnetzSeeded) {
                tonnetzFast[d] = z
                tonnetzSlow[d] = z
            } else {
                tonnetzFast[d] += aFast * (z - tonnetzFast[d])
                tonnetzSlow[d] += aSlow * (z - tonnetzSlow[d])
            }
            val diff = tonnetzFast[d] - tonnetzSlow[d]
            distSq += diff * diff
        }
        tonnetzSeeded = true
        harmonicFlux = sqrt(distSq).coerceIn(0.0, 3.0)
    }

    private fun medianOf(arr: DoubleArray, len: Int): Double {
        if (len <= 0) return 0.0
        // Simple insertion sort on tiny array (len <= 17) — zero allocations.
        for (i in 1 until len) {
            val key = arr[i]
            var j = i - 1
            while (j >= 0 && arr[j] > key) {
                arr[j + 1] = arr[j]
                j--
            }
            arr[j + 1] = key
        }
        return arr[len / 2]
    }

    private fun fftInPlace(re: DoubleArray, im: DoubleArray) {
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
            val wLenRe = cos(ang)
            val wLenIm = sin(ang)
            var i = 0
            while (i < n) {
                var wRe = 1.0
                var wIm = 0.0
                for (k in 0 until half) {
                    val uRe = re[i + k]
                    val uIm = im[i + k]
                    val vRe = re[i + k + half] * wRe - im[i + k + half] * wIm
                    val vIm = re[i + k + half] * wIm + im[i + k + half] * wRe
                    re[i + k] = uRe + vRe
                    im[i + k] = uIm + vIm
                    re[i + k + half] = uRe - vRe
                    im[i + k + half] = uIm - vIm
                    val nextWRe = wRe * wLenRe - wIm * wLenIm
                    wIm = wRe * wLenIm + wIm * wLenRe
                    wRe = nextWRe
                }
                i += len
            }
            len = len shl 1
        }
    }
}

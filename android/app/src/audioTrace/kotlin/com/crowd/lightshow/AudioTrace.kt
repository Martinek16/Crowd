package com.crowd.lightshow

/**
 * Field-trace audio (2026-09-26): the microphone signal of a live session,
 * so a field session can be replayed through the NATIVE stage too
 * (tools/native_sim.dart), not only through Dart. The Dart feature trace
 * (lib/core/field_trace.dart) carries the native OUTPUTS; a native change
 * (nb_v2) cannot be measured on those.
 *
 * Armed by the same marker file `trace_on`. Mono, low-passed (21-tap
 * windowed sinc, 7 kHz) and decimated by 3 → 16 kHz at a 48 kHz capture,
 * signed 16-bit little-endian in `audio_<n>.pcm`; `audio_<n>.json` holds the
 * wall-clock time of the file's first sample (the same clock as the feature
 * `t` before capture-latency compensation), the rates and the latency then.
 * Rotated at [MAX_BYTES] (≈ 6.5 min), the newest [KEEP] kept (≈ 65 min, the
 * same span as the feature trace). Written on its own thread: the audio
 * thread only filters and hands over a byte array.
 *
 * DEBUG AND PROFILE BUILDS ONLY (owner, 2026-09-28): this file lives in
 * `src/audioTrace/`, which only the debug and profile source sets compile. A
 * release build compiles `src/audioTraceOff/AudioTrace.kt` instead — a stub
 * whose [open] returns null — so no release APK contains code that can write
 * microphone audio, whatever marker file is present. The feature trace
 * (`trace_<n>.jsonl`, lib/core/field_trace.dart) is not audio and stays in
 * release behind `trace_on`.
 */
internal class AudioTrace private constructor(
    private val dir: java.io.File,
    private val srcRate: Int,
    private var index: Int,
) {
    companion object {
        const val MAX_BYTES = 12L * 1024 * 1024
        const val KEEP = 10
        private const val DECIM = 3
        private const val TAPS = 21

        fun open(dir: java.io.File?, srcRate: Int): AudioTrace? {
            if (dir == null || !java.io.File(dir, "trace_on").isFile) return null
            var next = 0
            val re = Regex("^audio_(\\d+)\\.pcm$")
            dir.listFiles()?.forEach { f ->
                re.find(f.name)?.let { m ->
                    val i = m.groupValues[1].toInt()
                    if (i >= next) next = i + 1
                }
            }
            android.util.Log.w("Crowd/Audio", "AudioTrace ARMED — audio_$next.pcm")
            return AudioTrace(dir, srcRate, next)
        }
    }

    private val executor = java.util.concurrent.Executors.newSingleThreadExecutor()
    private var out: java.io.BufferedOutputStream? = null
    private var bytes = 0L
    private val taps = FloatArray(TAPS).also { h ->
        val fc = 7000f / srcRate
        val m = (TAPS - 1) / 2
        var sum = 0f
        for (k in 0 until TAPS) {
            val x = (k - m).toFloat()
            val sinc = if (x == 0f) 2f * fc
                else (kotlin.math.sin(2.0 * Math.PI * fc * x) / (Math.PI * x)).toFloat()
            val w = (0.54 - 0.46 * kotlin.math.cos(2.0 * Math.PI * k / (TAPS - 1))).toFloat()
            h[k] = sinc * w
            sum += h[k]
        }
        for (k in 0 until TAPS) h[k] /= sum
    }
    private val line = FloatArray(TAPS)
    private var linePos = 0
    private var phase = 0

    fun write(x: FloatArray, n: Int, nowMs: Long, latencyMs: Float) {
        val outBuf = ByteArray((n / DECIM + 1) * 2)
        var o = 0
        for (i in 0 until n) {
            line[linePos] = x[i]
            linePos = (linePos + 1) % TAPS
            if (++phase < DECIM) continue
            phase = 0
            var acc = 0f
            var j = linePos
            for (k in 0 until TAPS) {
                acc += taps[k] * line[j]
                j = (j + 1) % TAPS
            }
            val v = (acc.coerceIn(-1f, 1f) * 32767f).toInt()
            outBuf[o++] = (v and 0xFF).toByte()
            outBuf[o++] = ((v shr 8) and 0xFF).toByte()
        }
        if (o == 0) return
        val chunk = outBuf.copyOf(o)
        val startMs = nowMs - n * 1000L / srcRate
        try {
            executor.execute { append(chunk, startMs, latencyMs) }
        } catch (_: java.util.concurrent.RejectedExecutionException) {
        }
    }

    private fun append(chunk: ByteArray, startMs: Long, latencyMs: Float) {
        try {
            if (out == null || bytes >= MAX_BYTES) rotate(startMs, latencyMs)
            out?.write(chunk)
            bytes += chunk.size
        } catch (e: Exception) {
            android.util.Log.w("Crowd/Audio", "AudioTrace write failed: ${e.message}")
            out = null
        }
    }

    private fun rotate(startMs: Long, latencyMs: Float) {
        out?.flush()
        out?.close()
        java.io.File(dir, "audio_$index.json").writeText(
            "{\"t0_ms\":$startMs,\"rate\":${srcRate / DECIM}," +
                "\"src_rate\":$srcRate,\"latency_ms\":$latencyMs," +
                "\"format\":\"s16le mono\"}"
        )
        out = java.io.BufferedOutputStream(
            java.io.FileOutputStream(java.io.File(dir, "audio_$index.pcm")), 1 shl 16
        )
        bytes = 0
        java.io.File(dir, "audio_${index - KEEP}.pcm").delete()
        java.io.File(dir, "audio_${index - KEEP}.json").delete()
        index++
    }

    fun close() {
        try {
            executor.execute {
                try {
                    out?.flush()
                    out?.close()
                } catch (_: Exception) {
                }
                out = null
            }
        } catch (_: java.util.concurrent.RejectedExecutionException) {
        }
        executor.shutdown()
    }
}

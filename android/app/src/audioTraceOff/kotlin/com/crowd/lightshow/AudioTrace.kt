package com.crowd.lightshow

/**
 * Release stub of the field-trace audio recorder. The real one
 * (`src/audioTrace/`) writes the microphone signal to disk and is compiled
 * into debug and profile builds only (owner, 2026-09-28). Here [open] always
 * returns null, so a release APK holds no code path that records audio.
 */
internal class AudioTrace private constructor() {
    companion object {
        @Suppress("UNUSED_PARAMETER")
        fun open(dir: java.io.File?, srcRate: Int): AudioTrace? = null
    }

    @Suppress("UNUSED_PARAMETER")
    fun write(x: FloatArray, n: Int, nowMs: Long, latencyMs: Float) {}

    fun close() {}
}

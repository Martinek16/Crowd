package com.crowd.lightshow

import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Link 1 of the golden-trace chain (spec osnovni-efekt.md §14.1): the plugin
 * reads the WAV itself, so a trace can be reproduced instead of performed.
 *
 * **No resampling, no format conversion, no mixing beyond a stereo downmix.**
 * Every one of those is a processing difference, and §14.1 forbids a second
 * implementation of the pipeline precisely so the golden measures the shipped
 * DSP and not a copy of it. A file that does not match what the DSP expects is
 * REFUSED with a reason, never quietly converted:
 *
 *   * 16-bit PCM only (`audioFormat == 1`, `bitsPerSample == 16`)
 *   * 1 or 2 channels; stereo is averaged to mono, which is what a mono
 *     `AudioRecord` would have delivered anyway
 *   * any sample rate — the caller adopts it, rather than the file being bent
 *     to the caller's rate
 *
 * Deterministic and side-effect free apart from the file handle.
 */
class WavFileSource private constructor(
    private val raf: RandomAccessFile,
    val sampleRate: Int,
    private val channels: Int,
    private val dataStart: Long,
    private val dataBytes: Long,
) {
    companion object {
        /** Opens [path], or returns null with the reason in [error]. */
        fun open(path: String, error: StringBuilder): WavFileSource? {
            val f = File(path)
            if (!f.isFile) {
                error.append("not a file: $path")
                return null
            }
            val raf = RandomAccessFile(f, "r")
            try {
                val header = ByteArray(12)
                if (raf.read(header) != 12) {
                    error.append("truncated header")
                    raf.close()
                    return null
                }
                val hb = ByteBuffer.wrap(header).order(ByteOrder.LITTLE_ENDIAN)
                val riff = String(header, 0, 4, Charsets.US_ASCII)
                val wave = String(header, 8, 4, Charsets.US_ASCII)
                if (riff != "RIFF" || wave != "WAVE") {
                    error.append("not RIFF/WAVE ($riff/$wave)")
                    raf.close()
                    return null
                }
                hb.clear()

                var rate = 0
                var chans = 0
                var bits = 0
                var format = 0
                var dataStart = -1L
                var dataBytes = 0L

                // Walk the chunks. LIST/INFO and fact chunks are common and
                // harmless; anything unrecognised is skipped by its length.
                val chunk = ByteArray(8)
                while (raf.read(chunk) == 8) {
                    val id = String(chunk, 0, 4, Charsets.US_ASCII)
                    val size = ByteBuffer.wrap(chunk, 4, 4)
                        .order(ByteOrder.LITTLE_ENDIAN).int.toLong() and 0xFFFFFFFFL
                    when (id) {
                        "fmt " -> {
                            val fmt = ByteArray(size.toInt().coerceAtMost(64))
                            raf.read(fmt)
                            val fb = ByteBuffer.wrap(fmt).order(ByteOrder.LITTLE_ENDIAN)
                            format = fb.short.toInt() and 0xFFFF
                            chans = fb.short.toInt() and 0xFFFF
                            rate = fb.int
                            fb.int // byte rate
                            fb.short // block align
                            bits = fb.short.toInt() and 0xFFFF
                            if (size > fmt.size) raf.seek(raf.filePointer + (size - fmt.size))
                        }
                        "data" -> {
                            dataStart = raf.filePointer
                            dataBytes = size
                            raf.seek(raf.filePointer + size)
                        }
                        else -> raf.seek(raf.filePointer + size + (size and 1L))
                    }
                }

                if (format != 1 || bits != 16) {
                    error.append("need 16-bit PCM, got format=$format bits=$bits")
                    raf.close()
                    return null
                }
                if (chans !in 1..2) {
                    error.append("need 1 or 2 channels, got $chans")
                    raf.close()
                    return null
                }
                if (dataStart < 0 || dataBytes <= 0) {
                    error.append("no data chunk")
                    raf.close()
                    return null
                }
                raf.seek(dataStart)
                return WavFileSource(raf, rate, chans, dataStart, dataBytes)
            } catch (e: Exception) {
                error.append("exception: ${e.message}")
                try { raf.close() } catch (_: Exception) {}
                return null
            }
        }
    }

    private val bytesPerFrame = 2 * channels
    val totalFrames: Long = dataBytes / bytesPerFrame
    private var framesRead = 0L
    private var byteBuf = ByteArray(0)

    /**
     * Fills [out] with up to [frames] mono samples in [-1, 1], the same scaling
     * `processAudioLoop` applies to a 16-bit `AudioRecord` read
     * (`sample / 32767`). Returns the count, or -1 at end of file.
     */
    fun read(out: FloatArray, frames: Int): Int {
        val want = minOf(frames.toLong(), totalFrames - framesRead).toInt()
        if (want <= 0) return -1
        val need = want * bytesPerFrame
        if (byteBuf.size < need) byteBuf = ByteArray(need)
        var got = 0
        while (got < need) {
            val n = raf.read(byteBuf, got, need - got)
            if (n <= 0) break
            got += n
        }
        val gotFrames = got / bytesPerFrame
        if (gotFrames <= 0) return -1
        val bb = ByteBuffer.wrap(byteBuf, 0, got).order(ByteOrder.LITTLE_ENDIAN)
        if (channels == 1) {
            for (i in 0 until gotFrames) out[i] = bb.short / 32767.0f
        } else {
            for (i in 0 until gotFrames) {
                val l = bb.short / 32767.0f
                val r = bb.short / 32767.0f
                out[i] = (l + r) * 0.5f
            }
        }
        framesRead += gotFrames
        return gotFrames
    }

    fun close() {
        try { raf.close() } catch (_: Exception) {}
    }
}

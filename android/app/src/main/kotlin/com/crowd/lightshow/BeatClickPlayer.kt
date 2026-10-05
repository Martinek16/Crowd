package com.crowd.lightshow

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.os.Build
import android.util.Log
import java.util.concurrent.ConcurrentLinkedQueue
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * Sync-quality click (issue-23, spec M0, flag `sync_click_enabled`): a short
 * tone at a requested WALL-CLOCK instant, so a laptop recording of several
 * phones shows how far apart their beats really are.
 *
 * Output latency differs per phone (tens to hundreds of ms), so "play now"
 * would measure the audio stack, not the sync. Instead one AudioTrack streams
 * continuously and [AudioTrack.getTimestamp] maps a written frame to the
 * moment it leaves the output; each click is mixed into the frame that maps to
 * its target time. A click whose frame was already written is dropped and
 * counted as late. What remains uncorrected: DAC + speaker delay after the
 * reported timestamp (a few ms on most phones; vendor dependent).
 */
class BeatClickPlayer(private val toneHz: Int) {
    private val rate = 48000
    private val blockFrames = 240 // 5 ms
    private val pending = ConcurrentLinkedQueue<Long>() // target, System.nanoTime base
    @Volatile private var running = false
    private var thread: Thread? = null
    @Volatile var played = 0
        private set
    @Volatile var late = 0
        private set
    /** The track failed mid-run; no clicks after that point. */
    @Volatile var dead = false
        private set

    private val click: ShortArray = run {
        // 25 ms tone: 2 ms raised-cosine attack (a sharp, findable onset),
        // 10 ms raised-cosine release.
        val n = rate * 25 / 1000
        val attack = rate * 2 / 1000
        val release = rate * 10 / 1000
        ShortArray(n) { i ->
            val env = when {
                i < attack -> 0.5 * (1 - cos(PI * i / attack))
                i >= n - release -> 0.5 * (1 - cos(PI * (n - i) / release))
                else -> 1.0
            }
            (sin(2 * PI * toneHz * i / rate) * env * 0.7 * 32767).toInt().toShort()
        }
    }

    fun start(): Boolean {
        if (running) return true
        val track = try {
            val builder = AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setSampleRate(rate)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build()
                )
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setBufferSizeInBytes(
                    maxOf(
                        AudioTrack.getMinBufferSize(
                            rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT
                        ),
                        blockFrames * 2 * 4,
                    )
                )
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                builder.setPerformanceMode(AudioTrack.PERFORMANCE_MODE_LOW_LATENCY)
            }
            builder.build()
        } catch (e: Exception) {
            Log.w(TAG, "AudioTrack build failed: ${e.javaClass.simpleName} ${e.message}")
            return false
        }
        if (track.state != AudioTrack.STATE_INITIALIZED) {
            track.release()
            return false
        }
        running = true
        played = 0
        late = 0
        dead = false
        pending.clear()
        thread = Thread({ loop(track) }, "CrowdBeatClick").apply {
            isDaemon = true
            start()
        }
        Log.i(TAG, "click player started, tone=$toneHz Hz")
        return true
    }

    /** Queue a click at [atWallMs] (System.currentTimeMillis base). */
    fun clickAt(atWallMs: Long) {
        if (!running) return
        val aheadMs = atWallMs - System.currentTimeMillis()
        // Only near-future clicks: a far value would overflow the frame math
        // and sit in the active list forever.
        if (aheadMs !in -1000L..10_000L || pending.size >= MAX_QUEUED) return
        pending.add(System.nanoTime() + aheadMs * 1_000_000L)
    }

    fun stop() {
        running = false
        // Called on the main thread: do not wait on a stalled write. The loop
        // exits on its own and releases the track in its finally.
        thread?.join(50)
        thread = null
        Log.i(TAG, "click player stopped: played=$played late=$late")
    }

    private fun loop(track: AudioTrack) {
        val buf = ShortArray(blockFrames)
        val ts = AudioTimestamp()
        val fresh = AudioTimestamp()
        var tsValid = false
        var written = 0L
        // Active clicks: start frame (in written-frame numbering).
        val active = ArrayList<Long>()
        try {
            track.play()
            while (running) {
                // Every block: after an underrun or a route change an old
                // timestamp would place clicks off by the stall. A failed
                // read keeps the last good one.
                if (track.getTimestamp(fresh) && fresh.nanoTime > 0) {
                    ts.framePosition = fresh.framePosition
                    ts.nanoTime = fresh.nanoTime
                    tsValid = true
                }
                val end = written + blockFrames
                // Turn targets into start frames at the last moment — the
                // block before they play — so a stall (underrun, route
                // change) between queueing and playing does not shift them.
                val it = pending.iterator()
                while (it.hasNext()) {
                    val targetNs = it.next()
                    if (!tsValid) {
                        // No output clock yet: keep it while it can still be
                        // placed, else count it as late.
                        if (targetNs < System.nanoTime()) { it.remove(); late++ }
                        continue
                    }
                    // AudioTimestamp.nanoTime is System.nanoTime() base.
                    val frame = ts.framePosition +
                        (targetNs - ts.nanoTime) * rate / 1_000_000_000L
                    if (frame >= end + blockFrames) continue // not yet
                    it.remove()
                    if (frame < written || active.size >= MAX_QUEUED) late++ else active.add(frame)
                }
                buf.fill(0)
                val ai = active.iterator()
                while (ai.hasNext()) {
                    val start = ai.next()
                    if (start >= end) continue
                    var f = maxOf(start, written)
                    while (f < end && f - start < click.size) {
                        val s = buf[(f - written).toInt()] + click[(f - start).toInt()]
                        buf[(f - written).toInt()] = s.coerceIn(-32768, 32767).toShort()
                        f++
                    }
                    if (end - start >= click.size) {
                        ai.remove()
                        played++
                    }
                }
                val n = track.write(buf, 0, blockFrames) // blocking: paces the loop
                if (n < 0) {
                    Log.w(TAG, "AudioTrack write error $n")
                    dead = true
                    break
                }
                written += n
            }
        } catch (e: Exception) {
            Log.w(TAG, "click loop failed: ${e.javaClass.simpleName} ${e.message}")
            dead = true
        } finally {
            running = false
            try { track.stop() } catch (_: Exception) {}
            track.release()
        }
    }

    companion object {
        private const val TAG = "CrowdClick"
        private const val MAX_QUEUED = 64
    }
}

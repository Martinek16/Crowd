package com.crowd.lightshow

import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTimestamp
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

    // Band output, reused by computeBands (pre-allocated, see there).
    private val bandsScratch = FloatArray(6)

    // State
    private var isRunning = AtomicBoolean(false)
    private val isCalibrating = AtomicBoolean(false)
    private var recordingThread: Thread? = null
    private var audioRecord: AudioRecord? = null

    // DSP State
    private var env = 0f
    private var prevEnv = 0f
    private var onsetValue = 0f

    // Spectral flux — double-buffered (no per-frame heap allocation on audio thread)
    private val fluxMagBuf0 = FloatArray(fftSize / 2)
    private val fluxMagBuf1 = FloatArray(fftSize / 2)
    private var fluxMagCurrent = fluxMagBuf0
    private var fluxMagPrev = fluxMagBuf1
    private var fluxMagInitialized = false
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

    // OSF ring buffer: 180 slots, one per 10.667 ms hop = 1.92 s of history
    // (the old "4 seconds at 45 Hz" assumed the feature rate, not the hop).
    private val osfRing = FloatArray(180) { 0f }
    private var osfRingHead = 0
    private var osfRingCount = 0

    // ─── nb_v2: resonator bank v2 (2026-09-26, dark) ──────────────────────────
    // Field 2def916a: the 5-BPM bank sat on 85 = 2/3 of 128 (Animals) and 123
    // (One More Time) for 8 min, and pulled the Dart IOI there with it. 128 is
    // not a candidate (between 125 and 130), 85 is, and 85's single lag of 66
    // hops = 704 ms is 1.5 beats of 128 almost exactly. v2: candidates every
    // 2 BPM, the lag read between ring slots, a comb over 1, 2 and 3 periods,
    // 0.98 memory, the winner kept unless beaten by 25 %, and the kick band
    // mixed into the bank input (nb_v2_kick_mix, 0.7): the full-band OSF is
    // hi-hat dominated, and 16th hats make 3 sixteenths (4:3) the strongest
    // periodicity (x3_96_rolls). tools/native_sim.dart BANKCMP=1 on all golden
    // WAVs: on the true tempo 48 % -> 100 %, on 3:2 / 4:3 23 % -> 0 %; noise and
    // speech stay at 0 % confident.
    @Volatile private var nbV2 = false
    @Volatile private var nbV2KickMix = 0.7f
    // pll_kick_phase (2026-09-26, dark, needs nb_v2): the PLL — phase
    // correction, post-break snap and the onset beat trigger — hears the same
    // kick-mixed signal as the bank, and the adaptive beat threshold learns on
    // it. With the full-band OSF the PLL settled on the open hat / the "and"
    // (golden b1, b2, t2, x2: mean phase +0.41…+0.49 beat). native_sim, all
    // golden WAVs, full chain with fast_start: swaps on target (−145…−25 ms)
    // 40 % -> 68 %; phase-only (beats still on OSF) stayed at 44 %.
    @Volatile private var pllKickPhase = false
    private val nbCands = FloatArray(71) { 60f + 2f * it } // 60..200
    private val nbRes = FloatArray(71) { 0f }
    private val nbRing = FloatArray(400) { 0f } // 4.27 s: 3 periods at 60 BPM
    private var nbRingHead = 0
    private var nbRingCount = 0
    private var nbWinner = -1
    // Field 63f72239 (+85): the v2 output sat on 128.0 for 25 min. Its
    // confidence passes the 0.30 re-blend gate only in a four-on-the-floor
    // stretch (field median 0.10), and the memory re-lock snapped it back to
    // the first memorised tempo on every matching onset. v2 therefore also
    // follows a winner that has held (±2 BPM) for 2 s, and re-locks from
    // memory only after a real break. native_sim on the field audio: output
    // on tempo 46 % (frozen) -> 48 % and following; goldens unchanged 100 %.
    private var nbStableBpm = 0f
    private var nbStableHops = 0
    private var nbPrevKickE = 0f
    private var nbKickMax = 1e-6f
    // The bank's own winner this hop and its confidence (bankBpm / bankConf).
    private var bankBpm = 0f
    private var bankConf = 0f

    // PLL oscillator state
    private var pllPhase = 0f       // 0.0–1.0, 0 = on beat
    private var pllPeriodMs = 500f  // Initial: 120 BPM
    private var lastPllTimeMs = 0L
    private var lastBeatMs = 0L     // refractory: timestamp of last nativeIsBeat=true
    private var lastTempoUpdateMs = 0L  // for actual frame-interval measurement

    // BPM memory: last confident tempo, for fast re-lock after breakdown
    private var memorizedBpm = 0f
    private var memorizedOnsetCount = 0

    // Octave-fix: beat-strength alternation tracker.
    // A 2× tempo lock puts a weak off-beat (hi-hat) on every second "beat";
    // real fast tempo (170–190 DnB) has near-equal beat strengths. Score-based
    // half-period checks are invalid — autocorrelation at lag 2T is full-strength
    // for ANY periodic signal — so alternation is the only valid 2×-lock signature.
    private var beatParity = 0
    private var beatWindowMaxOsf = 0f
    private var evenBeatEma = 0f
    private var oddBeatEma = 0f
    private var altBeatCount = 0
    private var lastOctaveFixMs = 0L
    private var octaveHalvesCount = 0
    private var octaveChallengeFrames = 0
    private var lastAltBpm = 0f
    // Octave-fix config (native_octave_* keys via setConfig)
    private var octaveFixEnabled = true
    private var altRatioThresh = 0.55f
    private var altMinBpm = 130f
    private var altBeatsNeeded = 8
    private var octaveFixRefractoryMs = 10000L
    private var octaveStickyFrames = 135

    // Mel-weighted OSF — double-buffered (no per-frame heap allocation on audio thread)
    private val osfMagBuf0 = FloatArray(fftSize / 2)
    private val osfMagBuf1 = FloatArray(fftSize / 2)
    private var osfMagCurrent = osfMagBuf0
    private var osfMagPrev = osfMagBuf1
    private var osfMagInitialized = false
    private var osfRunningMax = 0.01f  // running max for normalization

    // Per-band running-max normalization (2026-07-10) — ON by default since
    // A/B verification (native_band_norm_enabled=0 is the remote kill switch).
    // bass_raw telemetry (v1.2.4/1.2.5 field sessions) showed the
    // band-1 FFT mean at p50≈50 / max≈108 against the hard 1.0 clamp: every
    // band pins at 1.0 whenever music plays, so downstream consumers see a
    // binary bass channel with no dynamics. With native_band_norm_enabled=1
    // each band is normalized by its own slow-decay running max (same
    // pattern/decay as osfRunningMax, frozen during silence to avoid the
    // normalization storm on beat return).
    private var bandNormEnabled = true
    private val bandRunningMax = FloatArray(6) { 0.01f }
    private var subBassRunningMax = 0.01f  // ring-buffer sub-bass has its own scale

    // Sub-bass FFT rate limiter — runs every 3rd buffer (~15 Hz) instead of 45 Hz.
    // Sub-bass (20–60 Hz) cannot change faster than ~15 Hz perceptually.
    private var subBassFrameCount = 0

    // Silence detection — gates onset/OSF during breakdowns.
    // Prevents: (1) osfRunningMax collapse → normalization storm on beat return,
    //           (2) noise-driven PLL corruption during quiet sections.
    private var isSilent = false
    private var silentFrameCount = 0
    private var wasInBreakdown = false  // set after ≥30 silent frames; cleared on re-lock

    // Last computed band energies — stored for telemetry (updated each feature frame)
    private val lastBands = FloatArray(6)
    // Pre-allocated DSP working arrays. Were locals of processAudioLoop until
    // the loop body moved into processFrame; same arrays, same lifetime, one
    // allocation per capture session.
    private val dspSamples = FloatArray(fftSize)
    private val dspBuffer = ShortArray(fftSize)
    private val fftReal = FloatArray(fftSize)
    private val fftImag = FloatArray(fftSize)
    private val magnitudes = FloatArray(fftSize / 2)

    // Output values set each feature frame
    private var nativeTempoBpm = 0f
    private var nativeTempoConf = 0f
    private var nativeBeatPhase = 0f
    // Beat latch + pending counter: if multiple beats fire between feature
    // frames (common at featureHz=60Hz + 180 BPM), the boolean alone would
    // lose all but the last. pendingBeatCount lets sendFeatureEvent report
    // the correct value and the counter is reset only after the frame is sent.
    private var nativeIsBeat = false
    private var pendingBeatCount = 0

    /// §15.33 — highest OSF / onset seen since the last feature frame was sent.
    /// Point-sampling a per-buffer quantity at the feature rate drops whatever
    /// fell in the buffers between.
    private var featureOsfPeak = 0f
    private var featureOnsetPeak = 0f
    private var nativeOsf = 0f

    // Winner-vs-bank-mean of the tempo resonators, published every feature frame.
    private var nativeSalience = 0f


    // ── Tempo staleness (native_stale_*, dark-launched 2026-07-27) ───────────
    // Limbo class (sessions 0c7c3266 / 11f52ea2 / 2b2e5d2f): raw conf hovers
    // ~0.13 — below the re-blend gate — so a wrong nativeTempoBpm is NEVER
    // revalidated yet keeps being reported with a steady confidence, and the
    // Dart arbiter has to guess staleness from conf/BPM movement. When
    // enabled: (a) the reported conf decays ~0.98/s while the winner is stale
    // (no re-blend/re-anchor for > staleAfterMs), (b) the staleness bit is
    // emitted in the feature map so the Dart arbiter can use ground truth.
    private var staleEnabled = false          // native_stale_enabled

    // pll_tempo_inject (2026-09-26, dark): pull the PLL period toward the tempo
    // Dart publishes (setPublishedTempo) instead of the bank winner /
    // memorisedBpm. Field nbpm/avg_bpm ≈ 1 in only 4–16 % of windows; offline
    // (native_sim) the PLL phase sd at true beats falls from 0.17–0.34 to
    // ≤ 0.045 beat. The phase itself still comes from the onsets.
    @Volatile private var pllTempoInject = false
    @Volatile private var publishedBpm = 0f
    @Volatile private var publishedAtNs = 0L
    private var reblendConfThresh = 0.30f     // native_reblend_conf
    private var lastReblendMs = 0L
    private var nativeTempoStale = false
    private val staleAfterMs = 8000L

    // Native-configurable DSP thresholds (pushed from DspParams.nativeConfigMap)
    // MUST match DspParams.nativeOsfBeatThresh default (Dart pushes it on every start anyway)
    // 0.70 -> 0.55 on 2026-07-31 to match what dsp_version_config has shipped
    // for months. Measured normalized OSF at detected beats is p50 0.59 /
    // p90 0.88, so 0.70 admits only ~25 % of beats against ~63 % at 0.55. The
    // compile-time default only shows up on a first launch with no network
    // (the LKG config cache covers every later one), and it should not be a
    // worse detector than every other session. setConfig still overrides it.
    private var osfBeatThresh = 0.55f
    private var bassVetoMin = 0.13f
    private var silenceRmsThresh = 0.006f
    private var refractoryPct = 0.60f
    private var refractoryMinMs = 280L
    private var tsCompEnabled = true
    // 2026-07-06 A/B: whitening/superflux default OFF — v1.2.3 telemetry showed
    // BPM thrash + swap-phase smear vs v1.2.2 with these on; Dart config mirrors 0.
    private var whiteningEnabled = false
    private var superfluxEnabled = false
    // 2026-07-07: adaptive OSF re-enabled in ISOLATION — the v1.2.3 smear was
    // root-caused to the Dart BPM source selector flap (now hysteresis-fixed),
    // not this threshold. Only LOWERS the fixed thresh; fixes max-volume AGC
    // beat collapse on quiet/compressed capture. Kill via native_adaptive_osf_enabled=0.
    private var adaptiveOsfEnabled = true
    private var adaptiveOsfK = 1.5f
    // 2026-07-06 A/B: 1.0 = guard OFF. Session fef1761c proved the guard wrong:
    // beatWindowMaxBass tracks SUSTAINED bass-band level, so a rolling bassline
    // fills both parities and blocks legit 2x->1x demotion — grid stuck at ~190
    // for a whole ~95 BPM session (double-rate swaps). Re-enable remotely via
    // native_alt_bass_ratio once the guard keys off bass FLUX, not level.
    private var altBassRatioThresh = 1.0f

    // ─── Mic capture path (far-field A/B, 2026-08-05) ────────────────────────
    // UNPROCESSED-first is deliberately raw but documented-low gain — 1.4.4
    // telemetry ran at −21..−35.5 dBFS avg RMS, which is why capture dies past
    // ~1 m. micSrcPref reorders the source fallback list (applied at the NEXT
    // startRecording — changing a live AudioRecord's source needs a re-init and
    // a mid-show restart is not worth the gap). micFieldDim drives the API 29+
    // "mic zoom" and IS applied live. 0 / defaults = byte-identical behavior.
    @Volatile private var micSrcPref = 0
    @Volatile private var micFieldDim = 0f
    @Volatile private var activeMicSource = "none"
    // Float (f32) capture path (dark, native_pcm_float): at −35 dBFS pcm16
    // leaves ~10 effective bits; devices whose HAL exposes a 24-bit path give
    // the FFT a real resolution win at distance. Falls back to pcm16 whenever
    // ENCODING_PCM_FLOAT refuses to initialize. Applied at next capture start;
    // active sessions are attributable via the "_f32" suffix on
    // audio_config.source.
    @Volatile private var pcmFloatPref = false
    private var captureIsFloat = false

    // ─── Capture-latency compensation (AudioTimestamp) ──────────────────────
    // System.currentTimeMillis() at send time includes the full capture path
    // (HAL buffering + resampler + our buffer queue), so the emitted `t` reads
    // 20–120 ms LATER than when the sound actually hit the mic. AudioTimestamp
    // maps a known frame position to a monotonic clock, letting us measure the
    // real capture latency and subtract it from the emitted timestamp only —
    // all internal timing keeps using the uncompensated `now`.
    private var framesReadTotal = 0L

    // ── Link 1 of the golden-trace chain (§14.1) ────────────────────────────
    //
    // The plugin reads a WAV instead of the microphone. Same DSP, same code
    // path, same event map — only the source of the samples differs, and the
    // clock becomes the sample counter instead of the wall.
    //
    // ARMED BY A FILE, NOT BY A FLAG, and deliberately: the trigger lives in
    // the app's own external files directory, which only adb and the app can
    // write, so a user device never has one. No Dart change, no UI, no build
    // variant, and nothing to leave switched on by accident.
    //
    //   adb push click.wav /sdcard/Android/data/com.crowd.lightshow/files/golden_in.wav
    //   (start the show as usual)
    //   adb pull /sdcard/Android/data/com.crowd.lightshow/files/golden_out.jsonl
    //
    // Every emitted frame also carries "src": "file" so a trace, or telemetry
    // from such a run, can never be mistaken for a microphone session.
    private var fileSource: WavFileSource? = null
    private var fileSink: java.io.BufferedWriter? = null

    /**
     * A file run happens ONCE per process.
     *
     * At end of file the loop stops the capture, and the Dart side's
     * native-stall recovery starts it again within seconds. Without this the
     * second start re-opens the same WAV and truncates the trace that the
     * first one just finished writing.
     */
    private var fileRunConsumed = false

    /**
     * How many file runs this process has completed. A second run happens only
     * when a `golden_twice` marker sits beside the WAV, and it writes
     * `golden_out2.jsonl`.
     *
     * This is the state-reset test the microphone could never be: same input,
     * same process, twice. Anything that survives `resetDspState` shows up as
     * a byte difference between the two traces.
     */
    private var fileRunCount = 0

    /** True while the samples come from a file rather than AudioRecord. */
    private val fileMode: Boolean get() = fileSource != null
    private var captureLatencyMs = 0f
    private var lastTsQueryMs = 0L
    private val audioTimestamp = AudioTimestamp()

    // ─── Per-bin adaptive whitening (PPK-style peak tracking) ────────────────
    // Each bin is normalized by its own slowly-decaying peak so a loud
    // sustained pad/bassline cannot mask kick transients in the OSF diff.
    private val whiteningPeaks = FloatArray(fftSize / 2)

    // ─── Adaptive OSF beat threshold ─────────────────────────────────────────
    // Hardware AGC at max speaker volume squashes OSF dynamics: normalized
    // peaks land at 0.5–0.65 and the fixed 0.72 threshold misses every beat.
    // Track a ~4 s distribution of gated OSF and set the direct-onset trigger
    // at p50 + k×(p90−p50), clamped so it can only LOWER the fixed threshold.
    private val adaptiveOsfRing = FloatArray(180)
    private var adaptiveOsfHead = 0
    private var adaptiveOsfCount = 0
    private var adaptiveOsfFrame = 0
    private val adaptiveOsfScratch = FloatArray(180)
    private var adaptiveOsfThresh = 0.70f
    // Lower clamp of the adaptive threshold. Only binds when the distribution
    // is compressed+low (distance/low SNR); lowering it = more distant swaps,
    // close-mic untouched. Pushed via native_adaptive_osf_floor.
    // 0.35 -> 0.28, same reason as osfBeatThresh above: the fleet value.
    private var adaptiveOsfFloor = 0.28f

    // ─── Bass-band alternation (octave-demotion guard) ───────────────────────
    // OSF alternation alone can falsely halve a true 140+ BPM tempo when the
    // snare is quiet. A genuine 2× lock alternates KICK (bass) energy; if both
    // beat parities carry real bass, the tempo is genuine and must NOT be
    // halved (mandate 2026-07-06: effect fires on EVERY beat, never every other).
    private var lastBassBand = 0f
    // Telemetry-only: unclamped bass band — the 0–1 clamp in computeBands
    // saturates at loud venues, making the logged bass channel constant 1.0.
    private var lastBassRaw = 0f
    private var beatWindowMaxBass = 0f
    private var evenBassEma = 0f
    private var oddBassEma = 0f

    // Telemetry
    private var totalDspTime = 0.0
    private var dspCount = 0
    // Same window, but timed from INSIDE processFrame, so the blocking
    // AudioRecord.read is not in the figure. avgDspMs keeps its old meaning
    // (and its history); this is the one that can be held against the
    // 10.667 ms hop budget.
    private var totalDspOnlyTime = 0.0
    private var dspOnlyCount = 0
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
            "setPublishedTempo" -> {
                // Dart's published tempo for pll_tempo_inject. Cheap: two
                // volatile writes, no restart, safe while capture runs.
                val bpm = (call.argument<Number>("bpm"))?.toFloat() ?: 0f
                publishedBpm = if (bpm in 40f..260f) bpm else 0f
                publishedAtNs = System.nanoTime()
                result.success(null)
            }
            "getMicSource" -> {
                // Which source actually initialized — logged to the session's
                // audio_config event so the far-field A/B is attributable.
                result.success(activeMicSource)
            }
            "getPlatformInfo" -> {
                result.success(getPlatformInfo())
            }
            "calibrateLatency" -> {
                if (isRunning.get()) {
                    result.error("BUSY", "Audio capture is running", null)
                    return
                }
                if (!isCalibrating.compareAndSet(false, true)) {
                    result.error("BUSY", "Calibration already running", null)
                    return
                }
                // Sweep parameters (§17.1 experiment). Absent = shipped
                // behaviour, bit for bit: the normal calibration passes no
                // arguments at all and lands on the same defaults as before.
                val calArgs = call.arguments as? Map<*, *>
                val calInject = (calArgs?.get("injectMs") as? Number)?.toInt() ?: 0
                val calBufBytes =
                    (calArgs?.get("bufferBytes") as? Number)?.toInt() ?: (8192 * 2)
                val calFloat = (calArgs?.get("pcmFloat") as? Number)?.toFloat()
                    ?.let { it >= 0.5f } ?: false
                Thread {
                    val res = try {
                        val blocker = calibrationBlocker()
                        if (blocker != null) {
                            mapOf<String, Any>("ok" to false, "error" to blocker)
                        } else {
                            // Media volume is raised for the run and restored
                            // afterwards: a phone at 2/15 hears nothing and the
                            // run fails for a reason the user cannot see.
                            val am = context
                                .getSystemService(Context.AUDIO_SERVICE) as AudioManager
                            val maxVol = am.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                            val savedVol = am.getStreamVolume(AudioManager.STREAM_MUSIC)
                            val raised = try {
                                am.setStreamVolume(AudioManager.STREAM_MUSIC, maxVol, 0)
                                am.getStreamVolume(AudioManager.STREAM_MUSIC) >=
                                    (maxVol * 4) / 5
                            } catch (_: SecurityException) {
                                // DND policy / fixed-volume device.
                                false
                            }
                            try {
                                if (!raised) {
                                    mapOf<String, Any>(
                                        "ok" to false, "error" to "volume_locked"
                                    )
                                } else {
                                    runLoopbackCalibration(
                                        injectMs = calInject,
                                        reqBufferBytes = calBufBytes,
                                        pcmFloat = calFloat
                                    )
                                }
                            } finally {
                                try {
                                    am.setStreamVolume(
                                        AudioManager.STREAM_MUSIC, savedVol, 0
                                    )
                                } catch (_: SecurityException) {}
                            }
                        }
                    } catch (e: Exception) {
                        mapOf<String, Any>("ok" to false, "error" to (e.message ?: "exception"))
                    } finally {
                        isCalibrating.set(false)
                    }
                    mainHandler.post { result.success(res) }
                }.apply {
                    priority = Thread.MAX_PRIORITY
                    start()
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun applyConfig(args: Map<String, Any>?) {
        if (args == null) return
        featureHz = args["featureHz"] as? Int ?: featureHz
        (args["native_osf_beat_thresh"] as? Number)?.let { osfBeatThresh  = it.toFloat() }
        (args["native_bass_veto_min"]   as? Number)?.let { bassVetoMin    = it.toFloat() }
        (args["native_silence_rms"]     as? Number)?.let { silenceRmsThresh = it.toFloat() }
        (args["native_refractory_pct"]  as? Number)?.let { refractoryPct  = it.toFloat() }
        (args["native_refractory_min_ms"] as? Number)?.let { refractoryMinMs = it.toLong() }
        (args["native_octave_fix_enabled"]   as? Number)?.let { octaveFixEnabled = it.toFloat() >= 0.5f }
        (args["pll_tempo_inject"]            as? Number)?.let { pllTempoInject = it.toFloat() >= 0.5f }
        (args["nb_v2"]                       as? Number)?.let { nbV2 = it.toFloat() >= 0.5f }
        (args["nb_v2_kick_mix"]              as? Number)?.let { nbV2KickMix = it.toFloat().coerceIn(0f, 1f) }
        (args["pll_kick_phase"]              as? Number)?.let { pllKickPhase = it.toFloat() >= 0.5f }
        (args["native_alt_ratio"]            as? Number)?.let { altRatioThresh   = it.toFloat() }
        (args["native_alt_min_bpm"]          as? Number)?.let { altMinBpm        = it.toFloat() }
        (args["native_alt_beats"]            as? Number)?.let { altBeatsNeeded   = it.toInt() }
        (args["native_octave_sticky_frames"] as? Number)?.let { octaveStickyFrames = it.toInt() }
        (args["native_ts_comp_enabled"]      as? Number)?.let { tsCompEnabled      = it.toFloat() >= 0.5f }
        (args["native_whitening_enabled"]    as? Number)?.let { whiteningEnabled   = it.toFloat() >= 0.5f }
        (args["native_superflux_enabled"]    as? Number)?.let { superfluxEnabled   = it.toFloat() >= 0.5f }
        (args["native_adaptive_osf_enabled"] as? Number)?.let { adaptiveOsfEnabled = it.toFloat() >= 0.5f }
        (args["native_adaptive_osf_k"]       as? Number)?.let { adaptiveOsfK       = it.toFloat() }
        (args["native_adaptive_osf_floor"]   as? Number)?.let { adaptiveOsfFloor   = it.toFloat() }
        (args["native_alt_bass_ratio"]       as? Number)?.let { altBassRatioThresh = it.toFloat() }
        (args["native_band_norm_enabled"]    as? Number)?.let { bandNormEnabled    = it.toFloat() >= 0.5f }
        (args["native_stale_enabled"]        as? Number)?.let { staleEnabled       = it.toFloat() >= 0.5f }
        (args["native_reblend_conf"]         as? Number)?.let { reblendConfThresh  = it.toFloat().coerceIn(0.05f, 0.60f) }
        (args["native_mic_src"]              as? Number)?.let { micSrcPref = it.toInt().coerceIn(0, 3) }
        (args["native_pcm_float"]            as? Number)?.let { pcmFloatPref = it.toFloat() >= 0.5f }
        (args["native_mic_field_dim"]        as? Number)?.let {
            micFieldDim = it.toFloat().coerceIn(-1f, 1f)
            applyMicFieldDimension()
        }
    }

    // Capture-source fallback order under the current micSrcPref. 0 keeps the
    // historical order exactly; every list still ends in plain MIC so a device
    // rejecting the preferred source degrades instead of failing to capture.
    private fun micSourceOrder(): IntArray = when (micSrcPref) {
        1 -> intArrayOf(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            MediaRecorder.AudioSource.CAMCORDER,
            MediaRecorder.AudioSource.MIC
        )
        2 -> intArrayOf(
            MediaRecorder.AudioSource.CAMCORDER,
            MediaRecorder.AudioSource.MIC
        )
        3 -> intArrayOf(
            MediaRecorder.AudioSource.MIC,
            MediaRecorder.AudioSource.CAMCORDER
        )
        else -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            intArrayOf(
                MediaRecorder.AudioSource.UNPROCESSED,
                MediaRecorder.AudioSource.CAMCORDER,
                MediaRecorder.AudioSource.MIC
            )
        } else {
            intArrayOf(
                MediaRecorder.AudioSource.CAMCORDER,
                MediaRecorder.AudioSource.MIC
            )
        }
    }

    private fun micSourceName(source: Int): String = when (source) {
        MediaRecorder.AudioSource.UNPROCESSED -> "unprocessed"
        MediaRecorder.AudioSource.VOICE_RECOGNITION -> "voice_recognition"
        MediaRecorder.AudioSource.CAMCORDER -> "camcorder"
        MediaRecorder.AudioSource.MIC -> "mic"
        else -> "unknown"
    }

    // Live "mic zoom" (API 29+). 0 = leave the OS default untouched. The call
    // is best-effort: unsupported devices return false / throw and we move on.
    private fun applyMicFieldDimension() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        if (micFieldDim == 0f) return
        val rec = audioRecord ?: return
        try {
            rec.setPreferredMicrophoneFieldDimension(micFieldDim)
        } catch (_: Exception) {
        }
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

    /**
     * §14.1 link 1. Returns true when a golden-trace WAV was found and the
     * capture thread was started against it; false means "no file, carry on
     * with the microphone" — the only thing this may ever do to a normal run.
     */
    private fun startFileCapture(): Boolean {
        val dir = context.getExternalFilesDir(null) ?: return false
        val twice = java.io.File(dir, "golden_twice").isFile
        val allowed = if (twice) 2 else 1
        if (fileRunCount >= allowed) return false
        if (fileRunConsumed && !twice) return false
        val wav = java.io.File(dir, "golden_in.wav")
        if (!wav.isFile) return false

        val why = StringBuilder()
        val src = WavFileSource.open(wav.absolutePath, why)
        if (src == null) {
            // Loud, not silent. A refused file is the one case where the
            // operator is standing right there wondering why nothing happened.
            android.util.Log.w("Crowd/Audio", "golden_in.wav refused: $why")
            return false
        }

        // The file's rate is adopted rather than the file resampled: a
        // resampler would be a second implementation of part of the pipeline,
        // which is exactly what §14.1 forbids.
        sampleRate = src.sampleRate
        captureIsFloat = false
        fileSource = src
        val outName = if (fileRunCount == 0) "golden_out.jsonl" else "golden_out2.jsonl"
        fileSink = try {
            java.io.BufferedWriter(
                java.io.FileWriter(java.io.File(dir, outName), false)
            )
        } catch (e: Exception) {
            android.util.Log.w("Crowd/Audio", "golden_out.jsonl: ${e.message}")
            null
        }
        android.util.Log.w(
            "Crowd/Audio",
            "GOLDEN FILE CAPTURE run ${fileRunCount + 1}/$allowed -> $outName: " +
                "${wav.name} ${src.sampleRate} Hz ${src.totalFrames} frames " +
                "— the microphone is NOT in use"
        )

        fileRunCount++
        fileRunConsumed = true
        isRunning.set(true)
        recordingThread = Thread { processAudioLoop() }
        recordingThread?.priority = Thread.MAX_PRIORITY
        recordingThread?.start()
        return true
    }

    private fun startRecording(): Boolean {
        if (isRunning.get()) return true

        if (startFileCapture()) return true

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
            // Float (f32) capture first when the flag asks for it; any failure
            // falls straight through to the proven pcm16 path below.
            captureIsFloat = false
            if (pcmFloatPref && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                val minBuffF = AudioRecord.getMinBufferSize(
                    sampleRate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_FLOAT
                )
                if (minBuffF > 0) {
                    for (source in micSourceOrder()) {
                        audioRecord = AudioRecord(
                            source,
                            sampleRate,
                            AudioFormat.CHANNEL_IN_MONO,
                            AudioFormat.ENCODING_PCM_FLOAT,
                            max(minBuffF, fftSize * 4)
                        )
                        if (audioRecord?.state == AudioRecord.STATE_INITIALIZED) {
                            captureIsFloat = true
                            activeMicSource = micSourceName(source) + "_f32"
                            break
                        }
                        audioRecord?.release()
                        audioRecord = null
                    }
                }
            }

            // Source order is remote-configurable (native_mic_src, far-field
            // A/B 2026-08-05); pref 0 keeps the historical priority:
            //   UNPROCESSED (API 24+) → raw signal, no AGC/NR
            //   CAMCORDER             → less processing than MIC, good fallback
            //   MIC                   → most processing, last resort
            if (audioRecord == null) {
                for (source in micSourceOrder()) {
                    audioRecord = AudioRecord(
                        source,
                        sampleRate,
                        AudioFormat.CHANNEL_IN_MONO,
                        AudioFormat.ENCODING_PCM_16BIT,
                        finalBuffSize
                    )
                    if (audioRecord?.state == AudioRecord.STATE_INITIALIZED) {
                        activeMicSource = micSourceName(source)
                        break
                    }
                    audioRecord?.release()
                    audioRecord = null
                }
            }

            if (audioRecord?.state != AudioRecord.STATE_INITIALIZED) return false
            applyMicFieldDimension()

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
        // The loop closes these on its own at end of file; this covers a stop
        // that arrives first.
        try {
            fileSink?.flush()
            fileSink?.close()
        } catch (_: Exception) {
        }
        fileSink = null
        fileSource?.close()
        fileSource = null

        try {
            recordingThread?.join(500)
        } catch (e: Exception) {
        }
        recordingThread = null

        stopForegroundService()
    }

    /**
     * Clears every piece of DSP state that must not survive a session.
     *
     * Split out of processAudioLoop so a non-microphone source can reuse it.
     * The list is unchanged from the inline version; adding to one place and
     * not the other is exactly the bug this split is meant to prevent.
     */
    private fun resetDspState(nowMs: Long) {
        // The feature-rate gate is `now - lastFeatureTime >= 1000 / featureHz`,
        // and it was the one piece of session state this function did not
        // clear. On the microphone path `now` is a monotonic wall clock so it
        // never showed; on a file run `now` restarts at 0, so a second run in
        // the same process compared 0 against the previous run's 120 000 and
        // emitted NOTHING. Measured: the first golden capture wrote a full
        // trace, the two restarts after it truncated the file to zero bytes.
        lastFeatureTime = nowMs
        // ── The rest of this block was audited on 2026-09-14, after the file
        //    path turned up `lastFeatureTime` above. The audit compared every
        //    `private var` in the plugin against what this function clears; the
        //    five below were session state that survived a reset.
        //
        //    The one that matters is `lastOctaveFixMs`: it is compared as
        //    `nowMs - lastOctaveFixMs > octaveFixRefractoryMs`, so on a second
        //    file run — where nowMs restarts at 0 — the difference goes
        //    NEGATIVE and the octave demotion is refractory for the entire run.
        //    Exactly the shape of the lastFeatureTime bug, found the same way.
        //    On the microphone it can never appear, because the wall clock only
        //    goes forward.
        lastOctaveFixMs = 0L
        //    Evidence counters for the octave/alternation machinery. Carrying
        //    them means a new session starts with the previous one's argument
        //    half-made.
        octaveChallengeFrames = 0
        lastAltBpm = 0f
        //    "Demotions since start" — and the Dart side reads it per session,
        //    so "start" has to mean this session.
        octaveHalvesCount = 0
        //    Beats latched for the next feature frame. Two of them used to leak
        //    into the first frame of the next session.
        pendingBeatCount = 0
        featureOsfPeak = 0f
        featureOnsetPeak = 0f
        //    Buffers. The scalars that INDEX them were reset and the arrays
        //    themselves were not, which is the same mistake one level down.
        //    Most are re-seeded before use by an `*Initialized` flag or a fill
        //    gate, so clearing them changes nothing on the microphone — but
        //    "changes nothing as far as I can see" is not the standard the
        //    two-run test holds this to.
        subBassRingBuf.fill(0f)
        fluxMagBuf0.fill(0f)
        fluxMagBuf1.fill(0f)
        osfMagBuf0.fill(0f)
        osfMagBuf1.fill(0f)
        lastBands.fill(0f)
        magnitudes.fill(0f)
        //    And the POINTERS into the double buffers. After an odd number of
        //    swaps they are crossed over; the arithmetic is symmetric so it does
        //    not change a result, but a golden that depends on which array is
        //    which is a golden nobody can reason about.
        fluxMagCurrent = fluxMagBuf0
        fluxMagPrev = fluxMagBuf1
        osfMagCurrent = osfMagBuf0
        osfMagPrev = osfMagBuf1
        env = 0f
        prevEnv = 0f
        dspCount = 0
        totalDspTime = 0.0
        dspOnlyCount = 0
        totalDspOnlyTime = 0.0
        audioDrops = 0
        lastTelemetryTime = nowMs
        fluxMagInitialized = false
        osfMagInitialized = false
        subBassRingPos = 0
        subBassRingFilled = false
        subBassFrameCount = 0
        lastSubBassValue = 0f
        isSilent = false
        silentFrameCount = 0
        wasInBreakdown = false
        // Reset tempo tracking state
        resonators.fill(0f)
        osfRing.fill(0f)
        osfRingHead = 0
        osfRingCount = 0
        nbRes.fill(0f)
        nbRing.fill(0f)
        nbRingHead = 0
        nbRingCount = 0
        nbWinner = -1
        nbStableBpm = 0f
        nbStableHops = 0
        nbPrevKickE = 0f
        nbKickMax = 1e-6f
        bankBpm = 0f
        bankConf = 0f
        pllPhase = 0f
        pllPeriodMs = 500f
        lastPllTimeMs = 0L
        lastBeatMs = 0L
        memorizedBpm = 0f
        memorizedOnsetCount = 0
        osfMagInitialized = false
        osfRunningMax = 0.01f
        bandRunningMax.fill(0.01f)
        subBassRunningMax = 0.01f
        nativeTempoBpm = 0f
        nativeTempoConf = 0f
        nativeBeatPhase = 0f
        nativeIsBeat = false
        nativeOsf = 0f
        lastReblendMs = 0L
        nativeTempoStale = false
        lastTempoUpdateMs = 0L
        framesReadTotal = 0L
        captureLatencyMs = 0f
        lastTsQueryMs = 0L
        whiteningPeaks.fill(0f)
        adaptiveOsfRing.fill(0f)
        adaptiveOsfHead = 0
        adaptiveOsfCount = 0
        adaptiveOsfFrame = 0
        adaptiveOsfThresh = osfBeatThresh
        lastBassBand = 0f
        resetAlternation()
    }

    /**
     * One frame of DSP, from the samples to the emitted events.
     *
     * **This is a pure move.** Every line came out of processAudioLoop
     * unchanged; only the indentation, and `now` which is now a parameter
     * instead of a `System.currentTimeMillis()` call. The microphone path
     * passes the wall clock, so its behaviour is identical by construction.
     *
     * `startDspNs` is passed rather than taken here so `avgDspMs` keeps
     * measuring what it measured before. NOTE: what it measured before is
     * not DSP time — the caller takes the timestamp BEFORE the blocking
     * AudioRecord.read, so the figure is dominated by the ~10.67 ms hop wait.
     * Left alone on purpose: this commit changes no behaviour.
     */
    private fun processFrame(samples: FloatArray, readSize: Int, nowMs: Long, startDspNs: Long) {
        val startFrameNs = System.nanoTime()
        // --- Fill sub-bass ring buffer ---
        for (i in 0 until readSize) {
            subBassRingBuf[subBassRingPos] = samples[i]
            subBassRingPos++
            if (subBassRingPos >= subBassSize) {
                subBassRingPos = 0
                subBassRingFilled = true
            }
        }

        // --- Sub-bass FFT (2048-point) for sub-bass band resolution ---
        // Runs every 3rd buffer (~15 Hz) — sub-bass (20–60 Hz) cannot change
        // faster than ~15 Hz perceptually. Saves ~33% of sub-bass FFT CPU cost.
        subBassFrameCount++
        if (subBassRingFilled && subBassFrameCount % 3 == 0) {
            lastSubBassValue = computeSubBassFromRingBuffer()
        }

        // --- Basic time-domain stats ---
        var rmsSum = 0.0
        var peakVal = 0f

        for (i in 0 until readSize) {
            val sample = samples[i]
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

        // Silence gate: below silenceRmsThresh = breakdown / between tracks
        isSilent = rms < silenceRmsThresh
        if (isSilent) {
            silentFrameCount++
            if (silentFrameCount > 30 && !wasInBreakdown) {
                wasInBreakdown = true  // ~0.7s of silence
                resetAlternation()     // stale parity data must not trigger a halve on re-entry
            }
        } else {
            silentFrameCount = 0
        }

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
        lastBassBand = bands[1]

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

        // Gate onset during silence — prevents mic noise from registering as
        // onsets and from collapsing osfRunningMax during breakdowns.
        val gatedOsf = if (isSilent) 0f else osf
        onsetValue = (envOnset * 0.4f + gatedOsf * 0.6f).coerceIn(0f, 1f)
        // §15.33 — PEAK-HOLD across the feature interval, do not point-sample.
        //
        // OSF is computed once per DSP buffer (93.75 Hz at 48 kHz / 512) and
        // reported once per FEATURE (46.9 Hz), i.e. every other buffer. A drum
        // transient lives in exactly one buffer, so whether it is reported at
        // all used to depend on which of the two it landed in.
        //
        // Measured on a click whose beat is exactly 47 hops — an ODD number, so
        // kicks land alternately on reported and unreported buffers: OSF read
        // 1.000, 0.000, 1.000, 0.000 on identical kicks, and the Dart detector
        // duly confirmed 49 % of them.
        //
        // The beat is already latched across the interval for exactly this
        // reason ("otherwise rapid beats would lose all but the last"). The
        // strength that justifies the beat was not. That was the inconsistency.
        if (gatedOsf > featureOsfPeak) featureOsfPeak = gatedOsf
        if (onsetValue > featureOnsetPeak) featureOnsetPeak = onsetValue

        // nb_v2: the bank also hears the kick band (40–250 Hz rise, running-max
        // normalised, frozen in silence like the OSF max).
        var bankIn = gatedOsf
        if (nbV2) {
            var kickE = 0f
            val loK = max(1, (40f / binHz).toInt())
            val hiK = min(halfN - 1, (250f / binHz).toInt())
            for (bin in loK..hiK) kickE += magnitudes[bin]
            val rise = max(0f, kickE - nbPrevKickE)
            nbPrevKickE = kickE
            if (!isSilent) nbKickMax = max(nbKickMax * 0.998f, max(rise, 1e-6f))
            val kick = if (isSilent) 0f else (rise / nbKickMax).coerceIn(0f, 1f)
            bankIn = (1f - nbV2KickMix) * gatedOsf + nbV2KickMix * kick
        }

        // Feed the adaptive-threshold distribution (music frames only) and
        // recompute every ~16 buffers (~0.17s) once ~1s of data exists.
        // pll_kick_phase: the threshold judges the kick-mixed signal the PLL
        // then hears, so it must learn on that signal's distribution.
        if (adaptiveOsfEnabled && !isSilent) {
            adaptiveOsfRing[adaptiveOsfHead] =
                if (nbV2 && pllKickPhase) bankIn else gatedOsf
            adaptiveOsfHead = (adaptiveOsfHead + 1) % adaptiveOsfRing.size
            if (adaptiveOsfCount < adaptiveOsfRing.size) adaptiveOsfCount++
            adaptiveOsfFrame++
            if (adaptiveOsfFrame >= 16 && adaptiveOsfCount >= 90) {
                adaptiveOsfFrame = 0
                recomputeAdaptiveOsfThresh()
            }
        }

        val dspTimeMs = (System.nanoTime() - startDspNs) / 1_000_000.0
        totalDspTime += dspTimeMs
        dspCount++

        // Feature throttle
        val now = nowMs

        // Update tempo tracking every buffer for fast BPM convergence.
        updateTempoTracking(gatedOsf, now, bankIn)

        // Bass dominance gate: a real beat (kick drum) must have meaningful bass
        // energy in 60–250 Hz. Hi-hats, cymbals, and ghost notes have near-zero
        // bass content — they may reach osf > threshold in treble but fail this check.
        // bands[1] = bass band (60–250 Hz). Threshold `bassVetoMin` ≈ moderate kick.
        if (nativeIsBeat && bands[1] < bassVetoMin) {
            nativeIsBeat = false
            if (pendingBeatCount > 0) pendingBeatCount--
        }

        if ((now - lastFeatureTime) >= (1000 / featureHz)) {
            bands.copyInto(lastBands)  // snapshot for telemetry diagnostics
            // Latch beat across the full interval — otherwise rapid beats
            // (180 BPM × 60 Hz features) would lose all but the last.
            val beatToSend = nativeIsBeat || pendingBeatCount > 0
            // Emitted timestamp only — internal timing stays on `now`.
            val tOut = if (tsCompEnabled) now - captureLatencyMs.toLong() else now
            sendFeatureEvent(
                tOut,
                env.coerceIn(0f, 1f),
                featureOnsetPeak,
                bands,
                rms.coerceIn(0f, 1f),
                peakVal.coerceIn(0f, 1f),
                spectralCentroid,
                spectralFlux,
                nativeTempoBpm,
                nativeTempoConf,
                nativeBeatPhase,
                beatToSend,
                featureOsfPeak,
                nativeSalience,
                lastBassRaw,
                if (staleEnabled) nativeTempoStale else null,
            )
            lastFeatureTime = now
            nativeIsBeat = false
            pendingBeatCount = 0
            featureOsfPeak = 0f
            featureOnsetPeak = 0f
        }

        // Telemetry
        if ((now - lastTelemetryTime) >= 1000) {
            sendTelemetryEvent(now)
            lastTelemetryTime = now
            dspCount = 0
            totalDspTime = 0.0
            dspOnlyCount = 0
            totalDspOnlyTime = 0.0
        }

        // Last statement of the method on purpose: this must cover the whole
        // frame, tempo tracking and the feature emit included.
        totalDspOnlyTime += (System.nanoTime() - startFrameNs) / 1_000_000.0
        dspOnlyCount++
    }

    private fun processAudioLoop() {
        val isFloat = captureIsFloat
        val file = fileSource
        // The file run's clock is the sample counter, so frame 0 is t = 0 and
        // the whole trace is reproducible. A wall clock would put a different
        // timestamp on every replay of the same audio, which is the one thing
        // a golden may not have.
        resetDspState(if (file != null) 0L else System.currentTimeMillis())
        // Field-trace audio: microphone runs only, armed by the same
        // trace_on marker as the Dart feature trace.
        val audioTrace = if (file == null) {
            AudioTrace.open(context.getExternalFilesDir(null), sampleRate)
        } else null

        while (isRunning.get()) {
            val startDsp = System.nanoTime()

            val readSize = if (file != null) {
                file.read(dspSamples, fftSize)
            } else if (isFloat && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                audioRecord?.read(dspSamples, 0, fftSize, AudioRecord.READ_BLOCKING) ?: -1
            } else {
                audioRecord?.read(dspBuffer, 0, fftSize) ?: -1
            }
            if (readSize < 0) {
                if (file != null) {
                    // End of file: the run is over, and it ends cleanly so the
                    // JSONL is flushed and complete.
                    android.util.Log.w(
                        "Crowd/Audio",
                        "GOLDEN FILE CAPTURE done: $framesReadTotal frames"
                    )
                    isRunning.set(false)
                    break
                }
                audioDrops++
                Thread.sleep(10)
                continue
            }
            if (readSize == 0) continue
            if (!isFloat && file == null) {
                for (i in 0 until readSize) dspSamples[i] = dspBuffer[i] / 32767.0f
            }

            framesReadTotal += readSize
            // Wall clock for the microphone, sample clock for the file. This is
            // the ONLY behavioural difference between the two sources, and it
            // is the reason the file path exists.
            val nowMs = if (file != null) {
                framesReadTotal * 1000L / sampleRate
            } else {
                System.currentTimeMillis()
            }
            if (file == null && tsCompEnabled &&
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                (System.currentTimeMillis() - lastTsQueryMs) >= 1000
            ) {
                lastTsQueryMs = System.currentTimeMillis()
                updateCaptureLatency()
            }

            audioTrace?.write(dspSamples, readSize, nowMs, captureLatencyMs)
            processFrame(dspSamples, readSize, nowMs, startDsp)
        }
        audioTrace?.close()
        if (file != null) {
            try {
                fileSink?.flush()
                fileSink?.close()
            } catch (_: Exception) {
            }
            fileSink = null
            file.close()
            fileSource = null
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
        // Two contiguous runs — [startIdx, end) then [0, startIdx) — instead of
        // one modulo per sample. Same order, same values, no integer division.
        val firstLen = subBassSize - startIdx
        for (i in 0 until firstLen) {
            subBassReal[i] = subBassRingBuf[startIdx + i] * subBassHannWindow[i]
            subBassImag[i] = 0f
        }
        for (i in 0 until startIdx) {
            val d = firstLen + i
            subBassReal[d] = subBassRingBuf[i] * subBassHannWindow[d]
            subBassImag[d] = 0f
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
        val raw = sum / (hiBin - loBin + 1) * 4.0f
        return if (bandNormEnabled) {
            if (!isSilent) {
                subBassRunningMax = max(subBassRunningMax * 0.998f, max(raw, 0.001f))
            }
            (raw / subBassRunningMax).coerceIn(0f, 1f)
        } else {
            raw.coerceIn(0f, 1f)
        }
    }

    /**
     * Compute 6-band energy from FFT magnitudes.
     * Band[0] (sub_bass) is overridden by the 2048-point ring buffer result after this call.
     */
    private fun computeBands(magnitudes: FloatArray, binHz: Float, halfN: Int): FloatArray {
        val numBands = 6
        // Reused across frames — no allocation on the audio thread. Zeroed here
        // because a band whose bin range is empty `continue`s and must stay 0,
        // which a fresh FloatArray used to give for free.
        val bands = bandsScratch
        bands.fill(0f)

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
            val raw = sum / (hiBin - loBin + 1) * 4.0f
            if (band == 1) lastBassRaw = raw
            bands[band] = if (bandNormEnabled) {
                if (!isSilent) {
                    bandRunningMax[band] = max(bandRunningMax[band] * 0.998f, max(raw, 0.001f))
                }
                (raw / bandRunningMax[band]).coerceIn(0f, 1f)
            } else {
                raw.coerceIn(0f, 1f)
            }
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
     * Uses double-buffer swap — zero heap allocation on the audio thread.
     */
    private fun computeSpectralFlux(magnitudes: FloatArray, halfN: Int): Float {
        // Copy new frame into the "current" slot (no new array allocation)
        magnitudes.copyInto(fluxMagCurrent, 0, 0, halfN)

        if (!fluxMagInitialized) {
            fluxMagInitialized = true
            val tmp = fluxMagPrev; fluxMagPrev = fluxMagCurrent; fluxMagCurrent = tmp
            return 0f
        }

        var flux = 0f
        for (i in 0 until halfN) {
            val diff = fluxMagCurrent[i] - fluxMagPrev[i]
            if (diff > 0) flux += diff
        }
        flux /= halfN

        // Swap: "current" becomes "prev" for next call
        val tmp = fluxMagPrev; fluxMagPrev = fluxMagCurrent; fluxMagCurrent = tmp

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
        salience: Float = 0f,
        bassRaw: Float = 0f,
        // Null while native_stale_enabled is off → key absent semantics on the
        // Dart side (arbiter falls back to its local freshness heuristic).
        tempoStale: Boolean? = null,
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
            "nativeSalience" to salience,
            "bassRaw" to bassRaw,
            "nativeTempoStale" to tempoStale,
            // The PLL's own tempo — never published before 2026-09-26; nbpm is
            // the bank winner, which the PLL follows only at conf > 0.3.
            "pllBpm" to (if (pllPeriodMs > 0f) 60000f / pllPeriodMs else 0f),
            // The bank's raw winner and confidence this hop (nb_v2 telemetry,
            // v1 or v2 whichever runs); nativeTempoBpm is the smoothed output.
            "bankBpm" to bankBpm,
            "bankConf" to bankConf,
        )
        val sink = fileSink
        if (sink != null) {
            // The SAME map, serialised. Not a second construction of it: a
            // golden written from a parallel map would drift from what the
            // event channel carries, and then the trace would measure the
            // writer instead of the DSP.
            try {
                sink.write(jsonOf(event + ("src" to "file")))
                sink.newLine()
            } catch (_: Exception) {
            }
            // And NOT to Dart. A file run is not paced by the audio hardware —
            // it goes as fast as the CPU allows, so a 2-minute WAV posts ~11000
            // frames to the main thread in seconds. That floods the platform
            // channel (ANR) and, worse, drives the live Dart pipeline with a
            // 200x-speed timeline whose state would then be nonsense. The JSONL
            // IS the output of a file run; the screen stays dark on purpose.
            return
        }
        mainHandler.post {
            eventSink?.success(event)
        }
    }

    /** Minimal JSON for the golden sink. Only the types this map contains. */
    private fun jsonOf(m: Map<String, Any?>): String {
        val sb = StringBuilder(256)
        sb.append('{')
        var first = true
        for ((k, v) in m) {
            if (!first) sb.append(',')
            first = false
            sb.append('"').append(k).append("\":")
            when (v) {
                null -> sb.append("null")
                is String -> sb.append('"').append(v).append('"')
                is Boolean -> sb.append(v)
                is Float -> sb.append(if (v.isFinite()) v.toString() else "0")
                is Double -> sb.append(if (v.isFinite()) v.toString() else "0")
                is Number -> sb.append(v)
                is List<*> -> {
                    sb.append('[')
                    for ((i, e) in v.withIndex()) {
                        if (i > 0) sb.append(',')
                        val f = (e as? Number)?.toFloat() ?: 0f
                        sb.append(if (f.isFinite()) f.toString() else "0")
                    }
                    sb.append(']')
                }
                else -> sb.append('"').append(v.toString()).append('"')
            }
        }
        sb.append('}')
        return sb.toString()
    }

    private fun sendTelemetryEvent(t: Long) {
        val avgDsp = if (dspCount > 0) totalDspTime / dspCount else 0.0
        val avgDspOnly = if (dspOnlyCount > 0) totalDspOnlyTime / dspOnlyCount else 0.0

        val event = mapOf(
            "type" to "telemetry",
            "t" to t,
            "sampleRate" to sampleRate,
            "bufferSize" to fftSize,
            "audioDrops" to audioDrops,
            "avgDspMs" to avgDsp,
            "dspOnlyMs" to avgDspOnly,       // processFrame only — no blocking read
            "route" to getAudioRoute(),
            "powerSaver" to isPowerSaveMode(),
            "thermal" to getThermalState(),
            // DSP diagnostic fields — for tuning beat detection thresholds from real data
            "dspBands" to lastBands.toList(),        // 6 band energies [sub,bass,loMid,mid,hiMid,treble]
            "dspOsf" to nativeOsf,                   // raw mel-weighted OSF (0–1)
            "dspTempoConf" to nativeTempoConf,        // BPM lock confidence (0–1)
            "dspOsfMax" to osfRunningMax,             // running OSF normalization max
            "dspIsSilent" to isSilent,               // silence gate active
            "dspBpm" to nativeTempoBpm,              // current BPM estimate
            "dspOctaveHalves" to octaveHalvesCount,  // 2×-lock demotions since start
            "dspCaptureLatencyMs" to captureLatencyMs, // measured mic→emit latency
            "dspAdaptiveOsfThresh" to adaptiveOsfThresh // current direct-onset threshold
        )
        mainHandler.post {
            eventSink?.success(event)
        }
    }

    /**
     * Mel-weighted OSF (Onset Strength Function).
     * Perceptual frequency weighting: bass/kick get 4× weight vs hi-hat.
     * This makes the onset detector ~3× more sensitive to kick drums.
     * Uses double-buffer swap — zero heap allocation on the audio thread.
     *
     * Bin resolution matters when reading the weights below: at 48 kHz with a
     * 512-pt FFT one bin is 93.75 Hz, so the 20–60 Hz sub-bass octave lies
     * BELOW bin 1 and is not represented here at all (it reaches Dart only via
     * the separate 2048-pt ring FFT injected into bands[0]). The OSF therefore
     * already rests on the kick FUNDAMENTAL, which is exactly the band small
     * speakers still reproduce — do not "retune" these weights for missing
     * sub-bass, there is no sub-bass term in this sum to retune.
     */
    private fun computeMelWeightedOsf(magnitudes: FloatArray, halfN: Int): Float {
        // Fill the "current" slot. With whitening enabled each bin is divided
        // by its own slowly-decaying peak (decay ~0.997/frame ≈ 3s half-life),
        // so a loud sustained pad/bassline cannot mask kick transients and the
        // OSF contrast survives hardware AGC volume squash.
        if (whiteningEnabled) {
            for (i in 0 until halfN) {
                val peak = max(magnitudes[i], whiteningPeaks[i] * 0.997f)
                    .coerceAtLeast(1e-4f)
                whiteningPeaks[i] = peak
                osfMagCurrent[i] = magnitudes[i] / peak
            }
        } else {
            magnitudes.copyInto(osfMagCurrent, 0, 0, halfN)
        }

        if (!osfMagInitialized) {
            osfMagInitialized = true
            val tmp = osfMagPrev; osfMagPrev = osfMagCurrent; osfMagCurrent = tmp
            return 0f
        }

        val binHz = sampleRate.toFloat() / fftSize
        var osf = 0f
        for (i in 1 until halfN) {
            val binFreq = i * binHz
            val melWeight = when {
                binFreq < 200f  -> 4.0f                          // bins 1-2 (94/188 Hz): kick fundamental
                binFreq < 1000f -> 2.0f                          // low-mid: snare
                binFreq < 4000f -> 1.0f                          // mid: reference
                else            -> 1f / sqrt(binFreq / 4000f)    // treble: pink noise decay
            }
            // SuperFlux: diff against the max-filtered previous frame (radius 2)
            // so vibrato/pitch slides that shift energy one bin over do not read
            // as onsets — only genuinely NEW energy contributes.
            val prevRef = if (superfluxEnabled) {
                var m = osfMagPrev[i]
                val lo = max(1, i - 2)
                val hi = min(halfN - 1, i + 2)
                for (k in lo..hi) if (osfMagPrev[k] > m) m = osfMagPrev[k]
                m
            } else {
                osfMagPrev[i]
            }
            val delta = osfMagCurrent[i] - prevRef
            if (delta > 0f) osf += delta * melWeight
        }
        osf /= halfN

        // Swap: "current" becomes "prev" for next call
        val tmp = osfMagPrev; osfMagPrev = osfMagCurrent; osfMagCurrent = tmp

        // Running max normalization — decays slowly: ×0.998 per frame.
        // FREEZE during silence: if allowed to decay during a breakdown, the running
        // max collapses, and when the beat returns every frame saturates at 1.0 —
        // causing a 2–3s storm of false onsets before normalization recovers.
        if (!isSilent) {
            osfRunningMax = max(osfRunningMax * 0.998f, max(osf, 0.001f))
        }
        return (osf / osfRunningMax).coerceIn(0f, 1f)
    }

    /**
     * Update resonant filter bank and PLL with the new OSF value.
     * Each resonator accumulates the autocorrelation of OSF at its BPM period.
     * Works during breakdowns: even weak periodic signals accumulate over the
     * 1.92 s OSF ring (180 hops × 10.667 ms).
     */
    /** Ring read [lag] hops back (fractional: linear between slots). */
    private fun nbDelayed(lag: Float): Float {
        if (nbRingCount <= lag + 1f) return 0f
        val n = nbRing.size
        val lo = lag.toInt()
        val f = lag - lo
        val a = nbRing[(nbRingHead - lo - 1 + 3 * n) % n]
        val b = nbRing[(nbRingHead - lo - 2 + 3 * n) % n]
        return a * (1f - f) + b * f
    }

    private fun updateTempoTracking(osf: Float, nowMs: Long, bankIn: Float = osf) {
        // Store OSF in ring buffer
        osfRing[osfRingHead] = osf
        osfRingHead = (osfRingHead + 1) % 180
        if (osfRingCount < 180) osfRingCount++

        // TIME IN THE DSP IS A SAMPLE COUNT, NOT A CLOCK READING (spec §15.32).
        //
        // This used to measure the call interval — `nowMs - lastTempoUpdateMs`
        // — to be safe against being called at feature rate instead of buffer
        // rate. It is called unconditionally once per buffer, so the defence
        // was never needed, and it cost 5.7 % of the reported tempo.
        //
        // The ring is indexed in REAL hops of `fftSize / sampleRate` = 10.667 ms
        // at 48 kHz, while `nowMs` is whole milliseconds: the difference reads
        // 11 in two calls out of three and 10 in the third. `periodFrames`
        // divides by that, so with frameMs = 11 the candidate whose delay lands
        // on a true 500 ms period is 115 BPM (47 hops = 501.3 ms), not 120
        // (45 hops = 480 ms). Measured on the golden click: reported tempo
        // 114.29 median, most common 115.0, at confidence 1.000 — while the
        // PLL's own beats came out at a 491 ms median, i.e. correct.
        //
        // The bank never missed the period. It misnamed it, because it divided
        // by a rounded clock difference instead of the hop it actually walks.
        val frameMs = fftSize * 1000f / sampleRate.toFloat()
        lastTempoUpdateMs = nowMs

        // Update each resonator: correlate current OSF with OSF from 1 period ago
        var bestScore = 0f
        var bestIdx = -1
        var scoreSum = 0f

        val v2 = nbV2
        val cands = if (v2) nbCands else tempoCandidates
        val res = if (v2) nbRes else resonators
        if (v2) {
            nbRing[nbRingHead] = bankIn
            nbRingHead = (nbRingHead + 1) % nbRing.size
            if (nbRingCount < nbRing.size) nbRingCount++
            for (i in nbCands.indices) {
                val lag = 60000f / nbCands[i] / frameMs
                val comb = nbDelayed(lag) + 0.7f * nbDelayed(2f * lag) +
                    0.5f * nbDelayed(3f * lag)
                nbRes[i] = nbRes[i] * 0.99f + bankIn * comb / 2.2f
                val prior = if (nbCands[i] in 80f..155f) 0.20f else 0f
                val score = nbRes[i] * (1f + prior)
                scoreSum += score
                if (score > bestScore) {
                    bestScore = score
                    bestIdx = i
                }
            }
            // The previous winner keeps the crown unless beaten by 25 %: with
            // 71 close candidates the raw argmax wanders (b3_124_house 115–125).
            if (nbWinner >= 0 && bestIdx >= 0 && bestIdx != nbWinner) {
                val prior = if (nbCands[nbWinner] in 80f..155f) 0.20f else 0f
                val keep = nbRes[nbWinner] * (1f + prior)
                if (bestScore < keep * 1.25f) {
                    bestIdx = nbWinner
                    bestScore = keep
                }
            }
            nbWinner = bestIdx
        }

        if (!v2) for (i in tempoCandidates.indices) {
            val bpm = tempoCandidates[i]
            val periodFrames = (60000f / bpm / frameMs).roundToInt().coerceIn(1, maxOf(osfRingCount - 1, 1))
            val delayedIdx = ((osfRingHead - periodFrames - 1 + 540) % 180)
            val delayedOsf = if (osfRingCount > periodFrames) osfRing[delayedIdx] else 0f

            // Exponential smoothing of OSF autocorrelation; 0.94 decay ≈ 8s half-life
            resonators[i] = resonators[i] * 0.94f + osf * delayedOsf

            // Groove prior: +20% for 80–155 BPM (dance music range); discourages 2× harmonic lock
            val prior = if (tempoCandidates[i] in 80f..155f) 0.20f else 0f
            val score = resonators[i] * (1f + prior)
            scoreSum += score
            if (score > bestScore) {
                bestScore = score
                bestIdx = i
            }
        }

        // Salience: the winner against the MEAN of the whole bank. `conf` above
        // cannot say this — it normalises against the ACTIVE resonators only, so
        // a bank in which every lag scores the same (pink noise: each one holds
        // the same uncentred E[osf]^2 DC) still reports a confident winner.
        // Measured offline on the golden WAVs (tools/native_sim.dart): pink
        // noise 1.11, speech 1.84, open-hat loop 2.69, house 4.13, plain kick
        // 10-21. Published only; the Dart side decides what to do with it.
        val meanScore = scoreSum / cands.size
        nativeSalience = if (meanScore > 0f) bestScore / meanScore else 0f

        // Confidence: peak vs active resonators only.
        // With 29 candidates, harmonics (½×, 3/2×) and noise activate ~20 of them, so
        // bestScore/totalScore ≈ 0.08–0.13 regardless of lock quality → conf always ~0.4.
        // Normalising against resonators above 15% of the best excludes noise resonators,
        // making conf ≈ 0.7–1.0 when truly locked and ≈ 0.3–0.5 during searching.
        val noiseFloor = bestScore * 0.15f
        var activeScore = 0f
        for (i in cands.indices) {
            val prior = if (cands[i] in 80f..155f) 0.20f else 0f
            val score = res[i] * (1f + prior)
            if (score >= noiseFloor) activeScore += score
        }
        // confRaw is unclamped so the inhibition gate can distinguish "truly dominant"
        // (confRaw > 1.5 → winner has >60% of active score) from "two equal competitors"
        // (confRaw ≈ 1.25 → would clamp to 1.0 but winner is NOT dominant).
        // Without this split, inhibition fires even during BPM transitions and suppresses
        // the rising challenger, causing the old BPM to "stick" longer than it should.
        // v2 has 71 candidates, so the winner's share of the active score is
        // ~2.4x smaller for the same peak; scale back to the shipped range.
        val confScale = 2.5f * cands.size / tempoCandidates.size
        val confRaw = if (activeScore > 0f && bestIdx >= 0) bestScore / activeScore * confScale else 0f
        val conf = confRaw.coerceIn(0f, 1f)

        // Competitive inhibition: when one BPM is truly dominant, drain all rivals
        // 4× faster than the normal 0.94 decay (~8s half-life → ~2s half-life).
        // Without this, after a DJ BPM shift the old tempo "ghost" persists for ~8s,
        // causing the output to switch back and forth between old and new BPM.
        // Gate: confRaw > 1.5 (winner > 60% of active) — not just conf > 0.55, because
        // with two equal competitors conf clamps to 1.0 despite neither being dominant.
        if (bestIdx >= 0 && confRaw > 1.5f) {
            for (i in res.indices) {
                if (i != bestIdx) res[i] *= 0.75f
            }
        }

        val detectedBpm = if (bestIdx >= 0) cands[bestIdx] else 0f
        bankBpm = detectedBpm
        bankConf = conf

        // Smooth tempo output
        nativeTempoConf = nativeTempoConf * 0.9f + conf * 0.1f
        var nbStable = false
        if (v2 && detectedBpm > 0f) {
            if (abs(detectedBpm - nbStableBpm) <= 2f) {
                nbStableHops++
            } else {
                nbStableBpm = detectedBpm
                nbStableHops = 0
            }
            nbStable = nbStableHops >= 188 // 2 s of hops
        }
        if ((conf > reblendConfThresh || nbStable) && detectedBpm > 0f) {
            // Octave stickiness: when confidently locked, a challenger at a clean
            // 2× or ½× ratio must persist octaveStickyFrames (~3s @45Hz) before the
            // blend accepts it — transient octave flaps otherwise drag the output
            // through nonsense intermediate BPMs. The alternation demotion below
            // bypasses this by setting nativeTempoBpm directly.
            val ratio = if (nativeTempoBpm > 0f) detectedBpm / nativeTempoBpm else 0f
            val octaveChallenge = octaveFixEnabled && nativeTempoConf > 0.55f &&
                (ratio in 1.7f..2.3f || ratio in 0.43f..0.58f)
            octaveChallengeFrames = if (octaveChallenge) octaveChallengeFrames + 1 else 0
            if (!octaveChallenge || octaveChallengeFrames >= octaveStickyFrames) {
                nativeTempoBpm = if (nativeTempoBpm == 0f) detectedBpm
                else nativeTempoBpm * 0.92f + detectedBpm * 0.08f
                lastReblendMs = nowMs  // winner revalidated against live OSF
                // Save to memory when confidence is reliable
                if (nativeTempoConf > 0.6f) memorizedBpm = nativeTempoBpm
            }
        } else if (nativeTempoConf < 0.45f && memorizedBpm > 0f &&
            (!v2 || wasInBreakdown)) {
            // Memory re-lock: check if current onset matches memorized BPM
            // Threshold raised 0.25→0.45: with accurate conf formula, nativeTempoConf
            // drops below 0.45 after ~5s of breakdown (was ~15s with old 0.25 gate).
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
                        lastReblendMs = nowMs  // memory re-lock = revalidation
                    }
                } else {
                    memorizedOnsetCount = 0
                }
            }
        }

        // Alternation stats are only meaningful at a stable tempo — a material BPM
        // shift (DJ transition, demotion) makes the accumulated parity data stale.
        if (abs(nativeTempoBpm - lastAltBpm) > 15f) {
            resetAlternation()
            lastAltBpm = nativeTempoBpm
        }

        // Octave demotion: when the alternation tracker shows every second "beat"
        // is weak (weak < altRatioThresh × strong), the lock is at 2× the true
        // tempo — demote to the half candidate and transfer resonator mass so
        // competitive inhibition consolidates the half instead of re-draining it.
        // Real 170–190 DnB has near-equal beat strengths (ratio 0.7–1.0) → never
        // triggers; after a halve the result is < altMinBpm → no cascade.
        if (octaveFixEnabled && nativeTempoBpm >= altMinBpm && nativeTempoConf > 0.5f &&
            altBeatCount >= altBeatsNeeded && nowMs - lastOctaveFixMs > octaveFixRefractoryMs &&
            bestIdx >= 0 && nativeTempoBpm / 2f >= 60f
        ) {
            val strong = max(evenBeatEma, oddBeatEma)
            val weak = min(evenBeatEma, oddBeatEma)
            // Bass guard: a genuine 2× lock alternates KICK energy. If BOTH beat
            // parities carry real bass, the "weak" beats are quiet snares over a
            // steady kick and the tempo is TRUE — halving it would make the
            // effect fire every other beat (violates the every-beat mandate).
            val bassStrong = max(evenBassEma, oddBassEma)
            val bassWeak = min(evenBassEma, oddBassEma)
            val bassAlternates =
                bassStrong < 0.03f || bassWeak < bassStrong * altBassRatioThresh
            if (strong > 0.05f && weak < strong * altRatioThresh && bassAlternates) {
                val halfBpm = nativeTempoBpm / 2f
                var halfIdx = -1
                var halfDist = Float.MAX_VALUE
                for (i in tempoCandidates.indices) {
                    val d = abs(tempoCandidates[i] - halfBpm)
                    if (d < halfDist) { halfDist = d; halfIdx = i }
                }
                if (halfIdx >= 0) {
                    resonators[halfIdx] = max(resonators[halfIdx], resonators[bestIdx] * 1.05f)
                    resonators[bestIdx] *= 0.35f
                    nativeTempoBpm = tempoCandidates[halfIdx]
                    memorizedBpm = nativeTempoBpm
                    pllPeriodMs = 60000f / nativeTempoBpm
                    lastOctaveFixMs = nowMs
                    lastReblendMs = nowMs  // demotion re-anchors the tempo
                    octaveHalvesCount++
                    resetAlternation()
                    lastAltBpm = nativeTempoBpm
                }
            }
        }

        // Tempo staleness (dark-launched): publish whether the resonator
        // winner has gone unrevalidated for > staleAfterMs, so the Dart
        // arbiter judges staleness on ground truth instead of inferring it
        // from conf/BPM movement.
        //
        // A confidence DECAY was tried here and removed 2026-07-28. It cannot
        // work in this loop: the EMA one block up re-injects `conf` at weight
        // 0.1 every call, ~100x faster than a 0.98/s decay, so the steady
        // state only drops ~0.7% — a no-op. Making it strong enough to matter
        // would push nativeTempoConf under the two gates this same file keys
        // on (0.45 for beat emission, 0.3 for the PLL tempo blend), killing
        // native beats on a tempo that is merely STALE rather than wrong.
        // The bit alone carries the information; the Dart side decides.
        nativeTempoStale = staleEnabled && nativeTempoBpm > 0f &&
            lastReblendMs > 0L && (nowMs - lastReblendMs) > staleAfterMs

        // Update PLL oscillator
        updatePLL(if (nbV2 && pllKickPhase) bankIn else osf, nowMs)
        nativeBeatPhase = pllPhase
    }

    private fun resetAlternation() {
        beatParity = 0
        beatWindowMaxOsf = 0f
        evenBeatEma = 0f
        oddBeatEma = 0f
        altBeatCount = 0
        beatWindowMaxBass = 0f
        evenBassEma = 0f
        oddBassEma = 0f
    }

    /**
     * Measure the real mic→emit latency via AudioTimestamp: map a known frame
     * position to the monotonic clock, extrapolate the capture time of the
     * newest sample we've read, and add half the FFT window (analysis center).
     * Called ~1×/s from the audio thread; result clamped to a sane 0–250 ms.
     */
    private fun updateCaptureLatency() {
        val rec = audioRecord ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                rec.getTimestamp(audioTimestamp, AudioTimestamp.TIMEBASE_MONOTONIC)
                == AudioRecord.SUCCESS
            ) {
                val framesSince = framesReadTotal - audioTimestamp.framePosition
                val captureNano = audioTimestamp.nanoTime +
                    framesSince * 1_000_000_000L / sampleRate
                val latency = (System.nanoTime() - captureNano) / 1_000_000f +
                    (fftSize / 2f) / sampleRate * 1000f
                captureLatencyMs = latency.coerceIn(0f, 250f)
            }
        } catch (_: Exception) {
            // Some HALs return garbage or throw — keep the last good value.
        }
    }

    /**
     * Adaptive direct-onset threshold: p50 + k×(p90−p50) of the recent gated
     * OSF distribution. Can only LOWER the fixed osfBeatThresh (floor 0.35) —
     * restores beat detection when hardware AGC squashes dynamics so that
     * normalized peaks never reach the fixed 0.72.
     */
    private fun recomputeAdaptiveOsfThresh() {
        val n = adaptiveOsfCount
        adaptiveOsfRing.copyInto(adaptiveOsfScratch, 0, 0, n)
        java.util.Arrays.sort(adaptiveOsfScratch, 0, n)
        val p50 = adaptiveOsfScratch[n / 2]
        val p90 = adaptiveOsfScratch[min(n * 9 / 10, n - 1)]
        adaptiveOsfThresh = (p50 + adaptiveOsfK * (p90 - p50))
            .coerceIn(minOf(adaptiveOsfFloor, osfBeatThresh), osfBeatThresh)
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

        // Blend PLL period toward detected tempo — or, with pll_tempo_inject,
        // toward Dart's published tempo while it is fresh (< 3 s old). Octaves
        // need no special case: the published value is taken as it is.
        val injected = pllTempoInject && publishedBpm > 0f &&
            (System.nanoTime() - publishedAtNs) < 3_000_000_000L
        val targetBpm = if (injected) publishedBpm
                        else if (nativeTempoConf > 0.3f && nativeTempoBpm > 0f) nativeTempoBpm
                        else if (memorizedBpm > 0f) memorizedBpm
                        else 0f
        if (targetBpm > 0f) {
            val targetPeriod = 60000f / targetBpm
            val blendSpeed = if (injected) 0.04f
                             else if (nativeTempoConf > 0.3f) 0.04f * nativeTempoConf else 0.002f
            pllPeriodMs = pllPeriodMs * (1f - blendSpeed) + targetPeriod * blendSpeed
        }

        // Advance phase
        if (pllPeriodMs > 0f) {
            pllPhase = (pllPhase + dt / pllPeriodMs) % 1.0f
        }

        // PLL correction on strong onsets — only nudge phase when onset is strong
        if (osf > 0.35f) {
            if (wasInBreakdown && osf > 0.55f && nativeTempoConf > 0.4f) {
                // Fast re-lock: after a breakdown (≥30 silent frames ≈ 0.7s), snap
                // the PLL phase to 0 on the first strong beat. Normal correction takes
                // 3–5 beats (~2s at 120 BPM); this re-locks in a single frame.
                pllPhase = 0f
                wasInBreakdown = false
                nativeIsBeat = true
                pendingBeatCount++
                lastBeatMs = nowMs
            } else {
                val phaseError = if (pllPhase < 0.5f) -pllPhase else (1.0f - pllPhase)
                val corrStrength = osf * 0.30f
                pllPhase = (pllPhase + phaseError * corrStrength).coerceIn(0f, 1f)
            }
        }

        // Shared refractory for both triggers: refractoryPct × beat period,
        // floored at refractoryMinMs. At 120 BPM & 60% → 300ms: blocks
        // snares/off-beats at 250ms while allowing the next real beat at
        // 500ms through. Without this, snares cause a quick B→A reversal
        // right after A→B.
        val refractory = (pllPeriodMs * refractoryPct).toLong().coerceAtLeast(refractoryMinMs)

        // Direct onset beat: strong onset (osfBeatThresh × running max).
        // Ghost notes and hi-hats typically peak at 0.4–0.65, kick drums
        // reach 0.75+ due to 4× mel-weighting below 200 Hz. The margin
        // eliminates ~80% of subdivision false-triggers.
        val directThresh = if (adaptiveOsfEnabled) adaptiveOsfThresh else osfBeatThresh
        if (osf > directThresh && (nowMs - lastBeatMs) > refractory) {
            nativeIsBeat = true
            pendingBeatCount++
            lastBeatMs = nowMs
        }

        // Phase crossing beat: secondary trigger when onset is weak/absent (breakdown).
        // Requires nativeTempoConf > 0.45: PLL must be converged before it fires.
        // Without this gate, an unconverged PLL adds false beats during tempo-uncertain
        // sections (intros, transitions) where its phase hasn't locked to the music yet.
        if (pllPhase < 0.10f && nativeTempoConf > 0.45f && (nowMs - lastBeatMs) > refractory) {
            nativeIsBeat = true
            pendingBeatCount++
            lastBeatMs = nowMs
        }

        // Octave-fix bookkeeping: accumulate the per-beat-window peak OSF and, when
        // a beat fired in this call (lastBeatMs == nowMs covers all 3 trigger sites),
        // EMA it into the alternating even/odd slot. A 2× lock shows a strong/weak
        // alternation between the slots; a true lock keeps them near-equal.
        beatWindowMaxOsf = max(beatWindowMaxOsf, osf)
        beatWindowMaxBass = max(beatWindowMaxBass, lastBassBand)
        if (lastBeatMs == nowMs) {
            val a = 0.25f
            if (beatParity == 0) {
                evenBeatEma = evenBeatEma * (1f - a) + beatWindowMaxOsf * a
                evenBassEma = evenBassEma * (1f - a) + beatWindowMaxBass * a
            } else {
                oddBeatEma = oddBeatEma * (1f - a) + beatWindowMaxOsf * a
                oddBassEma = oddBassEma * (1f - a) + beatWindowMaxBass * a
            }
            beatParity = beatParity xor 1
            altBeatCount++
            beatWindowMaxOsf = 0f
            beatWindowMaxBass = 0f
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

    // ─── Loopback latency self-calibration ──────────────────────────────────
    // Plays short tone bursts through the speaker and detects them in this
    // app's own mic capture. Both sides are anchored the same way: the earliest
    // (nanoTime − framePosition) offset any timestamp reports, which is the
    // monotonic instant frame 0 crossed the hardware. A late or stale answer
    // can only raise that offset, never lower it, so the minimum is the honest
    // one on both the AudioTrack (±1 ms per Android docs; same method as the
    // CTS loopback test) and the AudioRecord side — so
    //   latency_i = appReadTime(detected sample) − dacPresentationTime(click)
    // is the TRUE end-to-end input latency (speaker→mic acoustic travel ≈ 0
    // on the same device). Compared against the AudioRecord.getTimestamp HAL
    // estimate (the same one updateCaptureLatency trusts at runtime), the
    // difference is the UNREPORTED input latency this device hides from us.
    // Raw per-click samples are returned; all statistics live in Dart where
    // they are unit-testable.
    /**
     * [injectMs] shifts the AUDIO of every click by a known amount while
     * leaving `clickFrames` — the bookkeeping the measurement is computed
     * from — untouched. The measured median must then move by exactly
     * [injectMs], slope 1.0. This is the instrument's only self-check: it is
     * ground truth in software, and §10.1's camera clause is retired because
     * one phone with no camera cannot produce any other kind.
     *
     * It tests SCALE and LINEARITY, not absolute bias: a constant error in the
     * `AudioTrack.getTimestamp` anchor sits in the INTERCEPT and moves together
     * with the measured value, so no injection can separate it (§17.1).
     *
     * [reqBufferBytes] and [pcmFloat] exist because the calibration measured a
     * different path from the show: PCM_16BIT against the live path's preferred
     * PCM_FLOAT, and a >= 16 kB capture buffer against the live
     * `max(minBuff, fftSize * 2)`. Only the mic SOURCE ever matched. A request
     * large enough to leave the fast capture path changes the HAL's own period,
     * so the reading is expected to move in a STEP at that boundary, never in
     * proportion to the buffer — capacity adds room, not latency.
     *
     * Defaults reproduce the shipped behaviour exactly.
     */
    /**
     * Everything that makes a loopback run pointless BEFORE it costs 6 s of
     * clicks. Returns the error code to report, or null when the phone is in a
     * state where the measurement can succeed.
     *
     * Route first: over Bluetooth or a headset the clicks never reach the
     * built-in speaker, so the run measures the headset's own delay (or
     * nothing) and a plausible-looking number comes out of it. Music playing
     * is the other silent poisoner — its transients vote in the click-pairing
     * histogram.
     */
    private fun calibrationBlocker(): String? {
        val am = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        val route = getAudioRoute()
        if (route != "builtInSpeaker") return "route_$route"
        if (am.isMusicActive) return "music_playing"
        if (am.getStreamMaxVolume(AudioManager.STREAM_MUSIC) <= 0) {
            return "volume_locked"
        }
        return null
    }

    /** RMS of a captured span in dBFS; -120 for digital silence. */
    private fun rmsDbfs(buf: ShortArray, from: Int, to: Int): Double {
        if (to <= from) return -120.0
        var acc = 0.0
        for (i in from until to) {
            val v = buf[i] / 32768.0
            acc += v * v
        }
        val rms = sqrt(acc / (to - from))
        return if (rms <= 1e-6) -120.0 else 20.0 * log10(rms)
    }

    private fun runLoopbackCalibration(
        injectMs: Int = 0,
        reqBufferBytes: Int = 8192 * 2,
        pcmFloat: Boolean = false,
        maxNoiseDbfs: Double = -24.0
    ): Map<String, Any> {
        val rate = 48000
        val clickCount = 12
        val clickLen = rate * 5 / 1000          // 5 ms burst
        val preRollFrames = rate / 2            // 500 ms lead-in silence
        // Clamped so a typo cannot push a click out of the buffer: the pre-roll
        // is the whole budget for a negative shift.
        val injectFrames = (rate * injectMs / 1000)
            .coerceIn(-(preRollFrames - clickLen), rate)

        // Jittered spacing 380–528 ms so periodic room noise cannot land on
        // every expected window. The step must be coprime with the modulus or
        // the "jitter" is a short cycle: (i*55)%165 repeated 0,55,110 every
        // three clicks, which made the whole click train periodic at 1305 ms
        // and gave every mispairing four consistent votes to win with.
        val clickFrames = IntArray(clickCount)
        var pos = preRollFrames
        for (i in 0 until clickCount) {
            clickFrames[i] = pos
            pos += rate * (380 + (i * 37) % 149) / 1000
        }
        // 500 ms tail, plus room for a positive injection shift.
        val totalPlayFrames = pos + rate / 2 + max(0, injectFrames)

        // 3 kHz Hann-windowed burst: sharp enough for first-difference onset
        // detection, high enough to survive the phone speaker's HPF.
        val playBuf = ShortArray(totalPlayFrames)
        for (i in 0 until clickCount) {
            // The ONLY place the injection applies: the audio moves, the
            // clickFrames the measurement is computed from do not.
            val f0 = clickFrames[i] + injectFrames
            for (j in 0 until clickLen) {
                val env = 0.5 * (1.0 - cos(2.0 * PI * j / (clickLen - 1)))
                playBuf[f0 + j] =
                    (sin(2.0 * PI * 3000.0 * j / rate) * env * 0.85 * 32767.0)
                        .toInt().toShort()
            }
        }

        val track = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setSampleRate(rate)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setBufferSizeInBytes(totalPlayFrames * 2)
            .build()
        if (track.state == AudioTrack.STATE_UNINITIALIZED) {
            track.release()
            return mapOf("ok" to false, "error" to "track_init")
        }
        if (track.write(playBuf, 0, totalPlayFrames) != totalPlayFrames) {
            track.release()
            return mapOf("ok" to false, "error" to "track_write")
        }
        track.setVolume(1.0f)

        // The mic SOURCE has always matched the live pipeline (micSourceOrder
        // honours native_mic_src). The FORMAT and the BUFFER never did, which
        // is what [reqBufferBytes] and [pcmFloat] exist to sweep.
        // Guarded exactly like the live path's float arm (SDK_INT >= M): a
        // device that cannot do float capture measures the 16-bit path and SAYS
        // SO in the result, rather than failing a sweep run for a reason the
        // numbers would not show.
        val useFloat =
            pcmFloat && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
        val encoding = if (useFloat) {
            AudioFormat.ENCODING_PCM_FLOAT
        } else {
            AudioFormat.ENCODING_PCM_16BIT
        }
        val minBuff = AudioRecord.getMinBufferSize(
            rate, AudioFormat.CHANNEL_IN_MONO, encoding
        )
        if (minBuff <= 0) {
            track.release()
            return mapOf("ok" to false, "error" to "mic_rate")
        }
        val wantBytes = max(minBuff, reqBufferBytes)
        var rec: AudioRecord? = null
        for (source in micSourceOrder()) {
            try {
                rec = AudioRecord(
                    source, rate, AudioFormat.CHANNEL_IN_MONO,
                    encoding, wantBytes
                )
                if (rec.state == AudioRecord.STATE_INITIALIZED) break
                rec.release()
                rec = null
            } catch (_: Exception) {
                rec = null
            }
        }
        if (rec == null) {
            track.release()
            return mapOf("ok" to false, "error" to "mic_init")
        }

        // What the HAL actually GRANTED, not what was asked for. Without this
        // the sweep cannot tell four different requests from four runs of the
        // same path under four names, and the whole experiment would be
        // measuring against an unknown baseline.
        val grantedFrames = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            rec.bufferSizeInFrames
        } else {
            -1
        }

        val captureFrames = totalPlayFrames + rate            // +1 s margin
        val captureBuf = ShortArray(captureFrames)
        val chunkLen = rate / 50                              // 20 ms reads
        // Float capture converts into the SAME ShortArray the detector already
        // reads (§14.1: one envelope detector, not two). Scratch only, and only
        // allocated on the float arm.
        val floatScratch = if (useFloat) FloatArray(chunkLen) else null
        val recRef = rec

        /** One read, in whichever format this run asked for. Frames returned. */
        fun readChunk(offset: Int, len: Int): Int {
            val scratch = floatScratch ?: return recRef.read(captureBuf, offset, len)
            // The FloatArray overload is API 23+, which [useFloat] already
            // guarantees — floatScratch is null below M.
            val n = recRef.read(scratch, 0, len, AudioRecord.READ_BLOCKING)
            for (i in 0 until max(0, n)) {
                captureBuf[offset + i] =
                    (scratch[i] * 32767.0f).coerceIn(-32768.0f, 32767.0f)
                        .toInt().toShort()
            }
            return n
        }
        // Per-chunk (endFrame, nanoAtReadReturn) so any sample index can be
        // interpolated to the moment the app actually HELD that audio.
        // Growable — read() may return partial chunks, so the count is not
        // bounded by captureFrames / chunkLen.
        val chunkEndFrames = ArrayList<Long>(captureFrames / chunkLen + 16)
        val chunkEndNanos = ArrayList<Long>(captureFrames / chunkLen + 16)
        var framesCaptured = 0

        // Earliest honest (nanoTime − framePosition) offset, i.e. the monotonic
        // instant DAC frame 0 reached the speaker — the mirror of the mic
        // anchor computed below, and needed for the mirror-image reason. The
        // capture loop outlives the track by ~0.8 s, and once playback ends a
        // HAL keeps answering getTimestamp with a FROZEN framePosition and a
        // FRESH nanoTime; keeping the last valid timestamp therefore anchors on
        // a sample that claims frame N was presented up to 0.8 s after it
        // really was, and extrapolating back puts every click that much late.
        // Field evidence (SM-G780G, 12/12 clicks detected): all twelve onsets
        // landed exactly 617 ms BEFORE their click — a constant, i.e. staleness
        // in this anchor and not a property of the device. A stale sample has a
        // LARGER offset than an honest one, so the minimum discards it.
        var dacBaseNano = Long.MAX_VALUE
        // Room level measured during the mic warmup, reported on every run so a
        // "quiet enough" verdict is a number the user can see, not a claim.
        var noiseDbfs = -120.0
        val halSamples = ArrayList<Double>(16)
        val ts = AudioTimestamp()

        try {
            rec.startRecording()
            if (rec.recordingState != AudioRecord.RECORDSTATE_RECORDING) {
                return mapOf("ok" to false, "error" to "mic_start")
            }

            // ~200 ms mic warmup before playback starts (clicks only begin
            // 500 ms into the track, so every click lands in a settled mic).
            var warm = 0
            while (warm < rate / 5 && framesCaptured < captureFrames) {
                val n = readChunk(
                    framesCaptured,
                    min(chunkLen, captureFrames - framesCaptured)
                )
                if (n <= 0) break
                framesCaptured += n
                warm += n
                chunkEndFrames.add(framesCaptured.toLong())
                chunkEndNanos.add(System.nanoTime())
            }

            // Room-noise gate. The warmup frames are already captured, so this
            // costs nothing, and it refuses BEFORE the 6 s click train instead
            // of after: the detector needs a click peak >= 25x the envelope
            // median, which a loud room makes impossible.
            // ponytail: one absolute threshold, reported back so it can be
            // tuned from field values rather than guessed again.
            noiseDbfs = rmsDbfs(captureBuf, 0, framesCaptured)
            if (framesCaptured > 0 && noiseDbfs > maxNoiseDbfs) {
                return mapOf(
                    "ok" to false, "error" to "room_loud",
                    "noiseDbfs" to noiseDbfs
                )
            }

            track.play()

            val deadline = System.nanoTime() +
                ((totalPlayFrames.toLong() * 1_000_000_000L / rate) + 1_500_000_000L)
            while (framesCaptured < captureFrames && System.nanoTime() < deadline) {
                val n = readChunk(
                    framesCaptured,
                    min(chunkLen, captureFrames - framesCaptured)
                )
                if (n <= 0) break
                framesCaptured += n
                chunkEndFrames.add(framesCaptured.toLong())
                chunkEndNanos.add(System.nanoTime())
                if (track.getTimestamp(ts) && ts.framePosition > 0) {
                    val b = ts.nanoTime -
                        ts.framePosition * 1_000_000_000L / rate
                    if (b < dacBaseNano) dacBaseNano = b
                }
                // HAL's own opinion of the input latency. This must be the
                // SAME quantity updateCaptureLatency subtracts at runtime —
                // including its half-FFT-window analysis-centre term and its
                // clamp — or the persisted offset silently carries the
                // difference. Collected rather than overwritten: a single
                // sample is one scheduling wobble away from being wrong.
                if (chunkEndFrames.size % 25 == 0 &&
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                    rec.getTimestamp(ts, AudioTimestamp.TIMEBASE_MONOTONIC) ==
                    AudioRecord.SUCCESS
                ) {
                    val capturedNano = ts.nanoTime +
                        (framesCaptured - ts.framePosition) * 1_000_000_000L / rate
                    val l = (chunkEndNanos.last() - capturedNano) / 1e6 +
                        (fftSize / 2.0) / rate * 1000.0
                    halSamples.add(l.coerceIn(0.0, 250.0))
                }
            }
        } finally {
            try { rec.stop() } catch (_: Exception) {}
            rec.release()
            try { track.stop() } catch (_: Exception) {}
            track.release()
        }

        if (dacBaseNano == Long.MAX_VALUE) {
            return mapOf("ok" to false, "error" to "no_track_timestamp")
        }
        halSamples.sort()
        val halLatencyMs =
            if (halSamples.isEmpty()) -1.0 else halSamples[halSamples.size / 2]
        if (framesCaptured < totalPlayFrames / 2) {
            return mapOf("ok" to false, "error" to "capture_short")
        }

        // ── Offline click detection ─────────────────────────────────────────
        // First-difference high-pass kills hum/rumble; 2 ms energy envelope at
        // 1 ms hop; threshold vs the envelope median (clicks are ~1% of the
        // recording, so the median IS the noise floor).
        val hop = rate / 1000
        val win = 2 * hop
        val envCount = (framesCaptured - win) / hop
        if (envCount < 100) return mapOf("ok" to false, "error" to "capture_short")
        val envelope = DoubleArray(envCount)
        for (k in 0 until envCount) {
            var e = 0.0
            val s0 = k * hop
            for (i in s0 + 1 until s0 + win) {
                val d = (captureBuf[i] - captureBuf[i - 1]).toDouble()
                e += d * d
            }
            envelope[k] = e
        }
        val sorted = envelope.clone()
        sorted.sort()
        val floor = sorted[envCount / 2]
        val peak = sorted[envCount - 1]
        val thresh = max(floor * 25.0, peak * 0.05)
        if (peak < floor * 25.0 || peak <= 0.0) {
            // Nothing louder than the room — volume off or muted speaker.
            return mapOf(
                "ok" to false, "error" to "no_signal",
                "played" to clickCount, "detected" to 0
            )
        }

        val detectedFrames = ArrayList<Int>()
        var lastDet = -rate
        for (k in 0 until envCount) {
            if (envelope[k] > thresh && (k * hop - lastDet) > rate / 5) {
                detectedFrames.add(k * hop)
                lastDet = k * hop
            }
        }

        // Both trains are handed to Dart in one timebase (ms on the mic frame
        // clock). Pairing them is a consensus problem — a missed click or a
        // stray noise burst must not shift every later pair — and that belongs
        // in unit-tested Dart, not here.
        //
        // Timing every onset off the nanoTime of its own read() call cannot
        // work: when the scheduler delays the loop, several 20 ms chunks come
        // back at once and their timestamps bunch up, which reached the field
        // as +/-81 ms of spread on a path that is physically constant. The mic
        // frame counter has no such jitter, so all onsets share ONE clock,
        // anchored on the least-delayed read — a read can return late, never
        // early, so the minimum offset is the honest one.
        var micBaseNano = Long.MAX_VALUE
        for (c in chunkEndFrames.indices) {
            val b = chunkEndNanos[c] - chunkEndFrames[c] * 1_000_000_000L / rate
            if (b < micBaseNano) micBaseNano = b
        }

        val clickDacMs = ArrayList<Double>(clickCount)
        for (i in 0 until clickCount) {
            val dacNano = dacBaseNano +
                clickFrames[i].toLong() * 1_000_000_000L / rate
            clickDacMs.add((dacNano - micBaseNano) / 1e6)
        }
        val onsetMs = ArrayList<Double>(detectedFrames.size)
        for (s in detectedFrames) {
            onsetMs.add(s * 1000.0 / rate)
        }

        return mapOf(
            "ok" to true,
            "clickDacMs" to clickDacMs,
            "onsetMs" to onsetMs,
            "played" to clickCount,
            "detected" to detectedFrames.size,
            "halLatencyMs" to halLatencyMs,
            "rate" to rate,
            // Sweep bookkeeping. Every one of these is needed beside the
            // number: §14.-1a, a figure with no expected value beside it is
            // not a measurement. `grantedFrames` differing from `reqBytes` is
            // the one check that says whether the HAL honoured the request at
            // all, and `format` says whether the float arm really ran.
            "injectMs" to injectMs,
            "reqBytes" to wantBytes,
            "minBuffBytes" to minBuff,
            "grantedFrames" to grantedFrames,
            "format" to if (useFloat) "f32" else "pcm16",
            "noiseDbfs" to noiseDbfs
        )
    }
}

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
 */
private class AudioTrace private constructor(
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

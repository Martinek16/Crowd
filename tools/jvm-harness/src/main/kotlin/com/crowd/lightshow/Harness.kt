package com.crowd.lightshow

import java.io.BufferedWriter
import java.io.File
import java.io.FileWriter
import java.util.concurrent.atomic.AtomicBoolean

/**
 * WAV → feature JSONL through the unchanged AudioReactivePlugin, on the JVM.
 *
 *   jvm-harness --wav audio.wav --out trace.jsonl [--cfg native_cfg.json]
 *
 * This drives the plugin's own golden-file path (the one `golden_in.wav` arms
 * on the phone): the WAV's sample counter is the clock, frame 0 is t = 0, and
 * every feature event is written to the sink instead of the event channel. The
 * only thing replaced is how the run is started — the phone finds the file in
 * its external files dir; here the same private fields are set by reflection.
 *
 * `--cfg` is a flat JSON object of the native keys (what Dart's
 * `DspParams.nativeConfigMap()` sends, plus `featureHz`), applied through the
 * plugin's own private `applyConfig` before the first frame.
 */
fun main(args: Array<String>) {
    val opts = args.toList().chunked(2).associate { it[0] to it.getOrElse(1) { "" } }
    val wav = opts["--wav"] ?: usage()
    val out = opts["--out"] ?: usage()
    val cfg = opts["--cfg"]?.let { parseFlatJson(File(it).readText()) } ?: emptyMap()

    val plugin = AudioReactivePlugin()
    val cls = AudioReactivePlugin::class.java
    fun field(name: String) = cls.getDeclaredField(name).apply { isAccessible = true }

    // The runtime Context is the shim (android-shim.jar), which is concrete;
    // android.jar's abstract one is only what the code was compiled against.
    field("context").set(plugin, Class.forName("android.content.Context").getDeclaredConstructor().newInstance())

    cls.getDeclaredMethod("applyConfig", Map::class.java)
        .apply { isAccessible = true }
        .invoke(plugin, cfg)

    val why = StringBuilder()
    val src = WavFileSource.open(wav, why) ?: run {
        System.err.println("WAV refused: $why")
        kotlin.system.exitProcess(2)
    }
    field("sampleRate").set(plugin, src.sampleRate)
    field("captureIsFloat").set(plugin, false)
    field("fileSource").set(plugin, src)
    field("fileSink").set(plugin, BufferedWriter(FileWriter(File(out), false)))
    (field("isRunning").get(plugin) as AtomicBoolean).set(true)

    cls.getDeclaredMethod("processAudioLoop").apply { isAccessible = true }.invoke(plugin)
}

private fun usage(): Nothing {
    System.err.println("usage: jvm-harness --wav <in.wav> --out <trace.jsonl> [--cfg <native_cfg.json>]")
    kotlin.system.exitProcess(64)
}

/**
 * `{"k": 1.5, "b": true, "n": null, "featureHz": 60}` → map. Only what the
 * native config contains: numbers, booleans, null. Integral numbers become Int
 * so `args["featureHz"] as? Int` sees them as the Flutter codec would send.
 */
internal fun parseFlatJson(text: String): Map<String, Any> {
    val out = LinkedHashMap<String, Any>()
    Regex("\"([^\"]+)\"\\s*:\\s*([^,}\\s]+)").findAll(text).forEach { m ->
        val k = m.groupValues[1]
        val v = m.groupValues[2]
        when {
            v == "null" -> {}
            v == "true" -> out[k] = true
            v == "false" -> out[k] = false
            v.toIntOrNull() != null -> out[k] = v.toInt()
            else -> out[k] = v.toDouble()
        }
    }
    return out
}

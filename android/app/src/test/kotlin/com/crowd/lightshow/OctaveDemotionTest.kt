package com.crowd.lightshow

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File
import kotlin.math.abs
import kotlin.math.max

class OctaveDemotionTest {

    // The two banks as AudioReactivePlugin builds them.
    private val v1Cands = floatArrayOf(
        60f, 65f, 70f, 75f, 80f, 85f, 90f, 95f, 100f, 105f, 110f,
        115f, 120f, 125f, 130f, 135f, 140f, 145f, 150f, 155f, 160f,
        165f, 170f, 175f, 180f, 185f, 190f, 195f, 200f,
    )
    private val v2Cands = FloatArray(71) { 60f + 2f * it }

    /** The demotion as it was before 2026-09-28: always the v1 arrays. */
    private fun oldDemotion(v1Res: FloatArray, bestIdx: Int, halfBpm: Float): Int {
        var halfIdx = -1
        var halfDist = Float.MAX_VALUE
        for (i in v1Cands.indices) {
            val d = abs(v1Cands[i] - halfBpm)
            if (d < halfDist) { halfDist = d; halfIdx = i }
        }
        if (halfIdx >= 0) {
            v1Res[halfIdx] = max(v1Res[halfIdx], v1Res[bestIdx] * 1.05f)
            v1Res[bestIdx] *= 0.35f
        }
        return halfIdx
    }

    @Test
    fun `the old demotion crashes on an nb_v2 winner at or above 118 BPM`() {
        // Session 47579b2d (run 2): nb_v2 winner 154 BPM = nbCands[47], native
        // tempo 175.3 after a memory re-lock -> half 87.65.
        assertEquals(154f, v2Cands[47])
        try {
            oldDemotion(FloatArray(29), 47, 175.3f / 2f)
            fail("expected the crash of 2026-09-28")
        } catch (e: ArrayIndexOutOfBoundsException) {
            assertTrue(e.message!!.contains("47"))
        }
        // The first v2 index the v1 bank cannot hold: 118 BPM.
        assertEquals(118f, v2Cands[29])
    }

    @Test
    fun `the fixed demotion maps the winner onto the nb_v2 bank`() {
        val res = FloatArray(71) { 0.1f }
        res[47] = 2.0f // the 154 BPM winner
        val half = demoteToHalf(v2Cands, res, 47, 175.3f / 2f)
        // 87.65 BPM -> the nearest v2 candidate is 88 BPM, index 14.
        assertEquals(14, half)
        assertEquals(88f, v2Cands[half])
        assertEquals(2.1f, res[14], 1e-6f)
        assertEquals(0.7f, res[47], 1e-6f)
    }

    @Test
    fun `every nb_v2 winner demotes onto its own bank without throwing`() {
        for (best in v2Cands.indices) {
            val res = FloatArray(71) { 0.2f }
            val half = demoteToHalf(v2Cands, res, best, v2Cands[best] / 2f)
            assertTrue("index $best", half in v2Cands.indices)
            assertTrue(
                "index $best: ${v2Cands[half]} is not the half of ${v2Cands[best]}",
                v2Cands[best] / 2f < 60f || abs(v2Cands[half] - v2Cands[best] / 2f) <= 1f,
            )
        }
    }

    @Test
    fun `the v1 bank behaves exactly as before`() {
        for (best in v1Cands.indices) {
            for (half in listOf(55f, 62.5f, 64f, 77.5f, 90f, 101f)) {
                val a = FloatArray(29) { 0.05f * it + 0.1f }
                val b = a.copyOf()
                val oldIdx = oldDemotion(a, best, half)
                val newIdx = demoteToHalf(v1Cands, b, best, half)
                assertEquals(oldIdx, newIdx)
                assertArrayEquals(a, b, 0f)
            }
        }
    }

    @Test
    fun `a mismatched bank pair returns -1 instead of throwing`() {
        assertEquals(-1, demoteToHalf(v1Cands, FloatArray(29), 47, 77f))
        assertEquals(-1, demoteToHalf(v1Cands, FloatArray(71), 3, 77f))
        assertEquals(-1, demoteToHalf(v2Cands, FloatArray(71), 3, Float.NaN))
    }

    @Test
    fun `the plugin demotes on the bank that won, not on the v1 arrays`() {
        // The call site is inside the audio loop, which needs a device; the
        // wiring is checked on the source, as the Dart side does for its own.
        val src = File("src/main/kotlin/com/crowd/lightshow/AudioReactivePlugin.kt").readText()
        val start = src.indexOf("if (octaveFixEnabled && nativeTempoBpm >= altMinBpm")
        assertTrue(start > 0)
        val block = src.substring(start, src.indexOf("octaveHalvesCount++", start))
        assertTrue(block.contains("demoteToHalf(cands, res, bestIdx"))
        assertTrue(!block.contains("resonators[bestIdx]"))
        assertTrue(!block.contains("tempoCandidates[halfIdx]"))
    }
}

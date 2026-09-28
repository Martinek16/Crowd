package com.crowd.lightshow

import kotlin.math.abs
import kotlin.math.max

/**
 * Octave demotion on ONE resonator bank: move the lock from the winner
 * ([bestIdx]) to the candidate nearest [halfBpm], and transfer the winner's
 * mass so competitive inhibition consolidates the half instead of draining it.
 * Returns the index of the half candidate in [cands], or -1 when nothing moved.
 *
 * [cands] and [res] must be the SAME bank: the v1 bank (29 candidates,
 * `tempoCandidates` / `resonators`) or the nb_v2 bank (71 candidates, 60..200
 * BPM in 2 BPM steps, `nbCands` / `nbRes`). Until 2026-09-28 the demotion
 * always used the v1 arrays with an index from whichever bank had won: with
 * nb_v2 on, a winner at or above 118 BPM (index >= 29) threw
 * ArrayIndexOutOfBounds on the audio thread and killed the app (sessions
 * 9034868e at 11:42 and 47579b2d at 23:33, 2026-09-28, index 37 and 47), and a
 * winner under it moved mass in the unused v1 bank. A mismatched pair returns
 * -1 instead of throwing.
 */
internal fun demoteToHalf(cands: FloatArray, res: FloatArray, bestIdx: Int, halfBpm: Float): Int {
    if (cands.size != res.size || bestIdx !in res.indices || !halfBpm.isFinite()) return -1
    var halfIdx = -1
    var halfDist = Float.MAX_VALUE
    for (i in cands.indices) {
        val d = abs(cands[i] - halfBpm)
        if (d < halfDist) {
            halfDist = d
            halfIdx = i
        }
    }
    // halfIdx == bestIdx is kept as it always was (the winner is drained and
    // the lock stays) so the v1 bank behaves bit for bit as before.
    if (halfIdx < 0) return -1
    res[halfIdx] = max(res[halfIdx], res[bestIdx] * 1.05f)
    res[bestIdx] *= 0.35f
    return halfIdx
}

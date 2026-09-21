package com.crowd.lightshow

/**
 * One camera as the torch picker sees it. Deliberately free of
 * android.hardware types so the choice below is a pure function that can be
 * unit-tested without a device (CLAUDE.md rule 8, applied to the platform layer).
 */
data class TorchCamera(
    val id: String,
    val hasFlash: Boolean,
    val isBack: Boolean,
)

/**
 * Pick the camera the torch should drive, or null when this device has none.
 *
 * THE DEFECT this replaces: `cameraIdList.firstOrNull()`. The order of
 * `cameraIdList` is not a contract — index 0 is the FRONT camera on some
 * devices, and on others it is a logical/back camera with no flash unit at all.
 * `setTorchMode` on such an id throws IllegalArgumentException, which was
 * caught and returned as a bare `false`, so Flash silently did nothing for a
 * whole session with no message anywhere.
 *
 * Back camera with a flash first (that is the bright one, and the one pointing
 * away from the face); then any camera with a flash, so a device that reports
 * an unusual LENS_FACING still lights up. A camera without a flash is never a
 * candidate — choosing one is what the crash was.
 */
fun pickTorchCameraId(cameras: List<TorchCamera>): String? =
    cameras.firstOrNull { it.hasFlash && it.isBack }?.id
        ?: cameras.firstOrNull { it.hasFlash }?.id

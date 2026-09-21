package com.crowd.lightshow

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TorchCameraPickerTest {

    @Test
    fun `skips a front camera listed first`() {
        // The shipped bug: cameraIdList.firstOrNull() took "0" here, and "0"
        // is the selfie camera on plenty of devices.
        val cameras = listOf(
            TorchCamera(id = "0", hasFlash = false, isBack = false),
            TorchCamera(id = "1", hasFlash = true, isBack = true),
        )
        assertEquals("1", pickTorchCameraId(cameras))
    }

    @Test
    fun `skips a back camera that has no flash unit`() {
        // A logical back camera without its own flash: setTorchMode would throw.
        val cameras = listOf(
            TorchCamera(id = "0", hasFlash = false, isBack = true),
            TorchCamera(id = "2", hasFlash = true, isBack = true),
        )
        assertEquals("2", pickTorchCameraId(cameras))
    }

    @Test
    fun `takes the first back camera when several have a flash`() {
        val cameras = listOf(
            TorchCamera(id = "0", hasFlash = true, isBack = true),
            TorchCamera(id = "3", hasFlash = true, isBack = true),
        )
        assertEquals("0", pickTorchCameraId(cameras))
    }

    @Test
    fun `falls back to any flash camera when none reports as back-facing`() {
        // External / unknown LENS_FACING must still light up rather than fail.
        val cameras = listOf(
            TorchCamera(id = "0", hasFlash = false, isBack = false),
            TorchCamera(id = "9", hasFlash = true, isBack = false),
        )
        assertEquals("9", pickTorchCameraId(cameras))
    }

    @Test
    fun `prefers a back flash over a front flash`() {
        val cameras = listOf(
            TorchCamera(id = "1", hasFlash = true, isBack = false),
            TorchCamera(id = "0", hasFlash = true, isBack = true),
        )
        assertEquals("0", pickTorchCameraId(cameras))
    }

    @Test
    fun `returns null when no camera has a flash`() {
        val cameras = listOf(
            TorchCamera(id = "0", hasFlash = false, isBack = true),
            TorchCamera(id = "1", hasFlash = false, isBack = false),
        )
        assertNull(pickTorchCameraId(cameras))
    }

    @Test
    fun `returns null on a device with no cameras at all`() {
        assertNull(pickTorchCameraId(emptyList()))
    }
}

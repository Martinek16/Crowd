package com.crowd.lightshow

/**
 * Compile-time stand-in for the app's AudioCaptureService (a foreground
 * Service built on androidx.core). The plugin only names it when it starts or
 * stops the foreground service, which a file run never does.
 */
class AudioCaptureService {
    companion object {
        const val ACTION_START = "com.crowd.lightshow.START_AUDIO_CAPTURE"
    }
}

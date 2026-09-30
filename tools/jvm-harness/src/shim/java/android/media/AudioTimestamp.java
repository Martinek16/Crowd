package android.media;

/**
 * Runtime shim: the plugin allocates one in a field initialiser and fills it
 * only on the microphone path (capture-latency query), which a file run skips.
 */
public final class AudioTimestamp {
    public static final int TIMEBASE_MONOTONIC = 0;
    public static final int TIMEBASE_BOOTTIME = 1;

    public long framePosition;
    public long nanoTime;
}

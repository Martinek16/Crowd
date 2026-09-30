package android.os;

/**
 * Runtime shim. On the phone {@code post} hands a feature event to the Flutter
 * event channel; a file run writes the JSONL instead and never posts features,
 * and the only other post (telemetry) has no listener offline. Dropped.
 */
public class Handler {
    public Handler(Looper looper) {
    }

    public final boolean post(Runnable r) {
        return true;
    }
}

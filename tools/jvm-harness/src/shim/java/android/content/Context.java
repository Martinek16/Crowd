package android.content;

import android.media.AudioManager;
import android.os.PowerManager;

/**
 * Runtime shim. The plugin's periodic telemetry event reads the audio route
 * and the power-saver flag through the context; offline both answer "phone
 * speaker, no power saver". Nothing on the file-run path uses the context for
 * anything that reaches the feature trace.
 */
public class Context {
    public static final String AUDIO_SERVICE = "audio";
    public static final String POWER_SERVICE = "power";

    private final AudioManager audio = new AudioManager();
    private final PowerManager power = new PowerManager();

    public Object getSystemService(String name) {
        if (AUDIO_SERVICE.equals(name)) return audio;
        if (POWER_SERVICE.equals(name)) return power;
        return null;
    }
}

package android.media;

/** Runtime shim: no output devices attached, so the route reads "builtInSpeaker". */
public class AudioManager {
    public static final int GET_DEVICES_OUTPUTS = 2;

    public AudioDeviceInfo[] getDevices(int flags) {
        return new AudioDeviceInfo[0];
    }
}

package android.os;

/** Runtime shim: power saver off. (Thermal is not asked: Build.VERSION.SDK_INT is 0 offline.) */
public class PowerManager {
    public boolean isPowerSaveMode() {
        return false;
    }
}

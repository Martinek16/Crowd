package android.os;

/** Runtime shim: the plugin only asks for the main looper to build a Handler. */
public final class Looper {
    private static final Looper MAIN = new Looper();

    public static Looper getMainLooper() {
        return MAIN;
    }
}

package android.util;

/** Runtime shim: logcat goes to stderr. */
public final class Log {
    private static int print(String level, String tag, String msg) {
        System.err.println(level + "/" + tag + ": " + msg);
        return 0;
    }

    public static int d(String tag, String msg) { return print("D", tag, msg); }
    public static int i(String tag, String msg) { return print("I", tag, msg); }
    public static int w(String tag, String msg) { return print("W", tag, msg); }
    public static int e(String tag, String msg) { return print("E", tag, msg); }
}

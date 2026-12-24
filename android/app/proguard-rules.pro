# Looked up by name in src/main/cpp/reader.c
-keep class com.sanguity.app.Reader {
    static void start(int, int, int, int);
    static void stop(int);
}
-keep class com.sanguity.app.Pictures {
    static byte[] english();
    static byte[] grey(java.nio.ByteBuffer, int[]);
    static byte[] picture(java.nio.ByteBuffer, int, int, int);
    static byte[] page(int, int, int);
}

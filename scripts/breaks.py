"""For a while: breaks the reader on purpose, to see its checks fail. Usage: breaks.py unwalled|kept|open"""
import sys
R = "android/app/src/main/kotlin/com/sanguity/app/Reader.kt"
BREAKS = {
    "unwalled": [("android/app/src/main/AndroidManifest.xml", '            android:isolatedProcess="true"\n', ""),
                 (R, "!Process.isIsolated() || ", ""),
                 (R, "Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q", "false")],
    "kept": [(R, "if (bound) runCatching { context.unbindService(this) }", ""),
             (R, "!Process.isIsolated() || !taken.compareAndSet(false, true)", "!Process.isIsolated()"),
             ("scripts/pack_reader.py", 'SITE = {"pypdf", "cryptography", "_cffi_backend"}', 'SITE = {"pypdf"}'),
             ("scripts/pack_reader.py", '\n          "site/cryptography/__init__.pyc", "site/_cffi_backend.soref",', "")],
    "open": [(R, "        files.forEach { runCatching { it.close() } } // else the pipe wouldn't end with the reader\n", "")],
}
for path, old, new in BREAKS[sys.argv[1]]:
    text = open(path).read()
    assert text.count(old) == 1, (path, old)
    open(path, "w").write(text.replace(old, new))

// Trial: Python in a process of its own, to read a person's files with. The app's side is in Trial.kt.
package com.sanguity.app

import android.app.Service
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Binder
import android.os.Build
import android.os.IBinder
import android.os.Parcel
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.SystemClock
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.security.KeyStore

/** android/app/src/main/cpp/reader.c */
object Shim {
    init {
        System.loadLibrary("reader")
    }

    external fun run(out: Int, script: String, paths: Array<String>, keys: Array<String>, values: Array<String>): Int

    external fun tryFile(fd: Int): String

    external fun inMemory(fd: Int): Int
}

const val ASK = IBinder.FIRST_CALL_TRANSACTION

/** Takes one job (a pipe to answer on, what to do as JSON, open files) and does it on a thread of its own. */
open class ReaderService : Service() {
    private val began = SystemClock.elapsedRealtimeNanos()

    override fun onBind(intent: Intent): IBinder = object : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code != ASK) return super.onTransact(code, data, reply, flags)
            val pipe = data.readFileDescriptor()
            val job = JSONObject(data.readString() ?: "{}")
            val files = IntArray(data.readInt()) { data.readFileDescriptor().detachFd() }
            reply?.writeInt(Process.myPid())
            val work = Work(this@ReaderService, pipe, job, files, began)
            Thread(null, { work.go() }, "reader", 16L shl 20).start()
            return true
        }
    }
}

class ReaderProcess : ReaderService()

class Walled1 : ReaderService()

class Walled2 : ReaderService()

class Walled3 : ReaderService()

private class Work(
    private val context: Context,
    private val pipe: ParcelFileDescriptor,
    private val job: JSONObject,
    private val files: IntArray,
    private val began: Long,
) {
    private val out = FileOutputStream(pipe.fileDescriptor)

    private fun say(vararg what: Pair<String, Any>) {
        val line = JSONObject()
        for ((name, value) in what) line.put(name, value)
        out.write((line.toString() + "\n").toByteArray())
    }

    fun go() {
        try {
            say(
                "first_ns" to began, "process_ns" to Process.getStartElapsedRealtime() * 1_000_000,
                "pid" to Process.myPid(), "uid" to Process.myUid(), "isolated" to Process.isIsolated(),
            )
            if (job.optBoolean("copy")) copy() else python()
        } catch (e: Throwable) {
            say("end" to "$e")
        }
    }

    /** A copy in memory of every file, and what that costs. */
    private fun copy() {
        say("before" to memory(), "phone" to phone())
        for (file in files) {
            val at = SystemClock.elapsedRealtimeNanos()
            val made = Shim.inMemory(file)
            say("copied" to made, "ms" to (SystemClock.elapsedRealtimeNanos() - at) / 1_000_000, "after" to memory(), "phone" to phone())
        }
        say("end" to 0)
    }

    /** The whole phone's files in memory: a copy doesn't count as this process's own until it's read as memory. */
    private fun phone(): String = try {
        File("/proc/meminfo").readLines().filter { it.startsWith("Shmem:") || it.startsWith("MemAvailable:") }
            .joinToString(", ") { it.replace(Regex("\\s+"), " ") }
    } catch (e: IOException) {
        "$e"
    }

    private fun python() {
        val app = context.applicationInfo
        val how = job.getString("library")
        val paths: List<String> = when (how) {
            "paths" -> job.getJSONArray("paths").let { a -> List(a.length()) { a.getString(it) } }
            "py", "pyc" -> listOf("app", "site", "lib").map { "${app.sourceDir}/assets/$how/$it" }
            else -> List(3) { i ->
                val fd = if (how == "memory") inMemory(files[i], "library $i") else files[i]
                say("library" to i, "how" to how, "tried" to Shim.tryFile(fd))
                "/proc/self/fd/$fd"
            }
        }
        val asked = job.getJSONObject("job")
        asked.put("engine", paths[0] + "/engine")
        val reads = asked.optJSONArray("reads") ?: JSONArray()
        for (i in 0 until reads.length()) {
            val read = reads.getJSONObject(i)
            val named = read.getJSONObject("files")
            if (read.getString("how") == "paths") continue
            for (name in named.keys().asSequence().toList()) {
                val fd = files[named.getInt(name)]
                named.put(name, if (read.getString("how") == "memory") inMemory(fd, name) else fd)
            }
        }
        asked.optJSONObject("checks")?.let { checks ->
            val fd = files[checks.getInt("handed")]
            checks.put("handed", fd)
            say("handed" to Shim.tryFile(fd))
        }
        val env = linkedMapOf(
            // what serious_python_android sets, in Dart and in its plugin
            "PYTHONDONTWRITEBYTECODE" to "1",
            "PYTHONNOUSERSITE" to "1",
            "PYTHONUNBUFFERED" to "1",
            "LC_CTYPE" to "UTF-8",
            "PYTHONHOME" to job.optString("home", app.nativeLibraryDir),
            "PYTHONPATH" to paths.joinToString(":"),
            "ANDROID_NATIVE_LIBRARY_DIR" to app.nativeLibraryDir,
            "ANDROID_APK_NATIVE_PREFIX" to "${app.sourceDir}!/lib/${Build.SUPPORTED_ABIS[0]}/",
            "READER_OUT" to "${pipe.fd}",
            "READER_JOB" to asked.toString(),
        )
        if (job.has("tmp")) env["TMPDIR"] = job.getString("tmp")
        if (asked.has("checks")) binder()
        say("starting_ns" to SystemClock.elapsedRealtimeNanos(), "library" to how)
        val rc = Shim.run(
            pipe.fd, "import reader", paths.toTypedArray(), env.keys.toTypedArray(), env.values.toTypedArray(),
        )
        say("end" to rc)
    }

    private fun inMemory(fd: Int, what: String): Int {
        val made = Shim.inMemory(fd)
        if (made < 0) say("in_memory" to what, "failed" to made)
        return made
    }

    /** What the rest of the phone still answers. */
    private fun binder() {
        check("Android: the app's folder, by name") { context.filesDir.list()?.size }
        check("Android: the phone's settings") { Settings.Secure.getString(context.contentResolver, "android_id")?.length }
        check("Android: the clipboard") { context.getSystemService(ClipboardManager::class.java).hasPrimaryClip() }
        check("Android: the key store") {
            KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.aliases().toList().size
        }
        check("Android: send a broadcast") {
            context.sendBroadcast(Intent("com.sanguity.app.NOTHING").setPackage(context.packageName))
            "sent"
        }
        check("Android: start another part of the app") {
            val nobody = object : ServiceConnection {
                override fun onServiceConnected(name: ComponentName, service: IBinder) {}

                override fun onServiceDisconnected(name: ComponentName) {}
            }
            val could = context.bindService(Intent(context, ReaderProcess::class.java), nobody, Context.BIND_AUTO_CREATE)
            if (could) context.unbindService(nobody)
            could
        }
        check("Android: ask about the app's package") {
            context.packageManager.getPackageInfo(context.packageName, 0).versionName
        }
    }

    private fun check(what: String, fn: () -> Any?) {
        try {
            say("check" to what, "can" to true, "got" to "${fn()}")
        } catch (e: Throwable) {
            say("check" to what, "can" to false, "got" to "$e".take(200))
        }
    }
}

/** This process's memory: the most so far, now, and the part of it in files made in memory. */
fun memory(): String =
    File("/proc/self/status").readLines().filter { it.startsWith("VmHWM") || it.startsWith("VmRSS") || it.startsWith("RssShmem") }
        .joinToString(", ") { it.replace(Regex("\\s+"), " ") }

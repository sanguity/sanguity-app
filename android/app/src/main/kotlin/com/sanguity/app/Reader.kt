package com.sanguity.app

import android.app.Service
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
import android.os.RemoteException
import android.os.SystemClock
import java.io.IOException
import java.util.TimeZone
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.zip.ZipFile

/**
 * What reads a person's files does so in a process of its own that Android walls off from everything of the app's: the
 * records, the key, the network. The engine's Python asks for one (python/phone_host/android_reader.py), through
 * cpp/reader.c. Each job gets a new one, so that one file can't touch the next.
 */
object Reader {
    private lateinit var context: Context
    private val readings = HashMap<Int, Reading>() // by the number of the pipe the app reads the answer from
    private val starts = Executors.newSingleThreadExecutor() // one after the other
    private var last: Reading? = null // on that thread only

    /** Before Python starts. Without the library the app still opens, and the engine says there's no reader. */
    fun ready(context: Context) {
        this.context = context.applicationContext
        try {
            System.loadLibrary("reader")
        } catch (e: UnsatisfiedLinkError) {
        }
    }

    /** From cpp/reader.c. The last three are ours to close, also when this throws. */
    @JvmStatic
    fun start(pipe: Int, job: Int, files: Int, out: Int) {
        val reading = Reading(context, listOf(job, files, out).map(ParcelFileDescriptor::adoptFd))
        synchronized(readings) { readings.put(pipe, reading) }?.stop()
        try {
            starts.execute { if (reading.awaitTurn(last)) last = reading.also { it.begin() } else reading.stop() }
        } catch (e: Throwable) { // no memory for its thread
            stop(pipe)
            throw e
        }
    }

    /** From cpp/reader.c. */
    @JvmStatic
    fun stop(pipe: Int) {
        synchronized(readings) { readings.remove(pipe) }?.stop()
    }
}

/** One job, from asking for its process to that one's end. Closing our copy of the pipe is all it takes to say it failed. */
private class Reading(private val context: Context, private val files: List<ParcelFileDescriptor>) : ServiceConnection {
    private val asked = SystemClock.elapsedRealtime()
    private val settled = CountDownLatch(1) // the job is handed over, or nothing will come of it
    private val ended = CountDownLatch(1)
    private var reader: IBinder? = null
    private var bound = false
    @Volatile private var over = false

    /**
     * Waits for the last one's process to end; whether this one may start. From Android 10 on each has a process of its own by
     * its name, so it goes ahead after a while, beside the other. Before, only one can be there: it waits as long as leaves it
     * time to start, and otherwise there's no reader.
     */
    fun awaitTurn(last: Reading?): Boolean {
        val named = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        val until = asked + if (named) BESIDE_MILLIS else TURN_MILLIS
        while (last != null && !last.ended.await(100, TimeUnit.MILLISECONDS)) {
            if (over) return false
            if (SystemClock.elapsedRealtime() >= until) return named
        }
        return !over
    }

    fun begin() {
        synchronized(this) {
            if (over) return
            bound = true // also when it's refused: Android wants it unbound all the same
            if (!bind()) stop()
        }
        if (!settled.await(START_SECONDS, TimeUnit.SECONDS)) stop()
    }

    /** Android ends a walled-off process that nothing is bound to, whatever that is doing. */
    @Synchronized
    fun stop() {
        over = true
        if (bound) runCatching { context.unbindService(this) }
        bound = false
        files.forEach { runCatching { it.close() } }
        settled.countDown()
        if (reader == null) ended.countDown()
    }

    private fun bind(): Boolean = try {
        val intent = Intent(context, ReaderService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val name = SystemClock.elapsedRealtimeNanos().toString()
            context.bindIsolatedService(intent, Context.BIND_AUTO_CREATE, name, Runnable::run, this)
        } else {
            context.bindService(intent, this, Context.BIND_AUTO_CREATE)
        }
    } catch (e: RuntimeException) {
        false
    }

    @Synchronized
    override fun onServiceConnected(name: ComponentName, service: IBinder) {
        if (over || reader != null) return
        reader = service
        val data = Parcel.obtain()
        try {
            service.linkToDeath({ gone() }, 0)
            files.forEach { data.writeFileDescriptor(it.fileDescriptor) }
            if (!service.transact(ReaderService.READ, data, null, IBinder.FLAG_ONEWAY)) gone()
        } catch (e: RemoteException) {
            gone()
        } catch (e: RuntimeException) { // no room for the copies
            gone()
        } finally {
            data.recycle() // with the copies in it
        }
        files.forEach { runCatching { it.close() } } // else the pipe wouldn't end with the reader
        settled.countDown()
    }

    /** Its process ended, by itself or not. Unbound at once, or Android would start another. */
    private fun gone() {
        stop()
        ended.countDown()
    }

    override fun onServiceDisconnected(name: ComponentName) = gone()

    override fun onBindingDied(name: ComponentName) = gone()

    private companion object {
        // The engine waits 30 s for a reader's first word, from when it asked, and then stops it
        const val START_SECONDS = 20L
        const val BESIDE_MILLIS = 5_000L // with the above, less than that
        const val TURN_MILLIS = 18_000L // leaves 12 s: 10 for a slow phone to start one, and some to spare
    }
}

/** The reader's side, in the walled-off process: Python, for one job, and then the process ends. */
class ReaderService : Service() {
    override fun onBind(intent: Intent): IBinder = object : Binder() {
        override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
            if (code != READ) return super.onTransact(code, data, reply, flags)
            // Never without the wall, and never a second job, which the first one's file could touch
            if (!Process.isIsolated() || !taken.compareAndSet(false, true)) return false
            val files = List(3) { data.readFileDescriptor().detachFd() }
            Thread(null, { read(files) }, "reader", STACK_BYTES).start()
            return true
        }
    }

    private fun read(files: List<Int>) {
        try {
            System.loadLibrary("reader")
            Pictures.ready(this)
            val paths = listOf("app", "site", "lib").map { "${applicationInfo.sourceDir}/assets/reader/$it" }
            val env = mapOf( // what serious_python_android sets for the app's Python, in Dart and in its plugin
                "PYTHONDONTWRITEBYTECODE" to "1",
                "PYTHONNOUSERSITE" to "1",
                "PYTHONUNBUFFERED" to "1",
                "LC_CTYPE" to "UTF-8",
                "PYTHONHOME" to applicationInfo.nativeLibraryDir,
                "PYTHONPATH" to paths.joinToString(":"),
                "ANDROID_NATIVE_LIBRARY_DIR" to applicationInfo.nativeLibraryDir,
                "ANDROID_APK_NATIVE_PREFIX" to nativePrefix(),
                "TZ" to TimeZone.getDefault().id, // the phone's, as the app's Python has it: days go by it
            )
            run(
                "import reader_start\nreader_start.main(${files.joinToString()})",
                paths.toTypedArray(), env.keys.toTypedArray(), env.values.toTypedArray(),
            )
        } catch (e: Throwable) { // the pipe's end says it
        } finally {
            Process.killProcess(Process.myPid())
        }
    }

    /** Where Python's native parts are: in the app's package, or, as Google Play delivers it, in one beside it. */
    private fun nativePrefix(): String {
        val inside = "lib/${Build.SUPPORTED_ABIS[0]}/"
        val packages = listOf(applicationInfo.sourceDir) + applicationInfo.splitSourceDirs.orEmpty()
        val with = packages.firstOrNull {
            try {
                ZipFile(it).use { zip -> zip.getEntry(inside + "libdart_bridge.so") != null }
            } catch (e: IOException) {
                false
            }
        }
        return "${with ?: applicationInfo.sourceDir}!/$inside"
    }

    /** cpp/reader.c: returns when Python has ended. */
    private external fun run(script: String, paths: Array<String>, keys: Array<String>, values: Array<String>)

    companion object {
        /** With three open files: the job, the person's files, and the pipe to answer on. */
        const val READ = IBinder.FIRST_CALL_TRANSACTION
        private const val STACK_BYTES = 16L shl 20
        private val taken = AtomicBoolean()
    }
}

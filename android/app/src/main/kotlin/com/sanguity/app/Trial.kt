// Trial: asks each kind of reader (Reader.kt) to read the made-up samples, times it, sees what it can reach, and stops it
// in the middle. Everything found out is a line in the phone's log, tagged "walled"; the answers go in files/trial/out/.
//   adb shell am broadcast -n com.sanguity.app/.TrialReceiver --es do all
package com.sanguity.app

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.net.LocalServerSocket
import android.os.IBinder
import android.os.Parcel
import android.os.ParcelFileDescriptor
import android.os.Process
import android.os.SystemClock
import android.util.Log
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.CountDownLatch
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

class TrialReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val what = intent.getStringExtra("do") ?: "all"
        Thread({ Trial(app).start(what) }, "trial").start()
    }
}

private const val END = "end of the pipe"
private const val LOCAL = "sanguity-trial"

/** One job for a reader: what it's told, and the open files that go with it. */
private class Job(val service: Class<*>, val library: String) {
    val walled = service != ReaderProcess::class.java
    val files = mutableListOf<File>()
    val reads = JSONArray()
    val python = JSONObject().put("reads", reads)
    val all = JSONObject().put("library", library).put("job", python)

    fun file(f: File): Int {
        if (f !in files) files.add(f)
        return files.indexOf(f)
    }
}

private class Trial(private val context: Context) {
    private val home = context.filesDir
    private val flet = File(home, "flet")   // where serious_python keeps Python's parts
    private val own = File(home, "trial")
    private val samples = File(flet, "app/samples")
    private val answers = File(own, "out")

    private fun now() = SystemClock.elapsedRealtimeNanos()

    private fun log(line: String) {
        Log.i("walled", line.take(3500))
    }

    fun start(what: String) {
        try {
            log("app: pid ${Process.myPid()}, uid ${Process.myUid()}, ${memory()}")
            val db = File(home, "sanguity/data/sanguity.db")
            log("app: sanguity.db is there: ${db.exists()}, ${db.length()} bytes")
            answers.mkdirs()
            context.assets.open("app.zip").use { from -> File(own, "app.zip").outputStream().use { from.copyTo(it) } }
            if (what == "all") all() else checksOnly(what)
        } catch (e: Throwable) {
            log("app: the trial broke: ${Log.getStackTraceString(e)}")
        }
        log("app: pid ${Process.myPid()}, ${memory()}")
        log("TRIAL DONE $what")
    }

    private fun checksOnly(what: String) {
        ask("$what separate", separate().also { checks(it) })
        ask("$what walled", walled().also { checks(it) })
    }

    private fun all() {
        val big = big()
        val port = listen()
        ask("A separate process", separate().also { read(it, "paths", "mychart", "quest", "health"); checks(it, port) })
        for ((name, job) in listOf(
            "B walled, zips handed over" to zips(Walled1::class.java, "fd"),
            "C walled, from the package" to walled(),
            "D walled, zips in memory" to zips(Walled3::class.java, "memory"),
        )) {
            for (how in listOf("fd", "memory", "handed")) read(job, how, "mychart", "quest", "health")
            checks(job, port)
            ask(name, job)
        }
        for (i in 1..3) {
            ask("again $i, separate process", separate().also { read(it, "paths", "mychart", "quest") })
            ask("again $i, walled", walled().also { read(it, "handed", "mychart", "quest") })
            ask("again $i, walled, compiled", walled("pyc").also { read(it, "handed", "mychart", "quest") })
        }
        if (big == null) return log("app: no big file to try")
        ask("big, copied in memory", walled().also { it.file(big); it.all.put("copy", true) })
        ask("big, separate process", separate().also { read(it, "paths", "big") })
        ask("big, walled", walled().also { read(it, "handed", "big") })
        ask("big, walled, copied first", walled().also { read(it, "memory", "big") })
        for (kind in listOf("separate process", "walled")) {
            val job = { every: Double ->
                (if (kind == "walled") walled() else separate()).also {
                    read(it, if (kind == "walled") "handed" else "paths", "big")
                    it.python.put("every", every)
                }
            }
            ask("stopped while reading, $kind", job(0.05)) { it.optLong("at") > 5_000_000 }
            ask("brought down while reading, $kind", job(0.05).also { it.python.put("abort_after", 1.0) })
        }
    }

    // ---- the jobs

    private fun separate() = Job(ReaderProcess::class.java, "paths").also {
        val base = flet.path
        it.all.put("paths", JSONArray(listOf("$base/app", "$base/extract", "$base/sitepackages.zip", "$base/stdlib.zip")))
        it.all.put("home", base).put("tmp", context.cacheDir.path)
    }

    /** Python straight from the app package: "py" as it is, "pyc" compiled beforehand. */
    private fun walled(python: String = "py") = Job(Walled2::class.java, python)

    private fun zips(service: Class<*>, how: String) = Job(service, how).also {
        for (f in listOf(File(own, "app.zip"), File(flet, "sitepackages.zip"), File(flet, "stdlib.zip"))) it.file(f)
    }

    private fun read(job: Job, how: String, vararg names: String) {
        for (name in names) {
            val top = File(if (name == "big") File(own, "samples") else samples, name)
            val files = JSONObject()
            for (f in top.walkTopDown().filter { it.isFile }.sorted()) {
                val rel = f.relativeTo(top).path
                if (how == "paths") files.put(rel, f.path) else files.put(rel, job.file(f))
            }
            job.reads.put(JSONObject().put("name", name).put("how", how).put("files", files))
        }
    }

    private fun checks(job: Job, port: Int = 9) {
        job.python.put(
            "checks",
            JSONObject()
                .put("db", File(home, "sanguity/data/sanguity.db").path)
                .put("key", File(home, "sanguity/keys/data_key").path)
                .put("other", File(flet, "app/main.py").path)
                .put("home", home.path).put("cache", context.cacheDir.path)
                .put("pid", Process.myPid()).put("port", port).put("local", LOCAL)
                .put("network", JSONArray(listOf<Any>("10.0.2.2", 8765)))   // the machine the emulator runs on
                .put("apk", context.applicationInfo.sourceDir)
                .put("handed", job.file(File(samples, "quest/quest-report.pdf"))),
        )
    }

    /** The 100 MB file, copied in from where the script put it. */
    private fun big(): File? {
        val to = File(own, "samples/big/export.xml")
        to.parentFile?.mkdirs()
        val from = File("/data/local/tmp/big.xml")
        return try {
            from.copyTo(to, overwrite = true)
            log("app: the big file is ${to.length()} bytes")
            to
        } catch (e: Exception) {
            log("app: no big file: $e")
            null
        }
    }

    /** Two listeners in the app itself, for a reader to try to reach. */
    private fun listen(): Int {
        val local = LocalServerSocket(LOCAL)
        Thread { while (true) runCatching { local.accept().close() } }.start()
        val server = ServerSocket(0, 5, InetAddress.getByName("127.0.0.1"))
        Thread { while (true) runCatching { server.accept().close() } }.start()
        return server.localPort
    }

    // ---- one reader, from asking to its end

    private fun ask(name: String, job: Job, seconds: Long = 300, stopWhen: (JSONObject) -> Boolean = { false }) {
        try {
            asked(name, job, seconds, stopWhen)
        } catch (e: Throwable) {
            log("$name: broke: ${Log.getStackTraceString(e)}")
        }
    }

    private fun asked(name: String, job: Job, seconds: Long, stopWhen: (JSONObject) -> Boolean) {
        val began = now()
        val ms = { at: Long -> (at - began) / 1_000_000 }
        val connected = ArrayBlockingQueue<IBinder>(1)
        val connection = object : ServiceConnection {
            override fun onServiceConnected(who: ComponentName, service: IBinder) {
                connected.offer(service)
            }

            override fun onServiceDisconnected(who: ComponentName) {}
        }
        val diedAt = AtomicLong()
        val died = CountDownLatch(1)
        var pid = 0
        context.bindService(Intent(context, job.service), connection, Context.BIND_AUTO_CREATE)
        try {
            val reader = connected.poll(60, TimeUnit.SECONDS) ?: return log("$name: never started")
            log("$name: +${ms(now())} ms connected")
            reader.linkToDeath(
                IBinder.DeathRecipient {
                    diedAt.set(now())
                    died.countDown()
                },
                0,
            )
            val lines = LinkedBlockingQueue<String>()
            val pipe = ParcelFileDescriptor.createPipe()
            pid = hand(reader, job, pipe[1])
            Thread {
                try {
                    ParcelFileDescriptor.AutoCloseInputStream(pipe[0]).bufferedReader().forEachLine { lines.put(it) }
                } catch (e: IOException) {
                    Log.i("walled", "$name: the pipe broke: $e")
                } finally {
                    lines.put(END)
                }
            }.start()
            val until = now() + seconds * 1_000_000_000
            while (true) {
                val line = lines.poll(maxOf(0L, until - now()), TimeUnit.NANOSECONDS)
                if (line == null) {
                    log("$name: TOOK OVER $seconds s")
                    break
                }
                if (line == END) {
                    log("$name: +${ms(now())} ms the reader is gone, by itself")
                    break
                }
                if (heard(name, line, ms, stopWhen)) break
            }
        } finally {
            val stopping = now()
            context.unbindService(connection)   // Android ends a walled-off process that nothing is bound to any more
            if (!job.walled && pid != 0) Process.killProcess(pid)
            val ended = died.await(30, TimeUnit.SECONDS)
            log(
                if (ended) "$name: process $pid ended ${(diedAt.get() - stopping) / 1_000_000} ms after it was let go; " +
                    "the app is still ${Process.myPid()}, ${memory()}"
                else "$name: process $pid STILL RUNNING 30 s after it was let go",
            )
        }
    }

    /** Logs a line from a reader; whether it's the last to wait for. */
    private fun heard(name: String, line: String, ms: (Long) -> Long, stopWhen: (JSONObject) -> Boolean): Boolean {
        val at = ms(now())
        val said = try {
            JSONObject(line)
        } catch (e: JSONException) {
            log("$name: +$at ms cut off: ${line.take(200)}")
            return false
        }
        if (said.has("answer")) {
            val file = "${name.substringBefore(' ')}-${said.getString("read")}-${said.getString("how")}.json"
            File(answers, file).writeText(said.getString("answer"))
            log("$name: +$at ms the whole answer is here: ${said.getString("read")}, ${said.getString("how")}")
            return false
        }
        val times = StringBuilder()
        for (key in listOf("process_ns", "first_ns", "starting_ns", "up_ns")) {
            if (said.has(key)) times.append(" $key at ${ms(said.getLong(key))} ms;")
        }
        log("$name: +$at ms$times $line")
        if (stopWhen(said)) {
            log("$name: stopping it now, in the middle")
            return true
        }
        return said.has("end")
    }

    /** Gives a reader its job; returns its process number. */
    private fun hand(reader: IBinder, job: Job, pipe: ParcelFileDescriptor): Int {
        val open = job.files.map { ParcelFileDescriptor.open(it, ParcelFileDescriptor.MODE_READ_ONLY) }
        val data = Parcel.obtain()
        val reply = Parcel.obtain()
        try {
            data.writeFileDescriptor(pipe.fileDescriptor)
            data.writeString(job.all.toString())
            data.writeInt(open.size)
            for (f in open) data.writeFileDescriptor(f.fileDescriptor)
            reader.transact(ASK, data, reply, 0)
            return reply.readInt()
        } finally {
            data.recycle()
            reply.recycle()
            for (f in open) f.close()
            pipe.close()
        }
    }
}

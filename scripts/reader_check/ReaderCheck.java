package com.sanguity.app.check;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.os.Bundle;
import android.os.IBinder;
import android.os.Parcel;
import android.os.ParcelFileDescriptor;
import android.os.SystemClock;
import android.system.Os;
import android.system.OsConstants;
import android.system.StructPollfd;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** Opens the app, then runs reader_check.py in its Python, and adds what only Java can try. Each check is a line. */
public class ReaderCheck extends Instrumentation {
    static {
        System.loadLibrary("readercheck");
    }

    private native String python(String source);

    @Override
    public void onCreate(Bundle arguments) {
        super.onCreate(arguments);
        start();
    }

    @Override
    public void onStart() {
        super.onStart();
        StringBuilder said = new StringBuilder("\n");
        try {
            Context app = getTargetContext();
            Intent open = app.getPackageManager().getLaunchIntentForPackage(app.getPackageName());
            app.startActivity(open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            papers(app);
            said.append(inPython()).append('\n').append(secondJob(app)).append('\n').append(endsByItself(app));
        } catch (Throwable e) {
            said.append("FAIL the check broke: ").append(Log.getStackTraceString(e));
        }
        Bundle result = new Bundle();
        result.putString("said", said.append('\n').toString());
        finish(Activity.RESULT_OK, result);
    }

    /** The papers of testdata/papers/, and papers.py, where reader_check.py finds them. */
    private void papers(Context app) throws Exception {
        File folder = new File(app.getCacheDir(), "reader-check-papers");
        folder.mkdirs();
        byte[] piece = new byte[1 << 16];
        for (String name : getContext().getAssets().list("papers")) {
            try (InputStream from = getContext().getAssets().open("papers/" + name);
                    FileOutputStream to = new FileOutputStream(new File(folder, name))) {
                for (int n; (n = from.read(piece)) > 0; ) to.write(piece, 0, n);
            }
        }
    }

    private String inPython() throws Exception {
        String source;
        try (InputStream from = getContext().getAssets().open("reader_check.py")) {
            byte[] all = new byte[1 << 16];
            int size = 0;
            for (int n; (n = from.read(all, size, all.length - size)) > 0; ) size += n;
            // The first line lets it import what's beside it here: reader_hello.py
            source = "import sys; sys.path.append('" + getContext().getPackageCodePath() + "/assets')\n"
                + new String(all, 0, size, StandardCharsets.UTF_8);
        }
        for (long until = SystemClock.elapsedRealtime() + 90_000; SystemClock.elapsedRealtime() < until; ) {
            String said = python(source);
            if (said != null) return said;
            SystemClock.sleep(200);
        }
        return "FAIL the app's Python didn't start in 90 s";
    }

    private static File job(Context app, String text) throws Exception {
        File job = new File(app.getCacheDir(), "reader-check");
        try (FileOutputStream to = new FileOutputStream(job)) {
            to.write(text.getBytes(StandardCharsets.UTF_8));
        }
        return job;
    }

    /** A connection of the check's own to a reader, which stays until it's let go. */
    private static class Bound implements ServiceConnection {
        private final BlockingQueue<IBinder> found = new ArrayBlockingQueue<>(1);

        IBinder to(Context app) throws Exception {
            Intent reader = new Intent().setClassName(app, "com.sanguity.app.ReaderService");
            app.bindService(reader, this, Context.BIND_AUTO_CREATE);
            return found.poll(20, TimeUnit.SECONDS);
        }

        @Override
        public void onServiceConnected(ComponentName name, IBinder service) {
            found.offer(service);
        }

        @Override
        public void onServiceDisconnected(ComponentName name) {}
    }

    /** A reader that's done ends its own process, also while the app holds on to it. */
    private String endsByItself(Context app) throws Exception {
        File job = job(app, "{\"hello\": true}");
        Bound connection = new Bound();
        try {
            IBinder service = connection.to(app);
            if (service == null) return "FAIL test_ends_by_itself: no reader";
            CountDownLatch ended = new CountDownLatch(1);
            service.linkToDeath(ended::countDown, 0);
            ParcelFileDescriptor answer = ask(service, job);
            if (events(answer, 20_000) != OsConstants.POLLIN) return "FAIL test_ends_by_itself: no answer";
            boolean gone = ended.await(60, TimeUnit.SECONDS);
            return gone ? "ok test_ends_by_itself" : "FAIL test_ends_by_itself: its process is still there";
        } finally {
            app.unbindService(connection);
            job.delete();
        }
    }

    /** A reader that has a job is given another, by way of the same connection. */
    private String secondJob(Context app) throws Exception {
        File job = job(app, "{\"hello\": true, \"hang\": true}");
        Bound connection = new Bound();
        try {
            IBinder service = connection.to(app);
            if (service == null) return "FAIL test_second_job_refused: no reader";
            ParcelFileDescriptor first = ask(service, job);
            if (events(first, 20_000) != OsConstants.POLLIN) return "FAIL test_second_job_refused: the first job got no answer";
            int second = events(ask(service, job), 5_000);
            if (second != OsConstants.POLLHUP) return "FAIL test_second_job_refused: the second job got " + second;
            if ((events(first, 0) & OsConstants.POLLHUP) != 0) return "FAIL test_second_job_refused: the first job ended with it";
            return "ok test_second_job_refused";
        } finally {
            app.unbindService(connection);
            job.delete();
        }
    }

    /** What poll says of a pipe: an answer, its end, or, after a while, nothing. */
    private static int events(ParcelFileDescriptor pipe, int millis) throws Exception {
        StructPollfd asked = new StructPollfd();
        asked.fd = pipe.getFileDescriptor();
        asked.events = (short) OsConstants.POLLIN;
        Os.poll(new StructPollfd[] {asked}, millis);
        return asked.revents;
    }

    private static ParcelFileDescriptor ask(IBinder service, File job) throws Exception {
        ParcelFileDescriptor[] pipe = ParcelFileDescriptor.createPipe();
        ParcelFileDescriptor file = ParcelFileDescriptor.open(job, ParcelFileDescriptor.MODE_READ_ONLY);
        Parcel data = Parcel.obtain();
        try {
            data.writeFileDescriptor(file.getFileDescriptor());
            data.writeFileDescriptor(file.getFileDescriptor());
            data.writeFileDescriptor(pipe[1].getFileDescriptor());
            service.transact(IBinder.FIRST_CALL_TRANSACTION, data, null, IBinder.FLAG_ONEWAY);
        } finally {
            data.recycle();
            file.close();
            pipe[1].close();
        }
        return pipe[0];
    }
}

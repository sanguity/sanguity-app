package com.sanguity.sender;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;

/**
 * File n is "Quorvelin n" and a line's end, but for "labs", a spreadsheet with one made-up result, and "carried", the zip that
 * scripts/build_sender.sh put in. Each comes through a pipe, as a cloud's does.
 */
public class Files extends ContentProvider {
    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public String getType(Uri file) {
        return isLabs(file) ? "text/csv" : isCarried(file) ? "application/zip" : "application/json";
    }

    @Override
    public Cursor query(Uri file, String[] columns, String where, String[] with, String order) {
        MatrixCursor told = new MatrixCursor(new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE});
        told.addRow(new Object[] {"Quorvelin-" + file.getLastPathSegment() + (isLabs(file) ? ".csv" : isCarried(file) ? ".zip" : ".json"), bytes(file).length});
        return told;
    }

    @Override
    public ParcelFileDescriptor openFile(Uri file, String mode) {
        return pipe(file);
    }

    private ParcelFileDescriptor pipe(Uri file) {
        try {
            ParcelFileDescriptor[] ends = ParcelFileDescriptor.createReliablePipe();
            new Thread(() -> {
                try (OutputStream to = new ParcelFileDescriptor.AutoCloseOutputStream(ends[1])) {
                    to.write(bytes(file));
                } catch (IOException e) {
                    // nobody reads it
                }
            }).start();
            return ends[0];
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }

    private static boolean isLabs(Uri file) {
        return file.getLastPathSegment().equals("labs");
    }

    private static boolean isCarried(Uri file) {
        return file.getLastPathSegment().equals("carried");
    }

    private byte[] bytes(Uri file) {
        if (isCarried(file)) {
            try (InputStream from = getContext().getAssets().open("carried"); ByteArrayOutputStream all = new ByteArrayOutputStream()) {
                byte[] some = new byte[8192];
                for (int n; (n = from.read(some)) > 0;) all.write(some, 0, n);
                return all.toByteArray();
            } catch (IOException e) {
                throw new IllegalStateException(e);
            }
        }
        if (isLabs(file)) return "Date,Test,Value,Unit\n2026-03-09,Ferritin,41,ng/mL\n".getBytes();
        return ("Quorvelin " + file.getLastPathSegment() + "\n").getBytes();
    }

    @Override
    public Uri insert(Uri file, ContentValues values) {
        return null;
    }

    @Override
    public int delete(Uri file, String where, String[] with) {
        return 0;
    }

    @Override
    public int update(Uri file, ContentValues values, String where, String[] with) {
        return 0;
    }
}

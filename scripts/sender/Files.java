package com.sanguity.sender;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.IOException;
import java.io.OutputStream;

/** File n is "Quorvelin n" and a line's end, and comes through a pipe, as a cloud's does. */
public class Files extends ContentProvider {
    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public String getType(Uri file) {
        return "application/json";
    }

    @Override
    public Cursor query(Uri file, String[] columns, String where, String[] with, String order) {
        MatrixCursor told = new MatrixCursor(new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE});
        told.addRow(new Object[] {"Quorvelin-" + file.getLastPathSegment() + ".json", bytes(file).length});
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

    private static byte[] bytes(Uri file) {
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

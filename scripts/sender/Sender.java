package com.sanguity.sender;

import android.app.Activity;
import android.content.ClipData;
import android.content.ComponentName;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import java.util.ArrayList;
import java.util.List;

/** Sends what the extra "how" says, and mostly stays there, as another app does. */
public class Sender extends Activity {
    private static final String APP = "com.sanguity.app";
    private static final Uri ONE = Uri.parse("content://com.sanguity.sender/1"), TWO = Uri.parse("content://com.sanguity.sender/2");

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (state != null) return;
        Intent it = new Intent().setType("application/json").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        String how = getIntent().getStringExtra("how");
        switch (how) {
            case "one": // "Share", with one file and with two; Android finds who takes them
                it.setAction(Intent.ACTION_SEND).setPackage(APP).putExtra(Intent.EXTRA_STREAM, ONE);
                break;
            case "labs": // one that can be read
                it.setAction(Intent.ACTION_SEND).setPackage(APP).setType("text/csv")
                    .putExtra(Intent.EXTRA_STREAM, Uri.parse("content://com.sanguity.sender/labs"));
                break;
            case "carried": // the file this app was built with
                it.setAction(Intent.ACTION_SEND).setPackage(APP).setType("application/zip")
                    .putExtra(Intent.EXTRA_STREAM, Uri.parse("content://com.sanguity.sender/carried"));
                break;
            case "two":
                it.setAction(Intent.ACTION_SEND_MULTIPLE).setPackage(APP)
                    .putParcelableArrayListExtra(Intent.EXTRA_STREAM, new ArrayList<>(List.of(ONE, TWO)));
                break;
            case "view": // "Open with"
                it.setAction(Intent.ACTION_VIEW).setPackage(APP).setDataAndType(ONE, "application/json");
                break;
            case "words": // a list that holds no addresses
                it.setAction(Intent.ACTION_SEND_MULTIPLE).setPackage(APP)
                    .putStringArrayListExtra(Intent.EXTRA_STREAM, new ArrayList<>(List.of("a", "b")));
                break;
            case "own": // an address of a part of Sanguity's own; with a leave to read it, which it can't give, Android stops it
                it.setFlags(0);
                it.setAction(Intent.ACTION_SEND).setPackage(APP)
                    .putExtra(Intent.EXTRA_STREAM, Uri.parse("content://com.sanguity.app.androidx-startup/1"));
                break;
            case "extras": // Sanguity's screen, with what Flutter reads from an intent
                straight(it);
                it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                it.putExtra("cached_engine_id", "x").putExtra("cached_engine_group_id", "x")
                    .putExtra("dart_entrypoint", "x").putExtra("route", "/x");
                break;
            case "leaves": // as "inside", but this app's screen under it goes at once
            case "inside": // Sanguity's screen itself, in this app's task, with a file marked as if it had come the right way
                straight(it);
                break;
            case "beside": // and in a second task of its own
                straight(it);
                it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_MULTIPLE_TASK);
                break;
        }
        startActivity(it);
        if (how.equals("leaves")) finish();
    }

    private static void straight(Intent it) {
        it.setComponent(new ComponentName(APP, APP + ".MainActivity")).putExtra("com.sanguity.app.sent", "x");
        it.setClipData(ClipData.newRawUri(null, ONE));
    }
}

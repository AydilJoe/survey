package com.aydiljoe.duitful.plugins;

import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.provider.Settings;

import androidx.core.app.NotificationManagerCompat;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * The Flutter side of DuitfulNotificationListenerService and the quick-add
 * queue, on channel "duitful/capture". Same class name and methods as the
 * Capacitor plugin it replaces, so the service, the encrypted store
 * (DuitfulCaptureStore) and the quick-add classes are copied unchanged from
 * native/notification-listener/ — and an update from the Capacitor app keeps
 * its notification access (granted to the service's class name) and any
 * alerts still waiting in the store.
 *
 *   isEnabled → bool, openSettings, drainCaptured → [{p, ti, tx, t}],
 *   drainQuickAdd → [{a, c, t, …}], captureStatus → {…},
 *   setPendingCount {count}, setStrings {strings}, setKira {png}, quickAddState,
 *   enableQuickAddNotification, disableQuickAddNotification.
 * Dart is told "notification" {package, title, text, queued} as a nudge to
 * drain now.
 */
public class NotificationListenerPlugin implements MethodChannel.MethodCallHandler {
    private static NotificationListenerPlugin instance;
    private static final Handler MAIN = new Handler(Looper.getMainLooper());

    private final Context context;
    private final MethodChannel channel;

    public NotificationListenerPlugin(Context context, BinaryMessenger messenger) {
        this.context = context.getApplicationContext();
        this.channel = new MethodChannel(messenger, "duitful/capture");
        channel.setMethodCallHandler(this);
        instance = this;
        // Self-heal the quick-add notification (swiped away from API 34, or
        // cleared by a force-stop): opening the app puts it back.
        try {
            DuitfulQuickAddNotifier.refresh(this.context);
        } catch (Throwable ignored) {}
    }

    public void dispose() {
        channel.setMethodCallHandler(null);
        if (instance == this) instance = null;
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        try {
            switch (call.method) {
                case "isEnabled":
                    result.success(accessGranted());
                    return;
                case "openSettings": {
                    Intent intent = new Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS);
                    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                    context.startActivity(intent);
                    result.success(null);
                    return;
                }
                case "drainCaptured":
                    result.success(plain(DuitfulCaptureStore.drain(context)));
                    return;
                case "drainQuickAdd":
                    result.success(plain(DuitfulQuickAddStore.drain(context)));
                    return;
                case "captureStatus":
                    result.success(status());
                    return;
                case "setPendingCount": {
                    Integer n = call.argument("count");
                    DuitfulQuickAddNotifier.setPendingCount(context, n == null ? 0 : n);
                    result.success(null);
                    return;
                }
                case "setKira": {
                    DuitfulQuickAddNotifier.setKira(context, call.argument("png"));
                    result.success(null);
                    return;
                }
                case "setStrings": {
                    Map<String, Object> strings = call.argument("strings");
                    DuitfulQuickAddNotifier.setStrings(context,
                        strings == null ? "{}" : new JSONObject(strings).toString());
                    result.success(null);
                    return;
                }
                case "enableQuickAddNotification":
                    DuitfulQuickAddNotifier.enable(context);
                    result.success(quickAddState());
                    return;
                case "disableQuickAddNotification":
                    DuitfulQuickAddNotifier.disable(context);
                    result.success(quickAddState());
                    return;
                case "quickAddState":
                    result.success(quickAddState());
                    return;
                default:
                    result.notImplemented();
            }
        } catch (Throwable e) {
            result.error("capture", String.valueOf(e.getMessage()), null);
        }
    }

    private boolean accessGranted() {
        return NotificationManagerCompat.getEnabledListenerPackages(context)
            .contains(context.getPackageName());
    }

    /** Settings → Bank alerts → Check auto-capture: plain facts, no content. */
    private Map<String, Object> status() {
        Map<String, Object> ret = new HashMap<>();
        ret.put("accessGranted", accessGranted());
        boolean unrestricted = true;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PowerManager pm = (PowerManager) context.getSystemService(Context.POWER_SERVICE);
            unrestricted = pm != null && pm.isIgnoringBatteryOptimizations(context.getPackageName());
        }
        ret.put("batteryUnrestricted", unrestricted);
        JSONObject diag = DuitfulCaptureDiag.read(context);
        ret.put("connectedAt", diag.optLong("connectedAt", 0L));
        ret.put("disconnectedAt", diag.optLong("disconnectedAt", 0L));
        JSONArray log = diag.optJSONArray("log");
        ret.put("log", log == null ? new ArrayList<>() : plain(log));
        ret.put("stored", DuitfulCaptureStore.size(context));
        ret.put("manufacturer", Build.MANUFACTURER);
        ret.put("model", Build.MODEL);
        ret.put("sdk", Build.VERSION.SDK_INT);
        return ret;
    }

    /** enabled: what the person asked for; permitted: whether Android shows it. */
    private Map<String, Object> quickAddState() {
        Map<String, Object> ret = new HashMap<>();
        boolean permitted;
        try {
            permitted = NotificationManagerCompat.from(context).areNotificationsEnabled();
        } catch (Throwable ignored) {
            permitted = false;
        }
        ret.put("enabled", DuitfulQuickAddNotifier.isEnabled(context));
        ret.put("permitted", permitted);
        try {
            ret.put("pending", DuitfulQuickAddStore.size(context));
        } catch (Throwable ignored) {}
        return ret;
    }

    /** JSON from the stores as plain lists and maps for the channel. */
    private static Object plain(Object v) {
        if (v == null || v == JSONObject.NULL) return null;
        if (v instanceof JSONArray) {
            JSONArray a = (JSONArray) v;
            List<Object> out = new ArrayList<>();
            for (int i = 0; i < a.length(); i++) out.add(plain(a.opt(i)));
            return out;
        }
        if (v instanceof JSONObject) {
            JSONObject o = (JSONObject) v;
            Map<String, Object> out = new HashMap<>();
            Iterator<String> keys = o.keys();
            while (keys.hasNext()) {
                String k = keys.next();
                out.put(k, plain(o.opt(k)));
            }
            return out;
        }
        return v;
    }

    /** Called by DuitfulNotificationListenerService. */
    public static void emit(String pkg, String title, String text) {
        emit(pkg, title, text, true);
    }

    /** queued: the alert is in the store (Dart drains it); false = handle the text directly. */
    public static void emit(String pkg, String title, String text, boolean queued) {
        final NotificationListenerPlugin p = instance;
        if (p == null) return;
        final Map<String, Object> payload = new HashMap<>();
        payload.put("package", pkg == null ? "" : pkg);
        payload.put("title", title == null ? "" : title);
        payload.put("text", text == null ? "" : text);
        payload.put("queued", queued);
        MAIN.post(() -> {
            try {
                p.channel.invokeMethod("notification", payload);
            } catch (Throwable ignored) {}
        });
    }
}

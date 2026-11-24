package com.dexterous.flutterlocalnotifications;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.util.Log;

import androidx.annotation.Keep;

import org.json.JSONArray;
import org.json.JSONObject;

import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.ZonedDateTime;

@Keep
public class ZakernyBootReceiver extends BroadcastReceiver {
    private static final String TAG = "ZakernyBootReceiver";
    private static final String PREFERENCES_NAME = "notification_plugin_cache";
    private static final String SCHEDULED_NOTIFICATIONS = "scheduled_notifications";

    @Override
    public void onReceive(final Context context, Intent intent) {
        if (context == null || intent == null) return;
        String action = intent.getAction();
        if (action == null) return;

        if (action.equals(Intent.ACTION_BOOT_COMPLETED)
                || action.equals(Intent.ACTION_MY_PACKAGE_REPLACED)
                || action.equals("android.intent.action.QUICKBOOT_POWERON")
                || action.equals("com.htc.intent.action.QUICKBOOT_POWERON")) {
            try {
                // 1. Purge all past-due notifications from cache before rescheduling
                filterOutPastNotifications(context);

                // 2. Reschedule only valid future notifications with AlarmManager
                FlutterLocalNotificationsPlugin.rescheduleNotifications(context);
            } catch (Throwable t) {
                Log.e(TAG, "Error in ZakernyBootReceiver: " + t.getMessage(), t);
                // Fallback via reflection if direct package-private call is restricted
                try {
                    java.lang.reflect.Method method = FlutterLocalNotificationsPlugin.class
                            .getDeclaredMethod("rescheduleNotifications", Context.class);
                    method.setAccessible(true);
                    method.invoke(null, context);
                } catch (Throwable inner) {
                    Log.e(TAG, "Reflection fallback failed: " + inner.getMessage(), inner);
                }
            }
        }
    }

    private void filterOutPastNotifications(Context context) {
        try {
            SharedPreferences prefs = context.getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE);
            String jsonString = prefs.getString(SCHEDULED_NOTIFICATIONS, null);
            if (jsonString == null || jsonString.isEmpty()) {
                return;
            }

            JSONArray originalArray = new JSONArray(jsonString);
            JSONArray filteredArray = new JSONArray();
            long nowMillis = System.currentTimeMillis();

            for (int i = 0; i < originalArray.length(); i++) {
                JSONObject item = originalArray.getJSONObject(i);
                boolean isExpired = false;

                // Check whether it's a recurring/repeating notification
                boolean hasRepeat = item.has("repeatInterval")
                        || item.has("repeatIntervalMilliseconds")
                        || item.has("matchDateTimeComponents")
                        || item.has("scheduledNotificationRepeatFrequency");

                if (!hasRepeat) {
                    if (item.has("scheduledDateTime") && !item.isNull("scheduledDateTime")) {
                        try {
                            String scheduledDateTimeStr = item.getString("scheduledDateTime");
                            String timeZoneName = item.has("timeZoneName") && !item.isNull("timeZoneName")
                                    ? item.getString("timeZoneName")
                                    : ZoneId.systemDefault().getId();
                            ZoneId zoneId;
                            try {
                                zoneId = ZoneId.of(timeZoneName);
                            } catch (Exception ze) {
                                zoneId = ZoneId.systemDefault();
                            }
                            LocalDateTime ldt = LocalDateTime.parse(scheduledDateTimeStr);
                            long epochMilli = ZonedDateTime.of(ldt, zoneId).toInstant().toEpochMilli();

                            // If scheduled time has already elapsed, drop it!
                            if (epochMilli <= nowMillis) {
                                isExpired = true;
                            }
                        } catch (Exception e) {
                            Log.w(TAG, "Could not parse scheduledDateTime: " + e.getMessage());
                        }
                    } else if (item.has("millisecondsSinceEpoch") && !item.isNull("millisecondsSinceEpoch")) {
                        long epochMilli = item.getLong("millisecondsSinceEpoch");
                        if (epochMilli <= nowMillis) {
                            isExpired = true;
                        }
                    }
                }

                if (!isExpired) {
                    filteredArray.put(item);
                }
            }

            prefs.edit().putString(SCHEDULED_NOTIFICATIONS, filteredArray.toString()).apply();
            Log.d(TAG, "Boot cleanup: kept " + filteredArray.length() + " of " + originalArray.length() + " notifications.");
        } catch (Exception e) {
            Log.e(TAG, "Error filtering past notifications: " + e.getMessage(), e);
        }
    }
}

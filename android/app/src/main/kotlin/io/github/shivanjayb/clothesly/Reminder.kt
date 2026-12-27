package io.github.shivanjayb.clothesly

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar

/**
 * The morning reminder: one alarm at a time, set again each time it rings and
 * whenever Android has dropped it (a restart) or moved it (the clock or time zone).
 * The alarm is not an exact one, so it needs no permission and may ring some
 * minutes late.
 */
class Reminder : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == RING && time(context) != null) show(context)
        schedule(context)
    }

    companion object {
        const val RING = "io.github.shivanjayb.clothesly.RING"
        const val OPEN_TODAY = "io.github.shivanjayb.clothesly.OPEN_TODAY"
        private const val CHANNEL = "morning"
        private const val MINUTES = "minutes"
        private const val DAY = 24 * 60

        private fun saved(context: Context) = context.getSharedPreferences("reminder", Context.MODE_PRIVATE)
        private fun notifications(context: Context) = context.getSystemService(NotificationManager::class.java)

        /** Minutes after midnight, or null while the reminder is off. */
        fun time(context: Context): Int? = saved(context).getInt(MINUTES, -1).takeIf { it in 0 until DAY }

        fun turnOn(context: Context, minutes: Int) {
            saved(context).edit().putInt(MINUTES, minutes).commit()
            schedule(context)
        }

        fun turnOff(context: Context) {
            saved(context).edit().remove(MINUTES).commit()
            schedule(context)
            notifications(context).cancel(CHANNEL, 0)
        }

        /** The next time a clock on the wall shows [minutes], always after [now]. */
        fun next(now: Calendar, minutes: Int): Calendar {
            fun on(day: Int) = (now.clone() as Calendar).apply {
                add(Calendar.DAY_OF_YEAR, day)
                set(Calendar.HOUR_OF_DAY, minutes / 60)
                set(Calendar.MINUTE, minutes % 60)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            return on(0).takeIf { it.after(now) } ?: on(1)
        }

        /** Sets the alarm for the next morning, or takes it away when the reminder is off. */
        fun schedule(context: Context) {
            val alarms = context.getSystemService(AlarmManager::class.java)
            val ring = PendingIntent.getBroadcast(
                context, 0, Intent(context, Reminder::class.java).setAction(RING),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val minutes = time(context) ?: return alarms.cancel(ring)
            // "While idle", or a phone that slept all night would wait until it is picked up.
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next(Calendar.getInstance(), minutes).timeInMillis, ring)
        }

        /** Whether Android would show the reminder: allowed for the app, and not muted by its own switch. */
        fun allowed(context: Context): Boolean {
            val notifications = notifications(context)
            if (!notifications.areNotificationsEnabled()) return false
            return Build.VERSION.SDK_INT < 26 ||
                notifications.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
        }

        private fun show(context: Context) {
            if (!allowed(context)) return
            val open = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return
            val tap = PendingIntent.getActivity(
                // Without this a camera or sign-in page left open would get a second copy of the app on top.
                context, 0, open.setAction(OPEN_TODAY).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                notifications(context).createNotificationChannel(
                    NotificationChannel(CHANNEL, "Morning reminder", NotificationManager.IMPORTANCE_DEFAULT),
                )
                Notification.Builder(context, CHANNEL)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            notifications(context).notify(
                CHANNEL, 0, // the same place every day, so mornings never pile up
                builder.setSmallIcon(R.drawable.ic_notification)
                    .setColor(context.getColor(R.color.accent))
                    .setContentTitle("Today’s outfit is ready")
                    .setContentText("Tap to see what to wear.")
                    .setCategory(Notification.CATEGORY_REMINDER)
                    .setContentIntent(tap)
                    .setAutoCancel(true)
                    .build(),
            )
        }
    }
}

/** What `lib/services/reminder.dart` asks of Android. */
class ReminderChannel(private val activity: Activity, private val channel: MethodChannel) : MethodChannel.MethodCallHandler {
    private var asking: (() -> Unit)? = null
    private var tapped = tapped(activity.intent)

    init {
        channel.setMethodCallHandler(this)
        Reminder.schedule(activity) // Android drops alarms when someone force stops an app
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(mapOf("minutes" to Reminder.time(activity), "allowed" to Reminder.allowed(activity)))
            "turnOn" -> ask {
                val allowed = Reminder.allowed(activity)
                if (allowed) Reminder.turnOn(activity, call.arguments as Int)
                result.success(allowed)
            }
            "turnOff" -> {
                Reminder.turnOff(activity)
                result.success(null)
            }
            "openSettings" -> {
                openSettings()
                result.success(null)
            }
            "wasTapped" -> {
                result.success(tapped)
                tapped = false
            }
            else -> result.notImplemented()
        }
    }

    /** Runs [then] once the person has answered, at once when there is nothing to ask. */
    private fun ask(then: () -> Unit) {
        if (Build.VERSION.SDK_INT < 33 ||
            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            return then()
        }
        asking?.invoke()
        asking = then
        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST)
    }

    fun onAnswer(request: Int) {
        if (request != REQUEST) return
        asking?.invoke()
        asking = null
    }

    fun onIntent(intent: Intent) {
        if (tapped(intent)) channel.invokeMethod("tapped", null)
    }

    /** Reopening from the recent apps list repeats the old intent; that is not a tap on the reminder. */
    private fun tapped(intent: Intent?) = intent?.action == Reminder.OPEN_TODAY &&
        intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0

    private fun openSettings() {
        val settings = if (Build.VERSION.SDK_INT >= 26) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", activity.packageName, null))
        }
        activity.startActivity(settings)
    }

    companion object {
        const val CHANNEL = "clothesly/reminder"
        private const val REQUEST = 7301
    }
}

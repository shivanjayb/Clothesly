package io.github.shivanjayb.clothesly

import android.Manifest
import android.app.AlarmManager
import android.app.Application
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.util.Calendar
import java.util.TimeZone

/** The app's own alarms and notifications, on a pretend phone. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [24, 36], application = Application::class)
class ReminderTest {
    private val phone: Application = RuntimeEnvironment.getApplication()
    private val alarms = shadowOf(phone.getSystemService(Context.ALARM_SERVICE) as AlarmManager)
    private val notifications = phone.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    private fun receive(action: String) = Reminder().onReceive(phone, Intent(action))
    private fun shown() = shadowOf(notifications).allNotifications

    @Before
    fun allow() {
        shadowOf(phone).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        shadowOf(notifications).setNotificationsEnabled(true)
    }

    @Test
    fun `off by default, and stays off after a restart`() {
        receive(Intent.ACTION_BOOT_COMPLETED)
        receive(Reminder.RING)
        assertTrue(alarms.scheduledAlarms.isEmpty())
        assertTrue(shown().isEmpty())
    }

    @Test
    fun `rings at the time picked, without an exact alarm`() {
        Reminder.turnOn(phone, 7 * 60 + 15)
        val alarm = alarms.scheduledAlarms.single()
        val at = Calendar.getInstance().apply { timeInMillis = alarm.triggerAtTime }
        assertEquals(7 to 15, at.get(Calendar.HOUR_OF_DAY) to at.get(Calendar.MINUTE))
        assertTrue(alarm.triggerAtTime > System.currentTimeMillis())
        assertTrue(alarm.isAllowWhileIdle)
        val asked = phone.packageManager.getPackageInfo(phone.packageName, android.content.pm.PackageManager.GET_PERMISSIONS)
        assertTrue(asked.requestedPermissions!!.none { "EXACT_ALARM" in it })
    }

    @Test
    fun `picking another time moves the one alarm`() {
        Reminder.turnOn(phone, 7 * 60)
        Reminder.turnOn(phone, 8 * 60)
        val at = Calendar.getInstance().apply { timeInMillis = alarms.scheduledAlarms.single().triggerAtTime }
        assertEquals(8, at.get(Calendar.HOUR_OF_DAY))
    }

    @Test
    fun `comes back after a restart, an update and a new time zone`() {
        Reminder.turnOn(phone, 7 * 60)
        for (action in listOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED, Intent.ACTION_TIMEZONE_CHANGED)) {
            alarms.scheduledAlarms.clear()
            // Sent the way Android sends it, so the manifest has to be right as well.
            val found = phone.packageManager.queryBroadcastReceivers(Intent(action).setPackage(phone.packageName), 0)
            assertTrue(action, found.any { it.activityInfo.name == Reminder::class.java.name })
            receive(action)
            assertEquals(action, 1, alarms.scheduledAlarms.size)
        }
        assertTrue(shown().isEmpty())
    }

    @Test
    fun `shows one notification that opens Today, and sets the next alarm`() {
        Reminder.turnOn(phone, 7 * 60)
        receive(Reminder.RING)
        receive(Reminder.RING)
        val shown = shown().single()
        assertEquals("Today’s outfit is ready", shadowOf(shown).contentTitle)
        val tap = shadowOf(shown.contentIntent).savedIntent
        assertEquals(Reminder.OPEN_TODAY, tap.action)
        assertEquals(MainActivity::class.java.name, tap.component?.className)
        // Back to the app that is open, not a second one over the camera page it left open.
        assertTrue(tap.flags and Intent.FLAG_ACTIVITY_CLEAR_TOP != 0)
        assertEquals(1, alarms.scheduledAlarms.size)
    }

    @Test
    fun `turning it off takes the alarm and the notification away`() {
        Reminder.turnOn(phone, 7 * 60)
        receive(Reminder.RING)
        Reminder.turnOff(phone)
        assertTrue(alarms.scheduledAlarms.isEmpty())
        assertTrue(shown().isEmpty())
        assertNull(Reminder.time(phone))
    }

    @Test
    fun `stays quiet when notifications are off in the phone's settings`() {
        Reminder.turnOn(phone, 7 * 60)
        shadowOf(notifications).setNotificationsEnabled(false)
        assertFalse(Reminder.allowed(phone))
        receive(Reminder.RING)
        assertTrue(shown().isEmpty())
    }

    @Test
    fun `keeps the same time on the clock when the clocks change`() {
        val zone = TimeZone.getTimeZone("America/New_York")
        fun at(month: Int, day: Int, hour: Int, minute: Int) =
            Calendar.getInstance(zone).apply { clear(); set(2027, month, day, hour, minute) }
        // Clocks go forward on March 14 and back on November 7.
        assertEquals(at(Calendar.MARCH, 14, 7, 30).time, Reminder.next(at(Calendar.MARCH, 13, 8, 0), 450).time)
        assertEquals(at(Calendar.NOVEMBER, 7, 7, 30).time, Reminder.next(at(Calendar.NOVEMBER, 6, 8, 0), 450).time)
        // At the very minute, the next one is tomorrow's.
        assertEquals(at(Calendar.MAY, 2, 7, 30).time, Reminder.next(at(Calendar.MAY, 1, 7, 30), 450).time)
        assertEquals(at(Calendar.MAY, 1, 7, 30).time, Reminder.next(at(Calendar.MAY, 1, 7, 29), 450).time)
    }
}

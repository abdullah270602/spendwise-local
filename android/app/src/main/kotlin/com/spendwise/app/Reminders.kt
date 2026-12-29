package com.spendwise.app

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
import android.os.Build
import android.os.Bundle
import java.util.Calendar
import org.json.JSONArray
import org.json.JSONObject

/**
 * The only notification this app ever sends: on the morning a payment is due
 * that its owner makes by hand, and only where they asked for it.
 *
 * The ledger is encrypted and closed while the app is, so what is needed is
 * handed over beforehand and nothing more: for each one, the words to show,
 * the key that opens it and the next few days it is due. That is encrypted
 * here with the key the captured alerts are.
 *
 * The app hands the list over again whenever anything changes, so one that is
 * paid, moved to Automatic, cancelled or erased is simply no longer on it.
 */
internal object Reminders {
    private const val PREFERENCES = "spendwise_reminders"
    private const val KEY_LIST = "list"
    private const val KEY_SHOWN = "shown"
    private const val CHANNEL = "payments_due"
    private const val HOUR = 9

    private class Reminder(
        val key: String,
        val title: String,
        val text: String,
        val days: List<String>,
    ) {
        /** Stable for one key, so asking again replaces rather than adds. */
        val id: Int get() = key.hashCode()
    }

    @Synchronized
    fun publish(context: Context, list: String) {
        val before = stored(context)
        val items = parse(list)
        val today = day(Calendar.getInstance())
        val shown = shown(context)
        for (old in before) {
            // Paid, or no longer asked for: what is on the screen goes too.
            if (old.key in shown && items.none { it.key == old.key && today in it.days }) {
                manager(context).cancel(old.id)
            }
        }
        if (items.isEmpty()) {
            preferences(context).edit().clear().commit()
            schedule(context, items, shown)
            return
        }
        for (item in items) {
            // Switched on later in the day itself: that morning has been.
            if (today in item.days && isPast(nine(today)) && before.none { it.key == item.key }) {
                shown[item.key] = today
            }
        }
        save(context, list, shown)
        schedule(context, items, shown)
    }

    /** At nine, after a restart or an update, and when the clock is moved. */
    @Synchronized
    fun wake(context: Context) {
        val items = stored(context)
        val today = day(Calendar.getInstance())
        val shown = shown(context)
        if (isPast(nine(today))) {
            for (item in items) {
                if (today !in item.days || shown[item.key] == today) continue
                shown[item.key] = today
                if (allowed(context)) show(context, item)
            }
            saveShown(context, shown)
        }
        schedule(context, items, shown)
    }

    @Synchronized
    fun clear(context: Context) = publish(context, "[]")

    fun allowed(context: Context): Boolean {
        val granted = Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        val manager = manager(context)
        val silenced = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            manager.getNotificationChannel(CHANNEL)?.importance ==
            NotificationManager.IMPORTANCE_NONE
        return granted && manager.areNotificationsEnabled() && !silenced
    }

    private fun show(context: Context, item: Reminder) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager(context).createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    context.getString(R.string.reminder_channel),
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
        }
        val open = PendingIntent.getActivity(
            context,
            item.id,
            Intent(context, ReminderTapActivity::class.java)
                .putExtra(ReminderTapActivity.KEY, item.key),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        fun base() = builder(context)
            .setSmallIcon(R.drawable.spendwise_notification)
            .setContentIntent(open)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_REMINDER)
            .apply {
                // "Today" is over at midnight, and so is this.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    setTimeoutAfter(untilMidnight())
                }
            }
        manager(context).notify(
            item.id,
            base()
                .setContentTitle(item.title)
                .setContentText(item.text)
                // What the lock screen says in its place.
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(
                    base()
                        .setContentTitle(context.getString(R.string.reminder_locked))
                        .setVisibility(Notification.VISIBILITY_PUBLIC)
                        .build(),
                )
                .build(),
        )
    }

    private fun builder(context: Context): Notification.Builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

    /**
     * One alarm, for the next morning there is something to say. Inexact, so
     * it needs no permission; the phone may hold it back a little.
     */
    private fun schedule(context: Context, items: List<Reminder>, shown: Map<String, String>) {
        val today = day(Calendar.getInstance())
        val next = items
            .flatMap { item ->
                item.days.filter { it > today || (it == today && shown[item.key] != today) }
            }
            .minOrNull()
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val wake = PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, ReminderReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        if (next == null) {
            alarms.cancel(wake)
        } else {
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, nine(next).timeInMillis, wake)
        }
    }

    // Days are kept as "2027-01-05", which sorts as it reads and does not move
    // when the phone changes time zone.

    private fun day(at: Calendar): String = String.format(
        java.util.Locale.ROOT,
        "%04d-%02d-%02d",
        at.get(Calendar.YEAR),
        at.get(Calendar.MONTH) + 1,
        at.get(Calendar.DAY_OF_MONTH),
    )

    private fun nine(day: String): Calendar {
        val (year, month, date) = day.split('-').map(String::toInt)
        return Calendar.getInstance().apply {
            clear()
            set(year, month - 1, date, HOUR, 0)
        }
    }

    private fun untilMidnight(): Long {
        val midnight = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_MONTH, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
        }
        return midnight.timeInMillis - System.currentTimeMillis()
    }

    private fun isPast(at: Calendar) = at.timeInMillis <= System.currentTimeMillis()

    // Anything that cannot be read counts as nothing: the app hands the whole
    // list over again the next time it is opened.

    private val written = Regex("""\d{4}-\d{2}-\d{2}""")

    private fun parse(list: String): List<Reminder> = runCatching {
        val array = JSONArray(list)
        List(array.length()) { i ->
            val item = array.getJSONObject(i)
            val days = item.getJSONArray("days")
            Reminder(
                key = item.getString("key"),
                title = item.getString("title"),
                text = item.getString("text"),
                days = List(days.length(), days::getString).filter(written::matches),
            )
        }
    }.getOrDefault(emptyList())

    private fun stored(context: Context): List<Reminder> =
        read(context, KEY_LIST)?.let(::parse).orEmpty()

    private fun shown(context: Context): MutableMap<String, String> = runCatching {
        val all = JSONObject(read(context, KEY_SHOWN) ?: "{}")
        all.keys().asSequence().associateWith(all::getString).toMutableMap()
    }.getOrDefault(mutableMapOf())

    private fun read(context: Context, key: String): String? = runCatching {
        NotificationFieldCipher.decrypt(preferences(context).getString(key, null))
    }.getOrNull()

    private fun save(context: Context, list: String, shown: Map<String, String>) {
        preferences(context).edit()
            .putString(KEY_LIST, NotificationFieldCipher.encrypt(list))
            .putString(KEY_SHOWN, encoded(shown))
            .commit()
    }

    private fun saveShown(context: Context, shown: Map<String, String>) {
        preferences(context).edit().putString(KEY_SHOWN, encoded(shown)).commit()
    }

    private fun encoded(shown: Map<String, String>) =
        NotificationFieldCipher.encrypt(JSONObject(shown).toString())

    private fun preferences(context: Context) =
        context.applicationContext.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    private fun manager(context: Context) =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
}

/** The alarm, and everything that makes Android forget one. */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) = Reminders.wake(context)
}

/** Opens the subscription a reminder was about. Only this app can start it. */
class ReminderTapActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Incoming.hold(text = null, subscription = intent?.getStringExtra(KEY))
        openSpendWise()
    }

    companion object {
        const val KEY = "subscription"
    }
}

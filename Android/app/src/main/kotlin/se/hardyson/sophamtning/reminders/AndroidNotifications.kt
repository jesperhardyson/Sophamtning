package se.hardyson.sophamtning.reminders

import android.annotation.SuppressLint
import android.app.Notification
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.net.toUri
import java.time.Duration
import java.time.Instant
import kotlin.coroutines.cancellation.CancellationException
import se.hardyson.sophamtning.R
import se.hardyson.sophamtning.core.dates.StockholmClock
import se.hardyson.sophamtning.core.reminders.NotificationAuthorization
import se.hardyson.sophamtning.core.reminders.NotificationScheduling
import se.hardyson.sophamtning.core.reminders.PendingNotification
import se.hardyson.sophamtning.core.reminders.PlacedOutNotification
import se.hardyson.sophamtning.core.reminders.PlannedNotification
import se.hardyson.sophamtning.core.storage.LocalStore

/**
 * Påminnelserna som alarm och notiser, som `NotificationScheduler` på iOS. Varje notis får ett alarm vid sin tid, och det
 * som är schemalagt sparas i [ScheduledReminders]. När alarmet går visar [ReminderAlarmReceiver] notisen med knappen
 * **Utställt**, om appen får visa notiser då.
 */
class AndroidNotifications(
    private val context: Context,
    private val store: LocalStore,
    private val permission: NotificationPermission,
    private val clock: () -> Instant = Instant::now,
) : NotificationScheduling {
    private val scheduled = ScheduledReminders(store)

    override suspend fun authorization(): NotificationAuthorization = permission.authorization()

    override suspend fun requestAuthorization(): Boolean = permission.request()

    /**
     * Det som väntar på sitt alarm. En post vars tid har passerat, men vars alarm inte har gått än, visas först, som om
     * alarmet hade gått. Ett inexakt alarm kan komma upp till en timme sent, och planeringen räknar med att det som passerat
     * redan har visats. Annars skulle den ta bort påminnelsen innan den hann visas.
     */
    override suspend fun pending(): List<PendingNotification> {
        deliverOverdue(context, store, clock(), missedLimit = null)
        return scheduled.read().notifications.map { PendingNotification(it.identifier, it.fireDate, it.body) }
    }

    override suspend fun schedule(notifications: List<PlannedNotification>): List<String> {
        val set = mutableListOf<PlannedNotification>()
        val failed = mutableListOf<String>()
        for (notification in notifications) {
            try {
                Alarms.set(context, notification.fireDate, alarmIntent(context, notification.identifier))
                set += notification
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                failed += notification.identifier
            }
        }
        val ids = set.map { it.identifier }.toSet()
        try {
            scheduled.update { file -> file.copy(notifications = file.notifications.filter { it.identifier !in ids } + set.map(ScheduledNotification::from)) }
        } catch (_: Exception) {
            // Utan sparad post visas notisen inte när alarmet går, så alarmet tas bort och notisen räknas som misslyckad.
            for (notification in set) Alarms.cancel(context, alarmIntent(context, notification.identifier))
            return failed + ids
        }
        return failed
    }

    override suspend fun cancel(identifiers: List<String>) {
        val manager = NotificationManagerCompat.from(context)
        for (id in identifiers) {
            Alarms.cancel(context, alarmIntent(context, id))
            manager.cancel(id, notificationId(id))
        }
        try {
            scheduled.update { file -> file.copy(notifications = file.notifications.filter { it.identifier !in identifiers }) }
        } catch (_: Exception) {
            // Alarmen är borta, så en kvarglömd post visar ingen notis. Nästa planering rättar filen.
        }
    }

    /**
     * Ett meddelande från källan, direkt. Det visas bara när användaren själv har valt notiser, så att appen inte skickar
     * notiser på Android 12 till någon som aldrig har slagit på något.
     */
    override suspend fun deliverNow(identifier: String, title: String, body: String) {
        if (!permission.userHasChosen()) return
        val notification = NotificationCompat.Builder(context, NotificationChannels.SOURCE_MESSAGES)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setContentIntent(openApp(context))
            .setAutoCancel(true)
            .build()
        post(context, identifier, notification)
    }

    companion object {
        /** Alarmet för notisen. Adressen i `data` gör varje notis till ett eget alarm, oavsett heltals-id. */
        internal fun alarmIntent(context: Context, identifier: String): PendingIntent {
            val intent = Intent(context, ReminderAlarmReceiver::class.java)
                .setAction(ReminderAlarmReceiver.ACTION_SHOW)
                .setData("sophamtning://paminnelse/${android.net.Uri.encode(identifier)}".toUri())
                .putExtra(ReminderAlarmReceiver.EXTRA_IDENTIFIER, identifier)
            return PendingIntent.getBroadcast(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        /** Öppnar appen när notisen trycks. */
        internal fun openApp(context: Context): PendingIntent? {
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return null
            return PendingIntent.getActivity(context, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        /**
         * Alarmet har gått: posten tas bort och notisen visas, om appen får visa notiser. Finns ingen post är notisen
         * borttagen under tiden, och då visas inget.
         */
        internal fun showDue(context: Context, store: LocalStore, identifier: String) {
            var due: ScheduledNotification? = null
            try {
                ScheduledReminders(store).update { file ->
                    due = file.notifications.firstOrNull { it.identifier == identifier }
                    file.copy(notifications = file.notifications.filter { it.identifier != identifier })
                }
            } catch (_: Exception) {
                due = ScheduledReminders(store).read().notifications.firstOrNull { it.identifier == identifier }
            }
            val entry = due ?: return
            post(context, identifier, reminder(context, entry))
        }

        /** Påminnelsen med knappen **Utställt**, som markerar tömningen utan att appen öppnas. */
        private fun reminder(context: Context, entry: ScheduledNotification): Notification {
            val info = PlacedOutNotification.userInfo(entry.key, entry.pickupDate)
            val placedOut = Intent(context, ReminderAlarmReceiver::class.java)
                .setAction(ReminderAlarmReceiver.ACTION_PLACED_OUT)
                .setData("sophamtning://utstallt/${android.net.Uri.encode(entry.identifier)}".toUri())
            info.forEach { (key, value) -> placedOut.putExtra(key, value) }
            val action = PendingIntent.getBroadcast(context, 0, placedOut, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            return NotificationCompat.Builder(context, NotificationChannels.REMINDERS)
                .setSmallIcon(R.drawable.ic_notification)
                .setContentTitle(entry.title)
                .setContentText(entry.body)
                .setStyle(NotificationCompat.BigTextStyle().bigText(entry.body))
                .setCategory(NotificationCompat.CATEGORY_REMINDER)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setWhen(entry.fireAt)
                .setShowWhen(true)
                .setContentIntent(openApp(context))
                .setAutoCancel(true)
                .addAction(0, PlacedOutNotification.ACTION_TITLE, action)
                .build()
        }

        /** Visar notisen med identifieraren som tagg, om appen får visa notiser. Annars visas inget. */
        @SuppressLint("MissingPermission") // Tillståndet kontrolleras i canNotify.
        internal fun post(context: Context, identifier: String, notification: Notification) {
            if (!NotificationPermission.canNotify(context)) return
            try {
                NotificationManagerCompat.from(context).notify(identifier, notificationId(identifier), notification)
            } catch (_: SecurityException) {
                // Tillståndet drogs tillbaka mellan kontrollen och notisen.
            }
        }

        /** Hur sen en påminnelse som missades medan telefonen var avstängd får vara och ändå visas. */
        val MISSED_LIMIT: Duration = Duration.ofHours(2)

        /**
         * Lägger in alarmen igen från filen, utan nät. Systemet kan ha glömt alarmen utan att säga till, till exempel efter
         * tvångsstopp. En påminnelse vars tid har passerat visas direkt, om tömningen inte har passerat i Stockholm.
         *
         * [missedLimit] gäller efter omstart, ändrad tid eller tidszon och en appuppdatering: då missades påminnelsen medan
         * telefonen var avstängd, och den visas bara om den är högst så sen. När appen startar är den `null`, eftersom
         * processen då ofta startas av ett alarm som har försenats, och då visas påminnelsen hur sen den än är.
         */
        fun rescheduleAll(context: Context, store: LocalStore, now: Instant = Instant.now(), missedLimit: Duration? = MISSED_LIMIT) {
            deliverOverdue(context, store, now, missedLimit)
            for (entry in ScheduledReminders(store).read().notifications) {
                try {
                    Alarms.set(context, entry.fireDate, alarmIntent(context, entry.identifier))
                } catch (_: Exception) {
                    // Nästa planering lägger in den igen.
                }
            }
        }

        /**
         * Visar de påminnelser vars tid har passerat och tar bort dem ur filen, med sina alarm. En påminnelse visas bara om
         * tömningen inte har passerat i Stockholm, och om den inte är senare än [missedLimit].
         */
        private fun deliverOverdue(context: Context, store: LocalStore, now: Instant, missedLimit: Duration?) {
            val scheduled = ScheduledReminders(store)
            val past = scheduled.read().notifications.filter { it.fireDate <= now }
            if (past.isEmpty()) return
            val gone = past.map { it.identifier }.toSet()
            try {
                scheduled.update { it.copy(notifications = it.notifications.filter { n -> n.identifier !in gone }) }
            } catch (_: Exception) {
                // Posterna är kvar, så alarmet eller nästa start visar dem. Inget visas nu, så att de inte visas två gånger.
                return
            }
            val today = StockholmClock.today(now)
            for (entry in past) {
                Alarms.cancel(context, alarmIntent(context, entry.identifier))
                val inTime = missedLimit == null || entry.fireDate >= now.minus(missedLimit)
                if (inTime && entry.pickupDate >= today) post(context, entry.identifier, reminder(context, entry))
            }
        }
    }
}

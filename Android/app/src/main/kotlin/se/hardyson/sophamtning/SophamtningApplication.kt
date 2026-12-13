package se.hardyson.sophamtning

import androidx.annotation.VisibleForTesting
import android.app.Application
import android.content.Context
import io.ktor.client.engine.okhttp.OkHttp
import java.io.File
import java.time.Instant
import android.util.Log
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.plus
import se.hardyson.sophamtning.core.app.AppModel
import se.hardyson.sophamtning.background.RefreshWorker
import se.hardyson.sophamtning.core.api.SoporClient
import se.hardyson.sophamtning.core.kommun.PlaceIndex
import se.hardyson.sophamtning.core.storage.LocalStore
import se.hardyson.sophamtning.reminders.AndroidLiveUpdates
import se.hardyson.sophamtning.reminders.AndroidNotifications
import se.hardyson.sophamtning.reminders.NotificationChannels
import se.hardyson.sophamtning.reminders.NotificationPermission
import se.hardyson.sophamtning.shortcuts.AppShortcuts
import se.hardyson.sophamtning.widget.WidgetUpdates

/** Skapar nätet, lagringen och appens tillstånd en gång för hela processen. */
class SophamtningApplication : Application() {
    /** Sätts i `onCreate`. Testerna som startar `MainActivity` sätter sina egna innan aktiviteten skapas. */
    @set:VisibleForTesting
    lateinit var dependencies: AppDependencies

    override fun onCreate() {
        super.onCreate()
        val api = SoporClient(OkHttp.create(), BuildConfig.VERSION_NAME)
        val clock = { Instant.now() }
        val store = LocalStore(storeDirectory(this))
        NotificationChannels.create(this)
        // Systemet kan ha glömt alarmen utan att säga till: efter tvångsstopp, eller när exakta alarm drogs in. Processen kan
        // också ha startats av ett försenat alarm, eller av att en Live Update sveptes bort. Det som visas efter en omstart
        // sköter RescheduleReceiver.
        runCatching { AndroidNotifications.rescheduleAll(this, store, missedLimit = null) }
        runCatching { AndroidLiveUpdates.rescheduleAll(this, store, reshowStarted = false) }
        val permission = NotificationPermission(this)
        val model = AppModel(
            api = api,
            store = store,
            notifications = AndroidNotifications(this, store, permission),
            liveActivities = AndroidLiveUpdates(this, store),
            clock = clock,
            // Ett fel i en planering loggas och kraschar inte appen, som kan köras utan att synas, från ett alarm eller en
            // mottagare. Nästa planering försöker igen.
            scope = MainScope() + CoroutineExceptionHandler { _, error -> Log.w("Sophamtning", "Planeringen misslyckades", error) },
            appVersion = "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
        )
        dependencies = AppDependencies(
            model,
            api,
            clock,
            placeIndex = { runCatching { PlaceIndex.load() }.getOrNull() },
            // Nyheterna följer med appen, så sidan fungerar utan nät och stämmer med versionen som är installerad.
            changelog = { runCatching { assets.open("CHANGELOG.md").bufferedReader().use { it.readText() } }.getOrNull() },
            notificationPermission = permission,
        )
        scheduleBackgroundRefresh()
        // Systemet tar bort alarmen vid tvångsstopp. Widgetarnas midnatt läggs in igen varje gång processen startar, av
        // appen, ett alarm eller bakgrundshämtningen. Utan widget görs inget.
        runCatching { WidgetUpdates.armMidnight(this) }
        // Widgetarna ritas om när det de visar ändras, och förhandsvisningen läggs in i widgetgalleriet.
        WidgetUpdates.observe(model, this, widgetScope)
        WidgetUpdates.publishPreview(this, widgetScope, BuildConfig.VERSION_CODE)
        // Genvägen på appikonen följer huvudadressen.
        AppShortcuts.observe(model, this, widgetScope)
    }

    /** Omritningen av widgetarna, som pågår så länge processen lever. Ett fel loggas och kraschar inte appen. */
    private val widgetScope = MainScope() + CoroutineExceptionHandler { _, error -> Log.w("Sophamtning", "Widgetarna kunde inte ritas om", error) }

    /**
     * Lägger in bakgrundshämtningen. WorkManager startas av appens startprovider innan `onCreate`, och utan den, som i
     * Robolectric-testerna, finns ingen bakgrundshämtning att lägga in.
     */
    private fun scheduleBackgroundRefresh() {
        try {
            RefreshWorker.schedule(this)
        } catch (_: IllegalStateException) {
        }
    }

    companion object {
        /** Katalogen för `LocalStore`, där också det schemalagda sparas. */
        fun storeDirectory(context: Context): File = File(context.filesDir, "Sophamtning")
    }
}

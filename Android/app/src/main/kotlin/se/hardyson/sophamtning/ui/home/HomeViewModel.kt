package se.hardyson.sophamtning.ui.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.navigation3.runtime.NavKey
import java.time.Instant
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import se.hardyson.sophamtning.AppDependencies
import se.hardyson.sophamtning.core.app.AppState
import se.hardyson.sophamtning.core.app.visibleAreaChanges
import se.hardyson.sophamtning.core.app.visibleSourceMessages
import se.hardyson.sophamtning.core.dates.StockholmClock
import se.hardyson.sophamtning.core.home.HomeContent
import se.hardyson.sophamtning.core.messages.ActiveSourceMessage
import se.hardyson.sophamtning.core.messages.AreaChangeCard
import se.hardyson.sophamtning.core.messages.AreaChanges
import se.hardyson.sophamtning.core.reminders.PermissionResult
import se.hardyson.sophamtning.core.storage.AddressKey
import se.hardyson.sophamtning.navigation.AreaPicker
import se.hardyson.sophamtning.navigation.ReselectArea

/**
 * Hemskärmen, som HomeView.swift. Allt räknas från appens tillstånd och tiden [now], som räknas om när skärmen visas
 * och varje minut medan den syns, så att "i dag" och "i morgon" stämmer efter midnatt.
 */
class HomeViewModel(private val dependencies: AppDependencies) : ViewModel() {
    data class Ui(
        val state: AppState,
        val content: HomeContent,
        val messages: List<ActiveSourceMessage>,
        val areaChanges: List<AreaChangeCard>,
        val showsReminderOffer: Boolean,
        val now: Instant,
    )

    private val model = dependencies.model
    private val now = MutableStateFlow(dependencies.clock())

    val ui: StateFlow<Ui> = combine(model.state, now, ::make).stateIn(viewModelScope, SharingStarted.Eagerly, make(model.state.value, now.value))

    private fun make(state: AppState, now: Instant) = Ui(
        state = state,
        content = state.homeContent(now),
        messages = state.visibleSourceMessages(StockholmClock.today(now)),
        areaChanges = state.visibleAreaChanges(StockholmClock.today(now)),
        showsReminderOffer = state.showsReminderOffer(now),
        now = now,
    )

    /** Läser klockan igen. */
    fun tick() {
        now.value = dependencies.clock()
    }

    /** Ställer ut kärlen för nästa tömning, och svarar med om det gick. */
    fun placeOut(entry: HomeContent.Entry, onDone: (Boolean) -> Unit = {}) {
        val pickup = (entry.status as? HomeContent.Status.Upcoming)?.pickup ?: return
        viewModelScope.launch {
            model.clearStorageError()
            model.markPlacedOut(entry.key, pickup.date)
            onDone(model.state.value.lastStorageError == null)
        }
    }

    fun undoPlaceOut(entry: HomeContent.Entry) {
        val pickup = (entry.status as? HomeContent.Status.Upcoming)?.pickup ?: return
        viewModelScope.launch {
            model.clearStorageError()
            model.undoPlacedOut(entry.key, pickup.date)
        }
    }

    fun remove(key: AddressKey) {
        model.clearStorageError()
        model.remove(key)
    }

    fun setPrimary(key: AddressKey) {
        model.clearStorageError()
        model.setPrimary(key)
    }

    /** Påminn mig i snabbmenyn, som reglaget i adressvyn. [onDenied] körs när systemet nekar notiser. */
    fun setNotifications(on: Boolean, key: AddressKey, onDenied: () -> Unit) {
        model.clearStorageError()
        viewModelScope.launch {
            if (model.setNotifications(on, key) == PermissionResult.Denied) onDenied()
        }
    }

    /** Live Update är en notis på Android, så frågan om notiser ställs när den slås på och tillståndet inte är avgjort. */
    fun setLiveActivity(on: Boolean) {
        model.clearStorageError()
        viewModelScope.launch { model.setLiveUpdate(on) }
    }

    fun dismissMessage(item: ActiveSourceMessage) = model.dismissSourceMessage(item)

    /** Krysset på ett flyttat område stänger bara meddelandet. Det bekräftar inte området. */
    fun dismissAreaMessage(card: AreaChangeCard) {
        val message = card.message ?: return
        model.dismissSourceMessage(ActiveSourceMessage(card.address.source, message))
    }

    /**
     * Första skärmen i "Välj område igen": områdena för kommunen för ett flyttat område, eller bara efterföljarna för ett
     * nedlagt område, utan "Hitta område". Kortet sparas, så att bytet görs klart även om kortet försvinner från hemskärmen
     * medan flödet är öppet.
     */
    fun areaChangeScreen(card: AreaChangeCard): NavKey {
        dependencies.heldAreaChanges.put(card)
        val retired = card.kind as? AreaChangeCard.Kind.Retired
        val address = model.state.value.address(card.address)
        if (retired == null || address == null) return ReselectArea(card.address)
        val hits = AreaChanges.successorHits(address, retired.successors)
        return AreaPicker(title = "", place = null, held = dependencies.heldAreas.put(hits), changing = card.address, retired = true)
    }

    /** "Påminn mig" i förslaget. Frågan om tillstånd ställs av modellen, bara när valet slås på. */
    fun acceptReminderOffer(key: AddressKey) {
        model.clearStorageError()
        viewModelScope.launch { model.setNotifications(true, key) }
    }

    fun declineReminderOffer() = model.dismissReminderOffer()

    fun clearStorageError() = model.clearStorageError()

    fun retryStorage() = model.retryStorage()

    fun startOver() {
        model.clearStorageError()
        viewModelScope.launch { model.startOver() }
    }

    /** Dra för att uppdatera. */
    suspend fun refresh() {
        model.refreshAll(manual = true)
        tick()
    }
}

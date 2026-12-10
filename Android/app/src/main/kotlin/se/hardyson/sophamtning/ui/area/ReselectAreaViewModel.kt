package se.hardyson.sophamtning.ui.area

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import se.hardyson.sophamtning.AppDependencies
import se.hardyson.sophamtning.core.kommun.kommunDisplayName
import se.hardyson.sophamtning.core.kommun.shortKommunName
import se.hardyson.sophamtning.core.storage.AddressKey

/**
 * "Välj område igen", som `ReselectAreaView` på iOS: hämtar områdena för kommunen som den sparade adressen hör till när
 * skärmen öppnas. Går hämtningen inte är det ett tekniskt fel med Försök igen, aldrig ett svar att kommunen saknas.
 */
class ReselectAreaViewModel(private val dependencies: AppDependencies, private val address: AddressKey) : ViewModel() {
    sealed interface Phase {
        data object Loading : Phase

        data object Failed : Phase

        /** Adressen finns inte längre, till exempel efter en borttagning: då finns inget att välja om, och flödet stängs. */
        data object Closed : Phase

        /** Områdena ligger i `HeldAreas` under [held]. */
        data class Loaded(val title: String, val place: String, val held: String) : Phase
    }

    private val _phase = MutableStateFlow<Phase>(Phase.Loading)
    val phase: StateFlow<Phase> = _phase
    private var job: Job? = null

    init {
        load()
    }

    fun retry() {
        _phase.value = Phase.Loading
        load()
    }

    private fun load() {
        job?.cancel()
        job = viewModelScope.launch {
            val saved = dependencies.model.state.value.address(address)
            if (saved == null) {
                _phase.value = Phase.Closed
                return@launch
            }
            val place = shortKommunName(saved.kommun)
            val response = try {
                dependencies.api.areas(place)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
            // Inga områden alls är inget svar att visa: kommunen har områden, så det är ett fel.
            _phase.value = if (response == null || response.addresses.isEmpty()) {
                Phase.Failed
            } else {
                Phase.Loaded(kommunDisplayName(saved.kommun), place, dependencies.heldAreas.put(response.addresses, response.sources))
            }
        }
    }
}

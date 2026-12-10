package se.hardyson.sophamtning.ui

import android.os.Looper
import androidx.test.ext.junit.runners.AndroidJUnit4
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import se.hardyson.sophamtning.core.api.ApiError
import se.hardyson.sophamtning.core.api.AreaSuccessor
import se.hardyson.sophamtning.core.api.SourceMessage
import se.hardyson.sophamtning.core.messages.AreaChangeCard
import se.hardyson.sophamtning.core.messages.SourceMessageKey
import se.hardyson.sophamtning.core.storage.AddressKey
import androidx.navigation3.runtime.NavBackStack
import androidx.navigation3.runtime.NavKey
import se.hardyson.sophamtning.navigation.AddAddress
import se.hardyson.sophamtning.navigation.AppNavigator
import se.hardyson.sophamtning.navigation.AreaPicker
import se.hardyson.sophamtning.navigation.Home
import se.hardyson.sophamtning.navigation.ReselectArea
import se.hardyson.sophamtning.navigation.finishAreaChange
import se.hardyson.sophamtning.ui.area.ReselectAreaViewModel
import se.hardyson.sophamtning.ui.home.HomeViewModel

/** "Välj område igen": hämtningen av områdena, vilken skärm som öppnas och vad som händer med adressen efteråt. */
@RunWith(AndroidJUnit4::class)
@Config(qualifiers = PHONE)
class ReselectAreaTest {
    private val app = TestApp()
    private val hits = se.hardyson.sophamtning.core.api.ApiDecoding.searchResponse(uiTestData("uitest-omraden")).addresses
    private fun key(hit: Int) = AddressKey(hits[hit].source, hits[hit].id)

    private fun message(id: String) = SourceMessage(id, "Områden ändras", "Text", null, day("2026-11-01"), day("2026-12-31"))

    private fun card(kind: AreaChangeCard.Kind = AreaChangeCard.Kind.Moved) =
        AreaChangeCard(key(0), kind, message("omrade-2027-${hits[0].id}"), "Titel", "Text", "Välj område igen")

    /** Kör på huvudtråden som modellen, och låter looparen gå tills det är klart. runBlocking skulle blockera den. */
    @OptIn(ExperimentalCoroutinesApi::class)
    private fun onMain(block: suspend () -> Unit) {
        val job = CoroutineScope(Dispatchers.Main).async { block() }
        val deadline = System.nanoTime() + 20_000_000_000L
        while (!job.isCompleted) {
            check(System.nanoTime() < deadline) { "Tog för lång tid" }
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
        job.getCompleted()
    }

    private fun addresses() = app.model.state.value.addresses.map { it.key }

    private fun viewModel(): ReselectAreaViewModel {
        val vm = ReselectAreaViewModel(app.dependencies, key(0))
        shadowOf(Looper.getMainLooper()).idle()
        return vm
    }

    @Test
    fun omradenForKommunenHamtasForDenSparadeAdressen() {
        app.model.add(hits[0])
        val phase = viewModel().phase.value as ReselectAreaViewModel.Phase.Loaded
        assertEquals("Avesta", phase.place)
        assertEquals(hits.size, app.dependencies.heldAreas.get(phase.held)?.hits?.size)
    }

    @Test
    fun ettTekniskFelGerFelNaretOchForsokIgenHamtarPaNytt() {
        app.model.add(hits[0])
        app.api.areasError = ApiError.Network
        val vm = viewModel()
        assertEquals(ReselectAreaViewModel.Phase.Failed, vm.phase.value)
        app.api.areasError = null
        vm.retry()
        shadowOf(Looper.getMainLooper()).idle()
        assertTrue(vm.phase.value is ReselectAreaViewModel.Phase.Loaded)
    }

    @Test
    fun ingaOmradenAllsArEttFelOchInteEnSaknadKommun() {
        app.model.add(hits[0])
        app.api.areasEmpty = true
        assertEquals(ReselectAreaViewModel.Phase.Failed, viewModel().phase.value)
    }

    @Test
    fun saknasAdressenStangsFlodet() {
        assertEquals(ReselectAreaViewModel.Phase.Closed, viewModel().phase.value)
    }

    @Test
    fun ettNedlagtOmradeOppnarBaraEfterfoljarnaUtanHittaOmrade() {
        app.model.add(hits[0])
        val retired = AreaChangeCard.Kind.Retired(day("2027-01-01"), listOf(AreaSuccessor("trakt-4", "Norr", "Område 4", "måndag", "https://x/4")))
        val screen = HomeViewModel(app.dependencies).areaChangeScreen(card(retired)) as AreaPicker
        assertTrue(screen.retired)
        assertNull(screen.place)
        assertEquals(key(0), screen.changing)
        assertEquals(listOf("trakt-4"), app.dependencies.heldAreas.get(screen.held)?.hits?.map { it.id })
        assertEquals(card(retired), app.dependencies.heldAreaChanges.get(key(0)))
    }

    @Test
    fun ettFlyttatOmradeOppnarOmradenaForKommunen() {
        app.model.add(hits[0])
        assertEquals(ReselectArea(key(0)), HomeViewModel(app.dependencies).areaChangeScreen(card()))
    }

    @Test
    fun sammaOmradeBekraftarBaraMeddelandet() = onMain {
        app.model.add(hits[0])
        app.model.finishAreaChange(key(0), card(), key(0), newWasSaved = true)
        assertEquals(listOf(key(0)), addresses())
        assertTrue(app.model.state.value.sourceMessageMemory.isDismissed(SourceMessageKey(key(0).source, "omrade-2027-${hits[0].id}")))
    }

    @Test
    fun ettNyttOmradeErsatterAdressen() = onMain {
        app.model.add(hits[0])
        app.model.add(hits[1])
        app.model.finishAreaChange(key(0), card(), key(1), newWasSaved = false)
        assertEquals(listOf(key(1)), addresses())
    }

    @Test
    fun utanKortErsattsAdressenAndaNarEttNyttOmradeValts() = onMain {
        // Appen har dödats under flödet och kortet syns inte längre: den gamla adressen får ändå inte bli kvar.
        app.model.add(hits[0])
        app.model.add(hits[1])
        app.model.finishAreaChange(key(0), null, key(1), newWasSaved = false)
        assertEquals(listOf(key(1)), addresses())
    }

    @Test
    fun utanValtOmradeAndrasIngenting() = onMain {
        app.model.add(hits[0])
        app.model.finishAreaChange(key(0), card(), null, newWasSaved = false)
        assertEquals(listOf(key(0)), addresses())
        assertFalse(app.model.state.value.sourceMessageMemory.isDismissed(SourceMessageKey(key(0).source, "omrade-2027-${hits[0].id}")))
    }

    /** Väntar tills villkoret gäller, medan huvudtrådens looper går. */
    private fun waitUntil(condition: () -> Boolean) {
        val deadline = System.nanoTime() + 20_000_000_000L
        while (!condition()) {
            check(System.nanoTime() < deadline) { "Tog för lång tid" }
            shadowOf(Looper.getMainLooper()).idle()
            Thread.sleep(5)
        }
    }

    @Test
    fun ettKortSomForsvunnitUnderFlodetLedeTillByteOchInteTillTvaAdresser() {
        app.model.add(hits[0])
        app.model.add(hits[1])
        // Kortet fångas när flödet öppnas. Det syns inte längre på hemskärmen när området sparas, här för att inget meddelande gäller.
        app.dependencies.heldAreaChanges.put(card())
        val backStack = NavBackStack<NavKey>(Home, ReselectArea(key(0)))
        val navigator = AppNavigator(backStack, app.model, CoroutineScope(Dispatchers.Main), app.dependencies.heldAreaChanges)
        navigator.saved(key(1), wasSaved = true)
        waitUntil { addresses() == listOf(key(1)) }
        assertEquals(listOf<NavKey>(Home), backStack.toList())
        assertNull(app.dependencies.heldAreaChanges.get(key(0)))
    }

    @Test
    fun navigatorenTarOmradesbytetFranBackstackenOchErsatterInteViaSokIgen() {
        app.model.add(hits[0])
        app.model.add(hits[1])
        app.dependencies.heldAreaChanges.put(card())
        val picker = AreaPicker("", null, "x", changing = key(0), retired = true)
        // En "Sök igen"-adress i samma backstack ska inte tas med: områdesbytet avgör.
        val backStack = NavBackStack<NavKey>(Home, picker, AddAddress(replacing = key(1)))
        val navigator = AppNavigator(backStack, app.model, CoroutineScope(Dispatchers.Main), app.dependencies.heldAreaChanges)
        navigator.saved(key(1), wasSaved = true)
        waitUntil { addresses() == listOf(key(1)) }
    }
}

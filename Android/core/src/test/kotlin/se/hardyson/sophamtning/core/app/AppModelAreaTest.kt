package se.hardyson.sophamtning.core.app

import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import se.hardyson.sophamtning.core.api.AddressResponse
import se.hardyson.sophamtning.core.api.SearchHit
import se.hardyson.sophamtning.core.api.SourceMessage
import se.hardyson.sophamtning.core.dates.DayDate
import se.hardyson.sophamtning.core.dates.StockholmClock
import se.hardyson.sophamtning.core.messages.AreaChangeCard
import se.hardyson.sophamtning.core.reminders.DisabledLiveActivities
import se.hardyson.sophamtning.core.reminders.PermissionResult
import se.hardyson.sophamtning.core.storage.AddressKey
import se.hardyson.sophamtning.core.storage.LocalStore
import se.hardyson.sophamtning.core.storage.fixtureResponse
import se.hardyson.sophamtning.core.storage.tempDir

private fun day(iso: String) = DayDate.parse(iso)!!

private val fixedNow: Instant = StockholmClock.dateOn(day("2026-11-20"), 12 * 60)

/** Ett API där varje område har sitt eget områdesmeddelande, som i `omrade-2027-trakt-8`. */
private class AreaApi(private val base: AddressResponse) : UnusedApi() {
    override suspend fun address(url: String): AddressResponse {
        val message = SourceMessage(
            id = "omrade-2027-${url.substringAfterLast('/')}", title = "Områdena ändras", text = "Välj område igen.", url = null,
            validFrom = day("2026-11-17"), validTo = day("2027-03-31"),
        )
        return base.copy(messages = listOf(message))
    }
}

private fun areaHit(id: String) = SearchHit(
    id = id, street = "Trakt $id", locality = "Avesta", kommun = "Avesta", source = "avesta", detail = null, selection = "area",
    notice = null, areasUrl = null, url = "https://sopor.hardyson.se/api/v1/adress/avesta/$id",
)

private fun key(id: String) = AddressKey("avesta", id)

private class Area(val model: AppModel, val notifications: FakeNotifications, val card: AreaChangeCard?)

private fun AppModel.cards() = state.value.visibleAreaChanges(StockholmClock.today(fixedNow))

/** "Hemma" på trakt-8, huvudadress med notiser på, med hämtat schema och kortet om att området flyttar. */
private suspend fun TestScope.areaModel(): Area {
    val notifications = FakeNotifications()
    val model = AppModel(AreaApi(fixtureResponse()), LocalStore(tempDir()), notifications, DisabledLiveActivities, { fixedNow }, backgroundScope)
    model.add(areaHit("trakt-8"))
    model.setPrimary(key("trakt-8"))
    model.refreshAll(manual = false)
    assertEquals(PermissionResult.Granted, model.setNotifications(true, key("trakt-8")))
    return Area(model, notifications, model.cards().first())
}

// Från testerna för byte och bekräftelse av område i AppModelTests på iOS. Hushållstesterna där finns inte, eftersom
// Android inte har hushåll än.
class AppModelAreaTest {
    @Test
    fun bekraftatOmradeStangerKortet() = runTest {
        val a = areaModel()
        val before = a.model.state.value.addresses
        a.model.confirmArea(a.card!!)
        assertTrue(a.model.cards().isEmpty())
        assertEquals(before, a.model.state.value.addresses)
    }

    @Test
    fun bekraftatOmradeUtanMeddelandeGorInget() = runTest {
        val a = areaModel()
        val before = a.model.state.value
        a.model.confirmArea(a.card!!.copy(message = null))
        assertEquals(before.sourceMessageMemory, a.model.state.value.sourceMessageMemory)
    }

    @Test
    fun nyttOmradeErsatterAdressen() = runTest {
        val a = areaModel()
        a.model.add(areaHit("trakt-3"))
        assertTrue(a.model.replaceArea(a.card!!, key("trakt-3"), newWasSaved = false))
        val addresses = a.model.state.value.addresses
        assertEquals(1, addresses.size)
        val only = addresses.first()
        assertEquals(key("trakt-3"), only.key)
        assertEquals("Hemma", only.displayName)
        assertTrue(only.isPrimary)
        assertTrue(only.notificationsOn)
    }

    @Test
    fun nyttOmradesMeddelandeStangsOchArSett() = runTest {
        val a = areaModel()
        a.model.add(areaHit("trakt-3"))
        a.model.replaceArea(a.card!!, key("trakt-3"), newWasSaved = false)
        a.model.refreshAll(manual = false, context = RefreshContext.Background)
        val response = a.model.state.value.schedules[key("trakt-3")]?.response
        assertEquals(listOf("omrade-2027-trakt-3"), response?.messages?.map { it.id })
        assertTrue(a.model.cards().isEmpty())
        assertTrue(a.notifications.delivered.isEmpty())
    }

    @Test
    fun efterfoljarenFannsRedan() = runTest {
        val a = areaModel()
        a.model.add(areaHit("trakt-4-norr"))
        a.model.rename(key("trakt-4-norr"), "Stugan")
        assertTrue(a.model.replaceArea(a.card!!, key("trakt-4-norr"), newWasSaved = true))
        val addresses = a.model.state.value.addresses
        assertEquals(1, addresses.size)
        val only = addresses.first()
        assertEquals(key("trakt-4-norr"), only.key)
        assertEquals("Stugan", only.displayName)
        assertTrue(only.isPrimary)
        assertTrue(only.notificationsOn)
    }

    @Test
    fun efterfoljarenBehallerPaslagenPaminnelse() = runTest {
        val a = areaModel()
        a.model.add(areaHit("trakt-4-norr"))
        a.model.rename(key("trakt-4-norr"), "Stugan")
        a.model.setNotifications(false, a.card!!.address)
        a.model.setNotifications(true, key("trakt-4-norr"))
        assertTrue(a.model.replaceArea(a.card, key("trakt-4-norr"), newWasSaved = true))
        assertTrue(a.model.state.value.addresses.first().notificationsOn)
    }

    @Test
    fun efterfoljarenSomArHuvudadressForblirDet() = runTest {
        val model = AppModel(AreaApi(fixtureResponse()), LocalStore(tempDir()), FakeNotifications(), DisabledLiveActivities, { fixedNow }, backgroundScope)
        model.add(areaHit("trakt-1"))
        model.add(areaHit("trakt-4-norr"))
        model.setPrimary(key("trakt-4-norr"))
        model.refreshAll(manual = false)
        val card = AreaChangeCard(key("trakt-1"), AreaChangeCard.Kind.Moved, null, "", "", "")
        assertTrue(model.replaceArea(card, key("trakt-4-norr"), newWasSaved = true))
        assertEquals(listOf(key("trakt-4-norr")), model.state.value.addresses.map { it.key })
        assertTrue(model.state.value.addresses.first().isPrimary)
    }
}

package se.hardyson.sophamtning.core.messages

import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import se.hardyson.sophamtning.core.api.AddressResponse
import se.hardyson.sophamtning.core.api.AreaDetails
import se.hardyson.sophamtning.core.api.AreaSuccessor
import se.hardyson.sophamtning.core.api.SourceMessage
import se.hardyson.sophamtning.core.dates.DayDate
import se.hardyson.sophamtning.core.storage.AddressKey
import se.hardyson.sophamtning.core.storage.SavedAddress
import se.hardyson.sophamtning.core.storage.fixtureResponse

// Från AreaChangesTests på iOS.
private fun day(iso: String) = DayDate.parse(iso)!!

private val today = day("2026-12-10")
private const val URL = "https://sopor.hardyson.se/api/v1/adress/avesta/x"

private val flytt = SourceMessage("omrade-2027-trakt-8", "Områdena ändras", "Bor du på någon av orterna, välj område igen.", null, day("2026-11-17"), day("2027-03-31"))
private val vanligt = SourceMessage("nya-trakter-2027", "Nya trakter", "Text.", null, day("2026-11-17"), day("2027-03-31"))

private fun saved(id: String, name: String, source: String = "avesta", street: String = "Gata") = SavedAddress(
    key = AddressKey(source, id), url = URL, street = street, locality = "Avesta", kommun = "Avesta", detail = null, selection = "area",
    displayName = name, isPrimary = false, addedAt = Instant.EPOCH,
)

private val successors = listOf(
    AreaSuccessor("trakt-7", "Trakt 7", "Område 7", "Torsdag, jämn vecka", URL),
    AreaSuccessor("trakt-8", "Trakt 8", null, "Fredag", URL),
)

private fun response(messages: List<SourceMessage> = emptyList(), area: AreaDetails? = null): AddressResponse =
    fixtureResponse().copy(messages = messages, area = area)

private fun retiredArea(label: String? = "Område 4") =
    AreaDetails(day = "Måndag", label = label, places = emptyList(), retiredOn = day("2028-01-01"), replacedBy = successors)

private fun cards(addresses: List<SavedAddress>, responses: Map<AddressKey, AddressResponse>, memory: SourceMessageMemory = SourceMessageMemory(), on: DayDate = today) =
    AreaChanges.cards(addresses, responses, memory, on)

class AreaChangesTest {
    @Test
    fun flyttadeOrter() {
        val a = saved("trakt-8", "Hemma")
        val cards = cards(listOf(a), mapOf(a.key to response(listOf(flytt))))
        assertEquals(1, cards.size)
        assertEquals(AreaChangeCard.Kind.Moved, cards[0].kind)
        assertEquals(flytt.title, cards[0].title)
        assertEquals(flytt.text, cards[0].text)
        assertEquals("Välj område igen", cards[0].buttonTitle)
        assertTrue(cards[0].closable)
        assertEquals("avesta/trakt-8", cards[0].id)
    }

    @Test
    fun stangtKortVisasInte() {
        val a = saved("trakt-8", "Hemma")
        val memory = SourceMessageMemory().dismiss(SourceMessageKey("avesta", flytt.id))
        assertTrue(cards(listOf(a), mapOf(a.key to response(listOf(flytt))), memory).isEmpty())
    }

    @Test
    fun tvaAdresserHosSammaKalla() {
        val hemma = saved("trakt-1", "Hemma")
        val stugan = saved("trakt-8", "Stugan")
        val cards = cards(listOf(hemma, stugan), mapOf(stugan.key to response(listOf(flytt))))
        assertEquals(1, cards.size)
        assertEquals("Välj område igen för Stugan", cards[0].buttonTitle)
        assertEquals(stugan.key, cards[0].address)
    }

    @Test
    fun kortenFoljerAdresslistansOrdning() {
        val a = saved("trakt-8", "A", source = "x")
        val b = saved("trakt-8", "B", source = "y")
        val r = response(listOf(flytt))
        assertEquals(listOf(b.key, a.key), cards(listOf(b, a), mapOf(a.key to r, b.key to r)).map { it.address })
    }

    @Test
    fun nedlagtMedMeddelande() {
        val a = saved("trakt-8", "Hemma")
        val cards = cards(listOf(a), mapOf(a.key to response(listOf(flytt), retiredArea())))
        assertEquals(1, cards.size)
        assertEquals(AreaChangeCard.Kind.Retired(day("2028-01-01"), successors), cards[0].kind)
        assertEquals(flytt.text, cards[0].text)
        assertEquals("Välj nytt område", cards[0].buttonTitle)
        assertFalse(cards[0].closable)
    }

    @Test
    fun nedlagtUtanMeddelande() {
        val a = saved("trakt-4", "Hemma")
        val cards = cards(listOf(a), mapOf(a.key to response(area = retiredArea())))
        assertEquals(1, cards.size)
        assertNull(cards[0].message)
        assertEquals("Område 4 läggs ner 1 januari 2028. Välj ditt nya område.", cards[0].text)
    }

    @Test
    fun nedlagtUtanMeddelandeSammaAr() {
        val a = saved("trakt-4", "Hemma")
        val area = AreaDetails(day = "Måndag", label = "Område 4", places = emptyList(), retiredOn = day("2026-12-31"), replacedBy = successors)
        assertEquals("Område 4 läggs ner 31 december. Välj ditt nya område.", cards(listOf(a), mapOf(a.key to response(area = area)))[0].text)
    }

    @Test
    fun nedlagtStangtIMinnet() {
        val a = saved("trakt-8", "Hemma")
        val memory = SourceMessageMemory().dismiss(SourceMessageKey("avesta", flytt.id))
        val cards = cards(listOf(a), mapOf(a.key to response(listOf(flytt), retiredArea())), memory)
        assertEquals(1, cards.size)
        assertFalse(cards[0].closable)
    }

    @Test
    fun vanligaMeddelandenGerInteKort() {
        val a = saved("trakt-8", "Hemma")
        assertTrue(cards(listOf(a), mapOf(a.key to response(listOf(vanligt)))).isEmpty())
        assertFalse(AreaChanges.isAreaMessage(vanligt))
        assertTrue(AreaChanges.isAreaMessage(flytt))
    }

    @Test
    fun meddelandeSomInteGallerGerInteKort() {
        val a = saved("trakt-8", "Hemma")
        assertTrue(cards(listOf(a), mapOf(a.key to response(listOf(flytt))), on = day("2027-04-01")).isEmpty())
    }

    @Test
    fun messageIdForNyttOmrade() {
        assertEquals("omrade-2027-trakt-3", AreaChanges.messageId("omrade-2027-trakt-8", movedFrom = "trakt-8", to = "trakt-3"))
        assertNull(AreaChanges.messageId("nya-trakter-2027", movedFrom = "trakt-8", to = "trakt-3"))
        assertNull(AreaChanges.messageId("omrade-2027-xtrakt-8", movedFrom = "trakt-8", to = "trakt-3"))
        assertNull(AreaChanges.messageId("omrade-2027-trakt-1", movedFrom = "trakt-8", to = "trakt-3"))
    }

    @Test
    fun efterfoljareSomTraffar() {
        val a = saved("trakt-4", "Hemma")
        val hits = AreaChanges.successorHits(a, successors)
        assertEquals(2, hits.size)
        assertEquals("avesta", hits[0].source)
        assertEquals("Avesta", hits[0].kommun)
        assertEquals("trakt-7", hits[0].id)
        assertEquals(URL, hits[0].url)
        assertEquals("Trakt 7", hits[0].street)
        assertEquals("area", hits[0].selection)
        assertEquals("Torsdag, jämn vecka · Område 7", hits[0].detail)
        assertEquals("Fredag", hits[1].detail)
    }

    @Test
    fun nedlagtUtanLabelAnvanderGatan() {
        val a = saved("trakt-4", "Hemma", street = "Baggbo, Sonnbo m.fl.")
        val cards = cards(listOf(a), mapOf(a.key to response(area = retiredArea(label = null))))
        assertTrue(cards[0].text.startsWith("Baggbo, Sonnbo m.fl. läggs ner"))
    }

    @Test
    fun nedlagtUtanMeddelandeHarRubrik() {
        val a = saved("trakt-4", "Hemma")
        assertEquals("Området läggs ner", cards(listOf(a), mapOf(a.key to response(area = retiredArea())))[0].title)
    }

    @Test
    fun nedlagtMedTvaAdresserHosSammaKalla() {
        val hemma = saved("trakt-1", "Hemma")
        val stugan = saved("trakt-4", "Stugan")
        val cards = cards(listOf(hemma, stugan), mapOf(stugan.key to response(area = retiredArea())))
        assertEquals("Välj nytt område för Stugan", cards[0].buttonTitle)
    }
}

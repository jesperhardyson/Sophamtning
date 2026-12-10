package se.hardyson.sophamtning.core.api

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import se.hardyson.sophamtning.core.dates.DayDate

// Från APIClientTests på iOS (nedlagda områden).
private fun decodeNedlagt(edit: (JsonObject) -> JsonObject = { it }): AddressResponse =
    ApiDecoding.addressResponse(edit(Json.parseToJsonElement(fixture("adress-nedlagt")).jsonObject).toString())

private fun JsonObject.editArea(edit: (Map<String, JsonElement>) -> Map<String, JsonElement>) =
    JsonObject(this + ("area" to JsonObject(edit(getValue("area").jsonObject))))

class AreaDecodingTest {
    @Test
    fun adressMedNedlagtOmrade() {
        val r = decodeNedlagt()
        assertEquals(DayDate.parse("2028-01-01"), r.area?.retiredOn)
        assertEquals(2, r.area?.replacedBy?.size)
        assertEquals("trakt-7", r.area?.replacedBy?.get(0)?.id)
        assertEquals("Område 7", r.area?.replacedBy?.get(0)?.label)
        assertNull(r.area?.replacedBy?.get(1)?.label)
        assertNull(r.area?.replacedBy?.get(1)?.day)
    }

    @Test
    fun adressUtanFalten() {
        val r = decodeNedlagt { it.editArea { area -> area - "retiredOn" - "replacedBy" } }
        assertNull(r.area?.retiredOn)
        assertNull(r.area?.replacedBy)
        assertEquals("Måndag, udda vecka", r.area?.day)
    }

    @Test
    fun adressUtanOmradeHarIngetOmrade() {
        assertNull(ApiDecoding.addressResponse(fixture("adress")).area)
    }

    @Test
    fun trasigtOmradeFallerInteSvaret() {
        val r = decodeNedlagt { JsonObject(it + ("area" to JsonPrimitive("trasigt"))) }
        assertNull(r.area)
        assertEquals("trakt-1", r.address.id)
        assertNull(decodeNedlagt { JsonObject(it + ("area" to JsonNull)) }.area)
    }

    @Test
    fun trasigEfterfoljareTasBort() {
        val r = decodeNedlagt {
            it.editArea { area ->
                val list = area.getValue("replacedBy").jsonArray
                val first = JsonObject(list[0].jsonObject - "url")
                area + ("replacedBy" to JsonArray(listOf(first) + list.drop(1)))
            }
        }
        assertEquals(listOf("trakt-8"), r.area?.replacedBy?.map { it.id })
        val none = decodeNedlagt {
            it.editArea { area ->
                area + ("replacedBy" to JsonArray(listOf(JsonObject(mapOf("id" to JsonPrimitive("x"), "name" to JsonPrimitive("Utan länk"))))))
            }
        }
        assertNull(none.area?.replacedBy)
    }

    @Test
    fun trasigtRetiredOn() {
        val r = decodeNedlagt { it.editArea { area -> area + ("retiredOn" to JsonPrimitive("snart")) } }
        assertNull(r.area?.retiredOn)
        assertEquals(2, r.area?.replacedBy?.size)
        assertEquals("trakt-1", r.address.id)
    }
}

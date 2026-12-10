package se.hardyson.sophamtning.core.messages

import se.hardyson.sophamtning.core.api.AddressResponse
import se.hardyson.sophamtning.core.api.AreaSuccessor
import se.hardyson.sophamtning.core.api.SearchHit
import se.hardyson.sophamtning.core.api.SourceMessage
import se.hardyson.sophamtning.core.dates.DayDate
import se.hardyson.sophamtning.core.dates.SwedishFormat
import se.hardyson.sophamtning.core.storage.AddressKey
import se.hardyson.sophamtning.core.storage.SavedAddress

/** Ett kort om att en sparad adress hör till ett område som källan ändrar. Kortet bär adressen, så att knappen kan byta den. */
data class AreaChangeCard(
    val address: AddressKey,
    val kind: Kind,
    /** Områdesmeddelandet som gäller. `null` bara för ett nedlagt område vars meddelande inte gäller. */
    val message: SourceMessage?,
    val title: String,
    val text: String,
    val buttonTitle: String,
) {
    sealed interface Kind {
        /** Orter har flyttat mellan områden. Området finns kvar. */
        data object Moved : Kind

        /** Området läggs ner, och efterföljarna kommer ur `replacedBy`. */
        data class Retired(val on: DayDate, val successors: List<AreaSuccessor>) : Kind
    }

    /** Ett nedlagt område går inte att stänga förrän användaren har valt. */
    val closable: Boolean get() = kind is Kind.Moved

    val id: String get() = "${address.source}/${address.id}"
}

object AreaChanges {
    private const val PREFIX = "omrade-"

    fun isAreaMessage(message: SourceMessage): Boolean = message.id.startsWith(PREFIX)

    /**
     * Korten för de sparade adresserna, i adresslistans ordning. Ett nedlagt område visas även när meddelandet är stängt,
     * och ett flyttat område döljs när meddelandet är stängt.
     */
    fun cards(addresses: List<SavedAddress>, responses: Map<AddressKey, AddressResponse>, memory: SourceMessageMemory, today: DayDate): List<AreaChangeCard> =
        addresses.mapNotNull { address ->
            val response = responses[address.key] ?: return@mapNotNull null
            val message = response.messages.firstOrNull { isAreaMessage(it) && it.validFrom <= today && today <= it.validTo }
            val several = addresses.count { it.key.source == address.key.source } > 1

            val area = response.area
            val retiredOn = area?.retiredOn
            val successors = area?.replacedBy
            if (area != null && retiredOn != null && !successors.isNullOrEmpty()) {
                val name = area.label ?: address.street
                val year = if (retiredOn.year == today.year) "" else " ${retiredOn.year}"
                return@mapNotNull AreaChangeCard(
                    address = address.key,
                    kind = AreaChangeCard.Kind.Retired(retiredOn, successors),
                    message = message,
                    title = message?.title ?: "Området läggs ner",
                    text = message?.text
                        ?: "$name läggs ner ${SwedishFormat.dayNumber(retiredOn)} ${SwedishFormat.monthName(retiredOn)}$year. Välj ditt nya område.",
                    buttonTitle = if (several) "Välj nytt område för ${address.displayName}" else "Välj nytt område",
                )
            }
            if (message == null || memory.isDismissed(SourceMessageKey(address.key.source, message.id))) return@mapNotNull null
            AreaChangeCard(
                address = address.key,
                kind = AreaChangeCard.Kind.Moved,
                message = message,
                title = message.title,
                text = message.text,
                buttonTitle = if (several) "Välj område igen för ${address.displayName}" else "Välj område igen",
            )
        }

    /** "omrade-2027-trakt-8" för trakt-8 → "omrade-2027-trakt-3" för trakt-3. `null` när id:t inte slutar på det gamla områdets id. */
    fun messageId(id: String, movedFrom: String, to: String): String? {
        if (!id.startsWith(PREFIX) || !id.endsWith("-$movedFrom")) return null
        return id.dropLast(movedFrom.length) + to
    }

    /** Efterföljarna som områdesval, för områdesvalet utan sökning. Dagen och områdesnumret blir raden under namnet. */
    fun successorHits(address: SavedAddress, successors: List<AreaSuccessor>): List<SearchHit> =
        successors.map { successor ->
            val detail = listOfNotNull(successor.day, successor.label).joinToString(" · ")
            SearchHit(
                id = successor.id, street = successor.name, locality = address.locality, kommun = address.kommun, source = address.key.source,
                detail = detail.ifEmpty { null }, selection = "area", notice = null, areasUrl = null, url = successor.url,
            )
        }
}

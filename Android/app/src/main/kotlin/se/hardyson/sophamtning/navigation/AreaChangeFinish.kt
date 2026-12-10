package se.hardyson.sophamtning.navigation

import se.hardyson.sophamtning.core.app.AppModel
import se.hardyson.sophamtning.core.app.visibleAreaChanges
import se.hardyson.sophamtning.core.dates.StockholmClock
import se.hardyson.sophamtning.core.messages.AreaChangeCard
import se.hardyson.sophamtning.core.storage.AddressKey

/** Kortet för adressen [address] om dess område flyttar eller läggs ner just nu. */
fun AppModel.areaChangeCard(address: AddressKey): AreaChangeCard? =
    state.value.visibleAreaChanges(StockholmClock.today(now())).firstOrNull { it.address == address }

/**
 * Efter ett område i flödet "Välj område igen", som `finishAreaChange` på iOS: bara det valda området [chosen] avgör. Ett
 * nytt område ersätter adressen. Samma område som förut bekräftar det bara, för ett flyttat område, och [newWasSaved]
 * säger att området redan var sparat innan flödet öppnades, så att det behåller sitt namn. Därefter hämtas schemat.
 */
suspend fun AppModel.finishAreaChange(card: AreaChangeCard?, chosen: AddressKey?, newWasSaved: Boolean) {
    if (card != null && chosen != null) {
        if (chosen == card.address) {
            if (card.kind is AreaChangeCard.Kind.Moved) confirmArea(card)
        } else {
            replaceArea(card, chosen, newWasSaved)
        }
    }
    refreshAll(manual = false)
}

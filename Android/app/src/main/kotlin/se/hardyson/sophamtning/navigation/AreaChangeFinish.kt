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
 * Efter ett område i flödet "Välj område igen" för adressen [changing], som `finishAreaChange` på iOS: bara det valda
 * området [chosen] avgör. Ett nytt område ersätter adressen. Samma område som förut bekräftar det bara, för ett flyttat
 * område, och [newWasSaved] säger att området redan var sparat innan flödet öppnades, så att det behåller sitt namn.
 * Därefter hämtas schemat.
 */
suspend fun AppModel.finishAreaChange(changing: AddressKey, card: AreaChangeCard?, chosen: AddressKey?, newWasSaved: Boolean) {
    if (chosen != null && chosen != changing) {
        // Utan kort (appen har dödats under flödet och kortet syns inte längre) byts adressen ändå, så att den gamla
        // inte blir kvar bredvid den nya.
        if (card != null) replaceArea(card, chosen, newWasSaved) else replace(changing, chosen, keepingNewName = newWasSaved)
    } else if (chosen != null && card?.kind is AreaChangeCard.Kind.Moved) {
        confirmArea(card)
    }
    refreshAll(manual = false)
}

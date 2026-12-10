package se.hardyson.sophamtning.navigation

import androidx.navigation3.runtime.NavKey
import kotlinx.serialization.Serializable
import se.hardyson.sophamtning.core.storage.AddressKey
import se.hardyson.sophamtning.core.storage.ReminderTiming

// Skärmarna i backstacken. Nycklarna sparas när appen dödas, så att backstacken finns kvar när den startas om.

@Serializable
data object Home : NavKey

/**
 * Lägg till adress. [source] begränsar sökningen till en källa, efter kommunfrågan. [replacing] är adressen som källan inte
 * längre känner igen ("Sök igen"), och den ersätts först när den nya är sparad.
 */
@Serializable
data class AddAddress(val source: String? = null, val replacing: AddressKey? = null) : NavKey

/** Finns min kommuns hämtningsschema? */
@Serializable
data object KommunCheck : NavKey

/**
 * Välj område. [place] är platsen som områdena hämtades för. Utan plats finns inte "Vet du inte vilket område?".
 * [held] är id:t för områdena och källorna i `HeldAreas`, så att backstacken förblir liten.
 * [changing] är adressen vars område byts ("Välj område igen"), och [retired] att området är nedlagt: då visas bara
 * efterföljarna, med rubriken "Välj nytt område".
 */
@Serializable
data class AreaPicker(val title: String, val place: String?, val held: String, val changing: AddressKey? = null, val retired: Boolean = false) : NavKey

/**
 * Välj område igen för ett flyttat område: områdena för kommunen som adressen [address] hör till hämtas när skärmen
 * öppnas, och sedan visas områdesvalet.
 */
@Serializable
data class ReselectArea(val address: AddressKey) : NavKey

/** När tömdes ditt kärl senast? */
@Serializable
data class AreaFinder(val place: String) : NavKey

/** Stämmer området? [hitId] är områdets id bland områdena [held] i `HeldAreas`. Det sparas först vid Spara området. */
@Serializable
data class AreaConfirm(val held: String, val hitId: String) : NavKey

@Serializable
data class Address(val key: AddressKey) : NavKey

@Serializable
data class FullSchedule(val key: AddressKey) : NavKey

/** Skärmarna i flödet Lägg till adress, som tas bort från backstacken när en adress har sparats. */
val NavKey.isAddFlow: Boolean
    get() = this is AddAddress || this is KommunCheck || this is AreaPicker || this is AreaFinder || this is AreaConfirm || this is ReselectArea

/** Byt namn på adressen, som en helskärmsdialog med fältet och Spara i appfältet. */
@Serializable
data class Rename(val key: AddressKey) : NavKey

/** Inställningarna, från ikonen i hemskärmens appfält. */
@Serializable
data object Settings : NavKey

/** Välj huvudadress, från Inställningar. */
@Serializable
data object PrimaryAddressChoice : NavKey

/** Datakällorna, från Inställningar. */
@Serializable
data object DataSources : NavKey

/** Nyheter, från raden Version i Inställningar. */
@Serializable
data object Changelog : NavKey

/** Notisernas val, från raden Tid i Inställningar: adresserna, kvällen före och samma morgon. */
@Serializable
data object ReminderTimes : NavKey

/** Klockslagen för [timing], för notisen eller, med [liveUpdate], för Live Updatens egen tid. */
@Serializable
data class ReminderTimeChoice(val timing: ReminderTiming, val liveUpdate: Boolean) : NavKey

/** När Live Update visas, från raden Visas från i Inställningar. */
@Serializable
data object LiveUpdateTiming : NavKey

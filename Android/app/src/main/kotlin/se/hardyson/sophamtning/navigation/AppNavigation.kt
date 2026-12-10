package se.hardyson.sophamtning.navigation

import kotlinx.coroutines.launch
import kotlinx.coroutines.CoroutineScope
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.lifecycle.viewmodel.navigation3.rememberViewModelStoreNavEntryDecorator
import androidx.navigation3.runtime.NavBackStack
import androidx.navigation3.runtime.NavKey
import androidx.navigation3.runtime.entryProvider
import androidx.navigation3.runtime.rememberNavBackStack
import androidx.navigation3.runtime.rememberSaveableStateHolderNavEntryDecorator
import androidx.navigation3.ui.NavDisplay
import se.hardyson.sophamtning.HeldAreaChanges
import se.hardyson.sophamtning.LocalAppDependencies
import se.hardyson.sophamtning.core.app.AppModel
import se.hardyson.sophamtning.core.storage.AddressKey
import se.hardyson.sophamtning.ui.screens.AppScreens

/** Flyttar mellan skärmarna. Skärmarna känner bara till det här, inte backstacken. */
class AppNavigator(
    private val backStack: NavBackStack<NavKey>,
    private val model: AppModel,
    private val scope: CoroutineScope,
    private val heldChanges: HeldAreaChanges = HeldAreaChanges(),
) {
    fun open(key: NavKey) {
        backStack.add(key)
    }

    fun back() {
        if (backStack.size > 1) backStack.removeAt(backStack.lastIndex)
    }

    /** Stänger hela flödet Lägg till adress utan att spara. */
    fun closeAddFlow() {
        backStack.removeAll { it.isAddFlow }
    }

    /**
     * En adress eller ett område har sparats: flödet stängs och hemskärmen syns. Var flödet "Sök igen" ersätts den gamla
     * adressen nu, när den nya finns.
     */
    fun saved(new: AddressKey, wasSaved: Boolean = false) {
        // I "Välj område igen" avgör bara det valda området vad som händer med adressen.
        val changing = backStack.firstNotNullOfOrNull { (it as? ReselectArea)?.address ?: (it as? AreaPicker)?.changing }
        val replacing = backStack.filterIsInstance<AddAddress>().firstNotNullOfOrNull { it.replacing }
        // Kortet från när flödet öppnades. Det kan ha försvunnit från hemskärmen sedan dess, och bytet ska ändå göras klart.
        val card = changing?.let { heldChanges.get(it) ?: model.areaChangeCard(it) }
        if (changing == null && replacing != null && replacing != new) model.replace(replacing, new)
        closeAddFlow()
        if (backStack.isEmpty()) backStack.add(Home)
        // Schemat för den nya adressen hämtas direkt, och för ett byte av område först när adressen har bytts.
        scope.launch {
            if (changing != null) {
                model.finishAreaChange(changing, card, new, wasSaved)
                heldChanges.remove(changing)
            } else {
                model.refreshAll(manual = false)
            }
        }
    }

    /** Följer en länk från widgeten, rutan eller en genväg. Det som var öppet stängs, och bakåt leder till hemskärmen. */
    fun follow(link: AppLink) {
        home()
        when (link) {
            AppLink.Home -> {}
            AppLink.AddAddress -> backStack.add(AddAddress())
            is AppLink.OpenAddress -> if (model.state.value.address(link.key) != null) backStack.add(Address(link.key))
        }
    }

    /** Tillbaka till hemskärmen, till exempel när adressen har tagits bort. */
    fun home() {
        backStack.removeAll { it != Home }
        if (backStack.isEmpty()) backStack.add(Home)
    }
}

/**
 * Appens skärmar i en backstack som sparas när telefonen vrids eller appen dödas. Bakåtgesten är systemets, med
 * förhandsvisning. När appen kommer i förgrunden, vilken skärm som än syns, räknas påminnelserna om och adresserna hämtas,
 * högst en gång i timmen per adress, som på iOS vid `scenePhase == .active`.
 */
@Composable
fun AppNavigation(
    model: AppModel,
    backStack: NavBackStack<NavKey> = rememberNavBackStack(Home),
    link: AppLink? = null,
    onLinkHandled: () -> Unit = {},
) {
    val scope = rememberCoroutineScope()
    val heldChanges = LocalAppDependencies.current.heldAreaChanges
    val navigator = remember(backStack) { AppNavigator(backStack, model, scope, heldChanges) }
    LaunchedEffect(link) {
        if (link == null) return@LaunchedEffect
        navigator.follow(link)
        onLinkHandled()
    }
    LifecycleResumeEffect(Unit) {
        model.applyReminders()
        scope.launch { model.refreshAll(manual = false) }
        onPauseOrDispose {}
    }
    NavDisplay(
        backStack = backStack,
        onBack = { navigator.back() },
        entryDecorators = listOf(
            rememberSaveableStateHolderNavEntryDecorator(),
            // Varje skärm får sina egna ViewModels, som rensas när skärmen tas bort från backstacken.
            rememberViewModelStoreNavEntryDecorator(),
        ),
        entryProvider = entryProvider {
            entry<Home> { AppScreens.Home(navigator) }
            entry<AddAddress> { AppScreens.Search(it, navigator) }
            entry<KommunCheck> { AppScreens.Kommun(navigator) }
            entry<ReselectArea> { AppScreens.ReselectArea(it, navigator) }
            entry<AreaPicker> { AppScreens.AreaPicker(it, navigator) }
            entry<AreaFinder> { AppScreens.AreaFinder(it, navigator) }
            entry<AreaConfirm> { AppScreens.AreaConfirm(it, navigator) }
            entry<Address> { AppScreens.Address(it, navigator) }
            entry<FullSchedule> { AppScreens.FullSchedule(it, navigator) }
            entry<Rename> { AppScreens.Rename(it, navigator) }
            entry<Settings> { AppScreens.Settings(navigator) }
            entry<PrimaryAddressChoice> { AppScreens.PrimaryAddressChoice(navigator) }
            entry<ReminderTimes> { AppScreens.ReminderTimes(navigator) }
            entry<ReminderTimeChoice> { AppScreens.ReminderTimeChoice(it, navigator) }
            entry<LiveUpdateTiming> { AppScreens.LiveUpdateTiming(navigator) }
            entry<DataSources> { AppScreens.DataSources(navigator) }
            entry<Changelog> { AppScreens.Changelog(navigator) }
        },
    )
}

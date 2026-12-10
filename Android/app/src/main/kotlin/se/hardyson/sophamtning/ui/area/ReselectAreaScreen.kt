package se.hardyson.sophamtning.ui.area

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import se.hardyson.sophamtning.LocalAppDependencies
import se.hardyson.sophamtning.R
import se.hardyson.sophamtning.navigation.AppNavigator
import se.hardyson.sophamtning.navigation.ReselectArea
import se.hardyson.sophamtning.ui.components.PageMargin
import se.hardyson.sophamtning.ui.components.ScreenScaffold
import se.hardyson.sophamtning.ui.components.SearchingRow
import se.hardyson.sophamtning.ui.kommun.TechnicalErrorCard

/** "Välj område igen": hämtar områdena när skärmen öppnas och visar sedan områdesvalet för kommunen. */
@Composable
fun ReselectAreaScreen(key: ReselectArea, navigator: AppNavigator) {
    val dependencies = LocalAppDependencies.current
    val vm: ReselectAreaViewModel = viewModel { ReselectAreaViewModel(dependencies, key.address) }
    val phase by vm.phase.collectAsStateWithLifecycle()
    when (val current = phase) {
        ReselectAreaViewModel.Phase.Closed -> {
            LaunchedEffect(key) { navigator.back() }
            ScreenScaffold(title = stringResource(R.string.area_choose_title), onBack = { navigator.back() }) {}
        }
        ReselectAreaViewModel.Phase.Loading -> ScreenScaffold(title = stringResource(R.string.area_choose_title), onBack = { navigator.back() }) { padding ->
            Box(Modifier.fillMaxSize().padding(padding), contentAlignment = Alignment.Center) {
                SearchingRow(stringResource(R.string.reselect_loading))
            }
        }
        ReselectAreaViewModel.Phase.Failed -> ScreenScaffold(title = stringResource(R.string.area_choose_title), onBack = { navigator.back() }) { padding ->
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(padding).padding(horizontal = PageMargin).padding(top = 8.dp)) {
                TechnicalErrorCard(vm::retry)
            }
        }
        is ReselectAreaViewModel.Phase.Loaded ->
            AreaPickerView(stringResource(R.string.area_picker_title, current.title), current.place, current.held, navigator)
    }
}

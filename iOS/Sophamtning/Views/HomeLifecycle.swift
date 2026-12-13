import SophamtningDesign
import SophamtningKit
import SwiftUI

/// Det som hemskärmen kör medan den visas: hämtning vid start och när appen blir aktiv, påminnelserna och hushållets
/// ändringar. Båda layouterna (`HomeView` och `WideHomeView`) har den, så att inget av det beror på fönstrets bredd.
struct HomeLifecycle: ViewModifier {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task {
                model.applyReminders()
                await model.refreshAll(manual: false)
            }
            .task {
                // Slås Live Activities på eller av i iOS medan appen lever räknas påminnelserna om.
                for await _ in LiveActivityEnablement.changes() {
                    model.applyReminders()
                }
            }
            // Ett hushåll i iCloud hämtas regelbundet medan appen är öppen, som reserv för tyst push. Brevlådan säger själv till.
            .task(id: scenePhase == .active && model.inHousehold && !model.invitesWithLink) {
                guard scenePhase == .active, model.inHousehold, !model.invitesWithLink else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: HouseholdLogic.liveFetchInterval)
                    guard !Task.isCancelled else { return }
                    await model.fetchHouseholdChanges()
                }
            }
            .onChange(of: scenePhase) { _, phase in
                // Påminnelserna räknas om när appen blir aktiv, och tillståndet läses om, så att ändringar i iOS Inställningar syns.
                if phase == .active {
                    model.applyReminders()
                    Task { await model.refreshAll(manual: false) }
                    // Som reserv för tyst push hämtas hushållets ändringar också när appen blir aktiv.
                    Task { await model.fetchHouseholdChanges() }
                } else if phase == .background {
                    // Bokar nästa bakgrundsuppdatering, tidigast om en timme.
                    BackgroundRefresh.schedule()
                }
            }
    }
}

extension View {
    /// Hemskärmens uppgifter, i båda layouterna.
    func homeLifecycle(model: AppModel) -> some View {
        modifier(HomeLifecycle(model: model))
    }
}

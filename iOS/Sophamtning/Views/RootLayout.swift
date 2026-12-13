import SophamtningDesign
import SophamtningKit
import SwiftUI
import UIKit

/// Väljer hemskärmens layout efter fönstrets bredd: `HomeView` när den är smal (iPhone, och iPad i smal Split View eller
/// Slide Over) och `WideHomeView` när den är bred. Den valda adressen sparas i scenen, så att den finns kvar när fönstret
/// byter bredd.
struct RootLayout: View {
    let model: AppModel
    let entrance: StartEntrance
    let onEntranceFinished: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Den valda adressen som `WideLayout.storageID`. Används bara för att känna igen adressen, och tolkas aldrig.
    @SceneStorage("hem.valdAdress") private var storedSelection = ""
    /// Sant när scenen har visats i den här processen. Vid start väljs alltid huvudadressen.
    @State private var launched = false

    private static let isPad = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        Group {
            // Vid ett lagringsfel visas felet som på iPhone, aldrig som ett tomt läge. En stor iPhone liggande har också
            // bred storleksklass, men iPhone behåller alltid sin layout.
            if Self.isPad, sizeClass == .regular, model.storageProblem == nil {
                WideHomeView(model: model, entrance: entrance, onEntranceFinished: onEntranceFinished, storedSelection: $storedSelection, restoresSelection: launched)
            } else {
                HomeView(model: model, entrance: entrance, onEntranceFinished: onEntranceFinished, onOpenAddress: { key in
                    // En adress som öppnas i smal bredd på iPad blir vald i den breda layouten.
                    if Self.isPad { storedSelection = WideLayout.storageID(for: key) }
                })
            }
        }
        .onAppear {
            guard !launched else { return }
            launched = true
            // Startar scenen smal finns ingen bred vy som har valt huvudadressen. Ett val från en tidigare start glöms.
            if !Self.isPad || sizeClass != .regular { storedSelection = "" }
        }
    }
}

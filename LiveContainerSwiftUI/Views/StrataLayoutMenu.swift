import SwiftUI

/// The icon-only Layout button's choices in Shelf, Arcade and Switchboard.
struct StrataLayoutMenu<Icon: View>: View {
    let chooseInterface: () -> Void
    let addGame: () -> Void
    let jitSetup: () -> Void
    let categories: () -> Void
    @ViewBuilder let icon: () -> Icon
    var body: some View {
        Menu {
            Button("Choose Interface", systemImage: "square.grid.3x3.fill", action: chooseInterface)
            Button("Add game", systemImage: "plus.circle", action: addGame)
            Button("JIT setup", systemImage: "bolt.fill", action: jitSetup)
            Button("Categories & visibility", systemImage: "tag", action: categories)
        } label: { icon() }
            .accessibilityLabel("Layout")
            .accessibilityIdentifier("strata.layoutMenu")
    }
}

import SwiftUI

/// The icon-only Layout button's choices in Shelf, Arcade and Switchboard.
struct StrataLayoutMenu<Icon: View>: View {
    let chooseInterface: () -> Void
    let addGame: () -> Void
    let jitSetup: () -> Void
    let categories: () -> Void
    let customize: () -> Void
    @ViewBuilder let icon: () -> Icon
    @ObservedObject private var display = StrataExternalDisplay.shared
    var body: some View {
        Menu {
            if display.canSend { Button("Show on external display", systemImage: "tv") { display.showOnExternal() } }
            Button("Add game", systemImage: "plus.circle", action: addGame)
            Button("Customize", systemImage: "paintbrush", action: customize)
            Button("Categories & visibility", systemImage: "tag", action: categories)
            Button("Choose Interface", systemImage: "square.grid.3x3.fill", action: chooseInterface)
            Button("JIT setup", systemImage: "bolt.fill", action: jitSetup)
        } label: { icon() }
            .strataFixedMenuOrder()
            .accessibilityLabel("Layout")
            .accessibilityIdentifier("strata.layoutMenu")
    }
}

extension View {
    /// Keeps menu items in the written order, even when the menu opens upward.
    @ViewBuilder func strataFixedMenuOrder() -> some View {
        if #available(iOS 16.0, *) { menuOrder(.fixed) } else { self }
    }
}

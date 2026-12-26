import SwiftUI

/// Adds a web game or an installed iPhone game to the library.
struct StrataAddGameView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var address = ""
    @State private var image: UIImage?
    @State private var choosingImage = false
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        NavigationView {
            Form {
                Section {
                    StrataPageLink { StrataInstalledAppPicker() } label: { Label("Choose iPhone games", systemImage: "iphone") }
                } header: { Text("iPhone game") } footer: { Text("Adds a game already installed on this iPhone. It opens normally in iOS. If it isn't listed, search for it by name.") }
                Section {
                    TextField("Game name", text: $name)
                    TextField("Web address, e.g. example.com/game", text: $address)
                        .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
                    Button("Choose icon from Photos") { choosingImage = true }
                    if let image { Image(uiImage: image).resizable().scaledToFit().frame(height: 80) }
                    Button(saving ? "Adding…" : "Add web game") { Task { await addWebGame() } }
                        .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty || url == nil)
                        .accessibilityIdentifier("addGame.web")
                } header: { Text("Web game") } footer: { Text("Plays full screen inside Strata. Most games need an internet connection.") }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Add game")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(isPresented: $choosingImage) { LiveBoardWallpaperPicker { picked in image = picked; choosingImage = false } }
        }.navigationViewStyle(.stack)
    }
    /// The typed web address; a bare one gets https added.
    private var url: URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), StrataWebGame.isWebAddress(url), let host = url.host, host.contains(".") else { return nil }
        return url
    }
    private func addWebGame() async {
        guard let url else { return }
        saving = true; defer { saving = false }
        var icon = image
        // Many web games publish a home-screen icon at this address.
        if icon == nil, let iconURL = URL(string: "/apple-touch-icon.png", relativeTo: url),
           let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: iconURL, timeoutInterval: 6)) {
            icon = UIImage(data: data)
        }
        do {
            try StrataPhoneApps.shared.save(.init(name: name, target: url.absoluteString, shortcut: false), image: icon)
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

import SwiftUI

/// Opens an app's data folder in Files, like LiveContainer's "Open Data Folder".
@MainActor enum StrataGameFolder {
    static let title = "Open Game Folder"
    /// nil when Files cannot reach it: iPhone apps, shared apps, or an app with no data folder yet.
    static func url(_ app: LCAppModel) -> URL? {
        guard !(app.appInfo is StrataPhoneAppInfo), !(app.appInfo is BuiltInSideStoreAppInfo), !app.uiIsShared,
              let folder = app.uiSelectedContainer?.folderName ?? app.uiDefaultDataFolder else { return nil }
        var parts = URLComponents(url: LCPath.dataPath.appendingPathComponent(folder), resolvingAgainstBaseURL: false)
        parts?.scheme = "shareddocuments"
        return parts?.url
    }
    static func open(_ app: LCAppModel) {
        if let url = url(app) { UIApplication.shared.open(url) }
    }
}

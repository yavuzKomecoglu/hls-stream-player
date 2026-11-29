import AppKit
import SwiftUI

enum AppInfo {
    static let name = "HLS Stream Player"
    static var aboutMessage: String { String(localized: "Bu uygulama, herkesin kendi HLS ve M3U yayın listelerini sade ve şık bir arayüzle izleyebilmesi için açık kaynak olarak geliştirilmiştir. İyi seyirler yo :)") }
    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return String(localized: "Sürüm \(short) (\(build))")
    }

    /// Standard macOS About panel with our message as credits.
    static func showAboutPanel() {
        let credits = NSAttributedString(
            string: aboutMessage,
            attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.secondaryLabelColor]
        )
        NSApp.orderFrontStandardAboutPanel(options: [.applicationName: name, .credits: credits])
        NSApp.activate(ignoringOtherApps: true)
    }
}

/// "Hakkında" tab of the Settings window.
struct AboutView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text(AppInfo.name).font(.system(size: 26, weight: .bold))
            Text(AppInfo.version).font(.callout).foregroundStyle(.secondary)
            Text(AppInfo.aboutMessage)
                .font(.body)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
                .padding(.top, 4)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

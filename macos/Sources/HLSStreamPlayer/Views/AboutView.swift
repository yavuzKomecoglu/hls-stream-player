import AppKit
import SwiftUI

enum AppInfo {
    static let name = "HLS Stream Player"
    /// The Mac App Store version: see the AppStore configuration in project.yml.
    #if APPSTORE
    static let isAppStore = true
    #else
    static let isAppStore = false
    #endif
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
    private let updates = MacServices.shared.updates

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
            if !AppInfo.isAppStore { updateRow.padding(.top, 6) }
            Button("Açık Kaynak Lisansları") {
                if let url = Bundle.main.url(forResource: "ThirdPartyLicenses", withExtension: "txt") { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(.link)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var updateRow: some View {
        if let version = updates.available {
            Text("Yeni sürüm: \(version)").font(.headline)
            Button("İndirme Sayfasını Aç") { updates.openDownloadPage() }.buttonStyle(.borderedProminent)
        } else {
            Button("Güncellemeleri Denetle") { Task { await updates.check() } }.disabled(updates.status == .checking)
            switch updates.status {
            case .idle: EmptyView()
            case .checking: ProgressView().controlSize(.small)
            case .upToDate: Text("En son sürümü kullanıyorsunuz.").font(.caption).foregroundStyle(.secondary)
            case .failed: Text("Denetlenemedi. İnternet bağlantınızı kontrol edin.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

import AppKit
import SwiftUI

/// The app's UI language. By default it follows the system (Turkish when the system prefers Turkish, English
/// otherwise — English is the development region, so any other language falls back to it). A choice made in
/// Settings › Genel is stored as this app's own `AppleLanguages` override and takes effect after a relaunch.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case turkish = "tr"
    case english = "en"

    var id: String { rawValue }

    private static let choiceKey = "app.language"

    /// The choice saved in Settings.
    static var stored: AppLanguage {
        UserDefaults.standard.string(forKey: choiceKey).flatMap(AppLanguage.init(rawValue:)) ?? .system
    }

    /// The choice in effect for this run (a change only applies after a relaunch).
    static let atLaunch = stored

    /// Saves the choice: sets or removes the app-level `AppleLanguages` override.
    static func apply(_ choice: AppLanguage) {
        let defaults = UserDefaults.standard
        if choice == .system {
            defaults.removeObject(forKey: "AppleLanguages")
            defaults.removeObject(forKey: choiceKey)
        } else {
            defaults.set([choice.rawValue], forKey: "AppleLanguages")
            defaults.set(choice.rawValue, forKey: choiceKey)
        }
    }

    /// Opens the app again and quits this copy.
    @MainActor static func relaunch() {
        // A second copy is started first: the sandbox of the App Store version allows no helper process that waits.
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, _ in
            guard app != nil else { return }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}

extension Locale {
    /// Locale for formatted dates: the language the UI is shown in (which can differ from the system language,
    /// e.g. English UI on a German system) with the user's region.
    static let app: Locale = {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let current = Locale.current
        if current.language.languageCode?.identifier == language { return .autoupdatingCurrent }
        if let region = current.region?.identifier { return Locale(identifier: "\(language)_\(region)") }
        return Locale(identifier: language)
    }()
}

/// "Genel" tab of the Settings window: the language picker and in-app animations.
struct GeneralSettingsView: View {
    @State private var choice = AppLanguage.stored
    @Bindable private var settings = MacSettings.shared
    private let launchChoice = AppLanguage.atLaunch

    var body: some View {
        Form {
            Section {
                Picker(selection: $choice) {
                    Text("Sistem").tag(AppLanguage.system)
                    Text(verbatim: "Türkçe").tag(AppLanguage.turkish)
                    Text(verbatim: "English").tag(AppLanguage.english)
                } label: {
                    Text(verbatim: "Dil / Language")
                }
                .onChange(of: choice) { _, newValue in AppLanguage.apply(newValue) }
                if choice != launchChoice {
                    HStack {
                        Text("Dil değişikliği uygulama yeniden başlatıldığında geçerli olur.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Şimdi Yeniden Başlat") { AppLanguage.relaunch() }
                    }
                }
            } footer: {
                Text("“Sistem” seçiliyken uygulama, sistem dili Türkçe ise Türkçe, değilse İngilizce görünür.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Uygulama içi animasyonlar", isOn: $settings.animations)
            } footer: {
                Text("Sayfa geçişleri ve üzerine gelme efektleri. Sistem Ayarları › Erişilebilirlik'te “Hareketi azalt” açıksa animasyonlar zaten kapalıdır.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !AppInfo.isAppStore { Section {
                Toggle("Yeni sürümleri denetle", isOn: $settings.updateCheck)
            } footer: {
                Text("Günde bir kez GitHub'daki son sürüm numarasına bakar; kendiliğinden hiçbir şey indirmez.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } }
        }
        .formStyle(.grouped)
    }
}

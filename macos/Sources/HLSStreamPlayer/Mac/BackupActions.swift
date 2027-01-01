import AppKit
import StreamCore
import UniformTypeIdentifiers

/// "Back Up…" / "Restore…": the panels and messages around `Backup`.
@MainActor
enum BackupActions {
    static func save(_ model: AppModel) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "HLS Stream Player \(Date().formatted(.iso8601.year().month().day())).json"
        panel.message = String(localized: "Yedek; playlist adreslerinizi ve Xtream şifrelerinizi okunabilir halde içerir. Başkalarıyla paylaşmayın.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Backup(entries: model.syncEntries()).encoded().write(to: url, options: .atomic)
            // It holds passwords: readable by this user only.
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch {
            show(String(localized: "Yedek kaydedilemedi"), error.localizedDescription, style: .warning)
        }
    }

    static func restore(_ model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = String(localized: "Yedekteki playlist'ler, favoriler ve kaldığınız yerler mevcut olanlara eklenir; hiçbir şey silinmez.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let (result, missing) = model.restore(try Backup.decode(Data(contentsOf: url)))
            var text = LocalSync.summary(result)
            if !missing.isEmpty { text += "\n\n" + String(localized: "Dosyası bulunamadığı için eklenmeyenler: \(missing.joined(separator: ", "))") }
            show(String(localized: "Yedek yüklendi"), text, style: .informational)
        } catch Backup.ReadError.notABackup {
            show(String(localized: "Yedek yüklenemedi"), String(localized: "Bu dosya bir HLS Stream Player yedeği değil."), style: .warning)
        } catch Backup.ReadError.tooNew {
            show(String(localized: "Yedek yüklenemedi"), String(localized: "Bu yedek daha yeni bir sürümle alınmış. Önce uygulamayı güncelleyin."), style: .warning)
        } catch {
            show(String(localized: "Yedek yüklenemedi"), error.localizedDescription, style: .warning)
        }
    }

    private static func show(_ title: String, _ text: String, style: NSAlert.Style) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = style
        alert.runModal()
    }
}

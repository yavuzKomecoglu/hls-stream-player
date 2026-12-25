import StreamCore
import SwiftUI

/// Settings › Playback: the optional Advanced Playback options (next episode, reconnect, freeze detection, engine).
/// Saved at once; the player reads them when the next stream opens.
struct PlaybackSettingsView: View {
    @State private var settings = PlaybackSettings.load()

    var body: some View {
        Form {
            Section {
                Toggle("Sonraki bölümü otomatik oynat", isOn: $settings.autoNext)
                Toggle("Sonraki Bölüm butonu", isOn: $settings.showNext)
                Picker("Geri sayım süresi", selection: $settings.nextSeconds) {
                    ForEach(PlaybackSettings.nextChoices, id: \.self) { n in
                        Text(n % 60 == 0 ? String(localized: "\(n / 60) dk") : String(localized: "\(n) sn")).tag(n)
                    }
                }
                .disabled(!settings.showNext)
                Picker("Buton rengi", selection: $settings.nextColor) {
                    Text("Beyaz").tag(PlaybackSettings.NextColor.white)
                    Text("Koyu").tag(PlaybackSettings.NextColor.dark)
                    Text("Mavi").tag(PlaybackSettings.NextColor.blue)
                    Text("Yeşil").tag(PlaybackSettings.NextColor.green)
                    Text("Mor").tag(PlaybackSettings.NextColor.purple)
                    Text("Kırmızı").tag(PlaybackSettings.NextColor.red)
                }
                .disabled(!settings.showNext)
            } header: {
                Text("Sonraki bölüm")
            } footer: {
                Text("Bölüm bitince dizinin sonraki bölümüne, sezon bitince sonraki sezona geçer. Buton, bölümün bitmesine bu kadar kala görünür.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Otomatik yeniden bağlan", isOn: $settings.reconnect)
                Group {
                    Picker("Deneme sayısı", selection: $settings.retries) {
                        ForEach(PlaybackSettings.retryChoices, id: \.self) { n in
                            Text(n == 0 ? String(localized: "Sınırsız") : "\(n)").tag(n)
                        }
                    }
                    Picker("Denemeler arası bekleme", selection: $settings.delay) {
                        ForEach(PlaybackSettings.delayChoices, id: \.self) { n in Text("\(n) sn").tag(n) }
                    }
                    Picker("Donan canlı yayını yeniden başlat", selection: $settings.freeze) {
                        ForEach(PlaybackSettings.freezeChoices, id: \.self) { n in
                            Text(n == 0 ? String(localized: "Kapalı") : String(localized: "\(n) sn")).tag(n)
                        }
                    }
                }
                .disabled(!settings.reconnect)
            } header: {
                Text("Yeniden bağlanma")
            } footer: {
                Text("Yayın kesilirse, açılamazsa veya canlı yayın hata vermeden donarsa yeniden dener. Değişiklikler bir sonraki yayında geçerli olur.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("Oynatma motoru", selection: $settings.engine) {
                    Text("Otomatik").tag(PlaybackSettings.Engine.automatic)
                    Text(verbatim: "VLC").tag(PlaybackSettings.Engine.vlc)
                    Text(verbatim: "AVFoundation").tag(PlaybackSettings.Engine.avFoundation)
                }
                Text(engineHelp).font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("Varsayılanlara Dön") { settings = PlaybackSettings() }
                    .disabled(settings == PlaybackSettings())
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings) { _, new in new.save() }
    }

    private var engineHelp: String {
        switch settings.engine {
        case .automatic: String(localized: "VLC; HDR başlıklarda (HLS, MP4) HDR görüntü için AVFoundation.")
        case .vlc: String(localized: "Her biçimi açar (MPEG-TS, MKV…); bazı canlı yayınlarda daha kararlı.")
        case .avFoundation: String(localized: "HLS ve MP4'te Apple'ın oynatıcısı (AirPlay, HDR); diğer biçimler VLC ile açılır.")
        }
    }
}

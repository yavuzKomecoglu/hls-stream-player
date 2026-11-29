import AppKit
import StreamCore
import SwiftUI

// MARK: - Menu bar

/// The menu bar extra: what is playing with its controls, favorite channels, recently watched and shortcuts.
struct MenuBarView: View {
    let services: MacServices
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    private var model: AppModel { services.model }
    private var player: PlayerController { services.player }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let item = player.current { nowPlaying(item) }

            let channels = Array((model.favorites(of: .live) + model.recentChannels.filter { !model.isFavorite($0) }).prefix(8))
            if !channels.isEmpty {
                section("Favori Kanallar")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(channels) { channel in
                        Button { services.play(channel) } label: {
                            VStack(spacing: 3) {
                                CachedImage(url: channel.logo, maxPixelSize: 128) {
                                    Text(String(channel.name.prefix(2))).font(.system(size: 11, weight: .bold))
                                }
                                .frame(width: 44, height: 30)
                                Text(channel.name).font(.system(size: 9.5)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(channel.id == player.current?.id ? .white.opacity(0.2) : .white.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help(channel.name)
                    }
                }
            }

            let resume = Array(model.continueWatching.prefix(3))
            if !resume.isEmpty {
                section("İzlemeye Devam Et")
                ForEach(resume) { item in
                    Button { services.play(item) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.circle.fill").foregroundStyle(.secondary)
                            Text(item.type == .series ? "\(item.seriesName ?? item.name) · \(episodeLabel(item))" : item.name).lineLimit(1)
                            Spacer()
                            if let position = model.resumePosition(for: item) {
                                Text(formatTime(position)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()
            HStack(spacing: 6) {
                menuButton("Hızlı Arama", "magnifyingglass") { services.palette.show() }
                menuButton("Çoklu İzleme", "square.grid.2x2") { services.showMultiview() }
                menuButton("Aç", "macwindow") { services.showMain() }
            }
            HStack {
                Button("Ayarlar…") {
                    NSApp.activate(ignoringOtherApps: true)
                    openSettings()
                }
                Spacer()
                Button("Çık") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
            .font(.system(size: 12))
        }
        .padding(14)
        .frame(width: 340)
        .onAppear { if services.openWindowAction == nil { services.openWindowAction = openWindow } }
    }

    private func nowPlaying(_ item: PlaylistItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                CachedImage(url: item.logo, maxPixelSize: 160) { EmptyArtwork(title: item.name, showsTitle: false) }
                    .frame(width: 54, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.type == .series ? (item.seriesName ?? item.name) : item.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        if player.isLive { Circle().fill(.red).frame(width: 6, height: 6) }
                    }
                    Text(item.type == .series ? NowPlayingCenter.episodeText(item) : item.group)
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            HStack(spacing: 2) {
                control("backward.end.fill") { player.playPrevious() }.disabled(!player.hasPrevious)
                control(player.isPlaying ? "pause.fill" : "play.fill", size: 16) { player.togglePause() }
                control("forward.end.fill") { player.playNext() }.disabled(!player.hasNext)
                Spacer()
                control("pip.enter") {
                    services.showPlayer()
                    NotificationCenter.default.post(name: .toggleMiniPlayer, object: nil)
                }.help("Mini oynatıcı")
                control("macwindow") { services.showPlayer() }.help("Oynatıcıyı göster")
                control("stop.fill") { player.stop(); MacServices.window(id: "player")?.close() }.help("Durdur")
            }
            if let remaining = player.sleepRemaining {
                Label("Uyku zamanlayıcısı: \(formatTime(remaining))", systemImage: "moon.zzz.fill").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.06)))
    }

    private func section(_ title: LocalizedStringKey) -> some View {
        Text(title).textCase(.uppercase).font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
    }

    private func control(_ icon: String, size: CGFloat = 13, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .semibold)).frame(width: 30, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func menuButton(_ title: LocalizedStringKey, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold))
                Text(title).font(.system(size: 10.5))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Settings

struct MacFeaturesSettings: View {
    @Bindable private var settings = MacSettings.shared

    var body: some View {
        Form {
            Section("Çentik ve menü çubuğu") {
                Toggle("Çentik adası (çentikli MacBook'larda)", isOn: $settings.notchIsland)
                Toggle("Adada bildirim balonları", isOn: $settings.islandToasts)
                Toggle("Menü çubuğu simgesi", isOn: $settings.menuBarIcon)
                Toggle("Pencereler kapanınca menü çubuğunda çalışmaya devam et", isOn: $settings.stayInMenuBar)
                    .disabled(!settings.menuBarIcon)
            }
            Section("Kontrol") {
                Toggle("Her yerden Hızlı Arama: ⌃⌥Space", isOn: $settings.globalHotKey)
                Toggle("Trackpad hareketleri (kaydır: kanal / sarma, dikey: ses, kıstır: tam ekran)", isOn: $settings.trackpadGestures)
            }
            Section("Otomatik") {
                Toggle("Ekran kilitlenince, kapak kapanınca ve uykuda duraklat", isOn: $settings.pauseOnLock)
                Toggle("Favori dizilerde yeni bölüm bildirimi", isOn: $settings.newEpisodeAlerts)
            }
            Section {
                Text("Widget'lar: masaüstüne sağ tıklayın › Widget'ları Düzenle › HLS Stream Player. Siri ve Kestirmeler: \"HLS Stream Player ile TRT 1 aç\". Odak filtreleri: Sistem Ayarları › Odak › bir odak › Odak Filtreleri.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

struct SyncSettingsView: View {
    let server: LocalSyncServer

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "iphone.and.arrow.forward").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("iPhone ile Eşitle").font(.title2.bold())
            Text("Playlist'ler, favoriler, izleme geçmişi ve kaldığınız yerler aynı Wi-Fi ağındaki iPhone'unuzla iki yönlü eşitlenir. iPhone'da: Ayarlar › Mac ile Eşitle.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)

            switch server.status {
            case .idle:
                Button("Eşitlemeyi Başlat") { server.start() }.buttonStyle(.borderedProminent).controlSize(.large)
            case .waiting, .syncing, .done, .failed:
                VStack(spacing: 6) {
                    Text("Eşitleme kodu").font(.caption).foregroundStyle(.secondary)
                    Text(server.code.map { String($0) }.joined(separator: " "))
                        .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        .textSelection(.enabled)
                }
                statusLine
                Button("Durdur") { server.stop() }
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear { server.stop() }
    }

    @ViewBuilder private var statusLine: some View {
        switch server.status {
        case .waiting: Label("iPhone bekleniyor… Bağlantı uçtan uca şifrelidir.", systemImage: "antenna.radiowaves.left.and.right")
        case .syncing(let device): Label("\(device) ile eşitleniyor…", systemImage: "arrow.triangle.2.circlepath")
        case .done(let text): Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let text): Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .idle: EmptyView()
        }
    }
}

/// Settings › Kumanda: the pairing code the iPhone (and through it the Apple Watch) needs to control this Mac.
struct RemoteSettingsView: View {
    let server: RemoteServer
    @Bindable private var settings = MacSettings.shared
    @State private var confirmNewCode = false

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "applewatch.radiowaves.left.and.right").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("iPhone ve Apple Watch Kumandası").font(.title2.bold())
            Text("Aynı Wi-Fi ağındaki iPhone'dan ve ona bağlı Apple Watch'tan bu Mac'teki oynatıcıyı yönetin: duraklat, kanal değiştir, ses, uyku zamanlayıcısı, favori kanalı aç. iPhone'da: Ayarlar › Mac Kumandası.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 480)

            Toggle("Kumandaya izin ver", isOn: $settings.remoteControl).toggleStyle(.switch)

            if settings.remoteControl {
                VStack(spacing: 6) {
                    Text("Eşleştirme kodu").font(.caption).foregroundStyle(.secondary)
                    Text(server.code.map { String($0) }.joined(separator: " "))
                        .font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                        .textSelection(.enabled)
                }
                statusLine
                Button("Yeni Kod Oluştur…") { confirmNewCode = true }
                    .confirmationDialog("Yeni kod oluşturulsun mu?", isPresented: $confirmNewCode) {
                        Button("Yeni Kod Oluştur", role: .destructive) { server.regenerateCode() }
                    } message: {
                        Text("Eşleşmiş iPhone'ların yeni kodu girmesi gerekir.")
                    }
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var statusLine: some View {
        switch server.status {
        case .listening:
            if let last = server.lastClient {
                Label("Son komut: \(last.formatted(.relative(presentation: .named).locale(.app)))", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Label("Hazır. Kod bir kez girilir, bağlantı uçtan uca şifrelidir.", systemImage: "antenna.radiowaves.left.and.right")
            }
        case .paused(let text), .failed(let text):
            Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .off:
            EmptyView()
        }
    }
}

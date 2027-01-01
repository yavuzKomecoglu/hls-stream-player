import StreamCore
import SwiftUI
import UniformTypeIdentifiers

struct AddPlaylistSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    enum Kind: String, CaseIterable { case xtream = "Xtream Codes", url = "M3U URL", file = "M3U Dosyası" }

    @State private var kind: Kind = .xtream
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var name = ""
    @State private var urlText = ""
    @State private var fileURL: URL?
    @State private var userAgent = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showFileImporter = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Playlist Ekle").font(.title2.bold())

            Picker("Kaynak", selection: $kind) {
                ForEach(Kind.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Form {
                TextField("Ad", text: $name, prompt: Text("Örn. Ev Listesi"))
                switch kind {
                case .xtream:
                    TextField("Sunucu", text: $server, prompt: Text("http://sunucu.com:8080"))
                        .onChange(of: server) { fillFromPanelLink() }
                    TextField("Kullanıcı adı", text: $username)
                    SecureField("Şifre", text: $password)
                    TextField("User-Agent", text: $userAgent, prompt: Text("İsteğe bağlı"))
                    Text("İpucu: Sağlayıcınızın verdiği get.php?username=…&password=… linkini Sunucu alanına yapıştırabilirsiniz.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .url:
                    TextField("M3U adresi", text: $urlText, prompt: Text("http://sunucu:8080/get.php?username=…&type=m3u_plus"))
                    TextField("User-Agent", text: $userAgent, prompt: Text("İsteğe bağlı"))
                case .file:
                    LabeledContent("Dosya") {
                        HStack {
                            Text(fileURL?.lastPathComponent ?? String(localized: "Seçilmedi")).foregroundStyle(fileURL == nil ? .secondary : .primary)
                            Button("Seç…") { showFileImporter = true }
                        }
                    }
                }
            }
            .formStyle(.columns)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.callout)
            }

            HStack {
                if isLoading {
                    ProgressView().controlSize(.small)
                    Text(kind == .xtream ? "Giriş yapılıyor ve kanal/film/dizi listeleri indiriliyor…" : "Playlist indiriliyor ve işleniyor…")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Vazgeç", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Ekle") { Task { await add() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd || isLoading)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onChange(of: MacServices.shared.offeredPlaylist, initial: true) { _, url in if let url { fill(from: url) } }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [UTType(filenameExtension: "m3u") ?? .data, UTType(filenameExtension: "m3u8") ?? .data, .plainText, .data]) { result in
            if case .success(let url) = result {
                fileURL = url
                if name.isEmpty { name = url.deletingPathExtension().lastPathComponent }
            }
        }
    }

    /// Takes over a playlist that was dropped on the window or opened from Finder.
    private func fill(from url: URL) {
        MacServices.shared.offeredPlaylist = nil
        guard !isLoading else { return }
        errorMessage = nil
        if url.isFileURL {
            kind = .file
            fileURL = url
            name = url.deletingPathExtension().lastPathComponent
        } else if let credentials = XtreamCredentials.parse(server: url.absoluteString) {
            kind = .xtream
            server = credentials.server.absoluteString
            username = credentials.username
            password = credentials.password
            name = credentials.server.host() ?? ""
        } else {
            kind = .url
            urlText = url.absoluteString
            name = url.host() ?? ""
        }
    }

    private var parsedURL: URL? {
        let trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else { return nil }
        return url
    }

    private var credentials: XtreamCredentials? {
        XtreamCredentials.parse(server: server, username: username.trimmingCharacters(in: .whitespaces),
                                password: password.trimmingCharacters(in: .whitespaces))
    }

    /// Pasting a full panel link (get.php / player_api.php with username & password) fills all fields.
    private func fillFromPanelLink() {
        guard server.contains("username="), let creds = XtreamCredentials.parse(server: server) else { return }
        server = creds.server.absoluteString
        username = creds.username
        password = creds.password
        if name.isEmpty { name = creds.server.host() ?? "" }
    }

    private var canAdd: Bool {
        switch kind {
        case .xtream: credentials != nil
        case .url: parsedURL != nil
        case .file: fileURL != nil
        }
    }

    private func add() async {
        let location: PlaylistSource.Location
        switch kind {
        case .xtream:
            guard let credentials else { return }
            location = .xtream(credentials)
        case .url:
            guard let url = parsedURL else { return }
            location = .remote(url)
        case .file:
            guard let url = fileURL else { return }
            location = .file(url)
        }
        let finalName = name.trimmingCharacters(in: .whitespaces).isEmpty
            ? (kind == .xtream ? credentials?.server.host() : parsedURL?.host() ?? fileURL?.lastPathComponent) ?? "Playlist"
            : name.trimmingCharacters(in: .whitespaces)
        let ua = userAgent.trimmingCharacters(in: .whitespaces)

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let accessing = fileURL?.startAccessingSecurityScopedResource() ?? false
        defer { if accessing { fileURL?.stopAccessingSecurityScopedResource() } }

        do {
            try await model.addSource(PlaylistSource(name: finalName, location: location, userAgent: ua.isEmpty ? nil : ua))
            if case .file(let url) = location { FileAccess.remember(url) }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: UUID?
    @State private var showAdd = false
    @State private var renaming: PlaylistSource?
    @State private var newName = ""
    @State private var guideSource: PlaylistSource?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Playlist'ler").font(.headline)
            List(model.sources, selection: $selection) { source in
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name)
                    Text(locationText(source)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    if let account = source.account {
                        Text(accountText(account)).font(.caption2).foregroundStyle(.secondary)
                    }
                    if let date = source.lastUpdated {
                        Text("Son güncelleme: \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .app)))")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
                .tag(source.id)
                .contextMenu {
                    Button("Yeniden Adlandır") { startRename(source) }
                    Button("Yenile") { Task { await model.refresh(source) } }
                    Button("Sil", role: .destructive) { model.removeSource(source) }
                }
            }
            .frame(minHeight: 220)

            HStack {
                Button("Ekle…", systemImage: "plus") { showAdd = true }
                Button("Yeniden Adlandır") { if let s = selected { startRename(s) } }.disabled(selected == nil)
                Button("Yenile", systemImage: "arrow.clockwise") { if let s = selected { Task { await model.refresh(s) } } }
                    .disabled(selected == nil)
                Button("Rehber…") { guideSource = selected }.disabled(selected == nil)
                Spacer()
                Button("Sil", systemImage: "trash", role: .destructive) { if let s = selected { model.removeSource(s) } }
                    .disabled(selected == nil)
            }

            Divider()
            HStack {
                Text("Playlist'ler, favoriler, geçmiş ve kaldığınız yerler").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Yedekle…") { BackupActions.save(model) }.disabled(model.sources.isEmpty)
                Button("Yedekten Yükle…") { BackupActions.restore(model) }
            }
        }
        .padding(20)
        .frame(width: 560, height: 400)
        .sheet(isPresented: $showAdd) { AddPlaylistSheet() }
        .sheet(item: $guideSource) { GuideSettingsSheet(source: $0) }
        .alert("Yeniden Adlandır", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Ad", text: $newName)
            Button("Kaydet") { if let r = renaming { model.renameSource(r, to: newName) } }
            Button("Vazgeç", role: .cancel) {}
        }
    }

    private var selected: PlaylistSource? { model.sources.first { $0.id == selection } }

    private func startRename(_ source: PlaylistSource) {
        newName = source.name
        renaming = source
    }

    private func locationText(_ source: PlaylistSource) -> String {
        switch source.location {
        case .remote(let url): url.absoluteString
        case .file(let url): url.path
        case .xtream(let c): "Xtream · \(c.username)@\(c.server.absoluteString)"
        }
    }

    private func accountText(_ account: XtreamAccount) -> String {
        var parts: [String] = []
        if let date = account.expiresAt { parts.append(String(localized: "Bitiş: \(date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: .app)))")) } else { parts.append(String(localized: "Süresiz")) }
        if let max = account.maxConnections { parts.append(String(localized: "Bağlantı: \(account.activeConnections ?? 0)/\(max)")) }
        if account.isTrial { parts.append(String(localized: "Deneme")) }
        return parts.joined(separator: " · ")
    }
}

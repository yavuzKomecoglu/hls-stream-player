import StreamCore
import SwiftUI

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Binding var selection: LibrarySection?
    @Binding var showAddPlaylist: Bool

    var body: some View {
        List(selection: $selection) {
            Section {
                row(.home, count: nil)
                row(.live, count: model.library?.allLive.count)
                if model.guide.isAvailable, model.library?.allLive.isEmpty == false { row(.guide, count: nil) }
                row(.movies, count: model.library?.allMovies.count)
                row(.series, count: model.library?.allSeries.count)
            }
            Section("Kitaplığım") {
                row(.favorites, count: model.userState.favorites.count)
                row(.history, count: model.userState.history.count)
            }
        }
        .safeAreaInset(edge: .top) { playlistPicker.padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4) }
        .safeAreaInset(edge: .bottom) { statusBar }
    }

    private func row(_ section: LibrarySection, count: Int?) -> some View {
        Label {
            HStack {
                Text(section.title).font(.system(size: 14, weight: .medium))
                Spacer()
                if let count, count > 0 {
                    Text(count.formatted()).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiaryText).monospacedDigit()
                }
            }
        } icon: {
            Image(systemName: section.systemImage).font(.system(size: 14, weight: .medium))
        }
        .padding(.vertical, 3)
        .tag(section)
    }

    private var playlistPicker: some View {
        @Bindable var model = model
        return Menu {
            Picker("Playlist", selection: $model.selectedSourceID) {
                ForEach(model.sources) { Text($0.name).tag(Optional($0.id)) }
            }
            .pickerStyle(.inline)
            Divider()
            Button("Playlist Ekle…") { showAddPlaylist = true }
            SettingsLink { Text("Playlist'leri Yönet…") }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "play.tv.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 28, height: 28)
                    .background(.white, in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.selectedSource?.name ?? String(localized: "Playlist seçin")).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text("Playlist").font(.system(size: 10)).foregroundStyle(Theme.tertiaryText)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.tertiaryText)
            }
            .padding(8)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
    }

    @ViewBuilder private var statusBar: some View {
        HStack(spacing: 8) {
            switch model.loadState {
            case .loading:
                ProgressView().controlSize(.small)
                Text("Yükleniyor…")
            case .failed:
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                Text("Yüklenemedi")
            case .idle:
                if let date = model.selectedSource?.lastUpdated {
                    Text("Güncellendi \(date.formatted(.relative(presentation: .named).locale(.app)))").lineLimit(1)
                }
            }
            Spacer()
            Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help("Playlist'i yenile (⌘R)")
                .disabled(model.loadState == .loading)
        }
        .font(.caption)
        .foregroundStyle(Theme.tertiaryText)
        .padding(12)
    }
}

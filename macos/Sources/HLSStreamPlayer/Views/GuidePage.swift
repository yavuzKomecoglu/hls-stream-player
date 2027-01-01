import StreamCore
import SwiftUI

/// Programme guide: channels × three hours, moved two hours at a time. A click opens the channel.
struct GuidePage: View {
    @Environment(AppModel.self) private var model
    let library: MediaLibrary
    let search: String

    private enum Scope: Hashable { case all, favorites, category(String) }
    @State private var scope = Scope.all
    @State private var step = 0

    private static let span: TimeInterval = 3 * 3600
    private static let channelWidth: CGFloat = 210
    private static let steps = -1...12

    private var channels: [PlaylistItem] {
        let base: [PlaylistItem] = switch scope {
        case .all: Array(library.allLive)
        case .favorites: model.favorites(of: .live)
        case .category(let name): library.live.first { $0.name == name }.map { Array($0.items) } ?? []
        }
        let sorted = scope == .favorites || model.liveSort == .provider ? base : base.sorted(by: model.liveSort)
        let query = SearchText.fold(search.trimmingCharacters(in: .whitespaces))
        return query.isEmpty ? sorted : sorted.filter { SearchText.matches($0.searchKey, query) }
    }

    var body: some View {
        if model.guide.isAvailable {
            TimelineView(.everyMinute) { context in content(now: context.date) }
        } else {
            EmptyState(title: String(localized: "Bu listede rehber yok"), systemImage: "calendar.badge.exclamationmark",
                       message: String(localized: "Ayarlar › Playlist'ler › Rehber… ile bir XMLTV adresi ekleyebilirsiniz."))
        }
    }

    private func content(now: Date) -> some View {
        // Starts at the current half hour.
        let origin = Date(timeIntervalSince1970: (now.timeIntervalSince1970 / 1800).rounded(.down) * 1800)
        let start = origin.addingTimeInterval(Double(step) * 2 * 3600)
        let channels = channels
        return GeometryReader { geo in
            let width = max(300, geo.size.width - Self.channelWidth - 2 * Theme.pagePadding)
            VStack(alignment: .leading, spacing: 0) {
                controls.padding(.horizontal, Theme.pagePadding).padding(.vertical, 14)
                ruler(start, width: width).padding(.horizontal, Theme.pagePadding)
                if channels.isEmpty {
                    EmptyState(title: String(localized: "Kanal bulunamadı"), systemImage: "tv.slash").frame(maxWidth: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(channels) { item in
                                GuideRow(item: item, queue: channels, start: start, span: Self.span, now: now, channelWidth: Self.channelWidth, width: width)
                            }
                        }
                        .padding(.horizontal, Theme.pagePadding)
                        .padding(.bottom, 40)
                    }
                }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Picker("Kanallar", selection: $scope) {
                Text("Tüm Kanallar").tag(Scope.all)
                if !model.favorites(of: .live).isEmpty { Text("Favoriler").tag(Scope.favorites) }
                Divider()
                ForEach(library.live) { Text($0.name).tag(Scope.category($0.name)) }
            }
            .labelsHidden()
            .frame(maxWidth: 280)
            Spacer()
            Button { step -= 1 } label: { Label("2 saat geri", systemImage: "chevron.left") }
                .disabled(step <= Self.steps.lowerBound)
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Button("Şimdi") { step = 0 }.disabled(step == 0)
            Button { step += 1 } label: { Label("2 saat ileri", systemImage: "chevron.right") }
                .disabled(step >= Self.steps.upperBound)
                .keyboardShortcut(.rightArrow, modifiers: .command)
        }
    }

    private func ruler(_ start: Date, width: CGFloat) -> some View {
        HStack(spacing: 0) {
            Text(start.formatted(Date.FormatStyle(locale: .app).weekday(.abbreviated).day().month(.abbreviated)))
                .frame(width: Self.channelWidth, alignment: .leading)
            ForEach(0..<6) { i in
                Text(GuideRow.time(start.addingTimeInterval(Double(i) * 1800))).frame(width: width / 6, alignment: .leading)
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Theme.secondaryText)
        .padding(.bottom, 8)
    }
}

private struct GuideRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.play) private var play
    let item: PlaylistItem
    let queue: [PlaylistItem]
    let start: Date
    let span: TimeInterval
    let now: Date
    let channelWidth: CGFloat
    let width: CGFloat

    private enum Content { case loading, missing, list([EPGProgramme]) }
    @State private var content = Content.loading

    static func time(_ date: Date) -> String { date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: .app)) }

    /// The visible part of a programme, or of a gap between two.
    private struct Cell: Identifiable {
        var from: Date
        var to: Date
        var programme: EPGProgramme?
        var id: Date { from }
    }

    private var cells: [Cell] {
        guard case .list(let list) = content else { return [Cell(from: start, to: start + span)] }
        var out: [Cell] = []
        var at = start
        let end = start + span
        for p in list where p.end > at && p.start < end {
            if p.start > at { out.append(Cell(from: at, to: p.start)) }
            out.append(Cell(from: max(p.start, at), to: min(p.end, end), programme: p))
            at = min(p.end, end)
        }
        if at < end { out.append(Cell(from: at, to: end)) }
        return out
    }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                CachedImage(url: item.logo) { Image(systemName: "tv").foregroundStyle(Theme.tertiaryText) }
                    .frame(width: 46, height: 32)
                    .padding(4)
                    .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                Text(item.name).font(.system(size: 13, weight: .semibold)).lineLimit(2)
            }
            .frame(width: channelWidth, alignment: .leading)
            ZStack(alignment: .topLeading) {
                ForEach(cells) { cell($0) }
                let x = now.timeIntervalSince(start) / span
                if (0..<1).contains(x) {
                    Rectangle().fill(Theme.accent).frame(width: 2).offset(x: width * x).allowsHitTesting(false)
                }
            }
            .frame(width: width, alignment: .topLeading)
        }
        .frame(height: 58)
        // Again when the guide changed, and hourly for channels that stay on screen.
        .task(id: "\(item.id)|\(model.guide.revision)|\(Int(now.timeIntervalSince1970 / 3600))") {
            let list = await model.guide.programmes(for: item, limit: 30)
            if Task.isCancelled { return }
            content = list.map(Content.list) ?? .missing
        }
    }

    private func cell(_ cell: Cell) -> some View {
        let p = cell.programme
        let live = p.map { $0.start <= now && now < $0.end } ?? false
        return Button { play(item, in: queue) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(p?.title ?? placeholder).font(.system(size: 13, weight: .semibold)).foregroundStyle(p == nil ? Theme.tertiaryText : .white)
                if let p { Text("\(Self.time(p.start))–\(Self.time(p.end))").font(.system(size: 11)).foregroundStyle(Theme.secondaryText) }
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(width: max(4, width * cell.to.timeIntervalSince(cell.from) / span - 4), height: 58, alignment: .leading)
            .background(.white.opacity(p == nil ? 0.03 : live ? 0.18 : 0.08), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(p.map { p in ["\(p.title)  \(Self.time(p.start))–\(Self.time(p.end))", p.summary].compactMap { $0 }.joined(separator: "\n\n") } ?? "")
        .contextMenu { ItemContextMenu(item: item, queue: queue[...]) }
        .offset(x: width * cell.from.timeIntervalSince(start) / span)
    }

    private var placeholder: String {
        switch content {
        case .loading: String(localized: "Yükleniyor…")
        case .missing: String(localized: "Rehber alınamadı")
        case .list: String(localized: "Bilgi yok")
        }
    }
}

/// Another XMLTV address for a playlist, and a correction for guides in the wrong time zone.
struct GuideSettingsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let source: PlaylistSource
    @State private var address: String
    @State private var shift: Double

    init(source: PlaylistSource) {
        self.source = source
        _address = State(initialValue: source.epgURL?.absoluteString ?? "")
        _shift = State(initialValue: source.epgShift ?? 0)
    }

    private var url: URL? {
        URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { ["http", "https"].contains($0.scheme?.lowercased()) && $0.host() != nil ? $0 : nil }
    }
    private var isEmpty: Bool { address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("TV Rehberi · \(source.name)").font(.title2.bold())
            Form {
                TextField("Rehber adresi (XMLTV)", text: $address, prompt: Text(verbatim: "https://…/guide.xml.gz"))
                Text(isXtream ? "Boş bırakırsanız panelin kendi rehberi kullanılır." : "Boş bırakırsanız listede yazan rehber kullanılır.")
                    .font(.caption).foregroundStyle(.secondary)
                Stepper(value: $shift, in: -12...12, step: 0.5) {
                    Text(shift == 0 ? String(localized: "Saat kaydırma: yok") : String(localized: "Saat kaydırma: \(shift.formatted(.number.sign(strategy: .always()))) saat"))
                }
                Text("Programlar yanlış saatte görünüyorsa 30 dakikalık adımlarla düzeltin.").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Vazgeç") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Kaydet") {
                    model.setGuide(url, shift: shift, for: source)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isEmpty && url == nil)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private var isXtream: Bool { if case .xtream = source.location { true } else { false } }
}

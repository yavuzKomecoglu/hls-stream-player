import Foundation
import StreamCore
import Network
import Observation

/// Lets the iPhone app (and through it the Apple Watch) control the Mac player on the local network.
///
/// Advertised over Bonjour while the app runs (Settings › Kumanda can turn it off). The connection is TLS with a
/// pre-shared key derived from a pairing code the iPhone asks for once, so only a paired phone gets in and
/// traffic is encrypted. Each request is one `RemoteCommand`; the reply is the player's `RemoteState`.
@MainActor
@Observable
final class RemoteServer {
    enum Status: Equatable {
        case off
        case listening
        case paused(String)
        case failed(String)
    }

    private(set) var status: Status = .off
    private(set) var code: String
    /// When a paired device last sent a command.
    private(set) var lastClient: Date?

    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private let queue = DispatchQueue(label: "hlsstreamplayer.remote.server")
    @ObservationIgnored private unowned let services: MacServices
    @ObservationIgnored private var failures: [Date] = []
    @ObservationIgnored private var resumeTask: Task<Void, Never>?
    /// Now / next of the playing channel, refreshed in the background so replies never wait for the provider.
    @ObservationIgnored private var epg: (id: String, fetched: Date, value: EPGNowNext?)?
    @ObservationIgnored private var epgTask: Task<Void, Never>?

    private static let codeKey = "remote.code"

    init(services: MacServices) {
        self.services = services
        if let saved = UserDefaults.standard.string(forKey: Self.codeKey), saved.count == 6 {
            code = saved
        } else {
            code = Self.randomCode()
            UserDefaults.standard.set(code, forKey: Self.codeKey)
        }
    }

    private static func randomCode() -> String { String(format: "%06d", Int.random(in: 0...999_999)) }

    func start() {
        stop()
        do {
            let listener = try NWListener(using: LocalSync.parameters(code: code, label: RemoteProtocol.pskLabel))
            listener.service = NWListener.Service(name: LocalSync.deviceName, type: RemoteProtocol.serviceType)
            listener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    Task { @MainActor in self?.status = .failed(String(localized: "Ağ hatası: \(error.localizedDescription)")) }
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in await self?.serve(connection) }
            }
            listener.start(queue: queue)
            self.listener = listener
            status = .listening
        } catch {
            status = .failed(String(localized: "Kumanda başlatılamadı: \(error.localizedDescription)"))
        }
    }

    func stop() {
        resumeTask?.cancel()
        listener?.cancel()
        listener = nil
        status = .off
    }

    /// A new code unpairs every phone that knew the old one.
    func regenerateCode() {
        code = Self.randomCode()
        UserDefaults.standard.set(code, forKey: Self.codeKey)
        if listener != nil { start() }
    }

    // MARK: Connections

    private func serve(_ connection: NWConnection) async {
        do {
            try await LocalSync.waitUntilReady(connection, queue: queue)
        } catch {
            // A wrong pairing code fails the TLS handshake.
            noteFailure()
            connection.cancel()
            return
        }
        // One connection carries many requests (the phone keeps it open while the remote is on screen).
        while true {
            do {
                let data = try await LocalSync.receive(on: connection)
                let command = try RemoteProtocol.decode(RemoteCommand.self, from: data)
                lastClient = Date()
                let reply = state(error: perform(command))
                try await LocalSync.send(try RemoteProtocol.encode(reply), on: connection)
            } catch {
                break
            }
        }
        connection.cancel()
    }

    /// Too many wrong codes in a short time: stop listening for a while (guessing 6 digits takes many tries).
    private func noteFailure() {
        let now = Date()
        failures = failures.filter { now.timeIntervalSince($0) < 600 } + [now]
        guard failures.count >= 10 else { return }
        failures.removeAll()
        listener?.cancel()
        listener = nil
        status = .paused(String(localized: "Çok fazla hatalı kod denemesi — kumanda 5 dakika kapalı."))
        resumeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard !Task.isCancelled, let self, case .paused = self.status else { return }
            self.start()
        }
    }

    // MARK: Commands

    /// Applies a command; returns a message when it could not be done.
    private func perform(_ command: RemoteCommand) -> String? {
        let player = services.player
        switch command.action {
        case .state:
            break
        case .togglePause:
            guard player.current != nil else { return String(localized: "Mac'te çalan bir şey yok.") }
            player.togglePause()
        case .stop:
            player.stop()
            MacServices.window(id: "player")?.close()
        case .next:
            player.playNext()
        case .previous:
            player.playPrevious()
        case .seekBy:
            if let value = command.value, player.isSeekable { player.seek(by: value) }
        case .seekTo:
            if let value = command.value, player.isSeekable { player.seek(to: value) }
        case .volume:
            if let value = command.value { player.volume = Int(min(max(value, 0), 150)) }
            player.isMuted = false
        case .volumeBy:
            if let value = command.value { player.volume = Int(min(max(Double(player.volume) + value, 0), 150)) }
            player.isMuted = false
        case .toggleMute:
            player.isMuted.toggle()
        case .channel:
            guard let number = command.value.map(Int.init), player.current != nil, player.isLive else { return String(localized: "Önce bir kanal açın.") }
            guard player.queue.indices.contains(number - 1) else { return String(localized: "\(number). kanal yok.") }
            player.play(at: number - 1)
        case .play:
            guard let item = command.link.flatMap(ItemLink.decode) else { return String(localized: "Bu içerik açılamadı.") }
            services.play(item, startAt: command.position)
        case .sleep:
            switch command.value ?? 0 {
            case 0: player.sleepTimer = nil
            case ..<0: player.sleepTimer = .endOfItem
            case let minutes: player.sleepTimer = .at(Date().addingTimeInterval(minutes * 60))
            }
        }
        return nil
    }

    private func state(error: String? = nil) -> RemoteState {
        let player = services.player
        var state = RemoteState(device: LocalSync.deviceName)
        state.error = error
        state.volume = player.volume
        state.muted = player.isMuted
        guard let item = player.current else { return state }
        state.playing = RemoteItem(item, position: player.isLive ? nil : player.time)
        state.isPlaying = player.isPlaying
        state.isBuffering = player.state == .opening || player.state == .buffering
        state.isLive = player.isLive
        state.position = player.time
        state.duration = player.duration
        state.hasPrevious = player.hasPrevious
        state.hasNext = player.hasNext
        state.sleepRemaining = player.sleepRemaining
        state.sleepAtEnd = player.sleepTimer == .endOfItem
        if case .error(let message) = player.state, state.error == nil { state.error = message }
        if item.type == .live {
            if let epg, epg.id == item.id {
                state.now = epg.value?.now.map(Self.programme)
                state.next = epg.value?.next.map(Self.programme)
                if Date().timeIntervalSince(epg.fetched) > 120 || (epg.value?.now?.end).map({ $0 < Date() }) == true { refreshEPG(item) }
            } else {
                refreshEPG(item)
            }
        }
        return state
    }

    private func refreshEPG(_ item: PlaylistItem) {
        guard epgTask == nil else { return }
        epgTask = Task { [weak self] in
            guard let self else { return }
            let value = await self.services.model.nowNext(for: item)
            self.epg = (item.id, Date(), value)
            self.epgTask = nil
        }
    }

    private static func programme(_ p: EPGProgramme) -> RemoteProgramme {
        RemoteProgramme(title: p.title, start: p.start, end: p.end)
    }
}

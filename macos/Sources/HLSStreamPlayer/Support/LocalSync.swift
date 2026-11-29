#if os(macOS)
import AppKit
#else
import UIKit
#endif
import CryptoKit
import Foundation
import StreamCore
import Network
import Observation

/// Mac ↔ iPhone sync over the local network (iCloud needs a paid developer account).
///
/// The Mac advertises itself over Bonjour while its "iPhone ile Eşitle" window is open and shows a 6-digit
/// code. The code is the TLS pre-shared key, so the connection is encrypted and a wrong code simply fails the
/// handshake. One round trip: the iPhone sends its playlists + user state, the Mac merges, applies and returns
/// the union, which the iPhone then applies too. Shared by the macOS and iOS apps.
enum LocalSync {
    static let serviceType = "_hlsplayer._tcp"

    /// TLS with a pre-shared key derived from `code` (`label` keeps sync and remote-control keys apart).
    static func parameters(code: String, label: String = "HLSStreamPlayer-sync-v1") -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let key = SymmetricKey(data: Data(code.utf8))
        let psk = HMAC<SHA256>.authenticationCode(for: Data(label.utf8), using: key)
        let pskData = psk.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data("hlsstreamplayer".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(tls.securityProtocolOptions, pskData as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(tls.securityProtocolOptions, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_max_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        // A resumed session skips the PSK check: after a code change the old session would still get in.
        sec_protocol_options_set_tls_resumption_enabled(tls.securityProtocolOptions, false)
        sec_protocol_options_set_tls_tickets_enabled(tls.securityProtocolOptions, false)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 10
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    static var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        UIDevice.current.name
        #endif
    }

    static func encode(_ payload: SyncPayload) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    static func decode(_ data: Data) throws -> SyncPayload {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(SyncPayload.self, from: data)
    }

    /// Length-prefixed message (4 bytes, big endian).
    static func send(_ data: Data, on connection: NWConnection) async throws {
        var length = UInt32(data.count).bigEndian
        let frame = Data(bytes: &length, count: 4) + data
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: frame, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }

    static func receive(on connection: NWConnection) async throws -> Data {
        let header = try await receive(exactly: 4, on: connection)
        let length = header.withUnsafeBytes { $0.load(as: UInt32.self).bigEndian }
        guard length < 64 << 20 else { throw URLError(.dataLengthExceedsMaximum) }
        return try await receive(exactly: Int(length), on: connection)
    }

    private static func receive(exactly count: Int, on connection: NWConnection) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, error in
                if let error { continuation.resume(throwing: error) }
                else if let data, data.count == count { continuation.resume(returning: data) }
                else { continuation.resume(throwing: URLError(.networkConnectionLost)) }
            }
        }
    }

    /// Waits for `.ready`; fails on a TLS error (wrong code) or timeout.
    static func waitUntilReady(_ connection: NWConnection, queue: DispatchQueue) async throws {
        let once = ResumeOnce()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            once.continuation = continuation
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.finish(nil)
                case .failed(let error): once.finish(error)
                case .waiting(let error): once.finish(error)
                case .cancelled: once.finish(URLError(.cancelled))
                default: break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 12) { once.finish(URLError(.timedOut)) }
        }
    }

    /// Resumes a continuation exactly once from whichever callback comes first.
    private final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        var continuation: CheckedContinuation<Void, Error>?

        func finish(_ error: Error?) {
            lock.lock()
            let continuation = self.continuation
            self.continuation = nil
            lock.unlock()
            if let error { continuation?.resume(throwing: error) } else { continuation?.resume() }
        }
    }

    static func summary(_ result: AppModel.SyncResult) -> String {
        var parts = [String(localized: "\(result.playlists) playlist")]
        if result.added > 0 { parts.append(String(localized: "\(result.added) yeni playlist eklendi")) }
        parts.append(String(localized: "\(result.favorites) favori"))
        parts.append(String(localized: "\(result.history) geçmiş kaydı"))
        return parts.joined(separator: " · ")
    }
}

extension AppModel {
    struct SyncResult {
        var playlists: Int
        var added: Int
        var favorites: Int
        var history: Int
    }
}

#if os(macOS)
/// Mac side: advertises over Bonjour while the sync window is open.
@MainActor
@Observable
final class LocalSyncServer {
    enum Status: Equatable {
        case idle
        case waiting
        case syncing(String)
        case done(String)
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var code = ""
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private let queue = DispatchQueue(label: "hlsstreamplayer.sync.server")
    @ObservationIgnored private unowned let services: MacServices
    @ObservationIgnored private var timeout: Task<Void, Never>?

    init(services: MacServices) {
        self.services = services
    }

    func start() {
        stop()
        code = String(format: "%06d", Int.random(in: 0...999_999))
        do {
            let listener = try NWListener(using: LocalSync.parameters(code: code))
            listener.service = NWListener.Service(name: LocalSync.deviceName, type: LocalSync.serviceType)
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
            status = .waiting
            // Do not stay discoverable forever.
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(600))
                guard !Task.isCancelled else { return }
                self?.stop()
            }
        } catch {
            status = .failed(String(localized: "Eşitleme başlatılamadı: \(error.localizedDescription)"))
        }
    }

    func stop() {
        timeout?.cancel()
        listener?.cancel()
        listener = nil
        if case .waiting = status { status = .idle }
    }

    private func serve(_ connection: NWConnection) async {
        do {
            try await LocalSync.waitUntilReady(connection, queue: queue)
            let request = try LocalSync.decode(try await LocalSync.receive(on: connection))
            status = .syncing(request.device)
            let (merged, result) = services.model.applySync(request.entries)
            let player = services.player
            let nowPlaying = player.current.map { SyncPayload.NowPlaying(item: $0, position: player.isLive ? nil : player.time) }
            let reply = SyncPayload(device: LocalSync.deviceName, entries: merged, nowPlaying: nowPlaying)
            try await LocalSync.send(try LocalSync.encode(reply), on: connection)
            status = .done(String(localized: "\(request.device) ile eşitlendi — \(LocalSync.summary(result))"))
            services.island.toast(ToastMessage(icon: "arrow.triangle.2.circlepath", title: String(localized: "\(request.device) ile eşitlendi"), subtitle: LocalSync.summary(result)))
        } catch {
            // A wrong code shows up here as a TLS failure; keep waiting for the next attempt.
            if case .syncing = status { status = .failed(String(localized: "Eşitleme yarıda kaldı: \(error.localizedDescription)")) }
        }
        connection.cancel()
    }
}
#endif

/// iPhone side (also compiles on macOS): finds Macs and syncs with one.
@MainActor
@Observable
final class LocalSyncClient {
    struct Peer: Identifiable, Hashable {
        var name: String
        var endpoint: NWEndpoint
        var id: String { name }
    }

    enum Status: Equatable {
        case idle
        case syncing
        case done(String)
        case failed(String)
    }

    private(set) var peers: [Peer] = []
    private(set) var status: Status = .idle
    /// What the other device was playing at sync time ("continue here").
    private(set) var remoteNowPlaying: SyncPayload.NowPlaying?
    @ObservationIgnored private var browser: NWBrowser?
    @ObservationIgnored private let queue = DispatchQueue(label: "hlsstreamplayer.sync.client")

    func startBrowsing() {
        stopBrowsing()
        let parameters = NWParameters()
        parameters.includePeerToPeer = true
        let browser = NWBrowser(for: .bonjour(type: LocalSync.serviceType, domain: nil), using: parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let peers = results.compactMap { result -> Peer? in
                if case .service(let name, _, _, _) = result.endpoint { return Peer(name: name, endpoint: result.endpoint) }
                return nil
            }
            Task { @MainActor in self?.peers = peers.sorted { $0.name < $1.name } }
        }
        browser.start(queue: queue)
        self.browser = browser
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
    }

    func sync(with peer: Peer, code: String, model: AppModel) async {
        status = .syncing
        remoteNowPlaying = nil
        let connection = NWConnection(to: peer.endpoint, using: LocalSync.parameters(code: code))
        defer { connection.cancel() }
        do {
            try await LocalSync.waitUntilReady(connection, queue: queue)
            let request = SyncPayload(device: LocalSync.deviceName, entries: model.syncEntries())
            try await LocalSync.send(try LocalSync.encode(request), on: connection)
            let reply = try LocalSync.decode(try await LocalSync.receive(on: connection))
            let (_, result) = model.applySync(reply.entries)
            remoteNowPlaying = reply.nowPlaying
            status = .done(String(localized: "\(reply.device) ile eşitlendi — \(LocalSync.summary(result))"))
        } catch {
            status = .failed(String(localized: "Bağlanılamadı. Kodu ve Mac'te \"iPhone ile Eşitle\" penceresinin açık olduğunu kontrol edin. (\(error.localizedDescription))"))
        }
    }
}

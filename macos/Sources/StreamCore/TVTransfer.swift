import CryptoKit
import Foundation
import Network

/// Mac ↔ TV transfer over the local network. TV apps can only speak HTTP and cannot check a certificate of the Mac,
/// so the contents are encrypted here: an ephemeral P-256 key agreement, mixed with the code shown on the Mac, gives
/// one AES-256-GCM key per direction. Listening on the network is not enough to read a transfer, and without the
/// code nothing is answered. The TV side is `src/core/transfer.ts`.
///
/// - `GET /v1/key` → the server's public key
/// - `POST /v1/transfer` `{"key": client's public key, "data": encrypted TransferRequest}` → encrypted TransferReply
///
/// Keys are `x ‖ y` (64 bytes), encrypted data is `nonce ‖ ciphertext ‖ tag`, both as base64.
public enum TVTransfer {
    /// Fixed, so that the TV only needs the Mac's address.
    public static let port: UInt16 = 48620
    /// Six digits are quickly guessed if guessing is free.
    static let maxFailures = 5

    struct Keys {
        var request: SymmetricKey
        var reply: SymmetricKey

        init(own: P256.KeyAgreement.PrivateKey, peer: P256.KeyAgreement.PublicKey, server: P256.KeyAgreement.PublicKey, client: P256.KeyAgreement.PublicKey, code: String) throws {
            let secret = try own.sharedSecretFromKeyAgreement(with: peer)
            func key(_ direction: String) -> SymmetricKey {
                secret.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(code.utf8),
                                               sharedInfo: Data("hls-stream-player transfer v1 \(direction)".utf8) + server.rawRepresentation + client.rawRepresentation,
                                               outputByteCount: 32)
            }
            request = key("request")
            reply = key("reply")
        }
    }

    static func seal(_ data: Data, with key: SymmetricKey) throws -> String {
        guard let combined = try AES.GCM.seal(data, using: key).combined else { throw URLError(.cannotDecodeContentData) }
        return combined.base64EncodedString()
    }

    static func open(_ text: String, with key: SymmetricKey) throws -> Data {
        guard let data = Data(base64Encoded: text) else { throw URLError(.cannotDecodeContentData) }
        return try AES.GCM.open(try AES.GCM.SealedBox(combined: data), using: key)
    }

    public static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    /// IPv4 addresses of this computer on Wi-Fi and Ethernet, the ones a TV can reach.
    public static func localAddresses() -> [String] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var found: [(name: String, address: String)] = []
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }).compactMap({ $0?.pointee }) {
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en"), Int32(entry.ifa_flags) & IFF_UP != 0, let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(cString: host)
            if !text.hasPrefix("169.254.") { found.append((name, text)) }
        }
        return found.sorted { $0.name.compare($1.name, options: .numeric) == .orderedAscending }.map(\.address)
    }
}

/// What the TV asks for: the Mac's playlists (`get`), or to add its own to the Mac's (`send`).
public struct TransferRequest: Codable, Sendable {
    public enum Action: String, Codable, Sendable { case get, send }
    public var action: Action
    public var payload: SyncPayload?

    public init(action: Action, payload: SyncPayload? = nil) {
        self.action = action
        self.payload = payload
    }
}

public struct TransferReply: Codable, Sendable {
    public var device: String
    /// The Mac's playlists, for `get`.
    public var payload: SyncPayload?

    public init(device: String, payload: SyncPayload? = nil) {
        self.device = device
        self.payload = payload
    }
}

/// The small HTTP server behind a transfer. Lives only while the Mac shows the code; five wrong codes end it.
public final class TVTransferServer: @unchecked Sendable {
    public enum Event: Sendable {
        case ready(port: UInt16)
        case tooManyWrongCodes
        case failed(String)
    }

    private struct Sealed: Codable { var key: String; var data: String }

    private let code: String
    private let privateKey = P256.KeyAgreement.PrivateKey()
    private let handler: @Sendable (TransferRequest) async throws -> TransferReply
    private let onEvent: @Sendable (Event) -> Void
    /// Everything below is used on this queue only.
    private let queue = DispatchQueue(label: "hlsstreamplayer.transfer")
    private var listener: NWListener?
    private var open = 0
    private var failures = 0
    private var stopped = false

    public init(code: String, onEvent: @escaping @Sendable (Event) -> Void, handler: @escaping @Sendable (TransferRequest) async throws -> TransferReply) {
        self.code = code
        self.onEvent = onEvent
        self.handler = handler
    }

    /// Listens on `port`, or on any free port when it is taken.
    public func start(port: UInt16 = TVTransfer.port) {
        queue.async { self.listen(port) }
    }

    private func listen(_ port: UInt16) {
        guard !stopped else { return }
        do {
            let listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port) ?? .any)
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self, !self.stopped else { return }
                switch state {
                case .ready: self.onEvent(.ready(port: listener?.port?.rawValue ?? port))
                case .failed(let error):
                    listener?.cancel()
                    if port != 0, case .posix(.EADDRINUSE) = error { self.listen(0) } else { self.onEvent(.failed(error.localizedDescription)) }
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] in self?.accept($0) }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            onEvent(.failed(error.localizedDescription))
        }
    }

    public func stop() {
        queue.async { self.shutDown() }
    }

    private func shutDown() {
        stopped = true
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        guard open < 8, !stopped else { return connection.cancel() }
        open += 1
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            switch state {
            case .failed: connection?.cancel()
            case .cancelled: self?.open -= 1
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 30) { connection.cancel() }
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ data: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] chunk, _, done, error in
            guard let self, error == nil else { return connection.cancel() }
            let data = data + (chunk ?? Data())
            switch HTTPRequest.parse(data) {
            case .complete(let request): self.respond(to: request, on: connection)
            case .incomplete where !done: self.read(connection, data)
            case .incomplete, .invalid: self.send(400, "", on: connection)
            }
        }
    }

    private func respond(to request: HTTPRequest, on connection: NWConnection) {
        switch (request.method, request.path) {
        case ("OPTIONS", _):
            send(204, "", on: connection)
        case ("GET", "/v1/key"):
            send(200, privateKey.publicKey.rawRepresentation.base64EncodedString(), on: connection)
        case ("POST", "/v1/transfer"):
            guard let sealed = try? JSONDecoder().decode(Sealed.self, from: request.body),
                  let raw = Data(base64Encoded: sealed.key), let client = try? P256.KeyAgreement.PublicKey(rawRepresentation: raw),
                  let keys = try? TVTransfer.Keys(own: privateKey, peer: client, server: privateKey.publicKey, client: client, code: code) else {
                return send(400, "", on: connection)
            }
            // Requests that were already on their way when the limit was reached get no answer either.
            guard !stopped else { return connection.cancel() }
            guard let plain = try? TVTransfer.open(sealed.data, with: keys.request) else {
                failures += 1
                send(403, "", on: connection)
                if failures >= TVTransfer.maxFailures {
                    shutDown()
                    onEvent(.tooManyWrongCodes)
                }
                return
            }
            Task {
                let reply: String? = await {
                    do {
                        let request = try TVTransfer.decode(TransferRequest.self, from: plain)
                        return try TVTransfer.seal(try TVTransfer.encode(try await handler(request)), with: keys.reply)
                    } catch { return nil }
                }()
                queue.async { self.send(reply == nil ? 422 : 200, reply ?? "", on: connection) }
            }
        default:
            send(404, "", on: connection)
        }
    }

    /// The TV apps' pages have no web origin, so every origin may read the answers; they are useless without the code.
    private func send(_ status: Int, _ body: String, on connection: NWConnection) {
        let head = """
        HTTP/1.1 \(status) \(status < 300 ? "OK" : "Error")\r
        Content-Type: text/plain\r
        Content-Length: \(body.utf8.count)\r
        Cache-Control: no-store\r
        Access-Control-Allow-Origin: *\r
        Access-Control-Allow-Methods: GET, POST\r
        Access-Control-Allow-Headers: *\r
        Access-Control-Allow-Private-Network: true\r
        Connection: close\r
        \r

        """
        connection.send(content: Data((head + body).utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            // Closing at once could cut off what is still being sent.
            self.queue.asyncAfter(deadline: .now() + 1) { connection.cancel() }
        })
    }
}

struct HTTPRequest {
    enum Result { case complete(HTTPRequest), incomplete, invalid }

    var method: String
    var path: String
    var body: Data

    static let maxHead = 16 << 10, maxBody = 32 << 20

    static func parse(_ data: Data) -> Result {
        guard let end = data.prefix(maxHead).range(of: Data("\r\n\r\n".utf8)) else { return data.count >= maxHead ? .invalid : .incomplete }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let start = lines[0].split(separator: " ")
        guard start.count == 3, start[2].hasPrefix("HTTP/1.") else { return .invalid }
        var length = 0
        for line in lines.dropFirst() {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0].lowercased() == "content-length" else { continue }
            guard let value = Int(parts[1]), (0...maxBody).contains(value) else { return .invalid }
            length = value
        }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .incomplete }
        return .complete(HTTPRequest(method: String(start[0]), path: String(start[1]), body: Data(body.prefix(length))))
    }
}

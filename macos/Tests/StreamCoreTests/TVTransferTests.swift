import CryptoKit
import Foundation
import Testing
@testable import StreamCore

/// The TV side is tested in `webos/test/transfer.test.ts`.
@Suite struct TVTransferTests {
    /// Plays the TV.
    struct Client {
        let base: URL
        let key = P256.KeyAgreement.PrivateKey()

        func post(_ body: Data) async throws -> (Int, String) {
            var request = URLRequest(url: base.appendingPathComponent("v1/transfer"))
            request.httpMethod = "POST"
            request.httpBody = body
            let (data, response) = try await URLSession.shared.data(for: request)
            return ((response as! HTTPURLResponse).statusCode, String(decoding: data, as: UTF8.self))
        }

        func send(_ request: TransferRequest, code: String) async throws -> (Int, TransferReply?) {
            let (hello, _) = try await URLSession.shared.data(from: base.appendingPathComponent("v1/key"))
            let server = try P256.KeyAgreement.PublicKey(rawRepresentation: try #require(Data(base64Encoded: hello)))
            let keys = try TVTransfer.Keys(own: key, peer: server, server: server, client: key.publicKey, code: code)
            let body = ["key": key.publicKey.rawRepresentation.base64EncodedString(), "data": try TVTransfer.seal(try TVTransfer.encode(request), with: keys.request)]
            let (status, text) = try await post(try JSONEncoder().encode(body))
            return (status, status == 200 ? try TVTransfer.decode(TransferReply.self, from: try TVTransfer.open(text, with: keys.reply)) : nil)
        }
    }

    func start(_ handler: @escaping @Sendable (TransferRequest) async throws -> TransferReply) async throws -> (TVTransferServer, Client, AsyncStream<TVTransferServer.Event>.Iterator) {
        let (events, continuation) = AsyncStream.makeStream(of: TVTransferServer.Event.self)
        let server = TVTransferServer(code: "123456", onEvent: { continuation.yield($0) }, handler: handler)
        server.start(port: 0)
        var iterator = events.makeAsyncIterator()
        guard case .ready(let port)? = await iterator.next() else { throw URLError(.cannotConnectToHost) }
        return (server, Client(base: URL(string: "http://127.0.0.1:\(port)")!), iterator)
    }

    @Test func getAndSend() async throws {
        let source = PlaylistSource(name: "Ev", location: .remote(URL(string: "http://h/l.m3u")!))
        let (server, client, _) = try await start { request in
            switch request.action {
            case .get: TransferReply(device: "Mac", payload: SyncPayload(device: "Mac", entries: [.init(source: source, state: UserState())]))
            case .send: TransferReply(device: request.payload?.entries.first?.source.name ?? "")
            }
        }
        defer { server.stop() }
        let (status, reply) = try await client.send(TransferRequest(action: .get), code: "123456")
        #expect(status == 200)
        #expect(reply?.payload?.entries.map(\.source) == [source])
        // Larger than one network packet.
        var state = UserState()
        for i in 0..<5000 { state.toggleFavorite(PlaylistItem(id: "\(i)", name: "Film \(i)", url: URL(string: "http://h/\(i)")!)) }
        let sent = TransferRequest(action: .send, payload: SyncPayload(device: "TV", entries: [.init(source: source, state: state)]))
        #expect(try await client.send(sent, code: "123456").1?.device == "Ev")
        #expect(try await client.post(Data("{}".utf8)).0 == 400)
    }

    @Test func fiveWrongCodesEndIt() async throws {
        let (server, client, events) = try await start { _ in TransferReply(device: "Mac") }
        var iterator = events
        for _ in 0..<5 { #expect(try await client.send(TransferRequest(action: .get), code: "000000").0 == 403) }
        guard case .tooManyWrongCodes? = await iterator.next() else { Issue.record("still running"); return }
        await #expect(throws: (any Error).self) { try await client.send(TransferRequest(action: .get), code: "123456") }
        withExtendedLifetime(server) {}
    }

    @Test func requestParsing() {
        func parse(_ text: String) -> HTTPRequest.Result { HTTPRequest.parse(Data(text.utf8)) }
        if case .complete(let r) = parse("POST /a HTTP/1.1\r\ncontent-length: 3\r\n\r\nabcd") { #expect(r.path == "/a" && r.body == Data("abc".utf8)) } else { Issue.record("incomplete") }
        if case .incomplete = parse("POST /a HTTP/1.1\r\nContent-Length: 3\r\n\r\nab") {} else { Issue.record("not waiting") }
        if case .invalid = parse("POST /a HTTP/1.1\r\nContent-Length: 99999999999\r\n\r\n") {} else { Issue.record("too long") }
        if case .invalid = parse("hello\r\n\r\n") {} else { Issue.record("not HTTP") }
    }

    /// Same values in `webos/test/transfer.test.ts`.
    @Test func sharedExample() throws {
        let server = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 1, count: 32))
        let client = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 2, count: 32))
        let keys = try TVTransfer.Keys(own: server, peer: client.publicKey, server: server.publicKey, client: client.publicKey, code: "123456")
        #expect(try TVTransfer.open("3QOPUuwJUZ/vYtMfdA6nATWlsucRmuwYRPZvHuzzgQ+LuA8=", with: keys.request) == Data("merhaba".utf8))
        #expect(try TVTransfer.open("5pZ4ZeqL0pYlxcXRS5c6ePReKudLDdEZ3gWQGzSG15VP", with: keys.reply) == Data("selam".utf8))
    }
}

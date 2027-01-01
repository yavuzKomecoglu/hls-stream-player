import Foundation
import Observation
import StreamCore
import SwiftUI

/// Settings › TV: hands the playlists, favorites and history to the LG / Samsung app, or takes the TV's.
@MainActor
@Observable
final class TVTransferController {
    enum Status: Equatable {
        case idle
        case waiting
        case done(String)
        case failed(String)
    }

    private(set) var status: Status = .idle
    private(set) var code = ""
    private(set) var addresses: [String] = []
    @ObservationIgnored private var server: TVTransferServer?
    @ObservationIgnored private var timeout: Task<Void, Never>?
    @ObservationIgnored private unowned let services: MacServices

    init(services: MacServices) { self.services = services }

    var isRunning: Bool { server != nil }

    func start() {
        stop()
        code = String(format: "%06d", Int.random(in: 0...999_999))
        addresses = []
        let server = TVTransferServer(code: code) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        } handler: { [weak self] request in
            guard let self else { throw CancellationError() }
            return await self.answer(request)
        }
        self.server = server
        status = .waiting
        server.start()
        // Do not stay reachable forever.
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(600))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        timeout?.cancel()
        server?.stop()
        server = nil
        status = .idle
    }

    private func handle(_ event: TVTransferServer.Event) {
        // An event of a server that was stopped meanwhile.
        guard isRunning else { return }
        switch event {
        case .ready(let port):
            addresses = TVTransfer.localAddresses().map { port == TVTransfer.port ? $0 : "\($0):\(port)" }
            if addresses.isEmpty { fail(String(localized: "Mac bir ağa bağlı değil.")) }
        case .tooManyWrongCodes:
            fail(String(localized: "Çok fazla hatalı kod girildi. Yeni bir kodla yeniden başlatın."))
        case .failed(let message):
            fail(String(localized: "Ağ hatası: \(message)"))
        }
    }

    private func fail(_ message: String) {
        stop()
        status = .failed(message)
    }

    private func answer(_ request: TransferRequest) -> TransferReply {
        let model = services.model
        let device = LocalSync.deviceName
        switch request.action {
        case .get:
            // Files on this Mac mean nothing to the TV.
            let entries = model.syncEntries().filter { SyncMerge.identity(of: $0.source) != nil }
            status = .done(String(localized: "\(entries.count) playlist TV'ye gönderildi."))
            return TransferReply(device: device, payload: SyncPayload(device: device, entries: entries))
        case .send:
            let (_, result) = model.applySync(request.payload?.entries ?? [])
            status = .done(String(localized: "TV'den alındı — \(LocalSync.summary(result))"))
            return TransferReply(device: device)
        }
    }
}

struct TVTransferSettingsView: View {
    let controller: TVTransferController

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "tv.and.mediabox").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("TV ile Aktarım").font(.title2.bold())
            Text("Playlist'lerinizi, favorilerinizi ve izleme geçmişinizi aynı ağdaki LG veya Samsung TV'nize aktarın; TV'de uzun adresler yazmanız gerekmez. TV'de: Ayarlar › Mac ile Aktar.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 480)

            if controller.isRunning {
                HStack(alignment: .top, spacing: 48) {
                    value("Mac'in adresi", controller.addresses.isEmpty ? "…" : controller.addresses.joined(separator: "\n"), size: controller.addresses.count > 1 ? 20 : 30)
                    value("Kod", controller.code, size: 30)
                }
                statusLine
                Button("Durdur") { controller.stop() }
            } else {
                statusLine
                Button("Aktarımı Başlat") { controller.start() }.buttonStyle(.borderedProminent).controlSize(.large)
            }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onDisappear { controller.stop() }
    }

    private func value(_ title: LocalizedStringKey, _ text: String, size: CGFloat) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(text).font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit().multilineTextAlignment(.center).textSelection(.enabled)
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch controller.status {
        case .idle: EmptyView()
        case .waiting: Label("TV bekleniyor… Aktarım bu kodla şifrelenir.", systemImage: "antenna.radiowaves.left.and.right")
        case .done(let text): Label(text, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .failed(let text): Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}

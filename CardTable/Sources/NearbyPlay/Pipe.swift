#if canImport(Network)
import CryptoKit
import Foundation
import Network

/// The connection settings every nearby phone shares.
enum Wire {
    /// Where a host answers people who want to join. Not encrypted: `Pairing` protects it.
    static let door = "_pcards-door._tcp"
    /// Where phones already at a table reach each other. Encrypted with the table's key.
    static let table = "_pcards-table._tcp"
    /// Phones only see tables that speak the same version.
    static let version = "1"

    /// Finds and connects phones directly, with no network, as long as Wi-Fi is on.
    static func open() -> NWParameters {
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    static func encrypted(with secret: TableSecret) -> NWParameters {
        let tls = NWProtocolTLS.Options(), options = tls.securityProtocolOptions
        let key = secret.key.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data(secret.tableID.utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_add_pre_shared_key(options, key as __DispatchData, identity as __DispatchData)
        sec_protocol_options_append_tls_ciphersuite(
            options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        // Pre-shared keys don't work with TLS 1.3 in Network framework.
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.includePeerToPeer = true
        return parameters
    }

    private static var tcp: NWProtocolTCP.Options {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 8
        // Notices a phone that walked away within about eight seconds.
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 2
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 3
        return tcp
    }
}

extension NWError {
    /// The person said no to local network access.
    var isDenied: Bool {
        // kDNSServiceErr_PolicyDenied
        if case .dns(let code) = self { return code == -65570 }
        return false
    }
}

/// What lets a phone into a table. The host hands it over once someone is let in.
struct TableSecret: Codable, Equatable {
    let tableID: String
    let key: Data

    init() {
        tableID = UUID().uuidString
        key = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }
}

/// A connection that carries whole messages, in order.
@MainActor
final class Pipe {
    var onReady: () -> Void = {}
    var onMessage: (Data) -> Void = { _ in }
    /// Called once, unless this side closed the pipe.
    var onEnd: () -> Void = {}

    private let connection: NWConnection
    private var isClosed = false
    private static let longestMessage = 1 << 20

    init(_ connection: NWConnection) { self.connection = connection }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready:
                    self?.receiveLength()
                    self?.onReady()
                case .failed, .cancelled: self?.end()
                default: break
                }
            }
        }
        connection.start(queue: .main)
    }

    func send(_ message: Data) {
        guard !isClosed else { return }
        let length = withUnsafeBytes(of: UInt32(message.count).bigEndian) { Data($0) }
        connection.send(content: length + message, completion: .contentProcessed { _ in })
    }

    /// Closes after everything already sent has gone out.
    func finish() {
        guard !isClosed else { return }
        isClosed = true
        let connection = connection
        connection.send(
            content: nil, contentContext: .finalMessage, isComplete: true,
            completion: .contentProcessed { _ in
                // The other phone needs a moment to read the last message.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { connection.cancel() }
            })
    }

    func close() {
        isClosed = true
        connection.cancel()
    }

    private func end() {
        guard !isClosed else { return }
        close()
        onEnd()
    }

    private func receiveLength() {
        receive(4) { [weak self] data in
            let length = data.reduce(0) { $0 << 8 | Int($1) }
            guard (1...Self.longestMessage).contains(length) else { self?.end(); return }
            self?.receive(length) { message in
                self?.onMessage(message)
                self?.receiveLength()
            }
        }
    }

    private func receive(_ count: Int, then use: @escaping @MainActor (Data) -> Void) {
        guard !isClosed else { return }
        connection.receive(minimumIncompleteLength: count, maximumLength: count) { [weak self] data, _, _, _ in
            MainActor.assumeIsolated {
                guard let self, !self.isClosed else { return }
                if let data, data.count == count { use(data) } else { self.end() }
            }
        }
    }
}
#endif

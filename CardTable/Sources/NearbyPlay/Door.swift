#if canImport(Network)
import CryptoKit
import Foundation
import Network

/// What a guest and a host say to each other before the guest is let in.
enum DoorMessage: Codable {
    /// Guest: a promise about the half that follows, made before seeing the host's.
    case knock(commitment: Data)
    case answer(Pairing.Half)
    case introduce(Pairing.Half, Visitor)
    /// Host: the table's secret, sealed with the key both phones worked out.
    case welcome(Data)
    case sorry(NearbyJoin.Problem)
}

extension Pipe {
    func send(_ message: DoorMessage) {
        if let data = try? JSONEncoder().encode(message) { send(data) }
    }
}

/// Someone asking the host to let them in.
public struct JoinRequest: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let visitor: Visitor
    /// Also on the guest's screen. If the two differ, someone is in between.
    public let code: String
}

/// What a table tells phones that are looking for one.
public struct TableSign: Hashable, Sendable {
    public var host: Visitor
    /// Phones at the table, the host's included.
    public var phones: Int
    /// A round is being played, so nobody can join until it ends.
    public var isBusy: Bool

    public init(host: Visitor, phones: Int, isBusy: Bool) {
        self.host = host
        self.phones = phones
        self.isBusy = isBusy
    }

    public var isFull: Bool { phones >= NearbyLink.mostPhones }

    var record: NWTXTRecord {
        NWTXTRecord([
            "version": Wire.version, "host": host.name, "face": host.face,
            "phones": String(phones), "busy": isBusy ? "1" : "0",
        ])
    }

    init?(_ record: NWTXTRecord) {
        guard record["version"] == Wire.version, let name = record["host"], let face = record["face"],
              let phones = record["phones"].flatMap({ Int($0) }) else { return nil }
        self.init(
            host: Visitor(name: String(name.prefix(10)), face: face), phones: phones,
            isBusy: record["busy"] == "1")
    }
}

/// The host's side: advertises the table and answers whoever knocks.
@MainActor
final class Door {
    var onRequests: ([JoinRequest]) -> Void = { _ in }
    var onDenied: () -> Void = {}

    private struct Guest {
        let pipe: Pipe
        let pairing = Pairing()
        var commitment: Data?
        var key: SymmetricKey?
        var request: JoinRequest?
    }

    private let secret: TableSecret
    var sign: TableSign {
        didSet { if sign != oldValue { listener?.service = service } }
    }
    /// Random, so it says nothing about the phone.
    private let serviceName = UUID().uuidString
    private var listener: NWListener?
    private var guests: [UUID: Guest] = [:]
    private var order: [UUID] = []
    private static let mostGuests = 8

    init(secret: TableSecret, sign: TableSign) {
        self.secret = secret
        self.sign = sign
    }

    private var service: NWListener.Service {
        NWListener.Service(name: serviceName, type: Wire.door, txtRecord: sign.record)
    }

    func open() {
        listener?.cancel()
        listener = try? NWListener(using: Wire.open())
        listener?.service = service
        listener?.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.welcome(Pipe(connection)) }
        }
        listener?.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { self?.listenerChanged(state) }
        }
        listener?.start(queue: .main)
    }

    func close() {
        listener?.cancel()
        listener = nil
        for guest in guests.values { guest.pipe.close() }
        guests = [:]
        order = []
        publish()
    }

    func respond(to id: UUID, letIn: Bool) {
        guard let guest = guests[id], let key = guest.key else { return }
        if !letIn {
            guest.pipe.send(.sorry(.turnedAway))
        } else if sign.isFull {
            guest.pipe.send(.sorry(.full))
        } else if let plain = try? JSONEncoder().encode(secret),
                  let sealed = try? ChaChaPoly.seal(plain, using: key) {
            guest.pipe.send(.welcome(sealed.combined))
        }
        guest.pipe.finish()
        forget(id)
    }

    private func listenerChanged(_ state: NWListener.State) {
        switch state {
        case .waiting(let error) where error.isDenied: onDenied()
        case .failed(let error):
            if error.isDenied { onDenied() }
            listener = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                MainActor.assumeIsolated {
                    if let self, self.isWanted, self.listener == nil { self.open() }
                }
            }
        default: break
        }
    }

    /// False once the owner lets go of the door.
    var isWanted = true

    private func welcome(_ pipe: Pipe) {
        guard guests.count < Self.mostGuests else { return pipe.close() }
        let id = UUID()
        guests[id] = Guest(pipe: pipe)
        order.append(id)
        pipe.onMessage = { [weak self] in self?.received($0, from: id) }
        pipe.onEnd = { [weak self] in self?.forget(id) }
        pipe.start()
        // Whoever connects and says nothing doesn't keep a place.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let guest = self.guests[id], guest.request == nil else { return }
                guest.pipe.close()
                self.forget(id)
            }
        }
    }

    private func received(_ data: Data, from id: UUID) {
        guard var guest = guests[id] else { return }
        switch try? JSONDecoder().decode(DoorMessage.self, from: data) {
        case .knock(let commitment) where guest.commitment == nil:
            if sign.isFull || sign.isBusy {
                guest.pipe.send(.sorry(sign.isFull ? .full : .busy))
                guest.pipe.finish()
                return forget(id)
            }
            guest.commitment = commitment
            guest.pipe.send(.answer(guest.pairing.half))
            guests[id] = guest
        case .introduce(let half, let visitor) where guest.commitment != nil && guest.request == nil:
            guard Pairing.commitment(to: half, from: visitor) == guest.commitment,
                  visitor.name.count <= 10,
                  let agreement = try? guest.pairing.agree(guest: half, host: guest.pairing.half, visitor: visitor)
            else { fallthrough }
            guest.key = agreement.key
            guest.request = JoinRequest(id: id, visitor: visitor, code: agreement.code)
            guests[id] = guest
            publish()
        default:
            guest.pipe.close()
            forget(id)
        }
    }

    private func forget(_ id: UUID) {
        guests[id] = nil
        order.removeAll { $0 == id }
        publish()
    }

    private func publish() { onRequests(order.compactMap { guests[$0]?.request }) }
}

/// A table someone nearby is hosting.
public struct NearbyTable: Identifiable, Hashable, Sendable {
    public let id: String
    public let sign: TableSign
    let endpoint: NWEndpoint
}

/// Looks for tables nearby. iOS asks for local network access the first time.
@MainActor
public final class NearbyFinder {
    public var onTables: ([NearbyTable]) -> Void = { _ in }
    public var onDenied: (Bool) -> Void = { _ in }
    private var browser: NWBrowser?

    public init() {}

    public func start() {
        browser?.cancel()
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Wire.door, domain: nil), using: Wire.open())
        self.browser = browser
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            MainActor.assumeIsolated {
                guard let self, let browser, self.browser === browser else { return }
                switch state {
                case .ready: self.onDenied(false)
                case .waiting(let error), .failed(let error):
                    if error.isDenied { self.onDenied(true) }
                    // It doesn't always notice by itself that access was given.
                    self.tryAgain(after: browser)
                default: break
                }
            }
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.found(results) }
        }
        browser.start(queue: .main)
    }

    public func stop() {
        browser?.cancel()
        browser = nil
    }

    private func tryAgain(after old: NWBrowser) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self, weak old] in
            MainActor.assumeIsolated {
                guard let self, let old, self.browser === old else { return }
                switch old.state {
                case .waiting, .failed: self.start()
                default: break
                }
            }
        }
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        let tables = results.compactMap { result -> NearbyTable? in
            guard case .service(let name, _, _, _) = result.endpoint, case .bonjour(let record) = result.metadata,
                  let sign = TableSign(record) else { return nil }
            return NearbyTable(id: name, sign: sign, endpoint: result.endpoint)
        }
        onTables(tables.sorted { ($0.sign.host.name, $0.id) < ($1.sign.host.name, $1.id) })
    }
}

/// The guest's side of joining one table.
@MainActor
public final class NearbyJoin {
    public enum Problem: String, Codable, Sendable {
        case turnedAway, full
        /// A round has started.
        case busy
        /// The host's phone went away or never answered.
        case lost
    }

    public enum Progress {
        case connecting
        /// Show this number until the host lets this phone in.
        case waiting(code: String)
        case letIn(Invitation)
        case failed(Problem)
    }

    /// Opens the table's encrypted connections. Only `NearbyLink` can use it.
    public struct Invitation: Sendable { let secret: TableSecret }

    private let pipe: Pipe
    private let visitor: Visitor
    private let pairing = Pairing()
    private let onProgress: (Progress) -> Void
    private var agreement: Pairing.Agreement?
    private var isOver = false

    public init(_ table: NearbyTable, visitor: Visitor, onProgress: @escaping (Progress) -> Void) {
        pipe = Pipe(NWConnection(to: table.endpoint, using: Wire.open()))
        self.visitor = visitor
        self.onProgress = onProgress
    }

    public func start() {
        onProgress(.connecting)
        pipe.onReady = { [weak self] in
            guard let self else { return }
            self.pipe.send(.knock(commitment: Pairing.commitment(to: self.pairing.half, from: self.visitor)))
        }
        pipe.onMessage = { [weak self] in self?.received($0) }
        pipe.onEnd = { [weak self] in self?.finish(.failed(.lost)) }
        pipe.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.agreement == nil { self.finish(.failed(.lost)) }
            }
        }
    }

    public func cancel() {
        isOver = true
        pipe.close()
    }

    private func received(_ data: Data) {
        switch try? JSONDecoder().decode(DoorMessage.self, from: data) {
        case .answer(let host) where agreement == nil:
            guard let agreement = try? pairing.agree(guest: pairing.half, host: host, visitor: visitor) else {
                return finish(.failed(.lost))
            }
            self.agreement = agreement
            pipe.send(.introduce(pairing.half, visitor))
            onProgress(.waiting(code: agreement.code))
        case .welcome(let sealed):
            guard let key = agreement?.key, let box = try? ChaChaPoly.SealedBox(combined: sealed),
                  let plain = try? ChaChaPoly.open(box, using: key),
                  let secret = try? JSONDecoder().decode(TableSecret.self, from: plain)
            else { return finish(.failed(.lost)) }
            finish(.letIn(Invitation(secret: secret)))
        case .sorry(let problem): finish(.failed(problem))
        default: finish(.failed(.lost))
        }
    }

    private func finish(_ result: Progress) {
        guard !isOver else { return }
        cancel()
        onProgress(result)
    }
}
#endif

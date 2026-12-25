#if canImport(Network)
import Foundation
import Network

/// Keeps this phone connected to every other phone at a nearby table.
///
/// Phones find each other over Bonjour and connect in pairs, so the game carries on if the
/// host leaves. It carries data and knows nothing about the game.
@MainActor
public final class NearbyLink {
    /// The most phones at one table.
    public static let mostPhones = 8

    /// New for every table, so it can't be used to follow a phone around.
    public let phone = UUID().uuidString
    public var onPhones: (Set<String>) -> Void = { _ in }
    public var onMessage: (Data, String) -> Void = { _, _ in }
    public var onRequests: ([JoinRequest]) -> Void = { _ in }
    /// Local network access was refused.
    public var onDenied: () -> Void = {}

    private let secret: TableSecret
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var door: Door?
    private var doorName: String?
    private var pipes: [String: Pipe] = [:]
    private var dialing: [String: Pipe] = [:]
    /// Connected, but haven't said which phone they are.
    private var strangers: [UUID: Pipe] = [:]
    /// Where to reach each phone. A phone that restarted may be listed twice for a while.
    private var addresses: [String: [NWEndpoint]] = [:]
    private var attempts: [String: Int] = [:]
    private var upkeep: Task<Void, Never>?

    /// Hosts a new table.
    public init() { secret = TableSecret() }

    /// Joins the table that let this phone in.
    public init(_ invitation: NearbyJoin.Invitation) { secret = invitation.secret }

    public func start() {
        listen()
        browse()
        upkeep = Task { [weak self] in
            while !Task.isCancelled {
                self?.keepUp()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    public func leave() {
        upkeep?.cancel()
        listener?.cancel()
        browser?.cancel()
        listener = nil
        browser = nil
        setDoor(hostName: nil)
        for pipe in Array(pipes.values) + Array(dialing.values) + Array(strangers.values) { pipe.close() }
        pipes = [:]
        dialing = [:]
        strangers = [:]
    }

    /// iOS closes listeners while an app sleeps. Call when it comes back.
    public func wake() {
        guard upkeep != nil else { return }
        listen()
        browse()
        door?.open()
    }

    public func send(_ message: Data, to phone: String) { pipes[phone]?.send(message) }

    public func sendToEveryone(_ message: Data) {
        for pipe in pipes.values { pipe.send(message) }
    }

    // MARK: Letting people in

    /// Only the phone that deals keeps the door open. Nil closes it.
    public func setDoor(hostName: String?) {
        guard hostName != doorName else { return }
        doorName = hostName
        door?.isWanted = false
        door?.close()
        door = hostName.map { name in
            Door(secret: secret, hostName: name) { [weak self] in
                (self?.pipes.count ?? 0) + 1 >= Self.mostPhones
            }
        }
        door?.onRequests = { [weak self] in self?.onRequests($0) }
        door?.onDenied = { [weak self] in self?.onDenied() }
        door?.open()
    }

    public func respond(to request: JoinRequest, letIn: Bool) { door?.respond(to: request.id, letIn: letIn) }

    // MARK: Finding the others

    private func listen() {
        listener?.cancel()
        listener = try? NWListener(using: Wire.encrypted(with: secret))
        listener?.service = NWListener.Service(
            name: UUID().uuidString, type: Wire.table,
            txtRecord: NWTXTRecord(["table": secret.tableID, "phone": phone]))
        listener?.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.accept(Pipe(connection)) }
        }
        listener?.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .waiting(let error): if error.isDenied { self?.onDenied() }
                case .failed(let error):
                    if error.isDenied { self?.onDenied() }
                    self?.listener = nil
                default: break
                }
            }
        }
        listener?.start(queue: .main)
    }

    private func browse() {
        browser?.cancel()
        browser = NWBrowser(for: .bonjourWithTXTRecord(type: Wire.table, domain: nil), using: Wire.open())
        browser?.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.found(results) }
        }
        browser?.start(queue: .main)
    }

    /// Restarts whatever stopped, and calls phones that aren't connected.
    private func keepUp() {
        switch listener?.state {
        case nil, .failed, .cancelled, .waiting: listen()
        default: break
        }
        switch browser?.state {
        case nil, .failed, .cancelled, .waiting: browse()
        default: break
        }
        dialMissing()
    }

    private func found(_ results: Set<NWBrowser.Result>) {
        addresses = [:]
        for result in results {
            guard case .bonjour(let record) = result.metadata, record["table"] == secret.tableID,
                  let other = record["phone"], other != phone else { continue }
            addresses[other, default: []].append(result.endpoint)
        }
        dialMissing()
    }

    // MARK: Connecting

    /// Of each pair, the phone with the lower ID calls the other, so there is only ever one call.
    private func dialMissing() {
        for (other, endpoints) in addresses
        where phone < other && pipes[other] == nil && dialing[other] == nil {
            let attempt = attempts[other, default: 0]
            attempts[other] = attempt + 1
            let pipe = Pipe(NWConnection(
                to: endpoints[attempt % endpoints.count], using: Wire.encrypted(with: secret)))
            dialing[other] = pipe
            pipe.onReady = { [weak self, weak pipe] in
                guard let self, let pipe else { return }
                pipe.send(Data(self.phone.utf8))
                self.dialing[other] = nil
                self.connected(pipe, to: other)
            }
            pipe.onEnd = { [weak self] in self?.dialing[other] = nil }
            pipe.start()
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak pipe] in
                MainActor.assumeIsolated {
                    guard let self, let pipe, self.dialing[other] === pipe else { return }
                    pipe.close()
                    self.dialing[other] = nil
                }
            }
        }
    }

    private func accept(_ pipe: Pipe) {
        let id = UUID()
        strangers[id] = pipe
        pipe.onMessage = { [weak self, weak pipe] data in
            guard let self, let pipe else { return }
            self.strangers[id] = nil
            let other = String(decoding: data, as: UTF8.self)
            guard other < self.phone else { return pipe.close() }
            self.connected(pipe, to: other)
        }
        pipe.onEnd = { [weak self] in self?.strangers[id] = nil }
        pipe.start()
    }

    private func connected(_ pipe: Pipe, to other: String) {
        // A phone that calls again has lost its old connection, even if this end hasn't noticed.
        pipes[other]?.close()
        pipes[other] = pipe
        attempts[other] = 0
        pipe.onMessage = { [weak self] in self?.onMessage($0, other) }
        pipe.onEnd = { [weak self, weak pipe] in
            guard let self, self.pipes[other] === pipe else { return }
            self.pipes[other] = nil
            self.onPhones(Set(self.pipes.keys))
        }
        onPhones(Set(pipes.keys))
    }
}
#endif

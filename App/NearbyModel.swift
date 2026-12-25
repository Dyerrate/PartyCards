import Foundation
import NearbyPlay
import Observation
import UIKit

/// The way to a table in the same room: permission, finding it, and being let in. Once a phone
/// is at the table, `GameModel` takes over.
@MainActor @Observable
final class NearbyModel {
    enum Knock: Equatable {
        case connecting
        /// Shows the number until the host answers.
        case waiting(String)
        /// Knocks by itself once the round is over.
        case busy
        case turnedAway, full, lost
    }

    enum Step: Equatable {
        case whoAreYou(isHosting: Bool)
        case asking(isHosting: Bool)
        case finding
        case knocking(Visitor, Knock)
        case denied(isHosting: Bool)
    }

    private(set) var step: Step?
    private(set) var tables: [NearbyFindScreen.Row] = []
    private(set) var hasLookedAWhile = false

    /// This player, or nil until they have picked a name and face.
    @ObservationIgnored var visitor: () -> Visitor? = { nil }
    @ObservationIgnored var onHost: () -> Void = {}
    @ObservationIgnored var onLetIn: (NearbyJoin.Invitation) -> Void = { _ in }
    /// iOS won't let this phone host, so its table has to close.
    @ObservationIgnored var onHostDenied: () -> Void = {}

    @ObservationIgnored private var finder: NearbyFinder?
    @ObservationIgnored private var found: [NearbyTable] = []
    @ObservationIgnored private var joining: NearbyJoin?
    @ObservationIgnored private var chosen: String?
    @ObservationIgnored private var lookingSince = Date.now
    @ObservationIgnored private var denials: (first: Date, last: Date)?

    private static let askedKey = "hasAskedForNearby"

    // MARK: Steps

    func begin(isHosting: Bool) {
        if visitor() == nil {
            step = .whoAreYou(isHosting: isHosting)
        } else if !UserDefaults.standard.bool(forKey: Self.askedKey) {
            step = .asking(isHosting: isHosting)
        } else {
            open(isHosting: isHosting)
        }
    }

    func open(isHosting: Bool) {
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        denials = nil
        if isHosting {
            stop()
            onHost()
        } else {
            step = .finding
            look()
        }
    }

    func stop() {
        joining?.cancel()
        joining = nil
        chosen = nil
        finder?.stop()
        finder = nil
        found = []
        tables = []
        step = nil
    }

    func join(_ id: String) {
        guard let table = found.first(where: { $0.id == id }) else { return }
        chosen = id
        if table.sign.isBusy {
            step = .knocking(table.sign.host, .busy)
        } else {
            knock(on: table)
        }
    }

    func stopKnocking() {
        joining?.cancel()
        joining = nil
        chosen = nil
        step = .finding
        look()
    }

    private func knock(on table: NearbyTable) {
        guard let visitor = visitor() else { return }
        let host = table.sign.host
        joining?.cancel()
        joining = NearbyJoin(table, visitor: visitor) { [weak self] progress in
            guard let self, self.chosen == table.id else { return }
            switch progress {
            case .connecting: self.step = .knocking(host, .connecting)
            case .waiting(let code): self.step = .knocking(host, .waiting(code))
            case .letIn(let invitation):
                self.stop()
                self.onLetIn(invitation)
            case .failed(let problem):
                self.joining = nil
                let knock: Knock = switch problem {
                case .turnedAway: .turnedAway
                case .full: .full
                case .busy: .busy
                case .lost: .lost
                }
                self.step = .knocking(host, knock)
            }
        }
        joining?.start()
    }

    // MARK: Looking

    private func look() {
        lookingSince = .now
        hasLookedAWhile = false
        guard finder == nil else { return }
        let finder = NearbyFinder()
        finder.onTables = { [weak self] in self?.found($0) }
        finder.onDenied = { [weak self] in if $0 { self?.noteDenial() } }
        finder.start()
        self.finder = finder
    }

    private func found(_ new: [NearbyTable]) {
        found = new
        let rows = new.map { NearbyFindScreen.Row(id: $0.id, sign: $0.sign) }
        if rows != tables { tables = rows }
        // Waiting outside: knock as soon as the round is over.
        guard case .knocking(let host, .busy) = step, joining == nil else { return }
        if let table = new.first(where: { $0.id == chosen }) {
            if !table.sign.isBusy { knock(on: table) }
        } else {
            step = .knocking(host, .lost)
        }
    }

    // MARK: Permission

    /// iOS never says plainly that local network access is off. Connections just keep failing for
    /// that reason, also while its question is still on the screen.
    func noteDenial() {
        let now = Date.now
        denials = (denials?.first ?? now, now)
    }

    /// Called about ten times a second.
    func tick(isActive: Bool) {
        if step == .finding {
            if !tables.isEmpty {
                lookingSince = .now
            } else if !hasLookedAWhile, lookingSince.timeIntervalSinceNow < -5 {
                hasLookedAWhile = true
            }
            if !tables.isEmpty, hasLookedAWhile { hasLookedAWhile = false }
        }
        guard let denials else { return }
        if denials.last.timeIntervalSinceNow < -4 {
            // It works now.
            self.denials = nil
            if case .denied(let isHosting) = step { open(isHosting: isHosting) }
        } else if isActive, denials.last.timeIntervalSince(denials.first) >= 2 {
            switch step {
            case .finding: step = .denied(isHosting: false)
            case nil:
                onHostDenied()
                step = .denied(isHosting: true)
                // Keeps trying, to notice when access is given.
                look()
            default: break
            }
        }
    }

    /// The app is back from the background, perhaps from Settings.
    func wake() {
        if denials != nil { noteDenial() }
        if finder != nil {
            lookingSince = .now
            finder?.start()
        }
    }
}

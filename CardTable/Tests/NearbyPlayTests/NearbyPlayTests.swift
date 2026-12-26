#if canImport(Network)
import CryptoKit
import Foundation
import Testing
@testable import NearbyPlay

private let kit = Visitor(name: "Kit", face: "owl")

@Suite struct PairingTests {
    @Test func bothPhonesGetTheSameNumberAndKey() throws {
        let guest = Pairing(), host = Pairing()
        let a = try guest.agree(guest: guest.half, host: host.half, visitor: kit)
        let b = try host.agree(guest: guest.half, host: host.half, visitor: kit)
        #expect(a.code == b.code)
        #expect(a.code.count == 4)
        #expect(a.key == b.key)
    }

    @Test func someoneInBetweenChangesTheKey() throws {
        let guest = Pairing(), host = Pairing(), thief = Pairing()
        let a = try guest.agree(guest: guest.half, host: thief.half, visitor: kit)
        let b = try host.agree(guest: thief.half, host: host.half, visitor: kit)
        #expect(a.key != b.key)
    }

    @Test func theCommitmentCoversTheKeyAndTheName() {
        let half = Pairing().half
        #expect(Pairing.commitment(to: half, from: kit) != Pairing.commitment(to: half, from: Visitor(name: "Kat", face: "owl")))
        #expect(Pairing.commitment(to: half, from: kit) != Pairing.commitment(to: Pairing().half, from: kit))
    }
}

/// These use the Mac's own network, so they need Bonjour and take a few seconds.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1))) struct ConnectionTests {
    private func wait(_ seconds: Double = 15, until isDone: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(seconds)
        while !isDone(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(50)) }
    }

    /// Knocks on the host's door and gets the answer it gives.
    private func knock(on hostName: String, link: NearbyLink, letIn: Bool) async -> NearbyJoin.Progress? {
        let finder = NearbyFinder()
        var table: NearbyTable?
        finder.onTables = { tables in table = tables.first { $0.sign.host.name == hostName } }
        finder.start()
        await wait { table != nil }
        finder.stop()
        guard let table else { return nil }
        var progress: NearbyJoin.Progress?, shown: String?, asked: JoinRequest?
        link.onRequests = { asked = $0.first }
        let join = NearbyJoin(table, visitor: kit) {
            progress = $0
            if case .waiting(let code) = $0 { shown = code }
        }
        join.start()
        await wait { asked != nil && shown != nil }
        #expect(asked?.visitor == kit)
        #expect(asked?.code == shown)
        if let asked { link.respond(to: asked, letIn: letIn) }
        await wait {
            switch progress {
            case .letIn, .failed: true
            default: false
            }
        }
        return progress
    }

    @Test func aGuestIsLetInAndThreePhonesReachEachOther() async throws {
        let hostName = String(UUID().uuidString.prefix(8))
        let host = NearbyLink()
        host.start()
        host.setDoor(TableSign(host: Visitor(name: hostName, face: "toad"), phones: 1, isBusy: false))
        var links = [host]
        for _ in 0..<2 {
            guard case .letIn(let invitation) = await knock(on: hostName, link: host, letIn: true) else {
                Issue.record("The guest wasn’t let in")
                return
            }
            links.append(NearbyLink(invitation))
        }
        var phones: [String: Set<String>] = [:], heard: [String: [String]] = [:]
        for link in links {
            let me = link.phone
            link.onPhones = { phones[me] = $0 }
            link.onMessage = { data, sender in heard[me, default: []].append(String(decoding: data, as: UTF8.self) + sender) }
        }
        for link in links.dropFirst() { link.start() }
        let all = Set(links.map(\.phone))
        await wait { links.allSatisfy { phones[$0.phone] == all.subtracting([$0.phone]) } }
        for link in links { #expect(phones[link.phone] == all.subtracting([link.phone])) }

        // Large enough to arrive in several pieces.
        let long = String(repeating: "x", count: 100_000)
        links[1].sendToEveryone(Data(long.utf8))
        links[1].send(Data("last".utf8), to: host.phone)
        await wait { heard[host.phone]?.count == 2 && heard[links[2].phone]?.count == 1 }
        #expect(heard[host.phone] == [long + links[1].phone, "last" + links[1].phone])
        #expect(heard[links[2].phone] == [long + links[1].phone])

        // The host leaves and the other two stay connected.
        host.leave()
        await wait { phones[links[1].phone] == [links[2].phone] && phones[links[2].phone] == [links[1].phone] }
        #expect(phones[links[1].phone] == [links[2].phone])
        for link in links { link.leave() }
    }

    @Test func aGuestCanBeTurnedAway() async {
        let hostName = String(UUID().uuidString.prefix(8))
        let host = NearbyLink()
        host.start()
        host.setDoor(TableSign(host: Visitor(name: hostName, face: "toad"), phones: 1, isBusy: false))
        let result = await knock(on: hostName, link: host, letIn: false)
        guard case .failed(.turnedAway) = result else {
            Issue.record("Expected to be turned away")
            return
        }
        host.leave()
    }
}
#endif

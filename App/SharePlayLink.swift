import Combine
import GroupActivities
import SharedPlay
import SwiftUI
import UIKit

struct PlayTogether: GroupActivity {
    static let activityIdentifier = (Bundle.main.bundleIdentifier ?? "partycards") + ".play"

    var metadata: GroupActivityMetadata {
        var metadata = GroupActivityMetadata()
        metadata.title = AppIdentity.name
        metadata.subtitle = "Tap Join to sit down"
        metadata.previewImage = UIImage(named: "invite")?.cgImage
        metadata.type = .generic
        return metadata
    }
}

/// Carries messages between `SharedTable` and a SharePlay session. It holds no game rules.
@MainActor
final class SharePlayLink {
    let phone: String
    private let session: GroupSession<PlayTogether>
    private let messenger: GroupSessionMessenger
    private let onPhones: (Set<String>) -> Void
    private let onMessage: (TableMessage, String) -> Void
    private let onEnd: () -> Void
    private var participants: [String: Participant] = [:]
    private var watching: Set<AnyCancellable> = []
    private var receiving: Task<Void, Never>?

    init(
        session: GroupSession<PlayTogether>, onPhones: @escaping (Set<String>) -> Void,
        onMessage: @escaping (TableMessage, String) -> Void, onEnd: @escaping () -> Void
    ) {
        self.session = session
        self.onPhones = onPhones
        self.onMessage = onMessage
        self.onEnd = onEnd
        messenger = GroupSessionMessenger(session: session, deliveryMode: .reliable)
        phone = session.localParticipant.id.uuidString
    }

    func join() {
        session.$activeParticipants
            .receive(on: DispatchQueue.main)
            .sink { [weak self] active in
                MainActor.assumeIsolated { self?.participantsChanged(active) }
            }
            .store(in: &watching)
        session.$state
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                guard case .invalidated = state else { return }
                MainActor.assumeIsolated { self?.ended() }
            }
            .store(in: &watching)
        let messages = messenger.messages(of: TableMessage.self)
        receiving = Task { [weak self] in
            for await (message, context) in messages {
                self?.onMessage(message, context.source.id.uuidString)
            }
        }
        session.join()
    }

    func leave() {
        stop()
        session.leave()
    }

    /// The completion-handler version keeps messages in the order they were sent. SharePlay calls the
    /// handler on a thread of its own. Without `@Sendable`, Swift takes it to belong to the main
    /// thread like the rest of this class, and stops the app when it doesn't.
    func send(_ message: TableMessage, to destination: SharedTable.Destination) {
        switch destination {
        case .everyone:
            messenger.send(message, to: .all) { @Sendable _ in }
        case .phone(let id):
            guard let participant = participants[id] else { return }
            messenger.send(message, to: .only(participant)) { @Sendable _ in }
        }
    }

    private func participantsChanged(_ active: Set<Participant>) {
        let others = active.filter { $0.id != session.localParticipant.id }
        participants = Dictionary(uniqueKeysWithValues: others.map { ($0.id.uuidString, $0) })
        onPhones(Set(participants.keys))
    }

    private func ended() {
        stop()
        onEnd()
    }

    private func stop() {
        receiving?.cancel()
        watching = []
    }
}

/// Starts SharePlay: at once during a FaceTime call, or by inviting people first.
struct PlayTogetherButton: View {
    @StateObject private var call = GroupStateObserver()
    @State private var isInviting = false
    @State private var hasFailed = false
    @State private var hasStarted = false
    private let title: String
    private let metal: PlateButton.Metal
    private let height: CGFloat
    private let startsAtOnce: Bool

    /// `startsAtOnce` doesn't wait for a tap if a call is already on.
    init(title: String, metal: PlateButton.Metal = .brass, height: CGFloat = 56, startsAtOnce: Bool = false) {
        self.title = title
        self.metal = metal
        self.height = height
        self.startsAtOnce = startsAtOnce
    }

    var body: some View {
        Button(title) {
            if call.isEligibleForGroupSession { offer() } else { isInviting = true }
        }
        .buttonStyle(PlateButton(metal: metal, height: height))
        .onAppear {
            guard startsAtOnce, !hasStarted, call.isEligibleForGroupSession else { return }
            hasStarted = true
            offer()
        }
        .sheet(isPresented: $isInviting) { InviteSheet() }
        .alert("SharePlay didn’t start", isPresented: $hasFailed) {
        } message: {
            Text("Check that SharePlay is on in Settings, under FaceTime, then try again.")
        }
    }

    /// Puts the game to everyone on the call. The session then arrives by itself.
    private func offer() {
        Task {
            do { hasFailed = try await !PlayTogether().activate() } catch { hasFailed = true }
        }
    }
}

/// Apple's own sheet for inviting people to a call.
private struct InviteSheet: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        (try? GroupActivitySharingController(PlayTogether())) ?? UIViewController()
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

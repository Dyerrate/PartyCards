import GameRules
import SharedPlay
import SwiftUI

/// Name and face. Both are remembered for next time.
struct ProfileScreen: View {
    let model: GameModel
    let onDone: () -> Void
    @State private var name = ""
    @State private var face = Face.toad
    @FocusState private var isTyping: Bool

    /// Faces other people have. Bots give theirs up.
    private var taken: [Face: String] {
        var taken: [Face: String] = [:]
        for person in model.people where person.id != model.playerID && !person.isSimulated {
            if let face = Face(rawValue: person.face) { taken[face] = person.name }
        }
        return taken
    }

    private var canContinue: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && taken[face] == nil
    }

    var body: some View {
        Stage(width: 390, height: 788) { height in
            VStack(alignment: .leading, spacing: 0) {
                Text("Who are you tonight?").display(42, minimum: 30).lineLimit(1).accessibilityAddTraits(.isHeader)
                Text("Your name").bodyText(bold: true).padding(.top, 22).padding(.bottom, 6)
                TextField("", text: $name)
                    .display(24)
                    .foregroundStyle(Palette.ink)
                    .tint(Palette.pinkEdge)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 16)
                    .frame(height: 54)
                    .background(Palette.cream, in: Corners.row)
                    .accessibilityLabel("Your name")
                    .onChange(of: name) { _, new in
                        if new.count > Profile.longestName { name = String(new.prefix(Profile.longestName)) }
                    }
                Text("10 letters at most. Everyone at the table sees it.").bodyText(14).padding(.top, 7)
                Text("Your face").bodyText(bold: true).padding(.top, 24).padding(.bottom, 8)
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 4), spacing: 8) {
                    ForEach(Face.allCases, id: \.self) { choice($0) }
                }
                Text("Faded faces are taken.").bodyText(14).padding(.top, 10)
            }
            .at(20, 8, width: 350)
            Button("Take a seat") {
                model.saveProfile(name: name, face: face)
                onDone()
            }
            .buttonStyle(ChunkyButton())
            .disabled(!canContinue)
            .opacity(canContinue ? 1 : 0.5)
            .at(20, height - 102, width: 350)
        }
        .ignoresSafeArea(.keyboard)
        .foregroundStyle(Palette.cream)
        .background(Palette.room.ignoresSafeArea().onTapGesture { isTyping = false })
        .onAppear {
            name = model.profile?.name ?? ""
            let current = model.people.first { $0.id == model.playerID }?.face ?? model.profile?.face
            face = current.flatMap(Face.init) ?? Face.allCases.first { taken[$0] == nil } ?? .toad
        }
    }

    private func choice(_ option: Face) -> some View {
        let isSelected = option == face, owner = taken[option]
        return Button {
            face = option
            isTyping = false
        } label: {
            VStack(spacing: 0) {
                FaceView(face: option, size: 68).opacity(owner == nil ? 1 : 0.35)
                Text(owner ?? option.label)
                    .font(Fonts.interface(14, weight: 800))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(isSelected ? Palette.ink : Palette.cream)
            .padding(.horizontal, 2)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(isSelected ? Palette.pink : Palette.roomDeep, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .disabled(owner != nil)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct LobbyScreen: View {
    let model: GameModel
    @State private var isEditingProfile = false

    private var seated: [Person] { model.people.filter { $0.place == .seated } }

    private var hint: String {
        if model.people.contains(where: { $0.id == model.playerID && $0.place == .tableFull }) {
            return "Table’s full. Enjoy the show."
        }
        return model.lobby?.canStart == true
            ? "Everyone who opens the app on this call joins this table."
            : "You need four to play. Fill the empty seats with bots, or wait for friends."
    }

    var body: some View {
        Stage(width: 390, height: 788) { height in
            Button { model.quit() } label: {
                Text("Leave").bodyText(bold: true).frame(minWidth: 44, minHeight: 44, alignment: .leading)
            }
            .at(20, 0)
            VStack(alignment: .leading, spacing: 4) {
                Text("Pull up a chair").display(42).accessibilityAddTraits(.isHeader)
                Text(model.lobby == nil ? "Finding the table." : hint).bodyText()
            }
            .at(20, 46, width: 350)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 3), spacing: 8) {
                    ForEach(seated) { tile($0) }
                }
                .padding(3)
            }
            .scrollBounceBehavior(.basedOnSize)
            .at(17, 150, width: 356, height: height - 356)
            if let lobby = model.lobby {
                fillSwitch(lobby).at(20, height - 194, width: 350)
                VStack(spacing: 10) {
                    Button("Deal the cards") { model.dealCards() }
                        .buttonStyle(ChunkyButton())
                        .disabled(!lobby.canStart)
                        .opacity(lobby.canStart ? 1 : 0.5)
                    Text("Six rounds. The last one counts double.").bodyText(15)
                }
                .at(20, height - 122, width: 350, alignment: .top)
            }
        }
        .foregroundStyle(Palette.cream)
        .background(Palette.room.ignoresSafeArea())
        .fullScreenCover(isPresented: $isEditingProfile) {
            ProfileScreen(model: model) { isEditingProfile = false }
        }
    }

    private func fillSwitch(_ lobby: GameModel.Lobby) -> some View {
        Toggle(isOn: Binding(get: { lobby.fillsEmptySeats }, set: { model.setFillsEmptySeats($0) })) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Fill empty seats").display(22)
                Text("Bots leave when friends join").bodyText(14)
            }
        }
        .tint(Palette.pinkEdge)
    }

    private func tile(_ person: Person) -> some View {
        let isMe = person.id == model.playerID
        return Button { isEditingProfile = true } label: {
            VStack(spacing: 0) {
                PlayerFace(id: person.id, size: 82)
                Text(person.name).display(person.isSimulated ? 18 : 21, minimum: 12).lineLimit(1)
                Text(isMe ? "You, tap to change" : (person.isSimulated ? "Just a bot" : "Ready"))
                    .bodyText(14)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 4)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
            .background(Palette.roomDeep, in: RoundedRectangle(cornerRadius: 19))
            .overlay {
                if person.isSimulated {
                    RoundedRectangle(cornerRadius: 19).strokeBorder(Color(hex: 0xC77B3B), lineWidth: 3)
                }
            }
        }
        .buttonStyle(.plain)
        // Not `disabled`, which would fade everyone else as if they had dropped out.
        .allowsHitTesting(isMe)
        .accessibilityElement(children: .combine)
    }
}

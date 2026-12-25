import GameRules
import SharedPlay
import SwiftUI

/// Name and face. Both are remembered for next time.
struct ProfileScreen: View {
    let model: GameModel
    var onBack: (() -> Void)?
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
        Stage { height in
            Shade(height: 150)
            if let onBack { WordButton("Back", action: onBack).at(20, 50) }
            Text("Who are you tonight?")
                .font(Fonts.display(31))
                .accessibilityAddTraits(.isHeader)
                .at(20, 90, width: 350, alignment: .top)
            Portrait(face: face, mood: .smug, width: 196).at(97, 124)
            nameField.at(75, 340, width: 240, height: 56)
            VStack(spacing: 2) {
                Text("\(face.label). \(face.line)").bodyText(17, bold: true)
                Text("Type your name, 10 letters at most. Then pick a face.").bodyText(14)
            }
            .at(10, 408, width: 370, alignment: .top)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 4) {
                ForEach(Face.allCases, id: \.self) { choice($0) }
            }
            .at(14, 458, width: 362)
            Button("Take a seat") {
                model.saveProfile(name: name, face: face)
                onDone()
            }
            .buttonStyle(PlateButton(height: 60))
            .disabled(!canContinue)
            .opacity(canContinue ? 1 : 0.55)
            .at(20, height - 116, width: 350)
        }
        .ignoresSafeArea(.keyboard)
        .background { Room().onTapGesture { isTyping = false } }
        .onAppear {
            name = model.profile?.name ?? ""
            let current = model.people.first { $0.id == model.playerID }?.face ?? model.profile?.face
            face = current.flatMap(Face.init) ?? Face.allCases.first { taken[$0] == nil } ?? .toad
        }
    }

    /// Typed straight onto the portrait's brass plate.
    private var nameField: some View {
        TextField("", text: $name, prompt: Text("Your name").foregroundStyle(Color(hex: 0x8A7566)))
            .font(Fonts.display(25))
            .multilineTextAlignment(.center)
            .foregroundStyle(Palette.ink)
            .tint(Palette.gain)
            .focused($isTyping)
            .submitLabel(.done)
            .autocorrectionDisabled()
            .padding(.horizontal, 30)
            .frame(width: 226, height: 42)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 5))
            .overlay(alignment: .trailing) {
                Image(systemName: "pencil")
                    .font(.system(size: 17, weight: .black))
                    .foregroundStyle(Palette.brassLo)
                    .padding(.trailing, 10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .frame(width: 240, height: 56)
            .background(LinearGradient(colors: [Palette.brassHi, Palette.brass], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 9))
            .background { RoundedRectangle(cornerRadius: 9).fill(Palette.brassLo).offset(y: 4) }
            .background { RoundedRectangle(cornerRadius: 9).fill(Palette.shadow).offset(y: 9) }
            .accessibilityLabel("Your name")
            .onChange(of: name) { _, new in
                if new.count > Profile.longestName { name = String(new.prefix(Profile.longestName)) }
            }
    }

    private func choice(_ option: Face) -> some View {
        let isSelected = option == face, owner = taken[option]
        return Button {
            face = option
            isTyping = false
        } label: {
            VStack(spacing: 2) {
                Portrait(face: option, width: 76, isTaken: owner != nil).opacity(owner == nil ? 1 : 0.62)
                Text(owner.map { "\($0) has it" } ?? option.label)
                    .font(Fonts.interface(14, weight: 800))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .foregroundStyle(Palette.cream)
            .padding(.top, 5)
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 12).fill(Palette.roomLo.opacity(0.55))
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.lip, lineWidth: 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .allowsHitTesting(owner == nil)
        .accessibilityLabel(owner.map { "\(option.label), taken by \($0)" } ?? option.label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A name on a wide plate, like a place card stood in front of someone.
private struct PlaceCard: View {
    let text: String
    var width: CGFloat = 100
    var isPaper = false
    var isReady = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        HStack(spacing: 6) {
            if isReady {
                Image(systemName: "checkmark.circle.fill")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Palette.brassHi, Palette.ink)
                    .font(.system(size: 16, weight: .black))
            }
            Text(text).font(Fonts.display(16)).lineLimit(1).minimumScaleFactor(0.65)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 7)
        .frame(width: width, height: 27)
        .background(
            LinearGradient(
                colors: isPaper ? [Palette.paper, Palette.cream] : [Color(hex: 0xFBD070), Palette.brass], startPoint: .top,
                endPoint: .bottom), in: shape)
        .background { shape.fill(isPaper ? Color(hex: 0xD4AE72) : Palette.brassLo).offset(y: 3) }
        .background { shape.fill(Palette.shadow).offset(y: 6) }
    }
}

struct LobbyScreen: View {
    let model: GameModel
    @State private var isEditingProfile = false

    /// Free places, in the order they fill up. The middle of each chest, 0.2 heads above the plate.
    private static let places: [CGPoint] = [
        CGPoint(x: 195, y: 244), CGPoint(x: 66, y: 338), CGPoint(x: 324, y: 338), CGPoint(x: 66, y: 464),
        CGPoint(x: 324, y: 464), CGPoint(x: 70, y: 606), CGPoint(x: 320, y: 606),
    ]

    private var me: Person? { model.people.first { $0.id == model.playerID && $0.place == .seated } }
    private var others: [Person] { model.people.filter { $0.place == .seated && $0.id != model.playerID } }

    private var hint: String {
        guard let lobby = model.lobby else { return "Finding the table." }
        if model.people.contains(where: { $0.id == model.playerID && $0.place == .tableFull }) {
            return "Table’s full. Enjoy the show."
        }
        if !lobby.isHost { return "You’re at \(lobby.hostName)’s table." }
        return model.connection == .nearby
            ? "Friends in the room can tap Join nearby." : "Everyone on the call can open the app and join."
    }

    var body: some View {
        Stage { height in
            Shade(height: 190)
            Picture("part-coffin-lobby", 87, 240, 224, 430)
            WordButton("Leave") { model.quit() }.at(20, 50)
            VStack(spacing: 3) {
                Text("Pull up a chair").font(Fonts.display(38)).accessibilityAddTraits(.isHeader)
                Text(hint).bodyText()
            }
            .at(20, 88, width: 350, alignment: .top)
            if let lobby = model.lobby {
                chairs(lobby)
                if lobby.isHost, lobby.mostBots > 0 { bots(lobby).at(124, 378, width: 142) } else { pile }
                foot(lobby).at(20, height - 122, width: 350, alignment: .top)
            }
            if let visitor = model.visitor {
                LinearGradient(
                    stops: [.init(color: Palette.roomLo.opacity(0), location: 0), .init(color: Palette.roomLo.opacity(0.95), location: 0.4)],
                    startPoint: .top, endPoint: .bottom)
                    .at(-60, height - 304, width: 510, height: 310)
                VisitorCard(visitor: visitor, stageHeight: height) { model.answerVisitor(letIn: $0) }
            }
        }
        .background { Room() }
        .fullScreenCover(isPresented: $isEditingProfile) {
            ProfileScreen(model: model, onBack: { isEditingProfile = false }) { isEditingProfile = false }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: model.visitor)
    }

    // MARK: Round the coffin

    @ViewBuilder private func chairs(_ lobby: GameModel.Lobby) -> some View {
        let taken = zip(others, Self.places).sorted { $0.1.y < $1.1.y }
        ForEach(others.count..<max(others.count, lobby.capacity - 1), id: \.self) { index in
            let spot = Self.places[index]
            ZStack(alignment: .topLeading) {
                Picture("part-chair", spot.x - 28, spot.y - 71, 56, 92)
                PlaceCard(text: "Free", isPaper: true).at(spot.x - 50, spot.y - 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Empty chair")
        }
        ForEach(taken, id: \.0.id) { person, spot in seat(person, spot) }
        if let me {
            Button { isEditingProfile = true } label: {
                ZStack(alignment: .topLeading) {
                    Color.clear.frame(width: 120, height: 130)
                    Figure(face: Face(rawValue: me.face) ?? .toad, mood: .smug, width: 108).at(6, 0)
                    PlaceCard(text: "\(me.name) (you)", width: 116).at(2, 96)
                }
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(me.name), you")
            .accessibilityHint("Change your name or face")
            .accessibilityAddTraits(.isButton)
            .at(135, 537)
        }
    }

    private func seat(_ person: Person, _ spot: CGPoint) -> some View {
        let isRight = spot.x > 195, left = spot.x - 48, top = spot.y - 86, isHere = person.presence == .here
        return ZStack(alignment: .topLeading) {
            // The wind-up key gives a bot away.
            if person.isSimulated {
                Picture("part-bot-key", isRight ? left + 51 : left - 13, top + 38, 58, 38, isFlipped: !isRight)
            }
            Figure(face: Face(rawValue: person.face) ?? .toad, width: 96, isFlipped: isRight)
                .opacity(isHere ? 1 : 0.4)
                .at(left, top)
            PlaceCard(text: isHere ? person.name : "Back soon", isReady: isHere && !person.isSimulated).at(spot.x - 50, spot.y - 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(person.name)
        .accessibilityValue(person.isSimulated ? "Just a bot" : (isHere ? "Ready" : "Back soon"))
    }

    private var pile: some View {
        ForEach([(3, -6, 5.0), (-2, -1, -3.0), (0, 4, 1.0)], id: \.2) { x, y, turn in
            CardBack(width: 108).rotationEffect(.degrees(turn)).at(141 + CGFloat(x), 366 - CGFloat(y))
        }
    }

    private func bots(_ lobby: GameModel.Lobby) -> some View {
        Paper(margin: 4, line: 2, drop: 7) {
            VStack(spacing: 7) {
                Lines(lines: ["Fill empty", "seats"], size: 18)
                CountStepper(count: lobby.bots, range: 0...lobby.mostBots, unit: "bot") { model.setBots($0) }
                Text("Bots leave when friends turn up.").font(Fonts.interface(13, weight: 600)).foregroundStyle(Palette.mutedInk)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 5)
            .padding(.vertical, 8)
        }
    }

    // MARK: Starting

    private func foot(_ lobby: GameModel.Lobby) -> some View {
        VStack(spacing: 8) {
            if lobby.isHost, lobby.canStart {
                Button("Deal the cards") { model.dealCards() }.buttonStyle(PlateButton(height: 60))
            } else {
                Text(lobby.isHost ? "You need four to play" : "Waiting for \(lobby.hostName) to deal")
                    .display(20, minimum: 14)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Color(hex: 0x16302A), in: RoundedRectangle(cornerRadius: 9))
            }
            Text("Six rounds. The last one counts double.").bodyText(14)
        }
    }
}

/// Fewer, how many, more. A button that can't do anything lies flat.
struct CountStepper: View {
    let count: Int
    let range: ClosedRange<Int>
    let unit: String
    let onChange: (Int) -> Void

    var body: some View {
        HStack {
            step("minus", "One \(unit) fewer", count - 1)
            Spacer(minLength: 0)
            Text("\(count)").font(Fonts.display(28)).accessibilityLabel("\(count) \(unit)s")
            Spacer(minLength: 0)
            step("plus", "One more \(unit)", count + 1)
        }
    }

    private func step(_ symbol: String, _ label: String, _ next: Int) -> some View {
        let isLive = range.contains(next), shape = RoundedRectangle(cornerRadius: 9)
        return Button { onChange(next) } label: {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .black))
                .foregroundStyle(isLive ? Palette.ink : Color(hex: 0xD0A768))
                .frame(width: 44, height: 44)
                .background {
                    if isLive {
                        shape.fill(Palette.brassLo).offset(y: 4)
                        shape.fill(LinearGradient(colors: [Color(hex: 0xF8CB66), Palette.brass], startPoint: .top, endPoint: .bottom))
                    } else {
                        shape.fill(Color(hex: 0xF1DBB1)).offset(y: 4)
                    }
                }
                .padding(.bottom, 4)
        }
        .buttonStyle(.plain)
        .disabled(!isLive)
        .accessibilityLabel(label)
    }
}

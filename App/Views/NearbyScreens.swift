import NearbyPlay
import SwiftUI

extension Visitor {
    var picture: Face { Face(rawValue: face) ?? .toad }
}

/// Everything between choosing to play in the same room and sitting at the table.
struct NearbyFlow: View {
    let model: GameModel
    let step: NearbyModel.Step

    private var nearby: NearbyModel { model.nearby }

    var body: some View {
        switch step {
        case .whoAreYou(let isHosting):
            ProfileScreen(model: model, onBack: nearby.stop) { nearby.begin(isHosting: isHosting) }
        case .asking(let isHosting):
            NearbyAskScreen(isHosting: isHosting, onBack: nearby.stop) { nearby.open(isHosting: isHosting) }
        case .denied:
            NearbyDeniedScreen(onBack: nearby.stop, onFaceTime: model.gatherOnFaceTime)
        case .finding:
            NearbyFindScreen(
                tables: nearby.tables, hasLookedAWhile: nearby.hasLookedAWhile, onBack: nearby.stop,
                onHost: model.gather, onJoin: nearby.join)
        case .knocking(let host, let knock):
            NearbyKnockScreen(host: host, knock: knock, onLeave: nearby.stopKnocking)
        }
    }
}

/// Says why before iOS asks its own question.
struct NearbyAskScreen: View {
    let isHosting: Bool
    let onBack: () -> Void
    let onGo: () -> Void

    var body: some View {
        Stage { height in
            WordButton("Back", action: onBack).at(20, 50)
            Figure(face: .owl, mood: .shock, width: 250).at(70, 112)
            LidTop(top: 376)
            NoticeCard(
                title: "Mind if we look around?",
                text: isHosting
                    ? "To let your friends find your table, your phone has to look for other phones in the room."
                    : "To find your friends’ table, your phone has to look for other phones in the room.",
                foot: "Tap Allow when it asks", titleSize: 31)
                .at(20, 420, width: 350)
            Button(isHosting ? "Host a table" : "Find a table", action: onGo)
                .buttonStyle(PlateButton(height: 60))
                .at(20, height - 120, width: 350)
        }
        .background { Room() }
    }
}

struct NearbyDeniedScreen: View {
    let onBack: () -> Void
    let onFaceTime: () -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        Stage { height in
            WordButton("Back", action: onBack).at(20, 50)
            Figure(face: .goose, width: 250).at(70, 112)
            LidTop(top: 376, isNight: true)
            NoticeCard(
                title: "We can’t see a thing",
                text: "Your phone isn’t letting us look for other phones. Turn on Local Network for this game in Settings.",
                foot: "Then come straight back", titleSize: 31)
                .at(20, 420, width: 350)
            VStack(spacing: 10) {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(PlateButton())
                Button("Play over FaceTime", action: onFaceTime).buttonStyle(PlateButton(metal: .paper, height: 46))
            }
            .at(20, height - 148, width: 350)
        }
        .background { Room(isNight: true) }
    }
}

struct NearbyFindScreen: View {
    struct Row: Identifiable, Equatable {
        let id: String
        let sign: TableSign
    }

    let tables: [Row]
    let hasLookedAWhile: Bool
    let onBack: () -> Void
    let onHost: () -> Void
    let onJoin: (String) -> Void

    private var line: String {
        switch tables.count {
        case 0: "Looking for games in this room"
        case 1: "One game in this room."
        default: "\(tables.count.inWords.capitalized) games in this room. Whose are you in?"
        }
    }

    var body: some View {
        Stage { height in
            Shade(height: 190)
            WordButton("Back", action: onBack).at(20, 50)
            VStack(spacing: 4) {
                Text("Pick a table").font(Fonts.display(38)).accessibilityAddTraits(.isHeader)
                Text(line).bodyText()
            }
            .at(20, 92, width: 350, alignment: .top)
            if !tables.isEmpty {
                LidTop(top: 470)
                Prop("candelabra", 90, 424, 210)
                ScrollView {
                    VStack(spacing: 18) {
                        ForEach(tables) { row($0) }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 14)
                }
                .scrollBounceBehavior(.basedOnSize)
                .at(0, 184, width: 390, height: tables.count > 2 ? height - 330 : 250)
                Text("Not here? Ask them to tap **Start a game**.\nOn FaceTime? Tap the invite on the call instead.")
                    .bodyText()
                    .multilineTextAlignment(.center)
                    .at(20, height - 128, width: 350, alignment: .top)
            } else {
                Figure(face: .raccoon, mood: hasLookedAWhile ? .shock : .idle, width: 230).at(80, 158)
                LidTop(top: 400)
                if hasLookedAWhile {
                    NoticeCard(
                        title: "No games here yet",
                        text: "Check your friend tapped Start a game, then In this room. Both phones need Wi\u{2011}Fi switched on, but no internet.",
                        foot: "Still looking", titleSize: 30)
                        .at(20, 440, width: 350)
                    Button("Start a game", action: onHost)
                        .buttonStyle(PlateButton(metal: .paper))
                        .at(20, height - 120, width: 350)
                } else {
                    ProgressView().tint(Palette.brassHi).controlSize(.large).at(20, 480, width: 350, alignment: .top)
                    Text("On FaceTime? Tap the invite on the call instead.")
                        .bodyText()
                        .multilineTextAlignment(.center)
                        .at(20, height - 128, width: 350, alignment: .top)
                }
            }
        }
        .background { Room() }
        .animation(.easeInOut(duration: 0.25), value: tables)
    }

    private func row(_ table: Row) -> some View {
        let sign = table.sign, isFull = sign.isFull
        return Button { onJoin(table.id) } label: {
            Paper(margin: 5, line: 2) {
                HStack(spacing: 13) {
                    Portrait(face: sign.host.picture, width: 62).opacity(isFull ? 0.6 : 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(sign.host.name)’s table").display(21, minimum: 13).lineLimit(1)
                        Text(isFull ? "No chairs left" : "\(sign.phones) in, room for \(8 - sign.phones)")
                            .bodyText(15)
                            .foregroundStyle(Palette.mutedInk)
                    }
                    Spacer(minLength: 0)
                    if isFull {
                        Text("Full")
                            .font(Fonts.display(19))
                            .foregroundStyle(Palette.mutedInk)
                            .frame(width: 74, height: 43)
                            .background(Color(hex: 0xF1DBB1), in: RoundedRectangle(cornerRadius: 9))
                    } else {
                        Text("Join")
                            .font(Fonts.display(19))
                            .frame(width: 74, height: 43)
                            .background(Palette.brass, in: RoundedRectangle(cornerRadius: 9))
                            .background { RoundedRectangle(cornerRadius: 9).fill(Palette.brassLo).offset(y: 4) }
                    }
                }
                .padding(.horizontal, 9)
                .frame(height: 90)
            }
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isFull)
        .accessibilityElement(children: .combine)
    }
}

struct NearbyKnockScreen: View {
    let host: Visitor
    let knock: NearbyModel.Knock
    let onLeave: () -> Void

    var body: some View {
        Stage { height in
            switch knock {
            case .connecting:
                door(.idle)
                notice("Knock, knock", "Finding \(host.name)’s phone.", "One moment")
            case .waiting(let code):
                Doorway(face: host.picture, mood: .smug, top: 40)
                LidTop(top: 390)
                MatchingNumber(code: code, size: 54).at(75, 418, width: 240)
                NoticeCard(
                    title: "Knock, knock",
                    text: "\(host.name)’s phone should show this number too. If it does, they can let you in.",
                    foot: "Waiting for \(host.name)")
                    .at(20, 512, width: 350)
            case .busy:
                door(.idle)
                notice(
                    "Shh, they’ve started", "\(host.name)’s table is in the middle of a round. We’ll knock as soon as it ends.",
                    "Waiting for the round to finish")
            case .turnedAway:
                door(.idle)
                notice("Not tonight", "\(host.name) didn’t let you in. Maybe it’s the wrong table. Maybe it’s you.")
            case .full:
                door(.shock)
                notice("Standing room only", "\(host.name)’s table is full. Eight phones is the most it can hold.")
            case .lost:
                door(.idle)
                notice("Nobody answered", "We lost \(host.name)’s phone. Check it’s still in the room, with Wi\u{2011}Fi on.")
            }
            Button(isOver ? "Find another table" : "Never mind", action: onLeave)
                .buttonStyle(PlateButton(metal: isOver ? .brass : .paper))
                .at(20, height - 120, width: 350)
        }
        .background { Room() }
        .thud(.warning, trigger: isOver) { _, over in over }
    }

    private var isOver: Bool {
        switch knock {
        case .connecting, .waiting, .busy: false
        case .turnedAway, .full, .lost: true
        }
    }

    @ViewBuilder private func door(_ mood: Face.Mood) -> some View {
        Doorway(face: host.picture, mood: mood, top: 66)
        LidTop(top: 416)
    }

    private func notice(_ title: String, _ text: String, _ foot: String? = nil) -> some View {
        NoticeCard(title: title, text: text, foot: foot).at(20, 448, width: 350)
    }
}

/// The number both phones show, engraved on brass.
struct MatchingNumber: View {
    let code: String
    let size: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        HStack(spacing: size * 0.15) {
            ForEach(Array(code.enumerated()), id: \.offset) { _, digit in Text(String(digit)) }
        }
        .font(Fonts.display(size))
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity)
        .frame(height: size + 14)
        .background(LinearGradient(colors: [Palette.brassHi, Palette.brass], startPoint: .top, endPoint: .bottom), in: shape)
        .overlay { shape.strokeBorder(Color(hex: 0xD79C30), lineWidth: 3) }
        .background { shape.fill(Palette.brassLo).offset(y: 4) }
        .background { shape.fill(Palette.shadow).offset(y: 8) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(code.map(String.init).joined(separator: ", "))
    }
}

/// Someone at the door, as the host sees it.
struct VisitorCard: View {
    let visitor: GameModel.Visit
    let stageHeight: CGFloat
    let onAnswer: (Bool) -> Void

    var body: some View {
        Paper(margin: 5, line: 2) {
            VStack(spacing: 10) {
                HStack(spacing: 14) {
                    Portrait(face: visitor.visitor.picture, mood: .smug, width: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(visitor.visitor.name) wants in").display(28, minimum: 16).lineLimit(1).accessibilityAddTraits(.isHeader)
                        Text("Does their phone say this?").bodyText().foregroundStyle(Palette.mutedInk)
                    }
                    Spacer(minLength: 0)
                }
                MatchingNumber(code: visitor.code, size: 36)
                HStack(spacing: 12) {
                    Button("Say no") { onAnswer(false) }.buttonStyle(PlateButton(metal: .paper, height: 50))
                    Button("Let in") { onAnswer(true) }.buttonStyle(PlateButton(height: 50))
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .at(14, stageHeight - 260, width: 362)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .id(visitor.id)
        .thud(.impact(weight: .heavy), trigger: visitor.id)
        .onAppear { if Preferences.hasHaptics { UINotificationFeedbackGenerator().notificationOccurred(.warning) } }
    }
}

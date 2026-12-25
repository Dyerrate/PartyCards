import GroupActivities
import SwiftUI

extension Int {
    /// How many people or games, for the middle of a sentence.
    var inWords: String {
        let words = ["none", "one", "two", "three", "four", "five", "six", "seven", "eight"]
        return words.indices.contains(self) ? words[self] : "\(self)"
    }
}

/// From "Start a game" to a table that friends can come to.
struct GatheringFlow: View {
    let model: GameModel
    let step: GameModel.Gathering

    var body: some View {
        switch step {
        case .choosingWhere:
            WhereScreen(
                onBack: { model.gathering = nil }, onRoom: model.gatherInThisRoom, onFaceTime: model.gatherOnFaceTime)
        case .naming:
            ProfileScreen(model: model, onBack: { model.gathering = .choosingWhere }) { model.gathering = .calling }
        case .calling:
            CallScreen(onBack: { model.gathering = .choosingWhere }, onRoom: model.gatherInThisRoom)
        }
    }
}

struct WhereScreen: View {
    let onBack: () -> Void
    let onRoom: () -> Void
    let onFaceTime: () -> Void

    var body: some View {
        Stage { height in
            Shade(height: 200)
            WordButton("Back", action: onBack).at(20, 50)
            Heading(title: "Where is everyone?", text: "Each person needs this game on their iPhone.").at(20, 92, width: 350)
            VStack(spacing: 26) {
                choice("In this room", "Phones find each other over Wi\u{2011}Fi. No internet needed.", action: onRoom) {
                    Figure(face: .possum, mood: .laugh, width: 104).at(8, 2)
                    Figure(face: .toad, mood: .smug, width: 104).at(118, 2)
                    Figure(face: .pig, mood: .laugh, width: 104, isFlipped: true).at(226, 2)
                    LinearGradient(colors: [Color(hex: 0xAA4D29), Color(hex: 0x833019)], startPoint: .top, endPoint: .bottom)
                        .at(0, 100, width: 340, height: 40)
                        .background { Color(hex: 0x5E2413).at(0, 95, width: 340, height: 40) }
                }
                choice("On FaceTime", "Everyone on the call gets an invite.", action: onFaceTime) {
                    tile(.goose, .smug).at(22, 14)
                    tile(.raccoon, .laugh).at(120, 14)
                    tile(.owl, .shock).at(218, 14)
                }
            }
            .at(20, 190, width: 350)
            EvenLines { Text("Some here and some far away? Pick FaceTime, and everyone joins the call.").bodyText().lineSpacing(2) }
                .multilineTextAlignment(.center)
                .at(20, 716, width: 350, alignment: .top)
        }
        .background { Room() }
    }

    /// A picture over a few words, all of it one button.
    private func choice(
        _ title: String, _ text: String, action: @escaping () -> Void, @ViewBuilder picture: () -> some View
    ) -> some View {
        let scene = ZStack(alignment: .topLeading) { picture() }
        return Button(action: action) {
            Paper(line: 2) {
                VStack(spacing: 0) {
                    scene
                        .frame(width: 332, height: 128, alignment: .topLeading)
                        .background(Palette.room)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                        .padding(.top, 2)
                        .accessibilityHidden(true)
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(title).font(Fonts.display(25))
                            Text(text).bodyText(15).foregroundStyle(Palette.mutedInk).fixedSize(horizontal: false, vertical: true)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 26, weight: .black)).padding(.trailing, 14)
                    }
                    .padding(.leading, 15)
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(height: 232)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// A face on a video call.
    private func tile(_ face: Face, _ mood: Face.Mood) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        return Figure(face: face, mood: mood, width: 98)
            .offset(x: -3, y: 8)
            .frame(width: 92, height: 104, alignment: .topLeading)
            .background(LinearGradient(colors: [Palette.nightHi, Palette.night], startPoint: .top, endPoint: .bottom))
            .clipShape(shape)
            .background { shape.inset(by: -3).fill(Palette.paper) }
            .background { shape.inset(by: -3).fill(Palette.shadow).offset(y: 6) }
    }
}

/// Before the game is on a call. Apple's own sheet picks the people and starts the call with the
/// game attached; during a call, the game only has to be offered to everyone on it.
private struct CallScreen: View {
    let onBack: () -> Void
    let onRoom: () -> Void
    @StateObject private var call = GroupStateObserver()

    var body: some View {
        CallNotice(isOnCall: call.isEligibleForGroupSession, startsAtOnce: true, onBack: onBack, onRoom: onRoom)
    }
}

struct CallNotice: View {
    let isOnCall: Bool
    /// Offers the game right away to a call that was already on.
    var startsAtOnce = false
    let onBack: () -> Void
    let onRoom: () -> Void

    var body: some View {
        Stage { height in
            Shade(height: 190)
            LonelyHost(face: .toad)
            WordButton("Back", action: onBack).at(20, 50)
            Heading(
                title: isOnCall ? "You’re on a call" : "No call yet",
                text: isOnCall ? "Send everyone on it an invite to the game." : "Start one here, and the game goes with it.")
                .at(20, 92, width: 350)
            Group {
                if isOnCall { StepsCard(invitingOver: .faceTime, hostName: "") } else { StepsCard.calling }
            }
            .at(20, 352, width: 350)
            VStack(spacing: 6) {
                PlayTogetherButton(title: isOnCall ? "Invite the call" : "Call friends", height: 60, startsAtOnce: startsAtOnce)
                WordButton("We’re in the same room", isUnderlined: true, action: onRoom)
            }
            .at(20, height - 142, width: 350)
        }
        .background { Room() }
    }
}

/// A title in the middle, with a line under it.
private struct Heading: View {
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 5) {
            Text(title).display(36, minimum: 26).lineLimit(1).accessibilityAddTraits(.isHeader)
            Text(text).bodyText().multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

/// An empty chapel chair. The picture is cut to the chair, inside a `size` wide drawing.
struct Chair: View {
    let size: CGFloat

    var body: some View {
        Picture("part-chair", size * 0.174, size * 0.035, size * 0.651, size * 1.07)
            .frame(width: size, height: size * 1.1, alignment: .topLeading)
    }
}

/// One person at the coffin, with the chairs behind them still empty.
struct LonelyHost: View {
    let face: Face

    var body: some View {
        Chair(size: 100).at(8, 210)
        Chair(size: 100).at(282, 210)
        Chair(size: 84).at(84, 218)
        Chair(size: 84).at(222, 218)
        Figure(face: face, width: 150).at(120, 168)
        LidTop(top: 318)
    }
}

/// What to do, in numbered steps. Shown for as long as nobody has come.
struct StepsCard: View {
    private let title: String
    private let steps: [String]
    private let foot: String

    static let calling = StepsCard(
        title: "How it works",
        steps: ["Tap **Call friends** and pick who’s playing.", "Tap FaceTime to call them.", "They answer, then tap the invite to the game."],
        foot: "They need this game on their iPhone first.")

    private init(title: String, steps: [String], foot: String) {
        self.title = title
        self.steps = steps
        self.foot = foot
    }

    /// What friends do on their own phones.
    init(invitingOver connection: GameModel.Connection?, hostName: String) {
        self = connection == .nearby
            ? StepsCard(
                title: "On their iPhone",
                steps: ["Open this game.", "Tap **Join a game**.", "Pick **\(hostName)’s table**. Then you let them in."],
                foot: "Everyone needs Wi\u{2011}Fi switched on. No internet needed.")
            : StepsCard(
                title: "On their iPhone",
                steps: ["Tap the invite on the call.", "Pick a name and a face.", "They take a seat here."],
                foot: "No invite? They need this game on their iPhone first.")
    }

    var body: some View {
        Paper(line: 2) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Fonts.display(23)).accessibilityAddTraits(.isHeader).padding(.bottom, 5)
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    if index > 0 { divider }
                    HStack(spacing: 14) {
                        Text("\(index + 1)")
                            .font(Fonts.display(21))
                            .frame(width: 36, height: 36)
                            .background(
                                LinearGradient(colors: [Color(hex: 0xFBD070), Palette.brass], startPoint: .top, endPoint: .bottom), in: Circle())
                            .background { Circle().fill(Palette.brassLo).offset(y: 3) }
                        Text(.init(step)).bodyText(18).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 11)
                    .accessibilityElement(children: .combine)
                }
                divider.padding(.top, 5)
                Text(foot).bodyText(15).foregroundStyle(Palette.mutedInk).fixedSize(horizontal: false, vertical: true).padding(.top, 11)
            }
            .padding(.horizontal, 17)
            .padding(.top, 13)
            .padding(.bottom, 11)
        }
    }

    private var divider: some View { Rectangle().fill(Palette.paperLine).frame(height: 2) }
}

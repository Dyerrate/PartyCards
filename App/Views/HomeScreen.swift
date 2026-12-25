import SwiftUI

struct HomeScreen: View {
    @Bindable var model: GameModel
    @State private var isRevealed = false
    @State private var showsGuide = false
    @State private var showsSettings = false
    @State private var isPickingBots = false

    private struct Guest: Identifiable {
        let face: Face
        let size, x, base: CGFloat
        var isFlipped = false
        var id: Face { face }
    }

    /// Back row first.
    private let crowd = [
        Guest(face: .mole, size: 112, x: 120, base: 429), Guest(face: .owl, size: 110, x: 272, base: 440, isFlipped: true),
        Guest(face: .goose, size: 120, x: 197, base: 440), Guest(face: .possum, size: 110, x: 46, base: 480),
        Guest(face: .pig, size: 110, x: 344, base: 480, isFlipped: true), Guest(face: .raccoon, size: 108, x: 104, base: 474),
        Guest(face: .toad, size: 110, x: 286, base: 474, isFlipped: true),
    ]

    var body: some View {
        Stage { height in
            Shade(height: 330, strength: 0.72)
            HStack(spacing: 20) {
                Text(AppIdentity.name).font(Fonts.display(20))
                Spacer()
                WordButton("How to play") { showsGuide = true }
                WordButton("Settings") { showsSettings = true }
            }
            .at(20, 50, width: 350)
            title.at(20, 94)
            Text(isRevealed ? "See? Perfectly innocent." : "Tap the bar. We dare you.").bodyText().at(20, 275, width: 350)
            ForEach(crowd) { guest in
                Figure(face: guest.face, mood: .laugh, width: guest.size, isFlipped: guest.isFlipped)
                    .at(guest.x - guest.size / 2, guest.base - guest.size * 1.1)
            }
            Picture("part-coffin-home", 0, 428, 390, 191)
            Prop("doily", 102, 463, 186)
            Prop("casserole", 111, 382, 168)
            controls.at(20, height - 226, width: 350)
            if isPickingBots, let range = model.opponentRange {
                Palette.roomLo.opacity(0.8)
                    .at(-60, 0, width: 510, height: height)
                    .onTapGesture { isPickingBots = false }
                    .accessibilityHidden(true)
                soloCard(range).at(35, 300, width: 320)
            }
        }
        .background { Room() }
        .animation(.easeInOut(duration: 0.2), value: isPickingBots)
        .fullScreenCover(isPresented: $showsGuide) { HowToPlayScreen() }
        .fullScreenCover(isPresented: $showsSettings) { SettingsScreen() }
    }

    private var title: some View {
        ZStack(alignment: .topLeading) {
            word("He put his").at(0, 0)
            CensoredWord(word: "elbow", isRevealed: $isRevealed).at(0, 63)
            word("in").at(208, 58)
            word("my casserole").at(0, 119)
        }
        .accessibilityElement(children: .contain)
    }

    private func word(_ text: String) -> some View {
        Text(text).font(Fonts.display(54)).lineLimit(1).fixedSize().frame(height: 54)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            PlayTogetherButton(height: 60)
            HStack(spacing: 12) {
                Button("Host nearby") { model.nearby.begin(isHosting: true) }
                Button("Join nearby") { model.nearby.begin(isHosting: false) }
            }
            .buttonStyle(PlateButton(metal: .paper, height: 50, padding: 26))
            .padding(.top, 8)
            WordButton("Play alone with bots", isUnderlined: true) { isPickingBots = true }
                .disabled(model.opponentRange == nil)
                .padding(.top, 4)
            Text(model.startError ?? "For adults. 4 to \((model.opponentRange?.upperBound ?? 7) + 1) players, about 10 minutes.").bodyText(14)
        }
    }

    private func soloCard(_ range: ClosedRange<Int>) -> some View {
        Paper(hasCorners: true) {
            VStack(spacing: 12) {
                Text("Just you and the bots").display(24, minimum: 18).lineLimit(1).accessibilityAddTraits(.isHeader)
                CountStepper(count: model.opponents, range: range, unit: "bot") { model.opponents = $0 }.frame(width: 170)
                Text("Their taste is terrible and they vote at random.").bodyText(15).foregroundStyle(Palette.mutedInk)
                Button("Deal me in") {
                    isPickingBots = false
                    model.start()
                }
                .buttonStyle(PlateButton())
                Button { isPickingBots = false } label: {
                    Text("Never mind").bodyText(bold: true).frame(minWidth: 120, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 6)
        }
    }
}

/// A word on a slip of paper under a black bar. Tap to slide the bar off, and again to put it back.
struct CensoredWord: View {
    let word: String
    @Binding var isRevealed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5)
        Button {
            let duration = reduceMotion ? 0.15 : (isRevealed ? 0.2 : 0.28)
            withAnimation(.easeInOut(duration: duration)) { isRevealed.toggle() }
        } label: {
            Text(word)
                .font(Fonts.display(46))
                .fixedSize()
                .frame(width: 196, height: 40)
                .padding(.top, 2)
                .padding(.bottom, 10)
                .foregroundStyle(Palette.ink)
                .overlay(alignment: .bottom) {
                    Capsule().fill(Palette.lip).frame(width: 148, height: 4).padding(.bottom, 4)
                }
                .overlay {
                    CensorBar()
                        .frame(width: 184, height: 48)
                        .offset(x: isRevealed && !reduceMotion ? 210 : 0)
                        .opacity(isRevealed && reduceMotion ? 0 : 1)
                }
                .background(Palette.paper)
                .clipShape(shape)
                .background { shape.fill(Palette.paperEdge).offset(y: 3) }
                .background { shape.fill(Palette.shadow).offset(y: 7) }
        }
        .buttonStyle(.plain)
        .thud(.impact(flexibility: .soft), trigger: isRevealed)
        .accessibilityLabel(isRevealed ? word : "Censored word")
        .accessibilityHint(isRevealed ? "Hides it again" : "Reveals it")
    }
}

struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Preferences.hapticsKey) private var hasHaptics = true
    @AppStorage(Preferences.coversHandKey) private var coversHand = true
    @State private var showsCredits: Bool
    @State private var showsGuide = false

    init(showsCredits: Bool = false) { _showsCredits = State(initialValue: showsCredits) }

    var body: some View {
        Stage { height in
            Shade(height: 170)
            Figure(face: .mole, mood: .smug, width: 148).at(222, 49)
            WordButton("Back") {
                if showsCredits { showsCredits = false } else { dismiss() }
            }
            .at(20, 50)
            Text(showsCredits ? "Credits" : "Settings").font(Fonts.display(44)).accessibilityAddTraits(.isHeader).at(20, 112)
            Paper(margin: 5, line: 2) {
                if showsCredits { credits } else { settings }
            }
            .at(20, 206, width: 350, height: height - 248, alignment: .top)
        }
        .background { Room() }
        .fullScreenCover(isPresented: $showsGuide) { HowToPlayScreen() }
    }

    private var settings: some View {
        VStack(spacing: 0) {
            row("Haptics", "A small thud when a card lands.") {
                Toggle("Haptics", isOn: $hasHaptics)
            }
            row("Hide my hand while screen sharing", "A cloth drops over your cards, so the call can’t read them.") {
                Toggle("Hide my hand while screen sharing", isOn: $coversHand)
            }
            row("Reduce motion", "Set in your phone’s Accessibility settings.") {
                Text("Follows phone").bodyText(15, bold: true)
            }
            link("How to play") { showsGuide = true }
            link("Credits and licenses", isLast: true) { showsCredits = true }
        }
        .labelsHidden()
        .toggleStyle(BrassToggle())
        .padding(.horizontal, 15)
        .padding(.vertical, 6)
    }

    private func row(_ title: String, _ text: String?, isLast: Bool = false, @ViewBuilder end: () -> some View) -> some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).display(21, minimum: 16)
                if let text { Text(text).bodyText(15).foregroundStyle(Palette.mutedInk) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            end()
        }
        .padding(.vertical, 12)
        .frame(minHeight: 76)
        .overlay(alignment: .bottom) {
            if !isLast { Rectangle().fill(Palette.paperLine).frame(height: 2) }
        }
    }

    private func link(_ title: String, isLast: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            row(title, nil, isLast: isLast) { Image(systemName: "chevron.right").font(.system(size: 18, weight: .black)) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var credits: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Lettering").font(Fonts.display(20))
            typeface(Text("Caprasimo").font(Fonts.display(50)), "For anything said out loud.")
            typeface(Text("Figtree").font(Fonts.interface(50, weight: 800)), "For the small print.")
            Text("The deceased").font(Fonts.display(20))
            CensorBar().frame(width: 236, height: 50).accessibilityElement().accessibilityLabel("Name hidden")
            Text("Asked not to be named.").bodyText(17)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    private func typeface(_ name: some View, _ use: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            name
            Text("\(use)\nSIL Open Font License 1.1").bodyText(17)
            Rectangle().fill(Palette.paperLine).frame(height: 2).padding(.top, 8)
        }
    }
}

private struct BrassToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        Button { withAnimation(.easeInOut(duration: 0.15)) { configuration.isOn.toggle() } } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                RoundedRectangle(cornerRadius: 9).fill(isOn ? Palette.room : Color(hex: 0x75645A))
                    .overlay(alignment: .top) {
                        UnevenRoundedRectangle(topLeadingRadius: 9, topTrailingRadius: 9)
                            .fill(isOn ? Palette.roomLo : Palette.ink)
                            .frame(height: 4)
                    }
                Text(isOn ? "On" : "Off")
                    .font(Fonts.interface(14, weight: 800))
                    .foregroundStyle(Palette.paper)
                    .frame(width: 42)
                    .frame(maxWidth: .infinity, alignment: isOn ? .leading : .trailing)
                RoundedRectangle(cornerRadius: 6)
                    .fill(LinearGradient(colors: [Palette.brassHi, Palette.brass], startPoint: .top, endPoint: .bottom))
                    .frame(width: 32, height: 29)
                    .background { RoundedRectangle(cornerRadius: 6).fill(Palette.brassLo).offset(y: 3) }
                    .padding(.horizontal, 4)
            }
            .frame(width: 78, height: 40)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

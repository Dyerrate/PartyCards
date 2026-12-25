import SwiftUI

struct HomeScreen: View {
    @Bindable var model: GameModel
    @State private var isRevealed = false
    @State private var showsGuide = false

    private struct Guest: Identifiable {
        let face: Face
        let size, x, y: CGFloat
        var isFlipped = false
        var id: Face { face }
    }

    private let crowd = [
        Guest(face: .possum, size: 92, x: 4, y: 284),
        Guest(face: .pig, size: 92, x: 294, y: 284, isFlipped: true),
        Guest(face: .mole, size: 104, x: 72, y: 262),
        Guest(face: .badger, size: 104, x: 212, y: 262, isFlipped: true),
        Guest(face: .goose, size: 128, x: 131, y: 252),
    ]

    var body: some View {
        Stage(width: 390, height: 788) { height in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(AppIdentity.name).bodyText(18, bold: true)
                    Spacer()
                    Button { showsGuide = true } label: {
                        Text("How to play").bodyText(bold: true).frame(minHeight: 44)
                    }
                }
                .padding(.vertical, -10)
                FlowLayout(spacing: 10, lineSpacing: 0) {
                    ForEach(["He", "put", "his"], id: \.self) { Text($0) }
                    CensoredWord(word: "elbow", isRevealed: $isRevealed)
                    ForEach(["in", "my", "casserole"], id: \.self) { Text($0) }
                }
                .display(54)
                Text(isRevealed ? "See? Perfectly innocent." : "Tap the bar. We dare you.").bodyText(bold: true)
            }
            .at(24, 6, width: 342)
            ForEach(crowd) { guest in
                FaceView(face: guest.face, size: guest.size, isFlipped: guest.isFlipped).at(guest.x, guest.y)
            }
            TableTop(shape: TableShape(center: CGPoint(x: 195, y: 504), radius: CGSize(width: 250, height: 130)))
            Image("art-casserole").resizable().scaledToFit()
                .accessibilityHidden(true)
                .at(95, 400, width: 200, height: 130)
            controls.at(20, height - 264, width: 350, alignment: .top)
        }
        .foregroundStyle(Palette.cream)
        .background(Palette.room.ignoresSafeArea())
        .fullScreenCover(isPresented: $showsGuide) { HowToPlayScreen() }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            PlayTogetherButton()
            if let range = model.opponentRange {
                Stepper(value: $model.opponents, in: range) {
                    Text("You and \(model.opponents) simulated players").bodyText(bold: true)
                }
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .solid(Palette.cream, edge: Palette.creamEdge, in: Corners.row)
                Button("Play on this phone") { model.start() }.buttonStyle(ChunkyButton(isPrimary: false))
            }
            if let error = model.startError { Text(error).bodyText(bold: true) }
            Text("For adults. 4 to 8 players, about 10 minutes.").bodyText(15)
        }
    }
}

/// A word under a black bar. Tap to slide the bar off, and again to put it back.
struct CensoredWord: View {
    let word: String
    @Binding var isRevealed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            let duration = reduceMotion ? 0.15 : (isRevealed ? 0.2 : 0.28)
            withAnimation(.easeInOut(duration: duration)) { isRevealed.toggle() }
        } label: {
            Text(word)
                .padding(.horizontal, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(Palette.pink).frame(height: 6) }
                .overlay {
                    GeometryReader { space in
                        Rectangle()
                            .fill(Palette.ink)
                            .offset(x: isRevealed && !reduceMotion ? space.size.width : 0)
                            .opacity(isRevealed && reduceMotion ? 0 : 1)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: isRevealed)
        .accessibilityLabel(isRevealed ? word : "Censored word")
        .accessibilityHint(isRevealed ? "Hides it again" : "Reveals it")
    }
}

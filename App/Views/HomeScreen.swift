import SwiftUI

struct HomeScreen: View {
    @Bindable var model: GameModel
    @State private var isRevealed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(AppIdentity.name).display(26, weight: 900).padding(.top, 8)
            Spacer(minLength: 12)
            FlowLayout(spacing: 12) {
                ForEach(["He", "put", "his"], id: \.self) { Text($0) }
                CensoredWord(word: "elbow", isRevealed: $isRevealed)
                ForEach(["in", "my", "casserole"], id: \.self) { Text($0) }
            }
            .display(70, minimum: 50, weight: 900)
            Text(isRevealed ? "See? Perfectly innocent." : "Tap the bar. We dare you.")
                .bodyText(weight: 600)
                .padding(.top, 20)
            Spacer(minLength: 12)

            VStack(spacing: 14) {
                if let range = model.opponentRange {
                    Stepper(value: $model.opponents, in: range) {
                        Text("You and \(model.opponents) simulated players").bodyText(weight: 600)
                    }
                    Button("Start a game") { model.start() }.buttonStyle(BarButton())
                }
                if let error = model.startError {
                    Text(error).bodyText(weight: 600)
                }
                Text("For adults. 4 to 8 players, about 10 minutes.").bodyText(15)
            }
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, Metrics.margin)
        .padding(.bottom, 8)
        .background(Palette.table.ignoresSafeArea())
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
                .overlay(alignment: .bottom) { Rectangle().frame(height: 5) }
                .overlay {
                    GeometryReader { space in
                        Rectangle()
                            .offset(x: isRevealed && !reduceMotion ? space.size.width : 0)
                            .opacity(isRevealed && reduceMotion ? 0 : 1)
                    }
                }
                .clipped()
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(flexibility: .soft), trigger: isRevealed)
        .accessibilityLabel(isRevealed ? word : "Censored word")
        .accessibilityHint(isRevealed ? "Hides it again" : "Reveals it")
    }
}

import SwiftUI
import FCHMobileCore

struct PitchBids: View {
    let bids: [Int]
    let pass: Bool
    let moon: Bool
    let width: CGFloat
    let height: CGFloat
    let submit: (JSONValue) -> Void

    var body: some View {
        let w = min(width, 548)
        let gap: CGFloat = w < 420 ? 4 : 7
        let capacity = max(1, Int((w + gap) / (43 + gap)))
        let rows = bids.count > capacity && height >= 141 ? 2 : 1
        let columns = max(1, (bids.count + rows - 1) / rows)
        let span = min(85, (w + gap) / CGFloat(columns) - gap)
        let lines = (bids.isEmpty ? 0 : rows) + (pass || moon ? 1 : 0)
        let minSize: CGFloat = lines <= 2 ? 44 : 42
        let size = min(60, max(minSize, (height + gap) / CGFloat(max(1, lines)) - gap))
        VStack(spacing: gap) {
            ForEach(0..<rows, id: \.self) { row in
                let start = min(row * columns, bids.count)
                let end = min(start + columns, bids.count)
                HStack(spacing: gap) {
                    ForEach(bids[start..<end], id: \.self) { bid in
                        Button {
                            submit(["action": "bid", "amount": .from(bid)])
                        } label: {
                            Text("\(bid)")
                                .font(.system(size: min(26, span * 0.49, size * 0.47), weight: .bold).monospacedDigit())
                                .foregroundStyle(ScorePadPalette.inkHeader)
                                .frame(width: span, height: size)
                                .background(ScorePadPalette.paperTop, in: RoundedRectangle(cornerRadius: 6))
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Bid \(bid)")
                    }
                }
            }
            if pass || moon {
                HStack(spacing: gap) {
                    if pass { option("Pass", size: size, action: "pass") }
                    if moon { option("Shoot the Moon", size: size, action: "moon") }
                }
                .frame(width: min(w, max(286, (span + gap) * CGFloat(columns) - gap)))
            }
        }
        .buttonStyle(TableControlButtonStyle(cornerRadius: 6))
    }

    private func option(_ title: String, size: CGFloat, action: String) -> some View {
        Button {
            submit(["action": .string(action)])
        } label: {
            HStack(spacing: 6) {
                if action == "moon" { Image(systemName: "moon.stars").accessibilityHidden(true) }
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.system(size: max(13, min(18, width * 0.042)), weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: size)
            .background(.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(0.45)))
            .contentShape(Rectangle())
        }
    }
}

struct PitchKittyPassNote: View {
    let pass: PitchKittyPass
    let viewer: String
    let name: (String) -> String
    let width: CGFloat

    var body: some View {
        let sender = name(pass.from)
        let receiving = pass.to == viewer
        let target = receiving ? "you" : name(pass.to)
        let back = receiving && pass.returned
        let text = back ? "\(sender) passed back" : "\(sender) passed to \(target)"
        ViewThatFits(in: .horizontal) {
            if back && pass.kept > 0 {
                HStack(spacing: 5) {
                    Text("\(sender) kept")
                    HStack(spacing: -4) {
                        ForEach(0..<pass.kept, id: \.self) { _ in CardBackView(width: 15) }
                    }
                    Text("and passed back")
                }
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(sender) kept \(pass.kept) and passed back")
            }
            Text(text).lineLimit(1).minimumScaleFactor(0.72)
        }
        .font(.system(size: width < 340 ? 15 : 18, weight: .medium))
        .foregroundStyle(.white)
        .frame(width: width, height: 26)
        .allowsHitTesting(false)
    }
}

struct PitchKitty: View {
    let state: PitchSeatState
    let width: CGFloat
    let height: CGFloat
    let name: (String) -> String
    let submit: (JSONValue) -> Void

    private var targets: [PitchKittyPassTarget] {
        if !state.legal.kittyPassTargets.isEmpty { return state.legal.kittyPassTargets }
        if let seat = state.legal.kittyPassTo {
            return [PitchKittyPassTarget(seat: seat, handCount: state.legal.kittyPartnerHandCount)]
        }
        return []
    }

    var body: some View {
        let passes = state.legal.canKittyPass ? targets : []
        let options = passes.count + (state.legal.canKittyDraw ? 1 : 0)
        let stack = options > 1 && width < CGFloat(options) * 115 && height >= CGFloat(options) * 51 - 5
        let row = stack ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 5))
        row {
            ForEach(passes) { target in
                action("Pass to " + name(target.seat), main: false) {
                    submit(["action": "kitty_pass", "to": .string(target.seat)])
                }
            }
            if state.legal.canKittyDraw {
                action("Look at next", main: true) { submit(["action": "kitty_draw"]) }
            }
        }
        .frame(width: min(516, width))
        .buttonStyle(TableControlButtonStyle(cornerRadius: 6))
    }

    private func action(_ title: String, main: Bool, onTap: @escaping () -> Void) -> some View {
        Button(action: onTap) {
            Text(title)
                .font(.system(size: width < 420 ? 16 : 18, weight: .semibold))
                .foregroundStyle(main ? ScorePadPalette.inkHeader : .white)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(main ? ScorePadPalette.paperTop : Color.white.opacity(0.06),
                            in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white.opacity(main ? 0 : 0.45)))
                .contentShape(Rectangle())
        }
    }
}

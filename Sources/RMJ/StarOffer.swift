import AppKit
import RMJCore
import SwiftUI

/// "Star RMJ on GitHub", glowing in the panel footer until it is done. One click stars the repository
/// through the owner's own `gh`; the result is remembered, so the offer never comes back.
struct StarOffer: View {
    let starring: Bool
    let star: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.panelVisible) private var panelVisible
    @Environment(\.stillImage) private var stillImage
    @State private var overStar = false

    private let gold = Color(red: 1.0, green: 0.78, blue: 0.28)

    var body: some View {
        Button(action: star) {
            HStack(spacing: 5) {
                if starring {
                    ProgressView().controlSize(.mini).scaleEffect(0.8).frame(width: 11, height: 11)
                } else {
                    Image(systemName: "star.fill").font(.system(size: 10.5, weight: .semibold))
                }
                Text(starring ? "Starring..." : "Star on GitHub").font(.system(size: 11, weight: .semibold)).lineLimit(1).fixedSize()
            }
            .foregroundStyle(gold)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(gold.opacity(overStar ? 0.26 : 0.14)))
            .background(StarGlow(color: NSColor(gold), breathing: !reduceMotion && panelVisible && !stillImage))
            .overlay(Capsule().strokeBorder(gold.opacity(overStar ? 0.95 : 0.3), lineWidth: 0.75))
            .shadow(color: gold.opacity(overStar ? 0.7 : 0.15), radius: overStar ? 9 : 3)
        }
        .buttonStyle(PressStyle(scale: 0.95, hit: AnyShape(Capsule()), lift: 0.1))
        .disabled(starring)
        .onHover { hovering in withAnimation(Motion.snappy) { overStar = hovering } }
        .help("Star danieltamas/runmyjob on GitHub with your gh account")
    }
}

/// The offer's glow is a Core Animation loop, run by the window server: a SwiftUI repeating animation re-lays-out
/// the whole panel every frame, hidden or not. It stops while the panel is hidden.
private struct StarGlow: NSViewRepresentable {
    let color: NSColor
    let breathing: Bool

    func makeNSView(context: Context) -> StarGlowView { StarGlowView() }
    func updateNSView(_ view: StarGlowView, context: Context) { view.show(color: color, breathing: breathing) }
}

final class StarGlowView: NSView {
    private let glow = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        clipsToBounds = false
        layer?.masksToBounds = false
        glow.shadowOffset = .zero
        glow.shadowRadius = 9
        glow.shadowOpacity = 0.5
        glow.borderWidth = 0.75
        glow.opacity = 0
        layer?.addSublayer(glow)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.frame = bounds
        glow.cornerRadius = bounds.height / 2
        glow.shadowPath = CGPath(roundedRect: bounds, cornerWidth: bounds.height / 2, cornerHeight: bounds.height / 2, transform: nil)
        CATransaction.commit()
    }

    func show(color: NSColor, breathing: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.shadowColor = color.cgColor
        glow.borderColor = color.withAlphaComponent(0.65).cgColor
        CATransaction.commit()
        guard breathing != (glow.animation(forKey: "breath") != nil) else { return }
        if breathing { glow.add(Self.breath, forKey: "breath") } else { glow.removeAnimation(forKey: "breath") }
    }

    private static var breath: CAAnimation {
        let breath = CABasicAnimation(keyPath: "opacity")
        breath.fromValue = 0
        breath.toValue = 1
        breath.duration = 1.8
        breath.autoreverses = true
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breath.repeatCount = .infinity
        return breath
    }
}

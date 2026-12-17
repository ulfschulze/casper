import SwiftUI

struct CRTCasperBadgeView: View {
    enum Mood: Equatable, Sendable {
        case active
        case idle
        case done
        case needsInput
        case error

        var tint: CasperPhosphorTint {
            switch self {
            case .active, .idle: .cyan
            case .done: .emerald
            case .needsInput: .amber
            case .error: .coral
            }
        }
    }

    enum Size: Equatable, Sendable {
        case compact
        case toast
        case palette

        var dimensions: CGSize {
            switch self {
            case .compact: CGSize(width: 21, height: 18)
            case .toast: CGSize(width: 26, height: 22)
            case .palette: CGSize(width: 40, height: 36)
            }
        }

        var outerCorner: CGFloat {
            switch self {
            case .compact: 5.0
            case .toast: 7.0
            case .palette: 9.5
            }
        }

        var screenCorner: CGFloat {
            switch self {
            case .compact: 3.2
            case .toast: 4.5
            case .palette: 5.5
            }
        }

        func screenRect(in bounds: CGRect) -> CGRect {
            switch self {
            case .compact:
                bounds.insetBy(dx: 1.5, dy: 1.5)
            case .toast:
                bounds.insetBy(dx: 2.0, dy: 2.0)
            case .palette:
                // Thicker bottom chin holds the bezel status LED cleanly inside the chassis.
                CGRect(
                    x: bounds.minX + 3.0,
                    y: bounds.minY + 2.6,
                    width: bounds.width - 6.0,
                    height: bounds.height - 8.2
                )
            }
        }

        var showsScanlines: Bool {
            self == .palette
        }

        var showsPowerLED: Bool {
            self == .palette
        }

        var ghostLineWidth: CGFloat {
            switch self {
            case .compact: 0.90
            case .toast: 1.15
            case .palette: 1.50
            }
        }

        var ghostGlowRadius: CGFloat {
            switch self {
            case .compact: 0.65
            case .toast: 1.2
            case .palette: 2.2
            }
        }

        var ghostGlowOpacity: Double {
            self == .compact ? 0.45 : 0.70
        }
    }

    let mood: Mood
    var size: Size = .compact
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { ctx, canvasSize in
            let bounds = CGRect(origin: .zero, size: canvasSize)
            let screen = size.screenRect(in: bounds)
            drawChassisAndScreen(in: &ctx, bounds: bounds, screen: screen)
            drawScanlinesAndSheen(in: &ctx, screen: screen)
            drawGhost(in: &ctx, screen: screen)
            if size.showsPowerLED {
                drawPowerLED(in: &ctx, bounds: bounds)
            }
        }
        .frame(width: size.dimensions.width, height: size.dimensions.height)
        .shadow(
            color: phosphorColor.opacity(mood == .idle ? 0.0 : (colorScheme == .dark ? 0.24 : 0.12)),
            radius: size == .palette ? 8 : 3,
            x: 0,
            y: 0
        )
        .shadow(
            color: .black.opacity(colorScheme == .dark ? 0.34 : 0.15),
            radius: size == .palette ? 4 : 1.5,
            x: 0,
            y: size == .palette ? 2 : 1
        )
        .accessibilityHidden(true)
    }

    private var phosphorColor: Color {
        mood == .idle
            ? Color(red: 0.46, green: 0.66, blue: 0.70).opacity(0.72)
            : mood.tint.crtPhosphor
    }

    private var glowCenterColor: Color {
        mood == .idle
            ? Color(red: 0.07, green: 0.14, blue: 0.17)
            : mood.tint.crtGlow
    }

    private func drawChassisAndScreen(in ctx: inout GraphicsContext, bounds: CGRect, screen: CGRect) {
        let outer = Path(roundedRect: bounds.insetBy(dx: 0.4, dy: 0.4), cornerRadius: size.outerCorner)
        let chassis = Gradient(colors: [
            Color(red: 0.24, green: 0.30, blue: 0.33),
            Color(red: 0.10, green: 0.13, blue: 0.16),
        ])
        ctx.fill(outer, with: .linearGradient(chassis, startPoint: .zero, endPoint: CGPoint(x: 0, y: bounds.maxY)))

        let rim = Gradient(colors: [
            .white.opacity(0.46),
            .white.opacity(0.10),
            phosphorColor.opacity(mood == .idle ? 0.18 : 0.34),
        ])
        ctx.stroke(
            outer,
            with: .linearGradient(rim, startPoint: .zero, endPoint: CGPoint(x: 0, y: bounds.maxY)),
            lineWidth: size == .palette ? 1.0 : 0.8
        )

        let screenPath = Path(roundedRect: screen, cornerRadius: size.screenCorner)
        let screenGradient = Gradient(colors: [
            glowCenterColor,
            Color(red: 0.04, green: 0.09, blue: 0.11),
        ])
        ctx.fill(
            screenPath,
            with: .radialGradient(
                screenGradient,
                center: CGPoint(x: screen.midX, y: screen.midY),
                startRadius: 1,
                endRadius: screen.width * 0.72
            )
        )
        ctx.stroke(screenPath, with: .color(.black.opacity(0.55)), lineWidth: 0.7)
    }

    private func drawScanlinesAndSheen(in ctx: inout GraphicsContext, screen: CGRect) {
        ctx.drawLayer { layer in
            layer.clip(to: Path(roundedRect: screen, cornerRadius: size.screenCorner))
            if size.showsScanlines {
                var y = screen.minY + 1.6
                while y < screen.maxY {
                    let line = CGRect(x: screen.minX, y: y, width: screen.width, height: 0.6)
                    layer.fill(Path(line), with: .color(.black.opacity(0.16)))
                    y += 2.2
                }
            }
            let sheen = Path(
                roundedRect: CGRect(
                    x: screen.minX + 1.2,
                    y: screen.minY + 0.7,
                    width: max(0, screen.width - 2.4),
                    height: screen.height * 0.32
                ),
                cornerRadius: size == .palette ? 4.0 : 2.0
            )
            let sheenGrad = Gradient(colors: [.white.opacity(0.13), .white.opacity(0.0)])
            layer.fill(
                sheen,
                with: .linearGradient(
                    sheenGrad,
                    startPoint: CGPoint(x: 0, y: screen.minY),
                    endPoint: CGPoint(x: 0, y: screen.minY + screen.height * 0.34)
                )
            )
        }
    }

    private func drawGhost(in ctx: inout GraphicsContext, screen: CGRect) {
        let color = phosphorColor
        ctx.drawLayer { layer in
            if mood != .idle {
                layer.addFilter(.shadow(color: color.opacity(size.ghostGlowOpacity), radius: size.ghostGlowRadius))
            }
            let body = ghostSilhouette(in: screen)
            layer.fill(body, with: .color(color.opacity(mood == .idle ? 0.10 : 0.15)))
            layer.stroke(
                body,
                with: .color(color),
                style: StrokeStyle(lineWidth: size.ghostLineWidth, lineCap: .round, lineJoin: .round)
            )
            drawGhostFace(in: &layer, screen: screen, color: color)
            if mood == .done && size == .palette {
                drawSparkle(in: &layer, screen: screen, color: color)
            }
        }
    }

    private func ghostSilhouette(in s: CGRect) -> Path {
        let x0 = s.minX
        let y0 = s.minY
        let w = s.width
        let h = s.height

        var p = Path()
        // Smooth dome head transitioning into rounded waving arms and tapered right-curling tail.
        p.move(to: CGPoint(x: x0 + w * 0.30, y: y0 + h * 0.46))
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.70, y: y0 + h * 0.46),
            control1: CGPoint(x: x0 + w * 0.28, y: y0 + h * 0.08),
            control2: CGPoint(x: x0 + w * 0.72, y: y0 + h * 0.08)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.82, y: y0 + h * 0.44),
            control1: CGPoint(x: x0 + w * 0.73, y: y0 + h * 0.44),
            control2: CGPoint(x: x0 + w * 0.79, y: y0 + h * 0.39)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.69, y: y0 + h * 0.62),
            control1: CGPoint(x: x0 + w * 0.85, y: y0 + h * 0.52),
            control2: CGPoint(x: x0 + w * 0.75, y: y0 + h * 0.59)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.76, y: y0 + h * 0.84),
            control1: CGPoint(x: x0 + w * 0.65, y: y0 + h * 0.74),
            control2: CGPoint(x: x0 + w * 0.69, y: y0 + h * 0.82)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.31, y: y0 + h * 0.62),
            control1: CGPoint(x: x0 + w * 0.54, y: y0 + h * 0.88),
            control2: CGPoint(x: x0 + w * 0.31, y: y0 + h * 0.79)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.18, y: y0 + h * 0.44),
            control1: CGPoint(x: x0 + w * 0.25, y: y0 + h * 0.59),
            control2: CGPoint(x: x0 + w * 0.15, y: y0 + h * 0.52)
        )
        p.addCurve(
            to: CGPoint(x: x0 + w * 0.30, y: y0 + h * 0.46),
            control1: CGPoint(x: x0 + w * 0.21, y: y0 + h * 0.39),
            control2: CGPoint(x: x0 + w * 0.27, y: y0 + h * 0.44)
        )
        p.closeSubpath()
        return p
    }

    private func drawGhostFace(in ctx: inout GraphicsContext, screen s: CGRect, color: Color) {
        let w = s.width
        let h = s.height
        let eyeW = max(1.4, w * 0.088)
        let eyeH = size == .compact ? eyeW : max(2.2, h * 0.16)
        let eyeY = s.minY + h * 0.34

        let leftEye = CGRect(x: s.minX + w * 0.39 - eyeW / 2, y: eyeY, width: eyeW, height: eyeH)
        let rightEye = CGRect(x: s.minX + w * 0.61 - eyeW / 2, y: eyeY, width: eyeW, height: eyeH)
        ctx.fill(Path(roundedRect: leftEye, cornerRadius: eyeW * 0.48), with: .color(color))
        ctx.fill(Path(roundedRect: rightEye, cornerRadius: eyeW * 0.48), with: .color(color))

        let mouthY = s.minY + h * 0.58
        let stroke = StrokeStyle(lineWidth: size == .palette ? 1.4 : 0.9, lineCap: .round)

        switch mood {
        case .active, .done:
            if size == .compact {
                var smile = Path()
                smile.move(to: CGPoint(x: s.minX + w * 0.42, y: mouthY))
                smile.addQuadCurve(
                    to: CGPoint(x: s.minX + w * 0.58, y: mouthY),
                    control: CGPoint(x: s.minX + w * 0.50, y: mouthY + h * 0.11)
                )
                ctx.stroke(smile, with: .color(color), style: stroke)
            } else {
                // Filled D-shaped happy smile matching CasperIcon.png.
                var smile = Path()
                smile.move(to: CGPoint(x: s.minX + w * 0.41, y: mouthY))
                smile.addLine(to: CGPoint(x: s.minX + w * 0.59, y: mouthY))
                smile.addQuadCurve(
                    to: CGPoint(x: s.minX + w * 0.41, y: mouthY),
                    control: CGPoint(x: s.minX + w * 0.50, y: mouthY + h * 0.16)
                )
                smile.closeSubpath()
                ctx.fill(smile, with: .color(color))
            }

        case .idle:
            var calm = Path()
            calm.move(to: CGPoint(x: s.minX + w * 0.43, y: mouthY + h * 0.02))
            calm.addLine(to: CGPoint(x: s.minX + w * 0.57, y: mouthY + h * 0.02))
            ctx.stroke(calm, with: .color(color), style: stroke)

        case .needsInput:
            let r = max(1.0, w * 0.048)
            ctx.stroke(
                Path(ellipseIn: CGRect(x: s.midX - r, y: mouthY - r * 0.25, width: r * 2, height: r * 2)),
                with: .color(color),
                style: stroke
            )

        case .error:
            var frown = Path()
            frown.move(to: CGPoint(x: s.minX + w * 0.41, y: mouthY + h * 0.08))
            frown.addQuadCurve(
                to: CGPoint(x: s.minX + w * 0.59, y: mouthY + h * 0.08),
                control: CGPoint(x: s.minX + w * 0.50, y: mouthY - h * 0.03)
            )
            ctx.stroke(frown, with: .color(color), style: stroke)
        }
    }

    private func drawSparkle(in ctx: inout GraphicsContext, screen s: CGRect, color: Color) {
        let cx = s.minX + s.width * 0.81
        let cy = s.minY + s.height * 0.22
        let outer: CGFloat = 2.6
        let inner: CGFloat = 0.75
        var star = Path()
        star.move(to: CGPoint(x: cx, y: cy - outer))
        star.addQuadCurve(to: CGPoint(x: cx + outer, y: cy), control: CGPoint(x: cx + inner, y: cy - inner))
        star.addQuadCurve(to: CGPoint(x: cx, y: cy + outer), control: CGPoint(x: cx + inner, y: cy + inner))
        star.addQuadCurve(to: CGPoint(x: cx - outer, y: cy), control: CGPoint(x: cx - inner, y: cy + inner))
        star.addQuadCurve(to: CGPoint(x: cx, y: cy - outer), control: CGPoint(x: cx - inner, y: cy - inner))
        star.closeSubpath()
        ctx.fill(star, with: .color(color))
    }

    private func drawPowerLED(in ctx: inout GraphicsContext, bounds: CGRect) {
        let ledColor: Color = switch mood {
        case .error: CasperTokens.coral(colorScheme)
        case .idle: Color(red: 0.30, green: 0.45, blue: 0.42).opacity(0.55)
        default: Color(red: 0.40, green: 1.0, blue: 0.55)
        }
        let r: CGFloat = 1.15
        let center = CGPoint(x: bounds.maxX - 7.5, y: bounds.maxY - 2.8)
        ctx.drawLayer { layer in
            if mood != .idle {
                layer.addFilter(.shadow(color: ledColor.opacity(0.85), radius: 1.8))
            }
            layer.fill(
                Path(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)),
                with: .color(ledColor)
            )
        }
    }
}

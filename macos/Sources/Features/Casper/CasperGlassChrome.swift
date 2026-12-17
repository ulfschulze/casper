import SwiftUI

struct CasperGlassSurface: ViewModifier {
    let isCapsule: Bool
    var cornerRadius: CGFloat = 20
    var tint: CasperPhosphorTint = .cyan
    var glowAnchor: UnitPoint?
    var shadowRadius: CGFloat = 18
    var shadowY: CGFloat = 9
    var reduceTransparencyOverride: Bool?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    private var effectiveReduceTransparency: Bool {
        reduceTransparencyOverride ?? systemReduceTransparency
    }

    func body(content: Content) -> some View {
        let shape = isCapsule
            ? AnyShape(Capsule())
            : AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        let anchor = glowAnchor ?? UnitPoint(x: 0.08, y: isCapsule ? 0.50 : 0.16)

        // Single structural branch keeps hosted text fields' identity and caret stable.
        applyGlass(
            content
                .background(
                    CasperOpticalBackdrop(
                        shape: shape,
                        tint: tint,
                        anchor: anchor,
                        colorScheme: colorScheme,
                        reduceTransparency: effectiveReduceTransparency
                    )
                    .allowsHitTesting(false)
                ),
            shape: shape
        )
        .overlay(
            CasperOpticalRim(shape: shape, tint: tint, colorScheme: colorScheme)
                .allowsHitTesting(false)
        )
        .shadow(
            color: .black.opacity(shadowOpacity),
            radius: shadowRadius,
            x: 0,
            y: shadowY
        )
    }

    private var shadowOpacity: Double {
        if colorScheme == .dark {
            return effectiveReduceTransparency ? 0.44 : 0.34
        }
        return effectiveReduceTransparency ? 0.16 : 0.12
    }

    @ViewBuilder
    private func applyGlass<V: View>(_ view: V, shape: AnyShape) -> some View {
        if effectiveReduceTransparency {
            // Solid shape fill avoids AppKit material rectangular layer bleed outside curved capsules;
            // contentShape preserves hit-testing because the optical backdrop disables it.
            view.contentShape(shape)
        } else if #available(macOS 26.0, *) {
            view.glassEffect(.regular, in: shape)
        } else {
            view.background(.regularMaterial, in: shape)
        }
    }
}

private struct CasperOpticalBackdrop: View {
    let shape: AnyShape
    let tint: CasperPhosphorTint
    let anchor: UnitPoint
    let colorScheme: ColorScheme
    let reduceTransparency: Bool

    var body: some View {
        let glow = tint.color(for: colorScheme)
        let isDark = colorScheme == .dark

        ZStack {
            shape.fill(
                reduceTransparency
                    ? CasperTokens.opaqueSurfaceFill(colorScheme)
                    : CasperTokens.surfaceFill(colorScheme)
            )

            shape.fill(
                RadialGradient(
                    stops: [
                        .init(color: glow.opacity(isDark ? 0.20 : 0.09), location: 0.0),
                        .init(color: glow.opacity(isDark ? 0.07 : 0.03), location: 0.44),
                        .init(color: .clear, location: 1.0),
                    ],
                    center: anchor,
                    startRadius: 6,
                    endRadius: 185
                )
            )

            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(isDark ? 0.055 : 0.42), location: 0.0),
                        .init(color: .white.opacity(isDark ? 0.015 : 0.10), location: 0.30),
                        .init(color: .clear, location: 0.52),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )

            shape.fill(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.62),
                        .init(color: glow.opacity(isDark ? 0.05 : 0.025), location: 0.84),
                        .init(color: glow.opacity(isDark ? 0.15 : 0.075), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
        .clipShape(shape)
    }
}

private struct CasperOpticalRim: View {
    let shape: AnyShape
    let tint: CasperPhosphorTint
    let colorScheme: ColorScheme

    var body: some View {
        let glow = tint.color(for: colorScheme)
        let isDark = colorScheme == .dark

        ZStack {
            shape
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(isDark ? 0.28 : 0.62), location: 0.0),
                            .init(color: .clear, location: 0.38),
                            .init(color: .clear, location: 0.66),
                            .init(color: glow.opacity(isDark ? 0.28 : 0.18), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 2.4
                )
                .blur(radius: 1.6)
                .clipShape(shape)

            shape
                .stroke(Color.black.opacity(isDark ? 0.46 : 0.13), lineWidth: 1.2)

            shape
                .stroke(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(isDark ? 0.36 : 0.86), location: 0.0),
                            .init(color: .white.opacity(isDark ? 0.09 : 0.24), location: 0.46),
                            .init(color: glow.opacity(isDark ? 0.34 : 0.24), location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1.0
                )
        }
    }
}

enum CasperEyebrowTone: Equatable, Sendable {
    case neutral
    case accent(CasperPhosphorTint)
    case warning
    case error
}

struct CasperEyebrow: View {
    let text: String
    var tone: CasperEyebrowTone = .neutral
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.65)
            .foregroundStyle(foregroundColor)
            .lineLimit(1)
    }

    private var foregroundColor: Color {
        switch tone {
        case .neutral:
            Color.primary.opacity(colorScheme == .dark ? 0.56 : 0.58)
        case .accent(let tint):
            tint.color(for: colorScheme)
        case .warning:
            CasperTokens.warningText(colorScheme)
        case .error:
            CasperTokens.errorText(colorScheme)
        }
    }
}

struct CasperHairlineDivider: View {
    var height: CGFloat = 24
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        Color.primary.opacity(0.03),
                        Color.primary.opacity(colorScheme == .dark ? 0.26 : 0.20),
                        Color.primary.opacity(0.03),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1, height: height)
    }
}

struct CasperKeycapChip: View {
    let label: String
    var isEmphasized: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        Text(verbatim: label)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(
                Color.primary.opacity(
                    isDark
                        ? (isEmphasized ? 0.96 : 0.78)
                        : (isEmphasized ? 0.92 : 0.72)
                )
            )
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                shape.fill(
                    LinearGradient(
                        colors: isDark
                            ? [.white.opacity(isEmphasized ? 0.18 : 0.11), .white.opacity(isEmphasized ? 0.08 : 0.04)]
                            : [.black.opacity(isEmphasized ? 0.065 : 0.04), .black.opacity(isEmphasized ? 0.095 : 0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            )
            .overlay(
                shape.stroke(
                    LinearGradient(
                        colors: isDark
                            ? [.white.opacity(isEmphasized ? 0.40 : 0.26), .white.opacity(0.10)]
                            : [.black.opacity(isEmphasized ? 0.20 : 0.14), .black.opacity(isEmphasized ? 0.26 : 0.20)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
    }
}

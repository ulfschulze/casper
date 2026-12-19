import SwiftUI

enum CasperPhosphorTint: CaseIterable, Equatable, Sendable {
    case cyan
    case emerald
    case amber
    case coral

    func color(for scheme: ColorScheme) -> Color {
        switch self {
        case .cyan: CasperTokens.cyan(scheme)
        case .emerald: CasperTokens.emerald(scheme)
        case .amber: CasperTokens.amber(scheme)
        case .coral: CasperTokens.coral(scheme)
        }
    }

    var crtPhosphor: Color {
        switch self {
        case .cyan: Color(red: 0.62, green: 0.94, blue: 0.93)
        case .emerald: Color(red: 0.54, green: 0.92, blue: 0.74)
        case .amber: Color(red: 1.00, green: 0.72, blue: 0.38)
        case .coral: Color(red: 1.00, green: 0.48, blue: 0.38)
        }
    }

    var crtGlow: Color {
        switch self {
        case .cyan: Color(red: 0.10, green: 0.31, blue: 0.35)
        case .emerald: Color(red: 0.08, green: 0.28, blue: 0.20)
        case .amber: Color(red: 0.32, green: 0.18, blue: 0.06)
        case .coral: Color(red: 0.38, green: 0.09, blue: 0.06)
        }
    }
}

enum CasperTokens {
    static let toastHorizontalBleed: CGFloat = 28
    static let toastTopBleed: CGFloat = 22
    static let toastBottomBleed: CGFloat = 30

    static func cyan(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.46, green: 0.88, blue: 0.92)
            : Color(red: 0.14, green: 0.52, blue: 0.58)
    }

    static func emerald(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.42, green: 0.88, blue: 0.68)
            : Color(red: 0.11, green: 0.52, blue: 0.36)
    }

    static func amber(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.98, green: 0.64, blue: 0.26)
            : Color(red: 0.84, green: 0.52, blue: 0.04)
    }

    static func coral(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.98, green: 0.36, blue: 0.28)
            : Color(red: 0.82, green: 0.18, blue: 0.10)
    }

    static func warningText(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.99, green: 0.68, blue: 0.32)
            : Color(red: 0.62, green: 0.34, blue: 0.02)
    }

    static func decisionBadgeText(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 1.00, green: 0.76, blue: 0.42)
            : Color(red: 0.44, green: 0.22, blue: 0.01)
    }

    static func decisionBadgeDot(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 1.00, green: 0.68, blue: 0.28)
            : Color(red: 0.72, green: 0.38, blue: 0.01)
    }

    static func decisionTabBadgeFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.24, green: 0.16, blue: 0.07)
            : Color(red: 0.99, green: 0.94, blue: 0.85)
    }

    static func errorText(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 1.00, green: 0.49, blue: 0.39)
            : Color(red: 0.76, green: 0.14, blue: 0.06)
    }

    static func surfaceFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.05, green: 0.08, blue: 0.10).opacity(0.56)
            : Color.white.opacity(0.28)
    }

    /// Solid fallback surface used when Reduce Transparency is active so AppKit materials never bleed.
    static func opaqueSurfaceFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.075, green: 0.110, blue: 0.132)
            : Color(red: 0.962, green: 0.976, blue: 0.982)
    }

    static let actionRimAccentDark = Color(red: 0.56, green: 0.88, blue: 0.92).opacity(0.24)

    static func headerBaseFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.05, green: 0.08, blue: 0.10).opacity(0.36)
            : Color.white.opacity(0.24)
    }

    static func divider(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.10)
            : Color.black.opacity(0.09)
    }

    static func tint(for kind: CasperAttentionKind) -> CasperPhosphorTint {
        switch kind {
        case .needsInput: .amber
        case .done: .emerald
        case .error: .coral
        }
    }

    static func accent(for kind: CasperAttentionKind, scheme: ColorScheme) -> Color {
        tint(for: kind).color(for: scheme)
    }

    static func pillText(for kind: CasperAttentionKind, scheme: ColorScheme) -> Color {
        switch kind {
        case .needsInput: warningText(scheme)
        case .done: emerald(scheme)
        case .error: errorText(scheme)
        }
    }

    static func candidateRowFill(
        isSelected: Bool,
        isHovered: Bool,
        isEmphasized: Bool = false,
        scheme: ColorScheme
    ) -> LinearGradient {
        let accent = cyan(scheme)
        if isSelected {
            let colors: [Color] = scheme == .dark
                ? [accent.opacity(0.16), accent.opacity(0.07)]
                : [accent.opacity(0.13), accent.opacity(0.06)]
            return LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
        }
        if isHovered {
            let color = scheme == .dark ? Color.white.opacity(0.065) : Color.black.opacity(0.045)
            return LinearGradient(colors: [color, color], startPoint: .top, endPoint: .bottom)
        }
        if isEmphasized {
            let color = accent.opacity(scheme == .dark ? 0.07 : 0.055)
            return LinearGradient(colors: [color, color], startPoint: .top, endPoint: .bottom)
        }
        return LinearGradient(colors: [.clear, .clear], startPoint: .top, endPoint: .bottom)
    }

    static func candidateRowStroke(isSelected: Bool, isEmphasized: Bool, scheme: ColorScheme) -> Color {
        let accent = cyan(scheme)
        if isSelected {
            return scheme == .dark
                ? accent.opacity(0.36)
                : accent.opacity(0.34)
        }
        if isEmphasized {
            return accent.opacity(scheme == .dark ? 0.28 : 0.26)
        }
        return .clear
    }
}

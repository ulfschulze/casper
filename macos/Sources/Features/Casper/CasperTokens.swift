import SwiftUI

enum CasperTokens {
    static func cyan(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.46, green: 0.88, blue: 0.92)
            : Color(red: 0.16, green: 0.56, blue: 0.62)
    }

    static func emerald(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.42, green: 0.88, blue: 0.68)
            : Color(red: 0.12, green: 0.54, blue: 0.38)
    }

    static func amber(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.98, green: 0.64, blue: 0.26)
            : Color(red: 0.78, green: 0.38, blue: 0.05)
    }

    static func coral(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.98, green: 0.36, blue: 0.28)
            : Color(red: 0.82, green: 0.18, blue: 0.10)
    }

    static func headerBaseFill(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(white: 0.0, opacity: 0.20)
            : Color(white: 0.0, opacity: 0.045)
    }

    static func divider(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.08)
            : Color.black.opacity(0.08)
    }

    static func accent(for kind: CasperAttentionKind, scheme: ColorScheme) -> Color {
        switch kind {
        case .needsInput: amber(scheme)
        case .done: emerald(scheme)
        case .error: coral(scheme)
        }
    }
}

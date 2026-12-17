import SwiftUI

/// The progress bar to show a surface progress report. We implement this from scratch because the
/// standard ProgressView is broken on macOS 26 and this is simple anyways and gives us a ton of
/// control.
struct SurfaceProgressBar: View {
    @Environment(\.colorScheme) private var colorScheme
    let report: Ghostty.Action.ProgressReport

    private var color: Color {
        switch report.state {
        case .error: return CasperTokens.coral(colorScheme)
        case .pause: return CasperTokens.amber(colorScheme)
        default: return CasperTokens.cyan(colorScheme)
        }
    }

    private var progress: UInt8? {
        // If we have an explicit progress use that.
        if let v = report.progress { return v }

        // Otherwise, if we're in the pause state, we act as if we're at 100%.
        if report.state == .pause { return 100 }

        return nil
    }

    private var accessibilityLabel: String {
        switch report.state {
        case .error: return "Terminal progress - Error"
        case .pause: return "Terminal progress - Paused"
        case .indeterminate: return "Terminal progress - In progress"
        default: return "Terminal progress"
        }
    }

    private var accessibilityValue: String {
        if let progress {
            return "\(progress) percent complete"
        } else {
            switch report.state {
            case .error: return "Operation failed"
            case .pause: return "Operation paused at completion"
            case .indeterminate: return "Operation in progress"
            default: return "Indeterminate progress"
            }
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(color.opacity(colorScheme == .dark ? 0.14 : 0.12))

                if let progress {
                    // Determinate progress bar with specific percentage
                    Rectangle()
                        .fill(color)
                        .frame(
                            width: geometry.size.width * CGFloat(progress) / 100,
                            height: geometry.size.height
                        )
                        .shadow(color: color.opacity(colorScheme == .dark ? 0.55 : 0.20), radius: 3, x: 0, y: 0)
                        .animation(.easeInOut(duration: 0.2), value: progress)
                } else {
                    // Indeterminate states without specific progress - all use bouncing animation
                    BouncingProgressBar(color: color)
                }
            }
        }
        .frame(height: 2.5)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
    }
}

/// Bouncing progress bar for indeterminate states
private struct BouncingProgressBar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let color: Color
    @State private var position: CGFloat = 0

    private let barWidthRatio: CGFloat = 0.25

    var body: some View {
        GeometryReader { geometry in
            if reduceMotion {
                ZStack(alignment: .center) {
                    Rectangle()
                        .fill(color.opacity(0.28))
                    Rectangle()
                        .fill(color)
                        .frame(
                            width: geometry.size.width * 0.35,
                            height: geometry.size.height
                        )
                }
            } else {
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(color.opacity(0.26))

                    Rectangle()
                        .fill(color)
                        .frame(
                            width: geometry.size.width * barWidthRatio,
                            height: geometry.size.height
                        )
                        .offset(x: position * (geometry.size.width * (1 - barWidthRatio)))
                }
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(
                .easeInOut(duration: 1.2)
                .repeatForever(autoreverses: true)
            ) {
                position = 1
            }
        }
        .onDisappear {
            position = 0
        }
    }
}

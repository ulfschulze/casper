import SwiftUI

struct CasperPaneHeaderView<DragHandle: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    let state: CasperPaneHeaderState
    let showDragHandle: Bool
    let onFocus: () -> Void
    let dragHandle: DragHandle

    init(
        state: CasperPaneHeaderState,
        showDragHandle: Bool = true,
        onFocus: @escaping () -> Void = {},
        @ViewBuilder dragHandle: () -> DragHandle
    ) {
        self.state = state
        self.showDragHandle = showDragHandle
        self.onFocus = onFocus
        self.dragHandle = dragHandle()
    }

    private let headerHeight: CGFloat = 26

    private var activeAttention: CasperAttentionKind? {
        state.isFocused ? nil : state.attention
    }

    private var badgeMood: CRTCasperBadgeView.Mood {
        if let attention = activeAttention {
            switch attention {
            case .needsInput: return .needsInput
            case .done: return .done
            case .error: return .error
            }
        }
        return state.isFocused ? .active : .idle
    }

    private var activeGlowTint: CasperPhosphorTint? {
        if let attention = activeAttention {
            return CasperTokens.tint(for: attention)
        }
        return state.isFocused ? .cyan : nil
    }

    var body: some View {
        HStack(spacing: 3) {
            if showDragHandle {
                dragHandle
                    .frame(width: 14, height: headerHeight)
            }

            HStack(spacing: 6) {
                CRTCasperBadgeView(mood: badgeMood, size: .compact)

                titleContent
                    .frame(minWidth: 72, maxWidth: .infinity, alignment: .leading)

                if let attention = activeAttention {
                    ViewThatFits(in: .horizontal) {
                        CasperAttentionPill(kind: attention)
                            .fixedSize()
                        CasperAttentionPill(kind: attention, compact: true)
                            .fixedSize()
                    }
                    .layoutPriority(1)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture(perform: onFocus)
        }
        .padding(.leading, showDragHandle ? 4 : 8)
        .padding(.trailing, 7)
        .frame(height: headerHeight)
        .background(headerBackground)
        .clipped()
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.white.opacity(colorScheme == .dark ? 0.08 : 0.45))
                .frame(height: 0.75)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CasperTokens.divider(colorScheme))
                .frame(height: 1)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var titleContent: some View {
        if let subtitle = state.subtitle {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    titleText
                        .fixedSize(horizontal: true, vertical: false)
                    Text(verbatim: subtitle)
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(Color.primary.opacity(colorScheme == .dark ? 0.42 : 0.48))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                titleText
            }
        } else {
            titleText
        }
    }

    private var titleText: some View {
        Text(verbatim: state.title)
            .font(.system(size: 11.5, weight: state.isFocused ? .semibold : .medium))
            .foregroundStyle(state.isFocused ? Color.primary.opacity(0.94) : Color.secondary)
            .lineLimit(1)
            .truncationMode(.middle)
    }

    private var headerBackground: some View {
        let isDark = colorScheme == .dark
        return ZStack {
            CasperTokens.headerBaseFill(colorScheme)

            if let tint = activeGlowTint {
                let glow = tint.color(for: colorScheme)
                RadialGradient(
                    stops: [
                        .init(color: glow.opacity(isDark ? 0.16 : 0.09), location: 0.0),
                        .init(color: glow.opacity(isDark ? 0.05 : 0.02), location: 0.50),
                        .init(color: .clear, location: 1.0),
                    ],
                    center: UnitPoint(x: 0.09, y: 0.50),
                    startRadius: 2,
                    endRadius: 140
                )
            }
        }
        .allowsHitTesting(false)
    }
}

struct CasperAttentionPill: View {
    @Environment(\.colorScheme) private var colorScheme

    let kind: CasperAttentionKind
    var compact: Bool = false

    private var accent: Color {
        CasperTokens.accent(for: kind, scheme: colorScheme)
    }

    private var labelColor: Color {
        CasperTokens.pillText(for: kind, scheme: colorScheme)
    }

    var body: some View {
        let isDark = colorScheme == .dark
        HStack(spacing: 3.5) {
            Image(systemName: kind.symbolName)
                .font(.system(size: kind == .needsInput ? 6.5 : 8.5, weight: .semibold))
                .foregroundStyle(labelColor)
            if !compact {
                Text(verbatim: kind.label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(labelColor)
            }
        }
        .padding(.horizontal, compact ? 5 : 6.5)
        .padding(.vertical, 2.5)
        .background(
            Capsule().fill(
                LinearGradient(
                    colors: isDark
                        ? [accent.opacity(0.20), accent.opacity(0.09)]
                        : [accent.opacity(0.16), accent.opacity(0.08)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        )
        .overlay(
            Capsule().stroke(Color.black.opacity(isDark ? 0.30 : 0.08), lineWidth: 1.0)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(kind.label)
        .overlay(
            Capsule().stroke(
                LinearGradient(
                    colors: isDark
                        ? [.white.opacity(0.32), accent.opacity(0.45)]
                        : [.white.opacity(0.82), accent.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.75
            )
        )
    }
}

struct CasperPaneAttentionBorder: View {
    @Environment(\.colorScheme) private var colorScheme

    let attention: CasperAttentionKind?
    let isFocused: Bool

    var body: some View {
        if !isFocused, let attention {
            let accent = CasperTokens.accent(for: attention, scheme: colorScheme)
            ZStack(alignment: .top) {
                Rectangle()
                    .inset(by: 0.5)
                    .strokeBorder(accent.opacity(colorScheme == .dark ? 0.28 : 0.24), lineWidth: 1)
                Rectangle()
                    .fill(accent.opacity(colorScheme == .dark ? 0.90 : 0.84))
                    .frame(height: 2.0)
            }
            .allowsHitTesting(false)
        }
    }
}

struct CasperHeaderDragHandle: View {
    @Environment(\.colorScheme) private var colorScheme
    let surfaceView: Ghostty.SurfaceView

    @State private var isHovering = false
    @State private var isDragging = false

    var body: some View {
        ZStack {
            Ghostty.SurfaceDragSource(
                surfaceView: surfaceView,
                isDragging: $isDragging,
                isHovering: $isHovering
            )
            .contentShape(Rectangle())

            Image(systemName: "ellipsis")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(
                    Color.primary.opacity(
                        isHovering || isDragging ? 0.85 : (colorScheme == .dark ? 0.42 : 0.36)
                    )
                )
                .allowsHitTesting(false)
        }
    }
}

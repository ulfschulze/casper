import SwiftUI

struct CasperPaneHeaderView<DragHandle: View>: View {
    @Environment(\.colorScheme) private var colorScheme

    let state: CasperPaneHeaderState
    let showDragHandle: Bool
    let onFocus: () -> Void
    let onOpenDecision: (() -> Void)?
    let dragHandle: DragHandle

    init(
        state: CasperPaneHeaderState,
        showDragHandle: Bool = true,
        onFocus: @escaping () -> Void = {},
        onOpenDecision: (() -> Void)? = nil,
        @ViewBuilder dragHandle: () -> DragHandle
    ) {
        self.state = state
        self.showDragHandle = showDragHandle
        self.onFocus = onFocus
        self.onOpenDecision = onOpenDecision
        self.dragHandle = dragHandle()
    }

    private let headerHeight: CGFloat = 26

    private var hasPendingDecision: Bool {
        state.pendingDecisionCount > 0
    }

    private var activeAttention: CasperAttentionKind? {
        state.isFocused ? nil : state.attention
    }

    private var badgeMood: CRTCasperBadgeView.Mood {
        if !state.isFocused && hasPendingDecision {
            return .needsInput
        }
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
        if hasPendingDecision && !state.isFocused {
            return .amber
        }
        if let attention = activeAttention {
            return CasperTokens.tint(for: attention)
        }
        if hasPendingDecision {
            return .amber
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
                    .frame(minWidth: 112, maxWidth: .infinity, alignment: .leading)

                if hasPendingDecision {
                    CasperDecisionActionPill(
                        count: state.pendingDecisionCount,
                        primaryTitle: state.primaryDecisionTitle,
                        isFocused: state.isFocused,
                        onOpen: onOpenDecision ?? {}
                    )
                    .layoutPriority(2)
                } else if let attention = activeAttention {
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

struct CasperDecisionActionPill: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    let count: Int
    let primaryTitle: String?
    let isFocused: Bool
    let onOpen: () -> Void

    private var accent: Color {
        CasperTokens.amber(colorScheme)
    }

    private var dotColor: Color {
        CasperTokens.decisionBadgeDot(colorScheme)
    }

    private var labelColor: Color {
        CasperTokens.decisionBadgeText(colorScheme)
    }

    private var fullLabel: String {
        let noun = count == 1 ? "Decision" : "\(count) Decisions"
        return "\(noun) · Open \(CasperDecisionShortcut.displayLabel)"
    }

    private var mediumLabel: String {
        count == 1 ? "Decision · \(CasperDecisionShortcut.displayLabel)" : "Decisions (\(count))"
    }

    private var helpText: String {
        if let primaryTitle, !primaryTitle.isEmpty {
            return "\(primaryTitle) — Open in Igor Decision Stage (\(CasperDecisionShortcut.displayLabel))"
        }
        return "Open pending decision in Igor Decision Stage (\(CasperDecisionShortcut.displayLabel))"
    }

    var body: some View {
        Button(action: onOpen) {
            ViewThatFits(in: .horizontal) {
                pillBody(text: fullLabel)
                    .fixedSize()
                pillBody(text: mediumLabel)
                    .fixedSize()
                pillBody(text: "\(count)")
                    .fixedSize()
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(helpText)
        .accessibilityLabel(fullLabel)
    }

    private func pillBody(text: String) -> some View {
        let isDark = colorScheme == .dark
        let topFill = isDark
            ? accent.opacity(isHovered ? 0.30 : 0.22)
            : Color(red: 0.99, green: 0.94, blue: 0.85).opacity(isHovered ? 1.0 : 0.96)
        let bottomFill = isDark
            ? accent.opacity(isHovered ? 0.16 : 0.10)
            : Color(red: 0.98, green: 0.91, blue: 0.78).opacity(isHovered ? 1.0 : 0.94)
        return HStack(spacing: 4) {
            Circle()
                .fill(dotColor)
                .frame(width: 6, height: 6)
            Text(verbatim: text)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(labelColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .frame(height: 18)
        .background(
            Capsule(style: .circular).fill(
                LinearGradient(
                    colors: [topFill, bottomFill],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        )
        .overlay(
            Capsule(style: .circular).stroke(
                LinearGradient(
                    colors: isDark
                        ? [.white.opacity(isHovered ? 0.42 : 0.30), accent.opacity(isFocused ? 0.65 : 0.50)]
                        : [dotColor.opacity(0.45), dotColor.opacity(isFocused ? 0.72 : 0.58)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                lineWidth: 0.75
            )
        )
    }
}

/// Passive warm-amber tab-bar badge aggregating pending Igor decisions across all splits in a Casper tab.
struct CasperTabDecisionBadgeView: View {
    @Environment(\.colorScheme) private var colorScheme

    let count: Int

    var body: some View {
        if count > 0 {
            let isDark = colorScheme == .dark
            let dotColor = CasperTokens.decisionBadgeDot(colorScheme)
            let textColor = CasperTokens.decisionBadgeText(colorScheme)
            let bgFill = CasperTokens.decisionTabBadgeFill(colorScheme)
            HStack(alignment: .center, spacing: 3.5) {
                Circle()
                    .fill(dotColor)
                    .frame(width: 5.5, height: 5.5)
                Text(verbatim: "\(count)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(textColor)
                    .monospacedDigit()
            }
            .padding(.horizontal, 5.5)
            .frame(height: 16)
            .background(
                Capsule(style: .circular).fill(bgFill)
            )
            .overlay(
                Capsule(style: .circular).stroke(
                    dotColor.opacity(isDark ? 0.58 : 0.55),
                    lineWidth: 0.75
                )
            )
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(count) pending Igor decision\(count == 1 ? "" : "s")")
        }
    }
}

struct CasperPaneAttentionBorder: View {
    @Environment(\.colorScheme) private var colorScheme

    let attention: CasperAttentionKind?
    let pendingDecisionCount: Int
    let isFocused: Bool

    init(
        attention: CasperAttentionKind?,
        pendingDecisionCount: Int = 0,
        isFocused: Bool
    ) {
        self.attention = attention
        self.pendingDecisionCount = pendingDecisionCount
        self.isFocused = isFocused
    }

    private var effectiveAttention: CasperAttentionKind? {
        if pendingDecisionCount > 0 { return .needsInput }
        return attention
    }

    var body: some View {
        if !isFocused, let effectiveAttention {
            let accent = CasperTokens.accent(for: effectiveAttention, scheme: colorScheme)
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

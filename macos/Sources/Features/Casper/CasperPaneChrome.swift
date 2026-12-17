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

    private let headerHeight: CGFloat = 25

    private var activeAttention: CasperAttentionKind? {
        state.isFocused ? nil : state.attention
    }

    private var headerBackground: Color {
        if let attention = activeAttention {
            let tintOpacity: Double = colorScheme == .dark ? 0.08 : 0.06
            return CasperTokens.accent(for: attention, scheme: colorScheme).opacity(tintOpacity)
        }
        return CasperTokens.headerBaseFill(colorScheme).opacity(0.6)
    }

    var body: some View {
        HStack(spacing: 4) {
            if showDragHandle {
                dragHandle
                    .frame(width: 22, height: headerHeight)
            }

            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    if state.isFocused {
                        Circle()
                            .fill(CasperTokens.cyan(colorScheme))
                            .frame(width: 5, height: 5)
                    }
                    Text(verbatim: state.title)
                        .font(.system(size: 11.5, weight: state.isFocused ? .semibold : .medium))
                        .foregroundStyle(state.isFocused ? Color.primary.opacity(0.92) : Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(minWidth: 24, maxWidth: .infinity, alignment: .leading)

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
        .padding(.leading, showDragHandle ? 5 : 9)
        .padding(.trailing, 9)
        .frame(height: headerHeight)
        .clipped()
        .background(headerBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(CasperTokens.divider(colorScheme))
                .frame(height: 1)
        }
    }
}

struct CasperAttentionPill: View {
    @Environment(\.colorScheme) private var colorScheme

    let kind: CasperAttentionKind
    var compact: Bool = false

    private var accent: Color {
        CasperTokens.accent(for: kind, scheme: colorScheme)
    }

    private var fillOpacity: Double {
        if colorScheme == .dark {
            return kind == .done ? 0.11 : 0.15
        }
        return 0.11
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: kind.symbolName)
                .font(.system(size: kind == .needsInput ? 6.5 : 8.5, weight: .semibold))
                .foregroundStyle(accent)
            if !compact {
                Text(verbatim: kind.label)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accent)
            }
        }
        .padding(.horizontal, compact ? 5 : 7)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(accent.opacity(fillOpacity))
        )
        .overlay(
            Capsule()
                .strokeBorder(accent.opacity(0.45), lineWidth: 0.75)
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
            VStack(spacing: 0) {
                Rectangle()
                    .fill(accent.opacity(colorScheme == .dark ? 0.92 : 0.85))
                    .frame(height: 2.5)
                Spacer(minLength: 0)
            }
            .overlay {
                // Inset rounded hairline avoids macOS window corner clipping and adjacent seam mush.
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .inset(by: 2)
                    .strokeBorder(accent.opacity(colorScheme == .dark ? 0.30 : 0.26), lineWidth: 1)
            }
            .allowsHitTesting(false)
        }
    }
}

struct CasperHeaderDragHandle: View {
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
                .foregroundStyle(Color.primary.opacity(isHovering || isDragging ? 0.85 : 0.35))
                .allowsHitTesting(false)
        }
    }
}

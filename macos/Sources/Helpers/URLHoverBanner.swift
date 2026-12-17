import SwiftUI

struct URLHoverBanner: View {
    // True if we're hovering over the left URL view, so we can show it on the right.
    @State private var isHoveringURLLeft: Bool = false
    let url: String
    var workingDirectory: String?
    var isQuickLookActive: Bool = false
    var mouseCaptured: Bool = false
    var reduceTransparencyOverride: Bool?

    private func tint(for presentation: CasperHoverPresentation) -> CasperPhosphorTint {
        switch presentation.kind {
        case .quickLook, .runCommand, .open: .cyan
        case .copyText: .emerald
        case .confirm: .amber
        case .blocked, .invalidAction: .coral
        }
    }

    private func eyebrowTone(for presentation: CasperHoverPresentation) -> CasperEyebrowTone {
        switch presentation.kind {
        case .quickLook, .runCommand, .open: .accent(.cyan)
        case .copyText: .accent(.emerald)
        case .confirm: .warning
        case .blocked, .invalidAction: .error
        }
    }

    var body: some View {
        let presentation = CasperHoverPresentation.resolve(
            url: url,
            workingDirectory: workingDirectory,
            isQuickLookActive: isQuickLookActive,
            mouseCaptured: mouseCaptured
        )

        ZStack(alignment: .bottom) {
            if isHoveringURLLeft {
                HStack {
                    Spacer(minLength: 16)
                    pillView(for: presentation)
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
                .allowsHitTesting(false)
            }

            HStack {
                // Keep a lightweight hover target on the left without rendering a hidden glass copy.
                Group {
                    if isHoveringURLLeft {
                        pillContent(for: presentation)
                            .hidden()
                            .contentShape(Capsule())
                    } else {
                        pillView(for: presentation)
                    }
                }
                .onHover { hovering in
                    isHoveringURLLeft = hovering
                }
                Spacer(minLength: 16)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }

    private func pillView(for presentation: CasperHoverPresentation) -> some View {
        pillContent(for: presentation)
            .modifier(
                CasperGlassSurface(
                    isCapsule: true,
                    tint: tint(for: presentation),
                    shadowRadius: 12,
                    shadowY: 5,
                    reduceTransparencyOverride: reduceTransparencyOverride
                )
            )
    }

    private func pillContent(for presentation: CasperHoverPresentation) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1.5) {
                CasperEyebrow(text: presentation.eyebrow, tone: eyebrowTone(for: presentation))
                Text(verbatim: presentation.detail)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            if let shortcut = presentation.shortcut {
                CasperHairlineDivider(height: 20)
                CasperKeycapChip(label: shortcut)
                    .fixedSize()
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, presentation.shortcut == nil ? 16 : 10)
        .padding(.vertical, 7)
    }
}

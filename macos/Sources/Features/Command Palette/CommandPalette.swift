import SwiftUI

struct CommandOption: Identifiable, Hashable {
    /// Unique identifier for this option.
    let id = UUID()
    /// The primary text displayed for this command.
    let title: String
    /// Secondary text displayed below the title.
    let subtitle: String?
    /// Tooltip text shown on hover.
    let description: String?
    /// Keyboard shortcut symbols to display.
    let symbols: [String]?
    /// SF Symbol name for the leading icon.
    let leadingIcon: String?
    /// Color for the leading indicator circle.
    let leadingColor: Color?
    /// Badge text displayed as a pill.
    let badge: String?
    /// Whether to visually emphasize this option.
    let emphasis: Bool
    /// Sort key for stable ordering when titles are equal.
    let sortKey: ObjectIdentifier?
    /// The action to perform when this option is selected.
    let action: () -> Void

    init(
        title: String,
        subtitle: String? = nil,
        description: String? = nil,
        symbols: [String]? = nil,
        leadingIcon: String? = nil,
        leadingColor: Color? = nil,
        badge: String? = nil,
        emphasis: Bool = false,
        sortKey: ObjectIdentifier? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.subtitle = subtitle
        self.description = description
        self.symbols = symbols
        self.leadingIcon = leadingIcon
        self.leadingColor = leadingColor
        self.badge = badge
        self.emphasis = emphasis
        self.sortKey = sortKey
        self.action = action
    }

    static func == (lhs: CommandOption, rhs: CommandOption) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct CommandPaletteView: View {
    @Binding var isPresented: Bool
    var backgroundColor: Color = Color(nsColor: .windowBackgroundColor)
    var options: [CommandOption]
    var reduceTransparencyOverride: Bool?
    @State private var rawQuery = ""
    @State private var selectedIndex: UInt?
    @State private var hoveredOptionID: UUID?

    init(
        isPresented: Binding<Bool>,
        backgroundColor: Color = Color(nsColor: .windowBackgroundColor),
        options: [CommandOption],
        initialSelectedIndex: UInt? = nil,
        reduceTransparencyOverride: Bool? = nil
    ) {
        self._isPresented = isPresented
        self.backgroundColor = backgroundColor
        self.options = options
        self.reduceTransparencyOverride = reduceTransparencyOverride
        self._selectedIndex = State(initialValue: initialSelectedIndex)
    }

    var query: String {
        rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // The options that we should show, taking into account any filtering from
    // the query. Matched options are ranked in the following order:
    // leadingColor > title > subtitle > description.
    var filteredOptions: [CommandOption] {
        if query.isEmpty {
            return options
        } else {
            return options.filteredAndSorted(query: query)
        }
    }

    var selectedOption: CommandOption? {
        guard let selectedIndex else { return nil }
        return if selectedIndex < filteredOptions.count {
            filteredOptions[Int(selectedIndex)]
        } else {
            filteredOptions.last
        }
    }

    var body: some View {
        let scheme: ColorScheme = if NSColor(backgroundColor).isLightColor {
            .light
        } else {
            .dark
        }

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                CRTCasperBadgeView(mood: .active, size: .palette)

                VStack(alignment: .leading, spacing: 2.5) {
                    CasperEyebrow(text: "CASPER · COMMANDS")

                    CommandPaletteQuery(query: $rawQuery) { event in
                        switch event {
                        case .exit:
                            isPresented = false

                        case .submit:
                            isPresented = false
                            selectedOption?.action()

                        case .move(.up):
                            if filteredOptions.isEmpty { break }
                            let count = UInt(filteredOptions.count)
                            let current = min(selectedIndex ?? count, count)
                            selectedIndex = (current == 0)
                                ? count - 1
                                : current - 1

                        case .move(.down):
                            if filteredOptions.isEmpty { break }
                            let count = UInt(filteredOptions.count)
                            let current = selectedIndex ?? UInt.max
                            selectedIndex = (current >= count - 1)
                                ? 0
                                : current + 1

                        case .move:
                            // Unknown, ignore
                            break
                        }
                    }
                    .onChange(of: query) { newValue in
                        let count = filteredOptions.count
                        guard count > 0 else {
                            selectedIndex = nil
                            return
                        }
                        if !newValue.isEmpty {
                            if let selectedIndex, selectedIndex < UInt(count) {
                                return
                            }
                            selectedIndex = 0
                        } else if let selectedIndex {
                            if selectedIndex == 0 {
                                self.selectedIndex = nil
                            } else if selectedIndex >= UInt(count) {
                                self.selectedIndex = UInt(count - 1)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 10) {
                    CasperHairlineDivider(height: 28)
                    CasperKeycapChip(label: "Esc")
                        .contentShape(Capsule())
                        .onTapGesture {
                            isPresented = false
                        }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.leading, 14)
            .padding(.trailing, 18)
            .padding(.vertical, 11)

            Divider().opacity(0.22)

            CommandTable(
                options: filteredOptions,
                query: query,
                selectedIndex: $selectedIndex,
                hoveredOptionID: $hoveredOptionID) { option in
                    isPresented = false
                    option.action()
                }
        }
        .frame(maxWidth: 560)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .modifier(
            CasperGlassSurface(
                isCapsule: false,
                cornerRadius: 20,
                tint: .cyan,
                glowAnchor: UnitPoint(x: 0.08, y: 0.14),
                shadowRadius: 22,
                shadowY: 11,
                reduceTransparencyOverride: reduceTransparencyOverride
            )
        )
        .padding()
        .environment(\.colorScheme, scheme)
        .onChange(of: isPresented) { newValue in
            if !newValue {
                // This is optional, since most of the time
                // there will be a delay before the next use.
                // To keep behavior the same as before, we reset it.
                rawQuery = ""
            }
        }
    }

}

/// The text field for building the query for the command palette.
private struct CommandPaletteQuery: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var query: String
    var onEvent: ((KeyboardEvent) -> Void)?
    @FocusState private var isTextFieldFocused: Bool

    init(query: Binding<String>, onEvent: ((KeyboardEvent) -> Void)? = nil) {
        _query = query
        self.onEvent = onEvent
    }

    enum KeyboardEvent {
        case exit
        case submit
        case move(MoveCommandDirection)
    }

    var body: some View {
        ZStack {
            Group {
                Button { onEvent?(.move(.up)) } label: { Color.clear }
                    .buttonStyle(PlainButtonStyle())
                    .keyboardShortcut(.upArrow, modifiers: [])
                Button { onEvent?(.move(.down)) } label: { Color.clear }
                    .buttonStyle(PlainButtonStyle())
                    .keyboardShortcut(.downArrow, modifiers: [])

                Button { onEvent?(.move(.up)) } label: { Color.clear }
                    .buttonStyle(PlainButtonStyle())
                    .keyboardShortcut(.init("p"), modifiers: [.control])
                Button { onEvent?(.move(.down)) } label: { Color.clear }
                    .buttonStyle(PlainButtonStyle())
                    .keyboardShortcut(.init("n"), modifiers: [.control])
            }
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)

            TextField(
                text: $query,
                prompt: Text("Execute a command…")
                    .foregroundColor(Color.primary.opacity(colorScheme == .dark ? 0.46 : 0.42))
            ) {
                EmptyView()
            }
            .font(.system(size: 16, weight: .regular))
            .tint(CasperTokens.cyan(colorScheme))
            .frame(height: 22)
            .textFieldStyle(.plain)
                .focused($isTextFieldFocused)
                .onChange(of: isTextFieldFocused) { focused in
                    if !focused {
                        onEvent?(.exit)
                    }
                }
                .onExitCommand { onEvent?(.exit) }
                .onMoveCommand { onEvent?(.move($0)) }
                .onSubmit { onEvent?(.submit) }
                .onAppear {
                    // Grab focus on the first appearance.
                    // Debug and Release build using Xcode 26.4,
                    // has same issue again
                    // Fixes: https://github.com/ghostty-org/ghostty/issues/8497
                    // SearchOverlay works magically as expected, I don't know
                    // why it's different here, but dispatching to next loop fixes it
                    DispatchQueue.main.async {
                        isTextFieldFocused = true
                    }
                }
        }
    }
}

private struct CommandTable: View {
    var options: [CommandOption]
    var query: String
    @Binding var selectedIndex: UInt?
    @Binding var hoveredOptionID: UUID?
    var action: (CommandOption) -> Void

    var body: some View {
        if options.isEmpty {
            Text("No matches")
                .foregroundStyle(.secondary)
                .padding()
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(options.enumerated()), id: \.1.id) { index, option in
                            CommandRow(
                                option: option,
                                query: query,
                                isSelected: {
                                    if let selected = selectedIndex {
                                        return selected == index ||
                                            (selected >= options.count &&
                                                index == options.count - 1)
                                    } else {
                                        return false
                                    }
                                }(),
                                hoveredID: $hoveredOptionID
                            ) {
                                action(option)
                            }
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 248)
                .onChange(of: selectedIndex) { _ in
                    guard let selectedIndex,
                          selectedIndex < options.count else { return }
                    proxy.scrollTo(
                        options[Int(selectedIndex)].id)
                }
            }
        }
    }
}

/// A single row in the command palette.
private struct CommandRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let option: CommandOption
    var query: String
    var isSelected: Bool
    @Binding var hoveredID: UUID?
    var action: () -> Void

    private var highlightAccent: Color {
        CasperTokens.cyan(colorScheme)
    }

    private var highlightedTitle: Text {
        guard !query.isEmpty,
              let indices = option.title.matchedIndices(for: query) else {
            return Text(option.title)
                .font(.system(size: 13.5, weight: isSelected || option.emphasis ? .medium : .regular))
        }

        var attributed = AttributedString(option.title)
        attributed[attributed.startIndex...].font = .system(
            size: 13.5,
            weight: isSelected || option.emphasis ? .medium : .regular
        )

        for idx in indices {
            let offset = option.title.distance(from: option.title.startIndex, to: idx)
            let attrStart = attributed.index(attributed.startIndex, offsetByCharacters: offset)
            let attrEnd = attributed.index(attrStart, offsetByCharacters: 1)
            attributed[attrStart..<attrEnd].font = .system(size: 13.5, weight: .semibold)
            attributed[attrStart..<attrEnd].foregroundColor = highlightAccent
        }

        return Text(attributed)
    }

    private func highlightedSubtitle(_ subtitle: String) -> Text {
        guard !query.isEmpty,
              option.title.matchedIndices(for: query) == nil,
              let indices = subtitle.matchedIndices(for: query) else {
            return Text(subtitle)
        }

        var attributed = AttributedString(subtitle)

        for idx in indices {
            let offset = subtitle.distance(from: subtitle.startIndex, to: idx)
            let attrStart = attributed.index(attributed.startIndex, offsetByCharacters: offset)
            let attrEnd = attributed.index(attrStart, offsetByCharacters: 1)
            attributed[attrStart..<attrEnd].font = .caption.bold()
            attributed[attrStart..<attrEnd].foregroundColor = highlightAccent
        }

        return Text(attributed)
    }

    var body: some View {
        let isHovered = hoveredID == option.id
        Button(action: action) {
            HStack(spacing: 10) {
                if let color = option.leadingColor {
                    Circle()
                        .fill(color)
                        .frame(width: 8, height: 8)
                }

                if let icon = option.leadingIcon {
                    Image(systemName: icon)
                        .foregroundStyle(option.emphasis ? highlightAccent : .secondary)
                        .font(.system(size: 13.5, weight: .medium))
                }

                VStack(alignment: .leading, spacing: 2) {
                    highlightedTitle

                    if let subtitle = option.subtitle ?? option.description {
                        highlightedSubtitle(subtitle)
                            .font(.system(size: 11.5, weight: .regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer()

                if let badge = option.badge, !badge.isEmpty {
                    Text(badge)
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(
                            Capsule().fill(highlightAccent.opacity(colorScheme == .dark ? 0.16 : 0.12))
                        )
                        .overlay(
                            Capsule().strokeBorder(highlightAccent.opacity(0.45), lineWidth: 0.75)
                        )
                        .foregroundStyle(highlightAccent)
                }

                if let symbols = option.symbols, !symbols.isEmpty {
                    ShortcutSymbolsView(symbols: symbols, isEmphasized: isSelected)
                } else if isSelected {
                    CasperKeycapChip(label: "↵", isEmphasized: true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        CasperTokens.candidateRowFill(
                            isSelected: isSelected,
                            isHovered: isHovered,
                            isEmphasized: option.emphasis && !isSelected,
                            scheme: colorScheme
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        CasperTokens.candidateRowStroke(
                            isSelected: isSelected,
                            isEmphasized: option.emphasis && !isSelected,
                            scheme: colorScheme
                        ),
                        lineWidth: 0.75
                    )
            )
        }
        .help(option.description ?? "")
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredID = hovering ? option.id : nil
        }
    }
}

/// A compact Igor-style keycap chip representing a shortcut.
private struct ShortcutSymbolsView: View {
    let symbols: [String]
    var isEmphasized: Bool = false

    var body: some View {
        CasperKeycapChip(label: symbols.joined(separator: "\u{2009}"), isEmphasized: isEmphasized)
    }
}

extension String {
    /// Returns the character indices that match `query`, trying a substring match first,
    /// then falling back to initials matching (first letter of each word).
    /// - Returns: `nil` if neither matches.
    func matchedIndices(for query: String) -> [String.Index]? {
        guard !query.isEmpty else { return nil }

        // Prefer substring match.
        if let range = self.range(of: query, options: .caseInsensitive) {
            return Array(self[range].indices)
        }

        // Fall back to initials match.
        let words = self.split(whereSeparator: \.isWhitespace)
        var queryIndex = query.startIndex
        var matched: [String.Index] = []

        for word in words {
            guard queryIndex < query.endIndex else { break }

            if word.first?.lowercased() == query[queryIndex].lowercased() {
                matched.append(word.startIndex)
                queryIndex = query.index(after: queryIndex)
            }
        }

        return queryIndex == query.endIndex ? matched : nil
    }
}

// MARK: - Match score

extension Collection where Element == CommandOption {
    /// Filters to the options matching `query` and ranks them best-first while
    /// maintaining original order: a closer leading color match always wins,
    /// then a title match beats a subtitle match beats a description match.
    func filteredAndSorted(query: String) -> [Element] {
        compactMap { CommandOptionMatch(option: $0, query: query) }
            .sorted {
                ($0.colorScore, $0.textScore) > ($1.colorScore, $1.textScore)
            }
            .map(\.option)
    }
}

/// A scored match of a command option against a palette query.
struct CommandOptionMatch {
    let option: CommandOption
    /// How closely the option's leading color matches a color name in the
    /// query, from 0 (no match) to 1 (exact).
    let colorScore: Double
    /// Which text field matched, ranked: title (3), subtitle (2),
    /// description (1), none (0).
    let textScore: Int

    /// Returns nil if the option doesn't match the query at all.
    init?(option: CommandOption, query: String) {
        let colorScore = Self.colorMatchScore(for: option.leadingColor, query: query)
        let textScore: Int = if option.title.matchedIndices(for: query) != nil {
            3
        } else if option.subtitle?.matchedIndices(for: query) != nil {
            2
        } else if option.description?.matchedIndices(for: query) != nil {
            1
        } else {
            0
        }

        guard colorScore > 0 || textScore > 0 else { return nil }
        self.option = option
        self.colorScore = colorScore
        self.textScore = textScore
    }

    /// Returns a score (0.0 to 1.0) indicating how well a color matches a search query color name.
    /// Returns 0 if no color name in the query matches, or if the color is nil.
    static func colorMatchScore(for color: Color?, query: String) -> Double {
        guard let color = color else { return 0 }

        let queryLower = query.lowercased()
        let nsColor = NSColor(color)

        var bestScore: Double = 0
        for name in NSColor.colorNames {
            guard queryLower.contains(name),
                  let systemColor = NSColor(named: name) else { continue }

            let distance = nsColor.distance(to: systemColor)
            // Max distance in weighted RGB space is ~3.0, so normalize and invert
            // Use a threshold to determine "close enough" matches
            let maxDistance: Double = 1.5
            if distance < maxDistance {
                let score = 1.0 - (distance / maxDistance)
                bestScore = max(bestScore, score)
            }
        }

        return bestScore
    }
}

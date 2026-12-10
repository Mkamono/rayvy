import AppKit
import SwiftUI

/// The AppKit panel and SwiftUI content use the same measurements when the results resize.
enum PaletteLayout {
    static let width: CGFloat = 608
    static let cornerRadius: CGFloat = 22
    static let headerHeight: CGFloat = 68
    static let footerHeight: CGFloat = 46
    static let separatorHeight: CGFloat = 1
    static let chromeHeight = headerHeight + footerHeight + separatorHeight * 2
    static let rowHeight: CGFloat = 46
    static let listVerticalPadding: CGFloat = 8
    static let maxListHeight: CGFloat = 374
    static let emptyHeight: CGFloat = 112
    static let captureHeight: CGFloat = 128

    static func headingHeight(for section: PaletteSection) -> CGFloat {
        section == .alerts ? 0 : 28
    }

    static func resultsHeight(for sections: [(PaletteSection, [PaletteItem])], showsEmptyState: Bool) -> CGFloat {
        var height = listVerticalPadding * 2 + (showsEmptyState ? emptyHeight : 0)
        for (section, items) in sections {
            let heading = headingHeight(for: section)
            let available = maxListHeight - height - heading
            guard available >= rowHeight else { break }

            let visibleRows = min(items.count, Int(available / rowHeight))
            height += heading + CGFloat(visibleRows) * rowHeight
            if visibleRows < items.count { break }
        }
        return height
    }
}

struct PaletteView: View {
    private static let resultsTop = "rayvy.results.top"

    @ObservedObject var viewModel: PaletteViewModel
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var searchFieldIsFocused: Bool

    private var accent: Color {
        colorScheme == .dark
            ? Color(red: 0.51, green: 0.82, blue: 0.73)
            : Color(red: 0.10, green: 0.40, blue: 0.33)
    }

    private var panelShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: PaletteLayout.cornerRadius, style: .continuous)
    }

    private var noticeColor: Color {
        colorScheme == .dark
            ? Color(red: 0.94, green: 0.76, blue: 0.51)
            : Color(red: 0.53, green: 0.33, blue: 0.12)
    }

    var body: some View {
        VStack(spacing: 0) {
            header.frame(height: PaletteLayout.headerHeight)
                .background(.primary.opacity(0.024))
            separator
            panelBody.frame(maxHeight: .infinity)
            separator
            footer.frame(height: PaletteLayout.footerHeight)
                .background(.primary.opacity(0.024))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor).opacity(colorScheme == .dark ? 0.22 : 0.34))
        .clipShape(panelShape)
        .overlay { panelShape.strokeBorder(.primary.opacity(0.14), lineWidth: 1).allowsHitTesting(false) }
        .onChange(of: viewModel.query) { _ in viewModel.searchChanged() }
        .onChange(of: viewModel.showsSearch) { showsSearch in
            if !showsSearch { searchFieldIsFocused = false }
        }
    }

    private var separator: some View {
        Rectangle().fill(.primary.opacity(0.09)).frame(height: PaletteLayout.separatorHeight)
            .accessibilityHidden(true)
    }

    private var isClipboard: Bool { viewModel.scopedSection == .clipboard }

    @ViewBuilder
    private var header: some View {
        if let capture = viewModel.hotkeyCapture {
            detailHeader(title: "Assign Hotkey", subtitle: capture.appName, goBack: viewModel.cancelHotkeyCapture)
        } else if viewModel.isActionMenuOpen, let item = viewModel.selectedItem {
            detailHeader(title: "Actions", subtitle: item.title, goBack: viewModel.closeActionMenu)
        } else {
            HStack(spacing: 13) {
                Image(systemName: isClipboard ? "clipboard" : "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(accent)
                    .frame(width: 34, height: 34)
                    .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)

                let placeholder = isClipboard ? "Search clipboard history…" : "Search apps, commands, clipboard…"
                TextField(placeholder, text: $viewModel.query, prompt: Text(placeholder).foregroundColor(.primary.opacity(0.85)))
                    .textFieldStyle(.plain)
                    .font(.system(size: 21, weight: .regular))
                    .tint(accent)
                    .focused($searchFieldIsFocused)
                    .accessibilityLabel(isClipboard ? "Search clipboard history" : "Search Rayvy")
                    .task(id: viewModel.focusToken) {
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        searchFieldIsFocused = true
                    }

                if !viewModel.query.isEmpty {
                    Button {
                        viewModel.query = ""
                        searchFieldIsFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PaletteButtonStyle())
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 19)
        }
    }

    private func detailHeader(title: String, subtitle: String, goBack: @escaping () -> Void) -> some View {
        HStack(spacing: 13) {
            Button(action: goBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 34, height: 34)
                    .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(PaletteButtonStyle())
            .accessibilityLabel("Back to results")

            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 19)
    }

    @ViewBuilder
    private var panelBody: some View {
        if let capture = viewModel.hotkeyCapture {
            captureCard(capture)
        } else if viewModel.isActionMenuOpen, let item = viewModel.selectedItem {
            VStack(spacing: 0) {
                ForEach(Array(item.actions.enumerated()), id: \.element.id) { index, action in
                    Button {
                        viewModel.moveActionSelection(by: index - viewModel.actionMenuSelectedIndex)
                        viewModel.activateActionMenuSelection()
                    } label: {
                        ResultRow(title: action.title, symbol: action.symbol, isSelected: index == viewModel.actionMenuSelectedIndex, accent: accent)
                    }
                    .buttonStyle(PaletteButtonStyle())
                    .accessibilityAddTraits(index == viewModel.actionMenuSelectedIndex ? .isSelected : [])
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, PaletteLayout.listVerticalPadding)
        } else {
            results.id(viewModel.focusToken)
        }
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id(Self.resultsTop)
                    ForEach(viewModel.sections, id: \.0) { section, items in
                        let headingHeight = PaletteLayout.headingHeight(for: section)
                        if headingHeight > 0 {
                            Text(section.rawValue)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .frame(height: headingHeight)
                                .padding(.horizontal, 12)
                                .accessibilityAddTraits(.isHeader)
                        }

                        ForEach(items) { item in
                            let isSelected = item.id == viewModel.selectedID
                            Button {
                                viewModel.selectedID = item.id
                                viewModel.activateSelected()
                            } label: {
                                ResultRow(
                                    title: item.displayTitle,
                                    subtitle: item.subtitle,
                                    icon: item.icon,
                                    symbol: item.section.symbol,
                                    isAppIcon: item.section == .applications,
                                    multiline: item.section == .clipboard,
                                    isNotice: item.section == .alerts,
                                    isSelected: isSelected,
                                    accent: item.section == .alerts ? noticeColor : accent
                                )
                            }
                            .buttonStyle(PaletteButtonStyle())
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .id(item.id)
                        }
                    }
                    if !viewModel.hasResults { emptyResults }
                }
                .padding(.horizontal, 9)
            }
            .scrollIndicators(.never)
            .padding(.vertical, PaletteLayout.listVerticalPadding)
            .onAppear {
                // The first result is already visible at the top, together with any notice.
                // Restore scroll only when returning to a different result from its actions.
                if let id = viewModel.selectedID, id != viewModel.firstResultID, viewModel.hasResults {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
            .onChange(of: viewModel.selectedID) { id in
                if let id, id != viewModel.firstResultID {
                    proxy.scrollTo(id)
                } else {
                    proxy.scrollTo(Self.resultsTop, anchor: .top)
                }
            }
        }
    }

    private var emptyResults: some View {
        let hasQuery = !viewModel.query.isEmpty
        return VStack(spacing: 6) {
            Image(systemName: hasQuery ? "magnifyingglass" : (isClipboard ? "doc.on.clipboard" : "rectangle.stack"))
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(accent)
                .accessibilityHidden(true)
            Text(hasQuery ? "No results" : (isClipboard ? "No clipboard history yet" : "No items available"))
                .font(.system(size: 14, weight: .semibold))
            if hasQuery || isClipboard {
                Text(hasQuery ? "Try a different search." : "Copied text will appear here.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: PaletteLayout.emptyHeight)
    }

    private func captureCard(_ capture: PaletteViewModel.HotkeyCaptureState) -> some View {
        HStack(spacing: 15) {
            Image(systemName: "keyboard")
                .font(.system(size: 21, weight: .medium))
                .foregroundStyle(accent)
                .frame(width: 44, height: 44)
                .background(accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 7) {
                Text(capture.errorMessage ?? "Press a key combination")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(capture.errorMessage == nil ? Color.primary : Color.red)
                HStack(spacing: 6) {
                    if let currentKey = capture.currentKey {
                        Text("Current")
                        Keycap(label: HotkeySpec.display(currentKey))
                    } else {
                        Text("No hotkey assigned")
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
        .padding(.horizontal, 19)
        .frame(maxHeight: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 11) {
            if viewModel.hotkeyCapture != nil {
                Spacer()
                ShortcutButton(title: "Cancel", key: "esc", action: viewModel.cancelHotkeyCapture)
            } else if viewModel.isActionMenuOpen {
                navigationHint
                Spacer()
                ShortcutButton(title: "Back", key: "esc", action: viewModel.closeActionMenu)
                ShortcutButton(title: "Select", key: "↵", accent: accent, action: viewModel.activateActionMenuSelection)
            } else if let item = viewModel.selectedItem {
                navigationHint
                Spacer()
                if !item.actions.isEmpty {
                    ShortcutButton(title: "Actions", key: "⌘K", action: viewModel.toggleActionMenu)
                }
                ShortcutButton(title: item.primaryActionTitle, key: "↵", accent: accent, action: viewModel.activateSelected)
            } else {
                Spacer()
                ShortcutButton(title: "Close", key: "esc", action: viewModel.dismiss)
            }
        }
        .padding(.horizontal, 16)
    }

    private var navigationHint: some View {
        HStack(spacing: 4) {
            Keycap(label: "↑")
            Keycap(label: "↓")
            Text("Navigate")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 3)
        }
        .accessibilityHidden(true)
    }
}

private struct ResultRow: View {
    let title: String
    var subtitle: String?
    var icon: NSImage?
    let symbol: String
    var isAppIcon = false
    var multiline = false
    var isNotice = false
    let isSelected: Bool
    let accent: Color

    var body: some View {
        HStack(spacing: 11) {
            rowIcon.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .lineLimit(multiline ? 2 : 1)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isNotice {
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: PaletteLayout.rowHeight)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(accent.opacity(isSelected ? 0.15 : (isNotice ? 0.08 : 0)))
        }
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: 10).strokeBorder(accent.opacity(0.32), lineWidth: 1)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var rowIcon: some View {
        if isAppIcon, let icon {
            Image(nsImage: icon).resizable().interpolation(.high).scaledToFit().frame(width: 28, height: 28)
        } else {
            Group {
                if let icon {
                    Image(nsImage: icon).renderingMode(.template).resizable().scaledToFit().frame(width: 14, height: 14)
                } else {
                    Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                }
            }
            .foregroundStyle(isSelected || isNotice ? accent : .secondary)
            .frame(width: 28, height: 28)
            .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

private struct Keycap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 4)
            .frame(minWidth: 18, minHeight: 18)
            .background(.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 5))
            .fixedSize()
    }
}

private struct ShortcutButton: View {
    let title: String
    let key: String
    var accent: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 11, weight: .semibold))
                Keycap(label: key).accessibilityHidden(true)
            }
            .foregroundStyle(accent ?? .primary)
            .padding(.horizontal, 7)
            .frame(height: 27)
            .background(accent?.opacity(0.10) ?? .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(PaletteButtonStyle())
    }
}

private struct PaletteButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

private extension PaletteItem {
    var displayTitle: String {
        guard section == .clipboard else { return title }
        let preview = title.drop(while: \.isWhitespace).prefix(280).trimmingCharacters(in: .whitespacesAndNewlines)
        return preview.isEmpty ? "Whitespace" : preview
    }

    var primaryActionTitle: String {
        switch section {
        case .clipboard: PasteSimulator.isAccessibilityTrusted ? "Paste" : "Copy"
        case .applications, .alerts: "Open"
        case .commands: "Run"
        }
    }
}

private extension PaletteSection {
    var symbol: String {
        switch self {
        case .alerts: "exclamationmark.triangle"
        case .applications: "app"
        case .clipboard: "doc.on.clipboard"
        case .commands: "command"
        }
    }
}

private extension PaletteAction {
    var symbol: String {
        switch id {
        case "assignHotkey": "keyboard"
        case "copyBundleID": "doc.on.doc"
        case "quit": "power"
        case "remove": "trash"
        case "reveal": "folder"
        default: "arrow.right"
        }
    }
}

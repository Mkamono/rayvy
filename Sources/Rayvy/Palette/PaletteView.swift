import AppKit

enum PaletteLayout {
    static let width: CGFloat = 608
    static let height: CGFloat = 482
    static let headerHeight: CGFloat = 68
    static let cornerRadius: CGFloat = 22
}

private extension NSColor {
    static let mintInk = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.51, green: 0.82, blue: 0.73, alpha: 1)
            : NSColor(srgbRed: 0.10, green: 0.40, blue: 0.33, alpha: 1)
    }
}

private final class ResultCell: NSTableCellView {
    private let shortcut = NSTextField(labelWithString: "")
    private let meter = NSLevelIndicator()
    private let glyph = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 10
        glyph.imageScaling = .scaleProportionallyUpOrDown
        title.lineBreakMode = .byTruncatingTail
        detail.lineBreakMode = .byTruncatingTail
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        meter.levelIndicatorStyle = .continuousCapacity
        meter.maxValue = 100
        meter.fillColor = .mintInk
        shortcut.font = .systemFont(ofSize: 12, weight: .medium)
        shortcut.alignment = .center
        shortcut.wantsLayer = true
        shortcut.layer?.cornerRadius = 5
        shortcut.layer?.masksToBounds = true
        [glyph, title, detail, meter, shortcut].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ text: String, subtitle: String?, image: NSImage?, selected: Bool,
                   keys: String? = nil, level: Int? = nil, app: Bool = false, notice: Bool = false, multiline: Bool = false) {
        meter.isHidden = level == nil
        meter.integerValue = level ?? 0
        let accent: NSColor = notice ? .systemOrange : .mintInk
        shortcut.isHidden = keys == nil
        shortcut.stringValue = keys ?? ""
        shortcut.textColor = selected ? accent : .secondaryLabelColor
        shortcut.layer?.backgroundColor = (selected ? accent : NSColor.labelColor).withAlphaComponent(0.08).cgColor
        let keyWidth = keys == nil ? 0 : ceil(shortcut.intrinsicContentSize.width) + 14
        shortcut.frame = NSRect(x: 562 - keyWidth, y: 13, width: keyWidth, height: 20)
        let right = keys == nil ? 562 : 550 - keyWidth
        meter.frame = NSRect(x: 312, y: 18, width: max(0, right - 312), height: 10)
        let textWidth = (level == nil ? right : 304) - 48
        layer?.backgroundColor = accent.withAlphaComponent(selected ? 0.15 : (notice ? 0.08 : 0)).cgColor
        layer?.borderWidth = selected ? 1 : 0
        layer?.borderColor = accent.withAlphaComponent(0.32).cgColor
        glyph.frame = app ? NSRect(x: 10, y: 9, width: 28, height: 28)
                          : NSRect(x: 16, y: 15, width: 16, height: 16)
        glyph.image = image
        glyph.contentTintColor = app ? nil : (selected || notice ? accent : .secondaryLabelColor)
        title.stringValue = text
        title.font = .systemFont(ofSize: 14, weight: selected ? .semibold : .medium)
        title.maximumNumberOfLines = multiline ? 2 : 1
        title.cell?.wraps = multiline
        title.cell?.truncatesLastVisibleLine = true
        let height = multiline ? min(38, title.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: textWidth, height: 38)).height ?? 19) : 19
        title.frame = NSRect(x: 48, y: subtitle == nil ? (46-height)/2 : 22, width: textWidth, height: height)
        detail.frame = NSRect(x: 48, y: 6, width: textWidth, height: 15)
        detail.stringValue = subtitle ?? ""
        detail.isHidden = subtitle == nil
    }
}

final class PaletteView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private enum Row {
        case heading(String)
        case result(Int, PaletteItem)
        case action(Int, PaletteAction)
        case empty(String, String)

        var identity: String {
            switch self {
            case .heading(let text): return "header." + text
            case .result(_, let item): return item.id + (item.shortcut ?? "") + (item.section == .autoQuit ? item.subtitle ?? "" : "")
            case .action(_, let action): return action.id + action.title
            case .empty(let title, let detail): return title + detail
            }
        }
    }
    private let model: PaletteViewModel
    private let search = NSTextField()
    private let badge = NSImageView()
    private let clear = NSButton()
    private let back = NSButton()
    private let heading = NSTextField(labelWithString: "")
    private let subtitle = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let table = NSTableView()
    private let hint = NSTextField(labelWithString: "↑  ↓   Navigate")
    private let primary = NSButton()
    private let secondary = NSButton()
    private var lastLayout: [String] = []
    private var rows: [Row] = []
    private var resultRows: [Int] = []
    private var highlighted: Int?

    init(viewModel: PaletteViewModel) {
        model = viewModel
        super.init(frame: NSRect(x: 0, y: 0, width: PaletteLayout.width, height: PaletteLayout.height))
        wantsLayer = true
        layer?.cornerRadius = PaletteLayout.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
        updateColors()
        for y in [46, 413] {
            let line = NSBox(frame: NSRect(x: 0, y: y, width: 608, height: 1))
            line.boxType = .separator
            addSubview(line)
        }
        badge.frame = NSRect(x: 25, y: 437, width: 22, height: 22)
        badge.contentTintColor = .mintInk
        badge.imageScaling = .scaleProportionallyUpOrDown
        search.frame = NSRect(x: 62, y: 433, width: 493, height: 30)
        search.font = .systemFont(ofSize: 21)
        search.isBordered = false
        search.drawsBackground = false
        search.focusRingType = .none
        search.usesSingleLineMode = true
        search.delegate = self
        heading.frame = NSRect(x: 62, y: 446, width: 521, height: 22)
        heading.font = .systemFont(ofSize: 17, weight: .semibold)
        subtitle.frame = NSRect(x: 62, y: 427, width: 521, height: 17)
        subtitle.lineBreakMode = .byTruncatingTail
        subtitle.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 20, y: 14, width: 165, height: 17)
        hint.font = .systemFont(ofSize: 12, weight: .medium)
        hint.textColor = .secondaryLabelColor
        for button in [clear, back, primary, secondary] {
            button.target = self
            button.bezelStyle = .accessoryBarAction
            button.isBordered = false
            button.font = .systemFont(ofSize: 13, weight: .medium)
            button.title = ""
        }
        clear.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Clear search")
        clear.frame = NSRect(x: 557, y: 432, width: 32, height: 32)
        clear.action = #selector(clearSearch)
        back.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Back to results")
        back.frame = NSRect(x: 19, y: 431, width: 34, height: 34)
        back.action = #selector(goBack)
        primary.frame = NSRect(x: 486, y: 7, width: 108, height: 32)
        primary.contentTintColor = .mintInk
        primary.action = #selector(confirm)
        secondary.frame = NSRect(x: 366, y: 7, width: 120, height: 32)
        secondary.action = #selector(more)
        scroll.frame = NSRect(x: 9, y: 55, width: 590, height: 350)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.automaticallyAdjustsContentInsets = false
        table.headerView = nil
        table.backgroundColor = .clear
        table.style = .plain
        table.intercellSpacing = .zero
        table.selectionHighlightStyle = .none
        table.focusRingType = .none
        table.usesAutomaticRowHeights = false
        let column = NSTableColumn(identifier: .init("results"))
        column.width = 590
        table.addTableColumn(column)
        table.delegate = self
        table.dataSource = self
        table.target = self
        table.action = #selector(clicked)
        scroll.documentView = table
        [search, badge, heading, subtitle, clear, back, hint, primary, secondary, scroll].forEach(addSubview)
        model.onUpdate = { [weak self] change in
            guard let self else { return }
            switch change {
            case .rows: self.reload()
            case .selection: self.updateSelection()
            case .icons: self.table.reloadData()
            }
        }
        reload()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateColors()
        table.reloadData()
    }

    private func updateColors() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.32).cgColor
        layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
    }

    func focusSearch() {
        guard model.showsSearch, search.currentEditor() == nil else { return }
        window?.makeFirstResponder(search)
        search.currentEditor()?.selectedRange = NSRange(location: search.stringValue.utf16.count, length: 0)
    }

    func controlTextDidChange(_ notification: Notification) { model.setQuery(search.stringValue) }

    @objc private func clearSearch() { model.setQuery(""); focusSearch() }
    @objc private func goBack() { model.goBack() }

    @objc private func more() {
        if model.inAutoQuit || model.isActionMenuOpen || model.hotkeyCapture != nil { goBack() }
        else { model.toggleActionMenu() }
    }
    @objc private func confirm() {
        if model.hotkeyCapture?.conflict != nil { model.confirmTransfer() }
        else if model.hotkeyCapture != nil { goBack() }
        else if model.isActionMenuOpen { model.activateActionMenuSelection() }
        else if model.selectedItem == nil { goBack() }
        else { model.activateSelected() }
    }
    @objc private func clicked() {
        let index = table.clickedRow
        guard rows.indices.contains(index) else { focusSearch(); return }
        switch rows[index] {
        case .result(let i, _): model.select(i); model.activateSelected()
        case .action(let i, _):
            model.moveActionSelection(by: i - model.actionMenuSelectedIndex)
            model.activateActionMenuSelection()
        default: focusSearch()
        }
    }

    private func reload() {
        let hotkeys = model.scopedSection == .hotkeys
        let clipboard = model.scopedSection == .clipboard
        let show = model.showsSearch
        let returning = search.isHidden && show
        search.isHidden = !show
        badge.isHidden = !show || model.isActionMenuOpen || hotkeys || model.inAutoQuit
        clear.isHidden = !show || model.searchText.isEmpty
        back.isHidden = !badge.isHidden
        heading.isHidden = show
        subtitle.isHidden = show
        if search.stringValue != model.searchText {
            search.stringValue = model.searchText
            search.currentEditor()?.selectedRange = NSRange(location: model.searchText.utf16.count, length: 0)
        }
        rows.removeAll(keepingCapacity: true)
        resultRows.removeAll(keepingCapacity: true)
        if let capture = model.hotkeyCapture {
            heading.stringValue = "Assign Hotkey"
            subtitle.stringValue = capture.name
            let current = capture.currentKey.map { "Current   " + HotkeySpec.display($0) } ?? "No hotkey assigned"
            let title = capture.preview.isEmpty ? "Press a key combination" : capture.preview
            rows.append(.empty(title, capture.errorMessage ?? current))
        } else if model.isActionMenuOpen, let item = model.selectedItem {
            let prompt = "Search actions…"
            search.placeholderString = prompt
            search.setAccessibilityLabel(prompt)
            rows.append(.heading(item.displayTitle))
            let actions = model.filteredActions
            rows += actions.enumerated().map { .action($0.offset, $0.element) }
            if actions.isEmpty { rows.append(.empty("No matching actions", "Try a different search.")) }
        } else {
            let prompt = model.autoQuitPrompt ?? (hotkeys ? "Search hotkeys…" : clipboard ? "Search clipboard history…" : "Search apps, commands, clipboard…")
            if search.placeholderString != prompt {
                search.placeholderString = prompt
                search.setAccessibilityLabel(prompt)
                badge.image = NSImage(systemSymbolName: model.inAutoQuit ? "timer" : hotkeys ? "keyboard" : clipboard ? "clipboard" : "magnifyingglass", accessibilityDescription: nil)
            }
            for (section, items) in model.sections {
                if section != .alerts {
                    let keys = section == .clipboard ? model.clipboardShortcut : nil
                    rows.append(.heading((model.autoQuitHeading ?? section.rawValue) + (keys.map { "    " + $0 } ?? "")))
                }
                for item in items {
                    rows.append(.result(resultRows.count, item))
                    resultRows.append(rows.count - 1)
                }
            }
            if !model.hasResults && model.inAutoQuit {
                if model.scopedSection == .delay {
                    rows.append(.empty("Enter a positive duration", "Examples: 90s, 3m, 1h · Bare numbers mean seconds."))
                } else {
                    rows.append(.empty(model.query.isEmpty ? "No Auto Quit rules" : "No matching apps",
                                       "Select an app in Rayvy and press ⌘K → Auto Quit…"))
                }
            } else if !model.hasResults {
                let empty = hotkeys ? "No direct hotkeys assigned" : clipboard ? "No clipboard history yet" : "No items available"
                rows.append(.empty(model.query.isEmpty ? empty : "No results",
                                   model.query.isEmpty ? (hotkeys ? "Select an app or command and press ⌘K to assign a hotkey." : clipboard ? "Copied text will appear here." : "") : "Try a different search."))
            }
        }
        // Reusing the visible cells avoids full table reconstruction on every edit.
        let oldHighlight = highlighted
        highlighted = selectedRow
        let layout = rows.map(\.identity)
        if lastLayout != layout || model.scopedSection == .delay {
            lastLayout = layout
            table.reloadData()
        } else if model.selectedID == "system.brightness" {
            // The monitor reports asynchronously without changing the row ID.
            refreshCell(highlighted)
        } else if oldHighlight != highlighted {
            refreshCell(oldHighlight)
            refreshCell(highlighted)
        }
        updateSelection()
        if returning { focusSearch() }
    }

    private var selectedRow: Int? {
        if model.isActionMenuOpen {
            let row = model.actionMenuSelectedIndex + 1 // Skip the target heading.
            guard rows.indices.contains(row), case .action = rows[row] else { return nil }
            return row
        }
        guard let index = model.selectedIndex, resultRows.indices.contains(index) else { return nil }
        return resultRows[index]
    }

    private func refreshCell(_ index: Int?) {
        guard let index, rows.indices.contains(index),
              let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? ResultCell else { return }
        configure(cell, row: index)
    }

    private func updateSelection() {
        let previous = highlighted
        highlighted = selectedRow
        if previous != highlighted {
            refreshCell(previous)
            refreshCell(highlighted)
        }
        if let index = highlighted {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            let first = model.isActionMenuOpen ? index == 1 : model.selectedID == model.firstResultID
            table.scrollRowToVisible(first ? 0 : index)
        } else {
            table.deselectAll(nil)
            table.scrollRowToVisible(0)
        }
        secondary.isHidden = true
        primary.isHidden = model.isActionMenuOpen && highlighted == nil
        hint.isHidden = highlighted == nil
        if model.hotkeyCapture?.conflict != nil {
            primary.title = "Move    ↵"
            secondary.title = "Cancel    esc"
            secondary.isHidden = false
        } else if model.hotkeyCapture != nil { primary.title = "Cancel    esc" }
        else if model.isActionMenuOpen {
            primary.title = "Select    ↵"
            secondary.title = "Back    esc"
            secondary.isHidden = false
        } else if model.inAutoQuit {
            primary.title = model.selectedItem == nil ? "Back    esc" : model.scopedSection == .autoQuit ? "Edit    ↵" :
                model.selectedID == "delay.playback" ? "Toggle    ↵" : model.selectedID == "delay.custom" ? "Enter time    ↵" : "Apply    ↵"
            secondary.title = "Back    esc"
            secondary.isHidden = model.selectedItem == nil
        } else if let item = model.selectedItem {
            secondary.title = "Actions    ⌘K"
            secondary.isHidden = item.actions.isEmpty
            switch item.section {
            case .clipboard: primary.title = model.canPaste ? "Paste    ↵" : "Copy    ↵"
            case .hotkeys:
                primary.title = "Actions    ↵"
                secondary.isHidden = true
            case .commands: primary.title = "Run    ↵"
            default: primary.title = "Open    ↵"
            }
        } else { primary.title = model.scopedSection == .hotkeys ? "Back    esc" : "Close    esc" }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .heading = rows[row] { return 28 }
        return 46
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if case .heading(let text) = rows[row] {
            let label = NSTextField(labelWithString: "   " + text)
            label.font = .systemFont(ofSize: 11, weight: .semibold)
            label.textColor = .secondaryLabelColor
            label.setAccessibilityRole(NSAccessibility.Role(rawValue: "AXHeading"))
            return label
        }
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = table.makeView(withIdentifier: id, owner: self) as? ResultCell ?? ResultCell(frame: .zero)
        cell.identifier = id
        configure(cell, row: row)
        return cell
    }

    private func configure(_ cell: ResultCell, row: Int) {
        let selected = row == highlighted
        switch rows[row] {
        case .result(_, let item):
            cell.configure(item.displayTitle, subtitle: item.subtitle, image: item.loadIcon?() ?? item.icon,
                           selected: selected, keys: item.shortcut, level: item.brightnessLevel, app: item.section == .applications,
                           notice: item.section == .alerts, multiline: item.section == .clipboard)
        case .action(_, let action):
            cell.configure(action.title, subtitle: nil, image: NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil), selected: selected)
        case .empty(let title, let detail):
            cell.configure(title, subtitle: detail, image: NSImage(systemSymbolName: model.hotkeyCapture == nil ? "magnifyingglass" : "keyboard", accessibilityDescription: nil), selected: false)
        case .heading: break
        }
    }
}

private extension PaletteItem {
    var displayTitle: String {
        guard section == .clipboard else { return title }
        let preview = title.drop(while: \.isWhitespace).prefix(280).trimmingCharacters(in: .whitespacesAndNewlines)
        return preview.isEmpty ? "Whitespace" : preview
    }
}

private extension PaletteAction {
    var symbol: String {
        switch id {
        case "autoQuit": "timer"
        case "assignHotkey": "keyboard"
        case "copyBundleID": "doc.on.doc"
        case "quit": "power"
        case "remove": "trash"
        case "reveal": "folder"
        default: "arrow.right"
        }
    }
}

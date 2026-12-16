import Foundation
import TOMLKit

/// Edit settings, leaving other settings in the TOML tree.
enum ConfigWriter {
    enum WriteError: Error {
        case parseFailed
        case writeFailed
    }

    static func setHotkey(_ key: String?, id: String, replacing owner: String? = nil,
                          fileURL: URL = ConfigLoader.configFileURL) throws {
        guard let table = try read(fileURL, create: true) else { throw WriteError.parseFailed }
        if let owner { try edit(nil, id: owner, in: table) }
        try edit(key, id: id, in: table)
        try save(table, to: fileURL)
    }

    private static func edit(_ key: String?, id: String, in table: TOMLTable) throws {
        if id.hasPrefix("app.") {
            try editApp(key, bundleID: String(id.dropFirst(4)), in: table)
            return
        }
        if id == "palette" || id == "clipboardHistory" {
            let section = id == "palette" ? "launcher" : "clipboard"
            if table[section] == nil { table[section] = TOMLTable() }
            guard let entries = table[section]?.table else { throw WriteError.parseFailed }
            entries["hotkey"] = key ?? ""
            return
        }
        // Window and brightness bindings have defaults. An empty string explicitly disables one.
        let group = String(id.prefix { $0 != "." })
        let hasDefault = group == "window" || group == "brightness"
        let section = hasDefault ? group + "_shortcuts" : "command_shortcuts"
        let field = hasDefault ? String(id.dropFirst(group.count + 1)) : id
        if table[section] == nil { table[section] = TOMLTable() }
        guard let entries = table[section]?.table else { throw WriteError.parseFailed }
        if let key { entries[field] = key }
        else if hasDefault { entries[field] = "" }
        else { entries.remove(at: field) }
    }

    /// A nil key clears all assignments for this app, including duplicate entries.
    static func setDirectHotkey(key: String?, bundleID: String, fileURL: URL = ConfigLoader.configFileURL) throws {
        guard let table = try read(fileURL, create: key != nil) else { return }
        try editApp(key, bundleID: bundleID, in: table)
        try save(table, to: fileURL)
    }

    private static func editApp(_ key: String?, bundleID: String, in table: TOMLTable) throws {
        if let key {
            // TOMLKit copies inserted arrays, so mutate the array fetched from the table.
            if table["hotkeys"] == nil { table["hotkeys"] = TOMLArray() }
            guard let entries = table["hotkeys"]?.array else { throw WriteError.parseFailed }
            if let entry = entries.last(where: { $0.table?["bundle_id"]?.string == bundleID })?.table {
                entry["key"] = key
            } else {
                let entry = TOMLTable()
                entry["key"] = key
                entry["bundle_id"] = bundleID
                entries.append(entry)
            }
        } else {
            guard let entries = table["hotkeys"]?.array else { return }
            let matches = entries.indices.filter { entries[$0].table?["bundle_id"]?.string == bundleID }
            guard !matches.isEmpty else { return }
            for index in matches.reversed() { entries.remove(at: index) }
        }
    }

    static func setAutoQuit(seconds: Int?, bundleID: String, protectPlayback: Bool? = nil, fileURL: URL = ConfigLoader.configFileURL) throws {
        guard let table = try read(fileURL, create: seconds != nil) else { return }
        if table["auto_quit"] == nil {
            guard seconds != nil else { return }
            table["auto_quit"] = TOMLTable()
        }
        guard let rules = table["auto_quit"]?.table else { throw WriteError.parseFailed }
        if let seconds {
            rules[bundleID] = seconds
            if let protectPlayback {
                if table["auto_quit_playback"] == nil { table["auto_quit_playback"] = TOMLTable() }
                guard let options = table["auto_quit_playback"]?.table else { throw WriteError.parseFailed }
                options[bundleID] = protectPlayback
            }
        } else {
            rules.remove(at: bundleID)
            table["auto_quit_playback"]?.table?.remove(at: bundleID)
        }
        try save(table, to: fileURL)
    }

    private static func read(_ fileURL: URL, create: Bool) throws -> TOMLTable? {
        let contents: String
        do {
            contents = try String(contentsOf: fileURL, encoding: .utf8)
        } catch CocoaError.fileReadNoSuchFile {
            guard create else { return nil }
            contents = ConfigDefaults.template
        }

        do {
            return try TOMLTable(string: contents)
        } catch {
            throw WriteError.parseFailed
        }
    }

    private static func save(_ table: TOMLTable, to fileURL: URL) throws {
        do {
            try table.convert().write(to: resolveSymlinkTarget(fileURL), atomically: true, encoding: .utf8)
        } catch {
            throw WriteError.writeFailed
        }
    }

    /// An atomic write (write-temp-then-rename) replaces whatever's at `fileURL` without
    /// following a symlink there — which would break a dotfiles setup where `config.toml` is a
    /// symlink into a managed repo, replacing it with a plain file. Resolves through any symlink
    /// chain first so the write lands on the real target and the symlink itself stays intact.
    private static func resolveSymlinkTarget(_ fileURL: URL) -> URL {
        var current = fileURL
        var depth = 0
        while depth < 10, let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: current.path) {
            current = URL(fileURLWithPath: destination, relativeTo: current.deletingLastPathComponent()).standardizedFileURL
            depth += 1
        }
        return current
    }
}

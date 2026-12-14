import Foundation
import TOMLKit

/// Edit only per-app hotkeys, leaving other settings in the TOML tree.
enum ConfigWriter {
    enum WriteError: Error {
        case parseFailed
        case writeFailed
    }

    /// A nil key clears all assignments for this app, including duplicate entries.
    static func setDirectHotkey(key: String?, bundleID: String, fileURL: URL = ConfigLoader.configFileURL) throws {
        let contents: String
        do {
            contents = try String(contentsOf: fileURL, encoding: .utf8)
        } catch CocoaError.fileReadNoSuchFile {
            guard key != nil else { return }
            contents = ConfigDefaults.template
        }

        let table: TOMLTable
        do {
            table = try TOMLTable(string: contents)
        } catch {
            throw WriteError.parseFailed
        }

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

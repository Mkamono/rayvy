import AppKit

struct CustomCommand: Equatable, Decodable {
    let name: String
    let command: String
    var alias: String?
    var args: [String]?
    var requires: [String]?
    var description: String?

    var id: String { "custom." + (alias ?? name).lowercased() }

    static let path: String = {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [home + "/.local/bin", home + "/.local/share/mise/shims", "/opt/homebrew/bin",
                "/usr/local/bin", ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
    }()

    static func executable(_ name: String) -> URL? {
        let file = (name as NSString).expandingTildeInPath
        let paths = file.hasPrefix("/") ? [file] : path.split(separator: ":").filter { $0.hasPrefix("/") }.map { $0 + "/" + file }
        guard !file.isEmpty, !file.contains("/") || file.hasPrefix("/") else { return nil }
        for candidate in paths {
            var directory: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate, isDirectory: &directory),
               !directory.boolValue, FileManager.default.isExecutableFile(atPath: candidate) {
                return URL(fileURLWithPath: candidate)
            }
        }
        return nil
    }

    static func available(_ entries: [Self]) -> [Self] {
        var ids = Set<String>()
        return entries.filter { entry in
            guard !entry.name.isEmpty, executable(entry.command) != nil else { return false }
            if let alias = entry.alias, alias.isEmpty || alias.contains(where: \.isWhitespace) { return false }
            for requirement in entry.requires ?? [] {
                if requirement.hasSuffix(".app") {
                    guard FileManager.default.fileExists(atPath: (requirement as NSString).expandingTildeInPath) else { return false }
                } else if executable(requirement) == nil { return false }
            }
            return ids.insert(entry.id).inserted
        }
    }

    func input(for query: String) -> String? {
        guard let alias, let space = query.firstIndex(where: \.isWhitespace),
              query[..<space].lowercased() == alias.lowercased() else { return nil }
        return query[space...].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func arguments(_ input: String) -> [String] {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let encoded = input.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        return (args ?? []).map { $0.replacingOccurrences(of: "{urlQuery}", with: encoded) }
    }

    @MainActor func run(_ input: String) {
        let process = Process()
        let pipe = Pipe()
        // Commands like open may exit without consuming stdin.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.arguments = arguments(input)
        process.environment = ProcessInfo.processInfo.environment.merging(["PATH": Self.path]) { _, new in new }
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        status.button?.title = name + "…"
        func finish(_ success: Bool) {
            NSStatusBar.system.removeStatusItem(status)
            if success { AppUsage.shared.record(id: id, query: alias ?? "") }
            else {
                let alert = NSAlert()
                alert.messageText = name + " を実行できませんでした"
                alert.informativeText = "コマンドの設定と実行環境を確認してください。"
                alert.runModal()
            }
        }
        process.terminationHandler = { task in
            DispatchQueue.main.async { finish(task.terminationStatus == 0) }
        }
        do {
            guard let url = Self.executable(command) else { finish(false); return }
            process.executableURL = url
            try process.run()
            DispatchQueue.global(qos: .userInitiated).async {
                let writer = pipe.fileHandleForWriting
                defer { try? writer.close() }
                try? writer.write(contentsOf: Data(input.utf8))
            }
        } catch { finish(false) }
    }
}

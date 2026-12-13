import AppKit
import Foundation

final class InstalledApp: Identifiable, Equatable {
    let id: String // bundle identifier
    let name: String
    let url: URL

    static func == (lhs: InstalledApp, rhs: InstalledApp) -> Bool {
        lhs.id == rhs.id
    }

    init(id: String, name: String, url: URL) {
        self.id = id
        self.name = name
        self.url = url
    }

    fileprivate(set) var icon = NSImage(systemSymbolName: "app", accessibilityDescription: nil)
}

/// Enumerates installed applications by scanning the standard application directories.
/// Directory changes trigger a debounced rescan.
final class AppIndex {
    private static let searchDirectories: [URL] = [
        URL(fileURLWithPath: "/Applications"),
        URL(fileURLWithPath: "/System/Applications"),
        URL(fileURLWithPath: "/System/Applications/Utilities"),
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
    ]

    private(set) var apps: [InstalledApp] = []

    var onRefresh: (() -> Void)?
    var onIconsReady: (() -> Void)?
    private var watchers: [DispatchSourceFileSystemObject] = []
    private var pending: DispatchWorkItem?
    private let iconQueue = DispatchQueue(label: "dev.rayvy.icons", qos: .utility)

    init() {
        refresh()
        for directory in Self.searchDirectories {
            let fd = open(directory.path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
            watcher.setCancelHandler { close(fd) }
            watcher.setEventHandler { [weak self] in
                guard let self else { return }
                self.pending?.cancel()
                let work = DispatchWorkItem { [weak self] in self?.refresh() }
                self.pending = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
            }
            watchers.append(watcher)
            watcher.resume()
        }
    }

    deinit { watchers.forEach { $0.cancel() } }

    func refresh() {
        var seen = Set<String>()
        var results: [InstalledApp] = []

        // Include Finder without indexing the other CoreServices helpers.
        let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        if let finder = Self.makeInstalledApp(at: finderURL) {
            seen.insert(finder.id)
            results.append(finder)
        }

        for directory in Self.searchDirectories {
            // The URL-based `contentsOfDirectory(at:includingPropertiesForKeys:options:)` silently
            // omits `/Applications/Safari.app` (a symlink into a cryptex-mounted system volume) on
            // recent macOS, even though it's a perfectly normal entry to `ls` or the path-string
            // API below. Enumerate by name instead and build URLs ourselves.
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { continue }

            for name in names where name.hasSuffix(".app") {
                let entryURL = directory.appendingPathComponent(name)
                guard let app = Self.makeInstalledApp(at: entryURL) else { continue }
                guard seen.insert(app.id).inserted else { continue }
                results.append(app)
            }
        }

        results.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        apps = results
        onRefresh?()
        // Resolve paths and ask Icon Services off the input thread. Only the main queue
        // publishes images, and a superseded scan cannot overwrite a newer one.
        let batch = results
        iconQueue.async { [weak self] in
            let images = batch.map { NSWorkspace.shared.icon(forFile: $0.url.resolvingSymlinksInPath().path) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.apps.first === batch.first else { return }
                for (app, image) in zip(batch, images) { app.icon = image }
                self.onIconsReady?()
            }
        }
    }

    private static func makeInstalledApp(at url: URL) -> InstalledApp? {
        guard let bundle = Bundle(url: url), let bundleID = bundle.bundleIdentifier else { return nil }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return InstalledApp(id: bundleID, name: name, url: url)
    }
}

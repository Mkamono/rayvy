import Foundation

/// Watches the main config, optional local commands and auto-quit rules for changes and notifies a callback with the reloaded
/// config. Watches the file itself (so in-place saves, which don't touch the containing
/// directory's entries, are seen), and on a rename/delete event — which most editors do on save,
/// replacing the file's inode rather than writing into it — re-opens a fresh descriptor on the
/// new file so it keeps watching after the replacement.
final class ConfigWatcher {
    private var sources: [DispatchSourceFileSystemObject] = []
    private var debounceWorkItem: DispatchWorkItem?
    var onPendingChange: (() -> Void)?
    private let onChange: (Config) -> Void

    init(onChange: @escaping (Config) -> Void) {
        self.onChange = onChange
    }

    func start() {
        stop()

        let directoryURL = ConfigLoader.configDirectoryURL
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)

        openSources()
    }

    func stop() {
        closeSources()
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
    }

    private func closeSources() {
        for source in sources {
            source.setEventHandler {}
            source.cancel()
        }
        sources.removeAll()
    }

    private func openSources() {
        openSource(ConfigLoader.configFileURL)
        openSource(ConfigLoader.commandsURL(for: ConfigLoader.configFileURL))
        openSource(ConfigLoader.localRulesURL(for: ConfigLoader.configFileURL))
    }

    private func openSource(_ fileURL: URL) {
        // Keep listening for recreation after an editor removes the file.
        let missing = !FileManager.default.fileExists(atPath: fileURL.path)
        let fd = open(missing ? fileURL.deletingLastPathComponent().path : fileURL.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete],
            queue: DispatchQueue.main
        )
        source.setEventHandler { [weak self] in
            guard let self else { return }
            if missing && !FileManager.default.fileExists(atPath: fileURL.path) { return }
            self.onPendingChange?()
            self.scheduleReload()
            if missing || source.data.contains(.rename) || source.data.contains(.delete) {
                self.closeSources()
                self.openSources()
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        sources.append(source)
    }

    private func scheduleReload() {
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self, let config = ConfigLoader.reload() else { return }
            self.onChange(config)
        }
        debounceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: workItem)
    }

    deinit {
        stop()
    }
}

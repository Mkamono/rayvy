import Foundation

/// Track in-place edits and reattach after atomic file replacement.
final class ConfigWatcher {
    private var source: DispatchSourceFileSystemObject?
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

        watch()
    }

    func stop() {
        source?.cancel()
        source = nil
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
    }

    private func watch() {
        let fileURL = ConfigLoader.configFileURL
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
            guard let self, let source = self.source else { return }
            if missing && !FileManager.default.fileExists(atPath: fileURL.path) { return }
            self.onPendingChange?()
            self.scheduleReload()
            if missing || source.data.contains(.rename) || source.data.contains(.delete) {
                source.cancel()
                self.watch()
            }
        }
        source.setCancelHandler { close(fd) }
        source.resume()
        self.source = source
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

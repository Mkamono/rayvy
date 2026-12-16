import Foundation

/// Successful app opens and palette command selections contribute. The empty key stores overall usage.
@MainActor
final class AppUsage {
    static let shared = AppUsage(url: URL.applicationSupportDirectory
        .appending(path: "Rayvy/app-usage.json"))

    private struct Score: Codable {
        let value: Double
        let updated: Date

        func at(_ now: Date) -> Double {
            let age = max(0, now.timeIntervalSince(updated))
            return value * exp2(-age / (30 * 86400))
        }
    }

    private typealias Scores = [String: [String: Score]]
    private var scores: Scores
    private let url: URL
    private let writes = DispatchQueue(label: "dev.rayvy.app-usage", qos: .utility)

    init(url: URL) {
        self.url = url
        scores = (try? JSONDecoder().decode(Scores.self, from: Data(contentsOf: url))) ?? [:]
    }

    func record(bundleID: String, query: String = "", now: Date = Date()) {
        record(id: "app." + bundleID, query: query, now: now)
    }

    func record(id: String, query: String, now: Date = Date()) {
        for key in query.isEmpty ? [""] : ["", query.lowercased()] {
            let previous = scores[key]?[id]?.at(now) ?? 0
            scores[key, default: [:]][id] = Score(value: previous + 1, updated: now)
        }
        writes.async { [scores, url] in
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(scores).write(to: url, options: .atomic)
            } catch {
                NSLog("Rayvy: could not save app usage: %@", error.localizedDescription)
            }
        }
    }

    func flush() { writes.sync {} }

    /// AppIndex supplies name order. Stable sorting preserves it for equal scores.
    func results(_ apps: [PaletteItem], commands: [PaletteItem] = [], query: String, now: Date = Date()) -> [PaletteItem] {
        let local = query.isEmpty ? nil : scores[query.lowercased()]
        let overall = scores[""]
        // A bare Return must not restart the Mac or close all applications.
        let explicitOnly: Set<String> = ["system.restart", "system.shutdown", "system.quitAll"]
        let candidates = query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? commands.filter { !explicitOnly.contains($0.id) } : commands
        let ranked = PaletteSearch.filter(apps + candidates, query: query).map { app in
            let exact = !query.isEmpty && app.title.caseInsensitiveCompare(query) == .orderedSame
            let prefix = !query.isEmpty && app.title.lowercased().hasPrefix(query.lowercased())
            let rank = (exact ? 1 : 0, local?[app.id]?.at(now) ?? 0, prefix ? 1 : 0, overall?[app.id]?.at(now) ?? 0)
            return (app, rank)
        }.sorted { $0.1 > $1.1 }
        return ranked.map { $0.0 }
    }
}

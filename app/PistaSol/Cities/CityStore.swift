import CryptoKit
import Foundation
import Observation
import PistaSolKit

/// The cities the app knows, the one it shows, and the packs it downloads.
///
/// No city ships inside the app: every city's pack is downloaded from the project's GitHub release into
/// Application Support and checked against the list's SHA-256 before it is used, so the data can change without a
/// new app version. At launch the list is fetched again and installed cities with a newer pack update themselves,
/// downloading only the files that changed.
@Observable @MainActor
final class CityStore {
    static let remoteIndexURL = URL(string: "https://github.com/iodiot/pistasol/releases/download/city-packs/cities.json")!

    private(set) var index: CityIndex
    /// The city on screen.
    private(set) var model: AppModel?
    /// Downloads under way, by city id: 0…1.
    private(set) var progress: [String: Double] = [:]
    /// The city whose last download failed.
    private(set) var failed: String?
    /// A city the person is in, not downloaded yet: the app offers it.
    var offer: CityEntry?

    private let packsRoot: URL
    /// The list was fetched from the release at this launch (until then downloads wait: an old list's hashes fail).
    private(set) var indexIsFresh = false
    /// Fetching the list failed (no connection): the first launch says so and offers to try again.
    private(set) var indexFailed = false
    /// The person asked for new data in Settings and the list is on its way.
    private(set) var checking = false
    /// They asked, and nothing newer was found.
    private(set) var foundNothingNew = false
    private var lastCheck: Date?
    private var locationHandled = false
    /// Where the person was when their city came up or was offered: the map opens there.
    private var here: GeoPoint?
    /// The person picked a city in the menu: where they are no longer decides.
    private var chosen = false

    init() {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        packsRoot = support.appending(path: "Packs", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: packsRoot, withIntermediateDirectories: true)
        index = Self.cachedIndex(packsRoot) ?? Self.bundledIndex() ?? CityIndex(format: 1, cities: [])

        // the city shown last time, else any city on the phone; with none, the first launch asks for one
        let saved = UserDefaults.standard.string(forKey: "PSCity")
        let first = saved.flatMap { directory(for: $0) } ?? index.cities.lazy.compactMap { self.directory(for: $0.id) }.first
        if let first { model = AppModel.load(directory: first, launchArguments: true) }
    }

    // MARK: - What is where

    var currentCity: String? { model?.pack.manifest.city }

    /// Cities to list: those this app can read, the one shown first.
    var cities: [CityEntry] {
        index.usable.sorted { ($0.id == currentCity ? 0 : 1, $0.name) < ($1.id == currentCity ? 0 : 1, $1.name) }
    }

    /// The pack folder of a downloaded city.
    func directory(for id: String) -> URL? {
        let downloaded = packsRoot.appending(path: id, directoryHint: .isDirectory)
        guard FileManager.default.fileExists(atPath: downloaded.appending(path: "manifest.json").path(percentEncoded: false))
        else { return nil }
        return downloaded
    }

    func isInstalled(_ id: String) -> Bool { directory(for: id) != nil }

    /// A newer pack of an installed city is on the list.
    func hasUpdate(_ entry: CityEntry) -> Bool {
        guard let dir = directory(for: entry.id), let pack = try? CityPack(directory: dir) else { return false }
        return packVersion(pack.manifest.version, isOlderThan: entry.version)
    }

    /// A newer pack of the city on screen: on its way, or waiting when its download failed.
    var currentUpdate: CityEntry? {
        guard indexIsFresh, let manifest = model?.pack.manifest else { return nil }
        return index.usable.first { $0.id == manifest.city && packVersion(manifest.version, isOlderThan: $0.version) }
    }

    // MARK: - Showing a city

    /// Shows an installed city, keeping the day on the slider. Remembered for the next launch.
    func show(_ id: String, chosenByPerson: Bool = true) {
        if chosenByPerson { chosen = true }
        guard id != currentCity, let dir = directory(for: id),
              let next = AppModel.load(directory: dir, launchArguments: false) else { return }
        if let old = model { next.date = old.date }
        // the person is in this city: the map opens on them
        if let p = here, index.usable.first(where: { $0.id == id })?.contains(p) == true {
            next.initialCamera = (p.lon, p.lat, 15)
        }
        model = next
        UserDefaults.standard.set(id, forKey: "PSCity")
    }

    /// Where the person is: the city they are in comes up by itself when it is downloaded, and is offered when it
    /// is not. Once a launch, and not after they picked a city themselves.
    func locationChanged(_ p: GeoPoint) {
        guard !locationHandled, !chosen, let here = index.city(at: p) else { return }
        locationHandled = true
        guard here.id != currentCity else { return }
        self.here = p
        if isInstalled(here.id) {
            show(here.id, chosenByPerson: false)
            model?.toast = String(localized: "You're in \(here.name): showing its courts", bundle: .app)
        } else {
            offer = here
        }
    }

    // MARK: - Downloads

    /// Downloads a city's pack and shows it when `thenShow`.
    func download(_ entry: CityEntry, thenShow: Bool) async {
        guard progress[entry.id] == nil else { return }
        progress[entry.id] = 0
        failed = nil
        let staging = packsRoot.appending(path: ".staging-\(entry.id)", directoryHint: .isDirectory)
        let final = packsRoot.appending(path: entry.id, directoryHint: .isDirectory)
        let fm = FileManager.default
        do {
            try? fm.removeItem(at: staging)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            // files the phone already has, unchanged (the map tiles, most often), are copied rather than downloaded
            let have = await Self.hashes(of: entry.files.map(\.name), in: final)
            let fetch = entry.filesToFetch(have: have)
            for file in entry.files where !fetch.contains(file) {
                try fm.copyItem(at: final.appending(path: file.name), to: staging.appending(path: file.name))
            }
            let total = Double(max(1, fetch.reduce(0) { $0 + $1.bytes }))
            var done = 0
            for file in fetch {
                let base = done
                try await Self.fetch(file, to: staging.appending(path: file.name)) { [weak self] written in
                    await MainActor.run { self?.progress[entry.id] = Double(base + written) / total }
                }
                done += file.bytes
            }
            _ = try CityPack(directory: staging)   // it opens: the pack is whole
            try? fm.removeItem(at: final)
            try fm.moveItem(at: staging, to: final)
            progress[entry.id] = nil
            if entry.id == currentCity {
                // a newer pack of the city on screen: show it, on the same day and hour
                if let next = AppModel.load(directory: final, launchArguments: false) {
                    if let old = model { next.date = old.date }
                    next.toast = String(localized: "\(entry.name): new data is here", bundle: .app)
                    model = next
                }
            } else if thenShow || model == nil {
                show(entry.id)
            }
        } catch {
            try? fm.removeItem(at: staging)
            progress[entry.id] = nil
            failed = entry.id
        }
    }

    /// Removes a downloaded city (not the one on screen).
    func deleteDownload(_ id: String) {
        guard id != currentCity else { return }
        try? FileManager.default.removeItem(at: packsRoot.appending(path: id, directoryHint: .isDirectory))
    }

    func isDownloaded(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: packsRoot.appending(path: "\(id)/manifest.json").path(percentEncoded: false))
    }

    /// SHA-256 of the files a city's folder already holds, by name.
    nonisolated private static func hashes(of names: [String], in dir: URL) async -> [String: String] {
        var out: [String: String] = [:]
        for name in names {
            let url = dir.appending(path: name)
            guard let handle = try? FileHandle(forReadingFrom: url) else { continue }
            defer { try? handle.close() }
            var hasher = SHA256()
            while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
            out[name] = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        }
        return out
    }

    /// Streams a file to disk, hashing it on the way, and fails when the hash is not the list's.
    nonisolated private static func fetch(_ file: PackFile, to dest: URL,
                                          progress: @Sendable (Int) async -> Void) async throws {
        let (bytes, response) = try await URLSession.shared.bytes(from: file.url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        FileManager.default.createFile(atPath: dest.path(percentEncoded: false), contents: nil)
        let handle = try FileHandle(forWritingTo: dest)
        defer { try? handle.close() }
        var hasher = SHA256()
        var buffer: [UInt8] = []
        let chunk = 1 << 20
        buffer.reserveCapacity(chunk)
        var written = 0
        func flush() throws {
            guard !buffer.isEmpty else { return }
            hasher.update(data: buffer)
            try handle.write(contentsOf: buffer)
            written += buffer.count
            buffer.removeAll(keepingCapacity: true)
        }
        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count == chunk {
                try flush()
                await progress(written)
            }
        }
        try flush()
        await progress(written)
        let digest = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == file.sha256.lowercased() else { throw URLError(.cannotDecodeContentData) }
    }

    // MARK: - The list of cities

    /// At launch and when the app comes back after a while: the newest list, then installed cities that have a
    /// newer pack update themselves.
    func start(force: Bool = false) async {
        if !force, let last = lastCheck, Date().timeIntervalSince(last) < 6 * 3600 { return }
        lastCheck = Date()
        await refreshIndex()
        await updateInstalled()
    }

    /// From Settings: looks for new data now, and downloads what there is.
    func checkForNewData() async {
        guard !checking else { return }
        checking = true
        foundNothingNew = false
        lastCheck = Date()
        await refreshIndex()
        checking = false
        foundNothingNew = !indexFailed && currentUpdate == nil
        await updateInstalled()
    }

    private func updateInstalled() async {
        guard indexIsFresh else { return }
        var installed: [String: String] = [:]
        for entry in index.usable {
            if let dir = directory(for: entry.id), let pack = try? CityPack(directory: dir) {
                installed[entry.id] = pack.manifest.version
            }
        }
        for entry in index.updates(installed: installed) where progress[entry.id] == nil {
            await download(entry, thenShow: false)
        }
    }

    /// Fetches the newest list from the release and keeps it for the next launch.
    func refreshIndex() async {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "PSNoNetwork") {
            indexFailed = true
            return
        }
        let url = defaults.string(forKey: "PSCityIndexURL").flatMap(URL.init(string:)) ?? Self.remoteIndexURL
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              let fresh = try? JSONDecoder().decode(CityIndex.self, from: data) else {
            indexFailed = true
            return
        }
        indexFailed = false
        index = fresh
        indexIsFresh = true
        try? data.write(to: packsRoot.appending(path: "cities.json"))
    }

    private static func cachedIndex(_ root: URL) -> CityIndex? {
        if UserDefaults.standard.string(forKey: "PSCityIndexURL") != nil { return nil }   // trying another list
        guard let data = try? Data(contentsOf: root.appending(path: "cities.json")) else { return nil }
        return try? JSONDecoder().decode(CityIndex.self, from: data)
    }

    private static func bundledIndex() -> CityIndex? {
        guard let url = Bundle.main.url(forResource: "cities", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CityIndex.self, from: data)
    }
}

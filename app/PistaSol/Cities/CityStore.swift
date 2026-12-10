import CryptoKit
import Foundation
import Observation
import PistaSolKit

/// The cities the app knows, the one it shows, and the packs it downloads.
///
/// Barcelona ships inside the app; other cities' packs are downloaded from the project's GitHub release into
/// Application Support and checked against the list's SHA-256 before they are used. A newer download of a city
/// that ships in the app takes its place.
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

    private let bundledDirectory = Bundle.main.url(forResource: "Pack", withExtension: nil)
    private let bundledCity: String?
    private let packsRoot: URL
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
        bundledCity = bundledDirectory.flatMap { try? CityPack(directory: $0) }?.manifest.city
        index = Self.cachedIndex(packsRoot) ?? Self.bundledIndex() ?? CityIndex(format: 1, cities: [])

        let saved = UserDefaults.standard.string(forKey: "PSCity")
        let first = saved.flatMap { directory(for: $0) } ?? bundledDirectory
        if let first { model = AppModel.load(directory: first, launchArguments: true) }
    }

    // MARK: - What is where

    var currentCity: String? { model?.pack.manifest.city }

    /// Cities to list: those this app can read, the one shown first.
    var cities: [CityEntry] {
        index.usable.sorted { ($0.id == currentCity ? 0 : 1, $0.name) < ($1.id == currentCity ? 0 : 1, $1.name) }
    }

    /// The pack folder for a city: a download, else the copy inside the app.
    func directory(for id: String) -> URL? {
        let downloaded = packsRoot.appending(path: id, directoryHint: .isDirectory)
        if FileManager.default.fileExists(atPath: downloaded.appending(path: "manifest.json").path(percentEncoded: false)) {
            return downloaded
        }
        return id == bundledCity ? bundledDirectory : nil
    }

    func isInstalled(_ id: String) -> Bool { directory(for: id) != nil }

    /// A newer pack of an installed city is on the list.
    func hasUpdate(_ entry: CityEntry) -> Bool {
        guard let dir = directory(for: entry.id), let pack = try? CityPack(directory: dir) else { return false }
        return packVersion(pack.manifest.version, isOlderThan: entry.version)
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
        let fm = FileManager.default
        do {
            try? fm.removeItem(at: staging)
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            let total = Double(max(1, entry.totalBytes))
            var done = 0
            for file in entry.files {
                let base = done
                try await Self.fetch(file, to: staging.appending(path: file.name)) { [weak self] written in
                    await MainActor.run { self?.progress[entry.id] = Double(base + written) / total }
                }
                done += file.bytes
            }
            _ = try CityPack(directory: staging)   // it opens: the pack is whole
            let final = packsRoot.appending(path: entry.id, directoryHint: .isDirectory)
            try? fm.removeItem(at: final)
            try fm.moveItem(at: staging, to: final)
            progress[entry.id] = nil
            if entry.id == currentCity {
                // a newer pack of the city on screen: show it
                model = AppModel.load(directory: final, launchArguments: false) ?? model
            } else if thenShow {
                show(entry.id)
            }
        } catch {
            try? fm.removeItem(at: staging)
            progress[entry.id] = nil
            failed = entry.id
        }
    }

    /// Removes a downloaded city (not the one on screen); a city inside the app goes back to that copy.
    func deleteDownload(_ id: String) {
        guard id != currentCity else { return }
        try? FileManager.default.removeItem(at: packsRoot.appending(path: id, directoryHint: .isDirectory))
    }

    func isDownloaded(_ id: String) -> Bool {
        FileManager.default.fileExists(atPath: packsRoot.appending(path: "\(id)/manifest.json").path(percentEncoded: false))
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

    /// Fetches the newest list from the release and keeps it for the next launch.
    func refreshIndex() async {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "PSNoNetwork") { return }
        let url = defaults.string(forKey: "PSCityIndexURL").flatMap(URL.init(string:)) ?? Self.remoteIndexURL
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? true,
              let fresh = try? JSONDecoder().decode(CityIndex.self, from: data) else { return }
        index = fresh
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

import CryptoKit
import Foundation
import Network
import Observation
import PistaSolKit

/// The cities the app knows, the one it shows, and the packs it downloads.
///
/// No city ships inside the app: every city's pack is downloaded from the project's GitHub release into
/// Application Support and checked against the list's SHA-256 before it is used, so the data can change without a
/// new app version. At launch the list is fetched again and installed cities with a newer pack update themselves,
/// downloading only the files that changed, on Wi-Fi: over a mobile network the person is told and decides.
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
    /// The cities whose packs are on the phone.
    private var installed: Set<String> = []
    /// The last place the phone reported, for a list that arrives after it.
    @ObservationIgnored private var lastPoint: GeoPoint?
    private static let stagingPrefix = ".staging-"
    /// The list was fetched from the release at this launch (until then downloads wait: an old list's hashes fail).
    private(set) var indexIsFresh = false
    /// Fetching the list failed (no connection): the first launch says so and offers to try again.
    private(set) var indexFailed = false
    /// The person asked for new data in Settings and the list is on its way.
    private(set) var checking = false
    /// They asked, and nothing newer was found.
    private(set) var foundNothingNew = false
    /// When the list was last fetched.
    private var lastCheck: Date?
    private var starting = false
    private let network = NWPathMonitor()
    /// Wi-Fi or a cable, and not in Low Data Mode: a city's new data may be downloaded unasked.
    private var networkIsFree = false
    /// Cities whose update failed by itself, and when to try again.
    private var retryAt: [String: Date] = [:]
    /// A newer pack of the city on screen is on the phone; it shows once nothing is open over the map.
    private var newDataWaits: String?
    /// A city whose download ended while something was open over the map: it shows once nothing is.
    private var cityWaits: String?
    /// The city the person asked for last.
    private var wanted: String?
    private var locationHandled = false
    /// When the app went to the background.
    private var leftAt: Date?
    /// Where the person was when their city came up or was offered: the map opens there.
    private var here: GeoPoint?
    /// The person picked a city in the menu: where they are no longer decides.
    private var chosen = false

    init() {
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: true)) ?? FileManager.default.temporaryDirectory
        packsRoot = support.appending(path: "Packs", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: packsRoot, withIntermediateDirectories: true)
        // what can be downloaded again has no place in the iPhone's backup
        var root = packsRoot, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? root.setResourceValues(values)
        index = Self.cachedIndex(packsRoot) ?? Self.bundledIndex() ?? CityIndex(format: 1, cities: [])
        let folders = (try? FileManager.default.contentsOfDirectory(at: packsRoot, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        installed = Set(folders.map(\.lastPathComponent).filter { !$0.hasPrefix(".") && directory(for: $0) != nil })
        // a download that broke off is taken up again within a day; after that its files only take room
        for folder in folders where folder.lastPathComponent.hasPrefix(Self.stagingPrefix) {
            let last = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if last.map({ Date().timeIntervalSince($0) > 24 * 3600 }) ?? true { try? FileManager.default.removeItem(at: folder) }
        }

        // the city shown last time, else any city on the phone; with none, the first launch asks for one
        let saved = UserDefaults.standard.string(forKey: "PSCity")
        let first = saved.flatMap { directory(for: $0) } ?? index.cities.lazy.compactMap { self.directory(for: $0.id) }.first
        if let first { model = AppModel.load(directory: first, launchArguments: true) }

        network.pathUpdateHandler = { [weak self] path in
            let on = path.status == .satisfied, free = on && !path.isExpensive && !path.isConstrained
            Task { @MainActor in
                guard let self else { return }
                self.networkIsFree = free
                // the connection is back: what could not be done without it
                if on { await self.start() }
            }
        }
        network.start(queue: .main)
    }

    // MARK: - What is where

    var currentCity: String? { model?.pack.manifest.city }

    /// Cities to list: those this app can read, the one shown first.
    /// A city on the phone that the list no longer has keeps its row, from its own manifest: it can still be shown
    /// and deleted (with no files listed, it is never downloaded again).
    var cities: [CityEntry] {
        var list = index.usable
        for id in installed.sorted() where !list.contains(where: { $0.id == id }) {
            guard let dir = directory(for: id),
                  let data = try? Data(contentsOf: dir.appending(path: "manifest.json")),
                  let m = try? JSONDecoder().decode(PackManifest.self, from: data) else { continue }
            list.append(CityEntry(id: m.city, name: m.name, version: m.version, packFormat: CityIndex.supportedPackFormat,
                                  center: m.center, bbox: m.bbox, files: []))
        }
        return list.sorted { ($0.id == currentCity ? 0 : 1, $0.name) < ($1.id == currentCity ? 0 : 1, $1.name) }
    }

    /// The pack folder of a downloaded city.
    func directory(for id: String) -> URL? {
        let downloaded = packsRoot.appending(path: id, directoryHint: .isDirectory)
        guard FileManager.default.fileExists(atPath: downloaded.appending(path: "manifest.json").path(percentEncoded: false))
        else { return nil }
        return downloaded
    }

    func isInstalled(_ id: String) -> Bool { installed.contains(id) }

    /// A newer pack of an installed city is on the list.
    func hasUpdate(_ entry: CityEntry) -> Bool {
        guard let version = installedVersion(entry.id) else { return false }
        return packVersion(version, isOlderThan: entry.version)
    }

    /// The version of a city's pack on the phone, read once from its manifest: the city menu asks for it on every
    /// redraw, which a download's progress brings many times a second.
    @ObservationIgnored private var versions: [String: String] = [:]
    private func installedVersion(_ id: String) -> String? {
        if let known = versions[id] { return known }
        guard let dir = directory(for: id),
              let data = try? Data(contentsOf: dir.appending(path: "manifest.json")),
              let manifest = try? JSONDecoder().decode(PackManifest.self, from: data) else { return nil }
        versions[id] = manifest.version
        return manifest.version
    }

    /// A newer pack of the city on screen: on its way, or waiting when its download failed.
    var currentUpdate: CityEntry? {
        guard indexIsFresh, let manifest = model?.pack.manifest, newDataWaits != manifest.city else { return nil }
        return index.usable.first { $0.id == manifest.city && packVersion(manifest.version, isOlderThan: $0.version) }
    }

    // MARK: - Showing a city

    /// Shows an installed city, keeping the day on the slider. Remembered for the next launch.
    func show(_ id: String, chosenByPerson: Bool = true) {
        if chosenByPerson {
            chosen = true
            wanted = id
        }
        cityWaits = nil
        guard id != currentCity, let dir = directory(for: id),
              let next = AppModel.load(directory: dir, launchArguments: false) else { return }
        if let old = model { next.takeTime(from: old) }
        // the person is in this city: the map opens on them
        if let p = here, index.usable.first(where: { $0.id == id })?.contains(p) == true {
            next.initialCamera = (p.lon, p.lat, 15)
        }
        newDataWaits = nil
        model = next
        UserDefaults.standard.set(id, forKey: "PSCity")
    }

    /// What waited until there is nothing open that it would close: another city the person asked for, or newer data of
    /// the one on screen, with the same court, place on the map, time and filters.
    func showNewData() {
        if let id = cityWaits, model?.isBusy != true {
            show(id)
            return
        }
        guard let id = newDataWaits, id == currentCity, let old = model, !old.isBusy, let dir = directory(for: id),
              let next = AppModel.load(directory: dir, launchArguments: false) else { return }
        newDataWaits = nil
        next.takePlace(of: old)
        next.toast = String(localized: "\(next.pack.manifest.name): new data is here", bundle: .app)
        model = next
    }

    /// Where the person is: the city they are in comes up by itself when it is downloaded, and is offered when it
    /// is not. Once a visit to the app, and not after they picked a city themselves or while they are busy with something.
    func locationChanged(_ p: GeoPoint) {
        lastPoint = p
        guard !locationHandled, !chosen, model?.isBusy != true, let here = index.city(at: p) else { return }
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

    /// The person pressed "where am I" and is not in the city on screen. It is their own ask, so the city they are
    /// in comes up even after they picked another one, or is offered when it is not on the phone. False when no
    /// city on the list holds them.
    func showCity(at p: GeoPoint) -> Bool {
        guard let city = index.city(at: p), city.id != currentCity else { return false }
        here = p
        locationHandled = true
        if isInstalled(city.id) {
            show(city.id)
            model?.toast = String(localized: "You're in \(city.name): showing its courts", bundle: .app)
        } else {
            offer = city
        }
        return true
    }

    func left() { leftAt = Date() }

    /// After a while away the person may be in another city.
    func cameBack() {
        if let leftAt, Date().timeIntervalSince(leftAt) >= ShownTime.awayMax {
            locationHandled = false
            chosen = false
        }
        leftAt = nil
    }

    // MARK: - Downloads

    /// Downloads a city's pack and shows it when `thenShow`, unless the person picked another city meanwhile.
    /// `unasked`: an update by itself, which keeps off a mobile network and says nothing when it fails.
    func download(_ listed: CityEntry, thenShow: Bool, unasked: Bool = false) async {
        if thenShow { wanted = listed.id }
        guard progress[listed.id] == nil else { return }
        progress[listed.id] = 0
        defer { progress[listed.id] = nil }
        if !unasked { failed = nil }
        // an old list's files are not there any more
        if !indexIsFresh { await refreshIndex() }
        do {
            do {
                try await fetchPack(index.usable.first { $0.id == listed.id } ?? listed, anyNetwork: !unasked)
            } catch URLError.cannotDecodeContentData {
                // not the file on the list: the data changed since, and the new list has the new file's hash
                await refreshIndex()
                guard let fresh = index.usable.first(where: { $0.id == listed.id }) else { throw URLError(.cannotDecodeContentData) }
                try await fetchPack(fresh, anyNetwork: !unasked)
            }
        } catch {
            if unasked { retryAt[listed.id] = Date().addingTimeInterval(15 * 60) } else {
                failed = listed.id
                model?.toast = String(localized: "The download of \(listed.name) failed. Try again.", bundle: .app)
            }
            return
        }
        installed.insert(listed.id)
        versions[listed.id] = nil
        retryAt[listed.id] = nil
        if listed.id == currentCity {
            newDataWaits = listed.id
            showNewData()
        } else if model == nil || thenShow && wanted == listed.id {
            if model?.isOccupied == true { cityWaits = listed.id } else { show(listed.id) }
        }
    }

    /// Brings a city's pack to the phone, whole and checked, in place of the one there.
    private func fetchPack(_ entry: CityEntry, anyNetwork: Bool) async throws {
        let staging = packsRoot.appending(path: Self.stagingPrefix + entry.id, directoryHint: .isDirectory)
        let final = packsRoot.appending(path: entry.id, directoryHint: .isDirectory)
        let fm = FileManager.default
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        let names = entry.files.map(\.name)
        // the files that came before a download broke off are still good
        let came = await Self.hashes(of: names, in: staging)
        let missing = entry.filesToFetch(have: came)
        for file in missing { try? fm.removeItem(at: staging.appending(path: file.name)) }
        // files the phone already has, unchanged (the map tiles, most often), are copied rather than downloaded
        let have = await Self.hashes(of: missing.map(\.name), in: final)
        let fetch = entry.filesToFetch(have: came.merging(have) { a, _ in a })
        for file in missing where !fetch.contains(file) {
            try fm.copyItem(at: final.appending(path: file.name), to: staging.appending(path: file.name))
        }
        let total = Double(max(1, fetch.reduce(0) { $0 + $1.bytes }))
        var done = 0
        for file in fetch {
            let base = done
            try await Self.fetch(file, to: staging.appending(path: file.name), anyNetwork: anyNetwork) { [weak self] written in
                Task { @MainActor in
                    guard let self, let shown = self.progress[entry.id] else { return }
                    // a whole per cent at a time: every redraw of the city menu costs, and chunks come many a second
                    let now = min(1, Double(base + written) / total)
                    if now - shown >= 0.01 || now == 1 { self.progress[entry.id] = now }
                }
            }
            done += file.bytes
        }
        _ = try CityPack(directory: staging)   // it opens: the pack is whole
        try? fm.removeItem(at: final)
        try fm.moveItem(at: staging, to: final)
    }

    /// Removes a downloaded city (not the one on screen).
    func deleteDownload(_ id: String) {
        guard id != currentCity else { return }
        try? FileManager.default.removeItem(at: packsRoot.appending(path: id, directoryHint: .isDirectory))
        installed.remove(id)
        versions[id] = nil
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

    /// Downloads a file and fails when its hash is not the list's.
    nonisolated private static func fetch(_ file: PackFile, to dest: URL, anyNetwork: Bool,
                                          progress: @escaping @Sendable (Int) -> Void) async throws {
        var request = URLRequest(url: file.url)
        request.allowsExpensiveNetworkAccess = anyNetwork
        request.allowsConstrainedNetworkAccess = anyNetwork
        try await PackDownloader.shared.download(request, to: dest, progress: progress)
        let hash = await hashes(of: [dest.lastPathComponent], in: dest.deletingLastPathComponent())[dest.lastPathComponent]
        guard hash == file.sha256.lowercased() else {
            try? FileManager.default.removeItem(at: dest)
            throw URLError(.cannotDecodeContentData)
        }
    }

    // MARK: - The list of cities

    /// At launch, when the app comes back and when the connection does: the newest list, unless it was fetched a short
    /// while ago, then installed cities that have a newer pack update themselves.
    func start(force: Bool = false) async {
        guard !starting else { return }
        starting = true
        defer { starting = false }
        if force || lastCheck.map({ Date().timeIntervalSince($0) > 6 * 3600 }) ?? true { await refreshIndex() }
        await updateInstalled()
    }

    /// From Settings: looks for new data now, and on Wi-Fi downloads what there is.
    func checkForNewData() async {
        guard !checking else { return }
        checking = true
        foundNothingNew = false
        await refreshIndex()
        checking = false
        foundNothingNew = !indexFailed && currentUpdate == nil
        await updateInstalled()
    }

    private func updateInstalled() async {
        guard indexIsFresh, networkIsFree else { return }
        var versions: [String: String] = [:]
        for entry in index.usable {
            if let dir = directory(for: entry.id), let pack = try? CityPack(directory: dir) {
                versions[entry.id] = pack.manifest.version
            }
        }
        for entry in index.updates(installed: versions) where progress[entry.id] == nil {
            if let wait = retryAt[entry.id], wait > Date() { continue }
            await download(entry, thenShow: false, unasked: true)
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
        lastCheck = Date()
        index = fresh
        indexIsFresh = true
        // a city new on the list may be the one the person stands in: the fix that came before the list is looked at again
        if let p = lastPoint { locationChanged(p) }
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

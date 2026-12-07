//
//  DriftEngine.swift
//  Drift — a simple front end over StikDebug's on-device location simulation.
//

import Foundation
import CoreLocation
import Combine
import UIKit

/// One place the user teleported to or saved.
struct DriftPlace: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var latitude: Double
    var longitude: Double
    var date = Date()

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var coordinateText: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }
}

/// Turns "40.7128, -74.0060" (or "40.7128 -74.0060") into a coordinate.
enum CoordinateParser {
    static func parse(_ text: String) -> CLLocationCoordinate2D? {
        let cleaned = text
            .replacingOccurrences(of: "°", with: "")
            .replacingOccurrences(of: ";", with: ",")
        let parts = cleaned
            .split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard parts.count == 2,
              let lat = Double(parts[0]),
              let lon = Double(parts[1]),
              (-90...90).contains(lat),
              (-180...180).contains(lon) else { return nil }
        return CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}

@MainActor
final class DriftEngine: ObservableObject {
    static let shared = DriftEngine()

    enum Status: Equatable {
        case real
        case working
        case spoofing(DriftPlace)
    }

    @Published private(set) var status: Status = .real
    @Published var errorMessage: String?
    @Published private(set) var history: [DriftPlace] = []
    @Published private(set) var bookmarks: [DriftPlace] = []
    /// Minutes until the spoof turns itself off. 0 = never.
    @Published var killswitchMinutes: Int {
        didSet { UserDefaults.standard.set(killswitchMinutes, forKey: Keys.killswitch) }
    }
    @Published private(set) var killswitchEndsAt: Date?

    private var killswitchTimer: Timer?
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid

    private enum Keys {
        static let history = "drift.history"
        static let bookmarks = "drift.bookmarks"
        static let killswitch = "drift.killswitchMinutes"
    }

    private init() {
        killswitchMinutes = UserDefaults.standard.integer(forKey: Keys.killswitch)
        history = Self.load(Keys.history)
        bookmarks = Self.load(Keys.bookmarks)
    }

    // MARK: - Readiness

    var pairingFileExists: Bool {
        FileManager.default.fileExists(atPath: PairingFileStore.prepareURL().path)
    }

    var isSpoofing: Bool {
        if case .spoofing = status { return true }
        return false
    }

    var currentPlace: DriftPlace? {
        if case .spoofing(let place) = status { return place }
        return nil
    }

    // MARK: - Teleport / stop

    func teleport(to place: DriftPlace) {
        guard status != .working else { return }
        guard pairingFileExists else {
            errorMessage = "Finish setup first: your pairing file isn't in the app yet. Open the Setup tab."
            return
        }
        status = .working
        errorMessage = nil
        let lat = place.latitude
        let lon = place.longitude
        let path = PairingFileStore.prepareURL().path
        let ip = DeviceConnectionContext.targetIPAddress

        LocationSimulationCommandQueue.shared.async {
            let code = simulate_location(ip, lat, lon, path)
            DispatchQueue.main.async {
                self.finishTeleport(code: code, place: place, ip: ip, path: path)
            }
        }
    }

    private func finishTeleport(code: Int32, place: DriftPlace, ip: String, path: String) {
        guard code == 0 else {
            status = .real
            errorMessage = Self.explain(code)
            return
        }
        beginBackgroundTask()
        LocationSimulationSession.shared.clearRoute()
        // Re-send every few seconds so iOS keeps the fake spot even in the background.
        LocationSimulationSession.shared.startResending(at: place.coordinate) {
            LocationSimulationCommandQueue.shared.async {
                _ = simulate_location(ip, place.latitude, place.longitude, path)
            }
        }
        status = .spoofing(place)
        addToHistory(place)
        armKillswitch()
    }

    func stop() {
        guard status != .working else { return }
        disarmKillswitch()
        LocationSimulationSession.shared.pauseResending()
        LocationSimulationSession.shared.clearRoute()
        status = .working
        LocationSimulationCommandQueue.shared.async {
            let code = clear_simulated_location()
            DispatchQueue.main.async {
                LocationSimulationSession.shared.stop()
                self.endBackgroundTask()
                self.status = .real
                if code != 0 {
                    self.errorMessage = "Your real location may still be paused. If Maps still shows the fake spot, restart your iPhone."
                }
            }
        }
    }

    // MARK: - Killswitch

    private func armKillswitch() {
        disarmKillswitch()
        guard killswitchMinutes > 0 else { return }
        let end = Date().addingTimeInterval(TimeInterval(killswitchMinutes * 60))
        killswitchEndsAt = end
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.stop() }
        }
        RunLoop.main.add(timer, forMode: .common)
        killswitchTimer = timer
    }

    private func disarmKillswitch() {
        killswitchTimer?.invalidate()
        killswitchTimer = nil
        killswitchEndsAt = nil
    }

    // MARK: - History & bookmarks

    private func addToHistory(_ place: DriftPlace) {
        history.removeAll { abs($0.latitude - place.latitude) < 0.00001 && abs($0.longitude - place.longitude) < 0.00001 }
        var entry = place
        entry.id = UUID()
        entry.date = Date()
        history.insert(entry, at: 0)
        if history.count > 30 { history.removeLast(history.count - 30) }
        Self.save(history, Keys.history)
    }

    func clearHistory() {
        history = []
        Self.save(history, Keys.history)
    }

    func isBookmarked(_ place: DriftPlace) -> Bool {
        bookmarks.contains { abs($0.latitude - place.latitude) < 0.00001 && abs($0.longitude - place.longitude) < 0.00001 }
    }

    func toggleBookmark(_ place: DriftPlace) {
        if isBookmarked(place) {
            bookmarks.removeAll { abs($0.latitude - place.latitude) < 0.00001 && abs($0.longitude - place.longitude) < 0.00001 }
        } else {
            var entry = place
            entry.id = UUID()
            bookmarks.insert(entry, at: 0)
        }
        Self.save(bookmarks, Keys.bookmarks)
    }

    func renameBookmark(_ place: DriftPlace, to name: String) {
        guard let index = bookmarks.firstIndex(where: { $0.id == place.id }) else { return }
        bookmarks[index].name = name
        Self.save(bookmarks, Keys.bookmarks)
    }

    func deleteBookmarks(at offsets: IndexSet) {
        bookmarks.remove(atOffsets: offsets)
        Self.save(bookmarks, Keys.bookmarks)
    }

    // MARK: - Helpers

    private func beginBackgroundTask() {
        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask { [weak self] in
            Task { @MainActor in self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTaskID != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskID)
        backgroundTaskID = .invalid
    }

    private static func load(_ key: String) -> [DriftPlace] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let places = try? JSONDecoder().decode([DriftPlace].self, from: data) else { return [] }
        return places
    }

    private static func save(_ places: [DriftPlace], _ key: String) {
        if let data = try? JSONEncoder().encode(places) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func explain(_ code: Int32) -> String {
        switch code {
        case 1:
            return "The connection address is invalid. Open Setup → Advanced and reset the device IP to 10.7.0.1."
        case 2:
            return "Your pairing file couldn't be read. Re-import it from the Setup tab."
        case 3:
            return "Couldn't reach your iPhone. Make sure LocalDevVPN is turned on (Setup tab → Turn on VPN), then try again."
        case 9, 10:
            return "The developer image isn't ready yet. Keep the app open for a minute while it finishes setting up, and check that Developer Mode is on."
        case 11:
            return "iPhone refused the new location. Try again in a few seconds."
        default:
            return "Something went wrong (code \(code)). Check the Setup tab, then try again."
        }
    }
}

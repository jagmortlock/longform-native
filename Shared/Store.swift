import Foundation
import SwiftUI
import WatchConnectivity
import UserNotifications
#if os(watchOS)
import WatchKit
#else
import UIKit
#endif

private struct Ledger: Codable {
    var events: [WorkoutEvent] = []
    var queued: Set<String> = []
}
@MainActor
final class TrainingStore: NSObject, ObservableObject {
    @Published private(set) var workouts: [Workout] = []
    @Published var error: String?
    @Published private(set) var syncStatus = "Local storage"
    @Published private(set) var restEnd: Date?
    @Published private(set) var restLabel = "Rest"
    let plan = Programme.shared
    private var ledger = Ledger()
    private var storageURL: URL?
    private var writable = true
    private var lastEventDate = Date.distantPast
    private let wc = WCSession.isSupported() ? WCSession.default : nil
    var active: Workout? { workouts.first { $0.status == "draft" } }
    var nextWeek: Int {
        for n in 1...8 where Set(workouts.filter { $0.week == n && $0.status == "complete" }.map(\.day)).count < 4 { return n }
        return 8
    }
    override init() {
        super.init()
        do {
            let dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("Longform", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent("events-v1.json"); storageURL = url
            if FileManager.default.fileExists(atPath: url.path) {
                ledger = try JSONDecoder().decode(Ledger.self, from: Data(contentsOf: url))
            }
            workouts = replay(ledger.events)
            updateClock(ledger.events)
        } catch {
            writable = false; self.error = "Could not read workout storage. No existing data will be overwritten. \(error.localizedDescription)"
        }
        let saved = UserDefaults.standard.double(forKey: "restEnd")
        if saved > Date().timeIntervalSince1970 { restEnd = Date(timeIntervalSince1970: saved) }
        restLabel = UserDefaults.standard.string(forKey: "restLabel") ?? "Rest"
        wc?.delegate = self
        wc?.activate()
    }
    private func updateClock(_ events: [WorkoutEvent]) {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let latest = events.compactMap({ f.date(from: $0.time) }).max() {
            lastEventDate = max(lastEventDate, latest)
        }
    }
    private func commit(_ next: Ledger) -> Bool {
        guard writable, let url = storageURL else { error = "Workout storage unavailable."; return false }
        do {
            try JSONEncoder().encode(next).write(to: url, options: [.atomic])
            ledger = next; workouts = replay(next.events); updateClock(next.events); return true
        } catch { self.error = "Unable to save. No changes applied: \(error.localizedDescription)"; return false }
    }
    private func add(_ event: WorkoutEvent) {
        var next = ledger, e = event
        if e.kind != "baseline" {
            let date = max(Date(), lastEventDate.addingTimeInterval(0.002))
            lastEventDate = date
            let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            e.time = f.string(from: date)
        }
        next.events.append(e)
        if commit(next) { flush() }
    }
    func workout(_ id: String) -> Workout? { workouts.first { $0.id == id } }
    func start(day: Day, week: Int) {
        guard active == nil else { error = "Resume your existing workout first."; return }
        add(.baseline(Workout(day: day, week: plan.week(week))))
    }
    func set(_ id: String, _ exercise: String, _ i: Int, _ field: String, _ value: String) {
        guard let w = workout(id), w.status == "draft", let log = w.logs[exercise], log.sets.indices.contains(i) else { return }
        if field == "done", value == "true", !log.sets[i].valid { error = "Enter a valid kg load, positive whole reps and valid RIR."; return }
        if field == "partials", !value.isEmpty {
            let max = w.week == 3 ? 3 : (w.week == 7 ? 5 : 0)
            guard let n = Int(value), (0...max).contains(n) else { error = "Partials exceed the current week’s prescription."; return }
        }
        add(.init(workoutID: id, kind: "set", exerciseID: exercise, index: i, field: field, value: field == "kg" ? value.replacingOccurrences(of: ",", with: ".") : value))
        if field == "done", value == "true", workout(id)?.logs[exercise]?.sets[i].done == true,
           let ex = plan.day(w.day)?.exercises.first(where: { $0.id == exercise }) {
            startRest(seconds: ex.isMyo(w.week) ? 20 : ex.rest, label: ex.isMyo(w.week) ? "Myo rest" : "Set rest")
        }
    }
    func cluster(_ id: String, _ exercise: String, _ i: Int, _ value: String) {
        guard let w = workout(id), w.status == "draft", let log = w.logs[exercise], log.clusters.indices.contains(i) else { return }
        guard value.isEmpty || (Int(value).map { (0...99).contains($0) } ?? false) else { error = "Use a whole number of reps (0–99)."; return }
        add(.init(workoutID: id, kind: "cluster", exerciseID: exercise, index: i, value: value))
    }
    func feedback(_ id: String, _ exercise: String, _ field: String, _ value: String) {
        guard workout(id)?.status == "draft" else { return }
        add(.init(workoutID: id, kind: "feedback", exerciseID: exercise, field: field, value: value))
    }
    func notes(_ id: String, value: String) {
        guard workout(id)?.status == "draft" else { return }
        add(.init(workoutID: id, kind: "notes", value: value))
    }
    func finish(_ id: String) {
        guard let w = workout(id), w.status == "draft", w.loggedSets > 0 else { error = "Log at least one work set."; return }
        guard w.isValid(plan) else { error = "Review invalid entries before finishing."; return }
        add(.init(workoutID: id, kind: "finish")); stopRest()
    }
    func importWorkouts(_ data: Data) throws -> Int {
        let decoder = JSONDecoder()
        let records = try decoder.decode([Workout].self, from: data)
        guard records.allSatisfy({ $0.isValid(plan) }) else {
            throw NSError(domain: "Longform", code: 1, userInfo: [NSLocalizedDescriptionKey: "The file contains an invalid or incompatible workout. Nothing was changed."])
        }
        var next = ledger, count = 0
        for r in records.sorted(by: { $0.updatedAt < $1.updatedAt }) {
            if replay(next.events).contains(where: { $0.id == r.id && $0.updatedAt >= r.updatedAt }) { continue }
            next.events.append(.baseline(r)); count += 1
        }
        guard commit(next) else { throw NSError(domain: "Longform", code: 2, userInfo: [NSLocalizedDescriptionKey: "Import could not be saved."]) }
        flush(); return count
    }
    func previous(_ ex: String, day: String, variant: String, excluding: String) -> SetLog? {
        workouts.filter { $0.id != excluding && $0.status == "complete" && $0.day == day }
            .compactMap { w -> SetLog? in
                guard let l = w.logs[ex], l.variant == variant, l.skipped != true else { return nil }
                return l.sets.last(where: \.done)
            }.first
    }
    func startRest(seconds: Int, label: String) {
        restEnd = Date().addingTimeInterval(Double(seconds)); restLabel = label
        UserDefaults.standard.set(restEnd!.timeIntervalSince1970, forKey: "restEnd")
        UserDefaults.standard.set(label, forKey: "restLabel")
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["longform-rest"])
        let content = UNMutableNotificationContent(); content.title = "Rest complete"; content.body = label + " — ready for your next set."; content.sound = .default
        let request = UNNotificationRequest(identifier: "longform-rest", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(max(1, seconds)), repeats: false))
        center.add(request) { _ in }
    }
    func allowAlerts() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }
    func stopRest() {
        restEnd = nil; UserDefaults.standard.removeObject(forKey: "restEnd")
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["longform-rest"])
    }
    func restFinished() {
        guard let end = restEnd, end <= Date() else { return }
        #if os(watchOS)
        WKInterfaceDevice.current().play(.notification)
        #else
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
        stopRest()
    }
    func syncAll() {
        var next = ledger; next.queued.removeAll()
        if commit(next) { flush() }
    }
    private func flush() {
        guard let wc = wc, wc.activationState == .activated else { syncStatus = "Saved locally · awaiting pairing"; return }
        #if os(iOS)
        guard wc.isPaired && wc.isWatchAppInstalled else { syncStatus = "Saved locally · watch not installed"; return }
        #endif
        var next = ledger
        let pending = next.events.filter { !next.queued.contains($0.id) }
        for e in pending {
            guard let data = try? JSONEncoder().encode(e) else { continue }
            let payload: [String: Any] = ["event": data]
            wc.transferUserInfo(payload)
            if wc.isReachable { wc.sendMessage(payload, replyHandler: nil, errorHandler: nil) }
            next.queued.insert(e.id)
        }
        if !pending.isEmpty { _ = commit(next) }
        syncStatus = wc.outstandingUserInfoTransfers.isEmpty ? "Paired · local data saved" : "Sync queued · local data saved"
    }
    private func receive(_ data: Data) {
        guard let event = try? JSONDecoder().decode(WorkoutEvent.self, from: data),
              validTimestamp(event.time), !ledger.events.contains(where: { $0.id == event.id }) else { return }
        if event.kind == "baseline", event.snapshot?.isValid(plan) != true { return }
        var next = ledger; next.events.append(event); next.queued.insert(event.id)
        if commit(next) { syncStatus = "Received workout changes" }
    }
}
extension TrainingStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.flush() }
    }
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        if let data = userInfo["event"] as? Data { Task { @MainActor in self.receive(data) } }
    }
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        if let data = message["event"] as? Data { Task { @MainActor in self.receive(data) } }
    }
    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.flush() }
    }
    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        let data = userInfoTransfer.userInfo["event"] as? Data
        let failed = error != nil
        Task { @MainActor in
            if failed, let data, let event = try? JSONDecoder().decode(WorkoutEvent.self, from: data) {
                var next = self.ledger; next.queued.remove(event.id)
                _ = self.commit(next)
                self.syncStatus = "Sync failed · use Sync all to retry"
            } else { self.syncStatus = "Workout changes transferred" }
        }
    }
    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { Task { @MainActor in self.flush() } }
    #endif
}

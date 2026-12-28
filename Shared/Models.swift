import Foundation

struct Exercise: Codable, Identifiable {
    let id: String, name: String, muscle: String
    let sets: Int, range: [Int], tempo: String, rest: Int, rir: String, cue: String
    let myo: Bool?, side: Bool?, options: [String]?
    func isMyo(_ week: Int) -> Bool { myo == true && week != 8 }
    func count(_ week: Week) -> Int { isMyo(week.week) ? 1 : max(1, Int((Double(sets) * week.volume).rounded())) }
    func prescription(_ week: Week) -> String {
        isMyo(week.week) ? "12–20 + \(week.range) × 4–5" : "\(count(week)) × \(range[0])–\(range[1])" + (side == true ? " / side" : "")
    }
}
struct Day: Codable, Identifiable {
    let id: String, name: String, weekday: String, focus: String, exercises: [Exercise]
}
struct Week: Codable, Identifiable {
    var id: Int { week }
    let week: Int, name: String, goal: String, rir: String, clusters: Int, range: String, volume: Double, partials: Bool
}
struct ExtraDemo: Codable {
    let video: String, channel: String, title: String
    let start: Int?
    var url: URL? { videoURL(video, start: start) }
}
struct FormDemo: Codable {
    let title: String, video: String, channel: String, setup: String, stretch: String, finish: String, avoid: String
    let start: Int?, extra: ExtraDemo?
    var url: URL? { videoURL(video, start: start) }
}
func videoURL(_ id: String, start: Int?) -> URL? {
    var c = URLComponents(string: "https://www.youtube.com/watch")
    c?.queryItems = [URLQueryItem(name: "v", value: id)] + (start.map { [URLQueryItem(name: "t", value: "\($0)s")] } ?? [])
    return c?.url
}
struct Programme: Codable {
    let days: [Day], weeks: [Week], formDemos: [String: FormDemo]
    static let shared: Programme = {
        guard let url = Bundle.main.url(forResource: "programme", withExtension: "json"),
              let data = try? Data(contentsOf: url), let plan = try? JSONDecoder().decode(Programme.self, from: data)
        else { fatalError("Bundled programme missing or invalid") }
        return plan
    }()
    func day(_ id: String) -> Day? { days.first { $0.id == id } }
    func week(_ n: Int) -> Week { weeks[min(max(n, 1), weeks.count) - 1] }
    func form(_ ex: Exercise, variant: String) -> FormDemo? {
        if ex.id == "chest-press", variant == "Deficit push-up" { return formDemos["deficit-pushup"] }
        if ex.id == "hip-extension", variant == "DB Romanian deadlift" { return formDemos["db-rdl"] }
        return formDemos[ex.id]
    }
}
struct SetLog: Codable, Equatable {
    var kg = "", reps = "", rir = "", partials = "", done = false
    var valid: Bool {
        guard let k = Double(kg), k.isFinite, k >= 0, let r = Int(reps), r > 0 else { return false }
        return (rir.isEmpty || (Int(rir).map { (0...10).contains($0) } ?? false)) &&
        (partials.isEmpty || (Int(partials).map { (0...5).contains($0) } ?? false))
    }
}
struct ExLog: Codable, Equatable {
    var sets: [SetLog], clusters: [String]
    var rom = "", stretch = "", discomfort = "", notes = "", variant: String
    var skipped: Bool? = nil
    init(exercise: Exercise, week: Week) {
        sets = Array(repeating: SetLog(), count: exercise.count(week))
        clusters = Array(repeating: "", count: exercise.isMyo(week.week) ? week.clusters : 0)
        variant = exercise.options?.first ?? exercise.name
    }
    var finished: Bool { skipped == true || (!sets.isEmpty && sets.allSatisfy { $0.done } && (clusters.isEmpty || clusters.contains { (Int($0) ?? 0) > 0 })) }
}
struct Workout: Codable, Identifiable, Equatable {
    var id: String, week: Int, day: String, date: String, status: String
    var logs: [String: ExLog], notes: String, createdAt: String, updatedAt: String
    var completedAt: String?
    init(day: Day, week: Week) {
        id = UUID().uuidString.lowercased(); self.week = week.week; self.day = day.id
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        date = f.string(from: Date()); status = "draft"
        logs = Dictionary(uniqueKeysWithValues: day.exercises.map { ($0.id, ExLog(exercise: $0, week: week)) })
        notes = ""; createdAt = timestamp(); updatedAt = createdAt
    }
    var loggedSets: Int { logs.values.filter { $0.skipped != true }.reduce(0) { $0 + $1.sets.filter(\.done).count } }
    var finishedExercises: Int { logs.values.filter(\.finished).count }
    var reps: Int {
        logs.values.filter { $0.skipped != true }.reduce(0) { total, log in
            let work = log.sets.filter(\.done)
            return total + work.reduce(0) { $0 + (Int($1.reps) ?? 0) } + (work.isEmpty ? 0 : log.clusters.reduce(0) { $0 + (Int($1) ?? 0) })
        }
    }
    func isValid(_ programme: Programme) -> Bool {
        guard (1...8).contains(week), let d = programme.day(day), ["draft", "complete"].contains(status),
              !id.isEmpty, id.count <= 100, date.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil,
              validTimestamp(updatedAt), validTimestamp(createdAt) else { return false }
        return d.exercises.allSatisfy { ex in
            guard let log = logs[ex.id], log.sets.count == ex.count(programme.week(week)),
                log.clusters.count == (ex.isMyo(week) ? programme.week(week).clusters : 0),
                ex.options.map({ $0.contains(log.variant) }) ?? (log.variant == ex.name) else { return false }
            return log.sets.allSatisfy { !$0.done || $0.valid } &&
                log.clusters.allSatisfy { $0.isEmpty || (Int($0).map { (0...99).contains($0) } ?? false) }
        }
    }
}
func timestamp() -> String {
    let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: Date())
}
func validTimestamp(_ value: String) -> Bool {
    let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if f.date(from: value) != nil { return true }
    f.formatOptions = [.withInternetDateTime]; return f.date(from: value) != nil
}

// Append-only, deduplicated change log. Separate fields merge across devices.
// Same-field concurrent edits resolve by timestamp then event ID.
struct WorkoutEvent: Codable, Identifiable {
    var id = UUID().uuidString
    var time = timestamp()
    let workoutID: String, kind: String
    var exerciseID: String? = nil, index: Int? = nil, field: String? = nil, value: String? = nil
    var snapshot: Workout? = nil
    init(workoutID: String, kind: String, exerciseID: String? = nil, index: Int? = nil, field: String? = nil, value: String? = nil, snapshot: Workout? = nil) {
        self.workoutID = workoutID; self.kind = kind; self.exerciseID = exerciseID; self.index = index
        self.field = field; self.value = value; self.snapshot = snapshot
    }
    static func baseline(_ workout: Workout) -> WorkoutEvent {
        var e = WorkoutEvent(workoutID: workout.id, kind: "baseline", snapshot: workout)
        e.time = workout.updatedAt; return e
    }
    func apply(to records: inout [String: Workout]) {
        if kind == "baseline", let s = snapshot, s.id == workoutID {
            records[workoutID] = s; return
        }
        guard var w = records[workoutID] else { return }
        if kind == "finish" {
            w.status = "complete"; w.completedAt = time
        } else if kind == "notes" {
            w.notes = value ?? ""
        } else if let ex = exerciseID, var log = w.logs[ex] {
            let v = value ?? ""
            switch kind {
            case "set":
                guard let i = index, log.sets.indices.contains(i) else { return }
                switch field {
                case "kg": log.sets[i].kg = v; log.sets[i].done = false
                case "reps": log.sets[i].reps = v; log.sets[i].done = false
                case "rir": log.sets[i].rir = v; log.sets[i].done = false
                case "partials": log.sets[i].partials = v; log.sets[i].done = false
                case "done": log.sets[i].done = v == "true" && log.sets[i].valid
                default: return
                }
            case "cluster":
                guard let i = index, log.clusters.indices.contains(i) else { return }
                log.clusters[i] = v
            case "feedback":
                switch field {
                case "rom": log.rom = v
                case "stretch": log.stretch = v
                case "discomfort": log.discomfort = v
                case "notes": log.notes = v
                case "variant": log.variant = v
                case "skipped": log.skipped = v == "true"
                default: return
                }
            default: return
            }
            w.logs[ex] = log
        } else { return }
        w.updatedAt = time; records[workoutID] = w
    }
}
func replay(_ events: [WorkoutEvent]) -> [Workout] {
    var records: [String: Workout] = [:], seen = Set<String>()
    for e in events.sorted(by: {
        if $0.time != $1.time { return $0.time < $1.time }
        if ($0.kind == "baseline") != ($1.kind == "baseline") { return $0.kind == "baseline" }
        return $0.id < $1.id
    }) where seen.insert(e.id).inserted {
        e.apply(to: &records)
    }
    return records.values.sorted { ($0.date, $0.updatedAt) > ($1.date, $1.updatedAt) }
}

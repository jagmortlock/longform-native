import SwiftUI
import UniformTypeIdentifiers
import Charts

@main @MainActor
struct LongformPhone: App {
    @StateObject private var store = TrainingStore()
    var body: some Scene {
        WindowGroup { PhoneHome(store: store).preferredColorScheme(.dark).tint(neonPurple) }
    }
}
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data = Data("[]".utf8)) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
struct PhoneHome: View {
    @ObservedObject var store: TrainingStore
    @State private var week = 1
    @State private var tab = 0
    @State private var importing = false
    @State private var exporting = false
    @State private var info: String?
    @State private var backup = BackupDocument()
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("LONGFORM").font(.system(size: 36, weight: .heavy, design: .monospaced)).foregroundStyle(LinearGradient(colors: [neonPurple, neonBlue], startPoint: .leading, endPoint: .trailing))
                        Text("TRAINING LOG").font(.caption.weight(.semibold)).tracking(4).foregroundStyle(neonBlue)
                        let complete = store.workouts.filter { $0.week == week && $0.status == "complete" }
                        let count = Set(complete.map(\.day)).count
                        VStack(alignment: .leading, spacing: 10) {
                            HStack { Text("WEEK \(week) / 8").font(.caption.bold()).foregroundStyle(neonPurple); Spacer(); Text("\(count) / 4 sessions").font(.caption) }
                            Text(store.plan.week(week).name).font(.largeTitle.bold())
                            ProgressView(value: Double(count), total: 4).tint(neonBlue)
                            Text(store.plan.week(week).goal).foregroundStyle(.secondary)
                            Picker("Training week", selection: $week) { ForEach(store.plan.weeks) { w in Text("Week \(w.week)").tag(w.week) } }.pickerStyle(.menu)
                        }.padding(18).background(neonPurple.opacity(0.11), in: RoundedRectangle(cornerRadius: 20))
                        if let workout = store.active {
                            Button { tab = 1 } label: { Label("Resume \(store.plan.day(workout.day)?.name ?? "workout")", systemImage: "play.fill").frame(maxWidth: .infinity) }
                                .buttonStyle(.borderedProminent)
                        }
                        ForEach(store.plan.days) { day in
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(day.name).font(.title3.bold())
                                    Spacer()
                                    Text(day.weekday.uppercased()).font(.caption2.bold()).foregroundStyle(neonBlue)
                                }
                                Text(day.focus).foregroundStyle(.secondary)
                                Text("\(day.exercises.count) exercises").font(.caption)
                                HStack {
                                    NavigationLink("View plan") { DayPlan(store: store, day: day, week: week) }.buttonStyle(.bordered)
                                    Spacer()
                                    if complete.contains(where: { $0.day == day.id }) { Image(systemName: "checkmark.circle.fill").foregroundStyle(neonBlue) }
                                    Button("Start") { store.start(day: day, week: week); if store.active != nil { tab = 1 } }
                                        .buttonStyle(.borderedProminent).disabled(store.active != nil)
                                }
                            }.padding(16).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
                        }
                        Text(store.syncStatus).font(.caption).foregroundStyle(.secondary)
                    }.padding()
                }.background(night).navigationTitle("Today").navigationBarTitleDisplayMode(.inline)
            }.tabItem { Label("Today", systemImage: "square.grid.2x2") }.tag(0)
            NavigationStack {
                if let w = store.active { PhoneWorkout(store: store, workoutID: w.id) }
                else { ContentUnavailableView("No active workout", systemImage: "dumbbell", description: Text("Start a training day on the Today tab or your watch.")) }
            }.tabItem { Label("Workout", systemImage: "dumbbell") }.tag(1)
            NavigationStack { HistoryScreen(store: store) }.tabItem { Label("History", systemImage: "chart.xyaxis.line") }.tag(2)
            NavigationStack {
                List {
                    Section("Training data") {
                        Button("Import website history") { importing = true }
                        Button("Export workout backup") {
                            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                            do { backup = BackupDocument(data: try encoder.encode(store.workouts)); exporting = true }
                            catch { store.error = error.localizedDescription }
                        }
                        Text("Export JSON from the website’s History tab, then import here. Native and web logs are not automatically synced.").font(.caption).foregroundStyle(.secondary)
                    }
                    Section("Apple Watch") {
                        Text(store.syncStatus)
                        Button("Sync all workout changes") { store.syncAll() }
                        Button("Enable rest alerts") { store.allowAlerts() }
                        Text("Changes are saved locally and queued for the paired watch. Separate fields merge; concurrent edits to the same field use the latest timestamp.").font(.caption).foregroundStyle(.secondary)
                    }
                }.navigationTitle("Settings")
            }.tabItem { Label("Settings", systemImage: "gearshape") }.tag(3)
        }
        .onAppear { week = store.nextWeek }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get(); let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
                let count = try store.importWorkouts(Data(contentsOf: url)); info = "Imported \(count) new or newer workout(s)."; week = store.nextWeek
            } catch { store.error = error.localizedDescription }
        }
        .fileExporter(isPresented: $exporting, document: backup, contentType: .json, defaultFilename: "longform-workouts") { result in
            if case .failure(let e) = result { store.error = e.localizedDescription }
        }
        .alert("Longform", isPresented: Binding(get: { store.error != nil || info != nil }, set: { if !$0 { store.error = nil; info = nil } })) {
            Button("OK") { store.error = nil; info = nil }
        } message: { Text(store.error ?? info ?? "") }
    }
}
struct DayPlan: View {
    @ObservedObject var store: TrainingStore
    let day: Day, week: Int
    var body: some View {
        List {
            Section(store.plan.week(week).rir) {
                ForEach(day.exercises) { ex in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(ex.name).font(.headline)
                        Text(ex.prescription(store.plan.week(week)) + " · Tempo " + ex.tempo).foregroundStyle(neonPurple).font(.caption.bold())
                        Text(ex.cue).font(.caption)
                        if let options = ex.options {
                            ForEach(options, id: \.self) { variant in
                                Text(variant).font(.caption.bold())
                                StretchGuide(ex: ex, variant: variant)
                            }
                        } else { StretchGuide(ex: ex, variant: ex.name) }
                    }.padding(.vertical, 5)
                }
            }
        }.navigationTitle(day.name)
    }
}
struct PhoneWorkout: View {
    @ObservedObject var store: TrainingStore
    let workoutID: String
    @State private var confirm = false
    var body: some View {
        if let w = store.workout(workoutID), let day = store.plan.day(w.day) {
            List {
                Section {
                    HStack { Text("Week \(w.week)").foregroundStyle(neonPurple); Spacer(); Text("\(w.finishedExercises)/\(day.exercises.count) exercises") }
                    ProgressView(value: Double(w.finishedExercises), total: Double(day.exercises.count)).tint(neonBlue)
                    RestCard(store: store)
                }
                Section("Exercises") {
                    ForEach(day.exercises) { ex in
                        NavigationLink {
                            PhoneExercise(store: store, workoutID: w.id, ex: ex)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(ex.name).font(.headline)
                                    Text(ex.prescription(store.plan.week(w.week)) + " · " + ex.muscle).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if w.logs[ex.id]?.finished == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(neonBlue) }
                            }
                        }
                    }
                }
                Section("Workout notes") {
                    TextField("Recovery, sleep, or technique", text: Binding(get: { store.workout(workoutID)?.notes ?? "" }, set: { store.notes(workoutID, value: $0) }), axis: .vertical)
                }
                Button("Finish workout") { confirm = true }.foregroundStyle(neonBlue).disabled(w.loggedSets == 0)
            }.navigationTitle(day.name).confirmationDialog("Save as completed?", isPresented: $confirm) {
                Button("Finish workout") { store.finish(workoutID) }
            } message: { Text(w.finishedExercises < day.exercises.count ? "Some exercises are unfinished. Your logged sets will still be saved." : "Your workout will be saved in history.") }
        }
    }
}
struct PhoneExercise: View {
    @ObservedObject var store: TrainingStore
    let workoutID: String, ex: Exercise
    func binding(_ i: Int, _ field: String) -> Binding<String> {
        Binding(get: {
            guard let s = store.workout(workoutID)?.logs[ex.id]?.sets[i] else { return "" }
            switch field { case "kg": return s.kg; case "reps": return s.reps; case "rir": return s.rir; default: return s.partials }
        }, set: { store.set(workoutID, ex.id, i, field, $0) })
    }
    func feedback(_ field: String) -> Binding<String> {
        Binding(get: {
            guard let l = store.workout(workoutID)?.logs[ex.id] else { return "" }
            switch field { case "rom": return l.rom; case "stretch": return l.stretch; case "discomfort": return l.discomfort; case "variant": return l.variant; default: return l.notes }
        }, set: { store.feedback(workoutID, ex.id, field, $0) })
    }
    var body: some View {
        if let w = store.workout(workoutID), let l = w.logs[ex.id] {
            List {
                Section {
                    Text(ex.prescription(store.plan.week(w.week))).font(.title2.bold()).foregroundStyle(neonPurple)
                    Text("Tempo \(ex.tempo) · \(ex.rest)s").font(.caption).foregroundStyle(neonBlue)
                    Text(ex.cue).font(.callout)
                    if let variants = ex.options {
                        Picker("Variant", selection: feedback("variant")) { ForEach(variants, id: \.self) { Text($0).tag($0) } }
                            .disabled(l.sets.contains(where: \.done))
                    }
                    StretchGuide(ex: ex, variant: l.variant)
                    if let last = store.previous(ex.id, day: w.day, variant: l.variant, excluding: w.id) {
                        Text("Last session: \(last.kg) kg × \(last.reps)").font(.caption).foregroundStyle(neonBlue)
                    }
                    RestCard(store: store)
                }
                if l.skipped != true {
                    ForEach(l.sets.indices, id: \.self) { i in
                        Section(ex.isMyo(w.week) ? "Activation set" : "Set \(i+1)") {
                            HStack {
                                TextField("kg", text: binding(i, "kg")).keyboardType(.decimalPad)
                                TextField("Reps", text: binding(i, "reps")).keyboardType(.numberPad)
                                TextField("RIR", text: binding(i, "rir")).keyboardType(.numberPad)
                            }.textFieldStyle(.roundedBorder)
                            if store.plan.week(w.week).partials && !ex.isMyo(w.week) && i == l.sets.count - 1 && ex.sets <= 2 && ex.rest <= 90 {
                                TextField("Optional lengthened partials", text: binding(i, "partials")).keyboardType(.numberPad)
                            }
                            Button(l.sets[i].done ? "Logged ✓ · Undo" : "Log set") { store.set(w.id, ex.id, i, "done", l.sets[i].done ? "false" : "true") }.foregroundStyle(neonBlue)
                        }
                    }
                    if !l.clusters.isEmpty {
                        Section("Myo-rep mini-sets") {
                            Text("Same load · 4–5 clean reps · 15–20s rest. Stop if form deteriorates or fewer than 4 clean reps.").font(.caption)
                            ForEach(l.clusters.indices, id: \.self) { i in
                                HStack {
                                    Text("Cluster \(i+1)")
                                    TextField("Reps", text: Binding(get: { store.workout(w.id)?.logs[ex.id]?.clusters[i] ?? "" }, set: { store.cluster(w.id, ex.id, i, $0) })).keyboardType(.numberPad)
                                    Button("20s") { store.startRest(seconds: 20, label: "Myo rest") }.buttonStyle(.bordered)
                                        .disabled((Int(l.clusters[i]) ?? 0) < 1)
                                }
                            }
                        }
                    }
                }
                Section("Technique") {
                    Picker("ROM quality", selection: feedback("rom")) { Text("Not rated").tag(""); ForEach(1...5, id: \.self) { Text("\($0)/5").tag(String($0)) } }
                    Picker("Stretch sensation", selection: feedback("stretch")) { Text("Not rated").tag(""); ForEach(1...5, id: \.self) { Text("\($0)/5").tag(String($0)) } }
                    Picker("Joint discomfort", selection: feedback("discomfort")) { Text("Not rated").tag(""); ForEach(0...10, id: \.self) { Text("\($0)/10").tag(String($0)) } }
                    TextField("Notes", text: feedback("notes"), axis: .vertical)
                    Text("Do not force range or train through joint pain.").font(.caption).foregroundStyle(.secondary)
                }
                Button(l.skipped == true ? "Restore exercise" : "Skip exercise") { store.feedback(w.id, ex.id, "skipped", l.skipped == true ? "false" : "true") }
            }.navigationTitle(ex.name).disabled(w.status != "draft")
        }
    }
}
struct HistoryScreen: View {
    @ObservedObject var store: TrainingStore
    @State private var exercise = "incline-press"
    var completed: [Workout] { store.workouts.filter { $0.status == "complete" } }
    var exercises: [Exercise] {
        var seen: Set<String> = []
        return store.plan.days.flatMap(\.exercises).filter { seen.insert($0.id).inserted }
    }
    var body: some View {
        List {
            Section("Progress") {
                Picker("Exercise", selection: $exercise) { ForEach(exercises) { Text($0.name).tag($0.id) } }
                let points = completed.reversed().compactMap { w -> (String, Double)? in
                    guard let log = w.logs[exercise], log.skipped != true, let best = log.sets.filter(\.done).compactMap({ Double($0.kg) }).max() else { return nil }
                    return (w.date, best)
                }
                if points.isEmpty { Text("No completed sets yet.").foregroundStyle(.secondary) }
                else {
                    Chart(Array(points.enumerated()), id: \.offset) { item in
                        BarMark(x: .value("Session", item.offset + 1), y: .value("kg", item.element.1)).foregroundStyle(neonPurple)
                    }.frame(height: 150)
                    Text("Top recorded kg per session. Compare matching variants and range of motion.").font(.caption)
                }
            }
            Section("Completed workouts") {
                ForEach(completed) { w in
                    NavigationLink {
                        List {
                            ForEach(store.plan.day(w.day)?.exercises ?? []) { ex in
                                if let log = w.logs[ex.id] {
                                    Section(log.variant) {
                                        ForEach(Array(log.sets.enumerated()), id: \.offset) { row in
                                            Text("Set \(row.offset+1): \(row.element.kg) kg × \(row.element.reps) · RIR \(row.element.rir)\(row.element.done ? " ✓" : "")")
                                        }
                                        if !log.clusters.isEmpty { Text("Clusters: " + log.clusters.joined(separator: " / ")) }
                                        if !log.notes.isEmpty { Text(log.notes) }
                                    }
                                }
                            }
                            Text(w.notes)
                        }.navigationTitle(w.date)
                    } label: {
                        VStack(alignment: .leading) {
                            Text((store.plan.day(w.day)?.name ?? w.day) + " · Week \(w.week)").font(.headline)
                            Text("\(w.date) · \(w.loggedSets) sets · \(w.reps) reps").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.navigationTitle("History")
    }
}

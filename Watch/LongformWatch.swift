import SwiftUI

@main @MainActor
struct LongformWatch: App {
    @StateObject private var store = TrainingStore()
    var body: some Scene {
        WindowGroup { WatchHome(store: store).tint(neonPurple).preferredColorScheme(.dark) }
    }
}
struct WatchHome: View {
    @ObservedObject var store: TrainingStore
    @State private var week = 1
    var body: some View {
        NavigationStack {
            List {
                RestCard(store: store)
                if let active = store.active {
                    NavigationLink {
                        WatchWorkout(store: store, id: active.id)
                    } label: {
                        VStack(alignment: .leading) {
                            Label("Resume", systemImage: "play.fill").foregroundStyle(neonBlue)
                            Text(store.plan.day(active.day)?.name ?? "Workout").font(.headline)
                            Text("\(active.finishedExercises) exercises done").font(.caption2)
                        }
                    }
                } else {
                    Picker("Week", selection: $week) {
                        ForEach(store.plan.weeks) { Text("\($0.week) · \($0.name)").tag($0.week) }
                    }
                    ForEach(store.plan.days) { day in
                        Button {
                            store.start(day: day, week: week)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(day.name).font(.headline).foregroundStyle(neonBlue)
                                Text(day.focus).font(.caption2)
                                Text(day.weekday).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let last = store.workouts.first(where: { $0.status == "complete" }) {
                    Text("Last: \(store.plan.day(last.day)?.name ?? last.day) · \(last.loggedSets) sets").font(.caption2)
                }
                Button("Enable rest alerts") { store.allowAlerts() }.font(.caption2)
                Button("Sync all") { store.syncAll() }.font(.caption2)
                Text(store.syncStatus).font(.caption2).foregroundStyle(.secondary)
            }.navigationTitle("LONGFORM")
        }.onAppear { week = store.nextWeek }
            .alert("Longform", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
                Button("OK") { store.error = nil }
            } message: { Text(store.error ?? "") }
    }
}
struct WatchWorkout: View {
    @ObservedObject var store: TrainingStore
    let id: String
    @State private var confirm = false
    var body: some View {
        if let w = store.workout(id), let day = store.plan.day(w.day), w.status == "draft" {
            List {
                RestCard(store: store)
                Text("W\(w.week) · \(w.finishedExercises)/\(day.exercises.count)").font(.caption).foregroundStyle(neonPurple)
                ProgressView(value: Double(w.finishedExercises), total: Double(day.exercises.count)).tint(neonBlue)
                ForEach(day.exercises) { ex in
                    NavigationLink {
                        WatchExercise(store: store, id: id, ex: ex)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(ex.name).font(.headline)
                                if w.logs[ex.id]?.finished == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(neonBlue) }
                            }
                            Text(ex.prescription(store.plan.week(w.week))).font(.caption2).foregroundStyle(neonPurple)
                        }
                    }
                }
                Button("Finish") { confirm = true }.tint(neonBlue).disabled(w.loggedSets == 0)
            }.navigationTitle(day.name)
                .confirmationDialog("Finish workout?", isPresented: $confirm) {
                    Button("Save completed") { store.finish(id) }
                } message: { Text("Any unfinished exercises will remain unlogged.") }
        } else {
            VStack { Image(systemName: "checkmark.circle.fill").foregroundStyle(neonBlue); Text("Workout saved").font(.headline) }
        }
    }
}
struct WatchExercise: View {
    @ObservedObject var store: TrainingStore
    let id: String, ex: Exercise
    @State private var setIndex = 0
    @State private var clusterIndex = 0
    var body: some View {
        if let w = store.workout(id), let log = w.logs[ex.id], w.status == "draft" {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ex.name).font(.headline).foregroundStyle(neonBlue)
                    Text(ex.prescription(store.plan.week(w.week))).font(.caption).foregroundStyle(neonPurple)
                    if let options = ex.options {
                        Picker("Variant", selection: Binding(get: { log.variant }, set: { store.feedback(id, ex.id, "variant", $0) })) {
                            ForEach(options, id: \.self) { Text($0).tag($0) }
                        }.disabled(log.sets.contains(where: \.done))
                    }
                    if let demo = store.plan.form(ex, variant: log.variant) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("STRETCH").font(.caption2.bold()).foregroundStyle(neonPurple)
                            Text(demo.stretch).font(.caption2)
                        }.padding(8).background(neonPurple.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }
                    RestCard(store: store)
                    if log.skipped == true {
                        Button("Restore exercise") { store.feedback(id, ex.id, "skipped", "false") }
                    } else if !log.sets.isEmpty {
                        let i = min(setIndex, log.sets.count - 1)
                        let set = log.sets[i]
                        if log.sets.count > 1 {
                            HStack {
                                Button { setIndex = max(0, i-1) } label: { Image(systemName: "chevron.left") }.disabled(i == 0)
                                Text("Set \(i+1)/\(log.sets.count)").font(.caption2).monospacedDigit()
                                Button { setIndex = min(log.sets.count-1, i+1) } label: { Image(systemName: "chevron.right") }.disabled(i == log.sets.count-1)
                            }.buttonStyle(.bordered)
                        } else { Text(ex.isMyo(w.week) ? "Activation" : "Set 1").font(.caption.bold()) }
                        if let prior = store.previous(ex.id, day: w.day, variant: log.variant, excluding: id) {
                            Button("Use last: \(prior.kg)kg × \(prior.reps)") {
                                store.set(id, ex.id, i, "kg", prior.kg)
                                store.set(id, ex.id, i, "reps", prior.reps)
                            }.font(.caption2).disabled(set.done)
                        }
                        adjust(label: "kg", value: set.kg, step: 2.5, max: 1000) { store.set(id, ex.id, i, "kg", $0) }.disabled(set.done)
                        adjust(label: "Reps", value: set.reps, step: 1, max: 100) { store.set(id, ex.id, i, "reps", $0) }.disabled(set.done)
                        adjust(label: "RIR", value: set.rir, step: 1, max: 10) { store.set(id, ex.id, i, "rir", $0) }.disabled(set.done)
                        Button {
                            store.set(id, ex.id, i, "done", set.done ? "false" : "true")
                            if !set.done, store.workout(id)?.logs[ex.id]?.sets[i].done == true, i+1 < log.sets.count { setIndex = i+1 }
                        } label: { Label(set.done ? "Undo set ✓" : "Log set", systemImage: "checkmark.circle").font(.headline) }
                        .buttonStyle(.borderedProminent).tint(neonPurple)
                        if !log.clusters.isEmpty && log.sets.first?.done == true {
                            let c = min(clusterIndex, log.clusters.count-1)
                            Divider()
                            Text("MYO \(c+1)/\(log.clusters.count)").font(.headline).foregroundStyle(neonBlue)
                            Text("4–5 clean reps. Stop if form fails.").font(.caption2)
                            adjust(label: "Reps", value: log.clusters[c], step: 1, max: 99) { store.cluster(id, ex.id, c, $0) }
                            Button("Log + 20s rest") {
                                if (Int(log.clusters[c]) ?? 0) > 0 {
                                    store.startRest(seconds: 20, label: "Myo rest")
                                    clusterIndex = min(c+1, log.clusters.count-1)
                                }
                            }.buttonStyle(.borderedProminent).tint(neonBlue).disabled((Int(log.clusters[c]) ?? 0) < 1)
                            HStack {
                                Button("Prev") { clusterIndex = max(0,c-1) }.disabled(c == 0)
                                Button("Next") { clusterIndex = min(log.clusters.count-1,c+1) }.disabled(c == log.clusters.count-1)
                            }.font(.caption2)
                        }
                        StretchGuide(ex: ex, variant: log.variant)
                        Button("Skip exercise") { store.feedback(id, ex.id, "skipped", "true") }.font(.caption2)
                    }
                }.padding(.horizontal, 4)
            }.navigationTitle("Log")
        }
    }
    func adjust(label: String, value: String, step: Double, max: Double, change: @escaping (String) -> Void) -> some View {
        VStack(spacing: 3) {
            HStack { Text(label).font(.caption2).foregroundStyle(.secondary); Spacer() }
            HStack(spacing: 4) {
                Button { change(format(Swift.max(0, (Double(value) ?? 0)-step))) } label: { Image(systemName: "minus") }
                Text(value.isEmpty ? "—" : value).font(.system(.title3, design: .monospaced).bold()).monospacedDigit().frame(maxWidth: .infinity)
                Button { change(format(Swift.min(max, (Double(value) ?? 0)+step))) } label: { Image(systemName: "plus") }
            }.buttonStyle(.bordered)
            // Text entry permits exact weights (e.g. 7.5 kg), with plus/minus as quick controls.
            TextField("Exact \(label.lowercased())", text: Binding(get: { value }, set: { change($0) })).font(.caption2)
        }
    }
    func format(_ n: Double) -> String { n.rounded() == n ? String(Int(n)) : String(n) }
}

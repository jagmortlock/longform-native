import Foundation
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fatalError(message) }
}
let data = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let programme = try JSONDecoder().decode(Programme.self, from: data)
check(programme.days.count == 4, "Four days")
check(programme.weeks.count == 8, "Eight weeks")
var instances = 0
for day in programme.days {
    for ex in day.exercises {
        for variant in ex.options ?? [ex.name] {
            check(programme.form(ex, variant: variant) != nil, "Missing form for \(variant)")
            instances += 1
        }
    }
    for week in programme.weeks {
        let w = Workout(day: day, week: week)
        check(w.isValid(programme), "New workout invalid")
        if week.week == 8 { check(w.logs.values.allSatisfy { $0.clusters.isEmpty }, "Deload no myo") }
        let decoded = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(w))
        check(decoded == w, "Round trip")
    }
}
check(instances == 29, "Expected all 29 exercise and variant instances")
var workout = Workout(day: programme.days[0], week: programme.weeks[0])
workout.createdAt = "2026-12-28T12:00:00.000Z"; workout.updatedAt = workout.createdAt
let baseline = WorkoutEvent.baseline(workout)
let ex = programme.days[0].exercises[0].id
var kg = WorkoutEvent(workoutID: workout.id, kind: "set", exerciseID: ex, index: 0, field: "kg", value: "22.5")
kg.time = "2026-12-28T12:00:01.000Z"
var reps = WorkoutEvent(workoutID: workout.id, kind: "set", exerciseID: ex, index: 0, field: "reps", value: "9")
reps.time = "2026-12-28T12:00:02.000Z"
var done = WorkoutEvent(workoutID: workout.id, kind: "set", exerciseID: ex, index: 0, field: "done", value: "true")
done.time = "2026-12-28T12:00:03.000Z"
var finish = WorkoutEvent(workoutID: workout.id, kind: "finish")
finish.time = "2026-12-28T12:00:04.000Z"
let merged = replay([done, reps, kg, baseline, kg, finish])
check(merged.count == 1 && merged[0].loggedSets == 1 && merged[0].reps == 9 && merged[0].status == "complete", "Replay, deduplication, merge")
let log = merged[0].logs[ex]!.sets[0]
check(log.kg == "22.5" && log.valid, "Concurrent distinct fields")
let exported = try JSONEncoder().encode(merged)
check(try! JSONDecoder().decode([Workout].self, from: exported) == merged, "Website-style export round trip")
print("PASS: programme, 29 form variants, all week/day draft models, export round trip and event replay")

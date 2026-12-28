import SwiftUI
let neonPurple = Color(red: 0.72, green: 0.38, blue: 1.0)
let neonBlue = Color(red: 0.26, green: 0.77, blue: 1.0)
let night = Color(red: 0.035, green: 0.035, blue: 0.09)

struct RestCard: View {
    @ObservedObject var store: TrainingStore
    var body: some View {
        if let end = store.restEnd {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let s = max(0, Int(ceil(end.timeIntervalSince(context.date))))
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.restLabel).font(.caption).foregroundStyle(neonBlue)
                        Text(String(format: "%d:%02d", s / 60, s % 60)).font(.system(.title2, design: .monospaced).bold()).monospacedDigit()
                    }
                    Spacer()
                    Button("Stop") { store.stopRest() }.font(.caption).buttonStyle(.bordered)
                }.padding(8)
                    .background(neonBlue.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                    .onChange(of: s) { _, new in if new == 0 { store.restFinished() } }
                    .onAppear { if s == 0 { store.restFinished() } }
            }
        }
    }
}
struct StretchGuide: View {
    let ex: Exercise
    let variant: String
    @State private var expanded = false
    var body: some View {
        if let guide = Programme.shared.form(ex, variant: variant) {
            VStack(alignment: .leading, spacing: 5) {
                Button {
                    expanded.toggle()
                } label: {
                    HStack {
                        Label("Form & stretch", systemImage: "figure.strengthtraining.traditional")
                        Spacer(minLength: 4)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    }.foregroundStyle(neonBlue)
                }.buttonStyle(.plain)
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                if expanded {
                #if os(iOS)
                if let url = guide.url {
                    Link(destination: url) {
                        ZStack(alignment: .bottomLeading) {
                            AsyncImage(url: URL(string: "https://i.ytimg.com/vi/\(guide.video)/hqdefault.jpg")) { result in
                                if let image = result.image { image.resizable().scaledToFill() }
                                else { RoundedRectangle(cornerRadius: 12).fill(neonPurple.opacity(0.12)) }
                            }
                            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                            Label("Watch demonstration", systemImage: "play.circle.fill").font(.headline).padding(14).foregroundStyle(.white)
                        }.frame(height: 170).clipped().clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    Text(guide.channel).foregroundStyle(.secondary).font(.caption)
                }
                #endif
                point("Setup", guide.setup)
                point("Lengthened position", guide.stretch, highlight: true)
                point("Complete the rep", guide.finish)
                point("Avoid", guide.avoid)
                #if os(iOS)
                if let extra = guide.extra, let url = extra.url { Link(extra.title, destination: url).font(.caption) }
                #endif
                }
            }
        }
    }
    func point(_ label: String, _ value: String, highlight: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.bold()).foregroundStyle(highlight ? neonPurple : neonBlue)
            Text(value).font(.caption).foregroundStyle(.primary)
        }.padding(.vertical, 4)
    }
}

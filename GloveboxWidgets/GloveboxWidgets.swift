import SwiftUI
import WidgetKit

struct CounterEntry: TimelineEntry {
    let date: Date
    let counter: Int
    let groupOK: Bool
}

struct CounterProvider: TimelineProvider {
    func placeholder(in context: Context) -> CounterEntry {
        CounterEntry(date: .now, counter: 0, groupOK: true)
    }
    func getSnapshot(in context: Context, completion: @escaping (CounterEntry) -> Void) {
        completion(current())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CounterEntry>) -> Void) {
        completion(Timeline(entries: [current()], policy: .never))
    }
    private func current() -> CounterEntry {
        CounterEntry(date: .now, counter: AppGroup.counter, groupOK: AppGroup.isAvailable)
    }
}

struct CounterWidgetView: View {
    let entry: CounterEntry
    var body: some View {
        VStack(spacing: 4) {
            Text("\(entry.counter)").font(.system(size: 44, weight: .bold, design: .rounded))
            Text(entry.groupOK ? "App Group OK" : "App Group missing")
                .font(.caption2)
                .foregroundStyle(entry.groupOK ? .green : .red)
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

struct CounterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CounterWidget", provider: CounterProvider()) { entry in
            CounterWidgetView(entry: entry)
        }
        .configurationDisplayName("Glovebox Counter")
        .description("Shows the counter saved by the app.")
        .supportedFamilies([.systemSmall])
    }
}

@main
struct GloveboxWidgetBundle: WidgetBundle {
    var body: some Widget {
        CounterWidget()
        DriveLiveActivity()
    }
}

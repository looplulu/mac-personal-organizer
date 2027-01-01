import SwiftUI
import WidgetKit

struct Day: TimelineEntry {
  let date: Date
}
struct Days: TimelineProvider {
  func placeholder(in context: Context) -> Day { Day(date: Date()) }
  func getSnapshot(in context: Context, completion: @escaping (Day) -> Void) {
    completion(Day(date: Date()))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Day>) -> Void) {
    let start = Calendar.current.startOfDay(for: Date())
    let days = (0...7).compactMap { n in
      Calendar.current.date(byAdding: .day, value: n, to: start).map { Day(date: $0) }
    }
    completion(Timeline(entries: days, policy: .atEnd))
  }
}
@main struct JPWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "com.looplulu.jp.date", provider: Days()) { day in
      VStack(alignment: .leading) {
        Text(day.date, format: .dateTime.month(.wide).weekday(.wide)).font(.headline)
        Text(day.date, format: .dateTime.day()).font(
          .system(size: 56, weight: .semibold, design: .rounded))
        Spacer()
        Label("J&P · 今天", systemImage: "checkmark.circle")
      }.frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
          LinearGradient(
            colors: [Color.blue.opacity(0.2), Color.purple.opacity(0.1)], startPoint: .topLeading,
            endPoint: .bottomTrailing)
        }
        .widgetURL(URL(string: "jandp://today"))
    }.configurationDisplayName("J&P · 今天").description("查看日期，打开今天的计划。").supportedFamilies([
      .systemSmall
    ])
  }
}

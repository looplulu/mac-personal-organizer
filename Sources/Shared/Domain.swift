import Foundation

let appID = "com.looplulu.jp"
#if JP_TEST
  let bridgeID =
    appID + ".test." + (ProcessInfo.processInfo.environment["JP_TEST_ID"] ?? UUID().uuidString)
#else
  let bridgeID = appID + ".port.\(getuid())"
#endif
let version = "0.1.0-preview.1"
typealias JSON = [String: Any]
struct Problem: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}
extension String {
  var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
  var hexOK: Bool { range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) != nil }
}
extension Date {
  var day: Date { Calendar.current.startOfDay(for: self) }
  func adding(_ days: Int) -> Date {
    Calendar.current.date(byAdding: .day, value: days, to: self) ?? self
  }
  func fmt(_ format: String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "zh_CN")
    f.dateFormat = format
    return f.string(from: self)
  }
  var monday: Date { day.adding(-((Calendar.current.component(.weekday, from: self) + 5) % 7)) }
  var iso: String { ISO8601DateFormatter().string(from: self) }
}
struct Source: Identifiable, Hashable {
  var id: String, label: String, writable: Bool, task: Bool
}
struct Entry: Identifiable, Hashable {
  var id: String, rawID: String, source: String, task: Bool, title: String
  var start: Date?, end: Date?, whole = false, done = false, readOnly = false, repeats = false
  var revision: String, alarm: Date?, span: Double?
  func inDay(_ date: Date) -> Bool {
    guard let start else { return false }
    if task { return start.day == date.day }
    return start < date.day.adding(1) && (end ?? start.addingTimeInterval(1)) > date.day
  }
  func overdue(_ date: Date) -> Bool {
    guard task, !done, let start else { return false }
    return whole ? start.day < date.day : start < date
  }
  var json: JSON {
    var x: JSON = [
      "id": id, "type": task ? "task" : "event", "title": title, "source": source, "allDay": whole,
      "revision": revision, "readOnly": readOnly, "repeating": repeats,
    ]
    if task { x["done"] = done }
    x["start"] = start?.iso
    x["end"] = end?.iso
    x["alarm"] = alarm?.iso
    return x
  }
}
struct Note: Codable, Identifiable {
  var id = UUID().uuidString
  var text: String
  var created = Date()
  var archived = false, link: String?
}
struct Goal: Codable, Identifiable {
  var id = UUID().uuidString
  var title: String
  var success = "", due: Date?
  var links: [String] = []
  func progress(_ entries: [Entry]) -> (Int, Int, Int) {
    let ids = Set(links)
    let found = entries.filter { $0.task && ids.contains($0.id) }
    return (found.filter(\.done).count, ids.count, ids.count - found.count)
  }
}
struct Background: Codable, Equatable {
  var color: String?, asset: String?, shade: Double = 0.22, fit = false
  var x: Double = 0.5, y: Double = 0.5
}
let targets = [
  "global": "全局窗口", "sidebar": "侧边栏", "bar": "工具栏", "week": "日期栏", "today": "今天", "list": "日程列表",
  "inbox": "收集箱", "goals": "目标", "plan": "计划", "library": "小组件库", "preferences": "设置",
  "sheet": "编辑面板",
]
struct Appearance: Codable {
  var name = "J&P", primary = "#2463EF", accent = "#9674FA", dark = "#649DFF"
  var backgrounds: [String: Background] = [:]
  var revision = 0
  func background(_ key: String, dark: Bool) -> Background? {
    backgrounds[key + (dark ? ".dark" : ".light")] ?? backgrounds[key]
  }
  mutating func update(_ input: JSON, valid: Set<String>, assets: Set<String>) throws {
    if let n = input["displayName"] as? String {
      guard n.count <= 60 else { throw Problem("名称过长") }
      name = n.clean.isEmpty ? "J&P" : n.clean
    }
    for (k, path) in [("primary", \Self.primary), ("accent", \Self.accent), ("dark", \Self.dark)] {
      if let v = input[k] {
        guard let v = v as? String, v.hexOK else { throw Problem("颜色请使用 #RRGGBB") }
        self[keyPath: path] = v
      }
    }
    if let changes = input["backgrounds"] as? [JSON] {
      for item in changes {
        guard let id = item["target"] as? String, valid.contains(id) else {
          throw Problem("未找到背景区域")
        }
        let mode = item["mode"] as? String ?? "both"
        guard ["both", "light", "dark"].contains(mode) else { throw Problem("模式无效") }
        let key = id + (mode == "both" ? "" : "." + mode)
        if item["inherit"] as? Bool == true {
          backgrounds[key] = nil
          continue
        }
        let color = item["color"] as? String
        let asset = item["asset"] as? String
        guard color?.hexOK != false, asset.map(assets.contains) != false,
          color != nil || asset != nil
        else { throw Problem("请提供有效颜色或已导入图片 ID") }
        let shade = item["shade"] as? Double ?? 0.22
        guard (0...1).contains(shade) else { throw Problem("遮罩范围为 0 到 1") }
        backgrounds[key] = Background(
          color: color, asset: asset, shade: shade, fit: item["fit"] as? Bool ?? false)
      }
    }
  }
}
struct Tile: Codable, Identifiable, Equatable {
  var id = UUID().uuidString
  var kind: String, title: String
  var date = Date().adding(12)
  var goal: String?, link: String?, pinned = false
  var precise = false, notify = false
}
struct Feed: Codable, Identifiable, Equatable {
  var id = UUID().uuidString, name = "", url = "", path = "", label = "", secondary = "",
    format = "列表"
  var limit = 3
  var rows: [String] = [], fetched: Date?
  var problem: String?
}
struct Prefs: Codable {
  var notes: [Note] = [], goals: [Goal] = [], selected: Set<String> = [], defaultTask = "",
    defaultEvent = ""
  var theme = Appearance(), previous: Appearance?
  var tiles = [
    Tile(kind: "目标", title: "当前目标"), Tile(kind: "倒计时", title: "距离出发"),
    Tile(kind: "快记", title: "灵感速记"),
  ]
  var feeds: [Feed] = []
  var plans: [String: Date] = [:], priorities: Set<String> = []
  var iconHistory: [String: String] = [:]
}
struct ReloadGate {
  private(set) var busy = false, pending = false
  mutating func begin() -> Bool {
    if busy {
      pending = true
      return false
    }
    busy = true
    return true
  }
  mutating func finish() -> Bool {
    let next = pending
    pending = false
    busy = false
    return next
  }
}
struct Disk {
  let dir: URL
  var file: URL { dir.appendingPathComponent("planner.json") }
  init(_ dir: URL) throws {
    self.dir = dir
    try FileManager.default.createDirectory(
      at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
  }
  func load() throws -> Prefs {
    if !FileManager.default.fileExists(atPath: file.path) { return Prefs() }
    return try JSONDecoder().decode(Prefs.self, from: Data(contentsOf: file))
  }
  func save(_ value: Prefs) throws {
    try JSONEncoder().encode(value).write(to: file, options: .atomic)
  }
}

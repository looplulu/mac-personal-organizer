import CryptoKit
import EventKit
import Network
import ServiceManagement
import SwiftUI
import UserNotifications
import WidgetKit

struct Edit: Identifiable {
  let id = UUID()
  var item: Entry?
  var task: Bool
  var title: String, source: String
  var start: Date, end: Date
  var hasStart = true, whole = false, repeatChoice = "不重复", future = false
  var alarm: Date?, noteID: String?
  init(
    _ entry: Entry? = nil, task: Bool = true, title: String = "", date: Date = Date(),
    source: String = "", noteID: String? = nil
  ) {
    item = entry
    self.task = entry?.task ?? task
    self.title = entry?.title ?? title
    self.source = entry?.source ?? source
    let defaultTime =
      date.day == Date().day ? Date().addingTimeInterval(3600) : date.day.addingTimeInterval(36000)
    start = entry?.start ?? defaultTime
    end = entry?.end ?? start.addingTimeInterval(3600)
    hasStart = entry == nil || entry?.start != nil
    whole = entry?.whole ?? false
    self.noteID = noteID
    alarm = entry?.alarm
  }
}
enum SectionID: String, CaseIterable {
  case today = "今天"
  case inbox = "收集箱"
  case plan = "计划"
  case goals = "目标"
  case library = "小组件库"
  case preferences = "设置"
  var key: String {
    switch self {
    case .today: return "today"
    case .inbox: return "inbox"
    case .plan: return "plan"
    case .goals: return "goals"
    case .library: return "library"
    case .preferences: return "preferences"
    }
  }
  var icon: String {
    switch self {
    case .today: return "calendar"
    case .inbox: return "tray"
    case .plan: return "calendar.day.timeline.left"
    case .goals: return "target"
    case .library: return "square.stack.3d.up"
    case .preferences: return "gearshape"
    }
  }
}
@MainActor final class Planner: ObservableObject {
  @Published var fast = false
  @Published var prefs: Prefs { didSet { persist() } }
  @Published var entries: [Entry] = []
  @Published var sources: [Source] = []
  @Published var access: [Bool: Bool] = [:]
  @Published var page: SectionID = .today
  @Published var day = Date().day
  @Published var query = ""
  @Published var edit: Edit?
  @Published var error: String?
  @Published var message = ""
  @Published var lastRead: Date?
  @Published var refreshing = false
  @Published var notice = ""
  @Published var selectedTile: String?
  @Published var feedDraft: Feed?
  @Published var filterGoal: String?
  @Published var authSessions: [String: Set<String>] = [:]
  let disk: Disk
  let store = EKEventStore()
  var gate = ReloadGate(), rev = 0, started = false
  var windows: [String: NSWindow] = [:]
  var port: CFMessagePort?
  var seen: [String: JSON] = [:]
  var pendingPrompts = Set<String>(), denied = Set<String>()
  var reloadingFeeds = Set<String>()
  private var tokens: [NSObjectProtocol] = []
  private var monitor = NWPathMonitor()
  private var retry: Task<Void, Never>?
  private var retries = 0
  private var request: Any?
  private var readTicket = 0

  init(dir: URL? = nil) {
    do {
      let folder =
        dir
        ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("JandP")
      disk = try Disk(folder)
      prefs = try disk.load()
    } catch {
      NSAlert(error: Problem("数据无法打开，已停止以保护原件。" + error.localizedDescription)).runModal()
      exit(1)
    }
  }
  func persist() {
    do { try disk.save(prefs) } catch { self.error = "本机保存失败，未写入磁盘。" + error.localizedDescription }
  }
  func show(_ work: () throws -> Void) {
    do { try work() } catch { self.error = error.localizedDescription }
  }
  func start() {
    guard !started else { return }
    started = true
    func watch(
      _ name: Notification.Name, _ center: NotificationCenter = .default, _ remote: Bool = false
    ) {
      tokens.append(
        center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
          Task { @MainActor in
            guard let self else { return }
            if name == .NSCalendarDayChanged && self.day == Date().day.adding(-1) {
              self.day = Date().day
            }
            self.reload(remote: remote)
            if remote { self.refreshFeeds() }
          }
        })
    }
    watch(.EKEventStoreChanged)
    watch(NSApplication.didBecomeActiveNotification)
    watch(.NSCalendarDayChanged)
    watch(.NSSystemTimeZoneDidChange)
    watch(NSWorkspace.didWakeNotification, NSWorkspace.shared.notificationCenter, true)
    monitor.pathUpdateHandler = { [weak self] path in
      if path.status == .satisfied {
        Task { @MainActor in
          self?.reload(remote: true)
          self?.refreshFeeds()
        }
      }
    }
    monitor.start(queue: DispatchQueue(label: appID + ".network"))
    reload(remote: true)
    startPort()
    syncPanels()
    refreshFeeds()
    Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      Task { @MainActor in
        self?.objectWillChange.send()
        self?.refreshFeeds()
      }
    }
  }
  func requestPermission(_ task: Bool) async {
    do {
      if task {
        _ = try await store.requestFullAccessToReminders()
      } else {
        _ = try await store.requestFullAccessToEvents()
      }
      reload()
    } catch { self.error = error.localizedDescription }
  }
  func authorized(_ task: Bool) -> Bool {
    EKEventStore.authorizationStatus(for: task ? .reminder : .event) == .fullAccess
  }
  func available(_ task: Bool) -> [Source] {
    sources.filter { $0.task == task && $0.writable && prefs.selected.contains($0.id) }
  }
  func select(_ source: Source, _ yes: Bool) {
    var settings = prefs
    if yes { settings.selected.insert(source.id) } else { settings.selected.remove(source.id) }
    let key = source.task ? \Prefs.defaultTask : \Prefs.defaultEvent
    if !settings.selected.contains(settings[keyPath: key]) {
      settings[keyPath: key] =
        sources.first {
          $0.task == source.task && $0.writable && settings.selected.contains($0.id)
        }?.id ?? ""
    }
    prefs = settings
    rev += 1
    authSessions.removeAll()
    reload()
  }
  func make(_ task: Bool, _ title: String = "", noteID: String? = nil) {
    edit = Edit(
      task: task, title: title, date: day, source: task ? prefs.defaultTask : prefs.defaultEvent,
      noteID: noteID)
  }
  func reload(remote: Bool = false) {
    let auth = [true: authorized(true), false: authorized(false)]
    let updated = [true, false].flatMap { t -> [Source] in
      guard auth[t] == true else { return [] }
      return store.calendars(for: t ? .reminder : .event).map { c in
        Source(
          id: c.calendarIdentifier, label: "\(c.source?.title ?? "") · \(c.title)",
          writable: c.allowsContentModifications, task: t)
      }
    }.sorted { $0.id < $1.id }
    if access != auth || updated != sources {
      rev += 1
      lastRead = nil
      if !access.isEmpty { authSessions.removeAll() }
      access = auth
      sources = updated
    }
    let selected = sources.filter { prefs.selected.contains($0.id) }
    let ids = Set(selected.map(\.id))
    if entries.contains(where: { !ids.contains($0.source) }) {
      entries.removeAll { !ids.contains($0.source) }
    }
    if let e = edit?.item, !ids.contains(e.source) { edit = nil }
    if remote && !selected.isEmpty { store.refreshSourcesIfNecessary() }
    guard gate.begin() else { return }
    retry?.cancel()
    let epoch = rev
    readTicket += 1
    let ticket = readTicket
    let lists = selected.filter(\.task).compactMap { store.calendar(withIdentifier: $0.id) }
    let events = selected.filter { !$0.task }.compactMap { store.calendar(withIdentifier: $0.id) }
    let first = day.monday.adding(-7)
    let last = first.adding(21)
    var schedule: [Entry] = []
    if !events.isEmpty {
      var ranges = [(first, last)]
      let today = Date().day
      if today < first || today >= last { ranges.append((today, today.adding(1))) }
      for (a, b) in ranges {
        let predicate = store.predicateForEvents(withStart: a, end: b, calendars: events)
        schedule += store.events(matching: predicate).map { self.read($0) }
      }
    }
    guard !lists.isEmpty else {
      finish([], schedule, epoch, ticket)
      return
    }
    refreshing = true
    let batch = schedule
    request = store.fetchReminders(matching: store.predicateForReminders(in: lists)) {
      [weak self] rs in
      Task { @MainActor in
        guard let self, ticket == self.readTicket else { return }
        self.finish(rs?.map { self.read($0) }, batch, epoch, ticket)
      }
    }
    Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(12))
      guard let self, self.gate.busy, ticket == self.readTicket else { return }
      if let request = self.request { self.store.cancelFetchRequest(request) }
      self.finish(nil, batch, epoch, ticket)
    }
  }
  private func finish(_ reminders: [Entry]?, _ events: [Entry], _ epoch: Int, _ ticket: Int) {
    guard ticket == readTicket, gate.busy else { return }
    request = nil
    readTicket += 1
    if rev == epoch {
      let prior = entries
      let all = events + (reminders ?? prior.filter(\.task))
      var found = Set<String>()
      entries = all.filter { found.insert($0.id).inserted }.sorted {
        if $0.start == $1.start { return $0.id < $1.id }
        return ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture)
      }
      if reminders != nil {
        lastRead = Date()
        notice = ""
        retries = 0
      } else {
        notice = "提醒事项读取失败，显示上次结果"
        if retries < 3 {
          retries += 1
          let delay = retries * 2
          retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            if !Task.isCancelled { self?.reload() }
          }
        }
      }
    }
    let again = gate.finish()
    refreshing = false
    if again { reload() }
  }
  func read(_ x: EKCalendarItem) -> Entry {
    let r = x as? EKReminder
    let e = x as? EKEvent
    let start = r?.dueDateComponents.flatMap { Calendar.current.date(from: $0) } ?? e?.startDate
    let whole = r != nil ? r?.dueDateComponents?.hour == nil : e?.isAllDay == true
    let occurrence = e?.occurrenceDate ?? e?.startDate
    let rid = x.calendarItemIdentifier
    let source = x.calendar?.calendarIdentifier ?? ""
    let key =
      r != nil ? "r:" + rid : "e:" + rid + "@" + String(occurrence?.timeIntervalSince1970 ?? 0)
    let alarm = x.alarms?.first
    let at =
      alarm?.absoluteDate ?? alarm.flatMap { a in start?.addingTimeInterval(a.relativeOffset) }
    let details = [
      x.lastModifiedDate?.description ?? "", source, x.title ?? "", start?.description ?? "",
      e?.endDate?.description ?? "", String(r?.isCompleted ?? false), at?.description ?? "",
    ]
    let hash = SHA256.hash(data: Data(details.joined(separator: "|").utf8)).map {
      String(format: "%02x", $0)
    }.joined()
    return Entry(
      id: key, rawID: rid, source: source, task: r != nil, title: x.title ?? "无标题", start: start,
      end: e?.endDate, whole: whole, done: r?.isCompleted ?? false,
      readOnly: x.calendar?.allowsContentModifications != true || x.hasAttendees,
      repeats: x.hasRecurrenceRules, revision: hash, alarm: at,
      span: alarm?.absoluteDate == nil ? alarm?.relativeOffset : nil)
  }
  func checked(_ id: String, _ task: Bool) throws -> EKCalendar {
    guard authorized(task), prefs.selected.contains(id), let c = store.calendar(withIdentifier: id),
      sources.contains(where: { $0.id == id && $0.task == task }), c.allowsContentModifications
    else { throw Problem("请选择可写的系统来源，请先在设置中授权并勾选清单或日历。") }
    return c
  }
  func lookup(_ old: Entry) throws -> EKCalendarItem {
    let c = try checked(old.source, old.task)
    let item: EKCalendarItem?
    if old.task {
      item = store.calendarItem(withIdentifier: old.rawID) as? EKReminder
    } else if let d = old.start {
      let q = store.predicateForEvents(withStart: d.adding(-1), end: d.adding(2), calendars: [c])
      item = store.events(matching: q).first { read($0).id == old.id }
    } else {
      item = nil
    }
    guard let item else {
      reload()
      throw Problem("原记录已移动或失效，已刷新。")
    }
    let fresh = read(item)
    guard !fresh.readOnly && fresh.id == old.id && fresh.revision == old.revision else {
      reload()
      throw Problem("系统记录已更改或只读，请关闭编辑并查看最新内容。")
    }
    return item
  }
  func apply(_ change: () throws -> Void) throws {
    do { try change() } catch {
      store.reset()
      rev += 1
      reload()
      throw error
    }
    rev += 1
    message = "已保存到 Mac"
    reload()
  }
  func setDone(_ old: Entry, _ value: Bool) throws {
    guard let r = try lookup(old) as? EKReminder else { throw Problem("该记录不是待办") }
    if r.isCompleted == value { return }
    try apply {
      r.isCompleted = value
      try store.save(r, commit: true)
    }
    if let i = entries.firstIndex(where: { $0.id == old.id }) { entries[i] = read(r) }
  }
  func delete(_ old: Entry, future: Bool) throws {
    let item = try lookup(old)
    try apply {
      if let r = item as? EKReminder {
        try store.remove(r, commit: true)
      } else if let e = item as? EKEvent {
        try store.remove(e, span: future ? .futureEvents : .thisEvent, commit: true)
      }
    }
    entries.removeAll { $0.id == old.id }
  }
  @discardableResult func save(_ d: Edit) throws -> Entry {
    guard !d.title.clean.isEmpty else { throw Problem("请填写标题") }
    let c = try checked(d.source, d.task)
    if !d.task && !d.whole && d.end <= d.start { throw Problem("结束时间必须晚于开始时间") }
    if !d.hasStart && d.alarm != nil { throw Problem("设置提醒前请先选择日期") }
    if d.repeatChoice != "不重复" && !d.hasStart { throw Problem("重复需要日期") }
    let x: EKCalendarItem
    if let old = d.item {
      x = try lookup(old)
    } else if d.task {
      x = EKReminder(eventStore: store)
    } else {
      x = EKEvent(eventStore: store)
    }
    let date = d.whole ? d.start.day : d.start
    try apply {
      x.calendar = c
      x.title = d.title.clean
      if let r = x as? EKReminder {
        if d.item == nil || d.start != d.item?.start || d.whole != d.item?.whole || !d.hasStart {
          let parts: Set<Calendar.Component> =
            d.whole ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
          r.dueDateComponents =
            d.hasStart ? Calendar.current.dateComponents(parts, from: date) : nil
          if r.startDateComponents != nil || d.repeatChoice != "不重复" {
            r.startDateComponents = r.dueDateComponents
          }
        }
      } else if let e = x as? EKEvent {
        e.isAllDay = d.whole
        e.startDate = date
        e.endDate = d.whole ? max(date.adding(1), d.end.day) : d.end
      }
      if d.alarm != d.item?.alarm {
        if let a = x.alarms?.first { x.removeAlarm(a) }
        if let at = d.alarm { x.addAlarm(EKAlarm(absoluteDate: at)) }
      }
      if d.item == nil && d.repeatChoice != "不重复" {
        let days =
          d.repeatChoice == "工作日"
          ? [2, 3, 4, 5, 6].compactMap { EKWeekday(rawValue: $0) }.map { EKRecurrenceDayOfWeek($0) }
          : nil
        let rule = EKRecurrenceRule(
          recurrenceWith: d.repeatChoice == "每天" ? .daily : .weekly, interval: 1,
          daysOfTheWeek: days, daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil,
          daysOfTheYear: nil, setPositions: nil, end: nil)
        x.addRecurrenceRule(rule)
      }
      if let r = x as? EKReminder { try store.save(r, commit: true) }
      if let e = x as? EKEvent {
        try store.save(e, span: d.future ? .futureEvents : .thisEvent, commit: true)
      }
    }
    let result = read(x)
    if let note = d.noteID, let i = prefs.notes.firstIndex(where: { $0.id == note }) {
      prefs.notes[i].link = result.id
    }
    return result
  }
  func move(_ e: Entry, to date: Date) throws {
    guard !e.repeats else { throw Problem("请打开重复记录并选择修改范围") }
    var d = Edit(e)
    let offset = Calendar.current.dateComponents([.day], from: d.start.day, to: date.day).day ?? 0
    d.start = d.start.adding(offset)
    d.end = d.end.adding(offset)
    d.hasStart = true
    if e.span == nil { d.alarm = e.alarm?.adding(offset) }
    try save(d)
  }
  func on(_ day: Date) -> [Entry] {
    entries.filter { e in
      if let planned = prefs.plans[e.id], e.task { return planned.day == day.day }
      return e.inDay(day)
    }.sorted { a, b in
      let first = prefs.priorities.contains(a.id)
      let second = prefs.priorities.contains(b.id)
      return first != second ? first : (a.start ?? .distantFuture) < (b.start ?? .distantFuture)
    }
  }
  var overdue: [Entry] { entries.filter { $0.overdue(Date()) } }
}

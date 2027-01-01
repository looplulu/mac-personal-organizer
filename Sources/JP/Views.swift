import AppKit
import EventKit
import ServiceManagement
import SwiftUI

extension Color {
  init(_ hex: String) {
    let v = UInt64(hex.dropFirst(), radix: 16) ?? 0x2463EF
    self.init(
      red: Double(v >> 16) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
  }
  var hex: String {
    let c = NSColor(self).usingColorSpace(.sRGB) ?? .systemBlue
    return String(
      format: "#%02X%02X%02X", Int((c.redComponent * 255).rounded()),
      Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
  }
}
struct Surface: View {
  @EnvironmentObject var model: Planner
  @Environment(\.colorScheme) var scheme
  let key: String
  var base = Color(nsColor: .controlBackgroundColor)
  var body: some View {
    let setting = model.prefs.theme.background(key, dark: scheme == .dark)
    ZStack {
      setting?.color.map { Color($0) } ?? base
      if let id = setting?.asset, let img = model.image(id) {
        GeometryReader { geo in
          Image(nsImage: img).resizable().aspectRatio(
            contentMode: setting?.fit == true ? .fit : .fill
          )
          .frame(width: geo.size.width, height: geo.size.height).clipped()
          .overlay((scheme == .dark ? Color.black : Color.white).opacity(setting?.shade ?? 0.25))
        }
      }
    }
  }
}
extension View {
  func panel(_ key: String, base: Color = Color(nsColor: .controlBackgroundColor)) -> some View {
    self.padding(16).background(Surface(key: key, base: base))
      .clipShape(RoundedRectangle(cornerRadius: 17))
      .overlay(RoundedRectangle(cornerRadius: 17).stroke(.primary.opacity(0.065)))
  }
}
struct Home: View {
  @EnvironmentObject var p: Planner
  @Environment(\.colorScheme) var scheme
  @Environment(\.openWindow) var openWindow
  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Image(systemName: "checkmark").font(.system(size: 26, weight: .black))
            .foregroundStyle(
              LinearGradient(
                colors: [.accentColor, Color(p.prefs.theme.accent)], startPoint: .leading,
                endPoint: .trailing))
          Text(p.prefs.theme.name).font(.title2.bold()).lineLimit(1)
        }.padding(.bottom, 18).padding(.leading, 9)
        ForEach(SectionID.allCases, id: \.self) { page in
          if page == .preferences { Spacer() }
          Button {
            p.page = page
            p.query = ""
            if page == .today { p.day = Date().day }
          } label: {
            HStack(spacing: 12) {
              Image(systemName: page.icon).frame(width: 19)
              Text(page.rawValue)
              Spacer()
              if page == .inbox {
                Text(String(p.prefs.notes.filter { !$0.archived }.count)).foregroundStyle(
                  .secondary
                ).font(.caption)
              }
            }.font(.system(size: 15, weight: p.page == page ? .semibold : .regular))
              .padding(11).background(
                p.page == page ? Color.accentColor.opacity(0.13) : .clear,
                in: RoundedRectangle(cornerRadius: 10)
              )
              .contentShape(Rectangle())
          }.buttonStyle(.plain)
        }
      }.frame(width: 164).padding(14).padding(.top, 22)
        .background(Surface(key: "sidebar", base: .primary.opacity(0.035)))
      Divider()
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          VStack(alignment: .leading, spacing: 3) {
            Text(p.page == .today && p.day != Date().day ? p.day.fmt("M月d日") : p.page.rawValue)
              .font(.system(size: 30, weight: .bold))
            if p.page == .today || p.page == .plan {
              Text(p.day.fmt("M月d日  EEEE")).foregroundStyle(.secondary)
            }
          }
          Spacer()
          if [.today, .plan, .inbox, .goals].contains(p.page) {
            TextField("搜索", text: $p.query).textFieldStyle(.roundedBorder).frame(width: 120)
          }
          Button {
            p.reload(remote: true)
            p.refreshFeeds(force: true)
          } label: {
            Image(systemName: "arrow.clockwise")
          }
          .help("立即刷新 · 最近读取 " + (p.lastRead?.fmt("HH:mm:ss") ?? "暂无")).controlSize(.large)
          Menu {
            Button("待办事项") { p.make(true) }
            Button("日历日程") { p.make(false) }
            Button("灵感速记") { p.fast = true }
          } label: {
            Label("新建", systemImage: "plus")
          }.menuStyle(.borderlessButton).fixedSize().tint(.white).accentColor(.white)
            .padding(.horizontal, 12).padding(.vertical, 8).background(
              Color(p.prefs.theme.primary), in: RoundedRectangle(cornerRadius: 10)
            ).foregroundStyle(.white)
        }.background(Surface(key: "bar", base: .clear))
        if !p.notice.isEmpty { Text(p.notice).foregroundStyle(.orange) }
        if p.page == .today || p.page == .plan {
          if p.sources.allSatisfy({ !p.prefs.selected.contains($0.id) }) {
            HStack {
              Label("连接 Mac 的日历和提醒事项，显示已有安排。", systemImage: "calendar.badge.plus")
              Spacer()
              Button("选择来源") { p.page = .preferences }
            }.padding(10).background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
          }
          WeekStrip()
        }
        Group {
          switch p.page {
          case .today:
            HStack(alignment: .top, spacing: 15) {
              Agenda().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .panel("list")
              ScrollView {
                VStack(spacing: 14) { ForEach(p.prefs.tiles) { tile in TileView(tile: tile) } }
              }.frame(width: 273)
            }
          case .plan: WeekPlan()
          case .inbox: Inbox()
          case .goals: Goals()
          case .library: Library()
          case .preferences: SettingsPane()
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
          .background(Surface(key: p.page.key, base: .clear))
        HStack {
          if p.refreshing { ProgressView().controlSize(.small) }
          Text(p.message)
          Spacer()
          Text("最近读取 Mac  " + (p.lastRead?.fmt("HH:mm:ss") ?? "—"))
        }.font(.caption).foregroundStyle(.secondary)
      }.padding(22)
    }
    .background(Surface(key: "global", base: Color(nsColor: .windowBackgroundColor)))
    .accentColor(Color(scheme == .dark ? p.prefs.theme.dark : p.prefs.theme.primary))
    .tint(Color(scheme == .dark ? p.prefs.theme.dark : p.prefs.theme.primary))
    .frame(minWidth: 990, minHeight: 650)
    .onChange(of: p.day) { _, _ in
      p.rev += 1
      p.reload()
    }
    .sheet(item: $p.edit) { d in Editor(draft: d) }
    .sheet(isPresented: $p.fast) { QuickNote().frame(width: 380).padding(22) }
    .sheet(item: $p.feedDraft) { f in FeedEditor(feed: f) }
    .alert("J&P", isPresented: Binding(get: { p.error != nil }, set: { _ in p.error = nil })) {
      Button("好") { p.error = nil }
    } message: {
      Text(p.error ?? "")
    }
  }
}
struct WeekStrip: View {
  @EnvironmentObject var p: Planner
  var body: some View {
    HStack {
      Button {
        p.day = p.day.adding(-7)
      } label: {
        Image(systemName: "chevron.left")
      }
      ForEach(0..<7, id: \.self) { i in
        let d = p.day.monday.adding(i)
        Button {
          p.day = d
        } label: {
          VStack(spacing: 5) {
            Text(["一", "二", "三", "四", "五", "六", "日"][i]).foregroundStyle(.secondary)
            Text(d.fmt("d")).font(.body.weight(.medium)).frame(width: 47, height: 28)
              .background(
                p.day == d ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8)
              )
              .foregroundStyle(p.day == d ? Color.white : Color.primary)
          }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }
      }
      Button {
        p.day = p.day.adding(7)
      } label: {
        Image(systemName: "chevron.right")
      }
      Button("今") { p.day = Date().day }.foregroundStyle(Color.accentColor)
    }.buttonStyle(.plain).padding(9).background(Surface(key: "week")).clipShape(
      RoundedRectangle(cornerRadius: 13))
  }
}
struct Agenda: View {
  @EnvironmentObject var p: Planner
  var body: some View {
    let matches = p.query.clean.isEmpty
    let today = p.on(p.day)
    let missed = p.overdue.filter { !today.contains($0) }
    VStack(alignment: .leading) {
      Text(matches ? "当日计划" : "搜索结果").font(.title2.bold())
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 3) {
          if matches && p.day == Date().day && !missed.isEmpty {
            Text("逾期待处理  \(missed.count)").foregroundStyle(.orange).padding(.top, 6)
            ForEach(missed) { entry in ItemRow(item: entry) }
            Divider()
          }
          let items =
            matches
            ? today : p.entries.filter { $0.title.localizedCaseInsensitiveContains(p.query) }
          ForEach(items) { entry in
            ItemRow(item: entry)
            Divider()
          }
          if items.isEmpty { Text("这一天还没有安排").foregroundStyle(.secondary).padding(.vertical, 25) }
        }
      }
      Button {
        p.make(true)
      } label: {
        Label("添加事项", systemImage: "plus").frame(maxWidth: .infinity, alignment: .leading).padding(
          11
        ).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 9))
      }.buttonStyle(.plain)
    }
  }
}
struct ItemRow: View {
  @EnvironmentObject var p: Planner
  let item: Entry
  var body: some View {
    HStack(spacing: 10) {
      if item.task {
        Button {
          p.show { try p.setDone(item, !item.done) }
        } label: {
          Image(systemName: item.done ? "checkmark.circle.fill" : "circle").font(.title3)
            .foregroundStyle(item.done ? Color.accentColor : Color.secondary)
        }.disabled(item.readOnly).accessibilityLabel(item.done ? "撤销完成" : "完成")
      } else {
        Capsule().fill(Color(p.prefs.theme.accent)).frame(width: 4, height: 28)
      }
      Button {
        p.edit = Edit(item)
      } label: {
        VStack(alignment: .leading, spacing: 3) {
          Text(item.title).font(.system(size: 15, weight: .medium)).strikethrough(item.done)
            .lineLimit(2)
          Text(p.sources.first { $0.id == item.source }?.label ?? "系统").font(.caption)
            .foregroundStyle(.secondary).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }
      if p.prefs.priorities.contains(item.id) {
        Image(systemName: "star.fill").foregroundStyle(.yellow)
      }
      if item.readOnly { Image(systemName: "lock") }
      if item.repeats { Image(systemName: "repeat") }
      if item.alarm != nil { Image(systemName: "bell") }
      VStack(alignment: .trailing) {
        if let start = item.start {
          if start.day != p.day { Text(start.fmt("M/d")).font(.caption) }
          Text(
            item.whole ? "全天" : start.fmt("HH:mm") + (item.end.map { "–" + $0.fmt("HH:mm") } ?? "")
          ).monospacedDigit()
        }
      }.foregroundStyle(item.overdue(Date()) ? Color.orange : Color.secondary)
    }.buttonStyle(.plain).opacity(item.done ? 0.55 : 1).padding(9)
      .background(
        p.prefs.priorities.contains(item.id) ? Color.accentColor.opacity(0.09) : .clear,
        in: RoundedRectangle(cornerRadius: 9)
      )
      .draggable(item.id)
      .contextMenu {
        Button("编辑") { p.edit = Edit(item) }
        Button(p.prefs.priorities.contains(item.id) ? "取消重点" : "设为重点") {
          if p.prefs.priorities.contains(item.id) {
            p.prefs.priorities.remove(item.id)
          } else {
            p.prefs.priorities.insert(item.id)
          }
        }
        if item.task {
          Button("仅在 J&P 排到选中日期") { p.prefs.plans[item.id] = p.day }
          Button("跟随系统截止日期") { p.prefs.plans[item.id] = nil }
          ForEach(p.prefs.goals.indices, id: \.self) { i in
            let goal = p.prefs.goals[i]
            Button((goal.links.contains(item.id) ? "移出 " : "关联 ") + goal.title) {
              if goal.links.contains(item.id) {
                p.prefs.goals[i].links.removeAll { $0 == item.id }
              } else {
                p.prefs.goals[i].links.append(item.id)
              }
            }
          }
        }
      }
  }
}
struct WeekPlan: View {
  @EnvironmentObject var p: Planner
  var body: some View {
    ScrollView {
      Text("拖动可调整系统日期。点击记录编辑，重复项目请在编辑窗口确认范围。").foregroundStyle(.secondary)
      ForEach(0..<7, id: \.self) { n in
        let d = p.day.monday.adding(n)
        HStack(alignment: .top) {
          Button(d.fmt("M/d E")) {
            p.day = d
            p.page = .today
          }.frame(width: 85)
          VStack {
            ForEach(
              p.on(d).filter {
                p.query.isEmpty || $0.title.localizedCaseInsensitiveContains(p.query)
              }
            ) { e in ItemRow(item: e) }
            Text("拖放至此").font(.caption).foregroundStyle(.tertiary).frame(maxWidth: .infinity)
          }
        }.panel("week").dropDestination(for: String.self) { v, _ in
          guard let e = p.entries.first(where: { $0.id == v.first }) else { return false }
          p.show {
            try p.move(e, to: d)
            p.prefs.plans[e.id] = nil
          }
          return true
        }
      }
    }
  }
}
struct Editor: View {
  @EnvironmentObject var p: Planner
  @Environment(\.dismiss) var dismiss
  @LocalState var draft: Edit
  @LocalState var failure = ""
  @LocalState var confirm = false
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(draft.task ? "系统提醒事项" : "日历日程").font(.title2.bold())
      Form {
        TextField("标题", text: $draft.title)
        Picker(draft.task ? "清单" : "日历", selection: $draft.source) {
          Text("请选择").tag("")
          ForEach(
            p.sources.filter {
              $0.task == draft.task && p.prefs.selected.contains($0.id)
                && ($0.writable || $0.id == draft.item?.source)
            }
          ) { s in Text(s.label).tag(s.id) }
        }
        if draft.task { Toggle("设置截止日期", isOn: $draft.hasStart) }
        if draft.hasStart {
          Toggle("全天", isOn: $draft.whole)
          DatePicker(
            draft.task ? "截止" : "开始", selection: $draft.start,
            displayedComponents: draft.whole ? [.date] : [.date, .hourAndMinute])
          if !draft.task {
            DatePicker(
              draft.whole ? "结束（不含当日）" : "结束", selection: $draft.end,
              displayedComponents: draft.whole ? [.date] : [.date, .hourAndMinute])
          }
          Toggle(
            "设置提醒",
            isOn: Binding(
              get: { draft.alarm != nil }, set: { draft.alarm = $0 ? draft.start : nil }))
          if let alarm = draft.alarm {
            DatePicker(
              "提醒时间", selection: Binding(get: { draft.alarm ?? alarm }, set: { draft.alarm = $0 }))
          }
          if draft.item == nil {
            Picker("重复", selection: $draft.repeatChoice) {
              ForEach(["不重复", "每天", "工作日", "每周"], id: \.self) { Text($0) }
            }
          }
        }
        if draft.item?.repeats == true {
          if !draft.task {
            Toggle("同时修改后续日程", isOn: $draft.future)
          } else {
            Text("重复待办由系统管理，调整重复规则请打开提醒事项。")
          }
        }
      }.disabled(draft.item?.readOnly == true)
      if p.available(draft.task).isEmpty {
        Button("前往设置，授权并勾选可写来源") {
          p.page = .preferences
          dismiss()
        }
      }
      if draft.item?.readOnly == true { Text("只读或含参与者，请在系统应用中管理。") }
      if !failure.isEmpty { Text(failure).foregroundStyle(.orange) }
      HStack {
        if let old = draft.item, !old.readOnly && !(old.repeats && old.task) {
          Button("删除", role: .destructive) { confirm = true }
        }
        Spacer()
        Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("保存到 Mac") { submit(false) }.keyboardShortcut(.defaultAction).disabled(
          draft.item?.readOnly == true || draft.title.clean.isEmpty || draft.source.isEmpty)
      }
    }.padding(24).frame(width: 480).background(Surface(key: "sheet"))
      .alert("确定删除系统原记录？", isPresented: $confirm) {
        Button("取消", role: .cancel) {}
        Button("删除", role: .destructive) { submit(true) }
      } message: {
        Text((draft.future ? "本次及后续日程" : "此记录") + "也会从同步设备移除。")
      }
      .onChange(of: draft.hasStart) { _, v in
        if !v {
          draft.alarm = nil
          draft.repeatChoice = "不重复"
        }
      }
      .onChange(of: draft.start) { old, v in
        if draft.end <= v { draft.end = v.addingTimeInterval(3600) }
        if draft.alarm == old { draft.alarm = v }
      }
  }
  func submit(_ remove: Bool) {
    do {
      if remove, let old = draft.item {
        try p.delete(old, future: draft.future)
      } else {
        try p.save(draft)
      }
      dismiss()
    } catch { failure = error.localizedDescription }
  }
}
struct QuickNote: View {
  @EnvironmentObject var p: Planner
  @LocalState var text = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("灵感速记", systemImage: "pencil").font(.headline)
      TextField("记下一个想法…", text: $text, axis: .vertical).lineLimit(1...4).textFieldStyle(.plain)
        .onSubmit(save)
      if !text.clean.isEmpty { Button("保存到收集箱", action: save) }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  func save() {
    if !text.clean.isEmpty {
      p.prefs.notes.insert(Note(text: text.clean), at: 0)
      text = ""
      p.message = "已存入收集箱"
    }
  }
}
struct Inbox: View {
  @EnvironmentObject var p: Planner
  @LocalState var archived = false
  var body: some View {
    ScrollView {
      QuickNote().panel("inbox")
      Toggle("查看归档", isOn: $archived)
      ForEach(
        p.prefs.notes.filter {
          $0.archived == archived
            && (p.query.isEmpty || $0.text.localizedCaseInsensitiveContains(p.query))
        }
      ) { n in
        HStack {
          Text(n.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
          Text(n.created.fmt("M/d HH:mm")).foregroundStyle(.secondary)
          if n.link == nil {
            Button("转待办") { p.make(true, n.text, noteID: n.id) }
          } else {
            Text("已关联").font(.caption)
          }
          Button(archived ? "恢复" : "归档") {
            if let i = p.prefs.notes.firstIndex(where: { $0.id == n.id }) {
              p.prefs.notes[i].archived.toggle()
            }
          }
        }.panel("inbox")
      }
      Text("无截止日期的待办").font(.headline).padding()
      ForEach(
        p.entries.filter {
          $0.task && $0.start == nil
            && (p.query.isEmpty || $0.title.localizedCaseInsensitiveContains(p.query))
        }
      ) { e in ItemRow(item: e) }
    }
  }
}
struct Goals: View {
  @EnvironmentObject var p: Planner
  @LocalState var title = ""
  var body: some View {
    ScrollView {
      HStack {
        TextField("新目标", text: $title)
        Button("创建") {
          p.prefs.goals.append(Goal(title: title.clean))
          title = ""
        }.disabled(title.clean.isEmpty)
      }
      ForEach(p.prefs.goals.indices, id: \.self) { i in
        let goal = p.prefs.goals[i]
        if p.query.isEmpty || goal.title.localizedCaseInsensitiveContains(p.query) {
          let (n, total, lost) = goal.progress(p.entries)
          VStack(alignment: .leading, spacing: 10) {
            HStack {
              TextField("目标", text: $p.prefs.goals[i].title).font(.title2.bold())
              Text("\(n) / \(total) 步")
              Menu("关联待办") {
                ForEach(p.entries.filter { $0.task && !goal.links.contains($0.id) }) { e in
                  Button(e.title) { p.prefs.goals[i].links.append(e.id) }
                }
              }.fixedSize()
            }
            TextField("完成标准与里程碑", text: $p.prefs.goals[i].success)
            HStack {
              Toggle(
                "目标日期",
                isOn: Binding(
                  get: { goal.due != nil }, set: { p.prefs.goals[i].due = $0 ? Date() : nil }))
              if let date = goal.due {
                DatePicker(
                  "截止",
                  selection: Binding(
                    get: { p.prefs.goals[i].due ?? date }, set: { p.prefs.goals[i].due = $0 }),
                  displayedComponents: .date
                ).labelsHidden()
                if date.day < Date().day && (n < total || total == 0) {
                  Text("已过目标日期").foregroundStyle(.orange)
                }
              }
            }
            ProgressView(value: Double(n), total: Double(max(1, total)))
            if lost > 0 { Text("有 \(lost) 条关联待核对，请检查清单权限。").foregroundStyle(.orange) }
            ForEach(goal.links, id: \.self) { id in
              HStack {
                if let e = p.entries.first(where: { $0.id == id }) {
                  ItemRow(item: e)
                } else {
                  Text("来源不可用")
                }
                Spacer()
                Button("解除关联") { p.prefs.goals[i].links.removeAll { $0 == id } }
              }
            }
          }.panel("goals")
        }
      }
    }
  }
}
typealias LocalState<Value> = SwiftUI.State<Value>

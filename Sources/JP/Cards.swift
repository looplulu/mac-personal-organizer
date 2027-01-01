import AppKit
import Security
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

extension Planner {
  var assets: [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: disk.dir.path)) ?? []).filter {
      $0.hasPrefix("photo-") && $0.hasSuffix(".jpg")
    }
  }
  func image(_ id: String) -> NSImage? {
    guard id.hasPrefix("photo-"), !id.contains("/"), id.hasSuffix(".jpg") else { return nil }
    return NSImage(contentsOf: disk.dir.appendingPathComponent(id))
  }
  func importImage() throws -> String {
    let picker = NSOpenPanel()
    picker.allowedContentTypes = [.image]
    guard picker.runModal() == .OK, let url = picker.url else { throw Problem("未选择图片") }
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
      let thumb = CGImageSourceCreateThumbnailAtIndex(
        src, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceThumbnailMaxPixelSize: 2560,
          kCGImageSourceCreateThumbnailWithTransform: true,
        ] as CFDictionary),
      let data = NSBitmapImageRep(cgImage: thumb).representation(
        using: .jpeg, properties: [.compressionFactor: 0.9])
    else { throw Problem("图片读取失败") }
    let id = "photo-" + UUID().uuidString + ".jpg"
    try data.write(to: disk.dir.appendingPathComponent(id), options: .atomic)
    return id
  }
  var regions: [String: String] {
    var map = targets
    for t in prefs.tiles { map[t.id] = "卡片 · " + t.title }
    return map
  }
  func appearance(_ next: Appearance) {
    var value = prefs
    value.previous = value.theme
    value.theme = next
    value.theme.revision = value.previous!.revision + 1
    prefs = value
  }
  func syncPanels() {
    let enabled = prefs.tiles.filter(\.pinned)
    for id in Array(windows.keys) where !enabled.contains(where: { $0.id == id }) {
      windows.removeValue(forKey: id)?.orderOut(nil)
    }
    for tile in enabled where windows[tile.id] == nil {
      let panel = NSPanel(
        contentRect: NSRect(
          x: 50 + windows.count * 25, y: 100 + windows.count * 32, width: 300, height: 180),
        styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered, defer: false)
      panel.isFloatingPanel = true
      panel.hidesOnDeactivate = false
      panel.isMovableByWindowBackground = true
      panel.isReleasedWhenClosed = false
      panel.isOpaque = false
      panel.backgroundColor = .clear
      panel.hasShadow = true
      panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
      panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
      panel.minSize = NSSize(width: 230, height: 140)
      panel.contentView = NSHostingView(rootView: DesktopCard(id: tile.id).environmentObject(self))
      panel.setFrameAutosaveName(tile.id)
      panel.orderFrontRegardless()
      windows[tile.id] = panel
    }
  }
  func schedule(_ t: Tile) {
    guard t.kind == "倒计时" else { return }
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [t.id])
    guard t.notify && t.date > Date() else { return }
    Task {
      do {
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
          throw Problem("本机通知未授权")
        }
        guard prefs.tiles.contains(t) else { return }
        let c = UNMutableNotificationContent()
        c.title = t.title
        c.body = "倒计时已到"
        c.sound = .default
        let date = Calendar.current.dateComponents(
          [.year, .month, .day, .hour, .minute, .second], from: t.date)
        try await center.add(
          UNNotificationRequest(
            identifier: t.id, content: c,
            trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false)))
      } catch { self.error = error.localizedDescription }
    }
  }
  func refreshFeeds(force: Bool = false, only: String? = nil) {
    for f in prefs.feeds
    where force || f.fetched == nil || Date().timeIntervalSince(f.fetched!) > 900 {
      guard only == nil || only == f.id, !reloadingFeeds.contains(f.id) else { continue }
      reloadingFeeds.insert(f.id)
      Task {
        defer {
          reloadingFeeds.remove(f.id)
          if let latest = prefs.feeds.first(where: { $0.id == f.id }), latest.revision != f.revision
          {
            refreshFeeds(force: true, only: f.id)
          }
        }
        do {
          let rows = try await FeedReader.fetch(f)
          guard let i = prefs.feeds.firstIndex(of: f) else { return }
          var updated = f
          updated.rows = rows
          updated.problem = nil
          updated.fetched = Date()
          prefs.feeds[i] = updated
        } catch {
          if let i = prefs.feeds.firstIndex(of: f) { prefs.feeds[i].problem = "读取失败，请检查来源、授权或字段" }
        }
      }
    }
  }
}
struct DesktopCard: View {
  @EnvironmentObject var p: Planner
  let id: String
  var body: some View {
    if let t = p.prefs.tiles.first(where: { $0.id == id }) {
      TileView(tile: t, desktop: true)
        .contextMenu {
          Button("打开 J&P") { bringHome() }
          Button("从桌面移除") {
            if let i = p.prefs.tiles.firstIndex(where: { $0.id == id }) {
              p.prefs.tiles[i].pinned = false
              p.syncPanels()
            }
          }
        }
    }
  }
}
struct Mountains: View {
  let accent: Color
  var body: some View {
    Canvas { ctx, size in
      for j in 0...23 {
        var path = Path()
        let a = Double(j) / 23
        for i in 0...160 {
          let x = Double(i) / 160
          let peak = abs(0.78 - x) * 0.93
          let y = 0.22 + peak + sin(x * 30 + a * 5) * 0.028 + cos(52 * x - a * 2) * 0.018 + a * 0.6
          let pt = CGPoint(x: size.width * x, y: size.height * y)
          if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        ctx.stroke(
          path, with: .color((j < 6 ? accent : Color.accentColor).opacity(0.35 - a * 0.24)),
          lineWidth: 1.1)
      }
    }.allowsHitTesting(false)
  }
}
struct TileView: View {
  @EnvironmentObject var p: Planner
  let tile: Tile
  var desktop = false
  var body: some View {
    let goal = p.prefs.goals.first(where: { $0.id == tile.goal }) ?? p.prefs.goals.first
    let progress = goal?.progress(p.entries) ?? (0, 0, 0)
    let ratio = Double(progress.0) / Double(max(progress.1, 1))
    let accent = Color(p.prefs.theme.accent)
    let dark = tile.kind == "目标"
    let tint = tile.kind == "倒计时"
    VStack(alignment: .leading, spacing: 10) {
      if tile.kind != "快记" {
        Text(dark ? (goal?.title ?? tile.title) : tile.title).font(.headline).lineLimit(1)
      }
      switch tile.kind {
      case "目标":
        HStack(spacing: 16) {
          ZStack {
            Circle().stroke(.white.opacity(0.15), lineWidth: 8)
            Circle().trim(from: 0, to: ratio).stroke(
              AngularGradient(colors: [accent, .accentColor, .blue, accent], center: .center),
              style: StrokeStyle(lineWidth: 8, lineCap: .round)
            ).rotationEffect(.degrees(-90))
            Text("\(Int((ratio*100).rounded()))%").font(.title3.bold())
          }.frame(width: 76, height: 76)
          Button(progress.1 == 0 ? "添加下一步" : "\(progress.0) / \(progress.1) 步") {
            bringHome()
            p.page = .goals
          }.buttonStyle(.plain)
        }.padding(.vertical, 4)
      case "倒计时":
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
          let days =
            Calendar.current.dateComponents([.day], from: ctx.date.day, to: tile.date.day).day ?? 0
          if tile.precise && tile.date > ctx.date {
            Text(tile.date, style: .timer).font(.largeTitle.bold()).monospacedDigit()
          } else {
            Text(
              days < 0 || (tile.precise && ctx.date >= tile.date)
                ? "已到期" : (days == 0 ? "就是今天" : "\(days) 天")
            ).font(.largeTitle.bold())
          }
        }.padding(.bottom, 24)
      case "时间":
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
          Text(ctx.date.fmt("HH:mm:ss")).font(.largeTitle.bold()).monospacedDigit()
          Text(ctx.date.fmt("M 月 d 日 EEEE"))
        }
      case "今日待办":
        let list = p.on(Date()).filter { $0.task && !$0.done }
        if list.isEmpty { Text("暂无待办").foregroundStyle(.secondary) }
        ForEach(list.prefix(4)) { e in
          Button {
            p.show { try p.setDone(e, true) }
          } label: {
            Label(e.title, systemImage: "circle").lineLimit(1)
          }.buttonStyle(.plain).disabled(e.readOnly)
        }
      case "外部数据":
        if let f = p.prefs.feeds.first(where: { $0.id == tile.link }) {
          ForEach(Array(f.rows.prefix(f.limit).enumerated()), id: \.offset) { _, v in
            if f.format == "进度", let number = Double(v) {
              ProgressView(value: max(0, min(1, number)))
            } else {
              Text(v).font(f.format == "数字" ? .largeTitle : .body).lineLimit(3)
            }
          }
          if let error = f.problem { Text(error).font(.caption).foregroundStyle(.orange) }
          Text(f.fetched?.fmt("M/d HH:mm") ?? "暂无数据").font(.caption2)
        } else {
          Text("请在小组件库选择来源")
        }
      default: QuickNote()
      }
    }.padding(18).frame(
      maxWidth: .infinity, minHeight: 125, maxHeight: desktop ? .infinity : nil, alignment: .leading
    )
    .foregroundStyle(dark ? Color.white : Color.primary)
    .background {
      ZStack {
        Surface(
          key: tile.id, base: dark ? Color("#232830") : Color(nsColor: .controlBackgroundColor))
        if tint && !p.prefs.theme.backgrounds.keys.contains(where: { $0.hasPrefix(tile.id) }) {
          LinearGradient(
            colors: [.blue.opacity(0.17), accent.opacity(0.08)], startPoint: .topLeading,
            endPoint: .bottomTrailing)
          Mountains(accent: accent)
        }
      }
    }.clipShape(RoundedRectangle(cornerRadius: 17))
    .overlay(RoundedRectangle(cornerRadius: 17).stroke(.primary.opacity(0.06)))
  }
}
struct Library: View {
  @EnvironmentObject var p: Planner
  var body: some View {
    ScrollView {
      HStack {
        Menu("添加卡片") {
          ForEach(["时间", "倒计时", "快记", "目标", "今日待办", "外部数据"], id: \.self) { k in
            Button(k) { p.prefs.tiles.append(Tile(kind: k, title: k)) }
          }
        }.fixedSize()
        Button("连接 API") { p.feedDraft = Feed() }
        Spacer()
        Text("桌面卡片随 J&P 运行，可拖动或右键移除。").foregroundStyle(.secondary)
      }
      ForEach(p.prefs.feeds) { f in
        HStack {
          Text(f.name)
          Spacer()
          Button("编辑来源") { p.feedDraft = f }
          Button("断开") {
            KeyStore.clear(f.credentialID)
            p.prefs.feeds.removeAll { $0.id == f.id }
          }
        }
      }
      ForEach(p.prefs.tiles) { t in TileEditor(id: t.id) }
    }
  }
}
struct TileEditor: View {
  @EnvironmentObject var p: Planner
  let id: String
  var body: some View {
    if let t = p.prefs.tiles.first(where: { $0.id == id }) {
      let binding = Binding<Tile>(
        get: { p.prefs.tiles.first { $0.id == id } ?? t },
        set: { v in
          if let i = p.prefs.tiles.firstIndex(where: { $0.id == id }) {
            p.prefs.tiles[i] = v
            p.syncPanels()
            p.schedule(v)
          }
        })
      HStack(spacing: 18) {
        TileView(tile: t).frame(width: 255)
        VStack(alignment: .leading) {
          TextField("卡片标题", text: binding.title)
          if t.kind == "倒计时" {
            DatePicker("目标时间", selection: binding.date)
            Toggle("精确倒计时", isOn: binding.precise)
            Toggle("Mac 到点提醒", isOn: binding.notify)
          }
          if t.kind == "目标" {
            Picker("目标", selection: binding.goal) {
              Text("默认").tag(nil as String?)
              ForEach(p.prefs.goals) { Text($0.title).tag(Optional($0.id)) }
            }
          }
          if t.kind == "外部数据" {
            Picker("来源", selection: binding.link) {
              Text("未选择").tag(nil as String?)
              ForEach(p.prefs.feeds) { Text($0.name).tag(Optional($0.id)) }
            }
          }
          HStack {
            Toggle("显示到桌面", isOn: binding.pinned)
            Spacer()
            Button("上移") {
              if let i = p.prefs.tiles.firstIndex(where: { $0.id == id }), i > 0 {
                p.prefs.tiles.swapAt(i - 1, i)
              }
            }
            Button("移除") {
              p.prefs.tiles.removeAll { $0.id == id }
              UNUserNotificationCenter.current().removePendingNotificationRequests(
                withIdentifiers: [id])
              p.syncPanels()
            }
          }
        }
      }.panel("library")
    }
  }
}
struct SettingsPane: View {
  @EnvironmentObject var p: Planner
  @LocalState var login = SMAppService.mainApp.status == .enabled
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 15) {
        Text("系统连接").font(.title2.bold())
        Text("选择 Mac 和 iPhone 都已开启的 iCloud 来源。写入只确认 Mac 保存结果。").foregroundStyle(.secondary)
        ForEach([true, false], id: \.self) { task in
          let key = task ? \Prefs.defaultTask : \Prefs.defaultEvent
          VStack(alignment: .leading) {
            HStack {
              Text(task ? "提醒事项" : "日历").font(.headline)
              Spacer()
              if p.access[task] != true {
                Button("允许完整访问") { Task { await p.requestPermission(task) } }
                Button("系统设置") {
                  let path = task ? "Privacy_Reminders" : "Privacy_Calendars"
                  if let url = URL(
                    string: "x-apple.systempreferences:com.apple.preference.security?" + path)
                  {
                    NSWorkspace.shared.open(url)
                  }
                }
              } else {
                Text("已授权").foregroundStyle(.secondary)
              }
            }
            ForEach(p.sources.filter { $0.task == task }) { s in
              Toggle(
                s.label + (s.writable ? "" : "（只读）"),
                isOn: Binding(get: { p.prefs.selected.contains(s.id) }, set: { p.select(s, $0) }))
            }
            if !p.available(task).isEmpty {
              Picker(
                "默认写入",
                selection: Binding(
                  get: { p.prefs[keyPath: key] }, set: { p.prefs[keyPath: key] = $0 })
              ) {
                Text("请选择").tag("")
                ForEach(p.available(task)) { Text($0.label).tag($0.id) }
              }.frame(maxWidth: 380)
            }
          }.panel("preferences")
        }
        Toggle("登录时启动，检查逾期待办", isOn: $login).onChange(of: login) { _, v in
          p.show {
            if v {
              try SMAppService.mainApp.register()
            } else {
              try SMAppService.mainApp.unregister()
            }
          }
        }
        Divider()
        AppearanceEditor()
        Divider()
        FolderPane()
        Divider()
        Text("外部 Agent").font(.title2.bold())
        Text("本机 MCP 连接按会话授权，关闭应用后失效。敏感读写由你逐次确认。")
        Text(Bundle.main.bundlePath + "/Contents/Helpers/jp-mcp").textSelection(.enabled).font(
          .caption.monospaced())
        Button("撤销当前连接授权") { p.authSessions.removeAll() }
        Text("J&P  " + version).foregroundStyle(.secondary)
      }.padding(5)
    }
  }
}
struct AppearanceEditor: View {
  @EnvironmentObject var p: Planner
  @LocalState var area = "global"
  @LocalState var mode = ""
  @LocalState var name = ""
  var body: some View {
    let key = area + mode
    let current = p.prefs.theme.backgrounds[key]
    VStack(alignment: .leading, spacing: 12) {
      Text("外观").font(.title2.bold())
      HStack {
        TextField("J&P", text: $name).frame(width: 180)
        Button("改名") {
          var a = p.prefs.theme
          a.name = name.clean.isEmpty ? "J&P" : String(name.clean.prefix(60))
          p.appearance(a)
        }
        color("主色", \Appearance.primary)
        color("深色", \Appearance.dark)
        color("点缀", \Appearance.accent)
      }.onAppear { name = p.prefs.theme.name }
      HStack {
        Picker("背景", selection: $area) {
          ForEach(p.regions.keys.sorted(), id: \.self) { id in Text(p.regions[id] ?? id).tag(id) }
        }.frame(width: 250)
        Picker("模式", selection: $mode) {
          Text("通用").tag("")
          Text("浅色").tag(".light")
          Text("深色").tag(".dark")
        }.frame(width: 140)
        ColorPicker(
          "纯色",
          selection: Binding(
            get: { Color(current?.color ?? "#FFFFFF") },
            set: { v in update(key, Background(color: v.hex)) }), supportsOpacity: false)
        Button("选图片") {
          p.show {
            let id = try p.importImage()
            update(key, Background(asset: id))
          }
        }
      }
      if current?.asset != nil {
        HStack {
          Text("遮罩")
          Slider(
            value: Binding(
              get: { current?.shade ?? 0.22 },
              set: { v in
                var b = current
                b?.shade = v
                update(key, b)
              }), in: 0...1)
          Toggle(
            "适应尺寸",
            isOn: Binding(
              get: { current?.fit ?? false },
              set: { v in
                var b = current
                b?.fit = v
                update(key, b)
              }))
        }
      }
      HStack {
        Button("跟随默认") { update(key, nil) }
        Button("撤销上次外观修改") { if let prior = p.prefs.previous { p.appearance(prior) } }.disabled(
          p.prefs.previous == nil)
        Spacer()
        Button("恢复默认主题") {
          p.appearance(Appearance())
          name = "J&P"
        }
      }
    }
  }
  func color(_ label: String, _ key: WritableKeyPath<Appearance, String>) -> some View {
    ColorPicker(
      label,
      selection: Binding(
        get: { Color(p.prefs.theme[keyPath: key]) },
        set: { v in
          var a = p.prefs.theme
          a[keyPath: key] = v.hex
          p.appearance(a)
        }), supportsOpacity: false)
  }
  func update(_ id: String, _ value: Background?) {
    var a = p.prefs.theme
    a.backgrounds[id] = value
    p.appearance(a)
  }
}

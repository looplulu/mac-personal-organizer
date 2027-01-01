import CoreFoundation
import CryptoKit
import SwiftUI

private func object<T: Encodable>(_ value: T) throws -> Any {
  try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
}
extension Planner {
  func startPort() {
    var ctx = CFMessagePortContext(
      version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil,
      copyDescription: nil)
    var unused: DarwinBoolean = false
    let handler: CFMessagePortCallBack = { _, _, data, ptr in
      guard let data, let ptr else { return nil }
      let response: JSON = MainActor.assumeIsolated {
        do {
          guard CFDataGetLength(data) < 250_000,
            let input = try JSONSerialization.jsonObject(with: data as Data) as? JSON,
            let session = input["session"] as? String, UUID(uuidString: session) != nil,
            let name = input["name"] as? String, let args = input["args"] as? JSON
          else { throw Problem("参数无效") }
          let model = Unmanaged<Planner>.fromOpaque(ptr).takeUnretainedValue()
          return try model.execute(name, args, session: session)
        } catch { return ["error": error.localizedDescription] }
      }
      guard let json = try? JSONSerialization.data(withJSONObject: response) else { return nil }
      return .passRetained(json as CFData)
    }
    guard let created = CFMessagePortCreateLocal(nil, bridgeID as CFString, handler, &ctx, &unused)
    else {
      notice = "MCP 服务不可用，请检查是否打开了其他 J&P 实例"
      return
    }
    port = created
    CFMessagePortSetDispatchQueue(created, .main)
  }
  func permission(_ scope: String, session: String, action: String, change: String?) throws {
    if change == nil && authSessions[session]?.contains(scope) == true { return }
    guard !denied.contains(session), pendingPrompts.isEmpty else {
      throw Problem("请等待或重新建立已授权的 MCP 连接")
    }
    pendingPrompts.insert(session)
    defer { pendingPrompts.remove(session) }
    let alert = NSAlert()
    alert.messageText = "允许本机 Agent " + scope + "？"
    alert.informativeText =
      "会话 \(session.prefix(8)) · \(action)\n" + (change ?? "仅此会话有效，设置中可撤销。请核实确实由你发起。")
    alert.addButton(withTitle: "拒绝")
    alert.addButton(withTitle: change == nil ? "允许此会话" : "仅允许这次")
    NSApp.activate(ignoringOtherApps: true)
    guard alert.runModal() == .alertSecondButtonReturn else {
      denied.insert(session)
      throw Problem("未授权")
    }
    if change == nil { authSessions[session, default: []].insert(scope) }
  }
  func execute(_ name: String, _ input: JSON, session: String) throws -> JSON {
    let writes = [
      "task_create", "event_create", "task_update", "event_update", "reminder_set",
      "capture_create", "asset_import", "appearance_apply", "background_apply", "revision_restore",
      "card_apply", "source_apply",
    ]
    let key = (input["requestID"] as? String ?? "").clean
    let changing = writes.contains(name)
    if changing && (key.isEmpty || key.count > 120) { throw Problem("写入需提供唯一 requestID") }
    let uid = session + ":" + key
    let fingerprint = SHA256.hash(
      data: try JSONSerialization.data(
        withJSONObject: ["name": name, "args": input] as JSON, options: .sortedKeys)
    ).description
    if changing, let response = seen[uid] {
      guard response["fingerprint"] as? String == fingerprint else {
        throw Problem("requestID 已用于其他操作")
      }
      return response["result"] as? JSON ?? [:]
    }
    let task = name.hasPrefix("task_") || name == "reminder_set"
    let system = task || name.hasPrefix("event_")
    let scope =
      name.hasPrefix("source_")
      ? "访问外部卡片字段配置"
      : system
        ? (task ? "访问提醒事项" : "访问日历")
        : (name.hasPrefix("system_")
          ? "读取系统连接状态" : (name == "capture_create" ? "写入收集箱" : "访问外观与看板"))
    if system && !authorized(task) { throw Problem("请先在 J&P 设置中授权该来源") }
    var description: String?
    if changing {
      var details = input
      details["requestID"] = nil
      if let id = input["id"] as? String, let current = entries.first(where: { $0.id == id }) {
        details["originalTitle"] = current.title
        details["originalStart"] = current.start?.iso
      }
      let body = try JSONSerialization.data(
        withJSONObject: details, options: [.prettyPrinted, .sortedKeys])
      guard body.count < 2400 else { throw Problem("请拆分本次写入") }
      description = String(decoding: body, as: UTF8.self)
    }
    try permission(scope, session: session, action: name, change: description)
    let result = try command(name, input)
    if changing { seen[uid] = ["fingerprint": fingerprint, "result": result] }
    return result
  }
  func command(_ name: String, _ input: JSON) throws -> JSON {
    let title = (input["title"] as? String)?.clean
    func date(_ field: String) throws -> Date? {
      guard let v = input[field] else { return nil }
      guard let str = v as? String, let d = ISO8601DateFormatter().date(from: str) else {
        throw Problem("无效日期 " + field)
      }
      return d
    }
    let task = name.hasPrefix("task_") || name == "reminder_set"
    let id = input["id"] as? String
    switch name {
    case "system_status", "system_refresh":
      if name == "system_refresh" { reload(remote: true) }
      let list = sources.filter { prefs.selected.contains($0.id) && authorized($0.task) }.map {
        [
          "id": $0.id, "name": $0.label, "writable": $0.writable,
          "type": $0.task ? "task" : "event",
        ] as JSON
      }
      return [
        "sources": list, "refreshing": refreshing, "lastRead": lastRead?.iso ?? "",
        "location": "Mac",
      ]
    case "task_list", "event_list":
      guard authorized(task) else { throw Problem("系统授权已失效") }
      guard !refreshing || lastRead != nil else { throw Problem("正在读取系统数据，请稍后重试") }
      let q = (input["query"] as? String ?? "").clean
      let rows = entries.filter {
        $0.task == task && prefs.selected.contains($0.source)
          && (q.isEmpty || $0.title.localizedCaseInsensitiveContains(q))
      }
      let offset = max(0, input["offset"] as? Int ?? 0)
      let limit = max(1, min(100, input["limit"] as? Int ?? 30))
      return [
        "records": rows.dropFirst(offset).prefix(limit).map(\.json), "total": rows.count,
        "refreshing": refreshing, "warning": notice, "lastRead": lastRead?.iso ?? "",
      ]
    case "task_create", "event_create", "task_update", "event_update", "reminder_set":
      let create = name.hasSuffix("_create")
      let existing = entries.first { $0.id == id && $0.task == task }
      if !create {
        guard let old = existing, old.revision == input["revision"] as? String, !old.repeats else {
          throw Problem("记录已变化、不可用或重复，请在 J&P 复核")
        }
        if let done = input["done"] as? Bool {
          guard Set(input.keys).isSubset(of: ["id", "revision", "done", "requestID"]) else {
            throw Problem("请单独提交完成状态")
          }
          try setDone(old, done)
          return ["savedOnMac": true, "done": done]
        }
      }
      var edit = Edit(
        create ? nil : existing, task: task,
        source: input["source"] as? String ?? (task ? prefs.defaultTask : prefs.defaultEvent))
      if let title { edit.title = title }
      if let start = try date("start") {
        edit.start = start
        edit.hasStart = true
      } else if create {
        edit.hasStart = false
      }
      if let end = try date("end") {
        edit.end = end
      } else if !task && create {
        throw Problem("请输入结束时间")
      }
      if !task && !edit.hasStart { throw Problem("请输入开始时间") }
      if let alarm = try date("alarm") { edit.alarm = alarm }
      if let whole = input["allDay"] as? Bool { edit.whole = whole }
      let saved = try save(edit)
      return ["savedOnMac": true, "id": saved.id, "revision": saved.revision]
    case "capture_create":
      guard let text = (input["text"] as? String)?.clean, !text.isEmpty else {
        throw Problem("请输入正文")
      }
      let note = Note(text: text)
      var next = prefs
      next.notes.insert(note, at: 0)
      try disk.save(next)
      prefs = next
      return ["id": note.id]
    case "appearance_get", "background_targets", "background_get":
      return [
        "theme": try object(prefs.theme), "revision": String(prefs.theme.revision),
        "regions": regions, "assets": assets,
      ]
    case "asset_import": return ["asset": try importImage()]
    case "background_preview", "appearance_preview", "appearance_apply", "background_apply",
      "revision_restore":
      var a = prefs.theme
      if name == "revision_restore" {
        guard let prev = prefs.previous else { throw Problem("没有上一版") }
        a = prev
      } else {
        try a.update(input, valid: Set(regions.keys), assets: Set(assets))
      }
      if !name.hasSuffix("preview") {
        guard input["revision"] as? String == String(prefs.theme.revision) else {
          throw Problem("外观已变化，请重新读取")
        }
        appearance(a)
        a = prefs.theme
      }
      return ["theme": try object(a), "revision": String(prefs.theme.revision)]
    case "source_list":
      return [
        "sources": prefs.feeds.map { $0.mapping.merging(["revision": $0.revision]) { a, _ in a } }
      ]
    case "source_preview", "source_apply":
      guard let i = prefs.feeds.firstIndex(where: { $0.id == id }) else {
        throw Problem("请先在小组件库连接 API")
      }
      var feed = prefs.feeds[i]
      let revision = feed.revision
      try feed.remap(input)
      if name == "source_apply" {
        guard input["revision"] as? String == revision else { throw Problem("来源配置已变化") }
        var next = prefs
        next.feeds[i] = feed
        try disk.save(next)
        prefs = next
        refreshFeeds(force: true, only: feed.id)
      }
      return [
        "mapping": feed.mapping, "revision": name == "source_apply" ? feed.revision : revision,
      ]
    case "card_get", "card_preview", "card_apply":
      var tiles = prefs.tiles
      func tag(_ values: [Tile]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return SHA256.hash(data: try encoder.encode(values)).description
      }
      var v = try tag(tiles)
      if name != "card_get" {
        guard let i = tiles.firstIndex(where: { $0.id == id }) else { throw Problem("未找到卡片") }
        if let title { tiles[i].title = title }
        if let pinned = input["pinned"] as? Bool { tiles[i].pinned = pinned }
        if let to = input["index"] as? Int, tiles.indices.contains(to) {
          let t = tiles.remove(at: i)
          tiles.insert(t, at: to)
        }
        if name == "card_apply" {
          guard input["revision"] as? String == v else { throw Problem("卡片已变更") }
          prefs.tiles = tiles
          syncPanels()
          v = try tag(tiles)
        }
      }
      return ["cards": try object(tiles), "revision": v]
    default: throw Problem("未支持的操作")
    }
  }
}

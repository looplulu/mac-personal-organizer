import AppKit
import SwiftUI

@main enum Checks {
  @MainActor static func main() throws {
    let root = URL(fileURLWithPath: CommandLine.arguments[1])
    let now = Date()
    let disk = try Disk(root)
    var sample = try disk.load()
    precondition(sample.theme.name == "J&P")
    let goal = Goal(title: "年度阅读目标", links: ["a", "b", "c", "d", "e"])
    sample.goals = [goal]
    sample.priorities = ["b"]
    var alternate = sample.theme
    try alternate.update(
      ["primary": "#123456", "backgrounds": [["target": "list", "color": "#AABBCC"]]],
      valid: ["list"], assets: [])
    precondition(
      alternate.primary == "#123456" && alternate.background("list", dark: true)?.color == "#AABBCC"
    )
    do {
      try alternate.update(["primary": "bad"], valid: [], assets: [])
      fatalError("accepted invalid color")
    } catch {}
    do {
      try alternate.update(
        ["backgrounds": [["target": "list", "asset": "../photo.jpg"]]], valid: ["list"], assets: [])
      fatalError("accepted file path")
    } catch {}
    try alternate.update(
      ["backgrounds": [["target": "list", "inherit": true]]], valid: ["list"], assets: [])
    precondition(alternate.backgrounds.isEmpty)
    try disk.save(sample)
    let saved = try disk.load()
    precondition(saved.goals.first?.links.count == 5)
    var gate = ReloadGate()
    precondition(gate.begin())
    for _ in 0..<500 { precondition(!gate.begin()) }
    precondition(gate.finish() && gate.begin())
    precondition(!gate.finish() && !gate.busy)
    let items = ["晨间阅读", "整理采访提纲", "拍摄城市街景", "剪辑短片", "提交方案"].enumerated().map { i, name in
      Entry(
        id: ["a", "b", "c", "d", "e"][i], rawID: "test", source: "test", task: true, title: name,
        start: now.day.addingTimeInterval([32400, 37800, 50400, 59400, 72000][i]), done: i % 2 == 0,
        revision: "1", alarm: i == 1 ? now : nil, span: nil)
    }
    precondition(goal.progress(items) == (3, 5, 0))
    precondition(goal.progress(Array(items.dropLast())) == (2, 5, 1))
    var event = items[0]
    event.task = false
    event.start = now.day.adding(-1)
    event.end = now.day.adding(1)
    precondition(event.inDay(now) && !event.inDay(now.day.adding(1)))
    var dateOnly = items[1]
    dateOnly.whole = true
    precondition(!dateOnly.overdue(now) && dateOnly.overdue(now.adding(1)))
    var feed = Feed(path: "data", label: "read", secondary: "all", format: "进度")
    let rows = try FeedReader.parse(Data(#"{"data":[{"read":3,"all":8}]}"#.utf8), feed)
    precondition(rows == ["0.375"])
    do {
      _ = try FeedReader.parse(Data(#"{"data":[{"read":3,"all":0}]}"#.utf8), feed)
      fatalError()
    } catch {}
    feed.url = "https://example.org/feed"
    let tokenID = feed.credentialID
    try feed.remap(["label": "name", "secondary": "", "format": "列表", "limit": 2])
    let mapped = try FeedReader.parse(
      Data(#"{"data":[{"name":"one"},{"name":"two"},{"name":"three"}]}"#.utf8), feed)
    precondition(
      mapped == ["one", "two"] && feed.mapping["url"] == nil && feed.credentialID == tokenID)
    feed.url = "https://example.org/different"
    precondition(feed.credentialID != tokenID)
    do {
      try feed.remap(["limit": 11])
      fatalError()
    } catch {}
    feed.url = "http://example.org"
    do {
      _ = try FeedReader.url(feed)
      fatalError()
    } catch {}
    print(
      "PASS dates, identity, progress, reload bursts, local persistence, colors, image references, feed validation"
    )
    if CommandLine.arguments.contains("--render") {
      _ = NSApplication.shared
      let model = Planner(dir: root)
      model.startPort()
      precondition(model.port != nil)
      let proc = Process()
      proc.executableURL = root.appendingPathComponent("test-bridge")
      let send = Pipe()
      let receive = Pipe()
      proc.standardInput = send
      proc.standardOutput = receive
      try proc.run()
      // Reject an empty write identifier before prompting or touching the user's data.
      let probe =
        #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"capture_create","arguments":{"requestID":"","text":"fake"}}}"#
      try send.fileHandleForWriting.write(contentsOf: Data((probe + "\n").utf8))
      try send.fileHandleForWriting.close()
      let deadline = Date().addingTimeInterval(8)
      while proc.isRunning && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
      }
      if proc.isRunning {
        proc.terminate()
        fatalError("IPC timeout")
      }
      let reply = receive.fileHandleForReading.readDataToEndOfFile()
      precondition(
        String(decoding: reply, as: UTF8.self).contains("requestID") && model.prefs.notes.isEmpty)
      print("PASS isolated MCP process to application IPC, no write")
      model.entries = items
      model.sources = [Source(id: "test", label: "示例 · 今日清单", writable: true, task: true)]
      model.prefs.selected = ["test"]
      _ = try model.command("capture_create", ["text": "潮汐的声音，做一期城市短片"])
      let result = try model.command("appearance_preview", ["displayName": "Preview"])
      precondition(result["revision"] != nil && model.prefs.theme.name == "J&P")
      do {
        _ = try model.command("appearance_apply", ["revision": "stale", "displayName": "Oops"])
        fatalError()
      } catch {}
      model.lastRead = now
      for page in SectionID.allCases {
        model.page = page
        let rootView = Home().environmentObject(model).frame(width: 1150, height: 760)
        let v = NSHostingView(rootView: rootView)
        v.frame = NSRect(x: 0, y: 0, width: 1150, height: 760)
        v.layoutSubtreeIfNeeded()
        let b = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: b)
        try b.representation(using: .png, properties: [:])!.write(
          to: root.appendingPathComponent(page.key + ".png"))
        print("PASS render", page.key)
      }
    }
  }
}

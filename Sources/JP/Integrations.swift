import CryptoKit
import Security
import SwiftUI

extension Feed {
  // Bind a token to the exact endpoint even if a Keychain deletion fails.
  var credentialID: String { id + "-" + SHA256.hash(data: Data(url.utf8)).description }
  var mapping: JSON {
    [
      "id": id, "name": name, "path": path, "label": label, "secondary": secondary,
      "format": format, "limit": limit,
    ]
  }
  var revision: String {
    SHA256.hash(
      data: Data(
        ([credentialID, name, path, label, secondary, format, String(limit)]).joined(
          separator: "\u{0}"
        ).utf8)
    ).description
  }
  mutating func remap(_ args: JSON) throws {
    for (key, property) in [
      ("path", \Self.path), ("label", \Self.label), ("secondary", \Self.secondary),
      ("format", \Self.format),
    ] {
      if let input = args[key] {
        guard let value = input as? String, value.count <= 200 else { throw Problem("字段无效") }
        self[keyPath: property] = value
      }
    }
    if let n = args["limit"] as? Int { limit = n }
    guard (1...10).contains(limit), ["列表", "数字", "文本", "进度"].contains(format) else {
      throw Problem("请核对样式和数量")
    }
    rows = []
    problem = nil
    fetched = nil
  }
}
enum KeyStore {
  static func key(_ id: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: appID + ".feed",
      kSecAttrAccount as String: id,
    ]
  }
  static func clear(_ id: String) { SecItemDelete(key(id) as CFDictionary) }
  static func read(_ id: String) -> String? {
    var q = key(id)
    q[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { return nil }
    return String(data: data, encoding: .utf8)
  }
  static func put(_ value: String, _ id: String) throws {
    var q = key(id)
    q[kSecValueData as String] = Data(value.utf8)
    q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    let status = SecItemAdd(q as CFDictionary, nil)
    if status == errSecDuplicateItem {
      guard
        SecItemUpdate(
          key(id) as CFDictionary, [kSecValueData as String: Data(value.utf8)] as CFDictionary)
          == errSecSuccess
      else { throw Problem("钥匙串更新失败") }
    } else if status != errSecSuccess {
      throw Problem("钥匙串写入失败")
    }
  }
}
final class FeedReader: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
  static func url(_ f: Feed) throws -> URL {
    guard let u = URL(string: f.url), u.scheme == "https", u.host?.contains(".") == true,
      u.user == nil, u.password == nil, u.fragment == nil, u.query == nil
    else { throw Problem("请填写不含查询串和凭据的 HTTPS 地址") }
    return u
  }
  static func at(_ path: String, in json: Any) -> Any? {
    var node = json
    for k in path.split(separator: ".") {
      if let v = (node as? JSON)?[String(k)] {
        node = v
      } else if let a = node as? [Any], let i = Int(k), a.indices.contains(i) {
        node = a[i]
      } else {
        return nil
      }
    }
    return node
  }
  static func parse(_ data: Data, _ f: Feed) throws -> [String] {
    let json = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
    guard let value = at(f.path, in: json) else { throw Problem("找不到数据字段") }
    return try ((value as? [Any]) ?? [value]).prefix(f.limit).map { row in
      guard let v = at(f.label, in: row), v is String || v is NSNumber else {
        throw Problem("字段不是文本或数字")
      }
      var text = String(describing: v)
      if !f.secondary.isEmpty {
        guard let more = at(f.secondary, in: row), more is String || more is NSNumber else {
          throw Problem("附加字段不可用")
        }
        if f.format == "进度" {
          guard let n = Double(text), let total = Double(String(describing: more)), total > 0 else {
            throw Problem("暂无可计算进度")
          }
          text = String(n / total)
        } else {
          text += " · " + String(describing: more)
        }
      }
      return String(text.prefix(300))
    }
  }
  static func fetch(_ f: Feed) async throws -> [String] {
    var r = URLRequest(url: try url(f), timeoutInterval: 15)
    r.setValue("application/json", forHTTPHeaderField: "Accept")
    if let token = KeyStore.read(f.credentialID) {
      r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    }
    let cfg = URLSessionConfiguration.ephemeral
    cfg.httpShouldSetCookies = false
    cfg.urlCredentialStorage = nil
    let session = URLSession(configuration: cfg, delegate: FeedReader(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (bytes, res) = try await session.bytes(for: r)
    guard let code = (res as? HTTPURLResponse)?.statusCode, (200..<300).contains(code) else {
      throw Problem("接口不可用")
    }
    var data = Data()
    for try await byte in bytes {
      guard data.count < 2_000_000 else { throw Problem("响应过大") }
      data.append(byte)
    }
    return try parse(data, f)
  }
}
struct FeedEditor: View {
  @EnvironmentObject var p: Planner
  @Environment(\.dismiss) var dismiss
  @LocalState var feed: Feed
  @LocalState var token = ""
  @LocalState var error = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      Text("只读 JSON 来源").font(.title2.bold())
      Text("保存后将从此地址读取内容，激活、每 15 分钟和手动刷新时更新。仅使用可信服务。")
      Form {
        TextField("来源名称", text: $feed.name)
        TextField("HTTPS 地址（无查询串）", text: $feed.url)
        SecureField("Bearer 令牌（可选）", text: $token)
        TextField("根路径，如 data.items", text: $feed.path)
        TextField("标题或数字字段", text: $feed.label)
        TextField("附加字段或进度总数", text: $feed.secondary)
        Picker("样式", selection: $feed.format) {
          ForEach(["列表", "数字", "文本", "进度"], id: \.self) { Text($0) }
        }
        Stepper("展示 \(feed.limit) 项", value: $feed.limit, in: 1...10)
      }
      Text("嵌套字段用点分隔。令牌留空保留原值，更换地址时清除。").font(.caption)
      Text(error).foregroundStyle(.orange)
      HStack {
        Button("取消") { dismiss() }
        Spacer()
        Button("连接并添加卡片") {
          do {
            _ = try FeedReader.url(feed)
            let old = p.prefs.feeds.first { $0.id == feed.id }
            if !token.isEmpty { try KeyStore.put(token, feed.credentialID) }
            if let old, old.url != feed.url { KeyStore.clear(old.credentialID) }
            feed.rows = []
            feed.problem = nil
            feed.fetched = nil
            if let i = p.prefs.feeds.firstIndex(where: { $0.id == feed.id }) {
              p.prefs.feeds[i] = feed
            } else {
              p.prefs.feeds.append(feed)
              p.prefs.tiles.append(Tile(kind: "外部数据", title: feed.name, link: feed.id))
            }
            p.refreshFeeds(force: true)
            dismiss()
          } catch { self.error = error.localizedDescription }
        }.disabled(feed.name.clean.isEmpty)
      }
    }.padding(24).frame(width: 470).background(Surface(key: "sheet"))
  }
}
struct FolderPane: View {
  @EnvironmentObject var p: Planner
  @LocalState var dirs: [URL] = []
  @LocalState var status = ""
  func icon() -> NSImage {
    let theme = p.prefs.theme
    return NSImage(size: NSSize(width: 512, height: 512), flipped: false) { _ in
      let path = NSBezierPath(
        roundedRect: NSRect(x: 15, y: 54, width: 482, height: 350), xRadius: 40, yRadius: 40)
      path.appendRoundedRect(
        NSRect(x: 15, y: 310, width: 205, height: 151), xRadius: 32, yRadius: 32)
      NSColor(Color(theme.accent)).setFill()
      path.fill()
      let front = NSBezierPath(
        roundedRect: NSRect(x: 15, y: 54, width: 482, height: 307), xRadius: 32, yRadius: 32)
      NSGradient(starting: NSColor(Color(theme.primary)), ending: NSColor(Color(theme.accent)))?
        .draw(in: front, angle: 55)
      let tick = NSBezierPath()
      tick.move(to: NSPoint(x: 190, y: 210))
      tick.line(to: NSPoint(x: 231, y: 168))
      tick.line(to: NSPoint(x: 320, y: 257))
      tick.lineWidth = 23
      tick.lineCapStyle = .round
      tick.lineJoinStyle = .round
      NSColor.white.setStroke()
      tick.stroke()
      return true
    }
  }
  func fingerprint(_ u: URL) -> String? {
    let meta = u.appendingPathComponent("Icon\r")
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: u.path),
      let num = attrs[.systemFileNumber] as? NSNumber,
      let data = try? Data(contentsOf: URL(fileURLWithPath: meta.path + "/..namedfork/rsrc"))
    else { return nil }
    return num.stringValue + "-" + SHA256.hash(data: data).description
  }
  func change(_ restore: Bool) {
    var n = 0
    for u in dirs {
      let path = u.path
      guard
        let props = try? u.resourceValues(forKeys: [
          .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .isWritableKey, .customIconKey,
          .isVolumeKey,
        ]),
        props.isDirectory == true, props.isSymbolicLink == false, props.isPackage != true,
        props.isWritable == true, props.isVolume != true,
        !["/System", "/Applications", "/Library", "/private", "/usr", "/bin", "/sbin"].contains(
          where: { path.hasPrefix($0) })
      else { continue }
      if restore {
        guard let expected = p.prefs.iconHistory[path], fingerprint(u) == expected else { continue }
        if NSWorkspace.shared.setIcon(nil, forFile: path, options: []) {
          p.prefs.iconHistory[path] = nil
          n += 1
        }
      } else {
        guard p.prefs.iconHistory[path] == nil, props.customIcon == nil,
          !FileManager.default.fileExists(atPath: u.appendingPathComponent("Icon\r").path)
        else { continue }
        if NSWorkspace.shared.setIcon(icon(), forFile: path, options: []) {
          if let hash = fingerprint(u) {
            p.prefs.iconHistory[path] = hash
            n += 1
          } else {
            _ = NSWorkspace.shared.setIcon(nil, forFile: path, options: [])
          }
        }
      }
    }
    status = "完成 \(n) 项，跳过 \(dirs.count-n) 项。"
  }
  var body: some View {
    VStack(alignment: .leading) {
      Text("Finder 图标").font(.headline)
      Text("仅处理明确选择的普通目录。已有自定义图标会跳过，共享或同步目录的更改可能影响其他设备。")
      HStack {
        Image(nsImage: icon()).resizable().frame(width: 60, height: 60)
        Button("选择目录") {
          let panel = NSOpenPanel()
          panel.canChooseDirectories = true
          panel.canChooseFiles = false
          panel.allowsMultipleSelection = true
          if panel.runModal() == .OK {
            dirs = panel.urls
            status = ""
          }
        }
        if !dirs.isEmpty {
          Button("应用到选中目录") { change(false) }
          Button("恢复选中目录") { change(true) }
        }
      }
      ForEach(dirs, id: \.self) { url in Text(url.path).font(.caption) }
      Text(status)
    }
  }
}
